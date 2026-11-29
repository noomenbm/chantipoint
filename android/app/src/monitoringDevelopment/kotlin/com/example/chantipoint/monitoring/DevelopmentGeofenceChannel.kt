package com.example.chantipoint.monitoring

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import androidx.core.content.ContextCompat
import com.example.chantipoint.BuildConfig
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.tasks.Tasks
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Only compiled into the opt-in .geofencingdev DEBUG package. No Auth tokens,
 * backend writer, automatic checkout, timers or GPS polling in this component. */
class DevelopmentGeofenceChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "chantipoint/development_geofencing")
    private val field = if (BuildConfig.GEOFENCING_FIELD_TEST) FieldTestChannel(context as Activity, messenger) else null
    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "reconcile" || BuildConfig.GEOFENCING_FIELD_TEST) result.notImplemented()
            else GeofenceRuntime.worker.execute {
                try {
                    val args = call.arguments as Map<*, *>
                    val registration = (args["registration"] as? Map<*, *>)?.let { JSONObject(it) }
                    GeofenceRuntime.reconcile(context, registration, args["reason"] as? String)
                    val registered = !GeofenceRuntime.read(context).isNull("active")
                    Handler(Looper.getMainLooper()).post { result.success(registered) }
                } catch (_: Exception) {
                    GeofenceRuntime.emergencyStop(context)
                    Handler(Looper.getMainLooper()).post { result.error("monitoring_unavailable", "Development monitoring unavailable", null) }
                }
            }
        }
    }
    fun resume() { field?.resume(); GeofenceRuntime.worker.execute { try { GeofenceRuntime.checkAvailability(context) } catch (_: Exception) {} } }
    fun pause() { field?.pause() }
    // Activity teardown does not end an active background registration.
    fun close() { field?.close(); channel.setMethodCallHandler(null) }
}

class WorksiteGeofenceReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!BuildConfig.DEVELOPMENT_GEOFENCING_ENABLED) return
        val receivedAt = System.currentTimeMillis()
        val pending = goAsync()
        GeofenceRuntime.worker.execute {
            try {
                val event = GeofencingEvent.fromIntent(intent) ?: return@execute
                if (event.hasError()) GeofenceRuntime.unavailable(context, "geofencing_service_error", receivedAt, "platform_callback")
                else for (fence in event.triggeringGeofences.orEmpty()) {
                    GeofenceRuntime.transition(context, fence.requestId, event.geofenceTransition, event.triggeringLocation, receivedAt)
                }
            } catch (_: Exception) {
                // Corrupt/missing encrypted state fails closed; never overwrite it.
                GeofenceRuntime.emergencyStop(context)
            } finally { pending.finish() }
        }
    }
}

object GeofenceRuntime {
    val worker = Executors.newSingleThreadExecutor()
    private const val channelId = "development_worksite_evidence"
    private const val noticeId = 31001
    private const val lifetimeMs = 12L * 60 * 60 * 1000
    private fun requireDevelopment(context: Context) {
        check(BuildConfig.DEBUG && BuildConfig.DEVELOPMENT_GEOFENCING_ENABLED && context.packageName.endsWith(".geofencingdev"))
    }
    private fun now() = System.currentTimeMillis()
    private fun stamp(value: Long): String = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.ROOT)
        .apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date(value))
    private fun boot(context: Context) = Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1)
    private fun intent(context: Context): PendingIntent = PendingIntent.getBroadcast(context, 310,
        Intent(context, WorksiteGeofenceReceiver::class.java).setAction("com.example.chantipoint.DEVELOPMENT_GEOFENCE"),
        PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
    private fun permission(context: Context, name: String) = ContextCompat.checkSelfPermission(context, name) == PackageManager.PERMISSION_GRANTED
    internal fun problem(context: Context): String? = when {
        !permission(context, Manifest.permission.ACCESS_FINE_LOCATION) -> "precise_permission_missing"
        Build.VERSION.SDK_INT >= 29 && !permission(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION) -> "background_permission_missing"
        !(context.getSystemService(Context.LOCATION_SERVICE) as LocationManager).let {
            if (Build.VERSION.SDK_INT >= 28) it.isLocationEnabled else it.isProviderEnabled(LocationManager.GPS_PROVIDER)
        } -> "location_services_disabled"
        else -> null
    }

    private fun key(context: Context): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val alias = "chantipoint.development.geofence.v1"
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        check(!File(context.noBackupFilesDir, "development-geofence.enc").exists())
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
    }
    @Synchronized fun read(context: Context): JSONObject {
        requireDevelopment(context)
        val file = AtomicFile(File(context.noBackupFilesDir, "development-geofence.enc"))
        if (!file.baseFile.exists() && !File(file.baseFile.path + ".bak").exists()) {
            return JSONObject().put("version", 1).put("active", JSONObject.NULL).put("events", JSONArray())
        }
        val bytes = file.openRead().use { it.readBytes() }
        check(bytes.size in 29..524288)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(context), GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
        val data = JSONObject(String(cipher.doFinal(bytes.copyOfRange(12, bytes.size)), Charsets.UTF_8))
        check(data.getInt("version") == 1)
        return data
    }
    internal fun save(context: Context, state: JSONObject) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key(context)) }
        val bytes = cipher.iv + cipher.doFinal(state.toString().toByteArray(Charsets.UTF_8))
        val file = AtomicFile(File(context.noBackupFilesDir, "development-geofence.enc"))
        val output = file.startWrite()
        try { output.write(bytes); file.finishWrite(output) }
        catch (failure: Exception) { file.failWrite(output); throw failure }
    }
    private fun event(state: JSONObject, active: JSONObject?, type: String, reason: String,
                      location: Location? = null, credible: Boolean = false, receivedAt: Long = now(), source: String = "system", sampleTimeMillis: Long? = null) {
        val events = state.getJSONArray("events")
        // Local development evidence buffer only; never the attendance journal.
        if (events.length() >= 256) events.remove(0)
        events.put(JSONObject().put("id", UUID.randomUUID().toString())
            .put("owner", active?.optString("owner") ?: JSONObject.NULL)
            .put("work_session_id", active?.optString("session") ?: JSONObject.NULL)
            .put("registration_id", active?.optString("registration_id") ?: JSONObject.NULL)
            .put("event_type", if (type.startsWith("geofence_")) "location_observation" else "monitoring_status")
            .put("observation_type", if (type == "registered") JSONObject.NULL else type).put("source", source)
            .put("reason_code", reason).put("credible", credible)
            .put("device_observed_at", (sampleTimeMillis ?: location?.time)?.let { stamp(it) } ?: JSONObject.NULL)
            .put("observation_time_kind", if (location == null && sampleTimeMillis == null) "unknown" else "trigger_location_sample")
            .put("callback_received_at", if (source == "platform_callback") stamp(receivedAt) else JSONObject.NULL).put("processed_at", stamp(now()))
            .put("server_received_at", JSONObject.NULL)
            .put("provider", "geofence")
            .put("is_mock", location?.let { if (Build.VERSION.SDK_INT >= 31) it.isMock else it.isFromMockProvider } ?: JSONObject.NULL)
            .put("latitude", location?.latitude ?: JSONObject.NULL).put("longitude", location?.longitude ?: JSONObject.NULL)
            .put("accuracy_meters", location?.let { if (it.hasAccuracy()) it.accuracy else null } ?: JSONObject.NULL)
            .put("geofence_radius_meters", active?.optInt("radius") ?: JSONObject.NULL))
    }
    private fun remove(context: Context): Boolean {
        val removed = try { Tasks.await(LocationServices.getGeofencingClient(context).removeGeofences(intent(context)), 20, TimeUnit.SECONDS); true }
        catch (_: Exception) { false } // Logical invalidation precedes best-effort OS cleanup.
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(noticeId)
        return removed
    }
    fun emergencyStop(context: Context) { remove(context) }
    @Synchronized fun reconcile(context: Context, registration: JSONObject?, reason: String? = null, fieldTest: Boolean = false) {
        requireDevelopment(context)
        check(reason == null || reason == "check_in_evidence_unavailable")
        if (registration != null) check(registration.keys().asSequence().toSet() ==
            setOf("owner", "session", "latitude", "longitude", "accuracy", "radius"))
        val state = read(context)
        val previous = state.optJSONObject("active")
        if (previous != null) event(state, previous, "stopped", "explicit_or_replaced")
        state.put("active", JSONObject.NULL)
        save(context, state) // Fence queued callbacks BEFORE waiting for Play services.
        state.put("removal_confirmed", remove(context))
        save(context, state)
        if (registration == null || reason != null) {
            if (reason != null) { event(state, registration, "unavailable", reason); save(context, state) }
            return
        }
        val owner = registration.getString("owner")
        check(owner.matches(Regex("[0-9a-f]{64}")))
        UUID.fromString(registration.getString("session"))
        val lat = registration.getDouble("latitude"); val lon = registration.getDouble("longitude")
        val radius = registration.getInt("radius"); val accuracy = registration.getDouble("accuracy")
        check(lat.isFinite() && lon.isFinite() && lat in -90.0..90.0 && lon in -180.0..180.0)
        check(radius in setOf(100, 150) && accuracy.isFinite() && accuracy > 0 && accuracy <= radius / 2.0)
        val unavailable = problem(context)
        if (unavailable != null || boot(context) < 0) {
            event(state, registration, "unavailable", unavailable ?: "boot_identity_unavailable"); save(context, state); return
        }
        val id = UUID.randomUUID().toString()
        val active = JSONObject(registration.toString()).put("registration_id", id)
            .put("field_test", fieldTest)
            .put("registered_elapsed_nanos", SystemClock.elapsedRealtimeNanos())
            .put("boot", boot(context)).put("last_sample_nanos", 0L).put("last_transition", 0)
            .put("expires_elapsed_ms", SystemClock.elapsedRealtime() + if (fieldTest) FieldTestRuntime.lifetimeMs else lifetimeMs)
        val fence = Geofence.Builder().setRequestId(id).setCircularRegion(lat, lon, radius.toFloat())
            .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_EXIT or Geofence.GEOFENCE_TRANSITION_ENTER)
            .setNotificationResponsiveness(60000).setExpirationDuration(if (fieldTest) FieldTestRuntime.lifetimeMs else lifetimeMs).build()
        try {
            val request = GeofencingRequest.Builder().setInitialTrigger(0).addGeofence(fence).build()
            Tasks.await(LocationServices.getGeofencingClient(context).addGeofences(request, intent(context)), 20, TimeUnit.SECONDS)
            state.put("active", active)
            event(state, active, "registered", "monitoring_registered")
        } catch (_: Exception) { event(state, registration, "unavailable", "registration_failed") }
        save(context, state)
    }
    @Synchronized fun unavailable(context: Context, reason: String, receivedAt: Long = now(), source: String = "system") {
        requireDevelopment(context)
        val state = read(context); val active = state.optJSONObject("active") ?: return
        event(state, active, "unavailable", reason, receivedAt = receivedAt, source = source)
        state.put("active", JSONObject.NULL); save(context, state)
        state.put("removal_confirmed", remove(context)); save(context, state)
    }
    @Synchronized fun checkAvailability(context: Context) {
        requireDevelopment(context)
        val state = read(context); val active = state.optJSONObject("active") ?: return
        val error = problem(context) ?: if (active.getInt("boot") != boot(context) ||
            SystemClock.elapsedRealtime() >= active.getLong("expires_elapsed_ms")) "registration_expired" else null
        if (error != null) unavailable(context, error)
    }
    @Synchronized fun transition(context: Context, id: String, transition: Int, location: Location?, receivedAt: Long = now(), source: String = "platform_callback") {
        requireDevelopment(context)
        check(source in setOf("platform_callback", "injected_test"))
        checkAvailability(context)
        val state = read(context); val active = state.optJSONObject("active") ?: return
        if (id != active.getString("registration_id") || transition !in setOf(1, 2)) return
        val elapsed = location?.elapsedRealtimeNanos ?: 0L
        val age = SystemClock.elapsedRealtimeNanos() - elapsed
        if (location == null || !location.latitude.isFinite() || !location.longitude.isFinite() ||
            location.latitude !in -90.0..90.0 || location.longitude !in -180.0..180.0 ||
            elapsed < active.getLong("registered_elapsed_nanos") || age < 0 || age > 120000000000L) {
            event(state, active, "unavailable", "stale_or_missing_trigger_location", receivedAt = receivedAt, source = source,
                sampleTimeMillis = location?.time?.takeIf { it > 0 }); save(context, state); return
        }
        if (elapsed <= active.getLong("last_sample_nanos") || transition == active.getInt("last_transition")) return
        val distance = FloatArray(1)
        Location.distanceBetween(active.getDouble("latitude"), active.getDouble("longitude"), location.latitude, location.longitude, distance)
        val radius = active.getInt("radius")
        val accurate = location.hasAccuracy() && location.accuracy.isFinite() && location.accuracy > 0 && location.accuracy <= radius / 2f
        val credible = accurate && if (transition == Geofence.GEOFENCE_TRANSITION_EXIT)
            distance[0] - location.accuracy > radius else distance[0] + location.accuracy < radius
        active.put("last_sample_nanos", elapsed).put("last_transition", transition)
        event(state, active, if (transition == 2) "geofence_exit" else "geofence_enter", "platform_transition", location, credible, receivedAt, source)
        save(context, state)
        if (transition == 1) (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(noticeId)
        else if (credible) notifyDeparture(context)
    }
    private fun notifyDeparture(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if ((Build.VERSION.SDK_INT >= 33 && !permission(context, Manifest.permission.POST_NOTIFICATIONS)) || !manager.areNotificationsEnabled()) return
        try {
            if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(NotificationChannel(channelId, "Vérification chantier (développement)", NotificationManager.IMPORTANCE_DEFAULT))
            val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channelId) else Notification.Builder(context)
            manager.notify(noticeId, builder.setSmallIcon(android.R.drawable.ic_dialog_map)
                .setContentTitle("Localisation du chantier à vérifier")
                .setContentText("Une sortie de zone a été observée. Votre session reste active.")
                .setVisibility(Notification.VISIBILITY_PRIVATE).setAutoCancel(true).build())
        } catch (_: Exception) { /* Notification failure never changes attendance. */ }
    }
}
