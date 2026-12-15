import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

// ── LOAD KEY.PROPERTIES ───────────────────────────────────────
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// ── FIREBASE (pushes while the app is closed) ─────────────────
// Read from .env (FIREBASE_APP_ID, FIREBASE_API_KEY, FIREBASE_SENDER_ID,
// FIREBASE_PROJECT_ID) instead of google-services.json, so the APK builds
// without them; it then only notifies while the app is running.
val env = Properties()
val envFile = rootProject.file("../.env")
if (envFile.exists()) {
    envFile.inputStream().use { env.load(it) }
}

android {
    namespace = "com.example.eam_platform"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Required by ota_update (in-app updates).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // ── DEFINE SIGNING CONFIGS ──────────────────────────────────
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it as String) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    // AGP 9.1 started applying aapt's default ignore pattern (which contains
    // ".*", i.e. every hidden file) to Flutter's assets, so `.env` was left
    // out of release APKs and the app froze on a white screen at start-up.
    // Same as the default pattern, minus ".*".
    // Firebase settings below are resource values.
    buildFeatures {
        resValues = true
    }

    androidResources {
        ignoreAssetsPattern =
            "!.svn:!.git:!.ds_store:!*.scc:<dir>_*:!CVS:!thumbs.db:!picasa.ini:!*~"
    }

    defaultConfig {
        // NOTE: You can change this to "com.dmebd.clientmanager" to match your Windows configuration
        applicationId = "com.example.eam_platform" 
        
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // The resource names Firebase reads to start itself.
        val firebase = mapOf(
            "google_app_id" to "FIREBASE_APP_ID",
            "google_api_key" to "FIREBASE_API_KEY",
            "gcm_defaultSenderId" to "FIREBASE_SENDER_ID",
            "project_id" to "FIREBASE_PROJECT_ID",
        )
        if (!env.getProperty("FIREBASE_APP_ID").isNullOrBlank()) {
            firebase.forEach { (res, key) -> resValue("string", res, env.getProperty(key, "").trim()) }
        }
    }

    buildTypes {
        release {
            // ── APPLY RELEASE SIGNING ───────────────────────────
            // Without key.properties (e.g. a fresh clone) fall back to the
            // debug key so the build still works. Such APKs cannot update
            // installs signed with the release key.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            
            isMinifyEnabled = true
            isShrinkResources = true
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("com.google.firebase:firebase-messaging:26.0.1")
}