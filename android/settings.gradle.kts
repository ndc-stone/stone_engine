// The engine for Android, and a sample app that uses it. The engine itself is
// the Swift package at the root of this repository; the library builds it
// with the Swift SDK for Android and carries it with the Kotlin that draws it
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "StoneEngineAndroid"
include(":stone-engine")
include(":sample")
