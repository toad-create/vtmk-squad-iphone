plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "hu.vtmk.squad"
    compileSdk = 34

    defaultConfig {
        applicationId = "hu.vtmk.squad"
        minSdk = 24          // Android 7.0: Samsung Galaxy XCover 4 es ujabb
        targetSdk = 34
        versionCode = 1
        versionName = "0.1.0"
    }

    // A kulcs szandekosan nyilvanos: az alkalmazas oldalrol telepitett (nem Play Store), a kulcs csak az
    // egymast koveto frissitesek azonos alairasat biztositja.
    signingConfigs {
        create("squad") {
            storeFile = file("../keystore/vtmk-squad.jks")
            storePassword = "vtmksquad"
            keyAlias = "squad"
            keyPassword = "vtmksquad"
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("squad")
        }
        debug { signingConfig = signingConfigs.getByName("squad") }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true }
    packaging { resources { excludes += "/META-INF/{AL2.0,LGPL2.1}" } }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.09.03"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.9.2")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.6")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("io.coil-kt:coil-compose:2.7.0")
    implementation("io.livekit:livekit-android:2.5.0")
}
