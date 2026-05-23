// 이 파일은 Android Gradle 프로젝트의 모듈 구성과 플러그인 로딩 방식을 정의합니다.
// Flutter 앱 모듈을 Gradle 빌드에 연결해 Android 패키지를 만들 수 있게 합니다.
// 모듈 이름이나 플러그인 버전을 바꾸면 Android Studio와 명령행 빌드가 모두 영향을 받습니다.

pluginManagement {
    // Flutter SDK 경로는 local.properties에서 읽습니다.
    // 개발자마다 설치 경로가 다르므로 저장소에 절대 경로를 고정하지 않습니다.
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    // Flutter Gradle 플러그인을 로컬 Flutter SDK에서 includeBuild로 연결합니다.
    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        // Gradle 플러그인 해석에 필요한 표준 저장소입니다.
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

// settings 단계에서 사용할 Flutter loader와 Android/Kotlin 플러그인 버전을 고정합니다.
// 각 모듈의 build.gradle.kts는 여기서 선언된 버전을 재사용해 플러그인 버전 불일치를 막습니다.
plugins {
    // Flutter가 Android 플러그인 로딩 순서를 관리하게 하는 loader입니다.
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    // 실제 app 모듈에서 적용할 Android/Kotlin 플러그인 버전을 여기서 고정합니다.
    id("com.android.application") version "8.11.1" apply false
    id("org.jetbrains.kotlin.android") version "2.2.20" apply false
}

// Flutter 앱의 Android 모듈입니다.
include(":app")
