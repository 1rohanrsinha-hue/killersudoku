pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "8.11.1" apply false
    // START: FlutterFire Configuration
    id("com.google.gms.google-services") version("4.4.4") apply false
    // ⛔ 3.0.7 IS READ, NOT GUESSED: it is firebase_core 4.13.0's own
    // `crashlytics_gradle_plugin_version` (its pubspec's `firebase:` block),
    // which is the same field the FlutterFire CLI reads to write the 4.4.4
    // above. Re-read it from that field on any firebase_core bump — never from
    // a search result, and never from firebase_crashlytics' own example (2.8.1,
    // which predates AGP 8).
    //
    // ⚠️ NOTHING BUT AN ANDROID BUILD EXERCISES THIS LINE. `flutter analyze`,
    // `flutter test` and the iOS build are all blind to it, so an APK build is
    // the gate that proves it resolves.
    id("com.google.firebase.crashlytics") version("3.0.7") apply false
    // END: FlutterFire Configuration
    id("org.jetbrains.kotlin.android") version "2.2.20" apply false
}

include(":app")
