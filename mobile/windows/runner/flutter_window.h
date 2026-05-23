// 이 헤더는 Windows runner의 FlutterWindow 클래스를 선언합니다.
// Win32 창 안에서 Flutter 콘텐츠를 표시하기 위한 멤버와 수명주기 메서드를 정의합니다.
// 구현 파일을 수정할 때 이 선언과 override 관계가 맞는지 함께 확인해야 합니다.

#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "win32_window.h"

// Flutter 뷰 하나를 담는 Windows 창 클래스입니다.
// Win32Window의 창 수명주기를 상속하고, 내부에는 FlutterViewController를 보관합니다.
// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  // Win32 창 생성 직후 FlutterViewController를 만들고 자식 HWND로 붙입니다.
  // 이 단계가 성공해야 Flutter 화면이 Windows 창 안에 렌더링됩니다.
  bool OnCreate() override;
  // Win32 창이 닫힐 때 Flutter 컨트롤러를 먼저 해제합니다.
  // 엔진과 뷰가 OS 핸들을 붙잡은 채 부모 창이 사라지는 순서를 피합니다.
  void OnDestroy() override;
  // Flutter 엔진과 플러그인이 Win32 메시지를 처리할 수 있도록 메시지 경로를 확장합니다.
  // Flutter가 처리하지 않은 메시지는 부모 Win32Window 구현으로 전달됩니다.
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // 실행할 Dart 프로젝트 설정입니다.
  // The project to run.
  flutter::DartProject project_;

  // 이 창 안에서 실제 Flutter 엔진과 뷰를 관리하는 컨트롤러입니다.
  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
