import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    // Il plugin Flutter va applicato dopo quelli Android e Kotlin.
    id("dev.flutter.flutter-gradle-plugin")
}

// Credenziali di firma, lette da android/key.properties.
//
// Quel file non è nel repository e non deve entrarci: contiene le password
// del keystore. Se manca — su una macchina nuova, o in una CI senza segreti
// configurati — la build di release ricade sulla chiave di debug, così
// `flutter build apk` continua a funzionare per le prove, ma il risultato
// non è distribuibile.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseSigning = keystorePropertiesFile.exists()
if (hasReleaseSigning) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "it.savy.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // Identificativo definitivo dell'applicazione. Non va più cambiato:
        // per Android è l'identità dell'app, e modificarlo produrrebbe
        // un'installazione separata invece di un aggiornamento.
        applicationId = "it.savy.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                // Risolto rispetto ad android/, dove sta key.properties, e non rispetto
                // ad android/app/ come farebbe file(): il keystore vive accanto
                // al file che lo nomina.
                storeFile = keystoreProperties["storeFile"]?.let { rootProject.file(it) }
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

flutter {
    source = "../.."
}
