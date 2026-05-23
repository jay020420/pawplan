// 이 파일은 Flutter Windows runner의 기본 Win32 창 동작을 구현합니다.
// 창 생성, 메시지 처리, 크기 변경, DPI 대응 같은 네이티브 창 관리가 포함됩니다.
// Flutter가 제공한 구조에 가깝기 때문에 앱별 변경은 필요한 경우에만 좁게 적용하는 것이 좋습니다.

#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include "resource.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// 논리 좌표를 현재 모니터 DPI에 맞는 물리 픽셀 좌표로 바꿉니다.
// Windows 데스크톱에서는 DPI 배율에 따라 같은 크기 숫자가 실제 화면에서 다르게 보일 수 있습니다.
// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// 구버전 Windows SDK에서도 런타임에 DPI API가 있으면 동적으로 사용합니다.
// API가 없으면 조용히 빠져나가 하위 Windows 환경과의 호환성을 유지합니다.
// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

// Flutter runner가 사용할 Win32 window class 이름을 반환하고, 아직 없으면 등록합니다.
// 아이콘, 커서, 메시지 처리 콜백이 이 등록 정보에 묶여 이후 CreateWindow 호출에서 재사용됩니다.
const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    // Flutter 앱 창에 사용할 Win32 window class를 한 번만 등록합니다.
    // 아이콘, 커서, 메시지 처리 함수가 여기서 연결됩니다.
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

// 모든 창 인스턴스가 사라진 뒤 등록된 window class를 해제합니다.
// 운영체제에 남는 클래스 등록을 정리해 runner 종료와 재시작을 깔끔하게 만듭니다.
void WindowClassRegistrar::UnregisterWindowClass() {
  // 마지막 창이 사라졌을 때 등록했던 window class를 해제합니다.
  // 여러 창 인스턴스가 살아 있을 때는 호출되지 않도록 active count로 보호합니다.
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

// Win32Window 인스턴스 수를 증가시켜 window class 해제 시점을 추적합니다.
// 마지막 창이 닫히기 전에는 공통 window class를 유지해야 새 메시지 처리가 안전합니다.
Win32Window::Win32Window() {
  ++g_active_window_count;
}

// Win32Window 인스턴스 수를 줄이고 남은 OS 창 리소스를 정리합니다.
// 소멸 중에도 Destroy를 호출해 명시적으로 닫지 않은 창 핸들이 남지 않게 합니다.
Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  // 창을 만들기 전에 현재 모니터 DPI를 확인해 요청 크기를 실제 픽셀 크기로 변환합니다.
  // 고해상도 모니터에서도 Flutter 뷰가 의도한 크기로 열리게 하기 위한 처리입니다.
  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      Scale(origin.x, scale_factor), Scale(origin.y, scale_factor),
      Scale(size.width, scale_factor), Scale(size.height, scale_factor),
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  return OnCreate();
}

// 생성된 Win32 창을 일반 표시 상태로 전환합니다.
// 실제 Flutter 콘텐츠는 이미 자식 HWND로 붙어 있으므로 이 함수는 창 표시만 담당합니다.
bool Win32Window::Show() {
  // 생성된 창을 일반 표시 상태로 보여줍니다.
  return ShowWindow(window_handle_, SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    // 창 생성 메시지에서 C++ 객체 포인터를 HWND userdata에 저장합니다.
    // 이후 메시지는 이 포인터를 통해 인스턴스별 MessageHandler로 전달됩니다.
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

// 인스턴스별 Win32 메시지를 처리합니다.
// 크기 변경, DPI 변경, 활성화, 테마 변경처럼 Flutter 자식 창과 동기화해야 하는 메시지를 여기서 다룹니다.
LRESULT Win32Window::MessageHandler(HWND hwnd,
                                    UINT const message,
                                    WPARAM const wparam,
                                    LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      // 창이 파괴되면 핸들을 비우고, quit_on_close가 켜져 있으면 메시지 루프 종료를 요청합니다.
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      // 모니터 DPI가 바뀌면 Windows가 제안한 새 창 크기와 위치를 적용합니다.
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_SIZE: {
      // 부모 창 크기가 바뀌면 Flutter 자식 창도 클라이언트 영역에 맞게 리사이즈합니다.
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_ACTIVATE:
      // 앱 창이 활성화되면 키보드 입력이 Flutter 뷰로 바로 들어가도록 포커스를 넘깁니다.
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      // Windows 테마가 바뀌면 타이틀바 다크모드 속성도 다시 적용합니다.
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

// Win32 창 핸들과 연결된 자식 콘텐츠를 정리합니다.
// 마지막 창이 닫히면 window class 등록도 해제해 전역 Win32 리소스를 마무리합니다.
void Win32Window::Destroy() {
  // 하위 클래스 정리 후 실제 HWND를 파괴합니다.
  // 모든 창이 닫힌 경우 window class도 해제합니다.
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

// HWND에 저장해 둔 C++ Win32Window 포인터를 다시 가져옵니다.
// 정적 WndProc에서 실제 인스턴스 메서드로 메시지를 전달하기 위한 연결점입니다.
Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  // WndProc에서 저장한 C++ 인스턴스 포인터를 HWND에서 다시 꺼냅니다.
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

// Flutter 엔진이 만든 자식 HWND를 네이티브 창 트리에 붙입니다.
// 붙인 직후 클라이언트 영역 크기에 맞춰 배치하고 입력 포커스를 넘깁니다.
void Win32Window::SetChildContent(HWND content) {
  // Flutter 뷰 HWND를 현재 Win32 창의 자식으로 붙입니다.
  // 붙인 즉시 클라이언트 영역 전체를 차지하도록 크기를 맞추고 포커스를 줍니다.
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  // 현재 창의 클라이언트 영역을 반환합니다.
  // 타이틀바와 테두리를 제외한 Flutter 렌더링 가능 영역입니다.
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

// 현재 네이티브 창 핸들을 외부 코드에 제공합니다.
// 아이콘, 타이틀, 플랫폼 채널 초기화처럼 HWND가 필요한 작업에서 사용됩니다.
HWND Win32Window::GetHandle() {
  // 외부 코드가 필요할 때 현재 HWND를 조회할 수 있게 합니다.
  return window_handle_;
}

// 창 닫기 이벤트를 앱 종료로 연결할지 결정합니다.
// 메인 창은 true로 두고, 보조 창을 만들 경우 false로 바꿔 독립적으로 닫을 수 있습니다.
void Win32Window::SetQuitOnClose(bool quit_on_close) {
  // 창 닫힘을 앱 종료로 연결할지 설정합니다.
  // 메인 창은 true로 두어 사용자가 닫으면 메시지 루프가 종료됩니다.
  quit_on_close_ = quit_on_close;
}

// 창 생성 직후 하위 클래스가 추가 초기화를 넣을 수 있는 확장 지점입니다.
// 기본 구현은 별도 작업 없이 성공을 반환합니다.
bool Win32Window::OnCreate() {
  // 하위 클래스가 창 생성 후 초기화 작업을 넣을 수 있는 확장 지점입니다.
  // No-op; provided for subclasses.
  return true;
}

// 창 파괴 직전에 하위 클래스가 정리 작업을 넣을 수 있는 확장 지점입니다.
// 기본 구현은 리소스를 직접 소유하지 않으므로 아무 작업도 하지 않습니다.
void Win32Window::OnDestroy() {
  // 하위 클래스가 창 파괴 전 정리 작업을 넣을 수 있는 확장 지점입니다.
  // No-op; provided for subclasses.
}

// Windows 개인 설정의 밝기 모드를 읽어 타이틀바 테마를 맞춥니다.
// 레지스트리 조회가 실패하면 기본 시스템 테마를 그대로 둡니다.
void Win32Window::UpdateTheme(HWND const window) {
  // Windows 개인 설정의 앱 밝기 값을 읽어 타이틀바 다크모드 속성을 맞춥니다.
  // 레지스트리 읽기에 실패하면 기본 시스템 테마를 그대로 둡니다.
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}
