# 이 파일은 Windows 빌드에서 Flutter 엔진과 생성된 플러그인 연결을 담당하는 CMake 설정입니다.
# Flutter 도구가 관리하는 영역이라 앱 로직보다는 엔진 번들링과 플러그인 등록이 핵심입니다.
# Flutter 업그레이드로 다시 생성될 수 있으므로 수동 변경은 최소화하는 것이 안전합니다.

# This file controls Flutter-level build steps. It should not be edited.
cmake_minimum_required(VERSION 3.14)

# Flutter 도구가 생성한 임시 Windows 빌드 산출물 디렉터리를 가리킵니다.
# generated_config, wrapper 소스, flutter_windows.dll 같은 파일이 이 위치에서 제공됩니다.
set(EPHEMERAL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/ephemeral")

# Configuration provided via flutter tool.
# Flutter 도구가 생성한 빌드 경로와 환경 설정을 읽습니다.
# 이 파일은 flutter pub/build 과정에서 갱신될 수 있으므로 생성 설정을 우선합니다.
include(${EPHEMERAL_DIR}/generated_config.cmake)

# TODO: Move the rest of this into files in ephemeral. See
# https://github.com/flutter/flutter/issues/57146.
set(WRAPPER_ROOT "${EPHEMERAL_DIR}/cpp_client_wrapper")

# Set fallback configurations for older versions of the flutter tool.
if (NOT DEFINED FLUTTER_TARGET_PLATFORM)
  # 오래된 Flutter 도구가 대상 플랫폼 값을 제공하지 않는 경우 Windows x64를 기본값으로 둡니다.
  # 최신 Flutter에서는 generated_config가 이 값을 채우므로 후퇴 경로로만 사용됩니다.
  set(FLUTTER_TARGET_PLATFORM "windows-x64")
endif()

# === Flutter Library ===
# Windows 실행 시 필요한 Flutter 엔진 DLL 위치입니다.
set(FLUTTER_LIBRARY "${EPHEMERAL_DIR}/flutter_windows.dll")

# Published to parent scope for install step.
# 상위 CMake 설치 단계가 DLL, ICU 데이터, AOT 라이브러리를 복사할 수 있게 값을 부모 스코프로 내보냅니다.
set(FLUTTER_LIBRARY ${FLUTTER_LIBRARY} PARENT_SCOPE)
# ICU 데이터 파일 경로를 상위 install 단계로 전달합니다.
# 최종 번들 복사 규칙이 이 값을 사용해 data 디렉터리에 파일을 배치합니다.
set(FLUTTER_ICU_DATA_FILE "${EPHEMERAL_DIR}/icudtl.dat" PARENT_SCOPE)
# Flutter 프로젝트 빌드 산출물 루트를 상위 CMake로 전달합니다.
# assets와 native_assets 복사 단계가 이 경로를 기준으로 동작합니다.
set(PROJECT_BUILD_DIR "${PROJECT_DIR}/build/" PARENT_SCOPE)
# Profile/Release에서 생성되는 AOT 라이브러리 경로를 상위 CMake로 전달합니다.
# Debug 빌드에는 사용되지 않지만 릴리스 번들 설치 단계에서 필요합니다.
set(AOT_LIBRARY "${PROJECT_DIR}/build/windows/app.so" PARENT_SCOPE)

list(APPEND FLUTTER_LIBRARY_HEADERS
  "flutter_export.h"
  "flutter_windows.h"
  "flutter_messenger.h"
  "flutter_plugin_registrar.h"
  "flutter_texture_registrar.h"
)
list(TRANSFORM FLUTTER_LIBRARY_HEADERS PREPEND "${EPHEMERAL_DIR}/")
# Flutter 엔진 헤더와 import library를 제공하는 인터페이스 타깃을 만듭니다.
# 실제 바이너리를 빌드하지 않고 include/link 설정만 하위 타깃에 전파합니다.
add_library(flutter INTERFACE)
# runner와 wrapper가 Flutter 헤더와 import library를 참조할 수 있게 하는 인터페이스 타깃입니다.
target_include_directories(flutter INTERFACE
  "${EPHEMERAL_DIR}"
)
# runner와 wrapper가 flutter_windows.dll의 import library에 링크되도록 합니다.
# Windows 실행 파일은 이 설정을 통해 Flutter 엔진 심볼을 참조합니다.
target_link_libraries(flutter INTERFACE "${FLUTTER_LIBRARY}.lib")
add_dependencies(flutter flutter_assemble)

# === Wrapper ===
list(APPEND CPP_WRAPPER_SOURCES_CORE
  "core_implementations.cc"
  "standard_codec.cc"
)
list(TRANSFORM CPP_WRAPPER_SOURCES_CORE PREPEND "${WRAPPER_ROOT}/")
list(APPEND CPP_WRAPPER_SOURCES_PLUGIN
  "plugin_registrar.cc"
)
list(TRANSFORM CPP_WRAPPER_SOURCES_PLUGIN PREPEND "${WRAPPER_ROOT}/")
list(APPEND CPP_WRAPPER_SOURCES_APP
  "flutter_engine.cc"
  "flutter_view_controller.cc"
)
list(TRANSFORM CPP_WRAPPER_SOURCES_APP PREPEND "${WRAPPER_ROOT}/")

# Wrapper sources needed for a plugin.
# 플러그인이 Flutter 엔진과 통신할 때 필요한 C++ wrapper 라이브러리입니다.
add_library(flutter_wrapper_plugin STATIC
  ${CPP_WRAPPER_SOURCES_CORE}
  ${CPP_WRAPPER_SOURCES_PLUGIN}
)
apply_standard_settings(flutter_wrapper_plugin)
set_target_properties(flutter_wrapper_plugin PROPERTIES
  POSITION_INDEPENDENT_CODE ON)
set_target_properties(flutter_wrapper_plugin PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
# 플러그인 wrapper가 Flutter 엔진 인터페이스 설정을 상속하도록 연결합니다.
# include 경로와 import library 링크가 wrapper 타깃에 전파됩니다.
target_link_libraries(flutter_wrapper_plugin PUBLIC flutter)
# 플러그인 wrapper의 공개 헤더 경로를 등록합니다.
# 네이티브 플러그인 코드가 registrar wrapper 타입을 include할 수 있게 합니다.
target_include_directories(flutter_wrapper_plugin PUBLIC
  "${WRAPPER_ROOT}/include"
)
add_dependencies(flutter_wrapper_plugin flutter_assemble)

# Wrapper sources needed for the runner.
# runner가 Flutter 엔진과 FlutterViewController를 사용할 때 필요한 wrapper 라이브러리입니다.
add_library(flutter_wrapper_app STATIC
  ${CPP_WRAPPER_SOURCES_CORE}
  ${CPP_WRAPPER_SOURCES_APP}
)
apply_standard_settings(flutter_wrapper_app)
# runner용 wrapper가 Flutter 엔진 인터페이스 설정을 상속하도록 연결합니다.
# FlutterViewController 같은 앱 wrapper 타입을 runner에서 사용할 수 있게 합니다.
target_link_libraries(flutter_wrapper_app PUBLIC flutter)
# runner가 앱 wrapper 헤더를 include할 수 있도록 공개 include 경로를 지정합니다.
# flutter_window.cpp는 이 경로의 C++ wrapper API를 사용합니다.
target_include_directories(flutter_wrapper_app PUBLIC
  "${WRAPPER_ROOT}/include"
)
add_dependencies(flutter_wrapper_app flutter_assemble)

# === Flutter tool backend ===
# _phony_ is a non-existent file to force this command to run every time,
# since currently there's no way to get a full input/output list from the
# flutter tool.
set(PHONY_OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/_phony_")
set_source_files_properties("${PHONY_OUTPUT}" PROPERTIES SYMBOLIC TRUE)
# Flutter tool backend를 호출해 엔진 산출물, wrapper 소스, 앱 assets를 준비합니다.
# phony output을 포함해 매 빌드마다 Flutter 쪽 산출물이 최신인지 확인하게 합니다.
add_custom_command(
  OUTPUT ${FLUTTER_LIBRARY} ${FLUTTER_LIBRARY_HEADERS}
    ${CPP_WRAPPER_SOURCES_CORE} ${CPP_WRAPPER_SOURCES_PLUGIN}
    ${CPP_WRAPPER_SOURCES_APP}
    ${PHONY_OUTPUT}
  COMMAND ${CMAKE_COMMAND} -E env
    ${FLUTTER_TOOL_ENVIRONMENT}
    "${FLUTTER_ROOT}/packages/flutter_tools/bin/tool_backend.bat"
      ${FLUTTER_TARGET_PLATFORM} $<CONFIG>
  VERBATIM
)
add_custom_target(flutter_assemble DEPENDS
  "${FLUTTER_LIBRARY}"
  ${FLUTTER_LIBRARY_HEADERS}
  ${CPP_WRAPPER_SOURCES_CORE}
  ${CPP_WRAPPER_SOURCES_PLUGIN}
  ${CPP_WRAPPER_SOURCES_APP}
)
