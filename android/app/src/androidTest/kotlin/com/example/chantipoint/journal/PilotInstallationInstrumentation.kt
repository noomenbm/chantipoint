package com.example.chantipoint.journal

import android.app.Activity
import android.app.Instrumentation
import android.os.Bundle
import android.util.Base64
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Signature
import java.security.spec.ECGenParameterSpec

/** Native-only fictional fixtures. Reset is guarded to the NEW isolated test
 * package, never the normal developer installation. No network/Auth calls.
 */
class PilotInstallationInstrumentation : Instrumentation() {
    private val binding = SlotBinding(listOf("00000000-0000-4000-8000-000000000099", "https://fixture.invalid",
        "00000000-0000-4000-8000-000000000001", "00000000-0000-4000-8000-000000000002", "00000000-0000-4000-8000-000000000003"))
    private val root get() = targetContext.noBackupFilesDir.canonicalFile
    private val marker get() = File(root, "pilot_attendance/identity.bin")
    private val slot get() = File(root, "attendance_journal/slot_${binding.slotId}.bin")
    private fun keys() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    private fun empty(): ByteArray = JSONObject(linkedMapOf("journal_format" to 2, "revision" to 1,
        "binding" to JSONObject(binding.toWire()), "phase" to "empty", "command" to JSONObject.NULL,
        "write_may_have_started" to false, "confirmation" to JSONObject.NULL, "block" to JSONObject.NULL,
        "migration" to JSONObject.NULL)).toString().toByteArray()
    private fun pending(): ByteArray = JSONObject(String(empty())).apply {
        put("revision", 2); put("phase", "prepared")
        // Opaque native routing fixture; full command parsing is tested in Dart.
        put("command", JSONObject(linkedMapOf("protocol" to "attendance_v2", "operation" to "check_in",
            "idempotency_key" to "fixture-retained-key", "parameters_json" to "{}")))
    }.toString().toByteArray()
    private fun pendingNote(owner: SlotBinding = binding, v2: Boolean = true): ByteArray {
        val parameters = JSONObject(linkedMapOf("p_work_session_id" to "00000000-0000-4000-8000-000000000044",
            "p_operation_key" to "fictional-note-v2-key", "p_note_action" to "clear",
            "p_employee_note" to JSONObject.NULL, "p_replay_only" to false))
        val command = JSONObject(linkedMapOf("captured_generation" to 1, "parameters_json" to parameters.toString()))
        if (v2) command.put("note_protocol", 2)
        return JSONObject(linkedMapOf("note_format" to 1, "revision" to 1,
            "binding" to JSONObject(owner.toWire()), "phase" to "pending", "command" to command,
            "receipt_json" to JSONObject.NULL, "checkout" to JSONObject.NULL)).toString().toByteArray()
    }
    private fun reset() {
        check(targetContext.packageName == "com.example.chantipoint.pilotvalidation")
        for (name in listOf("pilot_attendance", "development_attendance", "attendance_journal", "session_note_operations")) {
            val directory = File(root, name)
            check(directory.parentFile.canonicalFile == root)
            check(!java.nio.file.Files.isSymbolicLink(directory.toPath()))
            if (directory.exists()) check(directory.deleteRecursively())
        }
        targetContext.filesDir.listFiles()?.filter { it.name.startsWith("attendance_") }?.forEach { check(it.delete()) }
        val store = keys()
        store.aliases().toList().filter { it.startsWith("${targetContext.packageName}.") }.forEach(store::deleteEntry)
    }
    private fun initialize(instance: PilotInstallation = PilotInstallation(targetContext)) = instance.verify(binding, "", empty())
    private fun verify() = PilotInstallation(targetContext).verify(binding, "")
    private fun reject(action: () -> Unit) {
        var denied = false
        try { action() } catch (_: JournalProblem) { denied = true }
        check(denied)
    }
    private var passed = 0
    private val failures = mutableListOf<String>()
    private fun test(name: String, action: () -> Unit) {
        try { reset(); action(); passed++ } catch (_: Throwable) { failures.add(name) }
    }
    override fun onCreate(arguments: Bundle?) { super.onCreate(arguments); start() }
    override fun onStart() {
        try {
            check(targetContext.packageName == "com.example.chantipoint.pilotvalidation")
            test("fresh-no-manual-signature") {
                check(initialize()["mode"] == "pilot"); check(marker.isFile)
                check(EncryptedJournalStore(targetContext).read(binding)!!.contentEquals(empty()))
                check(keys().containsAlias("${targetContext.packageName}.pilot_attendance.install.v1"))
            }
            test("read-cannot-initialize") { reject { verify() }; check(!marker.exists()) }
            test("restart-and-idempotent-update") {
                initialize(); val pin = marker.readBytes(); val record = slot.readBytes()
                check(verify()["status"] == "ready"); initialize()
                check(marker.readBytes().contentEquals(pin)); check(slot.readBytes().contentEquals(record))
            }
            for (field in 0..4) test("no-rebind-$field") {
                initialize(); val pin = marker.readBytes()
                val other = SlotBinding(binding.values.toMutableList().also {
                    it[field] = if (field == 1) "https://other.invalid" else "00000000-0000-4000-8000-000000000088"
                })
                reject { PilotInstallation(targetContext).verify(other, "", empty()) }
                check(marker.readBytes().contentEquals(pin))
            }
            test("retained-pending-attendance-preserved") {
                initialize(); EncryptedJournalStore(targetContext).compareAndSwap(binding, 1, null, pending())
                val bytes = slot.readBytes(); initialize(); verify()
                check(slot.readBytes().contentEquals(bytes))
            }
            test("retained-pending-v2-note-preserved") {
                initialize()
                EncryptedJournalStore(targetContext, binding).compareAndSwap(binding, 0, null, pendingNote())
                val file = File(root, "session_note_operations/slot_${binding.slotId}.bin"); val bytes = file.readBytes()
                initialize(); verify(); check(file.readBytes().contentEquals(bytes))
            }
            test("foreign-note-cannot-be-adopted") {
                initialize()
                val other = SlotBinding(binding.values.toMutableList().also { it[2] = "00000000-0000-4000-8000-000000000088" })
                EncryptedJournalStore(targetContext, other).compareAndSwap(other, 0, null, pendingNote(other))
                val file = File(root, "session_note_operations/slot_${other.slotId}.bin"); val bytes = file.readBytes()
                reject { initialize() }; check(file.readBytes().contentEquals(bytes))
            }
            test("orphan-note-key-retained") {
                initialize(); EncryptedJournalStore(targetContext, binding).compareAndSwap(binding, 0, null, pendingNote())
                check(File(root, "session_note_operations/slot_${binding.slotId}.bin").delete())
                reject { initialize() }
                check(keys().containsAlias("${targetContext.packageName}.session_note_operations.${binding.slotId}.aes.v1"))
            }
            test("old-note-protocol-retained") {
                initialize(); EncryptedJournalStore(targetContext, binding).compareAndSwap(binding, 0, null, pendingNote(v2 = false))
                val file = File(root, "session_note_operations/slot_${binding.slotId}.bin"); val bytes = file.readBytes()
                reject { initialize() }; check(file.readBytes().contentEquals(bytes))
            }
            test("unknown-existing-journal-not-adopted") {
                EncryptedJournalStore(targetContext).compareAndSwap(binding, 0, null, empty())
                val bytes = slot.readBytes(); reject { initialize() }
                check(!marker.exists()); check(slot.readBytes().contentEquals(bytes))
            }
            test("orphan-attendance-key-not-clean") {
                EncryptedJournalStore(targetContext).compareAndSwap(binding, 0, null, empty())
                check(slot.delete()); reject { initialize() }; check(!marker.exists())
            }
            test("legacy-source-not-clean") {
                val file = File(targetContext.filesDir, "attendance_fixture.json.tmp"); file.writeText("fictional")
                reject { initialize() }; check(file.readText() == "fictional"); check(!marker.exists())
            }
            test("tampered-pin-retained") {
                initialize(); val bytes = marker.readBytes(); bytes[bytes.lastIndex] = (bytes.last().toInt() xor 1).toByte()
                marker.writeBytes(bytes); reject { initialize() }; check(marker.readBytes().contentEquals(bytes))
            }
            test("lost-install-key-not-regenerated") {
                initialize(); val bytes = marker.readBytes(); keys().deleteEntry("${targetContext.packageName}.pilot_attendance.install.v1")
                reject { initialize() }; check(marker.readBytes().contentEquals(bytes))
                check(!keys().containsAlias("${targetContext.packageName}.pilot_attendance.install.v1"))
            }
            test("missing-ready-journal-not-recreated") {
                initialize(); check(slot.delete()); reject { initialize() }; check(!slot.exists())
            }
            for (suffix in listOf(".new", ".bak")) test("pin-sidecar-$suffix") {
                initialize(); val side = File(marker.path + suffix); side.writeText("fictional")
                reject { initialize() }; check(side.readText() == "fictional")
            }
            test("attendance-sidecar-retained") {
                initialize(); val side = File(slot.path + ".new"); side.writeText("fictional")
                reject { initialize() }; check(side.readText() == "fictional")
            }
            for (stage in listOf("pilot_after_pin", "pilot_after_checkpoint")) test("interruption-$stage") {
                var failed = false
                try { initialize(PilotInstallation(targetContext, JournalVerificationIo { if (it == stage) throw IOException() })) }
                catch (_: IOException) { failed = true }
                check(failed); check(initialize()["status"] == "ready"); verify()
            }
            test("interrupted-pin-cannot-adopt-a-pending-record") {
                try { initialize(PilotInstallation(targetContext, JournalVerificationIo { if (it == "pilot_after_checkpoint") throw IOException() })) }
                catch (_: IOException) { }
                EncryptedJournalStore(targetContext).compareAndSwap(binding, 1, null, pending())
                val bytes = slot.readBytes(); reject { initialize() }; check(slot.readBytes().contentEquals(bytes))
            }
            test("pilot-retires-legacy-writers") {
                initialize(); reject { DevelopmentEnrollment(targetContext).requireOldWriterAllowed() }
                reject { DevelopmentEnrollment(targetContext).prepare(binding, "fixture", "fixture") }
            }
            test("existing-signed-installation-compatibility") {
                val development = DevelopmentEnrollment(targetContext)
                val payload = development.prepare(binding, "fixture-clean", "fixture-maintenance")
                val pair = KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp256r1")) }.generateKeyPair()
                val signature = Signature.getInstance("SHA256withECDSA").run { initSign(pair.private); update(payload); sign() }
                val publicKey = Base64.encodeToString(pair.public.encoded, Base64.NO_WRAP)
                development.install(binding, payload, signature, publicKey, empty())
                val approval = File(root, "development_attendance/approval.bin"); val bytes = approval.readBytes()
                check(PilotInstallation(targetContext).verify(binding, publicKey, empty())["mode"] == "development")
                check(approval.readBytes().contentEquals(bytes)); check(!marker.exists())
            }
        } catch (_: Throwable) { failures.add("harness") }
        finish(if (failures.isEmpty()) Activity.RESULT_OK else Activity.RESULT_CANCELED,
            Bundle().apply { putString("stream", "Pilot native: $passed passed; ${failures.size} failed. ${failures.joinToString()}") })
    }
}
