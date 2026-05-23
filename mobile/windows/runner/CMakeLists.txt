# 이 파일은 Windows runner 실행 파일을 빌드하기 위한 CMake 설정입니다.
# C++ 소스, 리소스, 매니페스트를 묶어 Flutter 앱을 감싸는 Windows 프로그램을 만듭니다.
# 창 동작이나 리소스를 바꿀 때는 여기에 포함된 파일 목록이 함께 맞는지 확인해야 합니다.

cmake_minimum_required(VERSION 3.14)
# runner 하위 프로젝트를 C++ 프로젝트로 선언합니다.
# 실제 실행 파일 소스와 리소스는 이 디렉터리의 타깃 설정에 묶입니다.
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
# runner 실행 파일에 포함할 C++ 소스, 리소스, 매니페스트 목록입니다.
# 네이티브 Windows 파일을 추가하면 이 목록에도 넣어야 실제 빌드에 포함됩니다.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
# Flutter 빌드 버전을 C++ 코드에서도 참조할 수 있도록 전처리 상수로 전달합니다.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
# Flutter major 버전을 C++ 전처리 매크로로 전달합니다.
# about 정보나 조건부 코드가 필요할 때 Dart 빌드 버전과 동일한 값을 참조할 수 있습니다.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
# Flutter minor 버전을 C++ 전처리 매크로로 전달합니다.
# 네이티브 runner가 표시하는 버전 정보가 pubspec/build 산출물과 어긋나지 않게 합니다.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
# Flutter patch 버전을 C++ 전처리 매크로로 전달합니다.
# 릴리스 진단용 버전 문자열을 네이티브 코드에서도 구성할 수 있게 합니다.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
# Flutter build 번호를 C++ 전처리 매크로로 전달합니다.
# 빌드 메타데이터가 있는 경우 Windows runner에서도 같은 값을 사용할 수 있습니다.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
# flutter_wrapper_app은 Flutter 뷰 컨트롤러를 제공하고, dwmapi는 타이틀바 테마 적용에 사용됩니다.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
# Windows DWM API를 링크합니다.
# runner가 어두운 제목 표시줄 같은 Windows 테마 속성을 적용할 때 필요합니다.
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
# 최상위 CMake 소스 디렉터리를 include 경로에 추가합니다.
# generated plugin registrant와 runner 소스가 공통 헤더를 안정적으로 찾게 합니다.
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
