import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// M9 — release signing. `android/key.properties` is gitignored; when it is
// absent (fresh clone, CI, plain `flutter run --release`) the release build
// falls back to the debug key so nothing breaks. A distributable APK needs a
// real keystore — see docs/M9-release.md.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        FileInputStream(keystorePropertiesFile).use { load(it) }
    }
}

android {
    namespace = "com.spotilark.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by yt_extractor's NewPipe Extractor dependency.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // Decided 2026-10-17 (PLAN.md §2.7): clean ID, distinct from the old
        // com.spotilark.spotilark_app so both apps install side-by-side.
        applicationId = "com.spotilark.app"
        // PLAN.md §2.7: API 24 is Flutter's hard engine floor, not a choice.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // M9 — arm64 only. libmpv (media_kit) ships ~40 MB of native libs per
        // ABI; the v1 phone is arm64, so the universal release APK carries one
        // ABI instead of four. Android 4.x/x86 devices are out of scope by
        // PLAN §2.7 (Flutter's engine floor is API 24 anyway).
        ndk {
            abiFilters += listOf("arm64-v8a")
        }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // Re-enabled minification: QuickJS desktop-only code is now behind
            // deferred imports and won't be compiled into the Android APK.
            // ProGuard keep rules are in android/app/proguard-rules.pro.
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
    // yt_extractor's NewPipe Extractor uses java.time / NIO APIs on API 24+.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")
}
