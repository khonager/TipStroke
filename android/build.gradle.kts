allprojects {
    repositories {
        // Flutter registers its own engine repository for every project.
        // A 429 from Central would otherwise stop resolution before reaching it.
        google { content { excludeGroup("io.flutter") } }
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
