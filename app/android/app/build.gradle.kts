import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // Version declared once in settings.gradle.kts (see the note there for why
    // 3.0.7 is read from firebase_core's own `firebase:` block).
    id("com.google.firebase.crashlytics")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Upload-key credentials, kept OUT of the repo. Both `key.properties` and
// `*.jks` are gitignored (android/.gitignore lines 12-14), so a fresh clone has
// neither and must fall back to debug signing rather than fail to configure.
//
// ⛔ THE PATH IS `key.properties`, NOT `app/key.properties`. `rootProject` here
// is the ANDROID directory (it holds settings.gradle.kts), not the app module —
// so this resolves to android/key.properties, where the file actually sits. The
// `app/` form resolves to android/app/key.properties, which does not exist, and
// the failure is SILENT: the guard below simply reads false and release quietly
// ships debug-signed. Play rejects that upload, but only after you have built it.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.sarus.killer_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.sarus.killer_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            // Guarded: on a machine without key.properties this config is created
            // but left unconfigured, and buildTypes.release below never selects it.
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                // `storeFile` in key.properties is a BARE FILENAME, so it resolves
                // against rootProject (android/) — android/killer-upload-keystore.jks.
                storeFile = rootProject.file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Signs with the upload key when key.properties is present, and with
            // the debug key otherwise so `flutter run --release` still works on a
            // machine that has no credentials. ⚠️ A debug-signed release build is
            // NOT uploadable to Play — if an upload is rejected for signing, check
            // that android/key.properties exists before changing anything here.
            signingConfig = if (keystorePropertiesFile.exists())
                signingConfigs.getByName("release")
            else
                signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
