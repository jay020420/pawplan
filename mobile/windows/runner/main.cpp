// 이 파일은 Windows 데스크톱 앱의 네이티브 실행 진입점입니다.
// 프로그램 시작 시 창을 만들고 메시지 루프를 돌려 Flutter 화면이 Windows 앱처럼 실행되게 합니다.
// 시작 옵션이나 창 생성 순서를 바꾸면 Windows runner 전체 동작에 직접 영향을 줍니다.

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Windows 데스크톱 앱의 실제 시작 함수입니다.
  // Flutter 엔진을 만들기 전에 콘솔 연결, COM 초기화, Dart 프로젝트 설정을 순서대로 준비합니다.
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  // 명령행 인자는 Flutter 엔진이 이해할 수 있도록 UTF-8 문자열 목록으로 변환해 전달합니다.
  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  // Flutter 콘텐츠를 담을 Win32 창을 만들고 기본 크기를 지정합니다.
  // 창 생성 실패는 앱 시작 실패로 보고 즉시 종료합니다.
  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"pawplan_mobile", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  // 표준 Win32 메시지 루프입니다.
  // 사용자가 창을 닫아 WM_QUIT이 들어올 때까지 입력과 창 메시지를 계속 처리합니다.
  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
