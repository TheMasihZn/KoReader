plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.theMasihZn.inputOutputVisualizer"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.theMasihZn.inputOutputVisualizer"
        minSdk = 29
        targetSdk = 34
        versionCode = 1
        versionName = "0.1"
    }

    // Fixed key committed on purpose: every CI build is signed the same,
    // so each new APK installs over the old one and keeps the log.
    signingConfigs {
        getByName("debug") {
            storeFile = file("debugKey.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    buildTypes {
        getByName("debug") { signingConfig = signingConfigs.getByName("debug") }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}
