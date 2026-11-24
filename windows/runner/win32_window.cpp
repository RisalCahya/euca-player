#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include <algorithm>
#include <cmath>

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
constexpr const wchar_t kWindowStateRegistryKey[] =
    L"Software\\EUCA Player\\Window";

#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif

#ifndef DWMWCP_ROUND
#define DWMWCP_ROUND 2
#endif

#ifndef DWMWA_SYSTEMBACKDROP_TYPE
#define DWMWA_SYSTEMBACKDROP_TYPE 38
#endif

#ifndef DWMSBT_TRANSIENTWINDOW
#define DWMSBT_TRANSIENTWINDOW 3
#endif
#ifndef DWMWA_BORDER_COLOR
#define DWMWA_BORDER_COLOR 34
#endif

constexpr int kDynamicWidth = 230;
constexpr int kDynamicHeight = 56;

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

bool ReadWindowValue(const wchar_t* name, DWORD* value) {
  HKEY key = nullptr;
  if (RegOpenKeyEx(HKEY_CURRENT_USER, kWindowStateRegistryKey, 0,
                   KEY_QUERY_VALUE, &key) != ERROR_SUCCESS) {
    return false;
  }
  DWORD size = sizeof(*value);
  const LSTATUS status =
      RegQueryValueEx(key, name, nullptr, nullptr,
                      reinterpret_cast<BYTE*>(value), &size);
  RegCloseKey(key);
  return status == ERROR_SUCCESS && size == sizeof(*value);
}

bool WriteWindowValue(const wchar_t* name, DWORD value) {
  HKEY key = nullptr;
  if (RegCreateKeyEx(HKEY_CURRENT_USER, kWindowStateRegistryKey, 0, nullptr, 0,
                     KEY_SET_VALUE, nullptr, &key, nullptr) != ERROR_SUCCESS) {
    return false;
  }
  const LSTATUS status =
      RegSetValueEx(key, name, 0, REG_DWORD,
                    reinterpret_cast<const BYTE*>(&value), sizeof(value));
  RegCloseKey(key);
  return status == ERROR_SUCCESS;
}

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

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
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

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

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
  RestoreWindowState();

  return OnCreate();
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_, SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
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

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      RECT new_bounds = *reinterpret_cast<RECT*>(lparam);
      if (dynamic_mode_) {
        new_bounds = ClampToMonitor(new_bounds);
      }
      const UINT flags = dynamic_mode_
                             ? SWP_NOACTIVATE
                             : SWP_NOZORDER | SWP_NOACTIVATE;
      SetWindowPos(hwnd, dynamic_mode_ ? HWND_TOPMOST : nullptr, new_bounds.left,
                   new_bounds.top, new_bounds.right - new_bounds.left,
                   new_bounds.bottom - new_bounds.top, flags);
      if (dynamic_mode_) {
        ApplyDynamicWindowComposition();
      }

      return 0;
    }
    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_ENTERSIZEMOVE:
      in_move_loop_ = true;
      return 0;

    case WM_EXITSIZEMOVE:
      in_move_loop_ = false;
      // A resize requested during the move loop is applied now. Resizing
      // mid-loop makes Windows re-apply its original size on the next move.
      if (has_pending_size_) {
        has_pending_size_ = false;
        SetWindowSize(pending_width_, pending_height_);
      }
      if (!SaveWindowState()) {
        OutputDebugStringW(L"EUCA: Failed to save window position.\n");
      }
      return 0;

    case WM_MOVING:
      if (dynamic_mode_) {
        RECT* bounds = reinterpret_cast<RECT*>(lparam);
        const LONG width = bounds->right - bounds->left;
        const LONG height = bounds->bottom - bounds->top;
        RECT expanded = {bounds->left, bounds->top,
                         bounds->left + std::max(width, static_cast<LONG>(ScaleForWindow(330))),
                         bounds->top + std::max(height, static_cast<LONG>(ScaleForWindow(86)))};
        expanded = ClampToMonitor(expanded);
        *bounds = {expanded.left, expanded.top, expanded.left + width,
                   expanded.top + height};
        return TRUE;
      }
      break;

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

bool Win32Window::IsDynamicMode() const {
  return dynamic_mode_;
}

bool Win32Window::SetDynamicMode(bool enabled) {
  if (!window_handle_) {
    return false;
  }
  if (enabled == dynamic_mode_) {
    return true;
  }

  RECT bounds{};
  GetWindowRect(window_handle_, &bounds);
  if (enabled) {
    normal_bounds_ = bounds;
    has_normal_bounds_ = true;
    normal_style_ = static_cast<DWORD>(GetWindowLongPtr(window_handle_, GWL_STYLE));
    normal_extended_style_ =
        static_cast<DWORD>(GetWindowLongPtr(window_handle_, GWL_EXSTYLE));
    dynamic_mode_ = true;
    ApplyDynamicWindowStyle(true);
    bounds = DynamicWindowBounds();
    if (!SetWindowPos(window_handle_, HWND_TOPMOST, bounds.left, bounds.top,
                      bounds.right - bounds.left, bounds.bottom - bounds.top,
                      SWP_FRAMECHANGED | SWP_NOACTIVATE)) {
      dynamic_mode_ = false;
      ApplyDynamicWindowStyle(false);
      return false;
    }
    ApplyDynamicWindowComposition();
  } else {
    dynamic_mode_ = false;
    ApplyDynamicWindowStyle(false);
    if (has_normal_bounds_) {
      bounds = ClampToMonitor(normal_bounds_);
    }
    if (!SetWindowPos(window_handle_, HWND_NOTOPMOST, bounds.left, bounds.top,
                      bounds.right - bounds.left, bounds.bottom - bounds.top,
                      SWP_FRAMECHANGED | SWP_NOACTIVATE)) {
      dynamic_mode_ = true;
      ApplyDynamicWindowStyle(true);
      return false;
    }
    SetWindowRgn(window_handle_, nullptr, TRUE);
  }
  return SaveWindowState();
}

bool Win32Window::SetWindowSize(double logical_width, double logical_height) {
  if (!window_handle_ || !dynamic_mode_ ||
      !std::isfinite(logical_width) || !std::isfinite(logical_height) ||
      logical_width <= 0 || logical_height <= 0) {
    return false;
  }
  if (in_move_loop_) {
    pending_width_ = logical_width;
    pending_height_ = logical_height;
    has_pending_size_ = true;
    return true;
  }
  RECT bounds{};
  GetWindowRect(window_handle_, &bounds);
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfo(MonitorFromWindow(window_handle_, MONITOR_DEFAULTTONEAREST),
                      &info)) {
    return false;
  }
  bounds.right = std::min(bounds.left + ScaleForWindow(logical_width),
                          info.rcWork.right);
  bounds.bottom = std::min(bounds.top + ScaleForWindow(logical_height),
                           info.rcWork.bottom);
  if (!SetWindowPos(window_handle_, HWND_TOPMOST, bounds.left, bounds.top,
                    bounds.right - bounds.left, bounds.bottom - bounds.top,
                    SWP_NOACTIVATE)) {
    return false;
  }
  ApplyDynamicWindowComposition();
  return true;
}

bool Win32Window::StartWindowDrag() {
  if (!window_handle_ || !dynamic_mode_) {
    return false;
  }
  // The request is posted asynchronously; without the button held, the move
  // loop would start on a finished click and follow the cursor on its own.
  const int primary_button =
      GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
  if ((GetAsyncKeyState(primary_button) & 0x8000) == 0) {
    return true;
  }
  POINT cursor{};
  if (!GetCursorPos(&cursor)) return false;
  ReleaseCapture();
  return PostMessage(window_handle_, WM_NCLBUTTONDOWN, HTCAPTION,
                     MAKELPARAM(cursor.x, cursor.y)) != FALSE;
}

bool Win32Window::SaveWindowState() {
  if (!window_handle_) {
    return false;
  }
  RECT current{};
  GetWindowRect(window_handle_, &current);
  bool saved = WriteWindowValue(L"dynamic", dynamic_mode_ ? 1 : 0);
  const RECT normal = dynamic_mode_ && has_normal_bounds_
                          ? normal_bounds_
                          : current;
  saved = WriteWindowValue(L"normalX", static_cast<DWORD>(normal.left)) &&
          WriteWindowValue(L"normalY", static_cast<DWORD>(normal.top)) &&
          WriteWindowValue(L"normalWidth",
                           static_cast<DWORD>(normal.right - normal.left)) &&
          WriteWindowValue(L"normalHeight",
                           static_cast<DWORD>(normal.bottom - normal.top)) &&
          saved;
  if (dynamic_mode_) {
    saved = WriteWindowValue(L"dynamicX", static_cast<DWORD>(current.left)) &&
            WriteWindowValue(L"dynamicY", static_cast<DWORD>(current.top)) &&
            saved;
  }
  return saved;
}

void Win32Window::RestoreWindowState() {
  normal_style_ = static_cast<DWORD>(GetWindowLongPtr(window_handle_, GWL_STYLE));
  normal_extended_style_ =
      static_cast<DWORD>(GetWindowLongPtr(window_handle_, GWL_EXSTYLE));

  DWORD x = 0;
  DWORD y = 0;
  DWORD width = 0;
  DWORD height = 0;
  if (ReadWindowValue(L"normalX", &x) && ReadWindowValue(L"normalY", &y) &&
      ReadWindowValue(L"normalWidth", &width) &&
      ReadWindowValue(L"normalHeight", &height) && width > 0 && height > 0) {
    normal_bounds_ = {static_cast<LONG>(x), static_cast<LONG>(y),
                      static_cast<LONG>(x + width),
                      static_cast<LONG>(y + height)};
    normal_bounds_ = ClampToMonitor(normal_bounds_);
    has_normal_bounds_ = true;
  }

  DWORD dynamic = 0;
  if (ReadWindowValue(L"dynamic", &dynamic) && dynamic != 0) {
    dynamic_mode_ = true;
    ApplyDynamicWindowStyle(true);
    RECT bounds = DynamicWindowBounds();
    SetWindowPos(window_handle_, HWND_TOPMOST, bounds.left, bounds.top,
                 bounds.right - bounds.left, bounds.bottom - bounds.top,
                 SWP_FRAMECHANGED | SWP_NOACTIVATE);
    ApplyDynamicWindowComposition();
  } else if (has_normal_bounds_) {
    SetWindowPos(window_handle_, nullptr, normal_bounds_.left, normal_bounds_.top,
                 normal_bounds_.right - normal_bounds_.left,
                 normal_bounds_.bottom - normal_bounds_.top,
                 SWP_NOZORDER | SWP_NOACTIVATE);
  }
}

void Win32Window::ApplyDynamicWindowStyle(bool enabled) {
  if (!window_handle_) {
    return;
  }
  if (enabled) {
    const LONG_PTR style = GetWindowLongPtr(window_handle_, GWL_STYLE);
    const LONG_PTR frameless =
        (style & ~(WS_CAPTION | WS_THICKFRAME | WS_SYSMENU | WS_MINIMIZEBOX |
                   WS_MAXIMIZEBOX | WS_BORDER | WS_DLGFRAME)) |
        WS_POPUP;
    SetWindowLongPtr(window_handle_, GWL_STYLE, frameless);
    SetWindowLongPtr(window_handle_, GWL_EXSTYLE,
                     normal_extended_style_ &
                         ~(WS_EX_CLIENTEDGE | WS_EX_WINDOWEDGE | WS_EX_STATICEDGE));
  } else {
    SetWindowLongPtr(window_handle_, GWL_STYLE, normal_style_);
    SetWindowLongPtr(window_handle_, GWL_EXSTYLE, normal_extended_style_);
  }
  const DWORD backdrop = 1;
  DwmSetWindowAttribute(window_handle_, DWMWA_SYSTEMBACKDROP_TYPE, &backdrop,
                        sizeof(backdrop));
  const DWORD border = enabled ? 0xFFFFFFFE : 0xFFFFFFFF;
  DwmSetWindowAttribute(window_handle_, DWMWA_BORDER_COLOR, &border,
                        sizeof(border));
  const DWORD rendering = enabled ? DWMNCRP_DISABLED : DWMNCRP_USEWINDOWSTYLE;
  DwmSetWindowAttribute(window_handle_, DWMWA_NCRENDERING_POLICY, &rendering,
                        sizeof(rendering));
  const MARGINS frame_margins = enabled ? MARGINS{-1, -1, -1, -1}
                                        : MARGINS{0, 0, 0, 0};
  DwmExtendFrameIntoClientArea(window_handle_, &frame_margins);
}

void Win32Window::ApplyDynamicWindowComposition() {
  if (!window_handle_ || !dynamic_mode_) {
    return;
  }
  // The pill shape is drawn (with antialiasing) by Flutter on a per-pixel
  // alpha surface. A window region would clip it to a binary, aliased edge, so
  // none is applied and the whole client area is composed as glass instead.
  // Setting HKCU\Software\EUCA Player\Window\dynamicRegionFallback to 1 restores
  // a rounded region for systems whose compositor cannot blend the alpha.
  static const bool use_region_fallback = [] {
    DWORD value = 0;
    return ReadWindowValue(L"dynamicRegionFallback", &value) && value != 0;
  }();
  if (use_region_fallback) {
    RECT bounds{};
    GetWindowRect(window_handle_, &bounds);
    const int diameter = ScaleForWindow(56);
    HRGN region = CreateRoundRectRgn(0, 0, bounds.right - bounds.left + 1,
                                     bounds.bottom - bounds.top + 1, diameter,
                                     diameter);
    if (SetWindowRgn(window_handle_, region, TRUE) == 0) {
      DeleteObject(region);
    }
    const MARGINS no_glass{0, 0, 0, 0};
    DwmExtendFrameIntoClientArea(window_handle_, &no_glass);
  } else {
    SetWindowRgn(window_handle_, nullptr, TRUE);
    const MARGINS glass{-1, -1, -1, -1};
    DwmExtendFrameIntoClientArea(window_handle_, &glass);
  }
  const DWORD preference = 1;
  DwmSetWindowAttribute(window_handle_, DWMWA_WINDOW_CORNER_PREFERENCE,
                        &preference, sizeof(preference));
}

RECT Win32Window::DynamicWindowBounds() const {
  DWORD saved_x = 0;
  DWORD saved_y = 0;
  const int width = ScaleForWindow(kDynamicWidth);
  const int height = ScaleForWindow(kDynamicHeight);
  RECT bounds{};
  if (ReadWindowValue(L"dynamicX", &saved_x) &&
      ReadWindowValue(L"dynamicY", &saved_y)) {
    bounds.left = static_cast<LONG>(saved_x);
    bounds.top = static_cast<LONG>(saved_y);
  } else {
    MONITORINFO info{};
    info.cbSize = sizeof(info);
    if (!GetMonitorInfo(MonitorFromWindow(window_handle_, MONITOR_DEFAULTTONEAREST),
                        &info)) {
      GetWindowRect(window_handle_, &bounds);
    } else {
      bounds.left = info.rcWork.left +
                    (info.rcWork.right - info.rcWork.left - width) / 2;
      bounds.top = info.rcWork.top + ScaleForWindow(12);
    }
  }
  bounds.right = bounds.left + width;
  bounds.bottom = bounds.top + height;
  RECT expanded = {bounds.left, bounds.top,
                   bounds.left + ScaleForWindow(330),
                   bounds.top + ScaleForWindow(86)};
  expanded = ClampToMonitor(expanded);
  bounds.left = expanded.left;
  bounds.top = expanded.top;
  bounds.right = bounds.left + width;
  bounds.bottom = bounds.top + height;
  return ClampToMonitor(bounds);
}

RECT Win32Window::ClampToMonitor(RECT bounds) const {
  HMONITOR monitor = MonitorFromRect(&bounds, MONITOR_DEFAULTTONEAREST);
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfo(monitor, &info)) {
    return bounds;
  }
  const RECT work = info.rcWork;
  const LONG width = std::min(bounds.right - bounds.left,
                              work.right - work.left);
  const LONG height = std::min(bounds.bottom - bounds.top,
                               work.bottom - work.top);
  bounds.left = std::max(work.left, std::min(bounds.left, work.right - width));
  bounds.top = std::max(work.top, std::min(bounds.top, work.bottom - height));
  bounds.right = bounds.left + width;
  bounds.bottom = bounds.top + height;
  return bounds;
}

int Win32Window::ScaleForWindow(double logical_value) const {
  const HMONITOR monitor =
      MonitorFromWindow(window_handle_, MONITOR_DEFAULTTONEAREST);
  const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  return static_cast<int>(logical_value * (dpi / 96.0));
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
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
