// 이 파일은 Android 프로젝트 전체에 적용되는 Gradle 빌드 설정입니다.
// 앱 모듈보다 상위 레벨에서 플러그인 저장소와 공통 빌드 구성을 관리합니다.
// Android 빌드 도구 버전을 바꿀 때는 Flutter가 생성한 설정과 호환되는지 확인해야 합니다.

allprojects {
    // Android Gradle 플러그인과 Flutter 플러그인이 의존성을 받을 공용 저장소입니다.
    repositories {
        google()
        mavenCentral()
    }
}

// Android 빌드 산출물을 Flutter 프로젝트 상위 build 폴더로 모읍니다.
// 모듈별 build 폴더가 흩어지지 않아 Flutter clean/build 동작과 맞추기 쉽습니다.
val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

// 각 하위 프로젝트의 build 산출물을 공통 build 루트 아래로 이동합니다.
// Flutter가 기대하는 정리/빌드 디렉터리 구조와 Gradle 모듈 산출물이 서로 어긋나지 않게 합니다.
subprojects {
    // 각 하위 프로젝트도 같은 공용 build 루트 아래에 산출물을 만들도록 통일합니다.
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// app 모듈 평가가 먼저 끝난 뒤 다른 하위 프로젝트가 설정을 참조하도록 순서를 고정합니다.
// Flutter/Android 플러그인 조합에서 모듈 간 설정 참조 타이밍 문제를 줄입니다.
subprojects {
    // 앱 모듈 평가가 먼저 끝난 뒤 다른 모듈이 설정을 참조하도록 순서를 고정합니다.
    project.evaluationDependsOn(":app")
}

// Gradle clean 작업을 등록해 공통 build 디렉터리를 삭제합니다.
// 루트 build 위치를 바꿨기 때문에 기본 clean 대신 새 경로를 명확히 지웁니다.
tasks.register<Delete>("clean") {
    // Gradle clean 시 공용 build 루트 전체를 지웁니다.
    delete(rootProject.layout.buildDirectory)
}
