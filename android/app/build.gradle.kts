import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeystoreFile = providers.environmentVariable("TIPSTROKE_KEYSTORE_FILE").orNull
val releaseKeystorePassword = providers.environmentVariable("TIPSTROKE_KEYSTORE_PASSWORD").orNull
val releaseKeyAlias = providers.environmentVariable("TIPSTROKE_KEY_ALIAS").orNull
val releaseKeyPassword = providers.environmentVariable("TIPSTROKE_KEY_PASSWORD").orNull
val ciVersionCode = providers.environmentVariable("TIPSTROKE_VERSION_CODE").orNull?.toIntOrNull()
val ciVersionName = providers.environmentVariable("TIPSTROKE_VERSION_NAME").orNull
val releaseSigningValues = listOf(
    releaseKeystoreFile,
    releaseKeystorePassword,
    releaseKeyAlias,
    releaseKeyPassword,
)

if (releaseSigningValues.any { it != null } && releaseSigningValues.any { it == null }) {
    throw GradleException("Release signing requires all TIPSTROKE_KEY* environment variables")
}

android {
    namespace = "dev.tipstroke.app"
    compileSdk = maxOf(36, flutter.compileSdkVersion)
    // Only the format models are shared with the KMP build. No native editor module.
    sourceSets["main"].java.srcDirs("src/compat/kotlin", "../../legacy/core/src/commonMain/kotlin")
    ndkVersion = flutter.ndkVersion
    defaultConfig {
        applicationId = "dev.tipstroke.app"
        minSdk = 29
        targetSdk = 36
        versionCode = ciVersionCode ?: flutter.versionCode
        versionName = ciVersionName ?: flutter.versionName
        manifestPlaceholders["appLabel"] = "TipStroke"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    buildFeatures { buildConfig = true }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }

    packaging {
        resources.excludes += "/META-INF/{AL2.0,LGPL2.1}"
        jniLibs.useLegacyPackaging = true
        dex.useLegacyPackaging = true
    }
    testOptions { unitTests.isIncludeAndroidResources = true }
    buildTypes {
        getByName("release") {
            // The installed replay bridge is looked up by name from the media plugin.
            isMinifyEnabled = false
            isShrinkResources = false
        }
        getByName("debug") {
            applicationIdSuffix = ".debug"
            manifestPlaceholders["appLabel"] = "TipStroke Debug"
        }
    }

    if (releaseSigningValues.all { it != null }) {
        signingConfigs {
            create("release") {
                storeFile = file(requireNotNull(releaseKeystoreFile))
                storePassword = releaseKeystorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("release")
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
        optIn.addAll("kotlin.uuid.ExperimentalUuidApi", "kotlin.time.ExperimentalTime")
    }
}

flutter { source = "../.." }

dependencies {
    val versions = Properties()
    rootProject.file("../legacy/gradle.properties").inputStream().use { versions.load(it) }
    val inkVersion = versions.getProperty("inkVersion")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.9.0")
    implementation("androidx.ink:ink-brush:$inkVersion")
    implementation("androidx.ink:ink-strokes:$inkVersion")
    implementation("androidx.ink:ink-rendering:$inkVersion")
}
