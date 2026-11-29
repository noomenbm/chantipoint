package com.example.chantipoint.journal

import android.content.Context
import android.content.pm.ApplicationInfo
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.system.Os
import android.system.OsConstants
import android.util.AtomicFile
import com.example.chantipoint.BuildConfig
import org.json.JSONObject
import java.io.*
import java.security.*
import java.security.spec.ECGenParameterSpec

/** Authenticated pilot admission is supplied by Dart, not by this local pin.
 * One immutable full account/deployment binding per installation. No reset,
 * key replacement, journal adoption, deletion, or sidecar promotion exists.
 */
internal class PilotInstallation(private val context: Context,
    private val io: JournalVerificationIo = JournalVerificationIo { }) {
    private val root get() = File(context.noBackupFilesDir.canonicalFile, "pilot_attendance")
    private val marker get() = File(root, "identity.bin")
    private val alias = "${context.packageName}.pilot_attendance.install.v1"
    companion object {
        private val monitor = Any()
        fun isPresent(context: Context): Boolean {
            val keys = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            return keys.containsAlias("${context.packageName}.pilot_attendance.install.v1") ||
                present(File(context.noBackupFilesDir, "pilot_attendance"))
        }
        private fun present(file: File): Boolean = try { Os.lstat(file.path); true }
            catch (e: android.system.ErrnoException) {
                if (e.errno != OsConstants.ENOENT) throw e
                false
            }
    }
    private fun supported() {
        val supportedPackage = context.packageName in setOf("com.example.chantipoint", "com.example.chantipoint.pilotvalidation") ||
            (BuildConfig.DEVELOPMENT_GEOFENCING_ENABLED && context.packageName == "com.example.chantipoint.geofencingdev")
        if (!BuildConfig.PILOT_ATTENDANCE_ENABLED ||
            context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE == 0 ||
            !supportedPackage) {
            problem("journal_illegal_transition")
        }
    }
    private fun keys() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    private fun key(): KeyStore.PrivateKeyEntry = keys().getEntry(alias, null)
        as? KeyStore.PrivateKeyEntry ?: problem("journal_missing_key")
    private fun signature(bytes: ByteArray): ByteArray = Signature.getInstance("SHA256withECDSA").run {
        initSign(key().privateKey); update(bytes); sign()
    }
    private fun verifySignature(bytes: ByteArray, signed: ByteArray) {
        if (!Signature.getInstance("SHA256withECDSA").run {
            initVerify(key().certificate.publicKey); update(bytes); verify(signed)
        }) problem("journal_authentication_failed")
    }
    private fun installId(): String {
        val challenge = ByteArray(32).also { SecureRandom().nextBytes(it) }
        verifySignature(challenge, signature(challenge))
        return sha256Hex(key().certificate.publicKey.encoded)
    }
    private fun files(directory: File): List<File> {
        if (!present(directory)) return emptyList()
        if (!directory.isDirectory || directory.canonicalFile != directory.absoluteFile) problem("journal_unreadable")
        val files = directory.listFiles()?.toList() ?: problem("journal_unreadable")
        if (files.size > 100 || files.any { !it.isFile || it.canonicalFile != it.absoluteFile }) problem("journal_unreadable")
        return files
    }
    private fun sync(directory: File) {
        val fd = Os.open(directory.path, OsConstants.O_RDONLY or OsConstants.O_NOFOLLOW, 0)
        try {
            if (!OsConstants.S_ISDIR(Os.fstat(fd).st_mode)) problem("journal_sync_failure")
            Os.fsync(fd)
        } finally { Os.close(fd) }
    }
    private fun ownName(binding: SlotBinding) = "slot_${binding.slotId}.bin"
    private fun attendanceFiles() = files(File(context.noBackupFilesDir.canonicalFile, "attendance_journal"))
        .filter { it.name != "journal.lock" }
    private fun inventory(binding: SlotBinding, fresh: Boolean) {
        if (files(context.filesDir.canonicalFile).any { it.name.startsWith("attendance_") }) problem("journal_unreadable")
        val attendance = attendanceFiles()
        val notes = files(File(context.noBackupFilesDir.canonicalFile, "session_note_operations"))
            .filter { it.name != "journal.lock" }
        val aliases = keys().aliases().toList()
        val noteKeys = aliases.filter { it.startsWith("${context.packageName}.session_note_operations.") }
        if (fresh) {
            if (attendance.isNotEmpty() || notes.isNotEmpty() || noteKeys.isNotEmpty() ||
                aliases.contains("${context.packageName}.attendance_journal.aes.v1")) problem("journal_unreadable")
        } else {
            if (attendance.map { it.name } != listOf(ownName(binding))) problem("journal_unreadable")
            if (EncryptedJournalStore(context).read(binding) == null) problem("journal_unreadable")
            val ownKey = "${context.packageName}.session_note_operations.${binding.slotId}.aes.v1"
            if (notes.any { it.name != ownName(binding) } || noteKeys.any { it != ownKey } ||
                notes.isEmpty() != noteKeys.isEmpty()) problem("journal_unreadable")
            if (notes.isNotEmpty()) {
                val bytes = EncryptedJournalStore(context, binding).read(binding) ?: problem("journal_unreadable")
                val header = StorageHeader.note(bytes, binding)
                if (header.command != null && (header.command["note_protocol"] as? NumberToken)?.raw != "2") problem("journal_unreadable")
            }
        }
    }
    private fun readMarker(): ByteArray {
        val stat = Os.lstat(marker.path)
        if (!OsConstants.S_ISREG(stat.st_mode) || stat.st_nlink != 1L || stat.st_size !in 1..8192) problem("journal_unreadable")
        val fd = Os.open(marker.path, OsConstants.O_RDONLY or OsConstants.O_NOFOLLOW, 0)
        try {
            val opened = Os.fstat(fd)
            if (opened.st_ino != stat.st_ino || opened.st_dev != stat.st_dev) problem("journal_revision_conflict")
            val bytes = FileInputStream(fd).use { input ->
                val output = ByteArrayOutputStream()
                val buffer = ByteArray(1024)
                while (true) {
                    val count = input.read(buffer); if (count < 0) break
                    if (output.size() + count > 8192) problem("journal_corrupt")
                    output.write(buffer, 0, count)
                }
                output.toByteArray()
            }
            val after = Os.lstat(marker.path)
            if (after.st_ino != stat.st_ino || after.st_dev != stat.st_dev || after.st_size != bytes.size.toLong()) problem("journal_revision_conflict")
            return bytes
        } finally { Os.close(fd) }
    }
    private fun phase(binding: SlotBinding): String {
        val (payload, signed) = DataInputStream(ByteArrayInputStream(readMarker())).use { input ->
            val size = input.readInt(); if (size !in 1..4096) problem("journal_corrupt")
            val payload = ByteArray(size).also(input::readFully)
            val count = input.readInt(); if (count !in 1..128) problem("journal_corrupt")
            val signed = ByteArray(count).also(input::readFully)
            if (input.read() != -1) problem("journal_corrupt")
            payload to signed
        }
        verifySignature(payload, signed)
        val data = migrationObject(payload)
        exactFields(data, setOf("pilot_version", "package_id", "install_id", "binding", "phase"))
        if ((data["pilot_version"] as? NumberToken)?.raw != "1" || data["package_id"] != context.packageName ||
            data["install_id"] != installId() || SlotBinding.parse(data["binding"]) != binding) problem("journal_identity_mismatch")
        return (data["phase"] as? String)?.also {
            if (it !in setOf("initializing", "ready")) problem("journal_corrupt")
        } ?: problem("journal_corrupt")
    }
    private fun writeMarker(binding: SlotBinding, phase: String) {
        val payload = JSONObject(linkedMapOf("pilot_version" to 1, "package_id" to context.packageName,
            "install_id" to installId(), "binding" to JSONObject(binding.toWire()), "phase" to phase)).toString().toByteArray()
        val signed = signature(payload)
        val bytes = ByteArrayOutputStream().also { buffer -> DataOutputStream(buffer).use {
            it.writeInt(payload.size); it.write(payload); it.writeInt(signed.size); it.write(signed)
        } }.toByteArray()
        val atomic = AtomicFile(marker)
        atomic.startWrite().use { stream ->
            stream.write(bytes); stream.flush(); stream.fd.sync()
            atomic.finishWrite(stream); sync(root)
        }
        if (files(root).any { it.name.endsWith(".new") || it.name.endsWith(".bak") } ||
            !MessageDigest.isEqual(bytes, readMarker())) problem("journal_storage_failure")
    }
    fun verify(binding: SlotBinding, publicKey: String, empty: ByteArray? = null): Map<String, Any> = synchronized(monitor) {
        supported()
        if (!Regex("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$").matches(binding.values[0])) problem("journal_identity_mismatch")
        val development = DevelopmentEnrollment(context)
        if (!isPresent(context) && development.hasRetainedEnrollment()) {
            // Compatibility is verification-only; preserve original signed metadata,
            // keys and all pending journals. Unknown development evidence denies.
            development.verify(binding, publicKey)
            return@synchronized mapOf("status" to "ready", "binding" to binding.toWire(), "mode" to "development")
        }
        if (development.hasRetainedEnrollment()) problem("journal_identity_mismatch")
        if (!present(root)) {
            if (empty == null || keys().containsAlias(alias)) problem("journal_unreadable")
            inventory(binding, true)
            if (!root.mkdir()) problem("journal_storage_failure")
        }
        if (files(root).any { it.name !in setOf("installation.lock", "identity.bin") }) problem("journal_unreadable")
        RandomAccessFile(File(root, "installation.lock"), "rw").use { lock -> lock.channel.use { channel -> channel.lock().use {
            sync(root.parentFile.parentFile ?: problem("journal_sync_failure")); sync(root.parentFile); sync(root)
            if (files(root).any { it.name !in setOf("installation.lock", "identity.bin") }) problem("journal_unreadable")
            if (!present(marker)) {
                if (empty == null || keys().containsAlias(alias)) problem("journal_unreadable")
                inventory(binding, true)
                KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").apply {
                    initialize(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY)
                        .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                        .setDigests(KeyProperties.DIGEST_SHA256).build())
                }.generateKeyPair()
                writeMarker(binding, "initializing")
                io.checkpoint("pilot_after_pin")
            }
            if (phase(binding) == "initializing") {
                if (empty == null) problem("journal_unreadable")
                val header = JournalHeader.inspect(empty, binding)
                if (header.phase != "empty" || header.revision != 1L || header.envelope["migration"] != null ||
                    header.envelope["write_may_have_started"] != false || header.confirmation != null ||
                    header.envelope["block"] != null) problem("journal_illegal_transition")
                if (attendanceFiles().isEmpty()) {
                    inventory(binding, true)
                    EncryptedJournalStore(context).compareAndSwap(binding, 0, null, empty)
                }
                inventory(binding, false)
                EncryptedJournalStore(context).verifyRecord(binding, empty)
                io.checkpoint("pilot_after_checkpoint")
                writeMarker(binding, "ready")
            }
            if (phase(binding) != "ready") problem("journal_unreadable")
            inventory(binding, false)
            mapOf("status" to "ready", "binding" to binding.toWire(), "mode" to "pilot")
        } } }
    }
}
