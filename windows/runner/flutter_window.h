#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "file_drop_target.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|. With
  // |start_hidden| the window stays invisible until Dart shows it.
  FlutterWindow(const flutter::DartProject& project, bool start_hidden);
  virtual ~FlutterWindow();

  // Returns the main window of a running LanDrop, or null. The title cannot be
  // used for this because it depends on the language.
  static HWND FindRunning();

  // Posted by a second instance to bring this window forward.
  static UINT ActivateMessage();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  bool HasTrayIcon();

  // The project to run.
  flutter::DartProject project_;

  bool start_hidden_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Connects this window with lib/src/desktop/native_window.dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  // Set while the Flutter view is registered as an OLE drop target.
  FileDropTarget* drop_target_ = nullptr;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
