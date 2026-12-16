#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <cwchar>

#include "crash_report.h"
#include "flutter_window.h"
#include "module_block.h"
#include "utils.h"

// 让反吸血（PeerBanHelper 的 java.exe）正常退出：摩多另起一个自己（`--moduo-ctrl-c=<pid>`），连到它看不见的
// 控制台上发 Ctrl+C，然后马上退出，不建窗口。不能在摩多主进程里做：Ctrl+C 会发给连在这个控制台上的所有进程。
static bool HandleCtrlCArg(const wchar_t* command_line, int* exit_code) {
  static const wchar_t kFlag[] = L"--moduo-ctrl-c=";
  const wchar_t* p = command_line ? wcsstr(command_line, kFlag) : nullptr;
  if (p == nullptr) return false;
  const DWORD pid = wcstoul(p + (sizeof(kFlag) / sizeof(wchar_t)) - 1, nullptr, 10);
  ::FreeConsole();
  if (pid == 0 || !::AttachConsole(pid)) {
    *exit_code = 100;
    return true;
  }
  ::SetConsoleCtrlHandler(nullptr, TRUE);
  const BOOL ok = ::GenerateConsoleCtrlEvent(CTRL_C_EVENT, 0);
  ::Sleep(300);
  ::FreeConsole();
  *exit_code = ok ? 0 : 2;
  return true;
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  InstallModuleBlock();   // before any window: refuses RTSSHooks64.dll (module_block.cpp)
  InstallCrashReport();   // logs\crash-*.log on this computer only (crash_report.cpp)
  int ctrl_c_exit = 0;
  if (HandleCtrlCArg(command_line, &ctrl_c_exit)) {
    return ctrl_c_exit;
  }
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
 // Disable thread merge to improve performance
  // Attention: This may impact plugin performance and may be incompatible with future Flutter releases.
  project.set_ui_thread_policy(flutter::UIThreadPolicy::RunOnSeparateThread);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"\u6469\u591a", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);
  InstallCrashFilterAndModuleLog();   // after the engine installed its own filter

  ::MSG msg;
  const bool trace = MoMsgTraceOn();
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    if (!trace) {
      ::DispatchMessage(&msg);
      continue;
    }
    const long long t0 = MoMsgTraceNow();
    ::DispatchMessage(&msg);
    MoMsgTraceDispatch(msg, t0, MoMsgTraceNow());
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
