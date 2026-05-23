# 이 파일은 Flutter Windows 앱 전체 빌드를 구성하는 최상위 CMake 설정입니다.
# Windows 실행 파일을 만들기 위해 Flutter 도구가 생성한 하위 빌드와 runner 대상을 연결합니다.
# 네이티브 Windows 빌드 옵션을 바꿀 때는 Flutter 생성 파일과 수동 runner 코드의 책임을 구분해야 합니다.

# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
# Windows 앱 타깃 이름과 C++ 언어 사용을 CMake 프로젝트에 선언합니다.
# 하위 runner와 Flutter managed 디렉터리가 이 프로젝트 설정을 기준으로 빌드됩니다.
project(pawplan_mobile LANGUAGES CXX)

# Windows에서 생성될 실행 파일 이름입니다.
# Flutter 도구와 runner 하위 CMake가 이 값을 공유하므로 여기서만 바꿔야 합니다.
# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "pawplan_mobile")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
# Visual Studio 같은 멀티 구성 생성기와 Ninja 같은 단일 구성 생성기를 모두 지원합니다.
# 단일 구성에서는 기본 빌드 모드를 Debug로 둬 로컬 개발 실행이 바로 가능하게 합니다.
if(IS_MULTICONFIG)
  # Visual Studio처럼 여러 구성을 한 솔루션에서 다루는 생성기에 Debug/Profile/Release 구성을 노출합니다.
  # Flutter의 세 가지 빌드 모드를 CMake 구성 이름과 맞춰 둡니다.
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    # 단일 구성 생성기에서는 기본 빌드를 Debug로 둡니다.
    # 명시적 설정이 없을 때도 로컬 개발 실행이 빠르게 동작하도록 하기 위한 기본값입니다.
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
# Profile 모드의 공유 라이브러리 링크 플래그를 Release와 맞춥니다.
# Flutter profile 빌드가 성능 특성은 Release에 가깝지만 디버깅 정보는 일부 유지하도록 합니다.
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
# Profile 모드의 C 컴파일 플래그를 Release 기준으로 맞춥니다.
# C 소스가 추가되더라도 Flutter profile 빌드와 같은 최적화 기준을 따르게 합니다.
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
# Profile 모드의 C++ 컴파일 플래그를 Release 기준으로 맞춥니다.
# runner와 플러그인 C++ 코드가 profile 모드에서 Debug 설정으로 잘못 빌드되지 않게 합니다.
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# runner와 플러그인 대상에 공통 적용할 C++ 빌드 옵션입니다.
# 경고를 오류로 처리해 Windows 네이티브 코드 변경 시 문제를 빠르게 드러냅니다.
# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  # Flutter Windows runner와 플러그인 wrapper가 모두 C++17 기능을 사용할 수 있게 합니다.
  # 표준 버전을 한 곳에서 지정해 하위 타깃별 설정 차이를 줄입니다.
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  # 높은 경고 수준과 경고-as-error 정책을 적용합니다.
  # 사용하지 않는 매개변수 경고는 Flutter 템플릿 코드에서 자주 발생하므로 제외합니다.
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  # MSVC 예외 처리 모델을 명시합니다.
  # C++ 예외 설정이 암묵적으로 달라지는 것을 막아 Windows 빌드 재현성을 높입니다.
  target_compile_options(${TARGET} PRIVATE /EHsc)
  # 표준 라이브러리 예외 사용을 끕니다.
  # Flutter 템플릿의 기본 runner 정책을 유지해 바이너리 특성을 예측 가능하게 합니다.
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  # Debug 구성에서만 _DEBUG 전처리 매크로를 설정합니다.
  # 코드나 라이브러리가 디버그 전용 분기를 판단할 때 CMake 구성과 일치하게 합니다.
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
# Flutter 엔진과 생성 플러그인 빌드 규칙을 포함합니다.
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
# 실제 Windows 실행 파일 runner 대상을 추가합니다.
add_subdirectory("runner")


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  # install 결과를 실행 파일 옆 번들 디렉터리로 고정합니다.
  # Visual Studio에서 빌드 직후 실행해도 필요한 DLL과 assets를 같은 위치에서 찾게 합니다.
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

# Flutter asset과 ICU 데이터가 들어갈 data 디렉터리를 지정합니다.
# runner 실행 파일은 이 위치의 flutter_assets를 기준으로 Dart 리소스를 찾습니다.
set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
# Flutter DLL과 플러그인 DLL은 실행 파일 옆 루트 번들 디렉터리에 둡니다.
# Windows DLL 검색 경로가 실행 파일 위치를 우선하기 때문에 가장 단순한 배치입니다.
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

# 실행 파일, Flutter DLL, ICU 데이터, 플러그인 라이브러리를 실행 파일 옆에 복사합니다.
# Windows runner는 이 배치 구조를 기준으로 data/flutter_assets와 DLL을 찾습니다.
install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

# Flutter 엔진이 문자열과 국제화 처리를 위해 사용하는 ICU 데이터 파일을 번들에 복사합니다.
# 이 파일이 빠지면 Windows 실행 파일이 시작 단계에서 실패할 수 있습니다.
install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

# Flutter 엔진 DLL을 실행 파일 옆에 복사합니다.
# runner는 런타임에 이 DLL을 로드해 Dart/Flutter UI를 구동합니다.
install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  # 플러그인이 제공하는 네이티브 DLL을 함께 번들링합니다.
  # 누락되면 특정 플러그인 기능이 런타임에 로드 실패를 일으킬 수 있습니다.
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
# Dart native assets가 있으면 실행 파일 옆에 복사합니다.
# ffi 기반 패키지가 생성한 산출물을 Windows 번들에 포함하기 위한 단계입니다.
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
# 이전 빌드의 오래된 Flutter assets를 먼저 지웁니다.
# 삭제 없이 덮어쓰기만 하면 제거된 asset이 번들에 남아 잘못 참조될 수 있습니다.
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
# 새로 빌드된 Flutter assets 디렉터리를 data 아래로 복사합니다.
# Dart 코드와 이미지/font 리소스가 실행 시 동일한 번들 구조에서 발견됩니다.
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
