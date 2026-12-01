plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}
android {
    namespace = "app.localai.assistant"
    compileSdk = 35
    ndkVersion = "26.3.11579264"
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    defaultConfig {
        applicationId = "app.localai.assistant"
        minSdk = 28
        targetSdk = 34
        versionCode = 1
        versionName = "0.4.10"
        ndk { abiFilters += listOf("arm64-v8a") }   // ARM64 only
        externalNativeBuild {
            cmake {
                arguments += listOf(
                    "-DANDROID_STL=c++_shared",
                    "-DCMAKE_BUILD_TYPE=Release"
                )
            }
        }
    }
    externalNativeBuild { cmake { path = file("../../native/CMakeLists.txt"); version = "3.22.1" } }
    buildTypes { release { signingConfig = signingConfigs.getByName("debug") } }
}
flutter { source = "../.." }
