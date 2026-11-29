import java.io.File
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Opt-in fictional runtime harnesses; no normal application activation.
val journalValidation = providers.gradleProperty("journalValidation").orNull == "true"
val locationValidation = providers.gradleProperty("locationValidation").orNull == "true"
val enrollmentValidation = providers.gradleProperty("enrollmentValidation").orNull == "true"
val activationUtility = providers.gradleProperty("activationUtility").orNull == "true"
val pilotAttendance = providers.gradleProperty("pilotAttendance").orNull == "true"
val pilotValidation = providers.gradleProperty("pilotValidation").orNull == "true"
val developmentGeofencing = providers.gradleProperty("developmentGeofencing").orNull == "true"
val geofencingFieldTest = providers.gradleProperty("geofencingFieldTest").orNull == "true"
check(!geofencingFieldTest || (developmentGeofencing && !pilotAttendance))
check(listOf(journalValidation, locationValidation, enrollmentValidation, pilotValidation).count { it } <= 1)
check(!developmentGeofencing || !(journalValidation || locationValidation || enrollmentValidation || pilotValidation || activationUtility))

// Debug pilot updates retain the existing certificate. Release signing must be
// deliberately configured with an external properties file; never fall back to debug.
val signingPath = providers.gradleProperty("releaseSigningProperties").orNull
    ?: System.getenv("CHANTIPOINT_RELEASE_SIGNING_PROPERTIES")
val privateSigning = signingPath?.let { path ->
    val source = File(path).canonicalFile
    check(source.isFile && !source.toPath().startsWith(rootDir.parentFile.canonicalFile.toPath())) {
        "Release signing properties must exist outside the repository"
    }
    Properties().apply { source.inputStream().use { load(it) } }.also { properties ->
        for (field in listOf("storeFile", "storePassword", "keyAlias", "keyPassword")) {
            check(!properties.getProperty(field).isNullOrBlank()) { "Incomplete external release signing configuration" }
        }
        val store = File(properties.getProperty("storeFile"))
        check(store.isAbsolute && store.isFile && !store.canonicalFile.toPath().startsWith(rootDir.parentFile.canonicalFile.toPath())) {
            "Release keystore must exist outside the repository"
        }
    }
}
gradle.taskGraph.whenReady {
    check(!developmentGeofencing || allTasks.none { it.project == project && it.name.contains("Release") }) {
        "Development geofencing is isolated to a separately packaged DEBUG build"
    }
    check(privateSigning != null || allTasks.none { it.project == project && it.name.contains("Release") }) {
        "Release requires external signing configuration; use the explicitly labelled debug pilot candidate for development"
    }
}

android {
    namespace = "com.example.chantipoint"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    buildFeatures { buildConfig = true }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.chantipoint"
        buildConfigField("boolean", "PILOT_ATTENDANCE_ENABLED", pilotAttendance.toString())
        buildConfigField("boolean", "DEVELOPMENT_GEOFENCING_ENABLED", developmentGeofencing.toString())
        buildConfigField("boolean", "GEOFENCING_FIELD_TEST", geofencingFieldTest.toString())
        if (developmentGeofencing) {
            applicationIdSuffix = ".geofencingdev"
            testInstrumentationRunner = "com.example.chantipoint.monitoring.GeofenceInstrumentation"
        }
        if (pilotValidation) {
            check(pilotAttendance)
            applicationIdSuffix = ".pilotvalidation"
            testInstrumentationRunner = "com.example.chantipoint.journal.PilotInstallationInstrumentation"
        }
        manifestPlaceholders["appLabel"] = if (geofencingFieldTest) "ChantiPoint · Test de zone" else if (activationUtility) "Activation ChantiPoint" else "ChantiPoint"
        if (enrollmentValidation) {
            applicationIdSuffix = ".enrollmentvalidation"
            testInstrumentationRunner = "com.example.chantipoint.journal.DevelopmentEnrollmentInstrumentation"
        }
        if (journalValidation) {
            applicationIdSuffix = ".journalvalidation"
            testInstrumentationRunner = "com.example.chantipoint.journal.JournalRuntimeInstrumentation"
        }
        if (locationValidation) {
            applicationIdSuffix = ".locationvalidation"
            testInstrumentationRunner = "com.example.chantipoint.location.ForegroundLocationInstrumentation"
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (privateSigning != null) create("privateRelease") {
            storeFile = File(privateSigning.getProperty("storeFile"))
            storePassword = privateSigning.getProperty("storePassword")
            keyAlias = privateSigning.getProperty("keyAlias")
            keyPassword = privateSigning.getProperty("keyPassword")
        }
    }
    sourceSets.getByName("main").java.srcDir(
        if (developmentGeofencing) "src/monitoringDevelopment/kotlin" else "src/monitoringDisabled/kotlin"
    )
    if (developmentGeofencing) {
        sourceSets.getByName("debug").manifest.srcFile("src/monitoringDevelopment/AndroidManifest.xml")
        sourceSets.getByName("androidTest").java.srcDir("src/monitoringDevelopmentTest/kotlin")
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("privateRelease")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Existing cached AndroidX version; cancellable single-fix API, no tracking service.
dependencies {
    implementation("androidx.core:core:1.17.0")
    if (developmentGeofencing) implementation("com.google.android.gms:play-services-location:21.3.0")
}
