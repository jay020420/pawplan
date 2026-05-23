// 이 헤더는 Win32Window 기본 클래스를 선언해 Windows 창 처리의 공통 기반을 제공합니다.
// FlutterWindow가 이 클래스를 상속해 실제 앱 창에 Flutter 뷰를 붙입니다.
// 메시지 처리나 창 생성 인터페이스를 바꾸면 runner 전체가 영향을 받을 수 있습니다.

#ifndef RUNNER_WIN32_WINDOW_H_
#define RUNNER_WIN32_WINDOW_H_

#include <windows.h>

#include <functional>
#include <memory>
#include <string>

// 고해상도 DPI 환경을 고려한 Win32 창 추상화 클래스입니다.
// FlutterWindow가 이 클래스를 상속해 Flutter 렌더링 창과 기본 Windows 메시지 처리를 재사용합니다.
// A class abstraction for a high DPI-aware Win32 Window. Intended to be
// inherited from by classes that wish to specialize with custom
// rendering and input handling
class Win32Window {
 public:
  // 창 위치를 나타내는 논리 좌표입니다.
  struct Point {
    unsigned int x;
    unsigned int y;
    // Win32 API가 요구하는 정수 좌표를 간단히 묶어 전달하기 위한 값 객체입니다.
    Point(unsigned int x, unsigned int y) : x(x), y(y) {}
  };

  // 창 크기를 나타내는 논리 크기입니다.
  struct Size {
    unsigned int width;
    unsigned int height;
    // 창 생성 시 DPI 보정 전의 논리 크기를 한 번에 넘기기 위한 값 객체입니다.
    Size(unsigned int width, unsigned int height)
        : width(width), height(height) {}
  };

  Win32Window();
  virtual ~Win32Window();

  // title, origin, size를 기준으로 실제 Win32 창을 생성합니다.
  // 내부에서 현재 모니터 DPI에 맞춰 위치와 크기를 보정합니다.
  // Creates a win32 window with |title| that is positioned and sized using
  // |origin| and |size|. New windows are created on the default monitor. Window
  // sizes are specified to the OS in physical pixels, hence to ensure a
  // consistent size this function will scale the inputted width and height as
  // as appropriate for the default monitor. The window is invisible until
  // |Show| is called. Returns true if the window was created successfully.
  bool Create(const std::wstring& title, const Point& origin, const Size& size);

  // 현재 창을 화면에 표시합니다.
  // Show the current window. Returns true if the window was successfully shown.
  bool Show();

  // 창과 연결된 OS 리소스를 해제합니다.
  // Release OS resources associated with window.
  void Destroy();

  // Flutter 뷰 같은 자식 HWND를 이 창 트리에 붙입니다.
  // Inserts |content| into the window tree.
  void SetChildContent(HWND content);

  // 현재 창의 HWND 핸들을 반환합니다.
  // Returns the backing Window handle to enable clients to set icon and other
  // window properties. Returns nullptr if the window has been destroyed.
  HWND GetHandle();

  // true이면 창 닫힘이 앱 종료 메시지로 이어집니다.
  // If true, closing this window will quit the application.
  void SetQuitOnClose(bool quit_on_close);

  // 현재 클라이언트 영역 크기를 반환합니다.
  // Return a RECT representing the bounds of the current client area.
  RECT GetClientArea();

 protected:
  // 기본 Win32 메시지를 처리하고 하위 클래스가 필요한 메시지를 override할 수 있게 합니다.
  // Processes and route salient window messages for mouse handling,
  // size change and DPI. Delegates handling of these to member overloads that
  // inheriting classes can handle.
  virtual LRESULT MessageHandler(HWND window,
                                 UINT const message,
                                 WPARAM const wparam,
                                 LPARAM const lparam) noexcept;

  // 창 생성 직후 하위 클래스가 초기화를 수행할 수 있는 훅입니다.
  // Called when CreateAndShow is called, allowing subclass window-related
  // setup. Subclasses should return false if setup fails.
  virtual bool OnCreate();

  // 창 파괴 직전에 하위 클래스가 정리할 수 있는 훅입니다.
  // Called when Destroy is called.
  virtual void OnDestroy();

 private:
  friend class WindowClassRegistrar;

  // OS callback called by message pump. Handles the WM_NCCREATE message which
  // is passed when the non-client area is being created and enables automatic
  // non-client DPI scaling so that the non-client area automatically
  // responds to changes in DPI. All other messages are handled by
  // MessageHandler.
  static LRESULT CALLBACK WndProc(HWND const window,
                                  UINT const message,
                                  WPARAM const wparam,
                                  LPARAM const lparam) noexcept;

  // Retrieves a class instance pointer for |window|
  static Win32Window* GetThisFromHandle(HWND const window) noexcept;

  // Update the window frame's theme to match the system theme.
  static void UpdateTheme(HWND const window);

  bool quit_on_close_ = false;

  // window handle for top level window.
  HWND window_handle_ = nullptr;

  // window handle for hosted content.
  HWND child_content_ = nullptr;
};

#endif  // RUNNER_WIN32_WINDOW_H_
