allprojects {
    repositories {
        // Flutter registers its own engine repository for every project.
        // A 429 from Central would otherwise stop resolution before reaching it.
        google { content { excludeGroup("io.flutter") } }
        // Flutter plugins use these project repositories rather than the
        // settings-level CI mirror. Central can rate-limit Kotlin and media transitives.
        if (System.getenv("GITHUB_ACTIONS") == "true") {
            maven("https://maven-central.storage-download.googleapis.com/maven2/") {
                content {
                    includeGroup("org.jetbrains.kotlin")
                    includeGroup("org.jetbrains.kotlinx")
                    includeModule("com.antonkarpenko", "ffmpeg-kit-min")
                    includeGroup("com.google.guava")
                    includeGroup("com.google.errorprone")
                    includeGroup("com.google.j2objc")
                    includeGroup("com.google.code.findbugs")
                    includeGroup("org.checkerframework")
                }
            }
        }
        mavenCentral { content { excludeGroup("io.flutter") } }
    }
}

val output = rootProject.layout.projectDirectory.dir("../build")
rootProject.layout.buildDirectory.set(output)
subprojects {
    layout.buildDirectory.set(output.dir(name))
    if (name == "flutter_quick_video_encoder") {
        pluginManager.withPlugin("com.android.library") {
            extensions.getByType<com.android.build.api.variant.LibraryAndroidComponentsExtension>()
                .finalizeDsl { it.compileSdk = 36 }
        }
    }
}
subprojects {
    evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
