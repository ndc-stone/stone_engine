apply(plugin = "com.android.application")
apply(plugin = "org.jetbrains.kotlin.android")
apply(plugin = "org.jetbrains.kotlin.plugin.compose")

configure<com.android.build.gradle.AppExtension> {
    namespace = "jp.ndc.stone.sample"
    compileSdkVersion(36)
    defaultConfig {
        applicationId = "jp.ndc.stone.sample"
        minSdk = 31
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
    }
    buildFeatures.compose = true
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

configure<org.jetbrains.kotlin.gradle.dsl.KotlinAndroidProjectExtension> {
    jvmToolchain(17)
}

dependencies {
    "implementation"(project(":stone-engine"))
    "implementation"("androidx.activity:activity-compose:1.10.1")
    "implementation"("androidx.compose.ui:ui-android:1.8.3")
    "implementation"("androidx.compose.foundation:foundation-android:1.8.3")
}
