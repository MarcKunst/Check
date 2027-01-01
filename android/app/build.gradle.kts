import java.util.Properties

plugins {
    id("com.android.application")
    // De Flutter-plugin moet na de Android-plugin komen.
    id("dev.flutter.flutter-gradle-plugin")
}

// android/key.properties staat niet in git. Zonder dat bestand tekenen we met de debugsleutel.
val keys = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "nl.marckunst.check"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "nl.marckunst.check"
        // Android 12: vanaf daar kan een app zichzelf zonder extra vraag bijwerken.
        minSdk = 31
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // De emulatortest haalt updates van de eigen computer in plaats van GitHub.
        val updates = providers.gradleProperty("checkUpdates").orNull
        manifestPlaceholders["updates"] =
            updates ?: "https://github.com/MarcKunst/Check/releases/latest/download"
        manifestPlaceholders["cleartext"] = (updates != null).toString()
    }

    signingConfigs {
        if (keys.isNotEmpty()) {
            create("release") {
                storeFile = rootProject.file(keys.getProperty("storeFile"))
                storePassword = keys.getProperty("storePassword")
                keyAlias = keys.getProperty("keyAlias")
                keyPassword = keys.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (keys.isNotEmpty()) "release" else "debug")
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
