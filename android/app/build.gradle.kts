plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

dependencies {
    // Firebase Auth 23.2.1 can fail to persist sessions when its Android
    // Keystore-backed crypto key becomes unavailable. Keep the Dart API plugin
    // in place while using the Auth SDK version with keyset recovery support.
    implementation("com.google.firebase:firebase-auth:24.2.0")
}

// Production Play releases require an external production upload key.
val useProductionPlayUploadKey =
    providers.environmentVariable("SUI_SAKHI_PROD_PLAY_UPLOAD").orNull == "true"
fun requiredProductionSigningValue(name: String): String =
    providers.environmentVariable(name).orNull?.takeIf { it.isNotBlank() }
        ?: error("Missing $name for production Play upload signing")
val releaseTaskRequested = gradle.startParameter.taskNames.any {
    it.substringAfterLast(":").contains("Release", ignoreCase = true)
}
if (releaseTaskRequested && !useProductionPlayUploadKey) {
    throw GradleException(
        "Production release builds require SUI_SAKHI_PROD_PLAY_UPLOAD=true and a production upload key."
    )
}

android {
    namespace = "com.suisakhi.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.suisakhi.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion // Required for camera + ML Kit
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (useProductionPlayUploadKey) {
            create("productionPlayUpload") {
                storeFile = file(requiredProductionSigningValue("SUI_SAKHI_PROD_UPLOAD_KEYSTORE"))
                storePassword = requiredProductionSigningValue("SUI_SAKHI_PROD_UPLOAD_STORE_PASSWORD")
                keyAlias = requiredProductionSigningValue("SUI_SAKHI_PROD_UPLOAD_KEY_ALIAS")
                keyPassword = requiredProductionSigningValue("SUI_SAKHI_PROD_UPLOAD_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig = signingConfigs.getByName(
                if (useProductionPlayUploadKey) "productionPlayUpload" else "debug"
            )
        }
    }
}

flutter {
    source = "../.."
}
