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
        versionCode = 105
        versionName = "0.3.70"
    }
    buildFeatures { compose = true }
    packaging {
        jniLibs {
            // libproot.so + libproot-loader.so adalah executable
            // proot/loader yang dibuild CI dari source termux/proot
            // dan ditaruh di jniLibs/arm64-v8a. Legacy packaging
            // wajib supaya installer mengekstraknya ke
            // nativeLibraryDir yang boleh dieksekusi; tanpa ini
            // W^X Android 10+ menolak exec loader dari folder data.
            useLegacyPackaging = true
        }
    }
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
