#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <optional>
#include <variant>

#include "flutter/generated_plugin_registrant.h"

namespace {

// Marks the main window, whose title depends on the language.
constexpr wchar_t kMainWindowProperty[] = L"LanDrop.MainWindow";

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool start_hidden)
    : project_(project), start_hidden_(start_hidden) {}

FlutterWindow::~FlutterWindow() {
  // window_manager's destroy() ends the message loop without destroying the
  // window. OnDestroy clears the controller pointer before it deletes the
  // engine, so messages sent meanwhile do not reach a half-deleted controller.
  FlutterWindow::OnDestroy();
}

UINT FlutterWindow::ActivateMessage() {
  static const UINT message = ::RegisterWindowMessageW(L"LanDrop.Activate");
  return message;
}

HWND FlutterWindow::FindRunning() {
  HWND window = nullptr;
  while ((window = ::FindWindowExW(nullptr, window, kWindowClassName,
                                   nullptr)) != nullptr) {
    if (::GetPropW(window, kMainWindowProperty)) {
      return window;
    }
  }
  return nullptr;
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }
  ::SetPropW(GetHandle(), kMainWindowProperty, GetHandle());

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "landrop/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "hasTrayIcon") {
      result->Success(flutter::EncodableValue(HasTrayIcon()));
    } else if (call.method_name() == "setDarkTitleBar") {
      const bool* dark =
          call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      if (!dark) {
        result->Error("invalid_argument");
        return;
      }
      SetDarkTitleBar(GetHandle(), *dark);
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  drop_target_ = FileDropTarget::Register(
      flutter_controller_->view()->GetNativeWindow(),
      [this](const std::string& event, flutter::EncodableList files) {
        channel_->InvokeMethod(
            event, std::make_unique<flutter::EncodableValue>(std::move(files)));
      });

  if (!start_hidden_) {
    flutter_controller_->engine()->SetNextFrameCallback([&]() {
      this->Show();
    });
  }

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

bool FlutterWindow::HasTrayIcon() {
  NOTIFYICONIDENTIFIER icon = {sizeof(icon)};
  icon.hWnd = GetHandle();
  icon.uID = 1;  // The ID that tray_manager uses.
  // S_FALSE without a position means that the icon is in the overflow menu.
  RECT position = {};
  return SUCCEEDED(::Shell_NotifyIconGetRect(&icon, &position));
}

void FlutterWindow::OnDestroy() {
  if (GetHandle()) {
    ::RemovePropW(GetHandle(), kMainWindowProperty);
  }
  if (drop_target_) {
    drop_target_->Unregister();
    drop_target_ = nullptr;
  }
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_ = nullptr;
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == ActivateMessage()) {
    if (channel_) {
      channel_->InvokeMethod("activate", nullptr);
    }
    return 0;
  }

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
