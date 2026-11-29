package com.example.chantipoint.monitoring

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import androidx.core.location.LocationManagerCompat
import com.example.chantipoint.BuildConfig
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import com.google.android.gms.tasks.Tasks
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.TimeUnit

/** Dedicated no-backend entry point. No timers, polling, account or attendance access. */
class FieldTestChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "chantipoint/geofence_field_test")
    @Volatile private var foreground = false
    @Volatile private var generation = 0
    @Volatile private var acquisition: CancellationTokenSource? = null
    init {
        channel.setMethodCallHandler { call, reply ->
            if (!BuildConfig.DEBUG || !BuildConfig.GEOFENCING_FIELD_TEST) { reply.notImplemented(); return@setMethodCallHandler }
            if (call.method == "settings") {
                if (!foreground) { reply.error("not_foreground", "Test indisponible", null); return@setMethodCallHandler }
                activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}")))
                reply.success(null); return@setMethodCallHandler
            }
            if (call.method !in setOf("status", "locate", "start", "stop")) { reply.notImplemented(); return@setMethodCallHandler }
            val requestedGeneration = generation
            if (call.method == "stop") { generation++; acquisition?.cancel() }
            GeofenceRuntime.worker.execute {
                try {
                    when (call.method) {
                        "start", "locate" -> {
                            check(foreground && generation == requestedGeneration) { "not_foreground" }
                            val radius = (call.arguments as? Map<*, *>)?.get("radius") as? Int ?: error("invalid_radius")
                            check(radius in setOf(100, 150)) { "invalid_radius" }
                            if (call.method == "start") {
                                check(GeofenceRuntime.read(activity).isNull("active")) { "already_active" }
                                check(GeofenceRuntime.problem(activity) == null) { GeofenceRuntime.problem(activity) ?: "unavailable" }
                            }
                            check(activity.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) { "precise_permission_missing" }
                            val token = CancellationTokenSource(); acquisition = token
                            try {
                                check(foreground && generation == requestedGeneration) { "acquisition_interrupted" }
                                val request = CurrentLocationRequest.Builder().setPriority(Priority.PRIORITY_HIGH_ACCURACY)
                                    .setMaxUpdateAgeMillis(0).setDurationMillis(15000).build()
                                val fix = Tasks.await(LocationServices.getFusedLocationProviderClient(activity)
                                    .getCurrentLocation(request, token.token), 20, TimeUnit.SECONDS)
                                check(foreground && generation == requestedGeneration) { "acquisition_interrupted" }
                                FieldTestRuntime.inspectFix(activity, fix, radius)
                                if (call.method == "start") {
                                    FieldTestRuntime.start(activity, fix!!, radius)
                                    // Backgrounding during registration cancels this not-yet-confirmed start.
                                    if (!foreground || generation != requestedGeneration) {
                                        GeofenceRuntime.reconcile(activity, null)
                                        error("acquisition_interrupted")
                                    }
                                }
                            } finally { token.cancel(); acquisition = null }
                        }
                        "stop" -> GeofenceRuntime.reconcile(activity, null)
                    }
                    val summary = FieldTestRuntime.snapshot(activity).toString()
                    Handler(Looper.getMainLooper()).post { reply.success(summary) }
                } catch (failure: Exception) {
                    val reason = failure.message?.takeIf { it in FieldTestRuntime.reasons } ?: "location_or_storage_unavailable"
                    try { FieldTestRuntime.failure(activity, reason) } catch (_: Exception) { GeofenceRuntime.emergencyStop(activity) }
                    Handler(Looper.getMainLooper()).post { reply.error(reason, "Test indisponible ou inconclusif", null) }
                }
            }
        }
    }
    fun resume() { foreground = true }
    fun pause() { foreground = false; generation++; acquisition?.cancel() }
    fun close() { pause(); channel.setMethodCallHandler(null) }
}

object FieldTestRuntime {
    const val lifetimeMs = 30L * 60 * 1000
    val reasons = setOf("not_foreground", "invalid_radius", "already_active", "precise_permission_missing",
        "background_permission_missing", "location_services_disabled", "acquisition_interrupted", "gps_inconclusive")
    private fun mock(location: Location) = if (Build.VERSION.SDK_INT >= 31) location.isMock else location.isFromMockProvider
    fun inspectFix(context: Context, location: Location?, radius: Int) = synchronized(GeofenceRuntime) {
        val age = location?.let { SystemClock.elapsedRealtimeNanos() - it.elapsedRealtimeNanos } ?: -1
        val usable = location != null && location.latitude.isFinite() && location.longitude.isFinite() &&
            location.latitude in -90.0..90.0 && location.longitude in -180.0..180.0 &&
            location.hasAccuracy() && location.accuracy.isFinite() && location.accuracy > 0 &&
            location.accuracy <= radius / 2f && age in 0..30000000000L
        val state = GeofenceRuntime.read(context)
        state.put("field_fix", JSONObject().put("accuracy_meters", location?.let { if (it.hasAccuracy() && it.accuracy.isFinite()) it.accuracy else null } ?: JSONObject.NULL)
            .put("sample_time_millis", location?.time ?: JSONObject.NULL).put("usable", usable)
            .put("is_mock", location?.let { mock(it) } ?: JSONObject.NULL))
        if (usable) state.put("field_failure", JSONObject.NULL)
        GeofenceRuntime.save(context, state)
        check(usable) { "gps_inconclusive" }
    }
    fun start(context: Context, location: Location, radius: Int) = synchronized(GeofenceRuntime) {
        check(GeofenceRuntime.read(context).isNull("active")) { "already_active" }
        check(radius in setOf(100, 150)) { "invalid_radius" }
        inspectFix(context, location, radius)
        val registration = JSONObject().put("owner", "f".repeat(64)).put("session", UUID.randomUUID().toString())
            .put("latitude", location.latitude).put("longitude", location.longitude)
            .put("accuracy", location.accuracy.toDouble()).put("radius", radius)
        GeofenceRuntime.reconcile(context, registration, fieldTest = true)
        val state = GeofenceRuntime.read(context)
        val active = state.optJSONObject("active")
        state.put("field_run", JSONObject().put("registration_id", active?.getString("registration_id") ?: JSONObject.NULL)
            .put("radius_meters", radius).put("registration_accuracy_meters", location.accuracy.toDouble())
            .put("started_at_millis", System.currentTimeMillis()).put("expires_at_millis", System.currentTimeMillis() + lifetimeMs)
            .put("center_is_mock", mock(location)))
        state.put("field_failure", if (active == null) "registration_failed" else JSONObject.NULL)
        GeofenceRuntime.save(context, state)
    }
    fun failure(context: Context, reason: String) = synchronized(GeofenceRuntime) {
        val state = GeofenceRuntime.read(context); state.put("field_failure", reason); GeofenceRuntime.save(context, state)
    }
    /** Strict allowlist: neither display nor clipboard receives coordinates, owner/session IDs or keys. */
    fun snapshot(context: Context): JSONObject = synchronized(GeofenceRuntime) {
        GeofenceRuntime.checkAvailability(context)
        val state = GeofenceRuntime.read(context)
        val active = state.optJSONObject("active")
        val run = state.optJSONObject("field_run")
        val events = JSONArray()
        val all = state.getJSONArray("events")
        if (run != null && !run.isNull("registration_id")) for (index in 0 until all.length()) {
            val item = all.getJSONObject(index)
            if (item.optString("registration_id") != run.getString("registration_id")) continue
            val safe = JSONObject()
            for (key in listOf("event_type", "observation_type", "source", "reason_code", "credible", "device_observed_at",
                "observation_time_kind", "callback_received_at", "processed_at", "is_mock", "accuracy_meters", "geofence_radius_meters")) {
                safe.put(key, item.opt(key) ?: JSONObject.NULL)
            }
            events.put(safe)
        }
        fun granted(name: String) = context.checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED
        val result = JSONObject().put("format", "ChantiPoint-field-test-v1").put("android_api", Build.VERSION.SDK_INT)
            .put("device_model", Build.MODEL).put("generated_at_millis", System.currentTimeMillis())
            .put("precise_permission", granted(Manifest.permission.ACCESS_FINE_LOCATION))
            .put("background_permission", Build.VERSION.SDK_INT < 29 || granted(Manifest.permission.ACCESS_BACKGROUND_LOCATION))
            .put("notification_permission", Build.VERSION.SDK_INT < 33 || granted(Manifest.permission.POST_NOTIFICATIONS))
            .put("location_services", LocationManagerCompat.isLocationEnabled(context.getSystemService(Context.LOCATION_SERVICE) as LocationManager))
            .put("registration_active_locally", active != null && active.optBoolean("field_test"))
            .put("removal_confirmed", state.opt("removal_confirmed") ?: JSONObject.NULL)
            .put("problem", GeofenceRuntime.problem(context) ?: JSONObject.NULL)
            .put("last_failure", state.opt("field_failure") ?: JSONObject.NULL)
            .put("last_fix", state.opt("field_fix") ?: JSONObject.NULL).put("events", events)
        val safeRun = JSONObject()
        if (run != null) for (key in listOf("radius_meters", "registration_accuracy_meters", "started_at_millis", "expires_at_millis", "center_is_mock")) {
            safeRun.put(key, run.opt(key) ?: JSONObject.NULL)
        }
        result.put("run", safeRun)
    }
}
