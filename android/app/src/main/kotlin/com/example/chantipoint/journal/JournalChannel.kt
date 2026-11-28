package com.example.chantipoint.journal

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyPermanentlyInvalidatedException
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.security.UnrecoverableKeyException
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.AEADBadTagException

/** Process-scoped worker; channel lifetime never owns keys or journal contents. */
class JournalChannel internal constructor(context: Context, messenger: BinaryMessenger,
                     private val migrationIo: LegacyMigrationIo = RealLegacyMigrationIo,
                     private val verificationIo: JournalVerificationIo = JournalVerificationIo { },
                     private val noteMode: Boolean = false) : MethodChannel.MethodCallHandler {
    private val applicationContext = context.applicationContext
    private val active = AtomicBoolean(true)
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, if (noteMode) "chantipoint/secure_session_notes" else "chantipoint/secure_command_journal")

    companion object {
        private val worker = ThreadPoolExecutor(1, 1, 0L, TimeUnit.MILLISECONDS,
            ArrayBlockingQueue<Runnable>(32),
            { task -> Thread(task, "chantipoint-journal").apply { isDaemon = true } },
            ThreadPoolExecutor.AbortPolicy())
    }

    init { channel.setMethodCallHandler(this) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (noteMode && call.method !in setOf("read", "compareAndSwap", "verifyRecordV1")) {
            result.notImplemented(); return
        }
        if (call.method !in setOf("read", "compareAndSwap", "inspectRecoveryV1", "normalizeRecoveryV1",
                "readDevelopmentEnrollmentV1", "prepareDevelopmentEnrollmentV1", "installDevelopmentEnrollmentV1",
                "inspectDevelopmentInventoryV1", "requireOldWriterAllowedV1", "initializePilotInstallationV1", "readPilotInstallationV1",
                "inspectLegacySourceV1", "verifyMigrationTargetV1", "cleanupLegacySourceV1",
                "requireMigrationValidationV1", "verifyCompletedMigrationV1", "verifyRecordV1")) {
            result.notImplemented(); return
        }
        try { worker.execute {
            try {
                val args = call.arguments as? Map<*, *> ?: problem("journal_corrupt")
                if (call.method in setOf("initializePilotInstallationV1", "readPilotInstallationV1")) {
                    val initialize = call.method == "initializePilotInstallationV1"
                    exactFields(args, setOf("api_version", "binding", "operator_public_key") + if (initialize) setOf("empty_record") else emptySet())
                    if (channelInteger(args["api_version"]) != 1L) problem("journal_unsupported_format")
                    val publicKey = args["operator_public_key"] as? String ?: problem("journal_corrupt")
                    if (publicKey.length > 512) problem("journal_corrupt")
                    if (initialize) {
                        val bytes = args["empty_record"] as? ByteArray ?: problem("journal_corrupt")
                        if (bytes.size !in 1..RECORD_LIMIT) problem("journal_corrupt")
                    }
                    val response = PilotInstallation(applicationContext).verify(SlotBinding.parse(args["binding"]), publicKey,
                        if (initialize) (args["empty_record"] as? ByteArray ?: problem("journal_corrupt")).copyOf() else null)
                    main.post { if (active.get()) result.success(response) }
                    return@execute
                }
                if (call.method in setOf("readDevelopmentEnrollmentV1", "prepareDevelopmentEnrollmentV1",
                        "installDevelopmentEnrollmentV1", "inspectDevelopmentInventoryV1", "requireOldWriterAllowedV1")) {
                    exactFields(args, when (call.method) {
                        "readDevelopmentEnrollmentV1" -> setOf("api_version", "binding", "operator_public_key")
                        "prepareDevelopmentEnrollmentV1" -> setOf("api_version", "binding", "approval_ref", "maintenance_ref")
                        "installDevelopmentEnrollmentV1" -> setOf("api_version", "binding", "payload", "signature", "operator_public_key", "empty_record")
                        else -> setOf("api_version")
                    })
                    if (channelInteger(args["api_version"]) != 1L) problem("journal_unsupported_format")
                    val enrollment = DevelopmentEnrollment(applicationContext)
                    val response = when (call.method) {
                        "inspectDevelopmentInventoryV1" -> enrollment.inspect()
                        "requireOldWriterAllowedV1" -> { enrollment.requireOldWriterAllowed(); mapOf("status" to "allowed") }
                        else -> {
                            val binding = SlotBinding.parse(args["binding"])
                            when (call.method) {
                                "readDevelopmentEnrollmentV1" -> enrollment.verify(binding, text(args["operator_public_key"], 512))
                                "prepareDevelopmentEnrollmentV1" -> mapOf("payload" to enrollment.prepare(binding,
                                    text(args["approval_ref"], 128), text(args["maintenance_ref"], 128)))
                                else -> {
                                    enrollment.install(binding, args["payload"] as? ByteArray ?: problem("journal_corrupt"),
                                        args["signature"] as? ByteArray ?: problem("journal_corrupt"),
                                        text(args["operator_public_key"], 512), args["empty_record"] as? ByteArray ?: problem("journal_corrupt"))
                                    mapOf("status" to "installed")
                                }
                            }
                        }
                    }
                    main.post { if (active.get()) result.success(response) }
                    return@execute
                }
                if (call.method == "requireMigrationValidationV1") {
                    exactFields(args, setOf("api_version"))
                    if (channelInteger(args["api_version"]) != 1L) problem("journal_unsupported_format")
                    requireMigrationValidationNamespace(applicationContext.packageName)
                    main.post { if (active.get()) result.success(mapOf("status" to "validation_namespace")) }
                    return@execute
                }
                exactFields(args, when (call.method) {
                    "compareAndSwap" -> setOf("api_version", "binding", "expected_revision", "expected_key", "replacement")
                    "normalizeRecoveryV1" -> setOf("api_version", "binding", "snapshot", "validated_record")
                    "verifyMigrationTargetV1", "verifyCompletedMigrationV1", "verifyRecordV1" -> setOf("api_version", "binding", "expected_record")
                    "cleanupLegacySourceV1" -> setOf("api_version", "binding", "expected_record", "source_snapshot")
                    else -> setOf("api_version", "binding")
                })
                if (channelInteger(args["api_version"]) != 1L) problem("journal_unsupported_format")
                val binding = SlotBinding.parse(args["binding"])
                val store = EncryptedJournalStore(applicationContext, if (noteMode) binding else null,
                    if (noteMode) verificationIo else JournalVerificationIo { })
                val response: Map<String, Any?> = if (call.method == "inspectLegacySourceV1") {
                    LegacySourceFiles(applicationContext).inspect(binding).toWire(binding)
                } else if (call.method == "verifyRecordV1") {
                    val input = args["expected_record"] as? ByteArray ?: problem("journal_corrupt")
                    if (input.size > RECORD_LIMIT) problem("journal_corrupt")
                    mapOf("status" to "record_verified", "record" to store.verifyRecord(binding, input.copyOf(), verificationIo))
                } else if (call.method in setOf("verifyMigrationTargetV1", "cleanupLegacySourceV1", "verifyCompletedMigrationV1")) {
                    val input = args["expected_record"] as? ByteArray ?: problem("journal_corrupt")
                    if (input.size > RECORD_LIMIT) problem("journal_corrupt")
                    val snapshot = if (call.method == "cleanupLegacySourceV1") {
                        text(args["source_snapshot"], 64).also {
                            if (!Regex("^[0-9a-f]{64}$").matches(it)) problem("journal_corrupt")
                        }
                    } else null
                    try {
                        val record = if (call.method == "verifyCompletedMigrationV1") {
                            store.verifyCompletedMigration(binding, input.copyOf(), migrationIo)
                        } else store.verifyMigrationTarget(binding, input.copyOf(), snapshot, migrationIo)
                        mapOf("status" to if (snapshot == null) "target_verified" else "source_absent", "record" to record)
                    } catch (error: JournalProblem) {
                        if (error.code != "journal_recovery_required") throw error
                        mapOf("status" to "recovery_required")
                    }
                } else if (call.method == "read") {
                    try {
                        val record = store.read(binding)
                        if (record == null) mapOf("status" to "absent") else mapOf("status" to "stored", "record" to record)
                    } catch (error: JournalProblem) {
                        if (error.code != "journal_recovery_required") throw error
                        mapOf("status" to "recovery_required")
                    }
                } else if (call.method == "inspectRecoveryV1") {
                    store.inspectRecovery(binding).toWire()
                } else if (call.method == "normalizeRecoveryV1") {
                    val snapshot = text(args["snapshot"], 64)
                    if (!Regex("^[0-9a-f]{64}$").matches(snapshot)) problem("journal_corrupt")
                    val input = args["validated_record"] as? ByteArray ?: problem("journal_corrupt")
                    if (input.size > RECORD_LIMIT) problem("journal_corrupt")
                    mapOf("status" to "stored", "record" to store.normalizeRecovery(binding, snapshot, input.copyOf()))
                } else {
                    val revision = channelInteger(args["expected_revision"])
                    val key = args["expected_key"]?.let { text(it, 160) }
                    val input = args["replacement"] as? ByteArray ?: problem("journal_corrupt")
                    if (input.size > RECORD_LIMIT) problem("journal_corrupt")
                    val replacement = input.copyOf()
                    mapOf("status" to "written", "revision" to store.compareAndSwap(binding, revision, key, replacement))
                }
                main.post { if (active.get()) result.success(response) }
            } catch (error: Exception) {
                val code = errorCode(error)
                main.post { if (active.get()) result.error(code, "Journal storage unavailable.", null) }
            }
        } } catch (_: RejectedExecutionException) {
            if (active.get()) result.error("journal_native_failure", "Journal storage unavailable.", null)
        }
    }

    fun detach() {
        active.set(false)
        channel.setMethodCallHandler(null)
        // Already queued work finishes without publishing into a detached engine.
    }

    private fun errorCode(error: Exception): String {
        if (error is JournalProblem) return if (error.code == "journal_recovery_required") "journal_unreadable" else error.code
        // Some providers wrap these exceptions. Inspect types only, never text.
        val causes = generateSequence<Throwable>(error) { it.cause }.take(8).toList()
        return when {
            causes.any { it is KeyPermanentlyInvalidatedException || it is UnrecoverableKeyException } -> "journal_invalidated_key"
            causes.any { it is AEADBadTagException } -> "journal_authentication_failed"
            error is IOException -> "journal_storage_failure"
            else -> "journal_native_failure"
        }
    }
}
