plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}


// CI upload keys are injected at runtime; never commit a keystore/password.
val playBuild = System.getenv("KOVALINK_PLAY_BUILD") == "true"
val uploadSigning = listOf(
    "ANDROID_KEYSTORE_PATH", "ANDROID_KEYSTORE_PASSWORD",
    "ANDROID_KEY_ALIAS", "ANDROID_KEY_PASSWORD",
).associateWith { System.getenv(it).orEmpty() }
val hasUploadSigning = uploadSigning.values.all { it.isNotBlank() }
require(!playBuild || hasUploadSigning) {
    "Play builds require all ANDROID_KEYSTORE_* / ANDROID_KEY_* signing variables; debug signing is forbidden."
}
require(uploadSigning.values.none { it.isNotBlank() } || hasUploadSigning) {
    "Partial upload signing configuration is not allowed."
}
if (hasUploadSigning) {
    require(file(uploadSigning.getValue("ANDROID_KEYSTORE_PATH")).isFile) {
        "Upload keystore file is missing."
    }
    require(uploadSigning.getValue("ANDROID_KEY_ALIAS") != "androiddebugkey") {
        "Android debug key cannot be used as a Play upload key."
    }
}

// Bird's-eye view of the ID.4 BEV app: a private native module made by that
// repository's tools/kovalink_module.sh, never committed here. Without it the
// app builds and runs as before (MainActivity looks the plugin up by name).
val bevModule = System.getenv("KOVA_BEV_MODULE").orEmpty().ifBlank { null }?.let { file(it) }
require(bevModule == null || bevModule.resolve("java").isDirectory) {
    "KOVA_BEV_MODULE is not a module folder: $bevModule"
}

android {
    if (bevModule != null) {
        sourceSets.getByName("main") {
            java.srcDir(bevModule.resolve("java"))
            assets.srcDir(bevModule.resolve("assets"))
            jniLibs.srcDir(bevModule.resolve("jniLibs"))
        }
        // Build-type manifests are merged over the main one.
        sourceSets.getByName("release").manifest.srcFile(bevModule.resolve("AndroidManifest.xml"))
        androidResources.noCompress += listOf("onnx", "data")
    }
    signingConfigs {
        if (hasUploadSigning) {
            create("upload") {
                storeFile = file(uploadSigning.getValue("ANDROID_KEYSTORE_PATH"))
                storePassword = uploadSigning.getValue("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = uploadSigning.getValue("ANDROID_KEY_ALIAS")
                keyPassword = uploadSigning.getValue("ANDROID_KEY_PASSWORD")
            }
        }
    }
    namespace = "io.kova.kovalink"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.kova.kovalink"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Preserve existing sideload builds; Play mode above fails closed.
            signingConfig = signingConfigs.getByName(if (hasUploadSigning) "upload" else "debug")
            if (bevModule != null) proguardFile(bevModule.resolve("proguard.pro"))
        }
    }

    packaging {
        jniLibs {
            // KovaLink is handed out as a sideloaded APK (chat attachment), so
            // keep native libraries deflated inside the APK. This roughly
            // halves the download; Android extracts them at install time.
            useLegacyPackaging = true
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
    // kovalink_webtab_fix4: WebView profiles for kovaweb (KovawebProfilePlugin.kt).
    // Exactly the androidx.webkit webview_flutter_android 4.14.1 builds with
    // (its android/build.gradle.kts) - no other version.
    implementation("androidx.webkit:webkit:1.15.0")
    if (bevModule != null) implementation(fileTree(bevModule.resolve("libs")) { include("*.jar") })
}
