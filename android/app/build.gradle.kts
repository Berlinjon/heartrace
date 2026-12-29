import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

fun firstNonBlank(vararg values: String?): String? =
    values.firstOrNull { !it.isNullOrBlank() }?.trim()

fun resolveKeystoreFile(path: String): java.io.File {
    val appRelative = file(path)
    if (appRelative.isAbsolute || appRelative.exists()) {
        return appRelative
    }
    return rootProject.file(path)
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

// Prefer android/key.properties, then CI/local environment variables.
val releaseStoreFilePath =
    firstNonBlank(
        keystoreProperties.getProperty("storeFile"),
        System.getenv("ANDROID_KEYSTORE_PATH"),
    )
val releaseStorePassword =
    firstNonBlank(
        keystoreProperties.getProperty("storePassword"),
        System.getenv("ANDROID_KEYSTORE_PASSWORD"),
    )
val releaseKeyAlias =
    firstNonBlank(
        keystoreProperties.getProperty("keyAlias"),
        System.getenv("ANDROID_KEY_ALIAS"),
    )
val releaseKeyPassword =
    firstNonBlank(
        keystoreProperties.getProperty("keyPassword"),
        System.getenv("ANDROID_KEY_PASSWORD"),
    )
val releaseStoreFile = releaseStoreFilePath?.let { resolveKeystoreFile(it) }
val hasReleaseSigning =
    releaseStoreFile != null &&
        releaseStoreFile.isFile &&
        !releaseStorePassword.isNullOrBlank() &&
        !releaseKeyAlias.isNullOrBlank() &&
        !releaseKeyPassword.isNullOrBlank()

android {
    namespace = "com.berlinjon.heartrace"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.berlinjon.heartrace"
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
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig =
                if (hasReleaseSigning) {
                    signingConfigs.getByName("release")
                } else {
                    // Local machines and pull-request CI often have no keystore.
                    // Fall back to debug signing so `flutter build apk` still works.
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

flutter {
    source = "../.."
}
