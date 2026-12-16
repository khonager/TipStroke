plugins {
    id("com.android.application")
    kotlin("android")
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
    compileSdk = 36
    sourceSets["main"].java.srcDir("src/compat/kotlin")
    ndkVersion = "28.2.13676358"
    defaultConfig {
        applicationId = "dev.tipstroke.app"
        minSdk = 29
        targetSdk = 36
        versionCode = ciVersionCode ?: 2
        versionName = ciVersionName ?: "0.1.2"
        manifestPlaceholders["appLabel"] = "TipStroke"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    buildFeatures { buildConfig = true }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    packaging {
        resources.excludes += "/META-INF/{AL2.0,LGPL2.1}"
        jniLibs.useLegacyPackaging = true
        dex.useLegacyPackaging = true
    }
    testOptions { unitTests.isIncludeAndroidResources = true }
    buildTypes {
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
        buildTypes {
            getByName("release") {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

// AGP aligns the compile classpath with the runtime. The host sources use Kotlin 2.2,
// while Flutter's precompiled library ships a newer Kotlin runtime in the APK.
configurations.matching { it.name.endsWith("CompileClasspath") }.configureEach {
    resolutionStrategy.force("org.jetbrains.kotlin:kotlin-stdlib:2.2.21")
}

dependencies {
    add("debugRuntimeOnly", "dev.tipstroke.ink_lab:flutter_debug:1.0")
    add("releaseRuntimeOnly", "dev.tipstroke.ink_lab:flutter_release:1.0")
    // Historical recordings need the frozen Ink renderer, never live authoring.
    val inkVersion: String by project
    implementation(project(":core"))
    implementation("androidx.ink:ink-brush:$inkVersion")
    implementation("androidx.ink:ink-strokes:$inkVersion")
    implementation("androidx.ink:ink-rendering:$inkVersion")
}
