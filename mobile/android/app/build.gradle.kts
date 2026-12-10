plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "eu.byphil.aishcompanion"
    compileSdk = 35

    defaultConfig {
        applicationId = "eu.byphil.aishcompanion"
        minSdk = 26
        targetSdk = 35
        // The release workflow passes the extension's version (-PversionName=2.2.19 -PversionCode=20219).
        versionCode = (project.findProperty("versionCode") as String?)?.toInt() ?: 1
        versionName = (project.findProperty("versionName") as String?) ?: "0.1.0"
    }
    // Release signing only when the workflow provides a keystore; local and CI builds without one stay debug-signed.
    val keystorePath = System.getenv("ANDROID_KEYSTORE_FILE")
    signingConfigs {
        if (keystorePath != null) {
            create("release") {
                storeFile = file(keystorePath)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }
    buildTypes {
        release {
            if (keystorePath != null) signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false   // no shrinking until a release build has been tried on a device
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }
    // The starter feeds live in the repo (shared/suggested-feeds.json); the app ships a copy and refreshes it from GitHub.
    sourceSets.getByName("main").assets.srcDir(rootProject.projectDir.resolve("../../shared"))
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { compose = true }
}

kotlin {
    compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.09.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.window:window:1.4.0")   // where a foldable's hinge is, and whether it is half open (book and tabletop postures)
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.core:core:1.15.0")   // FileProvider: hands a recommendation's file to the app it is shared with
    implementation("androidx.work:work-runtime-ktx:2.9.1")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")   // library sync: WebDAV needs PROPFIND and MKCOL, which HttpURLConnection refuses
    implementation("com.google.android.gms:play-services-code-scanner:16.1.0")
    implementation("com.google.ai.edge.litertlm:litertlm-android:0.18.0")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
    testImplementation("com.squareup.okhttp3:mockwebserver:4.12.0")
}

// Books are read in the extension's own reading view: the Kaivou build of the extension is made (plugin/scripts/build.js, needs node)
// and what the view loads is copied into the app's assets, under reader/. The page that opens it is src/main/assets/bookpage.
val repo = rootProject.projectDir.resolve("../..")
val readerAssets = layout.buildDirectory.dir("reader-assets")
val buildExtension = tasks.register<Exec>("buildExtensionForReader") {
    workingDir = repo
    commandLine("node", "plugin/scripts/build.js", "ios", "--kaivo")   // the store build (no prices or checkout), which the iPhone app carries too
}
val bundleReader = tasks.register<Sync>("bundleReader") {
    dependsOn(buildExtension)
    from(repo.resolve("plugin/dev/kaivo-extension-ios")) { include("modules/**", "content/**", "_locales/**", "fonts/**", "styles.css") }
    into(readerAssets.map { it.dir("reader") })
    // assets whose folder begins with "_" are left out of an APK: the translations travel as locales/
    eachFile { if (path.startsWith("_locales/")) path = path.removePrefix("_") }
    includeEmptyDirs = false
}
android.sourceSets.getByName("main").assets.srcDir(layout.buildDirectory.get().asFile.resolve("reader-assets"))
tasks.named("preBuild") { dependsOn(bundleReader) }
