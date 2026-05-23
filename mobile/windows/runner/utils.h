// 이 헤더는 Windows runner 유틸리티 함수의 선언을 제공합니다.
// 여러 C++ 소스 파일이 같은 보조 함수를 사용할 수 있도록 인터페이스를 분리합니다.
// 함수 시그니처를 바꾸면 호출하는 모든 runner 파일을 함께 확인해야 합니다.

#ifndef RUNNER_UTILS_H_
#define RUNNER_UTILS_H_

#include <string>
#include <vector>

// 현재 프로세스에 콘솔을 붙이고 stdout/stderr를 콘솔로 보냅니다.
// Windows runner와 Flutter 라이브러리 로그를 같은 콘솔에서 볼 수 있게 합니다.
// Creates a console for the process, and redirects stdout and stderr to
// it for both the runner and the Flutter library.
void CreateAndAttachConsole();

// UTF-16 wchar_t 문자열을 UTF-8 std::string으로 변환합니다.
// Windows API와 Flutter 엔진 사이의 문자열 인코딩 경계에서 사용합니다.
// Takes a null-terminated wchar_t* encoded in UTF-16 and returns a std::string
// encoded in UTF-8. Returns an empty std::string on failure.
std::string Utf8FromUtf16(const wchar_t* utf16_string);

// 명령행 인자를 UTF-8 문자열 목록으로 가져옵니다.
// 첫 번째 실행 파일 이름은 구현부에서 제외하고 Dart 엔트리포인트 인자만 반환합니다.
// Gets the command line arguments passed in as a std::vector<std::string>,
// encoded in UTF-8. Returns an empty std::vector<std::string> on failure.
std::vector<std::string> GetCommandLineArguments();

#endif  // RUNNER_UTILS_H_
