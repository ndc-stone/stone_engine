apply(plugin = "com.android.library")
apply(plugin = "org.jetbrains.kotlin.android")
apply(plugin = "org.jetbrains.kotlin.plugin.compose")

configure<com.android.build.gradle.LibraryExtension> {
    namespace = "jp.ndc.stone"
    compileSdk = 36
    defaultConfig {
        minSdk = 31
        ndk { abiFilters += listOf("arm64-v8a") }
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    buildFeatures { compose = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

configure<org.jetbrains.kotlin.gradle.dsl.KotlinAndroidProjectExtension> {
    jvmToolchain(17)
}

dependencies {
    "implementation"("androidx.compose.ui:ui-android:1.8.3")
    "implementation"("androidx.compose.foundation:foundation-android:1.8.3")
    "implementation"("androidx.compose.runtime:runtime-android:1.8.3")

    "androidTestImplementation"("androidx.test:runner:1.6.1")
    "androidTestImplementation"("androidx.test:core:1.6.1")
    "androidTestImplementation"("androidx.test.ext:junit:1.2.1")
    // The version the sample has, which is in the cache, rather than the older one Compose asks for
    "androidTestImplementation"("androidx.activity:activity-ktx:1.10.1")
}

// The engine, built for Android by build-swift.sh into src/main/jniLibs, when
// its Swift has changed. -Pstone.skipSwift=true packs what is there already
val buildSwift = tasks.register<Exec>("buildSwift") {
    description = "Builds the engine for Android with the Swift SDK for Android"
    workingDir = projectDir
    commandLine("./build-swift.sh")
    inputs.dir(rootDir.resolve("../Sources"))
    inputs.file(rootDir.resolve("../Package.swift"))
    inputs.dir("src/main/swift").withPropertyName("jni")
    inputs.file("build-swift.sh")
    outputs.dir("src/main/jniLibs")
    onlyIf { !providers.gradleProperty("stone.skipSwift").map { it.toBoolean() }.getOrElse(false) }
}
tasks.named("preBuild") { dependsOn(buildSwift) }
