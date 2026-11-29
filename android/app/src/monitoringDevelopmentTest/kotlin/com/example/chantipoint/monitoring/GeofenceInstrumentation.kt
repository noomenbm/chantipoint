package com.example.chantipoint.monitoring

import android.app.Activity
import android.app.Instrumentation
import android.app.NotificationManager
import android.location.Location
import android.os.Bundle
import android.os.SystemClock
import com.example.chantipoint.BuildConfig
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
    private fun injected(id: String, transition: Int, location: Location?) = GeofenceRuntime.transition(targetContext, id, transition, location, source = "injected_test")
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
                "field_contracts" -> fieldContracts()
                "field_restart_prepare" -> { FieldTestRuntime.start(targetContext, point(false), 150); verify(FieldTestRuntime.snapshot(targetContext).getBoolean("registration_active_locally")) }
                "field_restart_recover" -> { val id = active().getString("registration_id"); verify(FieldTestRuntime.snapshot(targetContext).getBoolean("registration_active_locally")); verify(active().getString("registration_id") == id); GeofenceRuntime.reconcile(targetContext, null) }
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
                    val count = size(); injected(old, 2, point(true)); verify(size() == count)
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
    private fun fieldContracts() {
        GeofenceRuntime.reconcile(targetContext, null)
        repeat(3) { verify(!FieldTestRuntime.snapshot(targetContext).getBoolean("registration_active_locally")) }
        for (bad in listOf(point(false).apply { accuracy = 300f }, point(false).apply { elapsedRealtimeNanos = 1 })) {
            try { FieldTestRuntime.start(targetContext, bad, 100); error("Expected rejection") }
            catch (expected: IllegalStateException) { verify(expected.message == "gps_inconclusive") }
            verify(state().isNull("active"))
        }
        for (radius in listOf(100, 150)) {
            val fix = point(false)
            FieldTestRuntime.start(targetContext, fix, radius)
            verify(active().getInt("radius") == radius && active().getDouble("latitude") == fix.latitude && active().getDouble("longitude") == fix.longitude)
            verify(active().getBoolean("field_test") && active().getLong("expires_elapsed_ms") - SystemClock.elapsedRealtime() in 1700000..1800000)
            val id = active().getString("registration_id")
            SystemClock.sleep(10)
            injected(id, 2, point(true))
            val summary = FieldTestRuntime.snapshot(targetContext)
            verify(summary.getJSONObject("run").getDouble("registration_accuracy_meters") == 5.0)
            verify(!listOf("latitude", "longitude", "owner", "session", "registration_id").any { summary.toString().contains("\"$it\"") })
            verify(last().getString("source") == "injected_test" && last().isNull("callback_received_at"))
            val stale = point(false).apply { elapsedRealtimeNanos = active().getLong("registered_elapsed_nanos") - 1; time -= 180000 }
            injected(id, 1, stale)
            verify(last().getString("observation_type") == "unavailable" && !last().isNull("device_observed_at"))
            GeofenceRuntime.reconcile(targetContext, null)
            verify(state().isNull("active") && state().getBoolean("removal_confirmed"))
            val count = size(); injected(id, 1, point(false)); verify(size() == count)
        }
        FieldTestRuntime.start(targetContext, point(false), 100)
        val expired = state()
        expired.getJSONObject("active").put("expires_elapsed_ms", SystemClock.elapsedRealtime() - 1)
        GeofenceRuntime.save(targetContext, expired)
        verify(!FieldTestRuntime.snapshot(targetContext).getBoolean("registration_active_locally"))
        verify(last().getString("reason_code") == "registration_expired" && state().getBoolean("removal_confirmed"))
        FieldTestRuntime.start(targetContext, point(false), 100)
        val rebooted = state(); rebooted.getJSONObject("active").put("boot", -999); GeofenceRuntime.save(targetContext, rebooted)
        verify(!FieldTestRuntime.snapshot(targetContext).getBoolean("registration_active_locally"))
    }
    private fun contracts() {
        for (radius in listOf(100, 150)) {
            GeofenceRuntime.reconcile(targetContext, registration(radius))
            verify(active().getInt("radius") == radius)
            val id = active().getString("registration_id")
            SystemClock.sleep(10)
            val outside = point(true)
            injected(id, 2, outside)
            verify(last().getString("observation_type") == "geofence_exit" && last().getBoolean("credible"))
            val manager = targetContext.getSystemService(android.content.Context.NOTIFICATION_SERVICE) as NotificationManager
            if (android.os.Build.VERSION.SDK_INT < 33 || targetContext.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED) {
                verify(manager.activeNotifications.any { it.notification.extras.getString(android.app.Notification.EXTRA_TITLE) == "Localisation du chantier à vérifier" })
            }
            verify(last().getString("observation_time_kind") == "trigger_location_sample" && last().isNull("server_received_at"))
            val count = size(); injected(id, 2, outside); verify(size() == count)
            SystemClock.sleep(10)
            injected(id, 1, point(false))
            verify(last().getString("observation_type") == "geofence_enter" && last().getBoolean("credible"))
            SystemClock.sleep(10)
            injected(id, 2, point(false).apply { latitude = 45.5011 })
            verify(last().getBoolean("credible") == (radius == 100)) // About 122 m, with 5 m uncertainty.
            SystemClock.sleep(10)
            injected(id, 1, point(false))
            val delayed = point(true).apply { elapsedRealtimeNanos = active().getLong("registered_elapsed_nanos") - 1 }
            injected(id, 2, delayed)
            verify(last().getString("observation_type") == "unavailable")
            injected(id, 2, point(true).apply { accuracy = 300f })
            verify(!last().getBoolean("credible"))
            verify(active().getString("registration_id") == id) // Never closes attendance/session.
            GeofenceRuntime.reconcile(targetContext, null)
            val stopped = size(); injected(id, 1, point(false)); verify(size() == stopped && state().isNull("active"))
        }
        GeofenceRuntime.reconcile(targetContext, registration())
        val old = active().getString("registration_id")
        GeofenceRuntime.reconcile(targetContext, registration(150, "1".repeat(64), "00000000-0000-4000-8000-000000000002"))
        val count = size(); injected(old, 2, point(true)); verify(size() == count)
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
            if (BuildConfig.GEOFENCING_FIELD_TEST) FieldTestRuntime.start(targetContext, point(false), radius)
            else GeofenceRuntime.reconcile(targetContext, registration(radius))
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
            if (BuildConfig.GEOFENCING_FIELD_TEST) {
                val evidence = FieldTestRuntime.snapshot(targetContext).getJSONArray("events")
                verify((0 until evidence.length()).count { evidence.getJSONObject(it).optString("source") == "platform_callback" } >= 2)
                verify((0 until evidence.length()).filter { evidence.getJSONObject(it).optString("source") == "platform_callback" }
                    .all { evidence.getJSONObject(it).optBoolean("is_mock") && !evidence.getJSONObject(it).isNull("callback_received_at") })
            }
        } finally {
            GeofenceRuntime.reconcile(targetContext, null)
            Tasks.await(fused.setMockMode(false), 15, TimeUnit.SECONDS)
        }
    }
}
