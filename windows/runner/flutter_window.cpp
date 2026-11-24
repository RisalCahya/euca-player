#include "flutter_window.h"

#include <optional>
#include <variant>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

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
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "euca_player/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "getDynamicMode") {
          result->Success(flutter::EncodableValue(IsDynamicMode()));
          return;
        }
        if (call.method_name() == "setDynamicMode") {
          const auto* enabled =
              std::get_if<bool>(call.arguments());
          if (enabled == nullptr || !SetDynamicMode(*enabled)) {
            result->Error("window_operation_failed",
                          "Could not change the window display mode.");
          } else {
            result->Success();
          }
          return;
        }
        const auto* arguments =
            std::get_if<flutter::EncodableMap>(call.arguments());
        const auto read_number =
            [arguments](const char* key, double* value) -> bool {
          if (arguments == nullptr) {
            return false;
          }
          const auto it = arguments->find(flutter::EncodableValue(key));
          if (it == arguments->end()) {
            return false;
          }
          if (const auto* number = std::get_if<double>(&it->second)) {
            *value = *number;
            return true;
          }
          if (const auto* number = std::get_if<int32_t>(&it->second)) {
            *value = static_cast<double>(*number);
            return true;
          }
          if (const auto* number = std::get_if<int64_t>(&it->second)) {
            *value = static_cast<double>(*number);
            return true;
          }
          return false;
        };
        bool succeeded = false;
        if (call.method_name() == "setWindowSize") {
          double width = 0;
          double height = 0;
          succeeded = read_number("width", &width) &&
                      read_number("height", &height) &&
                      SetWindowSize(width, height);
        } else if (call.method_name() == "startWindowDrag") {
          succeeded = StartWindowDrag();
        } else if (call.method_name() == "saveWindowState") {
          succeeded = SaveWindowState();
        } else {
          result->NotImplemented();
          return;
        }
        if (succeeded) {
          result->Success();
        } else {
          result->Error("window_operation_failed",
                        "Could not update the Dynamic Mode window.");
        }
      });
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

void FlutterWindow::OnDestroy() {
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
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
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
