import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Enable embedded CPython + yt-dlp (Chaquopy) for standalone on-device builds
// when SONGNEST_BUILD_PYTHON is configured or `-PsongnestEmbeddedPython=true`
// is passed (mirrors CI in `.github/workflows/publish-alpha.yml`).
val enableEmbeddedPython =
    (project.findProperty("songnestEmbeddedPython")?.toString()?.toBoolean() == true) ||
        !System.getenv("SONGNEST_BUILD_PYTHON").isNullOrBlank()

android {
    namespace = "com.songnest.app"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.songnest.app"
        minSdk = 26
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Load release signing from CI environment variables first, falling back to
    // local gitignored `mobile/android/key.properties` so local & CI builds share
    // the exact same release certificate (required for Android in-place updates).
    val keyProps = Properties()
    val keyPropsFile = rootProject.file("key.properties")
    if (keyPropsFile.exists()) {
        keyPropsFile.inputStream().use { keyProps.load(it) }
    }
    val resolvedKeystorePath =
        System.getenv("ANDROID_KEYSTORE_PATH")?.takeIf { it.isNotBlank() }
            ?: keyProps.getProperty("storeFile")?.takeIf { it.isNotBlank() }
    val resolvedKeyAlias =
        System.getenv("ANDROID_KEY_ALIAS")?.takeIf { it.isNotBlank() }
            ?: keyProps.getProperty("keyAlias")?.takeIf { it.isNotBlank() }
            ?: ""
    val resolvedKeyPassword =
        System.getenv("ANDROID_KEY_PASSWORD")?.takeIf { it.isNotBlank() }
            ?: keyProps.getProperty("keyPassword")?.takeIf { it.isNotBlank() }
            ?: ""
    val resolvedStorePassword =
        System.getenv("ANDROID_KEYSTORE_PASSWORD")?.takeIf { it.isNotBlank() }
            ?: keyProps.getProperty("storePassword")?.takeIf { it.isNotBlank() }
            ?: resolvedKeyPassword

    val keystoreFile = if (resolvedKeystorePath != null) file(resolvedKeystorePath) else null
    val hasReleaseSigning = keystoreFile != null && keystoreFile.exists()

    signingConfigs {
        getByName("debug") {
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
        if (hasReleaseSigning) {
            create("release") {
                storeFile = keystoreFile
                storePassword = resolvedStorePassword
                keyAlias = resolvedKeyAlias
                keyPassword = resolvedKeyPassword
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

if (enableEmbeddedPython) {
    apply(from = file("chaquopy.gradle"))
}

flutter {
    source = "../.."
}
