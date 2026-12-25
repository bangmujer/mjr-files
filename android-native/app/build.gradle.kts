plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}
android {
    namespace = "com.bangmujer.mjrfiles"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.bangmujer.mjr_files"
        minSdk = 26
        targetSdk = 35
        versionCode = 101
        versionName = "0.3.66"
    }
    buildFeatures { compose = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}
dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.12.01"))
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.compose.material3:material3")
    // Versi eksplisit = versi BOM 2024.12.01 saat ini; library
    // ikon tidak lagi diterbitkan dan bisa lepas dari BOM baru.
    implementation("androidx.compose.material:material-icons-extended:1.7.6")
    implementation("androidx.compose.ui:ui")
    implementation("com.github.mwiede:jsch:0.2.21")
    implementation("org.json:json:20240303")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("androidx.security:security-crypto:1.1.0-alpha06")
}
