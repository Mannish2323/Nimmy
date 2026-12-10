plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseStore = providers.environmentVariable("NIMMY_KEYSTORE_PATH").orNull
val releasePassword = providers.environmentVariable("NIMMY_KEYSTORE_PASSWORD").orNull
val releaseAlias = providers.environmentVariable("NIMMY_KEY_ALIAS").orNull
val releaseKeyPassword = providers.environmentVariable("NIMMY_KEY_PASSWORD").orNull
val releaseConfigured = listOf(releaseStore, releasePassword, releaseAlias, releaseKeyPassword).all { !it.isNullOrBlank() }
if (gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }) {
    check(releaseConfigured) { "Release signing requires NIMMY_KEYSTORE_PATH, NIMMY_KEYSTORE_PASSWORD, NIMMY_KEY_ALIAS and NIMMY_KEY_PASSWORD." }
}

android {
    namespace = "ai.nimmy.nimmy"
    compileSdk {
        version = release(37) {
            // The SDK Manager publishes this platform as android-37.0.
            minorApiLevel = 0
        }
    }
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ai.nimmy.nimmy"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        multiDexEnabled = true
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseConfigured) {
            create("ownerRelease") { storeFile = file(releaseStore!!); storePassword = releasePassword; keyAlias = releaseAlias; keyPassword = releaseKeyPassword }
        }
    }
    buildTypes {
        release {
            // A release never falls back to the development/debug signing key.
            signingConfig = if (releaseConfigured) signingConfigs.getByName("ownerRelease") else null
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // App-owned PCM16 frontend and cached ONNX sessions. The former wrapper
    // normalized PCM amplitudes incorrectly and recreated feature sessions.
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.21.0")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
