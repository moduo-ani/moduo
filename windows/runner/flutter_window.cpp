#include "flutter_window.h"

namespace {
// Dart 没说「show」时第一帧之后多久照样显示窗口。
constexpr UINT_PTR kShowFallbackTimer = 0x4D53;  // 'MS'
constexpr UINT kShowFallbackMs = 3000;
}  // namespace

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

#include <dwmapi.h>

#include <cstdio>
#include <cwchar>
#include <memory>
#include <optional>
#include <string>

#include "clipboard_image.h"
#include "mo_input_diag.h"
#include "moduo_ime.h"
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
  RegisterClipboardImageChannel(flutter_controller_->engine()->messenger());
  HWND flutter_view = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(flutter_view);
  // the top edge / top corners are resized from a band in the client area: the view passes that band to this window
  // from the start (not only once the video plugin hooks it)
  ModuoHookView(flutter_view);
  RegisterModuoImeChannel(flutter_controller_->engine()->messenger(),
                          flutter_view);
  windows_native_video_plugin_ = std::make_unique<WindowsNativeVideoPlugin>(
      GetHandle(), flutter_view, flutter_controller_->engine()->messenger());
  session_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "moduo/session",
          &flutter::StandardMethodCodec::GetInstance());

  // 什么时候显示窗口：第一帧画好、Dart 也说了「show」两样都到了。Dart 先 runApp（让引擎有帧可等），再把窗口放到上次的
  // 位置和大小（或者居中，main.dart），放好以后说「show」，所以第一次出现就在最终的位置（原来是窗口显示以后才
  // 恢复位置，窗口先出现在左上角再跳过去）。以前是 runApp 之前放窗口，那时引擎还没有帧，改标题栏样式、
  // 改大小各要等约 165 毫秒，窗口晚出现三分之一秒。上次是最大化的，Dart 先通过 moduo/window 的 startMaximized 告诉
  // 这里，直接最大化显示。开机自动启动的（命令行带 --autostart）缩在托盘里，不显示；点托盘图标时 Dart 再显示。
  // 自动更新换完文件后的自检（--moduo-update-verify，moduo-update.exe 起的）也不显示：Dart 画出一帧、写完标记就退出。
  autostart_ = wcsstr(GetCommandLineW(), L"--autostart") != nullptr ||
               wcsstr(GetCommandLineW(), L"--moduo-update-verify") != nullptr;
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "moduo/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "startMaximized") {
          start_maximized_ = true;
          result->Success();
        } else if (call.method_name() == "show") {
          show_requested_ = true;
          MaybeShow(false);
          result->Success();
        } else if (call.method_name() == "displayInfo") {
          result->Success(flutter::EncodableValue(DisplayInfo()));
        } else if (call.method_name() == "beforeExit") {
          ModuoCleanThumbTemp();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    first_frame_done_ = true;
    if (show_requested_) {
      MaybeShow(false);
    } else if (!autostart_) {
      // Dart 一直没说「show」（出错、老的 Dart 代码）：过一会儿照样显示。
      SetTimer(GetHandle(), kShowFallbackTimer, kShowFallbackMs, nullptr);
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::MaybeShow(bool force) {
  if (shown_ || autostart_ || !first_frame_done_) return;
  if (!force && !show_requested_) return;
  shown_ = true;
  KillTimer(GetHandle(), kShowFallbackTimer);
  if (start_maximized_) {
    ShowWindow(GetHandle(), SW_SHOWMAXIMIZED);
  } else {
    this->Show();
  }
}

void FlutterWindow::OnDestroy() {
  if (windows_native_video_plugin_) {
    windows_native_video_plugin_->Destroy();
    windows_native_video_plugin_ = nullptr;
  }
  session_channel_ = nullptr;
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

flutter::EncodableMap FlutterWindow::DisplayInfo() {
  using flutter::EncodableValue;
  flutter::EncodableMap map;
  HMONITOR monitor = MonitorFromWindow(GetHandle(), MONITOR_DEFAULTTONEAREST);
  MONITORINFOEXW info{};
  info.cbSize = sizeof(info);
  // 窗口：客户区大小（物理像素）、是否最大化、是否全屏（窗口正好盖满所在的屏）。
  RECT client{};
  GetClientRect(GetHandle(), &client);
  map[EncodableValue("clientW")] =
      EncodableValue(static_cast<int>(client.right - client.left));
  map[EncodableValue("clientH")] =
      EncodableValue(static_cast<int>(client.bottom - client.top));
  map[EncodableValue("maximized")] = EncodableValue(IsZoomed(GetHandle()) != 0);
  if (GetMonitorInfoW(monitor, &info)) {
    RECT window{};
    GetWindowRect(GetHandle(), &window);
    map[EncodableValue("fullscreen")] = EncodableValue(
        window.left <= info.rcMonitor.left && window.top <= info.rcMonitor.top &&
        window.right >= info.rcMonitor.right &&
        window.bottom >= info.rcMonitor.bottom && !IsZoomed(GetHandle()));
    map[EncodableValue("primary")] =
        EncodableValue((info.dwFlags & MONITORINFOF_PRIMARY) != 0);
    DEVMODEW mode{};
    mode.dmSize = sizeof(mode);
    if (EnumDisplaySettingsW(info.szDevice, ENUM_CURRENT_SETTINGS, &mode)) {
      map[EncodableValue("hz")] =
          EncodableValue(static_cast<int>(mode.dmDisplayFrequency));
      map[EncodableValue("width")] =
          EncodableValue(static_cast<int>(mode.dmPelsWidth));
      map[EncodableValue("height")] =
          EncodableValue(static_cast<int>(mode.dmPelsHeight));
    }
  }
  DWM_TIMING_INFO timing{};
  timing.cbSize = sizeof(timing);
  if (SUCCEEDED(DwmGetCompositionTimingInfo(nullptr, &timing)) &&
      timing.rateRefresh.uiDenominator != 0) {
    map[EncodableValue("dwmHz")] =
        EncodableValue(static_cast<double>(timing.rateRefresh.uiNumerator) /
                       timing.rateRefresh.uiDenominator);
    // DWM 合成的累计计数（统计取两次之间的差）：刷新了几次、合成了几帧、漏掉（该合成没赶上）几帧。
    map[EncodableValue("dwmRefresh")] =
        EncodableValue(static_cast<int64_t>(timing.cRefresh));
    map[EncodableValue("dwmFrames")] =
        EncodableValue(static_cast<int64_t>(timing.cFrame));
    map[EncodableValue("dwmMissed")] =
        EncodableValue(static_cast<int64_t>(timing.cFramesMissed));
    map[EncodableValue("dwmDropped")] =
        EncodableValue(static_cast<int64_t>(timing.cFramesDropped));
  }
  return map;
}

void FlutterWindow::EndSessionAndWait() {
  if (!session_channel_ || ending_session_) return;
  ending_session_ = true;
  auto done = std::make_shared<bool>(false);
  auto finish = [done](const flutter::EncodableValue*) { *done = true; };
  session_channel_->InvokeMethod(
      "endSession", nullptr,
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          finish,
          [done](const std::string&, const std::string&,
                 const flutter::EncodableValue*) { *done = true; },
          [done]() { *done = true; }));
  // Dart 的任务靠这个线程的消息循环推进：这里自己转消息，直到 Dart 回复或者超时。
  const ULONGLONG deadline = GetTickCount64() + 15000;
  MSG msg;
  while (!*done && GetTickCount64() < deadline) {
    if (PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) {
      if (msg.message == WM_QUIT) {
        PostQuitMessage(static_cast<int>(msg.wParam));
        break;
      }
      TranslateMessage(&msg);
      DispatchMessage(&msg);
    } else {
      MsgWaitForMultipleObjects(0, nullptr, FALSE, 50, QS_ALLINPUT);
    }
  }
  ending_session_ = false;
}

namespace {

// MODUO_MSG_TRACE=1: every top-level window message that takes more than 5 ms on the platform thread is written to
// <exe dir>\logs\msg-trace.log, split into the runner's own handling, the plugins' window proc delegates and the
// default handling (platform-thread audit). Off unless the variable is set.
struct MsgTrace {
  bool on = false;
  FILE* file = nullptr;
  double ticks_per_ms = 0;
  MsgTrace() {
    wchar_t v[8] = {};
    if (GetEnvironmentVariableW(L"MODUO_MSG_TRACE", v, 8) == 0 || v[0] != L'1') return;
    wchar_t exe[MAX_PATH] = {};
    GetModuleFileNameW(nullptr, exe, MAX_PATH);
    std::wstring dir(exe);
    dir = dir.substr(0, dir.find_last_of(L'\\')) + L"\\logs";
    CreateDirectoryW(dir.c_str(), nullptr);
    if (_wfopen_s(&file, (dir + L"\\msg-trace.log").c_str(), L"a") != 0) file = nullptr;
    LARGE_INTEGER f;
    QueryPerformanceFrequency(&f);
    ticks_per_ms = f.QuadPart / 1000.0;
    on = file != nullptr;
  }
  static long long Now() {
    LARGE_INTEGER t;
    QueryPerformanceCounter(&t);
    return t.QuadPart;
  }
  void Log(UINT message, WPARAM wparam, long long t0, long long t1, long long t2, long long t3) {
    const double total = (t3 - t0) / ticks_per_ms;
    if (total < 5.0) return;
    FILETIME ft;
    GetSystemTimePreciseAsFileTime(&ft);
    const unsigned long long us = ((static_cast<unsigned long long>(ft.dwHighDateTime) << 32) | ft.dwLowDateTime) / 10;
    fprintf(file, "%llu msg=0x%04X wparam=0x%llX total=%.1f runner=%.1f plugins=%.1f default=%.1f\n", us, message,
            static_cast<unsigned long long>(wparam), total, (t1 - t0) / ticks_per_ms, (t2 - t1) / ticks_per_ms,
            (t3 - t2) / ticks_per_ms);
    fflush(file);
  }
};

MsgTrace& Trace() {
  static MsgTrace trace;
  return trace;
}

}  // namespace

bool MoMsgTraceOn() { return Trace().on; }

long long MoMsgTraceNow() { return MsgTrace::Now(); }

void MoMsgTraceDispatch(const MSG& msg, long long t0, long long t1) {
  MsgTrace& t = Trace();
  const double ms = (t1 - t0) / t.ticks_per_ms;
  if (!t.on || ms < 5.0) return;
  wchar_t cls[64] = L"?";
  if (msg.hwnd) GetClassNameW(msg.hwnd, cls, 64);
  FILETIME ft;
  GetSystemTimePreciseAsFileTime(&ft);
  const unsigned long long us = ((static_cast<unsigned long long>(ft.dwHighDateTime) << 32) | ft.dwLowDateTime) / 10;
  fprintf(t.file, "%llu dispatch=%ls msg=0x%04X wparam=0x%llX total=%.1f\n", us, cls, msg.message,
          static_cast<unsigned long long>(msg.wParam), ms);
  fflush(t.file);
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // input diagnostics (presses that stop working): Moduo's top-level window's presses, activation,
  // focus, capture and move / size loop (mo_input_diag.h)
  if (MoInputDiagRelevant(message)) {
    const LRESULT r = HandleMessage(hwnd, message, wparam, lparam, nullptr);
    MoInputDiag(hwnd, message, wparam, lparam, message == WM_MOUSEACTIVATE ? r : -1);
    return r;
  }
  if (!Trace().on) return HandleMessage(hwnd, message, wparam, lparam, nullptr);
  long long marks[3] = {};
  const long long t0 = MsgTrace::Now();
  const LRESULT r = HandleMessage(hwnd, message, wparam, lparam, marks);
  const long long t3 = MsgTrace::Now();
  // a message answered before a stage was reached counts the rest as zero
  const long long t1 = marks[0] ? marks[0] : t3, t2 = marks[1] ? marks[1] : t3;
  Trace().Log(message, wparam, t0, t1, t2, t3);
  return r;
}

LRESULT
FlutterWindow::HandleMessage(HWND hwnd, UINT const message, WPARAM const wparam, LPARAM const lparam,
                             long long* marks) noexcept {
  // edge snapping: the rect a move gives is changed here, before mpv's window and window_manager see it
  if (message == WM_ENTERSIZEMOVE) {
    window_snap_.Begin(hwnd);
  } else if (message == WM_MOVING) {
    window_snap_.Moving(hwnd, reinterpret_cast<RECT*>(lparam));
  } else if (message == WM_EXITSIZEMOVE) {
    window_snap_.End();
  }
  switch (message) {
    case WM_TIMER:
      if (wparam == kShowFallbackTimer) {
        MaybeShow(true);
        return 0;
      }
      break;
    case WM_QUERYENDSESSION:
      // 关机、注销：写明在等什么（等得久时系统的关机界面会显示这句）。
      ShutdownBlockReasonCreate(hwnd, L"正在保存下载任务");
      return TRUE;
    case WM_ENDSESSION:
      // 真的要结束会话时，先让下载器正常退出（存续传数据），再放行。
      if (wparam != FALSE) {
        EndSessionAndWait();
      }
      ShutdownBlockReasonDestroy(hwnd);
      return 0;
    case WM_ACTIVATEAPP:
      if (windows_native_video_plugin_) {
        if (wparam != FALSE) {
          windows_native_video_plugin_->HostWindowDidActivate();
        } else {
          windows_native_video_plugin_->HostWindowDidDeactivate();
        }
      }
      break;
    case WM_WINDOWPOSCHANGED: {
      const auto* window_pos = reinterpret_cast<WINDOWPOS*>(lparam);
      if (windows_native_video_plugin_ &&
          (window_pos == nullptr || (window_pos->flags & SWP_NOZORDER) == 0)) {
        windows_native_video_plugin_->HostWindowZOrderDidChange();
      }
      break;
    }
    case WM_MOVE:
    case WM_MOVING:
    case WM_SIZE:
    case WM_SIZING:
    case WM_EXITSIZEMOVE:
    case WM_DPICHANGED:
      if (windows_native_video_plugin_) {
        windows_native_video_plugin_->HostWindowDidChange();
      }
      break;
    case WM_NCHITTEST: {
      // the top edge / top corners: Moduo's window has no top border, they are resized from a band at the top of the
      // client area (windows_native_video.cpp ModuoTopResizeHit)
      const LRESULT edge = ModuoTopResizeHit(hwnd, static_cast<short>(LOWORD(lparam)), static_cast<short>(HIWORD(lparam)));
      if (edge != HTNOWHERE) return edge;
      break;
    }
    case WM_SHOWWINDOW:
      // hidden to the tray / shown again: mpv's own window (owned by this one) follows (Windows only hides owned
      // windows with a minimised owner, not a hidden one)
      if (windows_native_video_plugin_) {
        windows_native_video_plugin_->HostWindowShown(wparam != FALSE);
        windows_native_video_plugin_->HostWindowDidChange();
      }
      break;
  }

  if (marks) marks[0] = MsgTrace::Now();
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }
  if (marks) marks[1] = MsgTrace::Now();

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
