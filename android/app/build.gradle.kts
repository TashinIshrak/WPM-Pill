import java.io.File

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// Parse version cleanly from shared src/AssemblyInfo.cs (single source of truth across Windows, macOS, Android)
fun resolveVersion(): Pair<String, Int> {
    val overrideName = project.findProperty("wpmVersionName") as? String
    val asmFile = rootProject.file("../src/AssemblyInfo.cs")
    val parsed = if (!overrideName.isNullOrBlank()) {
        overrideName.removePrefix("v")
    } else if (asmFile.exists()) {
        val m = Regex("""AssemblyFileVersion\("(\d+)\.(\d+)\.(\d+)""").find(asmFile.readText())
        if (m != null) "${m.groupValues[1]}.${m.groupValues[2]}.${m.groupValues[3]}" else "1.4.1"
    } else {
        "1.4.1"
    }
    val parts = parsed.split(".").mapNotNull { it.toIntOrNull() }
    val major = parts.getOrElse(0) { 1 }
    val minor = parts.getOrElse(1) { 4 }
    val patch = parts.getOrElse(2) { 1 }
    val code = major * 10000 + minor * 100 + patch
    return Pair("$major.$minor.$patch", code)
}

val (appVerName, appVerCode) = resolveVersion()

val copySharedFonts by tasks.registering(Copy::class) {
    from(rootProject.file("../assets")) {
        include("DMSans-Regular.ttf", "DMSans-Bold.ttf")
    }
    into(layout.projectDirectory.dir("src/main/assets/fonts"))
}

tasks.matching { it.name == "preBuild" }.configureEach {
    dependsOn(copySharedFonts)
}

android {
    namespace = "com.tashinsmotion.wpmpill"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.tashinsmotion.wpmpill"
        minSdk = 26
        targetSdk = 35
        versionCode = appVerCode
        versionName = appVerName
    }

    signingConfigs {
        create("release") {
            val ksPath = System.getenv("ANDROID_KEYSTORE_PATH")
            if (!ksPath.isNullOrBlank() && File(ksPath).exists()) {
                storeFile = File(ksPath)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD") ?: "wpmpill"
                keyAlias = System.getenv("ANDROID_KEY_ALIAS") ?: "wpmpill"
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD") ?: "wpmpill"
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            val ksPath = System.getenv("ANDROID_KEYSTORE_PATH")
            if (!ksPath.isNullOrBlank() && File(ksPath).exists()) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                signingConfig = signingConfigs.getByName("debug")
            }
        }
        debug {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
}
