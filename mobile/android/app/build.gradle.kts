// 이 파일은 Android 앱 모듈의 패키징, SDK, 앱 식별자, Flutter 연결 설정을 담당합니다.
// 실제 APK나 AAB를 만들 때 적용되는 Android 버전과 앱 ID가 여기에 정의됩니다.
// 배포 설정을 바꿀 때는 권한, 서명, Flutter 플러그인 호환성을 함께 확인해야 합니다.

plugins {
    // Android 앱 모듈로 빌드하기 위한 기본 플러그인입니다.
    id("com.android.application")
    // Flutter가 생성한 Android 코드와 Kotlin 플러그인을 함께 사용합니다.
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Android 앱 모듈의 패키지, SDK, 컴파일 옵션, 기본 설정, 빌드 타입을 정의합니다.
// 실제 APK/AAB에 반영되는 핵심 Android 설정이 이 블록 안에 모여 있습니다.
android {
    // Android 리소스와 Kotlin 패키지가 속할 네임스페이스입니다.
    namespace = "com.pawplan.pawplan_mobile"
    // Flutter SDK가 권장하는 compile/NDK 버전을 그대로 따라가 플러그인 호환성을 유지합니다.
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications 같은 플러그인이 최신 Java API를 하위 Android에서 쓸 수 있게 합니다.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        // 실제 설치되는 앱의 고유 식별자입니다.
        // 배포 전에 패키지명을 바꾸면 기존 설치 앱과 별개 앱으로 취급됩니다.
        applicationId = "com.pawplan.pawplan_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            // 현재는 로컬 검증 편의를 위해 debug signing을 사용합니다.
            // 스토어 배포 전에는 별도 release signingConfig로 교체해야 합니다.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

// Flutter 프로젝트 루트를 Android Gradle 플러그인에 알려줍니다.
// 이 값으로 Dart 코드, assets, pubspec 정보를 Android 빌드에 연결합니다.
flutter {
    // Android 모듈 기준 Flutter 프로젝트 루트 위치입니다.
    source = "../.."
}

// Android 앱 모듈에서 직접 필요한 네이티브/Java 의존성을 선언합니다.
// 현재는 하위 Android 버전에서 Java 17 API 사용을 돕는 desugaring 라이브러리를 포함합니다.
dependencies {
    // Java 17 API desugaring에 필요한 런타임 보조 라이브러리입니다.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
