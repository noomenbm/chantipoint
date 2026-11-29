package com.example.chantipoint.monitoring

import android.app.Activity
import android.app.Instrumentation
import android.app.NotificationManager
import android.location.Location
import android.os.Bundle
import android.os.SystemClock
import com.google.android.gms.location.LocationServices
import com.google.android.gms.tasks.Tasks
import org.json.JSONObject
import java.io.File
import java.util.concurrent.TimeUnit

/** Fictional isolated emulator fixtures. No hosted URL, identity or attendance RPC. */
class GeofenceInstrumentation : Instrumentation() {
    private var scenario = "contracts"
    private var cases = 0
    override fun onCreate(arguments: Bundle?) { super.onCreate(arguments); scenario = arguments?.getString("scenario") ?: "contracts"; start() }
    private fun verify(value: Boolean) { check(value) { "geofence_case_${cases + 1}" }; cases++ }
    private fun registration(radius: Int = 100, owner: String = "0".repeat(64), session: String = "00000000-0000-4000-8000-000000000001") =
        JSONObject().put("owner", owner).put("session", session).put("latitude", 45.5).put("longitude", -73.5).put("accuracy", 5).put("radius", radius)
    private fun point(outside: Boolean) = Location("test").apply {
        latitude = if (outside) 45.506 else 45.5; longitude = -73.5; accuracy = 5f
        time = System.currentTimeMillis(); elapsedRealtimeNanos = SystemClock.elapsedRealtimeNanos()
    }
    private fun state() = GeofenceRuntime.read(targetContext)
    private fun active() = state().getJSONObject("active")
    private fun size() = state().getJSONArray("events").length()
    private fun last() = state().getJSONArray("events").let { it.getJSONObject(it.length() - 1) }
    override fun onStart() {
        val result = Bundle()
        try {
            check(targetContext.packageName == "com.example.chantipoint.geofencingdev")
            check(android.os.Build.FINGERPRINT.contains("generic") || android.os.Build.MODEL.contains("sdk")) { "Emulator only" }
            when (scenario) {
                "contracts" -> contracts()
                "no_permission", "no_services" -> {
                    GeofenceRuntime.reconcile(targetContext, registration())
                    verify(state().isNull("active"))
                    verify(last().getString("reason_code") == if (scenario == "no_permission") "background_permission_missing" else "location_services_disabled")
                    verify(last().getString("observation_type") == "unavailable")
                }
                "restart_prepare" -> { GeofenceRuntime.reconcile(targetContext, registration()); verify(!state().isNull("active")) }
                "restart_recover" -> {
                    val old = active().getString("registration_id")
                    GeofenceRuntime.reconcile(targetContext, null) // Same launch fence as Dart composition.
                    GeofenceRuntime.reconcile(targetContext, registration())
                    verify(active().getString("registration_id") != old)
                    val count = size(); GeofenceRuntime.transition(targetContext, old, 2, point(true)); verify(size() == count)
                    GeofenceRuntime.reconcile(targetContext, null)
                }
                "movement100" -> movement(100)
                "movement150" -> movement(150)
                else -> error("Unknown fixture")
            }
            result.putInt("cases", cases); result.putString("result", "passed")
            finish(Activity.RESULT_OK, result)
        } catch (error: Throwable) {
            // Fixed stage labels only; no coordinates, identifiers, keys or records.
            result.putInt("cases", cases); result.putString("result", error.message?.takeIf { it.startsWith("geofence_case_") } ?: "fixture_failed")
            finish(Activity.RESULT_CANCELED, result)
        }
    }
    private fun contracts() {
        for (radius in listOf(100, 150)) {
            GeofenceRuntime.reconcile(targetContext, registration(radius))
            verify(active().getInt("radius") == radius)
            val id = active().getString("registration_id")
            SystemClock.sleep(10)
            val outside = point(true)
            GeofenceRuntime.transition(targetContext, id, 2, outside)
            verify(last().getString("observation_type") == "geofence_exit" && last().getBoolean("credible"))
            val manager = targetContext.getSystemService(android.content.Context.NOTIFICATION_SERVICE) as NotificationManager
            if (android.os.Build.VERSION.SDK_INT < 33 || targetContext.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED) {
                verify(manager.activeNotifications.any { it.notification.extras.getString(android.app.Notification.EXTRA_TITLE) == "Localisation du chantier à vérifier" })
            }
            verify(last().getString("observation_time_kind") == "trigger_location_sample" && last().isNull("server_received_at"))
            val count = size(); GeofenceRuntime.transition(targetContext, id, 2, outside); verify(size() == count)
            SystemClock.sleep(10)
            GeofenceRuntime.transition(targetContext, id, 1, point(false))
            verify(last().getString("observation_type") == "geofence_enter" && last().getBoolean("credible"))
            SystemClock.sleep(10)
            GeofenceRuntime.transition(targetContext, id, 2, point(false).apply { latitude = 45.5011 })
            verify(last().getBoolean("credible") == (radius == 100)) // About 122 m, with 5 m uncertainty.
            SystemClock.sleep(10)
            GeofenceRuntime.transition(targetContext, id, 1, point(false))
            val delayed = point(true).apply { elapsedRealtimeNanos = active().getLong("registered_elapsed_nanos") - 1 }
            GeofenceRuntime.transition(targetContext, id, 2, delayed)
            verify(last().getString("observation_type") == "unavailable")
            GeofenceRuntime.transition(targetContext, id, 2, point(true).apply { accuracy = 300f })
            verify(!last().getBoolean("credible"))
            verify(active().getString("registration_id") == id) // Never closes attendance/session.
            GeofenceRuntime.reconcile(targetContext, null)
            val stopped = size(); GeofenceRuntime.transition(targetContext, id, 1, point(false)); verify(size() == stopped && state().isNull("active"))
        }
        GeofenceRuntime.reconcile(targetContext, registration())
        val old = active().getString("registration_id")
        GeofenceRuntime.reconcile(targetContext, registration(150, "1".repeat(64), "00000000-0000-4000-8000-000000000002"))
        val count = size(); GeofenceRuntime.transition(targetContext, old, 2, point(true)); verify(size() == count)
        verify(active().getString("owner") == "1".repeat(64))
        val encrypted = File(targetContext.noBackupFilesDir, "development-geofence.enc").readBytes().toString(Charsets.ISO_8859_1)
        verify(!encrypted.contains("registration_id") && !encrypted.contains("1".repeat(64)))
        GeofenceRuntime.unavailable(targetContext, "geofencing_service_error")
        verify(state().isNull("active") && last().getString("observation_type") == "unavailable")
    }
    private fun movement(radius: Int) {
        val fused = LocationServices.getFusedLocationProviderClient(targetContext)
        Tasks.await(fused.setMockMode(true), 15, TimeUnit.SECONDS)
        try {
            repeat(3) { Tasks.await(fused.setMockLocation(point(false)), 10, TimeUnit.SECONDS); SystemClock.sleep(500) }
            GeofenceRuntime.reconcile(targetContext, registration(radius))
            val id = active().getString("registration_id")
            repeat(3) { Tasks.await(fused.setMockLocation(point(false)), 10, TimeUnit.SECONDS); SystemClock.sleep(500) }
            fun saw(type: String): Boolean {
                val events = state().getJSONArray("events")
                return (0 until events.length()).any { events.getJSONObject(it).let { e -> e.optString("registration_id") == id && e.optString("observation_type") == type } }
            }
            fun move(outside: Boolean, type: String) {
                val limit = SystemClock.elapsedRealtime() + 100000
                while (SystemClock.elapsedRealtime() < limit && !saw(type)) {
                    Tasks.await(fused.setMockLocation(point(outside)), 10, TimeUnit.SECONDS)
                    SystemClock.sleep(2000)
                }
                verify(saw(type))
            }
            move(true, "geofence_exit")
            move(false, "geofence_enter")
            verify(!state().isNull("active"))
        } finally {
            GeofenceRuntime.reconcile(targetContext, null)
            Tasks.await(fused.setMockMode(false), 15, TimeUnit.SECONDS)
        }
    }
}
