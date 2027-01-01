plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

fun privateSetting(name: String): String? = (project.findProperty(name) as String?)?.takeIf { it.isNotBlank() }

android {
    namespace = "cc.craftingtable.builderos"
    compileSdk = 37

    defaultConfig {
        applicationId = "cc.craftingtable.builderos"
        minSdk = 26
        targetSdk = 36
        versionCode = 12
        versionName = "0.9.1"
        buildConfigField("String", "DEFAULT_SERVER", "\"\"")
    }

    // Release signing comes from ~/.gradle/gradle.properties (never committed):
    // BUILDEROS_KEYSTORE, BUILDEROS_KEYSTORE_PASSWORD, BUILDEROS_KEY_ALIAS
    signingConfigs {
        val keystore = privateSetting("BUILDEROS_KEYSTORE")
        if (keystore != null) {
            create("release") {
                storeFile = file(keystore)
                storePassword = privateSetting("BUILDEROS_KEYSTORE_PASSWORD")
                keyAlias = privateSetting("BUILDEROS_KEY_ALIAS") ?: "builderos"
                keyPassword = storePassword
            }
        }
    }

    buildTypes {
        debug {
            // Debug only: point at a dev server, e.g. -PBUILDEROS_DEV_SERVER=http://127.0.0.1:8161 (adb reverse).
            privateSetting("BUILDEROS_DEV_SERVER")?.let { buildConfigField("String", "DEFAULT_SERVER", "\"$it\"") }
            manifestPlaceholders["cleartext"] = "true"
        }
        release {
            manifestPlaceholders["cleartext"] = "false"
            isMinifyEnabled = false
            signingConfig = signingConfigs.findByName("release")
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.datastore.preferences)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.material3)
    implementation(libs.compose.material.icons.core)
    debugImplementation(libs.compose.ui.tooling)
    implementation(libs.androidx.work)
    implementation(libs.okhttp)
    implementation(libs.kotlinx.serialization.json)
    testImplementation(libs.junit)
}
