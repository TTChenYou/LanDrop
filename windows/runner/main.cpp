#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <ole2.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr wchar_t kWindowTitle[] = L"\u8FD1\u4F20 LanDrop";

// Returns true when another LanDrop is already running and has been asked to
// come forward. Debug builds may run next to an installed release.
bool ActivateRunningInstance() {
#ifdef NDEBUG
  // The other instance may still be creating its window, or it may be exiting.
  // In the second case this process takes over as soon as the mutex is free.
  for (int attempt = 0; attempt < 100; ++attempt) {
    HANDLE mutex =
        ::CreateMutexW(nullptr, FALSE, L"Local\\LanDropSingleInstance");
    if (::GetLastError() != ERROR_ALREADY_EXISTS) {
      // The handle stays open on purpose: Windows releases it with the process.
      return false;
    }
    if (mutex) {
      ::CloseHandle(mutex);
    }
    HWND window = FlutterWindow::FindRunning();
    if (!window) {
      // LanDrop 0.6 does not mark its window, but its title never changes.
      window = ::FindWindowW(kWindowClassName, kWindowTitle);
    }
    if (window) {
      DWORD process_id = 0;
      ::GetWindowThreadProcessId(window, &process_id);
      ::AllowSetForegroundWindow(process_id);
      ::PostMessageW(window, FlutterWindow::ActivateMessage(), 0, 0);
      if (::IsWindowVisible(window) && !::IsIconic(window)) {
        return true;
      }
    }
    ::Sleep(100);
  }
  return true;
#else
  return false;
#endif
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  if (ActivateRunningInstance()) {
    return EXIT_SUCCESS;
  }

  // Initialize COM for the library and plugins. OLE is a superset that drag and
  // drop needs.
  if (FAILED(::OleInitialize(nullptr))) {
    return EXIT_FAILURE;
  }

  // The window and the engine must be gone before OLE is shut down.
  {
    flutter::DartProject project(L"data");

    std::vector<std::string> command_line_arguments =
        GetCommandLineArguments();

    const bool start_hidden =
        std::find(command_line_arguments.begin(), command_line_arguments.end(),
                  "--start-hidden") != command_line_arguments.end();

    project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

    FlutterWindow window(project, start_hidden);
    Win32Window::Point origin(10, 10);
    Win32Window::Size size(1280, 720);
    if (!window.Create(kWindowTitle, origin, size)) {
      return EXIT_FAILURE;
    }
    window.SetQuitOnClose(true);

    ::MSG msg;
    while (::GetMessage(&msg, nullptr, 0, 0)) {
      ::TranslateMessage(&msg);
      ::DispatchMessage(&msg);
    }
  }

  ::OleUninitialize();
  return EXIT_SUCCESS;
}
