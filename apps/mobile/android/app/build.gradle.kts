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

val chatAssets = layout.buildDirectory.dir("generated/nimmyChat/assets")
val modelScript = rootProject.file("tools/prepare_chat_model.py")
val prepareChatModel by tasks.registering(Exec::class) {
    inputs.file(modelScript)
    outputs.dir(chatAssets)
    val python = if (System.getProperty("os.name").startsWith("Windows")) "python" else "python3"
    commandLine(python, modelScript, chatAssets.get().asFile)
}

val voiceAssets = layout.buildDirectory.dir("generated/nimmyVoice/assets")
val prepareVoiceAssets by tasks.registering(Exec::class) {
    val script = rootProject.file("tools/prepare_voice_assets.py")
    inputs.file(script)
    outputs.dir(voiceAssets)
    val python = if (System.getProperty("os.name").startsWith("Windows")) "python" else "python3"
    commandLine(python, script, voiceAssets.get().asFile)
}

android {
    // Only a local, side-by-side test build can include private wake weights.
    // No path to a profile is present in the default or release source sets.
    val privateWeights = System.getenv("NIMMY_PRIVATE_PROFILE")
    if (System.getenv("NIMMY_PREVIEW") == "true" && !privateWeights.isNullOrBlank()) {
        val privateAssets = layout.buildDirectory.dir("generated/nimmyPersonal/assets")
        val stagePrivateWake by tasks.registering(Sync::class) {
            from(file(privateWeights)) { rename { "personal.bin" } }
            into(privateAssets.map { it.dir("wakeword") })
            doFirst { check(file(privateWeights).length() == 12292L) { "Invalid private profile" } }
        }
        check(file(privateWeights).isFile) { "Missing private profile" }
        sourceSets.maybeCreate("profile").assets.srcDir(privateAssets.get().asFile)
        tasks.named("preBuild") { dependsOn(stagePrivateWake) }
    }
    sourceSets["main"].assets.srcDir(voiceAssets.get().asFile)
    sourceSets["main"].assets.srcDir(chatAssets.get().asFile)
    androidResources.noCompress += "litertlm"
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
        manifestPlaceholders["nimmyLabel"] = "Nimmy"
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
    // Allow a separately signed test build alongside an existing installation.
    if (System.getenv("NIMMY_PREVIEW") == "true") {
        packaging.jniLibs.useLegacyPackaging = true
        buildTypes.configureEach {
            if (name == "debug" || name == "profile") {
                applicationIdSuffix = ".handsfree"
                manifestPlaceholders["nimmyLabel"] = "Nimmy Voice"
            }
        }
    }
    buildTypes {
        release {
            // A release never falls back to the development/debug signing key.
            signingConfig = if (releaseConfigured) signingConfigs.getByName("ownerRelease") else null
        }
    }
}

tasks.named("preBuild") { dependsOn(prepareChatModel, prepareVoiceAssets) }

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // App-owned PCM16 frontend and cached ONNX sessions. The former wrapper
    // normalized PCM amplitudes incorrectly and recreated feature sessions.
    implementation("com.alphacephei:vosk-android:0.3.75")
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.21.0")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    implementation("com.google.ai.edge.litertlm:litertlm-android:0.20.1")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
