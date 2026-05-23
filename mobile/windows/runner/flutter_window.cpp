// 이 파일은 Windows runner가 Flutter 뷰를 생성하고 창 안에 붙이는 동작을 구현합니다.
// 네이티브 창 수명주기와 Flutter 엔진 초기화 사이의 연결 지점입니다.
// Windows 전용 창 동작을 바꾸면 Flutter 프레임 렌더링과 플러그인 등록 순서가 영향을 받을 수 있습니다.

#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

// 실행할 Dart 프로젝트 설정을 보관하는 Flutter 호스트 창을 만듭니다.
// 실제 Flutter 엔진과 뷰 컨트롤러는 Win32 창이 생성된 뒤 OnCreate에서 초기화합니다.
FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

// FlutterWindow 소멸자는 별도 리소스 해제를 직접 하지 않습니다.
// 컨트롤러 정리는 OnDestroy에서 처리하고, 기본 Win32 정리는 부모 클래스 소멸자가 담당합니다.
FlutterWindow::~FlutterWindow() {}

// Win32 창이 만들어진 직후 FlutterViewController를 생성합니다.
// 이 컨트롤러가 Flutter 엔진과 네이티브 Windows 창 사이를 연결합니다.
bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  // Flutter 뷰의 네이티브 HWND를 자식 콘텐츠로 붙여 실제 앱 UI가 창 안에 렌더링되게 합니다.
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

// 창이 닫힐 때 Flutter 컨트롤러를 먼저 해제합니다.
// 엔진과 뷰가 Windows 핸들을 참조하므로 기본 Win32 정리 전에 포인터를 비웁니다.
void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

// Flutter 엔진과 플러그인이 먼저 Win32 메시지를 처리할 기회를 주고, 남은 메시지는 기본 Win32Window로 넘깁니다.
// 폰트 변경처럼 Flutter 쪽 갱신이 필요한 메시지는 여기서 추가 처리합니다.
LRESULT FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      // 시스템 폰트가 바뀌면 Flutter 엔진에도 다시 읽도록 알려 텍스트 렌더링을 최신 상태로 맞춥니다.
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
