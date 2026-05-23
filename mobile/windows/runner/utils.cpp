// 이 파일은 Windows runner에서 반복해서 쓰는 작은 유틸리티 함수를 구현합니다.
// 문자열 변환, 명령행 처리처럼 Win32 API 주변의 보조 로직을 한곳에 둡니다.
// 플랫폼 API 호출이 들어가므로 인코딩과 메모리 수명에 주의해서 수정해야 합니다.

#include "utils.h"

#include <flutter_windows.h>
#include <io.h>
#include <stdio.h>
#include <windows.h>

#include <iostream>

// 디버거 실행이나 flutter run 환경에서 표준 출력이 보이도록 콘솔을 연결합니다.
// 로그를 확인할 수 있어 Windows runner 문제를 디버깅하기 쉬워집니다.
void CreateAndAttachConsole() {
  if (::AllocConsole()) {
    FILE *unused;
    if (freopen_s(&unused, "CONOUT$", "w", stdout)) {
      _dup2(_fileno(stdout), 1);
    }
    if (freopen_s(&unused, "CONOUT$", "w", stderr)) {
      _dup2(_fileno(stdout), 2);
    }
    std::ios::sync_with_stdio();
    FlutterDesktopResyncOutputStreams();
  }
}

// Windows의 UTF-16 명령행 인자를 Flutter 엔진에 전달할 UTF-8 문자열 목록으로 바꿉니다.
// 첫 번째 인자는 실행 파일 이름이므로 Dart 엔트리포인트 인자에서는 제외합니다.
std::vector<std::string> GetCommandLineArguments() {
  // Convert the UTF-16 command line arguments to UTF-8 for the Engine to use.
  int argc;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return std::vector<std::string>();
  }

  std::vector<std::string> command_line_arguments;

  // Skip the first argument as it's the binary name.
  for (int i = 1; i < argc; i++) {
    command_line_arguments.push_back(Utf8FromUtf16(argv[i]));
  }

  ::LocalFree(argv);

  return command_line_arguments;
}

// Win32 API가 쓰는 UTF-16 문자열을 Flutter/Dart 쪽에서 다루기 쉬운 UTF-8 문자열로 변환합니다.
// 변환 실패나 null 입력은 빈 문자열로 처리해 호출부가 예외 없이 진행하게 합니다.
std::string Utf8FromUtf16(const wchar_t* utf16_string) {
  if (utf16_string == nullptr) {
    return std::string();
  }
  unsigned int target_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      -1, nullptr, 0, nullptr, nullptr)
    -1; // remove the trailing null character
  int input_length = (int)wcslen(utf16_string);
  std::string utf8_string;
  if (target_length == 0 || target_length > utf8_string.max_size()) {
    return utf8_string;
  }
  utf8_string.resize(target_length);
  int converted_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      input_length, utf8_string.data(), target_length, nullptr, nullptr);
  if (converted_length == 0) {
    return std::string();
  }
  return utf8_string;
}
