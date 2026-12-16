#include "windows_native_video.h"
#include "mo_circle_transition.h"
#include "mo_input_diag.h"

std::shared_ptr<WindowsNativeVideoPlugin::MoFrame> CaptureMpvFrame(int64_t player_handle, bool from_screen = false);
static std::atomic<HWND> g_mpv_window_for_grab{nullptr};
#include <dwmapi.h>
#include <commctrl.h>
#include <share.h>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>

// One window (the video is a real part of Moduo's window): mpv's own window (mpv still draws into
// it itself, its own swap chain, osc, keys) is made a child window of Moduo's host instead of a top-level window
// owned by it. Moving, resizing, minimise / restore, Win+D, Alt+Tab and taskbar previews: the system treats Moduo and
// the video as one window. A window of mpv's that is not (yet) a child - mpv makes a new top-level window when its
// output changes, until the watcher adopts it - is still handled where the code checks IsChildOf.

static bool IsChildOf(HWND window, HWND host) {
  return window != nullptr && host != nullptr && ::GetParent(window) == host &&
         (::GetWindowLongPtrW(window, GWL_STYLE) & WS_CHILD) != 0;
}

// Shows / hides the video. A child window cannot be cloaked, and ShowWindow / SetWindowPos on it waits for mpv's thread
// (47-62 ms measured): instead Moduo's own view (FLUTTERVIEW, a sibling owned by the platform thread) goes on top of it
// (the page shows, the video is behind) or below it (the video shows). The view is the platform thread's window, so this
// never waits for mpv's.
// One wanted state (g_video_wanted), written by whichever thread asks, and applied on the platform thread: right away
// when the platform thread asks, otherwise through a posted kApplyVideo that applies the state wanted when it is handled,
// not when it was posted. Posting the z order itself (SWP_ASYNCWINDOWPOS) let an older request that was still queued
// (a new mpv window being adopted, an expand finishing) land after a newer one and hide the video again (e.g.
// another video opened from the home page while collapsed, Moduo in the player layer, the video behind the page).
static const UINT kApplyVideo = WM_APP + 0x7a2;
static std::atomic<int> g_video_wanted{-1};   // -1 nothing asked yet, 0 hidden, 1 shown
static std::atomic<bool> g_view_hooked{false};  // the view's subclass handles kApplyVideo

static void ApplyVideoShown(HWND view) {   // on the view's thread
  const int want = g_video_wanted.load();
  if (want < 0) return;
  ::SetWindowPos(view, want ? HWND_BOTTOM : HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

static void RequestVideoShown(HWND host, bool shown) {
  g_video_wanted = shown ? 1 : 0;
  const HWND view = ::FindWindowExW(host, nullptr, L"FLUTTERVIEW", nullptr);
  if (view == nullptr) return;
  if (::GetWindowThreadProcessId(view, nullptr) == ::GetCurrentThreadId()) {
    ApplyVideoShown(view);
  } else if (g_view_hooked.load()) {
    ::PostMessageW(view, kApplyVideo, 0, 0);
  } else {   // no subclass yet (should not happen: it is installed with the plugin)
    ::SetWindowPos(view, shown ? HWND_BOTTOM : HWND_TOP, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS);
  }
}

static void SetVideoShown(HWND mpv, HWND host, bool shown) {
  if (mpv == nullptr) return;
  if (!IsChildOf(mpv, host)) {
    const BOOL cloak = shown ? FALSE : TRUE;
    ::DwmSetWindowAttribute(mpv, DWMWA_CLOAK, &cloak, sizeof(cloak));
    return;
  }
  RequestVideoShown(host, shown);
}

// mpv's window as a child: mpv's borderless hit test still answers the edges as resize borders and the rest as the
// window (it thinks it is a top-level window); in Moduo's window that would size / drag the child. Everything is its
// client area.
static const wchar_t kChildOldProcProp[] = L"ModuoChildOldProc";
// Moduo's drop target onto mpv's child, on mpv's own thread (lparam: the IDropTarget, one reference handed over). mpv
// registers its own drop target on its window, and a drop over the video would go to it (mpv opening the file itself);
// the swap has to happen on the window's thread: from the platform thread RevokeDragDrop releases mpv's target across
// threads and waits for mpv's thread.
static const UINT kMpvSwapDrop = WM_APP + 0x7a3;
static void (*g_child_log)(const std::string&) = nullptr;   // LogNativeVideo, set with the plugin

// Title bar over the video: mpv's window covers the whole client area and Moduo's osc.lua draws the title bar
// (back, title, panel, pin, minimise, maximise, close) as its top bar; every button goes to Moduo. Pressing on the bar
// and moving drags Moduo's window with the host's own move loop (Aero Snap, a maximised window coming out of it):
// mpv starts a window drag (window-dragging=yes, after its drag deadzone, only where the osc allows it) by sending its
// own window WM_NCLBUTTONDOWN / HTCAPTION on mpv's thread. The child's subclass catches it: on the bar it posts the
// host SC_MOVE (the platform thread runs the loop, nothing waits for mpv's thread); elsewhere it is dropped. mpv's
// window never moves itself. Not only the bar - pressing anywhere on the picture, the bar or
// the control bar and moving more than 4 px drags the window; uosc keeps mpv from starting a drag on the seek bar,
// the buttons and the menus (they hold the mouse button), the playback panel is Moduo's own window. Fullscreen: none.
static std::atomic<bool> g_topbar_on{false};
static std::atomic<int> g_topbar_px{0};
static std::atomic<HWND> g_topbar_host{nullptr};

static bool HostCoversMonitor(HWND host) {   // fullscreen: no dragging
  RECT wr = {};
  ::GetWindowRect(host, &wr);
  MONITORINFO mi = {sizeof(mi)};
  ::GetMonitorInfoW(::MonitorFromWindow(host, MONITOR_DEFAULTTONEAREST), &mi);
  return ::EqualRect(&wr, &mi.rcMonitor) != FALSE;
}

LRESULT ModuoTopResizeHit(HWND host, int screen_x, int screen_y) {
  if (host == nullptr || ::IsZoomed(host) || HostCoversMonitor(host)) return HTNOWHERE;
  if ((::GetWindowLongPtrW(host, GWL_STYLE) & WS_THICKFRAME) == 0) return HTNOWHERE;
  RECT wr = {};
  ::GetWindowRect(host, &wr);
  const UINT dpi = ::GetDpiForWindow(host);
  const int band = ::GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) + ::GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
  if (screen_y < wr.top || screen_y >= wr.top + band || screen_x < wr.left || screen_x >= wr.right) return HTNOWHERE;
  // the corners: the side borders' width plus as much again, like a window with a real frame
  const int corner = 2 * (::GetSystemMetricsForDpi(SM_CXSIZEFRAME, dpi) + ::GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi));
  if (screen_x < wr.left + corner) return HTTOPLEFT;
  if (screen_x >= wr.right - corner) return HTTOPRIGHT;
  return HTTOP;
}

// Hand-offs to Moduo's window (the picture / bar drag, the top band's resize) go through Moduo's view: mpv
// decides a drag on its own core thread and asks its window thread later, so the hand-off can arrive after the
// release (press, release, then the drag). The host's move / size loop started with the button already
// up is a hand-off nobody asked for: when it is about to run and the primary button is up, it is dropped (and logged).
// The button is checked on mpv's thread before posting and again on the platform thread right before the loop.
// Swapped buttons (SM_SWAPBUTTON): GetAsyncKeyState reads the physical button, so the primary one is VK_RBUTTON then.
// Not checked on touch / pen, nor over a remote desktop (Parsec: whether the system sees the remote button as down
// is not known). If a user cannot drag or resize the window, look for "drag dropped" / "resize dropped" in
// logs\input-diag.log first.
static const UINT kMoHandOff = WM_APP + 0x7a4;

static bool MoPrimaryButtonDown() {
  // test hook: on the hidden desktop the real button is always up, so the tests that check the hand-off logic set
  // MODUO_TEST_ASSUME_BUTTON_DOWN=1; only honoured with a test profile (MODUO_PROFILE set)
  static const bool assume_down = [] {
    wchar_t v[4] = {}, prof[8] = {};
    return ::GetEnvironmentVariableW(L"MODUO_TEST_ASSUME_BUTTON_DOWN", v, 4) > 0 && v[0] == L'1' &&
           ::GetEnvironmentVariableW(L"MODUO_PROFILE", prof, 8) > 0;
  }();
  if (assume_down) return true;
  const int vk = ::GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
  return (::GetAsyncKeyState(vk) & 0x8000) != 0;
}

// mpv's thread: [syscommand] SC_MOVE | HTCAPTION or SC_SIZE | side, at [screen]
static bool HandOffToHost(HWND from, HWND host, WPARAM syscommand, POINT screen, const char* what) {
  const bool move = (syscommand & 0xFFF0) == SC_MOVE;
  if (!MoPrimaryButtonDown()) {
    MoInputDiagEvent(move ? "drag dropped: the button is already up (mpv's thread)"
                          : "resize dropped: the button is already up (mpv's thread)", from);
    return false;
  }
  ::ReleaseCapture();
  const HWND view = ::FindWindowExW(host, nullptr, L"FLUTTERVIEW", nullptr);
  if (view != nullptr && g_view_hooked.load()) {
    ::PostMessageW(view, kMoHandOff, syscommand, MAKELPARAM(screen.x, screen.y));
  } else {
    ::PostMessageW(host, WM_SYSCOMMAND, syscommand, MAKELPARAM(screen.x, screen.y));
  }
  MoInputDiagEvent(what, from);
  return true;
}

// A press in the top 12 px of mpv's window that was not handed over as the top band: why
static void LogTopBandMiss(HWND from, HWND host, POINT screen, POINT client) {
  RECT wr = {};
  ::GetWindowRect(host, &wr);
  const UINT dpi = ::GetDpiForWindow(host);
  const int band = ::GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) + ::GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
  char buf[200];
  snprintf(buf, sizeof(buf), "top band miss: press y=%ld (client y=%ld) window top=%ld band=%d zoomed=%d thick=%d",
           screen.y, client.y, wr.top, band, ::IsZoomed(host) ? 1 : 0,
           (::GetWindowLongPtrW(host, GWL_STYLE) & WS_THICKFRAME) ? 1 : 0);
  MoInputDiagEvent(buf, from);
}

static LRESULT CALLBACK MpvChildProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  // test hook (hidden desktop, posted mouse messages): the real cursor is elsewhere, so mpv's TrackMouseEvent gets a
  // WM_MOUSELEAVE at once and the playback UI drops the cursor before a posted click; MODUO_TEST_NO_MOUSELEAVE=1
  // swallows it
  static const bool no_leave = [] {
    wchar_t v[4] = {};
    return ::GetEnvironmentVariableW(L"MODUO_TEST_NO_MOUSELEAVE", v, 4) > 0 && v[0] == L'1';
  }();
  if (no_leave && message == WM_MOUSELEAVE) return 0;
  if (message != WM_MOUSEACTIVATE && MoInputDiagRelevant(message)) MoInputDiag(hwnd, message, wparam, lparam);
  // the top edge / top corners: mpv's window covers the band where Moduo's window is resized from
  // (it has no top border of its own). mpv's window is on mpv's thread, so HTTRANSPARENT would not reach the host:
  // show the resize cursor here, and a press starts the host's own sizing loop (like the bar's drag, SC_MOVE).
  if (message == WM_SETCURSOR || message == WM_LBUTTONDOWN) {
    POINT screen = {};
    ::GetCursorPos(&screen);
    if (message == WM_LBUTTONDOWN) {
      screen = {static_cast<short>(LOWORD(lparam)), static_cast<short>(HIWORD(lparam))};
      ::ClientToScreen(hwnd, &screen);
    }
    const HWND host = ::GetAncestor(hwnd, GA_ROOT);
    const LRESULT edge = ModuoTopResizeHit(host, screen.x, screen.y);
    if (edge != HTNOWHERE) {
      if (message == WM_SETCURSOR) {
        ::SetCursor(::LoadCursorW(nullptr, edge == HTTOP ? IDC_SIZENS : (edge == HTTOPLEFT ? IDC_SIZENWSE : IDC_SIZENESW)));
        return TRUE;
      }
      const WPARAM side = edge == HTTOP ? WMSZ_TOP : (edge == HTTOPLEFT ? WMSZ_TOPLEFT : WMSZ_TOPRIGHT);
      const bool handed = HandOffToHost(hwnd, host, SC_SIZE | side, screen, "top band press: resize handed to Moduo's window");
      if (g_child_log != nullptr) {
        g_child_log(std::string("top edge: resize ") + (handed ? "handed to Moduo's window" : "dropped (button up)") +
                    " (side " + std::to_string(side) + ")");
      }
      return 0;
    }
    if (message == WM_LBUTTONDOWN) {
      POINT client = {static_cast<short>(LOWORD(lparam)), static_cast<short>(HIWORD(lparam))};
      if (client.y >= 0 && client.y < static_cast<LONG>(12 * ::GetDpiForWindow(host) / 96)) {
        LogTopBandMiss(hwnd, host, screen, client);
      }
    }
  }
  const bool drag = (message == WM_NCLBUTTONDOWN && wparam == HTCAPTION) ||
                    (message == WM_SYSCOMMAND && (wparam & 0xFFF0) == SC_MOVE);
  if (drag) {
    POINT screen = {};
    ::GetCursorPos(&screen);
    POINT client = screen;
    ::ScreenToClient(hwnd, &client);
    const HWND host = g_topbar_host.load();
    const bool on_bar = g_topbar_on.load() && client.y >= 0 && client.y < g_topbar_px.load();
    if (host != nullptr && !HostCoversMonitor(host)) {
      const bool handed = HandOffToHost(hwnd, host, SC_MOVE | HTCAPTION, screen,
                                        on_bar ? "top bar drag handed to Moduo's window" : "picture drag handed to Moduo's window");
      if (g_child_log != nullptr) {
        g_child_log(std::string(on_bar ? "top bar" : "picture") + ": drag " +
                    (handed ? "handed to Moduo's window" : "dropped (button up)") + " (y=" + std::to_string(client.y) + ")");
      }
    } else if (g_child_log != nullptr) {
      MoInputDiagEvent("mpv's window drag dropped (fullscreen)", hwnd);
      g_child_log("mpv's window drag dropped (y=" + std::to_string(client.y) + ", bar " +
                  std::to_string(g_topbar_px.load()) + " px, on=" + (g_topbar_on.load() ? "1" : "0") + ")");
    }
    return 0;
  }
  if (message == kMpvSwapDrop) {
    auto* target = reinterpret_cast<IDropTarget*>(lparam);
    if (target == nullptr) return 0;
    const HRESULT revoked = ::RevokeDragDrop(hwnd);
    const HRESULT registered = ::RegisterDragDrop(hwnd, target);
    target->Release();   // RegisterDragDrop holds its own reference
    if (g_child_log != nullptr) {
      g_child_log("mpv child drop target (mpv's thread): revoke " + std::to_string(static_cast<long>(revoked)) +
                  ", register " + std::to_string(static_cast<long>(registered)));
    }
    return 0;
  }
  const auto old_proc = reinterpret_cast<WNDPROC>(::GetPropW(hwnd, kChildOldProcProp));
  if (message == WM_NCDESTROY && old_proc != nullptr) {
    ::SetWindowLongPtrW(hwnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(old_proc));
    ::RemovePropW(hwnd, kChildOldProcProp);
  }
  const LRESULT r = old_proc != nullptr ? ::CallWindowProcW(old_proc, hwnd, message, wparam, lparam)
                                        : ::DefWindowProcW(hwnd, message, wparam, lparam);
  if (message == WM_MOUSEACTIVATE) MoInputDiag(hwnd, message, wparam, lparam, r);
  // everything is its client area. HTTRANSPARENT / HTNOWHERE too - "not mine" from here would send the event to
  // Moduo's view under it, on the platform thread, which hands it straight back (see ViewTopBand's comment)
  if (message == WM_NCHITTEST && r != HTCLIENT) return HTCLIENT;
  return r;
}

// ---- Stuck detector (kept in the product, next to the crash report). The platform thread must never wait for
// mpv's window thread; if it ever does, the next report should show where. A watchdog posts kStuckBeat to Moduo's view
// every 500 ms; the view's thread (the platform thread) notes it. Not handled for 1.5 s: the stacks of the platform
// thread and of mpv's window thread go to logs\stuck.log (module+offset, no window titles, no file names).
static const UINT kStuckBeat = WM_APP + 0x7a1;
// 摩多：把前台交回摩多的那几处（收起、展开）用的是
// SetForegroundWindow(宿主)，焦点落在宿主顶层窗口上，不在摩多的视图上；宿主本来就是激活的，收不到 WM_ACTIVATE，
// 按键（在视图上收，播放时再转给 mpv）就全丢了。交前台以后再投这条给视图：平台线程只在「焦点此刻就在宿主窗口上」时
// 把它交给视图。焦点还在 mpv 的窗口上时不动它（从平台线程设会等 mpv 的线程，会卡死）。
// 宿主的 WM_SETFOCUS（win32_window.cpp）也兜着同一件事；这条管宿主没收到 WM_SETFOCUS 的情形。
static const UINT kMoFocusView = WM_APP + 0x7a3;

static void ForegroundThenFocusView(HWND fg, HWND host) {   // any thread
  ::SetForegroundWindow(fg);
  MoInputDiagEvent("foreground handed back", fg, false);   // on a worker thread
  if (fg != host || host == nullptr) return;
  const HWND view = ::FindWindowExW(host, nullptr, L"FLUTTERVIEW", nullptr);
  if (view != nullptr) ::PostMessageW(view, kMoFocusView, 0, 0);
}
static std::atomic<ULONGLONG> g_stuck_beat{0};
// Dart's UI thread is not the platform thread (main.cpp: RunOnSeparateThread), so the beat above says nothing about
// it. Dart calls MoUiBeat over FFI from its UI thread every 500 ms (mo_native_video.dart): the stuck detector
// watches that too, and dumps the UI thread's stack (where it waits: a synchronous call into libmpv shows as
// libmpv-2.dll frames on top) with the platform thread's and mpv's window thread's.
static std::atomic<DWORD> g_ui_thread{0};
static std::atomic<ULONGLONG> g_ui_beat{0};
extern "C" __declspec(dllexport) void MoUiBeat() {
  const DWORD me = ::GetCurrentThreadId();
  if (g_ui_thread.exchange(me) != me) {
    MoInputDiagEvent(("ui thread (Dart) is t" + std::to_string(me) + ", watched by the stuck detector").c_str(), nullptr,
                     false);
  }
  g_ui_beat = ::GetTickCount64();
}

static void StuckLog(const std::string& line) {
  static std::mutex mu;
  static FILE* f = nullptr;
  static bool opened = false;
  std::lock_guard<std::mutex> lock(mu);
  if (!opened) {
    opened = true;
    wchar_t exe[MAX_PATH] = {};
    ::GetModuleFileNameW(nullptr, exe, MAX_PATH);
    std::wstring dir(exe);
    const size_t slash = dir.find_last_of(L"\\/");
    dir = slash == std::wstring::npos ? L"." : dir.substr(0, slash);
    const std::wstring logs = dir + L"\\logs";
    ::CreateDirectoryW(logs.c_str(), nullptr);
    f = _wfsopen((logs + L"\\stuck.log").c_str(), L"a", _SH_DENYNO);
  }
  if (f == nullptr) return;
  SYSTEMTIME st;
  ::GetLocalTime(&st);
  std::fprintf(f, "%04d-%02d-%02d %02d:%02d:%02d.%03d %s\n", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute,
               st.wSecond, st.wMilliseconds, line.c_str());
  std::fflush(f);
}

// A thread's stack as module+offset. Suspended only while its frames are read into a fixed array (no allocation then:
// it may hold the heap lock); the text is made after it runs again.
static std::string StackOf(DWORD tid) {
  DWORD64 pcs[48] = {};
  int n = 0;
  HANDLE th = ::OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_QUERY_INFORMATION, FALSE, tid);
  if (th == nullptr) return " (cannot open thread)";
  if (::SuspendThread(th) != static_cast<DWORD>(-1)) {
    CONTEXT ctx = {};
    ctx.ContextFlags = CONTEXT_FULL;
    if (::GetThreadContext(th, &ctx)) {
      for (; n < 48 && ctx.Rip != 0; n++) {
        pcs[n] = ctx.Rip;
        DWORD64 image_base = 0;
        PRUNTIME_FUNCTION fn = ::RtlLookupFunctionEntry(ctx.Rip, &image_base, nullptr);
        if (fn == nullptr) {
          ctx.Rip = *reinterpret_cast<DWORD64*>(ctx.Rsp);
          ctx.Rsp += 8;
        } else {
          PVOID handler_data = nullptr;
          DWORD64 establisher = 0;
          ::RtlVirtualUnwind(UNW_FLAG_NHANDLER, image_base, ctx.Rip, fn, &ctx, &handler_data, &establisher, nullptr);
        }
      }
    }
    ::ResumeThread(th);
  }
  ::CloseHandle(th);
  std::string out;
  for (int i = 0; i < n; i++) {
    HMODULE mod = nullptr;
    char name[MAX_PATH] = "?";
    if (::GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                             reinterpret_cast<LPCSTR>(pcs[i]), &mod)) {
      char path[MAX_PATH] = {};
      ::GetModuleFileNameA(mod, path, MAX_PATH);
      const char* slash = std::strrchr(path, '\\');
      std::snprintf(name, sizeof(name), "%s", slash ? slash + 1 : path);
    }
    char line[MAX_PATH + 40];
    std::snprintf(line, sizeof(line), "\n    #%02d %s+0x%llx", i, name,
                  static_cast<unsigned long long>(pcs[i] - reinterpret_cast<DWORD64>(mod)));
    out += line;
  }
  return out;
}

// The top edge / top corners on Moduo's view. The view used to answer HTTRANSPARENT there
// so that the host took them. That only works while nothing of another thread lies under the view - and mpv's window
// is a child right under it, on mpv's thread, sharing the one input queue. The platform thread's hit test fell
// through to mpv's window; mpv's thread, which cannot ask another thread's window, found the view on top and handed
// the event back: the two threads passed that one mouse event to each other for ever (both spinning in
// NtUserGetMessage) and every later click waited behind it, until something covered that point (Alt+Tab, minimise).
// Symptom: after clicking another window, Moduo could not be clicked back - the cursor leaves over the top edge.
// So the view keeps the band for itself, as mpv's window does when it is the one on top (MpvChildProc): the resize
// cursor, and a press starts the host's own sizing loop.
// Rule: no window of the platform thread answers HTTRANSPARENT where a window of another thread can lie under it.
static bool g_view_pointer_inside = false;   // platform thread only: Flutter has seen a move and no leave since
static bool g_view_in_band = false;          // platform thread only: the cursor is on the band
static bool g_view_band_cursor = false;      // platform thread only: the resize cursor is ours to take back

static LRESULT ViewBandEdge(HWND view, POINT screen) {
  if (::GetCapture() != nullptr) return HTNOWHERE;   // a drag that started in the page passes over the band
  return ModuoTopResizeHit(::GetAncestor(view, GA_ROOT), screen.x, screen.y);
}

// true: handled here ([result] is the answer), Flutter does not see the message
static bool ViewTopBand(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam, LRESULT* result) {
  *result = 0;
  if (message == WM_SETCURSOR) {
    if (LOWORD(lparam) != HTCLIENT) return false;
    POINT screen = {};
    ::GetCursorPos(&screen);
    const LRESULT edge = ViewBandEdge(hwnd, screen);
    if (edge != HTNOWHERE) {
      ::SetCursor(::LoadCursorW(nullptr, edge == HTTOP ? IDC_SIZENS : (edge == HTTOPLEFT ? IDC_SIZENWSE : IDC_SIZENESW)));
      g_view_band_cursor = true;
      *result = TRUE;
      return true;
    }
    if (g_view_band_cursor) {   // off the band: Flutter sets its cursor only when it changes, so ours is taken back here
      g_view_band_cursor = false;
      ::SetCursor(::LoadCursorW(nullptr, IDC_ARROW));
    }
    return false;
  }
  if (message == WM_MOUSELEAVE) {
    g_view_in_band = false;
    if (!g_view_pointer_inside) return true;   // Flutter was already told when the cursor went onto the band
    g_view_pointer_inside = false;
    return false;
  }
  if (message != WM_MOUSEMOVE && message != WM_LBUTTONDOWN && message != WM_LBUTTONDBLCLK) return false;
  POINT screen = {static_cast<short>(LOWORD(lparam)), static_cast<short>(HIWORD(lparam))};
  ::ClientToScreen(hwnd, &screen);
  if (message == WM_MOUSEMOVE) {
    const bool buttons = (wparam & (MK_LBUTTON | MK_RBUTTON | MK_MBUTTON)) != 0;
    if (buttons || ViewBandEdge(hwnd, screen) == HTNOWHERE) {
      g_view_in_band = false;
      g_view_pointer_inside = true;
      return false;
    }
    if (!g_view_in_band) {
      g_view_in_band = true;
      if (g_view_pointer_inside) {   // the page under the band: no hover while the edge has the mouse
        g_view_pointer_inside = false;
        ::DefSubclassProc(hwnd, WM_MOUSELEAVE, 0, 0);
      }
    }
    return true;
  }
  const LRESULT edge = ViewBandEdge(hwnd, screen);
  if (edge == HTNOWHERE) return false;
  const HWND host = ::GetAncestor(hwnd, GA_ROOT);
  if (host == nullptr) return false;
  if (message == WM_LBUTTONDBLCLK) {   // as on a real top border
    MoInputDiagEvent("top band double click on Moduo's view: to the host", hwnd);
    ::SendMessageW(host, WM_NCLBUTTONDBLCLK, static_cast<WPARAM>(edge), MAKELPARAM(screen.x, screen.y));
    return true;
  }
  if (!MoPrimaryButtonDown()) {
    MoInputDiagEvent("resize dropped: the button was already up (top band press on Moduo's view)", hwnd);
    return true;
  }
  const WPARAM side = edge == HTTOP ? WMSZ_TOP : (edge == HTTOPLEFT ? WMSZ_TOPLEFT : WMSZ_TOPRIGHT);
  MoInputDiagEvent("top band press on Moduo's view: the host's sizing loop", hwnd);
  ::ReleaseCapture();
  ::SendMessageW(host, WM_SYSCOMMAND, SC_SIZE | side, MAKELPARAM(screen.x, screen.y));   // the loop runs here
  return true;
}

// Moduo's view (FLUTTERVIEW), on the platform thread: the stuck detector's beat, and the video's wanted state.
static LRESULT CALLBACK ModuoViewProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam, UINT_PTR, DWORD_PTR) {
  {
    LRESULT band = 0;
    if (ViewTopBand(hwnd, message, wparam, lparam, &band)) return band;
  }
  if (message == kStuckBeat) {
    g_stuck_beat = ::GetTickCount64();
    return 0;
  }
  if (MoInputDiagRelevant(message)) {   // input diagnostics (mo_input_diag.h); none of these is handled here
    const LRESULT r = ::DefSubclassProc(hwnd, message, wparam, lparam);
    MoInputDiag(hwnd, message, wparam, lparam, message == WM_MOUSEACTIVATE ? r : -1);
    return r;
  }
  if (message == kMoHandOff) {   // see kMoHandOff: the host's move / size loop, only while the button is still down
    const HWND host = ::GetAncestor(hwnd, GA_ROOT);
    const bool move = (wparam & 0xFFF0) == SC_MOVE;
    if (!MoPrimaryButtonDown()) {
      MoInputDiagEvent(move ? "drag dropped: the button was already up when Moduo's window got it"
                            : "resize dropped: the button was already up when Moduo's window got it", host);
      return 0;
    }
    if (host != nullptr) ::SendMessageW(host, WM_SYSCOMMAND, wparam, lparam);   // the loop runs here (platform thread)
    return 0;
  }
  if (message == kMoFocusView) {   // see kMoFocusView: only when the focus is on the host window right now
    const HWND host = ::GetAncestor(hwnd, GA_ROOT);
    if (host != nullptr && ::GetFocus() == host && ::IsWindowVisible(hwnd)) {
      ::SetFocus(hwnd);
      MoInputDiagEvent("focus taken from the host window", hwnd);
    }
    return 0;
  }
  if (message == kApplyVideo) {
    ApplyVideoShown(hwnd);
    return 0;
  }
  return ::DefSubclassProc(hwnd, message, wparam, lparam);
}

static void StartStuckWatch(HWND host, std::atomic<HWND>* mpv);

static void HookModuoView(HWND view) {   // platform thread, once
  if (view == nullptr || g_view_hooked.load()) return;
  if (::SetWindowSubclass(view, ModuoViewProc, 0x5717, 0)) g_view_hooked = true;
  MoPressHooksStart(::GetAncestor(view, GA_ROOT));   // where presses land (mo_input_diag.h)
  // the stuck detector from the start (it used to start with the first mpv window; Moduo's pages count too)
  StartStuckWatch(::GetAncestor(view, GA_ROOT), &g_mpv_window_for_grab);
}

void ModuoHookView(HWND view) { HookModuoView(view); }

// Started once (adoption thread): beats while the host and its view exist.
static void StartStuckWatch(HWND host, std::atomic<HWND>* mpv) {
  static std::atomic<bool> started{false};
  if (started.exchange(true)) return;
  std::thread([host, mpv]() {
    ULONGLONG last_dump = 0, last_ui_dump = 0;
    bool ui_stalled = false;
    for (;;) {
      ::Sleep(500);
      if (!::IsWindow(host)) return;
      const HWND view = ::FindWindowExW(host, nullptr, L"FLUTTERVIEW", nullptr);
      if (view == nullptr) continue;
      const ULONGLONG now = ::GetTickCount64();
      const ULONGLONG handled = g_stuck_beat.load();
      if (handled != 0 && now - handled > 1500 && now - last_dump > 10000) {
        last_dump = now;
        const DWORD ui = ::GetWindowThreadProcessId(host, nullptr);
        const HWND mw = mpv->load();
        const DWORD mt = mw ? ::GetWindowThreadProcessId(mw, nullptr) : 0;
        StuckLog("platform thread has not handled its queue for " + std::to_string(now - handled) + " ms (pid " +
                 std::to_string(::GetCurrentProcessId()) + ")");
        StuckLog("  platform thread t" + std::to_string(ui) + ":" + StackOf(ui));
        if (mt != 0) StuckLog("  mpv window thread t" + std::to_string(mt) + ":" + StackOf(mt));
      }
      // Dart's UI thread (MoUiBeat)
      const ULONGLONG ui_beat = g_ui_beat.load();
      const DWORD ut = g_ui_thread.load();
      if (ui_beat != 0 && ut != 0 && now - ui_beat > 1500) {
        if (!ui_stalled) {
          ui_stalled = true;
          MoInputDiagEvent(("ui thread (Dart) has not beaten for " + std::to_string(now - ui_beat) + " ms").c_str(),
                           nullptr, false);
        }
        if (now - last_ui_dump > 10000) {
          last_ui_dump = now;
          const DWORD ui = ::GetWindowThreadProcessId(host, nullptr);
          const HWND mw = mpv->load();
          const DWORD mt = mw ? ::GetWindowThreadProcessId(mw, nullptr) : 0;
          StuckLog("ui thread (Dart) has not beaten for " + std::to_string(now - ui_beat) + " ms (pid " +
                   std::to_string(::GetCurrentProcessId()) + "; the platform thread's last beat " +
                   std::to_string(now - g_stuck_beat.load()) + " ms ago)");
          StuckLog("  ui thread t" + std::to_string(ut) + ":" + StackOf(ut));
          StuckLog("  platform thread t" + std::to_string(ui) + ":" + StackOf(ui));
          if (mt != 0) StuckLog("  mpv window thread t" + std::to_string(mt) + ":" + StackOf(mt));
        }
      } else if (ui_stalled && ui_beat != 0 && now - ui_beat <= 1500) {
        ui_stalled = false;
        MoInputDiagEvent("ui thread (Dart) beats again", nullptr, false);
      }
      ::PostMessageW(view, kStuckBeat, 0, 0);
    }
  }).detach();
}

// Turns mpv's top-level window into a child of the host (any thread; done once per window).
static void MakeMpvChild(HWND mpv, HWND host) {
  if (mpv == nullptr || host == nullptr || IsChildOf(mpv, host)) return;
  const BOOL off = FALSE;
  ::DwmSetWindowAttribute(mpv, DWMWA_CLOAK, &off, sizeof(off));
  LONG_PTR style = ::GetWindowLongPtrW(mpv, GWL_STYLE);
  style &= ~(WS_POPUP | WS_OVERLAPPEDWINDOW);
  style |= WS_CHILD | WS_CLIPSIBLINGS;
  ::SetWindowLongPtrW(mpv, GWL_STYLE, style);
  LONG_PTR ex = ::GetWindowLongPtrW(mpv, GWL_EXSTYLE);
  ex &= ~(WS_EX_APPWINDOW | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_LAYERED);
  ::SetWindowLongPtrW(mpv, GWL_EXSTYLE, ex);
  ::SetParent(mpv, host);
  // the host does not paint over its children; Moduo's view and mpv's window clip each other
  ::SetWindowLongPtrW(host, GWL_STYLE, ::GetWindowLongPtrW(host, GWL_STYLE) | WS_CLIPCHILDREN);
  const HWND view = ::FindWindowExW(host, nullptr, L"FLUTTERVIEW", nullptr);
  if (view != nullptr) ::SetWindowLongPtrW(view, GWL_STYLE, ::GetWindowLongPtrW(view, GWL_STYLE) | WS_CLIPSIBLINGS);
  if (::GetPropW(mpv, kChildOldProcProp) == nullptr) {
    ::SetPropW(mpv, kChildOldProcProp, reinterpret_cast<HANDLE>(::GetWindowLongPtrW(mpv, GWLP_WNDPROC)));
    ::SetWindowLongPtrW(mpv, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(&MpvChildProc));
  }
  ::SetWindowPos(mpv, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED | SWP_ASYNCWINDOWPOS);
}
struct mpv_handle;
void HideOscForGrab(mpv_handle* mpv);
void RestoreOsc(mpv_handle* mpv);   // mpv's window for CaptureMpvFrame(from_screen)
static void DumpCollapseFrameForTest(const std::shared_ptr<WindowsNativeVideoPlugin::MoFrame>& f, uint64_t gen);
static bool TestGrabKeepsUi();

#include <flutter/binary_messenger.h>
#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

#include <client.h>

#include <algorithm>
#include <atomic>
#include <condition_variable>
#include <cmath>
#include <cstdint>
#include <cwchar>
#include <functional>
#include <future>
#include <iostream>
#include <iterator>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <chrono>
#include <unordered_map>
#include <variant>
#include <vector>

#include <commctrl.h>
#include <ole2.h>
#include <shellapi.h>
#include <shlobj.h>
#include <dwmapi.h>
#include <windowsx.h>

namespace {

constexpr char kChannelName[] = "nipaplay/windows_native_video";
constexpr char kDesktopWindowChannelName[] =
    "nipaplay/desktop_multi_window_host";
constexpr int64_t kWindowHostedVideoSurfaceId = -1;
constexpr wchar_t kOverlayWindowClassName[] =
    L"NipaPlayWindowsNativeVideoOverlay";
constexpr wchar_t kFlutterRegularHostWindowClassName[] =
    L"FLUTTER_HOST_WINDOW";
constexpr wchar_t kFlutterViewWindowClassName[] = L"FLUTTERVIEW";

struct FlutterRegularHostSearch {
  DWORD process_id = 0;
  HWND result = nullptr;
};

BOOL CALLBACK FindFlutterRegularHostWindow(HWND window, LPARAM parameter) {
  auto* search = reinterpret_cast<FlutterRegularHostSearch*>(parameter);
  DWORD process_id = 0;
  ::GetWindowThreadProcessId(window, &process_id);
  if (process_id != search->process_id) {
    return TRUE;
  }

  wchar_t class_name[64] = {};
  if (::GetClassNameW(window, class_name, 64) == 0 ||
      std::wcscmp(class_name, kFlutterRegularHostWindowClassName) != 0) {
    return TRUE;
  }
  search->result = window;
  return FALSE;
}

HWND ResolveFlutterRegularHostWindow() {
  FlutterRegularHostSearch search{::GetCurrentProcessId(), nullptr};
  ::EnumWindows(FindFlutterRegularHostWindow,
                reinterpret_cast<LPARAM>(&search));
  return search.result;
}

constexpr UINT_PTR kDetachedWindowSubclassId = 706;
std::unordered_map<HWND, double> g_detached_window_aspect_ratios;
std::unordered_map<HWND, RECT> g_picture_in_picture_restore_bounds;

LRESULT CALLBACK DetachedWindowSubclassProc(HWND window,
                                            UINT message,
                                            WPARAM wparam,
                                            LPARAM lparam,
                                            UINT_PTR,
                                            DWORD_PTR) {
  if (message == WM_NCDESTROY) {
    g_detached_window_aspect_ratios.erase(window);
    g_picture_in_picture_restore_bounds.erase(window);
    ::RemoveWindowSubclass(window, DetachedWindowSubclassProc,
                           kDetachedWindowSubclassId);
    return ::DefSubclassProc(window, message, wparam, lparam);
  }
  if (message != WM_SIZING || lparam == 0) {
    return ::DefSubclassProc(window, message, wparam, lparam);
  }

  const auto ratio_it = g_detached_window_aspect_ratios.find(window);
  if (ratio_it == g_detached_window_aspect_ratios.end() ||
      ratio_it->second <= 0.0) {
    return ::DefSubclassProc(window, message, wparam, lparam);
  }

  auto* sizing_rect = reinterpret_cast<RECT*>(lparam);
  RECT current_window = {};
  RECT current_client = {};
  ::GetWindowRect(window, &current_window);
  ::GetClientRect(window, &current_client);
  const int frame_width =
      (current_window.right - current_window.left) - current_client.right;
  const int frame_height =
      (current_window.bottom - current_window.top) - current_client.bottom;
  const int proposed_width = sizing_rect->right - sizing_rect->left;
  const int proposed_height = sizing_rect->bottom - sizing_rect->top;
  const double ratio = ratio_it->second;

  const bool size_from_height =
      wparam == WMSZ_TOP || wparam == WMSZ_BOTTOM;
  if (size_from_height) {
    const int client_height = std::max(1, proposed_height - frame_height);
    const int target_width =
        static_cast<int>(std::lround(client_height * ratio)) + frame_width;
    sizing_rect->right = sizing_rect->left + target_width;
  } else {
    const int client_width = std::max(1, proposed_width - frame_width);
    const int target_height =
        static_cast<int>(std::lround(client_width / ratio)) + frame_height;
    if (wparam == WMSZ_TOPLEFT || wparam == WMSZ_TOPRIGHT) {
      sizing_rect->top = sizing_rect->bottom - target_height;
    } else {
      sizing_rect->bottom = sizing_rect->top + target_height;
    }
  }
  return TRUE;
}

void SetDetachedWindowAspectRatio(HWND window, double ratio) {
  if (ratio <= 0.0 || !std::isfinite(ratio)) {
    g_detached_window_aspect_ratios.erase(window);
    ::RemoveWindowSubclass(window, DetachedWindowSubclassProc,
                           kDetachedWindowSubclassId);
    return;
  }
  g_detached_window_aspect_ratios[window] = ratio;
  ::SetWindowSubclass(window, DetachedWindowSubclassProc,
                      kDetachedWindowSubclassId, 0);
}

void MakeDetachedWindowFrameless(HWND window) {
  LONG_PTR style = ::GetWindowLongPtrW(window, GWL_STYLE);
  style &= ~WS_CAPTION;
  style |= WS_THICKFRAME | WS_SYSMENU | WS_MINIMIZEBOX | WS_MAXIMIZEBOX;
  ::SetWindowLongPtrW(window, GWL_STYLE, style);
  ::SetWindowPos(window, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE |
                     SWP_FRAMECHANGED);
}

void SetDetachedWindowClientSize(HWND window, double logical_width,
                                 double logical_height) {
  if (logical_width <= 0.0 || logical_height <= 0.0) {
    return;
  }
  const UINT dpi = ::GetDpiForWindow(window);
  const double scale = dpi > 0 ? static_cast<double>(dpi) / 96.0 : 1.0;
  RECT bounds = {
      0, 0, static_cast<LONG>(std::lround(logical_width * scale)),
      static_cast<LONG>(std::lround(logical_height * scale))};
  const DWORD style = static_cast<DWORD>(::GetWindowLongPtrW(window, GWL_STYLE));
  const DWORD ex_style =
      static_cast<DWORD>(::GetWindowLongPtrW(window, GWL_EXSTYLE));
  ::AdjustWindowRectExForDpi(&bounds, style, FALSE, ex_style, dpi);
  ::SetWindowPos(window, nullptr, 0, 0, bounds.right - bounds.left,
                 bounds.bottom - bounds.top,
                 SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
}

double ReadDouble(const flutter::EncodableMap& args,
                  const char* key,
                  double fallback);
bool ReadBool(const flutter::EncodableMap& args,
              const char* key,
              bool fallback);

std::string ReadString(const flutter::EncodableMap& args,
                       const char* key,
                       const std::string& fallback = "") {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return fallback;
  }
  if (const auto* value = std::get_if<std::string>(&it->second)) {
    return *value;
  }
  return fallback;
}

void SetDetachedWindowPictureInPicture(
    HWND window,
    const flutter::EncodableMap& args) {
  const bool enabled = ReadBool(args, "enabled", false);
  if (!enabled) {
    const auto restore_it = g_picture_in_picture_restore_bounds.find(window);
    if (restore_it == g_picture_in_picture_restore_bounds.end()) {
      return;
    }
    const RECT restore = restore_it->second;
    g_picture_in_picture_restore_bounds.erase(restore_it);
    ::SetWindowPos(window, nullptr, restore.left, restore.top,
                   restore.right - restore.left, restore.bottom - restore.top,
                   SWP_NOZORDER | SWP_NOACTIVATE);
    return;
  }

  if (g_picture_in_picture_restore_bounds.find(window) ==
      g_picture_in_picture_restore_bounds.end()) {
    RECT current = {};
    if (::GetWindowRect(window, &current)) {
      g_picture_in_picture_restore_bounds[window] = current;
    }
  }

  const HMONITOR monitor = ::MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST);
  MONITORINFO monitor_info = {};
  monitor_info.cbSize = sizeof(monitor_info);
  if (monitor == nullptr || !::GetMonitorInfoW(monitor, &monitor_info)) {
    return;
  }
  const RECT work = monitor_info.rcWork;
  const double work_width = static_cast<double>(work.right - work.left);
  const double work_height = static_cast<double>(work.bottom - work.top);
  const double ratio = std::clamp(ReadDouble(args, "aspectRatio", 16.0 / 9.0),
                                  0.5, 3.0);
  const UINT dpi = ::GetDpiForWindow(window);
  const double scale = dpi > 0 ? static_cast<double>(dpi) / 96.0 : 1.0;
  const double margin = std::max(0.0, ReadDouble(args, "margin", 16.0) * scale);
  const double available_width = std::max(1.0, work_width - margin * 2.0);
  double client_height = std::min(work_height / 3.0,
                                  std::max(1.0, work_height - margin * 2.0));
  double client_width = client_height * ratio;
  if (client_width > available_width) {
    client_width = available_width;
    client_height = client_width / ratio;
  }
  SetDetachedWindowClientSize(window, client_width / scale,
                              client_height / scale);

  RECT resized = {};
  if (!::GetWindowRect(window, &resized)) {
    return;
  }
  const int window_width = resized.right - resized.left;
  const int window_height = resized.bottom - resized.top;
  const std::string placement = ReadString(args, "placement", "topRight");
  const int left = work.left + static_cast<int>(std::lround(margin));
  const int right =
      work.right - window_width - static_cast<int>(std::lround(margin));
  const int top = work.top + static_cast<int>(std::lround(margin));
  const int bottom =
      work.bottom - window_height - static_cast<int>(std::lround(margin));
  const bool place_left =
      placement == "topLeft" || placement == "bottomLeft";
  const bool place_bottom =
      placement == "bottomLeft" || placement == "bottomRight";
  ::SetWindowPos(window, nullptr, place_left ? left : right,
                 place_bottom ? bottom : top, 0, 0,
                 SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
}

std::optional<int64_t> ToInt64(const flutter::EncodableValue& value) {
  if (const auto* i32 = std::get_if<int32_t>(&value)) {
    return static_cast<int64_t>(*i32);
  }
  if (const auto* i64 = std::get_if<int64_t>(&value)) {
    return *i64;
  }
  if (const auto* d = std::get_if<double>(&value)) {
    return static_cast<int64_t>(*d);
  }
  if (const auto* s = std::get_if<std::string>(&value)) {
    try {
      return std::stoll(*s);
    } catch (...) {
      return std::nullopt;
    }
  }
  return std::nullopt;
}

std::optional<int64_t> ReadInt64(const flutter::EncodableMap& args,
                                 const char* key) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return std::nullopt;
  }
  return ToInt64(it->second);
}

double ReadDouble(const flutter::EncodableMap& args,
                  const char* key,
                  double fallback = 0.0) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return fallback;
  }
  if (const auto* d = std::get_if<double>(&it->second)) {
    return *d;
  }
  if (const auto* i32 = std::get_if<int32_t>(&it->second)) {
    return static_cast<double>(*i32);
  }
  if (const auto* i64 = std::get_if<int64_t>(&it->second)) {
    return static_cast<double>(*i64);
  }
  if (const auto* s = std::get_if<std::string>(&it->second)) {
    try {
      return std::stod(*s);
    } catch (...) {
      return fallback;
    }
  }
  return fallback;
}

bool ReadBool(const flutter::EncodableMap& args,
              const char* key,
              bool fallback = false) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return fallback;
  }
  if (const auto* b = std::get_if<bool>(&it->second)) {
    return *b;
  }
  if (const auto* i32 = std::get_if<int32_t>(&it->second)) {
    return *i32 != 0;
  }
  if (const auto* i64 = std::get_if<int64_t>(&it->second)) {
    return *i64 != 0;
  }
  if (const auto* s = std::get_if<std::string>(&it->second)) {
    const std::string value = *s;
    return value == "1" || value == "true" || value == "yes" ||
           value == "on";
  }
  return fallback;
}

int LogicalToPhysical(HWND window, double value) {
  const UINT dpi = ::GetDpiForWindow(window);
  const double scale = dpi > 0 ? static_cast<double>(dpi) / 96.0 : 1.0;
  return static_cast<int>(std::lround(value * scale));
}

void LogNativeVideo(const std::string& message);

struct MpvWindowSearch {
  DWORD pid;
  HWND found;
};

BOOL CALLBACK FindMpvWindow(HWND window, LPARAM parameter) {
  auto* search = reinterpret_cast<MpvWindowSearch*>(parameter);
  DWORD pid = 0;
  ::GetWindowThreadProcessId(window, &pid);
  if (pid != search->pid) return TRUE;
  wchar_t cls[32] = {};
  ::GetClassNameW(window, cls, 32);
  if (std::wcscmp(cls, L"mpv") != 0) return TRUE;
  // mpv keeps a hidden window of the same class around; the one that shows video is the visible one
  if (!::IsWindowVisible(window)) return TRUE;
  search->found = window;
  return FALSE;
}

int SetMpvProperty(mpv_handle* mpv, const char* name, const std::string& value) {
  const int result = ::mpv_set_property_string(mpv, name, value.c_str());
  LogNativeVideo(std::string("mpv own output: ") + name + "=" + value + " -> " +
                 (result < 0 ? ::mpv_error_string(result) : "ok"));
  return result;
}

int64_t HwndToInt64(HWND hwnd) {
  return static_cast<int64_t>(reinterpret_cast<intptr_t>(hwnd));
}

flutter::EncodableMap BuildWindowDiagnostics(HWND hwnd) {
  flutter::EncodableMap result;
  result[flutter::EncodableValue("hwnd")] =
      flutter::EncodableValue(HwndToInt64(hwnd));
  if (hwnd == nullptr) {
    return result;
  }

  const LONG_PTR style = ::GetWindowLongPtrW(hwnd, GWL_STYLE);
  const LONG_PTR ex_style = ::GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
  DWORD process_id = 0;
  const DWORD thread_id = ::GetWindowThreadProcessId(hwnd, &process_id);
  result[flutter::EncodableValue("style")] =
      flutter::EncodableValue(static_cast<int64_t>(style));
  result[flutter::EncodableValue("exStyle")] =
      flutter::EncodableValue(static_cast<int64_t>(ex_style));
  result[flutter::EncodableValue("visible")] =
      flutter::EncodableValue(::IsWindowVisible(hwnd) != FALSE);
  result[flutter::EncodableValue("enabled")] =
      flutter::EncodableValue(::IsWindowEnabled(hwnd) != FALSE);
  result[flutter::EncodableValue("threadId")] =
      flutter::EncodableValue(static_cast<int64_t>(thread_id));
  result[flutter::EncodableValue("processId")] =
      flutter::EncodableValue(static_cast<int64_t>(process_id));
  result[flutter::EncodableValue("parent")] =
      flutter::EncodableValue(HwndToInt64(::GetParent(hwnd)));
  result[flutter::EncodableValue("owner")] =
      flutter::EncodableValue(HwndToInt64(::GetWindow(hwnd, GW_OWNER)));
  result[flutter::EncodableValue("zPrev")] =
      flutter::EncodableValue(HwndToInt64(::GetWindow(hwnd, GW_HWNDPREV)));
  result[flutter::EncodableValue("zNext")] =
      flutter::EncodableValue(HwndToInt64(::GetWindow(hwnd, GW_HWNDNEXT)));
  result[flutter::EncodableValue("styleChild")] =
      flutter::EncodableValue((style & WS_CHILD) != 0);
  result[flutter::EncodableValue("stylePopup")] =
      flutter::EncodableValue((style & WS_POPUP) != 0);
  result[flutter::EncodableValue("exLayered")] =
      flutter::EncodableValue((ex_style & WS_EX_LAYERED) != 0);
  result[flutter::EncodableValue("exTransparent")] =
      flutter::EncodableValue((ex_style & WS_EX_TRANSPARENT) != 0);
  result[flutter::EncodableValue("exNoActivate")] =
      flutter::EncodableValue((ex_style & WS_EX_NOACTIVATE) != 0);
  return result;
}

flutter::EncodableMap BuildHitTestDiagnostics(HWND host_window,
                                              HWND overlay_window) {
  flutter::EncodableMap result;
  RECT rect = {};
  if (host_window == nullptr || overlay_window == nullptr ||
      !::GetWindowRect(overlay_window, &rect) || rect.right <= rect.left ||
      rect.bottom <= rect.top) {
    return result;
  }

  POINT screen_point = {
      (rect.left + rect.right) / 2,
      (rect.top + rect.bottom) / 2,
  };
  result[flutter::EncodableValue("screenX")] =
      flutter::EncodableValue(static_cast<int32_t>(screen_point.x));
  result[flutter::EncodableValue("screenY")] =
      flutter::EncodableValue(static_cast<int32_t>(screen_point.y));
  result[flutter::EncodableValue("windowFromPoint")] =
      flutter::EncodableValue(HwndToInt64(::WindowFromPoint(screen_point)));

  POINT client_point = screen_point;
  if (::ScreenToClient(host_window, &client_point)) {
    result[flutter::EncodableValue("hostClientX")] =
        flutter::EncodableValue(static_cast<int32_t>(client_point.x));
    result[flutter::EncodableValue("hostClientY")] =
        flutter::EncodableValue(static_cast<int32_t>(client_point.y));
    result[flutter::EncodableValue("childFromPointAll")] =
        flutter::EncodableValue(HwndToInt64(::ChildWindowFromPointEx(
            host_window, client_point, CWP_SKIPINVISIBLE | CWP_SKIPDISABLED)));
    result[flutter::EncodableValue("childFromPointSkipTransparent")] =
        flutter::EncodableValue(HwndToInt64(::ChildWindowFromPointEx(
            host_window, client_point,
            CWP_SKIPINVISIBLE | CWP_SKIPDISABLED | CWP_SKIPTRANSPARENT)));
  }
  return result;
}

bool HostClientOriginOnScreen(HWND host_window, POINT* origin) {
  if (host_window == nullptr || origin == nullptr) {
    return false;
  }
  origin->x = 0;
  origin->y = 0;
  return ::ClientToScreen(host_window, origin) != FALSE;
}

bool HostWindowCanShowOverlay(HWND host_window, bool host_window_active) {
  if (!host_window_active || host_window == nullptr ||
      ::IsIconic(host_window) || !::IsWindowVisible(host_window)) {
    return false;
  }

  const HWND foreground_window = ::GetForegroundWindow();
  if (foreground_window == nullptr) {
    return true;
  }

  DWORD host_process_id = 0;
  DWORD foreground_process_id = 0;
  ::GetWindowThreadProcessId(host_window, &host_process_id);
  ::GetWindowThreadProcessId(foreground_window, &foreground_process_id);
  if (host_process_id == 0 || foreground_process_id == 0) {
    return true;
  }
  return host_process_id == foreground_process_id;
}

void LogNativeVideo(const std::string& message) {
  std::cout << "NipaPlay WindowsNativeVideo: " << message << std::endl;
}

bool HasTransparentWindowBackgroundOverride() {
  wchar_t value[8] = {};
  const DWORD length = ::GetEnvironmentVariableW(
      L"NIPAPLAY_DISABLE_WINDOWS_TRANSPARENT_BACKGROUND", value,
      static_cast<DWORD>(std::size(value)));
  return length > 0 && value[0] == L'1';
}

bool ApplyTransparentAccent(HWND hwnd, const char* label) {
  if (hwnd == nullptr) {
    LogNativeVideo(std::string(label) + " transparent accent skipped: hwnd=0");
    return false;
  }

  typedef enum _ACCENT_STATE {
    ACCENT_DISABLED = 0,
    ACCENT_ENABLE_GRADIENT = 1,
    ACCENT_ENABLE_TRANSPARENTGRADIENT = 2,
    ACCENT_ENABLE_BLURBEHIND = 3,
    ACCENT_ENABLE_ACRYLICBLURBEHIND = 4,
    ACCENT_ENABLE_HOSTBACKDROP = 5,
    ACCENT_INVALID_STATE = 6
  } ACCENT_STATE;
  struct ACCENTPOLICY {
    int nAccentState;
    int nFlags;
    int nColor;
    int nAnimationId;
  };
  struct WINCOMPATTRDATA {
    int nAttribute;
    PVOID pData;
    ULONG ulDataSize;
  };
  typedef BOOL(WINAPI* SetWindowCompositionAttributeProc)(
      HWND, WINCOMPATTRDATA*);

  HMODULE user32 = ::LoadLibraryW(L"user32.dll");
  if (user32 == nullptr) {
    LogNativeVideo(std::string(label) +
                   " transparent accent failed: LoadLibrary user32 error=" +
                   std::to_string(::GetLastError()));
    return false;
  }

  auto set_window_composition_attribute =
      reinterpret_cast<SetWindowCompositionAttributeProc>(
          ::GetProcAddress(user32, "SetWindowCompositionAttribute"));
  if (set_window_composition_attribute == nullptr) {
    const DWORD error = ::GetLastError();
    ::FreeLibrary(user32);
    LogNativeVideo(std::string(label) +
                   " transparent accent failed: missing API error=" +
                   std::to_string(error));
    return false;
  }

  ACCENTPOLICY policy = {};
  policy.nAccentState = ACCENT_ENABLE_TRANSPARENTGRADIENT;
  policy.nFlags = 2;
  policy.nColor = 0x00000000;
  policy.nAnimationId = 0;
  WINCOMPATTRDATA data = {};
  data.nAttribute = 19;
  data.pData = &policy;
  data.ulDataSize = sizeof(policy);

  ::SetLastError(ERROR_SUCCESS);
  const BOOL ok = set_window_composition_attribute(hwnd, &data);
  const DWORD error = ::GetLastError();
  ::FreeLibrary(user32);
  if (!ok) {
    LogNativeVideo(std::string(label) +
                   " transparent accent failed: SetWindowCompositionAttribute "
                   "error=" +
                   std::to_string(error) + " hwnd=" +
                   std::to_string(HwndToInt64(hwnd)));
    return false;
  }

  LogNativeVideo(std::string(label) + " transparent accent enabled hwnd=" +
                 std::to_string(HwndToInt64(hwnd)) + " style=" +
                 std::to_string(static_cast<int64_t>(
                     ::GetWindowLongPtrW(hwnd, GWL_STYLE))) +
                 " exStyle=" +
                 std::to_string(static_cast<int64_t>(
                     ::GetWindowLongPtrW(hwnd, GWL_EXSTYLE))));
  return true;
}

std::string OptionalInt64ToString(const std::optional<int64_t>& value) {
  return value.has_value() ? std::to_string(value.value()) : "null";
}

// The overlay window is never shown: mpv draws into its own window, a child of the host. It stays as the handle the
// player is attached with (getViewHandles / attachPlayer, BuildHandles).
LRESULT CALLBACK OverlayWndProc(HWND hwnd,
                                UINT message,
                                WPARAM wparam,
                                LPARAM lparam) {
  switch (message) {
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    case WM_NCHITTEST:
      return HTTRANSPARENT;
    case WM_ERASEBKGND:
      return 1;
    default:
      return ::DefWindowProc(hwnd, message, wparam, lparam);
  }
}

void RegisterOverlayWindowClass() {
  static bool registered = false;
  if (registered) {
    return;
  }

  WNDCLASSW window_class = {};
  window_class.style = CS_OWNDC | CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS;
  window_class.hCursor = ::LoadCursor(nullptr, IDC_ARROW);
  window_class.hInstance = ::GetModuleHandle(nullptr);
  window_class.lpszClassName = kOverlayWindowClassName;
  window_class.lpfnWndProc = OverlayWndProc;
  window_class.hbrBackground = reinterpret_cast<HBRUSH>(::GetStockObject(
      BLACK_BRUSH));

  ::RegisterClassW(&window_class);
  registered = true;
}

}  // namespace

WindowsNativeVideoPlugin::WindowsNativeVideoPlugin(
    HWND host_window,
    HWND flutter_view,
    flutter::BinaryMessenger* messenger)
    : host_window_(host_window),
      flutter_view_(flutter_view),
      main_host_window_(host_window),
      main_flutter_view_(flutter_view) {
  LogNativeVideo("plugin created host=" + std::to_string(HwndToInt64(host_window_)) +
                 " flutterView=" + std::to_string(HwndToInt64(flutter_view_)));
  if (!HasTransparentWindowBackgroundOverride()) {
    host_transparent_background_enabled_ =
        ApplyTransparentAccent(host_window_, "HostWindow");
  } else {
    LogNativeVideo("HostWindow transparent accent disabled by environment");
  }
  HookModuoView(::FindWindowExW(host_window_, nullptr, L"FLUTTERVIEW", nullptr));
  g_child_log = [](const std::string& line) { LogNativeVideo(line); };
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleMethodCall(call, std::move(result));
  });
  desktop_window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, kDesktopWindowChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  desktop_window_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleDesktopWindowMethodCall(call, std::move(result));
      });
}

WindowsNativeVideoPlugin::~WindowsNativeVideoPlugin() {
  Destroy();
}

void WindowsNativeVideoPlugin::SetFlutterView(HWND flutter_view) {
  flutter_view_ = flutter_view;
  LogNativeVideo("SetFlutterView flutterView=" +
                 std::to_string(HwndToInt64(flutter_view_)));
}

void WindowsNativeVideoPlugin::HostWindowDidChange() {
  // mpv's own window follows the host by itself: SyncOverlayWindowToHost returns early whenever the overlay frame is
  // not valid (reset by a hide of the player layer) or the host "cannot show the overlay", and after the first
  // collapse / expand mpv's window then stopped following moves, resizes and maximise (real desktop).
  if (mpv_window_ != nullptr && !mpv_window_suppressed_) PlaceMpvOwnWindow(false);
  SyncOverlayWindowToHost(false);
}

// Completion of a RunMpvJob, back on the platform thread (the job window was made there): lparam is the callback.
constexpr UINT kMpvJobDoneMessage = WM_APP + 0x4E57;

// Files dropped on mpv's own window (mpv owning playback) go to Moduo, not to mpv: mpv would open them itself
// (loadfile replace / sub-add) around Moduo's history, resume and episodes, and a dropped danmaku .xml would stop the
// video. The runner replaces mpv's OLE drop target with this one (RegisterMpvDropTarget, on the platform thread) and
// hands the paths to Dart ("mpvDropFiles" -> MoNativeVideo -> the shell's drop handling, as for a drop on Moduo).
class MpvDropTarget : public IDropTarget {
 public:
  explicit MpvDropTarget(std::function<void(const std::vector<std::wstring>&)> on_drop)
      : on_drop_(std::move(on_drop)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** object) override {
    if (riid == IID_IUnknown || riid == IID_IDropTarget) {
      *object = static_cast<IDropTarget*>(this);
      AddRef();
      return S_OK;
    }
    *object = nullptr;
    return E_NOINTERFACE;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return ++refs_; }
  ULONG STDMETHODCALLTYPE Release() override {
    const ULONG left = --refs_;
    if (left == 0) delete this;
    return left;
  }
  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data, DWORD, POINTL, DWORD* effect) override {
    FORMATETC format = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    has_files_ = data != nullptr && data->QueryGetData(&format) == S_OK;
    *effect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE DragOver(DWORD, POINTL, DWORD* effect) override {
    *effect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE DragLeave() override { return S_OK; }
  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data, DWORD, POINTL, DWORD* effect) override {
    std::vector<std::wstring> files;
    FORMATETC format = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    STGMEDIUM medium = {};
    if (data != nullptr && SUCCEEDED(data->GetData(&format, &medium))) {
      auto drop = static_cast<HDROP>(::GlobalLock(medium.hGlobal));
      if (drop != nullptr) {
        const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
        for (UINT i = 0; i < count; i++) {
          const UINT length = ::DragQueryFileW(drop, i, nullptr, 0);
          std::wstring path(length, L'\0');
          ::DragQueryFileW(drop, i, path.data(), length + 1);
          files.push_back(path);
        }
        ::GlobalUnlock(medium.hGlobal);
      }
      ::ReleaseStgMedium(&medium);
    }
    *effect = files.empty() ? DROPEFFECT_NONE : DROPEFFECT_COPY;
    if (!files.empty()) on_drop_(files);
    return S_OK;
  }

 private:
  std::atomic<ULONG> refs_{1};
  bool has_files_ = false;
  std::function<void(const std::vector<std::wstring>&)> on_drop_;
};

void WindowsNativeVideoPlugin::RegisterMpvDropTarget() {
  const HWND window = mpv_window_;
  if (window == nullptr || window == drop_registered_window_) return;
  drop_registered_window_ = window;
  if (IsChildOf(window, host_window_)) {
    // a child of the host: the swap runs on mpv's thread (kMpvSwapDrop, see MpvChildProc), the drop comes back to the
    // platform thread through the job window; nothing here waits for mpv's thread
    const HWND reply_to = EnsureMpvJobWindow();
    auto* target = new MpvDropTarget([this, reply_to](const std::vector<std::wstring>& files) {
      auto paths = std::make_shared<flutter::EncodableList>();
      for (const auto& file : files) {
        const int length = ::WideCharToMultiByte(CP_UTF8, 0, file.c_str(), -1, nullptr, 0, nullptr, nullptr);
        std::string utf8(length > 0 ? length - 1 : 0, '\0');
        if (length > 0) ::WideCharToMultiByte(CP_UTF8, 0, file.c_str(), -1, utf8.data(), length, nullptr, nullptr);
        paths->emplace_back(utf8);
      }
      auto* send = new std::function<void()>([this, paths]() {
        LogNativeVideo("files dropped on the video: " + std::to_string(paths->size()));
        if (channel_) channel_->InvokeMethod("mpvDropFiles", std::make_unique<flutter::EncodableValue>(*paths));
      });
      if (reply_to == nullptr || !::PostMessageW(reply_to, kMpvJobDoneMessage, 0, reinterpret_cast<LPARAM>(send))) {
        delete send;
      }
    });
    if (!::PostMessageW(window, kMpvSwapDrop, 0, reinterpret_cast<LPARAM>(target))) target->Release();
    return;
  }
  ::OleInitialize(nullptr);   // OLE drag and drop on this (platform) thread; S_FALSE when already done
  const HRESULT revoked = ::RevokeDragDrop(window);
  auto* target = new MpvDropTarget([this](const std::vector<std::wstring>& files) {
    flutter::EncodableList paths;
    for (const auto& file : files) {
      const int length = ::WideCharToMultiByte(CP_UTF8, 0, file.c_str(), -1, nullptr, 0, nullptr, nullptr);
      std::string utf8(length > 0 ? length - 1 : 0, '\0');
      if (length > 0) ::WideCharToMultiByte(CP_UTF8, 0, file.c_str(), -1, utf8.data(), length, nullptr, nullptr);
      paths.emplace_back(utf8);
    }
    LogNativeVideo("files dropped on mpv's window: " + std::to_string(paths.size()));
    if (channel_) {
      channel_->InvokeMethod("mpvDropFiles", std::make_unique<flutter::EncodableValue>(paths));
    }
  });
  const HRESULT registered = ::RegisterDragDrop(window, target);
  target->Release();   // RegisterDragDrop holds its own reference
  LogNativeVideo("mpv window drop target: revoke " + std::to_string(static_cast<long>(revoked)) + ", register " +
                 std::to_string(static_cast<long>(registered)));
}

// The host was hidden (tray) or shown again: hide mpv's own window with it, and bring it back only if it was shown.
void WindowsNativeVideoPlugin::HostWindowShown(bool shown) {
  const HWND window = mpv_window_;
  if (window == nullptr) return;
  if (IsChildOf(window, host_window_)) return;   // a child is hidden and shown with the host
  if (!shown) {
    if (::IsWindowVisible(window)) {
      mpv_hidden_with_host_ = true;
      ::ShowWindowAsync(window, SW_HIDE);
      LogNativeVideo("host hidden: mpv window hidden with it");
    }
  } else if (mpv_hidden_with_host_) {
    mpv_hidden_with_host_ = false;
    ::ShowWindowAsync(window, SW_SHOWNOACTIVATE);
    LogNativeVideo("host shown: mpv window shown again");
  }
}

void WindowsNativeVideoPlugin::HostWindowDidActivate() {
  host_window_active_ = true;
  SyncOverlayWindowToHost(true);
}

void WindowsNativeVideoPlugin::HostWindowDidDeactivate() {
  host_window_active_ = false;
  HideOverlayWindow(false);
}

void WindowsNativeVideoPlugin::HostWindowZOrderDidChange() {
  SyncOverlayWindowToHost(true);
}


// The force-window=yes watchdog (AttachMpvOwnWindow), for Moduo's playback stats (`watchdogStatus`): how often it
// fired since start, and how long the last attach's force-window=yes took.
static std::atomic<int> g_force_window_watchdog_hits{0};
static std::atomic<int> g_force_window_last_ms{-1};

static LRESULT CALLBACK MpvJobWndProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == kMpvJobDoneMessage) {
    auto* done = reinterpret_cast<std::function<void()>*>(lparam);
    if (done != nullptr) {
      (*done)();
      delete done;
    }
    return 0;
  }
  return ::DefWindowProcW(hwnd, message, wparam, lparam);
}

HWND WindowsNativeVideoPlugin::EnsureMpvJobWindow() {
  if (mpv_job_window_ == nullptr) {   // platform thread: its messages come back here
    static bool registered = false;
    if (!registered) {
      WNDCLASSW wc = {};
      wc.lpfnWndProc = MpvJobWndProc;
      wc.hInstance = ::GetModuleHandleW(nullptr);
      wc.lpszClassName = L"ModuoMpvJobWindow";
      registered = ::RegisterClassW(&wc) != 0 || ::GetLastError() == ERROR_CLASS_ALREADY_EXISTS;
    }
    mpv_job_window_ = ::CreateWindowExW(0, L"ModuoMpvJobWindow", L"", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr,
                                        ::GetModuleHandleW(nullptr), nullptr);
  }
  return mpv_job_window_;
}

uint64_t WindowsNativeVideoPlugin::NewCollapseGeneration() {
  std::lock_guard<std::mutex> lock(collapse_slot_->mutex);
  collapse_slot_->frame.reset();
  return ++collapse_slot_->gen;
}

void WindowsNativeVideoPlugin::StoreCollapseFrame(const std::shared_ptr<MoCollapseFrameSlot>& slot, uint64_t gen,
                                                  const std::shared_ptr<MoFrame>& frame) {
  if (!slot || !frame || frame->data.empty()) return;
  std::lock_guard<std::mutex> lock(slot->mutex);
  if (slot->gen == gen) slot->frame = frame;   // a later collapse / expand started meanwhile: not this one's frame
}

// A closure to run on the platform thread (the mpv job window's procedure). Any thread.
static void PostToPlatform(HWND reply_to, std::function<void()> fn) {
  if (reply_to == nullptr) return;
  auto* callback = new std::function<void()>(std::move(fn));
  if (!::PostMessageW(reply_to, kMpvJobDoneMessage, 0, reinterpret_cast<LPARAM>(callback))) delete callback;
}

bool WindowsNativeVideoPlugin::JoinOrStartGrab(bool allow_start, bool from_screen, bool hide_osc, bool only_if_paused,
                                               bool keep, const char* why,
                                               std::function<void(std::shared_ptr<MoFrame>, bool)> waiter) {
  const int64_t handle = attached_player_handle_;
  if (handle == 0) return false;
  auto state = grab_;
  const ULONGLONG now = ::GetTickCount64();
  {
    std::lock_guard<std::mutex> lock(state->mutex);
    if (state->in_flight) {
      const ULONGLONG age = now - state->in_flight_since;
      if (age < 1500) {
        if (waiter) state->waiters.push_back([waiter](std::shared_ptr<MoFrame> f) { waiter(std::move(f), true); });
        return true;
      }
      MoInputDiagEvent(("grab not started (" + std::string(why) + "): the last one still runs after " +
                        std::to_string(age) + " ms")
                           .c_str(),
                       nullptr, false);
      return false;
    }
    if (!allow_start) return false;
    if (mpv_window_suppressed_.load() || (host_window_ != nullptr && ::IsIconic(host_window_))) {
      MoInputDiagEvent(("grab not started (" + std::string(why) + "): mpv's window is hidden or Moduo is minimized")
                           .c_str(),
                       nullptr, false);
      return false;
    }
    state->in_flight = true;
    state->in_flight_since = now;
    if (waiter) state->waiters.push_back([waiter](std::shared_ptr<MoFrame> f) { waiter(std::move(f), false); });
  }
  std::thread([state, handle, from_screen, hide_osc, only_if_paused, keep]() {
    const ULONGLONG started = ::GetTickCount64();
    auto* h = reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(handle));
    std::shared_ptr<MoFrame> f;
    bool skip = false;
    if (only_if_paused) {
      char* p = ::mpv_get_property_string(h, "pause");
      skip = !(p != nullptr && std::string(p) == "yes");
      if (p != nullptr) ::mpv_free(p);
    }
    if (!skip) {
      if (hide_osc) {
        // a collapse: Moduo pauses anyway; pausing first redraws the picture at once without the bars (while
        // playing the hidden bars reached the screen only with the next video frame, +46 ms). Dart notes whether it
        // was playing before it asks for the collapse (MoNativeVideo.leaveOwned), so this pause changes nothing there.
        const char* pause_cmd[] = {"set", "pause", "yes", nullptr};
        ::mpv_command(h, pause_cmd);
        HideOscForGrab(h);
      }
      f = CaptureMpvFrame(handle, from_screen);
    }
    std::vector<std::function<void(std::shared_ptr<MoFrame>)>> waiters;
    {
      std::lock_guard<std::mutex> lock(state->mutex);
      state->in_flight = false;
      if (keep && f && !f->data.empty()) {
        state->last = f;
        state->last_started_at = started;
      }
      waiters.swap(state->waiters);
    }
    for (auto& w : waiters) w(f);
    const ULONGLONG took = ::GetTickCount64() - started;
    if (took > 1000) MoInputDiagEvent(("grab took " + std::to_string(took) + " ms (mpv)").c_str(), nullptr, false);
  }).detach();
  return true;
}

void WindowsNativeVideoPlugin::GrabThen(bool allow_start, bool from_screen, bool hide_osc, DWORD timeout_ms,
                                        std::function<void(std::shared_ptr<MoFrame>, bool)> then) {
  const HWND reply_to = EnsureMpvJobWindow();
  auto decided = std::make_shared<std::atomic<bool>>(false);
  auto deliver = [then, decided](std::shared_ptr<MoFrame> f, bool reused) {   // platform thread, the first one wins
    if (!decided->exchange(true)) then(std::move(f), reused);
  };
  {
    auto state = grab_;
    std::unique_lock<std::mutex> lock(state->mutex);
    std::shared_ptr<MoFrame> last;
    last.swap(state->last);   // taken, or too old to be this transition's picture: gone either way
    if (last && ::GetTickCount64() - state->last_started_at < 1500) {
      lock.unlock();
      deliver(std::move(last), true);
      return;
    }
  }
  const bool waiting = JoinOrStartGrab(allow_start, from_screen, hide_osc, false, false, "transition",
                                       [reply_to, deliver](std::shared_ptr<MoFrame> f, bool joined) {
                                         PostToPlatform(reply_to, [deliver, f, joined]() { deliver(f, joined); });
                                       });
  if (!waiting) {
    deliver(nullptr, false);
    return;
  }
  if (timeout_ms > 0) {
    std::thread([reply_to, deliver, timeout_ms]() {
      ::Sleep(timeout_ms);
      PostToPlatform(reply_to, [deliver]() { deliver(nullptr, false); });
    }).detach();
  }
}

void WindowsNativeVideoPlugin::RunMpvJob(std::function<void()> work, std::function<void()> done) {
  EnsureMpvJobWindow();
  if (!mpv_jobs_thread_.joinable()) {
    mpv_jobs_thread_ = std::thread([this]() {
      while (true) {
        std::vector<std::function<void()>> batch;
        {
          std::unique_lock<std::mutex> lock(mpv_jobs_mutex_);
          mpv_jobs_cv_.wait(lock, [this]() { return mpv_jobs_stop_ || !mpv_jobs_.empty(); });
          if (mpv_jobs_stop_) return;
          batch.swap(mpv_jobs_);
        }
        for (auto& job : batch) job();
      }
    });
  }
  const HWND reply_to = mpv_job_window_;
  std::lock_guard<std::mutex> lock(mpv_jobs_mutex_);
  mpv_jobs_.push_back([work = std::move(work), done = std::move(done), reply_to]() {
    work();
    if (done && reply_to != nullptr) {
      auto* callback = new std::function<void()>(done);
      if (!::PostMessageW(reply_to, kMpvJobDoneMessage, 0, reinterpret_cast<LPARAM>(callback))) delete callback;
    }
  });
  mpv_jobs_cv_.notify_one();
}

void WindowsNativeVideoPlugin::Destroy() {
  mpv_watch_running_ = false;
  esc_watch_running_ = false;
  {
    std::lock_guard<std::mutex> lock(mpv_jobs_mutex_);
    mpv_jobs_stop_ = true;
  }
  mpv_jobs_cv_.notify_all();
  if (mpv_jobs_thread_.joinable()) mpv_jobs_thread_.detach();   // a job stuck in mpv must not hang shutdown
  LogNativeVideo("Destroy overlay=" + std::to_string(HwndToInt64(overlay_window_)) +
                 " attachedPlayer=" + std::to_string(attached_player_handle_) +
                 " visible=" + std::to_string(overlay_visible_ ? 1 : 0));
  if (overlay_window_ != nullptr && overlay_thread_.joinable()) {
    ::PostThreadMessageW(overlay_thread_id_, kOverlayThreadQuit, 0, 0);
    overlay_thread_.join();
    overlay_window_ = nullptr;
  } else if (overlay_window_ != nullptr) {
    ::DestroyWindow(overlay_window_);
    overlay_window_ = nullptr;
  }
  overlay_frame_generation_.reset();
  overlay_frame_rect_valid_ = false;
  overlay_visible_ = false;
  attached_player_handle_ = 0;
}

void WindowsNativeVideoPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* args =
      method_call.arguments()
          ? std::get_if<flutter::EncodableMap>(method_call.arguments())
          : nullptr;
  if (!args) {
    result->Error("INVALID_ARGUMENTS", "Arguments are required");
    return;
  }

  const auto view_id = ReadInt64(*args, "viewId");
  if (!view_id.has_value() || view_id.value() != kWindowHostedVideoSurfaceId) {
    result->Error("VIEW_NOT_FOUND",
                  "Only the window-hosted Windows native video surface is "
                  "supported");
    return;
  }

  const auto& method = method_call.method_name();
  if (method == "getViewHandles") {
    if (EnsureOverlayWindow() == nullptr) {
      result->Error("WINDOW_CREATE_FAILED",
                    "Unable to create Windows native video overlay");
      return;
    }
    LogNativeVideo("getViewHandles " + BuildDiagnosticsSummary());
    result->Success(flutter::EncodableValue(BuildHandles()));
    return;
  }

  if (method == "attachPlayer") {
    if (EnsureOverlayWindow() == nullptr) {
      result->Error("WINDOW_CREATE_FAILED",
                    "Unable to create Windows native video overlay");
      return;
    }
    const int64_t player_handle = ReadInt64(*args, "playerHandle").value_or(0);
    if (player_handle <= 0) {
      result->Error("INVALID_PLAYER_HANDLE",
                    "A valid libmpv player handle is required");
      return;
    }
    // mpv opens its own window, made a child of Moduo's host (AttachMpvOwnWindow). On the mpv job thread
    // (force-window=yes makes mpv build its window); Dart gets the reply, and opens the file, only after all of it is
    // set.
    std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> reply(std::move(result));
    RunMpvJob([this, player_handle]() { AttachMpvOwnWindow(player_handle); },
              [this, player_handle, reply]() {
                attached_player_handle_ = player_handle;
                reply->Success(flutter::EncodableValue(BuildHandles()));
              });
    return;
  }

  // Back / expand (direct switch). mpv's window belongs to mpv's own thread: hiding or showing it with ShowWindow /
  // SetWindowPos, or moving the focus away from it, waits for that thread (47-62 ms measured). DWM cloaking takes it
  // off / puts it back on screen at the next composition without involving that thread; the focus moves on a worker.
  if (method == "hideOwnWindow") {
    mpv_window_suppressed_ = true;
    {
      // the frame for the ball and the thumbnail: the press's grab when there is a fresh one (finished or still
      // running); mpv is not asked again now that its window is going (it may not answer): none -> the last picture
      // stays. Nothing here waits for it.
      const uint64_t gen = NewCollapseGeneration();
      auto slot = collapse_slot_;
      const HWND host = host_window_;
      GrabThen(false, false, false, 2000, [slot, gen, host](std::shared_ptr<MoFrame> f, bool) {
        StoreCollapseFrame(slot, gen, f);
        MoInputDiagEvent(f && !f->data.empty() ? "collapse frame from the press's grab (direct switch)"
                                               : "collapse frame: none, the last picture stays (direct switch)",
                         host);
      });
    }
    const HWND window = mpv_window_;
    if (window != nullptr) {
      SetVideoShown(window, host_window_, false);
      const HWND host = host_window_;
      std::thread([host]() { ForegroundThenFocusView(host, host); }).detach();
    }
    MoInputDiagEvent("collapse (hideOwnWindow)", host_window_);
    LogNativeVideo("hideOwnWindow (cloaked) hwnd=" + std::to_string(HwndToInt64(window)));
    result->Success();
    return;
  }
  // mpv's window exists and is shown (cloaked counts as shown: the page under it is what back reveals)
  if (method == "ownWindowVisible") {
    const HWND window = mpv_window_;
    if (window != nullptr && window != drop_registered_window_) RegisterMpvDropTarget();   // platform thread (OLE)
    result->Success(flutter::EncodableValue(window != nullptr && ::IsWindow(window) && ::IsWindowVisible(window)));
    return;
  }
  // Circle transition (mpv owning playback, MoMiniPlayer.animated). Press: grab the frame early (mouse down on the
  // back button), so that on release the circle can start at once.
  // The frame of the last collapse (collapse_slot_), for the ball's picture and the "continue watching" thumbnail:
  // BGRA, tightly packed, alpha 255, scaled down to at most maxWidth px wide (nearest pixel; 0: full size). Not handed
  // over once: the ball and the thumbnail both take it. Null while this collapse has none (yet). Only copies memory:
  // never asks mpv for anything (a screenshot asked of mpv after the collapse held media_kit's player lock).
  // gen, hash (sampled) and luma (0-255) are for the input diagnostics: which collapse, and not black.
  if (method == "ownedCollapseFrame") {
    std::shared_ptr<MoFrame> f;
    uint64_t gen = 0;
    {
      std::lock_guard<std::mutex> lock(collapse_slot_->mutex);
      f = collapse_slot_->frame;
      gen = collapse_slot_->gen;
    }
    if (!f || f->data.empty() || f->width <= 0 || f->height <= 0 || f->stride < f->width * 4) {
      result->Success();
      return;
    }
    const int max_w = static_cast<int>(ReadDouble(*args, "maxWidth", 640));
    const int w = max_w > 0 && f->width > max_w ? max_w : f->width;
    const int h = static_cast<int>(static_cast<int64_t>(f->height) * w / f->width);
    if (h <= 0 || static_cast<size_t>(f->stride) * f->height > f->data.size()) {
      result->Success();
      return;
    }
    std::vector<uint8_t> out(static_cast<size_t>(w) * h * 4);
    for (int y = 0; y < h; ++y) {
      const uint8_t* src = f->data.data() + static_cast<size_t>(y * f->height / h) * f->stride;
      uint8_t* dst = out.data() + static_cast<size_t>(y) * w * 4;
      for (int x = 0; x < w; ++x) {
        const uint8_t* p = src + static_cast<size_t>(x * f->width / w) * 4;
        dst[x * 4] = p[0];
        dst[x * 4 + 1] = p[1];
        dst[x * 4 + 2] = p[2];
        dst[x * 4 + 3] = 255;
      }
    }
    uint32_t hash = 2166136261u;
    uint64_t luma = 0, samples = 0;
    for (size_t i = 0; i + 3 < out.size(); i += 4 * 61) {
      hash = (hash ^ out[i]) * 16777619u;
      hash = (hash ^ out[i + 1]) * 16777619u;
      hash = (hash ^ out[i + 2]) * 16777619u;
      luma += (out[i] + 5u * out[i + 1] + 2u * out[i + 2]) / 8u;   // B, G, R
      samples++;
    }
    flutter::EncodableMap m;
    m[flutter::EncodableValue("width")] = flutter::EncodableValue(w);
    m[flutter::EncodableValue("height")] = flutter::EncodableValue(h);
    m[flutter::EncodableValue("gen")] = flutter::EncodableValue(static_cast<int64_t>(gen));
    m[flutter::EncodableValue("hash")] = flutter::EncodableValue(static_cast<int64_t>(hash));
    m[flutter::EncodableValue("luma")] = flutter::EncodableValue(samples ? static_cast<int>(luma / samples) : 0);
    m[flutter::EncodableValue("bytes")] = flutter::EncodableValue(std::move(out));
    result->Success(flutter::EncodableValue(m));
    return;
  }
  // input diagnostics from Moduo's Dart side (mo_input_diag.h): one event name with its numbers, no titles or paths
  if (method == "inputDiag") {
    const std::string text = ReadString(*args, "event", "");
    if (!text.empty()) MoInputDiagEvent(text.c_str(), host_window_);
    result->Success();
    return;
  }
  if (method == "ownedPrepare") {
    if (!circle_) circle_ = std::make_unique<MoCircleTransition>(host_window_);
    // Esc / q in mpv's window set user-data/moduo/cmd=back, which Dart reads every 30 ms. Seen here every 4 ms, the
    // frame for the circle is already being grabbed by the time Dart asks for the collapse.
    if (!esc_watch_running_.exchange(true)) {
      std::thread([this]() {
        std::string last, last_press_seq, last_back_seq;
        bool last_back_seq_init = true;
        while (esc_watch_running_) {
          auto* h = reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(attached_player_handle_));
          if (h != nullptr && mpv_window_ != nullptr && !mpv_window_suppressed_) {
            char* v = ::mpv_get_property_string(h, "user-data/moduo/cmd");
            std::string cmd = v ? v : "";
            cmd.erase(std::remove(cmd.begin(), cmd.end(), '"'), cmd.end());   // may come back JSON-quoted
            if (v) ::mpv_free(v);
            // Moduo says whether this Esc leaves the player (user-data/moduo/back-leaves): not while a dialog is up, the
            // next-episode countdown runs or the right panel is open. Then Esc only closes / cancels that: no pause,
            // no grab, no circle.
            bool leaves = true;
            if (cmd == "back" && last != "back") {
              char* bl = ::mpv_get_property_string(h, "user-data/moduo/back-leaves");
              if (bl != nullptr) {
                std::string b = bl;
                b.erase(std::remove(b.begin(), b.end(), '"'), b.end());
                leaves = b != "no";
                ::mpv_free(bl);
              }
              if (!leaves) LogNativeVideo("Esc in mpv's window: Moduo does not leave the player, no circle");
            }
            if (cmd == "back" && last != "back" && leaves) {
              // back (not leaving fullscreen: Esc in fullscreen only leaves it): Moduo pauses anyway; pausing first
              // makes the grab of the frame quicker (a playing frame took 27-51 ms, a paused one ~9 ms)
              RECT wr = {};
              ::GetWindowRect(host_window_, &wr);
              MONITORINFO mi = {sizeof(mi)};
              ::GetMonitorInfoW(::MonitorFromWindow(host_window_, MONITOR_DEFAULTTONEAREST), &mi);
              if (!::EqualRect(&wr, &mi.rcMonitor)) {
                const char* pause_cmd[] = {"set", "pause", "yes", nullptr};
                ::mpv_command(h, pause_cmd);
              }
              HideOscForGrab(h);
              StartPrecapture(true);
              if (circle_enabled_ && circle_ && !::EqualRect(&wr, &mi.rcMonitor)) circle_->Post();
            }
            // uosc's back key: the same early pause and grab as Esc, started here (every 4 ms) instead of after
            // Dart's 30 ms poll; Dart asks for the circle and takes this grab. Whether it was playing is noted first
            // (Dart reads it: "ownedBackWasPlaying").
            // counters written by uosc: back-press-seq when its back key goes down (the grab starts then, no
            // pause: the press may still be cancelled), back-seq when it is used (Dart clears the cmd, not these)
            auto read_seq = [h](const char* name) {
              char* s = ::mpv_get_property_string(h, name);
              std::string v = s ? s : "";
              if (s) ::mpv_free(s);
              v.erase(std::remove(v.begin(), v.end(), '"'), v.end());
              return v;
            };
            const std::string press_seq = read_seq("user-data/moduo/back-press-seq");
            const std::string back_seq = read_seq("user-data/moduo/back-seq");
            if (last_back_seq_init) {
              // the values already there when the watcher starts are not new presses
              last_press_seq = press_seq;
              last_back_seq = back_seq;
              last_back_seq_init = false;
            }
            if (!press_seq.empty() && press_seq != last_press_seq) {
              last_press_seq = press_seq;
              StartPrecapture(true);
            }
            if (!back_seq.empty() && back_seq != last_back_seq) {
              last_back_seq = back_seq;
              char* p = ::mpv_get_property_string(h, "pause");
              back_was_playing_ = (p != nullptr && std::string(p) == "no") ? 1 : 0;
              back_was_playing_at_ = ::GetTickCount64();
              if (p != nullptr) ::mpv_free(p);
              const char* pause_cmd[] = {"set", "pause", "yes", nullptr};
              ::mpv_command(h, pause_cmd);
              HideOscForGrab(h);
              if (!FreshGrab()) StartPrecapture(true);   // the press's grab is usually in hand already
            }
            last = cmd;
          }
          ::Sleep(4);
        }
      }).detach();
    }
    const bool ok = circle_->Prepare();
    circle_->SetPostedHandler([this]() {
      if (mpv_window_ != nullptr && !mpv_window_suppressed_ && ball_radius_ > 0) {
        // marked now (the frame is grabbed on the job thread first): Dart's ownedCollapse right after is "already running"
        collapse_started_at_ = ::GetTickCount64();
        RunCircle(true, ball_x_, ball_y_, ball_radius_, 280, [this](bool ok, double, double, bool) {
          if (ok) {
            LogNativeVideo("circle collapse started by the runner (Esc)");
            return;
          }
          // no circle (no frame within 500 ms): Dart was told "already running", so the runner hides mpv's
          // window itself, as hideOwnWindow does
          mpv_window_suppressed_ = true;
          const HWND window = mpv_window_;
          if (window != nullptr) {
            SetVideoShown(window, host_window_, false);
            const HWND host = host_window_;
            std::thread([host]() { ForegroundThenFocusView(host, host); }).detach();
          }
          MoInputDiagEvent("collapse (Esc): no circle, mpv's window hidden directly", host_window_);
        });
      }
    });
    // once per session, at playback start (mpv's window just came up, nobody is pressing anything): one grab put into
    // the transition window's surface. The first readback took 18-55 ms and the first surface and upload more; later
    // ones ~9 ms, so the first back is as quick as the rest.
    // The grab (screenshot-raw, synchronous in mpv) runs on the mpv job thread, never on the platform thread (see
    // RunMpvJob); the frame is handed to the transition window back on the platform thread.
    if (ok && !circle_->HasFrame() && attached_player_handle_ != 0) {
      // Only while paused (opening, before the reveal): during playback screenshot-raw reconfigures mpv's output and
      // converts on the CPU (zimg), and the picture stalled 400-550 ms right after playback started (real desktop).
      // Skipped, the first back grabs its own frame (the Esc precapture). On the grab thread (one grab
      // at a time, nobody waits for it); not kept as a press's grab.
      const HWND reply_to = EnsureMpvJobWindow();
      JoinOrStartGrab(true, false, false, true, false, "warm-up",
                      [this, reply_to](std::shared_ptr<MoFrame> f, bool) {
                        PostToPlatform(reply_to, [this, f]() {
                          if (f && !f->data.empty() && circle_ && !circle_->HasFrame() &&
                              circle_->SetFrame(f->data.data(), f->width, f->height, f->stride)) {
                            circle_frame_file_gen_ = file_gen_.load();
                          }
                          LogNativeVideo("circle prepared, warm-up grab " + std::to_string(f ? f->ms : 0) + "ms");
                        });
                      });
    }
    result->Success(flutter::EncodableValue(ok));
    return;
  }
  // whether mpv was playing when the command watcher saw uosc's back key and paused it (1.5 s, once); null otherwise
  if (method == "ownedBackWasPlaying") {
    const int v = back_was_playing_.exchange(-1);
    if (v >= 0 && ::GetTickCount64() - back_was_playing_at_.load() < 1500) {
      result->Success(flutter::EncodableValue(v == 1));
    } else {
      result->Success();
    }
    return;
  }
  if (method == "ownedPrecapture") {
    StartPrecapture(false);
    result->Success();
    return;
  }
  // mpv's key bindings from Moduo's shortcut table (lib/moduo/player/mo_mpv_keys.dart): [[key, command], ...]
  if (method == "setOwnedBindings") {
    auto* mpv = reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(attached_player_handle_));
    const auto it = args->find(flutter::EncodableValue("bindings"));
    std::vector<std::pair<std::string, std::string>> bindings;
    if (it != args->end()) {
      if (const auto* list = std::get_if<flutter::EncodableList>(&it->second)) {
        for (const auto& item : *list) {
          const auto* pair = std::get_if<flutter::EncodableList>(&item);
          if (pair == nullptr || pair->size() != 2) continue;
          const auto* key = std::get_if<std::string>(&(*pair)[0]);
          const auto* command = std::get_if<std::string>(&(*pair)[1]);
          if (key != nullptr && command != nullptr) bindings.emplace_back(*key, *command);
        }
      }
    }
    // on the mpv job thread, like the attach (it can come while mpv is still building its window)
    std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> reply(std::move(result));
    RunMpvJob(
        [mpv, bindings]() {
          int applied = 0;
          if (mpv != nullptr) {
            for (const auto& b : bindings) {
              const char* cmd[] = {"keybind", b.first.c_str(), b.second.c_str(), nullptr};
              if (::mpv_command(mpv, cmd) >= 0) applied++;
            }
          }
          LogNativeVideo("key bindings applied: " + std::to_string(applied));
        },
        [reply]() { reply->Success(); });
    return;
  }
  // Moduo's panel in a right column (lib/moduo/player/mo_mpv_panel.dart): the video moves left
  // (video-margin-ratio-right: a redraw, no swapchain rebuild) and mpv's window is clipped (SetWindowRgn) so Moduo's
  // window shows through. Opening clips first, closing restores the margin first: the frame in between is the video
  // cropped, never a black column. Runs off the platform thread (SetWindowRgn waits for mpv's window thread).
  if (method == "setOwnedPanel") {
    const bool open = ReadBool(*args, "open");
    owned_panel_logical_ = open ? ReadDouble(*args, "width") : 0;
    if (open) {
      owned_panel_float_ = ReadBool(*args, "float", false);
      owned_panel_right_ = ReadDouble(*args, "right");
      owned_panel_top_ = ReadDouble(*args, "top");
      owned_panel_bottom_ = ReadDouble(*args, "bottom");
      owned_panel_height_ = ReadDouble(*args, "height", 0);
      owned_panel_radius_ = ReadDouble(*args, "radius", 0);
    }
    if (!ApplyOwnedPanel(open ? 1 : -1)) {
      result->Error("NO_WINDOW", "no mpv window");
      return;
    }
    result->Success();
    return;
  }
  if (method == "setOwnedBall") {
    ball_x_ = ReadDouble(*args, "ballX");
    ball_y_ = ReadDouble(*args, "ballY");
    ball_radius_ = ReadDouble(*args, "ballRadius");
    circle_enabled_ = ReadBool(*args, "enabled");
    result->Success();
    return;
  }
  if (method == "ownedCollapse" || method == "ownedExpand") {
    const bool collapse = method == "ownedCollapse";
    if (collapse && ::GetTickCount64() - collapse_started_at_ < 500) {
      // Esc: the runner already started it (see the Esc watcher)
      flutter::EncodableMap out;
      out[flutter::EncodableValue("alreadyRunning")] = flutter::EncodableValue(true);
      result->Success(flutter::EncodableValue(out));
      return;
    }
    std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> reply(std::move(result));
    RunCircle(collapse, ReadDouble(*args, "ballX"), ReadDouble(*args, "ballY"), ReadDouble(*args, "ballRadius"),
              ReadDouble(*args, "durationMs"), [reply](bool ok, double capture_ms, double start_ms, bool precaptured) {
                if (!ok) {
                  reply->Error("NO_CIRCLE", "circle transition could not run");
                  return;
                }
                flutter::EncodableMap out;
                out[flutter::EncodableValue("captureMs")] = flutter::EncodableValue(capture_ms);
                out[flutter::EncodableValue("startMs")] = flutter::EncodableValue(start_ms);
                out[flutter::EncodableValue("precaptured")] = flutter::EncodableValue(precaptured);
                reply->Success(flutter::EncodableValue(out));
              });
    return;
  }
  // Title bar over the video (see MpvChildProc): the osc's top bar on or off (off while the right panel is open).
  // While on, the bar's height in pixels (the osc writes it into user-data/moduo/topbar-px) is read every 100 ms on a
  // worker, for the drag.
  if (method == "setOwnedTopBar") {
    const bool on = ReadBool(*args, "on");
    auto* mpv = reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(attached_player_handle_));
    if (mpv != nullptr) {
      const std::string opt = std::string("osc-windowcontrols=") + (on ? "yes" : "no");
      const char* cmd[] = {"change-list", "script-opts", "append", opt.c_str(), nullptr};
      ::mpv_command(mpv, cmd);
      SetMpvProperty(mpv, "user-data/moduo/topbar", on ? "yes" : "no");   // uosc (the default UI)
    }
    g_topbar_on = on;
    g_topbar_host = host_window_;
    if (on && !topbar_watch_running_.exchange(true)) {
      std::thread([this]() {
        for (;;) {   // one thread for the session, reads only while the bar is on
          auto* h = reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(attached_player_handle_));
          if (g_topbar_on.load() && h != nullptr) {
            char* v = ::mpv_get_property_string(h, "user-data/moduo/topbar-px");
            if (v != nullptr) {
              g_topbar_px = std::atoi(v);
              ::mpv_free(v);
            }
          }
          ::Sleep(100);
        }
      }).detach();
    }
    LogNativeVideo(std::string("top bar over the video ") + (on ? "on" : "off"));
    result->Success();
    return;
  }
  // Moduo's playback stats: the force-window=yes watchdog (fired how often since start) and the last attach's time
  if (method == "watchdogStatus") {
    result->Success(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue("hits"), flutter::EncodableValue(g_force_window_watchdog_hits.load())},
        {flutter::EncodableValue("lastForceWindowMs"), flutter::EncodableValue(g_force_window_last_ms.load())},
    }));
    return;
  }
  if (method == "showOwnWindow") {
    mpv_window_suppressed_ = false;
    NewCollapseGeneration();
    ShowMpvOwnWindow();
    result->Success();
    return;
  }
  // Opening a file: keep mpv's window off screen until Moduo has set it up and mpv drew the frame at the resume
  // position (MoNativeVideo.revealWhenReady). Off -> shown, unless something else (collapse) still hides it.
  if (method == "gateOwnWindow") {
    const bool on = ReadBool(*args, "on");
    mpv_window_gated_ = on;
    if (host_window_ != nullptr) HookModuoView(::FindWindowExW(host_window_, nullptr, L"FLUTTERVIEW", nullptr));
    // another file is opening: the circle's frame is the previous file's from now on (an expand grabs a new one)
    if (on && circle_) circle_->ForgetFrame();
    const HWND window = mpv_window_;
    if (on) {
      if (window != nullptr) SetVideoShown(window, host_window_, false);
      LogNativeVideo("gate on: mpv's window waits for Moduo");
    } else {
      // Moduo is in the player layer for this open (args "show"): the window comes back even if it was hidden by a
      // back / collapse before. Opening while collapsed to the ball used to leave it cloaked: Moduo in the player
      // layer, its page on screen.
      if (ReadBool(*args, "show", false)) mpv_window_suppressed_ = false;
      const bool shown = !mpv_window_suppressed_;
      const auto asked = std::chrono::steady_clock::now();
      // diagnostics on (Moduo's playback stats / MODUO_DIAG): mark the steps in mpv's own log, on mpv's clock, next to
      // its pause / playback lines (user-data/moduo/diag)
      mpv_handle* const mark_mpv = ReadBool(*args, "mark")
                                       ? reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(attached_player_handle_))
                                       : nullptr;
      if (shown) ShowMpvOwnWindow();
      if (mark_mpv != nullptr) SetMpvProperty(mark_mpv, "user-data/moduo/diag", "uncloaked");
      const double uncloak_ms =
          std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - asked).count();
      LogNativeVideo("gate off: mpv's window revealed");
      if (shown && window != nullptr) {
        // Moduo starts playback when this replies (MoNativeVideo.revealWhenReady): first let mpv present its paused
        // frame once (paused video doesn't redraw by itself) and DWM compose it, so the still first frame is on screen
        // before the picture moves. At most 50 ms and never on the platform thread - on a still screen DwmFlush
        // waited ~470 ms on the real desktop, and blocked the platform thread meanwhile. The reply says how
        // long each step took (Moduo's diagnostics log, MoPlaybackStats.diag).
        std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> reply(std::move(result));
        const HWND reply_to = EnsureMpvJobWindow();
        std::thread([window, reply_to, reply, asked, uncloak_ms, mark_mpv]() {
          ::RedrawWindow(window, nullptr, nullptr, RDW_INVALIDATE);
          auto flushed = std::make_shared<std::promise<void>>();
          auto done = flushed->get_future();
          std::thread([flushed]() {
            ::DwmFlush();
            ::DwmFlush();
            flushed->set_value();
          }).detach();
          const bool composed = done.wait_for(std::chrono::milliseconds(50)) == std::future_status::ready;
          if (mark_mpv != nullptr) SetMpvProperty(mark_mpv, "user-data/moduo/diag", composed ? "composed" : "not-composed");
          const double total_ms =
              std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - asked).count();
          flutter::EncodableMap timing{
              {flutter::EncodableValue("uncloakMs"), flutter::EncodableValue(uncloak_ms)},
              {flutter::EncodableValue("composedMs"), flutter::EncodableValue(total_ms)},
              {flutter::EncodableValue("composed"), flutter::EncodableValue(composed)},
          };
          auto* callback = new std::function<void()>([reply, timing]() { reply->Success(flutter::EncodableValue(timing)); });
          if (reply_to == nullptr || !::PostMessageW(reply_to, kMpvJobDoneMessage, 0, reinterpret_cast<LPARAM>(callback))) {
            delete callback;   // no way back to the platform thread: Dart falls back on its own (MoNativeVideo._reveal)
          }
        }).detach();
        return;
      }
    }
    result->Success();
    return;
  }

  if (method == "detachPlayer") {
    LogNativeVideo("detachPlayer player=" +
                   std::to_string(attached_player_handle_) + " overlay=" +
                   std::to_string(HwndToInt64(overlay_window_)));
    if (mpv_window_ != nullptr) ::ShowWindowAsync(mpv_window_, SW_HIDE);   // never wait for mpv's thread here
    HideOverlayWindow();
    attached_player_handle_ = 0;
    result->Success();
    return;
  }

  if (method == "setOverlayFrame") {
    UpdateOverlayFrame(*args);
    result->Success();
    return;
  }

  if (method == "getViewDiagnostics") {
    result->Success(flutter::EncodableValue(BuildDiagnostics()));
    return;
  }

  result->NotImplemented();
}

void WindowsNativeVideoPlugin::HandleDesktopWindowMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* args =
      method_call.arguments()
          ? std::get_if<flutter::EncodableMap>(method_call.arguments())
          : nullptr;
  if (!args) {
    result->Error("INVALID_ARGUMENTS", "Arguments are required");
    return;
  }
  HWND window = ResolveFlutterRegularHostWindow();
  if (window == nullptr) {
    result->Error("WINDOW_NOT_FOUND",
                  "No same-engine Flutter secondary window is available");
    return;
  }

  const auto& method = method_call.method_name();
  if (method == "configureWindow") {
    if (ReadBool(*args, "frameless")) {
      MakeDetachedWindowFrameless(window);
    }
    SetDetachedWindowAspectRatio(window, ReadDouble(*args, "aspectRatio"));
    SetDetachedWindowClientSize(window, ReadDouble(*args, "width"),
                                ReadDouble(*args, "height"));
    const bool always_on_top = ReadBool(*args, "alwaysOnTop");
    ::SetWindowPos(window, always_on_top ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0,
                   0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    result->Success(flutter::EncodableValue(always_on_top));
    return;
  }
  if (method == "setAspectRatio") {
    SetDetachedWindowAspectRatio(window, ReadDouble(*args, "aspectRatio"));
    result->Success();
    return;
  }
  if (method == "setAlwaysOnTop") {
    const bool always_on_top = ReadBool(*args, "alwaysOnTop");
    ::SetWindowPos(window, always_on_top ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0,
                   0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    result->Success(flutter::EncodableValue(always_on_top));
    return;
  }
  if (method == "setPictureInPictureMode") {
    const bool enabled = ReadBool(*args, "enabled");
    const std::string placement =
        ReadString(*args, "placement", "topRight");
    SetDetachedWindowPictureInPicture(window, *args);
    LogNativeVideo(
        "picture-in-picture enabled=" + std::to_string(enabled ? 1 : 0) +
        " placement=" + placement +
        " aspect=" + std::to_string(ReadDouble(*args, "aspectRatio")));
    result->Success();
    return;
  }
  if (method == "startDragging") {
    ::ReleaseCapture();
    ::SendMessageW(window, WM_NCLBUTTONDOWN, HTCAPTION, 0);
    result->Success();
    return;
  }
  if (method == "updateDragging" || method == "endDragging") {
    result->Success();
    return;
  }
  result->NotImplemented();
}

HWND WindowsNativeVideoPlugin::EnsureOverlayWindow() {
  if (overlay_window_ != nullptr) {
    return overlay_window_;
  }
  if (host_window_ == nullptr) {
    return nullptr;
  }
  if (!host_transparent_background_enabled_ &&
      !HasTransparentWindowBackgroundOverride()) {
    host_transparent_background_enabled_ =
        ApplyTransparentAccent(host_window_, "HostWindow");
  }

  RegisterOverlayWindowClass();
  // on a thread and message loop of its own, off the busy platform thread (it is never shown)
  overlay_window_ = CreateOverlayOnOwnThread();

  if (overlay_window_ != nullptr) {
    const LONG_PTR ex_style =
        ::GetWindowLongPtrW(overlay_window_, GWL_EXSTYLE);
    const LONG_PTR no_activate_style =
        ex_style | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW;
    if (no_activate_style != ex_style) {
      ::SetWindowLongPtrW(overlay_window_, GWL_EXSTYLE, no_activate_style);
      ::SetWindowPos(overlay_window_, nullptr, 0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                         SWP_NOACTIVATE | SWP_FRAMECHANGED);
    }
    ::ShowWindow(overlay_window_, SW_HIDE);
    LogNativeVideo("EnsureOverlayWindow created overlay=" +
                   std::to_string(HwndToInt64(overlay_window_)) + " host=" +
                   std::to_string(HwndToInt64(host_window_)) + " style=" +
                   std::to_string(static_cast<int64_t>(
                       ::GetWindowLongPtrW(overlay_window_, GWL_STYLE))) +
                   " exStyle=" +
                   std::to_string(static_cast<int64_t>(
                       ::GetWindowLongPtrW(overlay_window_, GWL_EXSTYLE))) +
                   " noActivate=1 hitTestTransparent=1 topLevelPopup=1");
  } else {
    LogNativeVideo("EnsureOverlayWindow failed host=" +
                   std::to_string(HwndToInt64(host_window_)) +
                   " error=" + std::to_string(::GetLastError()));
  }
  return overlay_window_;
}

void WindowsNativeVideoPlugin::HideOverlayWindow(bool reset_generation) {
  if (overlay_window_ == nullptr) {
    return;
  }
  LogNativeVideo("HideOverlayWindow overlay=" +
                 std::to_string(HwndToInt64(overlay_window_)) +
                 " generation=" +
                 OptionalInt64ToString(overlay_frame_generation_) +
                 " resetGeneration=" + std::to_string(reset_generation ? 1 : 0));
  if (reset_generation) {
    overlay_frame_generation_.reset();
    overlay_frame_rect_valid_ = false;
  }
  overlay_visible_ = false;
  if (overlay_window_ != nullptr) {
    ::SetWindowPos(overlay_window_, nullptr, 0, 0, 0, 0,
                   SWP_HIDEWINDOW | SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE |
                       SWP_NOZORDER);
  }
}

void WindowsNativeVideoPlugin::UpdateOverlayFrame(
    const flutter::EncodableMap& args) {
  if (const auto flutter_view_id = ReadInt64(args, "flutterViewId")) {
    UpdateHostWindowForFlutterView(flutter_view_id.value());
  }
  const bool visible = ReadBool(args, "visible", true);
  const auto generation = ReadInt64(args, "generation");
  if (!visible && generation.has_value() &&
      overlay_frame_generation_.has_value() &&
      generation.value() != overlay_frame_generation_.value()) {
    LogNativeVideo("setOverlayFrame ignored stale hide generation=" +
                   OptionalInt64ToString(generation) + " active=" +
                   OptionalInt64ToString(overlay_frame_generation_));
    return;
  }

  const double width = ReadDouble(args, "width");
  const double height = ReadDouble(args, "height");
  if (!visible || width <= 0.0 || height <= 0.0) {
    // the player layer is gone - hide mpv's own window (not on mere deactivation: activating mpv's window
    // deactivates the host)
    // (cloaked by hideOwnWindow: leave it shown underneath so expand only has to uncloak it)
    if (mpv_window_ != nullptr && !mpv_window_suppressed_) ::ShowWindowAsync(mpv_window_, SW_HIDE);
    HideOverlayWindow();
    return;
  }

  const HWND overlay = EnsureOverlayWindow();
  if (overlay == nullptr) {
    LogNativeVideo("setOverlayFrame failed: overlay unavailable");
    return;
  }
  // the player layer is visible again (expand finished) - bring mpv's own window back.
  if (mpv_window_ != nullptr && !::IsWindowVisible(mpv_window_) && !mpv_window_suppressed_) {
    ShowMpvOwnWindow();
  }

  if (!HostWindowCanShowOverlay(host_window_, host_window_active_)) {
    HideOverlayWindow(false);
    return;
  }

  const bool was_visible = overlay_visible_;
  const bool generation_changed =
      generation.has_value() &&
      (!overlay_frame_generation_.has_value() ||
       generation.value() != overlay_frame_generation_.value());
  if (generation.has_value()) {
    overlay_frame_generation_ = generation.value();
  }

  overlay_frame_rect_valid_ = true;

  SyncOverlayWindowToHost(!was_visible || generation_changed);
}

void WindowsNativeVideoPlugin::UpdateHostWindowForFlutterView(
    int64_t flutter_view_id) {
  HWND next_host = main_host_window_;
  HWND next_flutter_view = main_flutter_view_;
  if (flutter_view_id != 0) {
    next_host = ResolveFlutterRegularHostWindow();
    if (next_host == nullptr) {
      return;
    }
    next_flutter_view = ::FindWindowExW(
        next_host, nullptr, kFlutterViewWindowClassName, nullptr);
  }

  const bool next_host_active = ::GetForegroundWindow() == next_host;
  if (host_window_ == next_host) {
    host_window_active_ = next_host_active;
    active_flutter_view_id_ = flutter_view_id;
    return;
  }

  HideOverlayWindow(false);
  host_window_ = next_host;
  flutter_view_ = next_flutter_view;
  active_flutter_view_id_ = flutter_view_id;
  host_window_active_ = next_host_active;
  host_transparent_background_enabled_ = false;
  LogNativeVideo("moved native video host to flutterViewId=" +
                 std::to_string(flutter_view_id) + " host=" +
                 std::to_string(HwndToInt64(host_window_)) + " flutterView=" +
                 std::to_string(HwndToInt64(flutter_view_)));
}

void WindowsNativeVideoPlugin::SyncOverlayWindowToHost(bool force_log) {
  if (overlay_window_ == nullptr || !overlay_frame_rect_valid_) {
    return;
  }

  if (!HostWindowCanShowOverlay(host_window_, host_window_active_)) {
    HideOverlayWindow(false);
    return;
  }

  POINT client_origin = {};
  if (!HostClientOriginOnScreen(host_window_, &client_origin)) {
    LogNativeVideo("syncOverlayFrame failed: ClientToScreen error=" +
                   std::to_string(::GetLastError()));
    return;
  }

  if (mpv_window_ != nullptr && !mpv_window_suppressed_) PlaceMpvOwnWindow(false);
  // Nothing draws into the overlay window (mpv draws into its own): it is never shown. It used to come up after the
  // first collapse (the host is foreground then) and stay over the whole client area (real desktop), and on the
  // first open of a session, before mpv's window existed.
  if (overlay_visible_ || ::IsWindowVisible(overlay_window_)) HideOverlayWindow(false);
}

flutter::EncodableMap WindowsNativeVideoPlugin::BuildHandles() const {
  flutter::EncodableMap result;
  result[flutter::EncodableValue("viewId")] =
      flutter::EncodableValue(kWindowHostedVideoSurfaceId);
  result[flutter::EncodableValue("surfaceReady")] =
      flutter::EncodableValue(true);
  result[flutter::EncodableValue("viewHandle")] =
      flutter::EncodableValue(static_cast<int64_t>(
          reinterpret_cast<intptr_t>(overlay_window_)));
  result[flutter::EncodableValue("inputHandle")] =
      flutter::EncodableValue(static_cast<int64_t>(0));
  result[flutter::EncodableValue("windowHandle")] =
      flutter::EncodableValue(
          static_cast<int64_t>(reinterpret_cast<intptr_t>(host_window_)));
  return result;
}

flutter::EncodableMap WindowsNativeVideoPlugin::BuildDiagnostics() const {
  flutter::EncodableMap result = BuildHandles();
  result[flutter::EncodableValue("flutterViewHandle")] =
      flutter::EncodableValue(
          static_cast<int64_t>(reinterpret_cast<intptr_t>(flutter_view_)));
  result[flutter::EncodableValue("hostWindow")] =
      flutter::EncodableValue(BuildWindowDiagnostics(host_window_));
  result[flutter::EncodableValue("flutterViewWindow")] =
      flutter::EncodableValue(BuildWindowDiagnostics(flutter_view_));
  result[flutter::EncodableValue("overlayWindow")] =
      flutter::EncodableValue(BuildWindowDiagnostics(overlay_window_));
  result[flutter::EncodableValue("hitTest")] =
      flutter::EncodableValue(
          BuildHitTestDiagnostics(host_window_, overlay_window_));
  result[flutter::EncodableValue("foregroundWindowHandle")] =
      flutter::EncodableValue(HwndToInt64(::GetForegroundWindow()));
  result[flutter::EncodableValue("activeWindowHandle")] =
      flutter::EncodableValue(HwndToInt64(::GetActiveWindow()));
  result[flutter::EncodableValue("focusWindowHandle")] =
      flutter::EncodableValue(HwndToInt64(::GetFocus()));
  result[flutter::EncodableValue("captureWindowHandle")] =
      flutter::EncodableValue(HwndToInt64(::GetCapture()));
  result[flutter::EncodableValue("attachedPlayerHandle")] =
      flutter::EncodableValue(attached_player_handle_);
  result[flutter::EncodableValue("visible")] =
      flutter::EncodableValue(overlay_visible_);
  result[flutter::EncodableValue("overlayFrameGeneration")] =
      flutter::EncodableValue(overlay_frame_generation_.value_or(0));
  const LONG_PTR flutter_view_style =
      flutter_view_ != nullptr
          ? ::GetWindowLongPtrW(flutter_view_, GWL_EXSTYLE)
          : 0;
  result[flutter::EncodableValue("flutterViewLayered")] =
      flutter::EncodableValue((flutter_view_style & WS_EX_LAYERED) != 0);
  result[flutter::EncodableValue("hostTransparentBackground")] =
      flutter::EncodableValue(host_transparent_background_enabled_);
  result[flutter::EncodableValue("flutterViewTransparentBackground")] =
      flutter::EncodableValue(false);
  result[flutter::EncodableValue("flutterViewColorKey")] =
      flutter::EncodableValue(false);
  result[flutter::EncodableValue("transparentHostMode")] =
      flutter::EncodableValue(host_transparent_background_enabled_
                                  ? "host-accent-transparent-background"
                                  : "disabled");

  RECT rect = {};
  if (overlay_window_ != nullptr) {
    ::GetWindowRect(overlay_window_, &rect);
  }
  flutter::EncodableMap frame;
  frame[flutter::EncodableValue("left")] =
      flutter::EncodableValue(static_cast<int32_t>(rect.left));
  frame[flutter::EncodableValue("top")] =
      flutter::EncodableValue(static_cast<int32_t>(rect.top));
  frame[flutter::EncodableValue("right")] =
      flutter::EncodableValue(static_cast<int32_t>(rect.right));
  frame[flutter::EncodableValue("bottom")] =
      flutter::EncodableValue(static_cast<int32_t>(rect.bottom));
  result[flutter::EncodableValue("windowRect")] =
      flutter::EncodableValue(frame);
  return result;
}

std::string WindowsNativeVideoPlugin::BuildDiagnosticsSummary() const {
  const LONG_PTR overlay_ex_style =
      overlay_window_ != nullptr
          ? ::GetWindowLongPtrW(overlay_window_, GWL_EXSTYLE)
          : 0;
  return "host=" + std::to_string(HwndToInt64(host_window_)) +
         " flutterView=" + std::to_string(HwndToInt64(flutter_view_)) +
         " overlay=" + std::to_string(HwndToInt64(overlay_window_)) +
         " overlayExStyle=" +
         std::to_string(static_cast<int64_t>(overlay_ex_style)) +
         " overlayInputTransparent=" +
         std::to_string((overlay_ex_style & WS_EX_TRANSPARENT) != 0 ? 1 : 0) +
         " hostTransparentBackground=" +
         std::to_string(host_transparent_background_enabled_ ? 1 : 0) +
         " flutterViewTransparentBackground=" +
         std::to_string(0) +
         " transparentHostMode=" +
         (host_transparent_background_enabled_
              ? "host-accent-transparent-background"
              : "disabled") +
         " attachedPlayer=" + std::to_string(attached_player_handle_) +
         " visible=" + std::to_string(overlay_visible_ ? 1 : 0) +
         " generation=" + OptionalInt64ToString(overlay_frame_generation_);
}

HWND WindowsNativeVideoPlugin::CreateOverlayOnOwnThread() {
  HANDLE ready = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  HWND created = nullptr;
  overlay_thread_ = std::thread([&created, ready, this]() {
    HWND window = ::CreateWindowExW(
        WS_EX_NOACTIVATE | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW,
        kOverlayWindowClassName, L"NipaPlay Native Video",
        WS_POPUP | WS_CLIPCHILDREN | WS_CLIPSIBLINGS, 0, 0, 1, 1, nullptr,
        nullptr, ::GetModuleHandle(nullptr), nullptr);
    overlay_thread_id_ = ::GetCurrentThreadId();
    created = window;
    ::SetEvent(ready);
    MSG msg;
    while (::GetMessageW(&msg, nullptr, 0, 0) > 0) {
      if (msg.hwnd == nullptr && msg.message == kOverlayThreadQuit) {
        if (window != nullptr) ::DestroyWindow(window);
        break;
      }
      ::TranslateMessage(&msg);
      ::DispatchMessageW(&msg);
    }
  });
  ::WaitForSingleObject(ready, 5000);
  ::CloseHandle(ready);
  LogNativeVideo("overlay window on its own thread id=" + std::to_string(overlay_thread_id_));
  return created;
}

// mpv's shader cache (gpu-shader-cache-dir). Unset, libmpv caches nothing ("cache path: '' -> '-'" in its log) and
// libplacebo compiles every shader again in each session, also in the first seconds of playback. Per profile:
// %LOCALAPPDATA%\moduo\Moduo[-profile]\mpv-cache. Empty when the folder can't be made (mpv then keeps not caching).
static std::string MpvCacheDir() {
  wchar_t local[MAX_PATH] = {};
  if (::GetEnvironmentVariableW(L"LOCALAPPDATA", local, MAX_PATH) == 0) return "";
  wchar_t profile[64] = {};
  const DWORD n = ::GetEnvironmentVariableW(L"MODUO_PROFILE", profile, 64);
  std::wstring dir = std::wstring(local) + L"\\moduo\\Moduo";
  if (n > 0 && n < 64) dir += std::wstring(L"-") + profile;
  dir += L"\\mpv-cache";
  const int made = ::SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr);
  if (made != ERROR_SUCCESS && made != ERROR_ALREADY_EXISTS && made != ERROR_FILE_EXISTS) return "";
  const int length = ::WideCharToMultiByte(CP_UTF8, 0, dir.c_str(), -1, nullptr, 0, nullptr, nullptr);
  if (length <= 1) return "";
  std::string utf8(static_cast<size_t>(length), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, dir.c_str(), -1, utf8.data(), length, nullptr, nullptr);
  utf8.resize(static_cast<size_t>(length - 1));
  return utf8;
}

// Moduo's copy of mpv's osc.lua (windows/mpv-scripts/osc.lua, installed to <exe dir>\mpv-scripts): loaded as the
// script "osc". False when the file is not there or mpv refuses it (then the built-in osc is used).
static bool LoadModuoOsc(mpv_handle* mpv) {
  char* running = ::mpv_get_property_string(mpv, "user-data/osc/visibility");
  if (running != nullptr) {   // an osc already runs in this mpv (attached before)
    ::mpv_free(running);
    return true;
  }
  wchar_t exe[MAX_PATH] = {};
  const DWORD n = ::GetModuleFileNameW(nullptr, exe, MAX_PATH);
  if (n == 0 || n >= MAX_PATH) return false;
  std::wstring path(exe, n);
  path = path.substr(0, path.find_last_of(L"\\/") + 1) + L"mpv-scripts\\osc.lua";
  if (::GetFileAttributesW(path.c_str()) == INVALID_FILE_ATTRIBUTES) {
    LogNativeVideo("Moduo's osc.lua not found: using the built-in osc");
    return false;
  }
  const int len = ::WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, nullptr, 0, nullptr, nullptr);
  std::string utf8(len > 0 ? len - 1 : 0, '\0');
  if (len > 0) ::WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, utf8.data(), len, nullptr, nullptr);
  const char* cmd[] = {"load-script", utf8.c_str(), nullptr};
  const int rc = ::mpv_command(mpv, cmd);
  LogNativeVideo("Moduo's osc.lua " + std::string(rc >= 0 ? "loaded" : "refused (" + std::to_string(rc) + ")"));
  return rc >= 0;
}

// uosc as the playback UI (the default; MODUO_PLAYER_UI=osc goes back to mpv-scripts\osc.lua until the new
// UI has settled): <exe>\uosc\ holds uosc's scripts and fonts
// (windows/uosc, see 来源.md) and moduo.conf, Moduo's options for it (each line key=value becomes script-opts
// uosc-key=value). Loaded once per mpv (user-data/moduo/ui marks it).
static bool UseUosc() {
  wchar_t v[16] = {};
  const DWORD n = ::GetEnvironmentVariableW(L"MODUO_PLAYER_UI", v, 16);
  return !(n > 0 && n < 16 && std::wstring(v) == L"osc");
}

static std::string Utf8(const std::wstring& w) {
  const int len = ::WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, nullptr, 0, nullptr, nullptr);
  std::string out(len > 0 ? len - 1 : 0, '\0');
  if (len > 0) ::WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, out.data(), len, nullptr, nullptr);
  return out;
}

static bool TestProfile();

// %TEMP%\moduo-thumb\：每个摩多进程一个子目录（名字是进程号），放悬停缩略图的原始帧文件。目录不在这里建：moduo-thumb
// 起来时自己建；摩多退出时 ModuoCleanThumbTemp 和还开着的 moduo-thumb 连同空了的 moduo-thumb 目录一起删，没悬停过就
// 什么都不留。启动时把已经不在的摩多留下的子目录清掉（摩多被结束、崩溃时 moduo-thumb 会自己删；它已经被 mpv 结束了、
// 或者两个一起被结束时，比如注销，这里兜底）。
static std::wstring ThumbTempDir() {
  wchar_t tmp[MAX_PATH] = {};
  const DWORD n = ::GetTempPathW(MAX_PATH, tmp);
  if (n == 0 || n >= MAX_PATH) return L"";
  const std::wstring root = std::wstring(tmp, n) + L"moduo-thumb\\";
  WIN32_FIND_DATAW fd{};
  const HANDLE find = ::FindFirstFileW((root + L"*").c_str(), &fd);
  if (find != INVALID_HANDLE_VALUE) {
    do {
      const std::wstring name = fd.cFileName;
      if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) || name.empty() ||
          name.find_first_not_of(L"0123456789") != std::wstring::npos) {
        continue;
      }
      const DWORD pid = static_cast<DWORD>(std::wcstoul(name.c_str(), nullptr, 10));
      bool alive = false;
      if (const HANDLE h = ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid)) {
        wchar_t image[MAX_PATH] = {};
        DWORD len = MAX_PATH;
        DWORD code = 0;
        alive = ::GetExitCodeProcess(h, &code) && code == STILL_ACTIVE &&
                ::QueryFullProcessImageNameW(h, 0, image, &len) && len >= 9 &&
                ::_wcsicmp(image + len - 9, L"Moduo.exe") == 0;
        ::CloseHandle(h);
      }
      if (alive) continue;
      const std::wstring dir = root + name + L"\\";
      WIN32_FIND_DATAW f{};
      const HANDLE inner = ::FindFirstFileW((dir + L"*").c_str(), &f);
      if (inner != INVALID_HANDLE_VALUE) {
        do {
          if (!(f.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) ::DeleteFileW((dir + f.cFileName).c_str());
        } while (::FindNextFileW(inner, &f));
        ::FindClose(inner);
      }
      ::RemoveDirectoryW(dir.c_str());
    } while (::FindNextFileW(find, &fd));
    ::FindClose(find);
    ::RemoveDirectoryW(root.c_str());   // 清完空了就删（还有活着的摩多的目录时删不掉）
  }
  return root + std::to_wstring(::GetCurrentProcessId()) + L"\\";
}

static std::wstring g_thumb_dir;   // LoadThumbfast 定的本进程的子目录

// 退出前删本进程的子目录（连里面的文件）和空了的 moduo-thumb 目录。moduo-thumb 还开着时它正在写的文件删不掉，
// 留给它：它看到摩多退出了会自己删。
void ModuoCleanThumbTemp() {
  if (g_thumb_dir.empty()) return;
  WIN32_FIND_DATAW f{};
  const HANDLE find = ::FindFirstFileW((g_thumb_dir + L"*").c_str(), &f);
  if (find == INVALID_HANDLE_VALUE) return;   // 没悬停过，或者 moduo-thumb 已经删了
  do {
    if (!(f.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) ::DeleteFileW((g_thumb_dir + f.cFileName).c_str());
  } while (::FindNextFileW(find, &f));
  ::FindClose(find);
  // 刚删的文件在杀毒、索引还开着时「待删除」一小会儿，目录看着不空：多试几次（最多约 0.1 秒，退出时不多等）
  bool gone = false;
  for (int i = 0; i < 5 && !(gone = ::RemoveDirectoryW(g_thumb_dir.c_str()) != 0); i++) {
    if (::GetLastError() != ERROR_DIR_NOT_EMPTY) break;
    ::Sleep(20);
  }
  if (!gone) return;
  const std::wstring root = g_thumb_dir.substr(0, g_thumb_dir.find_last_of(L'\\', g_thumb_dir.size() - 2) + 1);
  ::RemoveDirectoryW(root.c_str());   // 别的摩多还有目录时删不掉
}

// 进度条悬停缩略图：uosc 向 thumbfast（<exe>\uosc\scripts\thumbfast.lua，来源见 windows/uosc/来源.md）要图；thumbfast
// 把 <exe>\moduo-thumb.exe 当 mpv 起（不另带 mpv.exe）。管道名、原始帧文件都带摩多的前缀（\\.\pipe\moduo-thumb<进程号>、
// %TEMP%\moduo-thumb\<进程号>\thumb<进程号>）。少了其中一个就不加载，uosc 照旧只出时间标签。
// 测试配置下 MODUO_TEST_THUMB_SCRIPT 可以换成测试用的脚本（接口和 thumbfast 一样）。
static void LoadThumbfast(mpv_handle* mpv, const std::wstring& exe_dir) {
  std::wstring script = exe_dir + L"uosc\\scripts\\thumbfast.lua";
  wchar_t test_script[MAX_PATH] = {};
  const DWORD tn = ::GetEnvironmentVariableW(L"MODUO_TEST_THUMB_SCRIPT", test_script, MAX_PATH);
  if (tn > 0 && tn < MAX_PATH && TestProfile()) script = test_script;
  const std::wstring player = exe_dir + L"moduo-thumb.exe";
  if (::GetFileAttributesW(script.c_str()) == INVALID_FILE_ATTRIBUTES ||
      ::GetFileAttributesW(player.c_str()) == INVALID_FILE_ATTRIBUTES) {
    LogNativeVideo("seekbar thumbnails off: thumbfast.lua or moduo-thumb.exe missing");
    return;
  }
  const std::wstring tmp = ThumbTempDir();
  if (tmp.empty()) return;
  g_thumb_dir = tmp;
  for (const std::string& opt : {"thumbfast-mpv_path=" + Utf8(player), std::string("thumbfast-socket=moduo-thumb"),
                                 "thumbfast-thumbnail=" + Utf8(tmp + L"thumb"), std::string("thumbfast-network=no"),
                                 std::string("thumbfast-hwdec=no"), std::string("thumbfast-max_width=256"),
                                 std::string("thumbfast-max_height=144")}) {
    const char* cmd[] = {"change-list", "script-opts", "append", opt.c_str(), nullptr};
    ::mpv_command(mpv, cmd);
  }
  const std::string path = Utf8(script);
  const char* cmd[] = {"load-script", path.c_str(), nullptr};
  const int rc = ::mpv_command(mpv, cmd);
  LogNativeVideo("thumbfast " + std::string(rc >= 0 ? "loaded" : "refused (" + std::to_string(rc) + ")") +
                 (script == exe_dir + L"uosc\\scripts\\thumbfast.lua" ? "" : " (test script)"));
}

static bool LoadUosc(mpv_handle* mpv) {
  char* loaded = ::mpv_get_property_string(mpv, "user-data/moduo/ui");
  if (loaded != nullptr) {
    ::mpv_free(loaded);
    return true;
  }
  wchar_t exe[MAX_PATH] = {};
  const DWORD n = ::GetModuleFileNameW(nullptr, exe, MAX_PATH);
  if (n == 0 || n >= MAX_PATH) return false;
  std::wstring dir(exe, n);
  dir = dir.substr(0, dir.find_last_of(L"\\/") + 1) + L"uosc\\";
  if (::GetFileAttributesW((dir + L"scripts\\uosc\\main.lua").c_str()) == INVALID_FILE_ATTRIBUTES) {
    LogNativeVideo("uosc not found: using Moduo's osc.lua");
    return false;
  }
  SetMpvProperty(mpv, "osc", "no");
  SetMpvProperty(mpv, "osd-bar", "no");
  SetMpvProperty(mpv, "osd-fonts-dir", Utf8(dir + L"fonts"));
  SetMpvProperty(mpv, "osd-font", "Microsoft YaHei UI");   // the design's UI font for Chinese (font.ui)
  int opts = 0;
  if (FILE* f = _wfsopen((dir + L"moduo.conf").c_str(), L"rb", _SH_DENYNO)) {
    char line[4096];
    while (std::fgets(line, sizeof(line), f) != nullptr) {
      std::string s(line);
      while (!s.empty() && (s.back() == '\n' || s.back() == '\r')) s.pop_back();
      if (s.size() >= 3 && static_cast<unsigned char>(s[0]) == 0xEF) s = s.substr(3);   // BOM
      if (s.empty() || s[0] == '#' || s.find('=') == std::string::npos) continue;
      const std::string opt = "uosc-" + s;
      const char* cmd[] = {"change-list", "script-opts", "append", opt.c_str(), nullptr};
      if (::mpv_command(mpv, cmd) >= 0) opts++;
    }
    std::fclose(f);
  }
  const std::string script = Utf8(dir + L"scripts\\uosc");
  const char* cmd[] = {"load-script", script.c_str(), nullptr};
  const int rc = ::mpv_command(mpv, cmd);
  SetMpvProperty(mpv, "user-data/moduo/ui", "uosc");
  LogNativeVideo("uosc " + std::string(rc >= 0 ? "loaded" : "refused (" + std::to_string(rc) + ")") + ", " +
                 std::to_string(opts) + " options from moduo.conf");
  if (rc >= 0) LoadThumbfast(mpv, dir.substr(0, dir.size() - 5));   // dir 以 uosc\ 结尾，去掉它就是 exe 所在目录
  // the danmaku button (a managed button: its command has a colon); Moduo would set it from its danmaku state
  const char* button[] = {"script-message-to", "uosc", "set-button", "moduo_danmaku",
                          "{\"icon\":\"chat_bubble_outline\",\"active\":true,\"tooltip\":\"弹幕\","
                          "\"command\":\"set user-data/moduo/cmd hk:toggle_danmaku\"}",
                          nullptr};
  ::mpv_command(mpv, button);
  // test hook: screenshots of what uosc draws (mpv's own window screenshot, with the OSD) into MODUO_UOSC_SHOT:
  // everything forced visible, then the same with a menu open
  wchar_t shot_dir[MAX_PATH] = {};
  if (::GetEnvironmentVariableW(L"MODUO_UOSC_SHOT", shot_dir, MAX_PATH) > 0) {
    const std::string dir8 = Utf8(shot_dir);
    std::thread([mpv, dir8]() {
      ::Sleep(5000);
      const char* vis[] = {"script-message-to", "uosc", "set-min-visibility", "1", "timeline,controls,top_bar,volume,moduo_seekbar", nullptr};
      ::mpv_command(mpv, vis);
      ::Sleep(1200);
      const std::string a = dir8 + "/uosc-controls.png";
      const char* s1[] = {"screenshot-to-file", a.c_str(), "window", nullptr};
      ::mpv_command(mpv, s1);
      // Moduo's menus (ModuoMenu, the first style): the speed menu as the speed key opens it, then the subtitle menu
      const char* menu[] = {"script-message-to", "uosc", "moduo-menu",
                            "{\"type\":\"moduo-speed\",\"items\":["
                            "{\"title\":\"0.5×\",\"value\":\"ignore\"},{\"title\":\"0.75×\",\"value\":\"ignore\"},"
                            "{\"title\":\"1.0×\",\"hint\":\"正常\",\"value\":\"ignore\",\"active\":true},"
                            "{\"title\":\"1.25×\",\"value\":\"ignore\"},{\"title\":\"1.5×\",\"value\":\"ignore\"},"
                            "{\"title\":\"2.0×\",\"value\":\"ignore\"},{\"title\":\"2.5×\",\"value\":\"ignore\"},"
                            "{\"title\":\"3.0×\",\"value\":\"ignore\"}]}",
                            nullptr};
      ::mpv_command(mpv, menu);
      ::Sleep(1200);
      const std::string b = dir8 + "/uosc-menu.png";
      const char* s2[] = {"screenshot-to-file", b.c_str(), "window", nullptr};
      ::mpv_command(mpv, s2);
      const char* menu_subs[] = {"script-message-to", "uosc", "moduo-menu",
                                 "{\"type\":\"moduo-subtitles\",\"items\":["
                                 "{\"title\":\"显示字幕\",\"toggle\":true,\"separator\":true,\"value\":\"ignore\"},"
                                 "{\"title\":\"简体中文\",\"sub\":\"内封 · ASS\",\"active\":true,\"value\":\"ignore\"},"
                                 "{\"title\":\"日本語\",\"sub\":\"内封 · ASS\",\"value\":\"ignore\"},"
                                 "{\"title\":\"字幕.sc.ass\",\"sub\":\"外挂\",\"separator\":true,\"value\":\"ignore\"},"
                                 "{\"title\":\"载入外挂字幕\",\"icon\":\"folder_open\",\"value\":\"ignore\"},"
                                 "{\"title\":\"更多设置\",\"hint\":\"延迟、样式\",\"icon\":\"tune\",\"value\":\"ignore\"}]}",
                                 nullptr};
      ::mpv_command(mpv, menu_subs);
      ::Sleep(1200);
      const std::string b2 = dir8 + "/uosc-menu-subs.png";
      const char* s2b[] = {"screenshot-to-file", b2.c_str(), "window", nullptr};
      ::mpv_command(mpv, s2b);
      const char* menu_ctx[] = {"script-message-to", "uosc", "moduo-menu",
                                "{\"type\":\"moduo-context\",\"items\":["
                                "{\"title\":\"暂停\",\"icon\":\"pause\",\"hint\":\"空格\",\"value\":\"ignore\"},"
                                "{\"title\":\"上一集\",\"icon\":\"skip_previous\",\"hint\":\"PageUp\",\"disabled\":true,\"value\":\"ignore\"},"
                                "{\"title\":\"下一集\",\"icon\":\"skip_next\",\"hint\":\"PageDown\",\"separator\":true,\"value\":\"ignore\"},"
                                "{\"title\":\"字幕\",\"icon\":\"subtitles\",\"hint\":\"简体中文\",\"submenu\":true,\"value\":\"ignore\"},"
                                "{\"title\":\"倍速\",\"icon\":\"speed\",\"hint\":\"1.0×\",\"submenu\":true,\"separator\":true,\"value\":\"ignore\"},"
                                "{\"title\":\"窗口置顶\",\"icon\":\"push_pin\",\"active\":true,\"hint\":\"T\",\"value\":\"ignore\"},"
                                "{\"title\":\"关闭视频\",\"icon\":\"close\",\"value\":\"ignore\"}]}",
                                nullptr};
      ::mpv_command(mpv, menu_ctx);
      ::Sleep(1200);
      const std::string b3 = dir8 + "/uosc-menu-context.png";
      const char* s2c[] = {"screenshot-to-file", b3.c_str(), "window", nullptr};
      ::mpv_command(mpv, s2c);
      const char* close_menu[] = {"script-message-to", "uosc", "moduo-menu-close", nullptr};
      ::mpv_command(mpv, close_menu);
      SetMpvProperty(mpv, "user-data/moduo/reserve-right", "0.29");   // as the right panel does (layout only)
      ::Sleep(1200);
      const std::string c = dir8 + "/uosc-reserve.png";
      const char* s3[] = {"screenshot-to-file", c.c_str(), "window", nullptr};
      ::mpv_command(mpv, s3);
      SetMpvProperty(mpv, "user-data/moduo/reserve-right", "0");
      // the OSD and the floats as Moduo sends them (sample data)
      const char* osd[] = {"script-message-to", "uosc", "moduo-osd",
                           "{\"icon\":\"volume_up\",\"text\":\"65%\",\"volume\":0.65}", nullptr};
      ::mpv_command(mpv, osd);
      const char* floats[] = {"script-message-to", "uosc", "moduo-floats",
                              "{\"skip\":{\"text\":\"跳过片头\",\"key\":\"S\"},"
                              "\"next\":{\"title\":\"下一集 · 8 秒后播放\",\"name\":\"第 2 集 测试\",\"progress\":0.6}}",
                              nullptr};
      ::mpv_command(mpv, floats);
      const char* toast[] = {"script-message-to", "uosc", "moduo-toast",
                             "{\"text\":\"截图已保存\",\"action\":\"打开\",\"command\":\"open-shot\"}", nullptr};
      ::mpv_command(mpv, toast);
      ::Sleep(800);
      const std::string d = dir8 + "/uosc-floats.png";
      const char* s4[] = {"screenshot-to-file", d.c_str(), "window", nullptr};
      ::mpv_command(mpv, s4);
      // the same floats with the panel open (floating panel: they keep left of it)
      SetMpvProperty(mpv, "user-data/moduo/reserve-right", "0.404");
      ::Sleep(800);
      const std::string e = dir8 + "/uosc-floats-panel.png";
      const char* s5[] = {"screenshot-to-file", e.c_str(), "window", nullptr};
      ::mpv_command(mpv, s5);
      SetMpvProperty(mpv, "user-data/moduo/reserve-right", "0");
      const char* no_floats[] = {"script-message-to", "uosc", "moduo-floats", "{}", nullptr};
      ::mpv_command(mpv, no_floats);
      LogNativeVideo("uosc shots written");
    }).detach();
  }
  // test hook: a menu with Moduo's data, opened from outside 4 s later; picking an item runs its command
  wchar_t test[4] = {};
  if (::GetEnvironmentVariableW(L"MODUO_UOSC_MENU_TEST", test, 4) > 0 && test[0] == L'1') {
    std::thread([mpv]() {
      ::Sleep(4000);
      const char* menu[] = {"script-message-to", "uosc", "moduo-menu",
                            "{\"type\":\"moduo-test\",\"items\":["
                            "{\"title\":\"0.5×\",\"value\":\"set user-data/moduo/cmd menu-test-05\"},"
                            "{\"title\":\"1.0×\",\"value\":\"set user-data/moduo/cmd menu-test-10\",\"active\":true},"
                            "{\"title\":\"1.5×\",\"value\":\"set user-data/moduo/cmd menu-test-15\"}]}",
                            nullptr};
      const int r = ::mpv_command(mpv, menu);
      LogNativeVideo("uosc menu test: moduo-menu sent (" + std::to_string(r) + ")");
    }).detach();
  }
  return rc >= 0;
}

void WindowsNativeVideoPlugin::AttachMpvOwnWindow(int64_t player_handle) {
  auto* mpv = reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(player_handle));
  if (mpv == nullptr) return;
  NewCollapseGeneration();   // the last file's collapse frame is not this one's
  file_gen_.fetch_add(1);
  // where it will stay: creating it elsewhere and moving it later resized its swapchain right after playback started,
  // and the picture stalled (real desktop)
  const RECT own = MpvOwnRect();
  const std::string geometry = std::to_string(own.right - own.left) + "x" + std::to_string(own.bottom - own.top) +
                               "+" + std::to_string(own.left) + "+" + std::to_string(own.top);
  // wid >= 0 means "embedded" to mpv (0 = no parent): -1 (the default) is its own top-level window
  SetMpvProperty(mpv, "wid", "-1");
  SetMpvProperty(mpv, "border", "no");
  SetMpvProperty(mpv, "title-bar", "no");
  // mpv's drag goes to Moduo's window or nowhere (MpvChildProc)
  SetMpvProperty(mpv, "window-dragging", "yes");
  // a drag starts after the cursor moves more than 4 px with the button held; less is a click
  SetMpvProperty(mpv, "input-dragging-deadzone", "4");
  // a single click pauses once the double-click time has passed (uosc): the system's double-click
  // time, so a double click is told apart the same way as everywhere else on Windows
  SetMpvProperty(mpv, "input-doubleclick-time", std::to_string(::GetDoubleClickTime()));
  SetMpvProperty(mpv, "keepaspect-window", "no");
  SetMpvProperty(mpv, "auto-window-resize", "no");
  SetMpvProperty(mpv, "hidpi-window-scale", "no");
  SetMpvProperty(mpv, "geometry", geometry);
  SetMpvProperty(mpv, "input-default-bindings", "yes");
  SetMpvProperty(mpv, "input-vo-keyboard", "yes");
  // mpv's on-screen controller: Moduo's own copy of osc.lua when it is there (windows/mpv-scripts, installed next to
  // Moduo.exe; its bottom bar can leave room for the panel column), else libmpv's built-in one. The built-in osc is
  // off until here (media_kit sets osc=no), so ours gets the client name "osc" (HideOscForGrab sends to it). Moduo
  // checks a moment later that it runs and turns the built-in one on if not (MoNativeVideo).
  if (!(UseUosc() && LoadUosc(mpv)) && !LoadModuoOsc(mpv)) SetMpvProperty(mpv, "osc", "yes");
  {
    // no OSC window buttons: Moduo's title bar has them (mpv's close would quit the core)
    const char* cmd[] = {"change-list", "script-opts", "append", "osc-windowcontrols=no", nullptr};
    ::mpv_command(mpv, cmd);
  }
  {
    // The osc's audio and subtitle buttons open Moduo's own menus in the right column (MoMpvPanel) instead of mpv's
    // English selection lists (select.lua); the wheel on them cycles through Moduo's handlers (Chinese OSD). The
    // chapter shown on the seek bar's hover in Chinese. All through the osc's own options, osc.lua stays as it is.
    // The rest of mpv's right-click lists stays English for now.
    static const char* const osc_opts[] = {
        "osc-audio_track_mbtn_left_command=set user-data/moduo/cmd panel-audio",
        "osc-audio_track_mbtn_mid_command=set user-data/moduo/cmd panel-audio",
        "osc-audio_track_mbtn_right_command=set user-data/moduo/cmd panel-audio",
        "osc-audio_track_wheel_down_command=set user-data/moduo/cmd hk:cycle_audio_track",
        "osc-audio_track_wheel_up_command=set user-data/moduo/cmd hk:cycle_audio_track",
        "osc-sub_track_mbtn_left_command=set user-data/moduo/cmd panel-subtitles",
        "osc-sub_track_mbtn_mid_command=set user-data/moduo/cmd panel-subtitles",
        "osc-sub_track_mbtn_right_command=set user-data/moduo/cmd panel-subtitles",
        "osc-sub_track_wheel_down_command=set user-data/moduo/cmd hk:cycle_subtitle_track",
        "osc-sub_track_wheel_up_command=set user-data/moduo/cmd hk:cycle_subtitle_track",
        "osc-chapter_fmt=\xe7\xab\xa0\xe8\x8a\x82\xef\xbc\x9a%s",   // 章节：%s
        // The other buttons that ran mpv's built-ins (English OSD and selection lists, or going around Moduo):
        // the menu button opens Moduo's playback panel; volume and fullscreen go through Moduo; chapters change
        // without mpv's English message; the title, the loop clicks and the list clicks do nothing.
        "osc-menu_mbtn_left_command=set user-data/moduo/cmd panel-settings",
        "osc-volume_mbtn_left_command=set user-data/moduo/cmd hk:toggle_mute",
        "osc-volume_mbtn_right_command=ignore",
        "osc-volume_wheel_down_command=set user-data/moduo/cmd hk:volume_down",
        "osc-volume_wheel_up_command=set user-data/moduo/cmd hk:volume_up",
        "osc-fullscreen_mbtn_left_command=set user-data/moduo/cmd fullscreen",
        "osc-fullscreen_mbtn_right_command=ignore",
        "osc-chapter_prev_mbtn_left_command=no-osd add chapter -1",
        "osc-chapter_prev_mbtn_mid_command=ignore",
        "osc-chapter_prev_mbtn_right_command=ignore",
        "osc-chapter_next_mbtn_left_command=no-osd add chapter 1",
        "osc-chapter_next_mbtn_mid_command=ignore",
        "osc-chapter_next_mbtn_right_command=ignore",
        "osc-playlist_prev_mbtn_left_command=set user-data/moduo/cmd prev",
        "osc-playlist_prev_mbtn_mid_command=ignore",
        "osc-playlist_prev_mbtn_right_command=ignore",
        "osc-playlist_next_mbtn_left_command=set user-data/moduo/cmd next",
        "osc-playlist_next_mbtn_mid_command=ignore",
        "osc-playlist_next_mbtn_right_command=ignore",
        "osc-title_mbtn_left_command=ignore",
        "osc-title_mbtn_mid_command=ignore",
        "osc-title_mbtn_right_command=ignore",
        "osc-play_pause_mbtn_mid_command=ignore",
        "osc-play_pause_mbtn_right_command=ignore",
        // between two files mpv's logo and "Drop files or URLs to play here." stayed on the idle window
        "osc-idlescreen=no",
        // the osc's top bar as Moduo's title bar (setOwnedTopBar turns it on): every button goes through Moduo; it
        // shows and hides with the bottom bar
        "osc-close_mbtn_left_command=set user-data/moduo/cmd close",
        "osc-close_mbtn_right_command=ignore",
        "osc-minimize_mbtn_left_command=set user-data/moduo/cmd minimize",
        "osc-minimize_mbtn_right_command=ignore",
        "osc-maximize_mbtn_left_command=set user-data/moduo/cmd maximize",
        "osc-maximize_mbtn_right_command=ignore",
        "osc-wcback_mbtn_left_command=set user-data/moduo/cmd back",
        "osc-wcpanel_mbtn_left_command=set user-data/moduo/cmd panel-settings",
        "osc-wcpin_mbtn_left_command=set user-data/moduo/cmd hk:toggle_always_on_top",
        "osc-windowcontrols_alignment=right",
        "osc-windowcontrols_independent=no",
    };
    for (const char* opt : osc_opts) {
      const char* cmd[] = {"change-list", "script-opts", "append", opt, nullptr};
      ::mpv_command(mpv, cmd);
    }
  }
  // seeks as in mpv.exe: arrow keys jump to keyframes, absolute seeks (resume, progress bar) stay exact
  // (media_kit sets hr-seek=yes and hr-seek-framedrop=no)
  SetMpvProperty(mpv, "hr-seek", "default");
  SetMpvProperty(mpv, "hr-seek-framedrop", "yes");
  SetMpvProperty(mpv, "cursor-autohide", UseUosc() ? "2500" : "1000");   // uosc: the controls hide with the cursor, 2.5 s (player.motion.controlsHideDelay)
  // files dropped on mpv's window: mpv would open them itself (loadfile replace / sub-add), around Moduo (history,
  // resume, episodes). They go to Moduo instead (RegisterMpvDropTarget); mpv's own handling stays off in case
  // replacing its drop target fails.
  SetMpvProperty(mpv, "drag-and-drop", "no");
  SetMpvProperty(mpv, "gpu-api", "d3d11");
  {
    const std::string cache = MpvCacheDir();
    if (!cache.empty()) {
      SetMpvProperty(mpv, "gpu-shader-cache-dir", cache);
      SetMpvProperty(mpv, "icc-cache-dir", cache);
    }
  }
  // MODUO_NATIVE_MPV_OPTS="name=value;name=value": extra mpv properties for experiments
  // (e.g. the audio options tried against the stall right after playback starts). Not set normally.
  {
    char buffer[2048] = {};
    const DWORD n = ::GetEnvironmentVariableA("MODUO_NATIVE_MPV_OPTS", buffer, sizeof(buffer));
    const std::string extra = (n > 0 && n < sizeof(buffer)) ? std::string(buffer, n) : std::string();
    size_t start = 0;
    while (start < extra.size()) {
      size_t end = extra.find(';', start);
      if (end == std::string::npos) end = extra.size();
      const std::string kv = extra.substr(start, end - start);
      const size_t eq = kv.find('=');
      if (eq != std::string::npos && kv.substr(0, eq) != "vo") SetMpvProperty(mpv, kv.substr(0, eq).c_str(), kv.substr(eq + 1));
      start = end + 1;
    }
  }
  SetMpvProperty(mpv, "vo", "gpu-next");
  // Keys Moduo handles, as user-data/moduo/cmd (MoNativeVideo polls it): back (Esc; q would quit the core), its own
  // fullscreen (mpv's would only fill mpv's window), previous / next episode (mpv's are its playlist / chapters).
  const char* const bindings[][2] = {
      {"ESC", "back"},      {"q", "back"},          {"Q", "back"},        {"f", "fullscreen"},
      {"MBTN_LEFT_DBL", "fullscreen"}, {"PGDWN", "next"}, {"PGUP", "prev"},
      {">", "next"},        {"<", "prev"},          {"CLOSE_WIN", "close"},
      {"d", "danmaku"},     {"D", "danmaku"},       {"ENTER", "fullscreen"},
  };
  for (const auto& binding : bindings) {
    const std::string command = std::string("set user-data/moduo/cmd ") + binding[1];
    const char* cmd[] = {"keybind", binding[0], command.c_str(), nullptr};
    ::mpv_command(mpv, cmd);
  }
  // test hook: F1..F4 jump to 20/40/60/80 % like a click on the OSC bar
  {
    wchar_t value[8] = {};
    if (::GetEnvironmentVariableW(L"MODUO_TEST_ABS_KEYS", value, 8) > 0 && value[0] == L'1') {
      const char* const abs_keys[][2] = {{"F1", "seek 20 absolute-percent+exact"}, {"F2", "seek 40 absolute-percent+exact"},
                                         {"F3", "seek 60 absolute-percent+exact"}, {"F4", "seek 80 absolute-percent+exact"}};
      for (const auto& k : abs_keys) {
        const char* cmd[] = {"keybind", k[0], k[1], nullptr};
        ::mpv_command(mpv, cmd);
      }
    }
  }
  // screenshots: mpv's own keys (s with subtitles and danmaku, S the video only, Ctrl+s the window as shown); Moduo
  // builds the file name in its screenshot folder and has mpv write it (screenshot-to-file)
  const char* const shot_keys[][2] = {{"s", "shot-subtitles"}, {"S", "shot-video"}, {"Ctrl+s", "shot-window"}};
  for (const auto& binding : shot_keys) {
    const std::string command = std::string("set user-data/moduo/cmd ") + binding[1];
    const char* cmd[] = {"keybind", binding[0], command.c_str(), nullptr};
    ::mpv_command(mpv, cmd);
  }
  SetMpvProperty(mpv, "vid", "no");
  SetMpvProperty(mpv, "vid", "auto");
  // only after vo is gpu-next: with vo=libmpv (no render context) mpv fails to open the window and silently turns
  // force-window off again, and then destroys its window on every stop (episode switch). With it on, the same window
  // stays from here on, idle between files.
  {
    // Watchdog for the open that once never came back from here (real desktop, not reproduced in 150 opens
    // since): if force-window=yes hasn't returned after 3 s, log every 3 s who is answering - mpv's window thread,
    // our host window's thread (the platform thread), and which window has the foreground.
    auto returned = std::make_shared<std::atomic<bool>>(false);
    const HWND host = host_window_;
    std::thread([returned, host]() {
      for (int i = 1; i <= 10 && !returned->load(); i++) {
        ::Sleep(3000);
        if (returned->load()) break;
        g_force_window_watchdog_hits.fetch_add(1);
        MpvWindowSearch search{::GetCurrentProcessId(), nullptr};
        ::EnumWindows(FindMpvWindow, reinterpret_cast<LPARAM>(&search));
        HWND any_mpv = ::FindWindowW(L"mpv", nullptr);
        DWORD_PTR r = 0;
        const HWND probe = search.found != nullptr ? search.found : any_mpv;
        const bool mpv_answers = probe != nullptr &&
            ::SendMessageTimeoutW(probe, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r) != 0;
        const bool host_answers = ::SendMessageTimeoutW(host, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r) != 0;
        const HWND fg = ::GetForegroundWindow();
        DWORD fg_pid = 0;
        ::GetWindowThreadProcessId(fg, &fg_pid);
        char cls[64] = {};
        ::GetClassNameA(fg, cls, 64);
        LogNativeVideo("force-window=yes still not back after " + std::to_string(i * 3) + " s: mpv window " +
                       (probe != nullptr ? (mpv_answers ? "answers" : "does not answer") : "not there") +
                       ", host window " + (host_answers ? "answers" : "does not answer") + ", foreground " +
                       (fg_pid == ::GetCurrentProcessId() ? "ours" : "another process") + " class " +
                       std::string(cls));
      }
    }).detach();
    const auto force_asked = std::chrono::steady_clock::now();
    SetMpvProperty(mpv, "force-window", "yes");
    returned->store(true);
    g_force_window_last_ms.store(static_cast<int>(
        std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - force_asked).count()));
  }
  // mpv creates its window on its own thread, and builds a new one when the video output is re-initialised
  // (attach comes before the file opens): keep adopting the visible one while attached.
  if (!mpv_watch_running_) {
    mpv_watch_running_ = true;
    std::thread([this]() {
      while (mpv_watch_running_) {
        const HWND current = mpv_window_;
        if (current == nullptr || !::IsWindow(current) || !::IsWindowVisible(current)) {
          static HWND logged_destroyed = nullptr;
          if (current != nullptr && current != logged_destroyed && !::IsWindow(current) && attached_player_handle_ != 0) {
            logged_destroyed = current;
            auto* h = reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(attached_player_handle_));
            std::string state = "own window destroyed:";
            for (const char* name : {"force-window", "idle", "vo", "wid", "gpu-api", "idle-active"}) {
              char* v = ::mpv_get_property_string(h, name);
              state += std::string(" ") + name + "=" + (v ? v : "?");
              if (v) ::mpv_free(v);
            }
            LogNativeVideo(state);
          }
          MpvWindowSearch search{::GetCurrentProcessId(), nullptr};
          ::EnumWindows(FindMpvWindow, reinterpret_cast<LPARAM>(&search));
          if (search.found != nullptr && search.found != current) {
            // hidden behind Moduo's view first (the page stays on top), then made a child of the host
            RequestVideoShown(host_window_, false);   // shown below when not suppressed / gated
            MakeMpvChild(search.found, host_window_);
            mpv_window_rect_ = RECT{};
            // no DWM show/hide fade: while it fades out on back, the host underneath can still be see-through
            const BOOL no_transitions = TRUE;
            ::DwmSetWindowAttribute(search.found, DWMWA_TRANSITIONS_FORCEDISABLED, &no_transitions, sizeof(no_transitions));
            mpv_window_ = search.found;
            g_mpv_window_for_grab = search.found;
            StartStuckWatch(host_window_, &g_mpv_window_for_grab);
            {
              // presses taken by mpv's window thread (mo_input_diag.h); the hook is set from the platform thread
              const DWORD mpv_thread = ::GetWindowThreadProcessId(search.found, nullptr);
              PostToPlatform(mpv_job_window_, [mpv_thread]() { MoPressHookThread(mpv_thread); });
            }
            LogNativeVideo("own window adopted hwnd=" + std::to_string(HwndToInt64(search.found)));
            if (mpv_window_suppressed_) {
              SetVideoShown(search.found, host_window_, false);
            } else {
              ShowMpvOwnWindow();
            }
          }
        }
        ::Sleep(100);
      }
    }).detach();
  }
}

// The paused frame for the circle transition: what mpv draws, with subtitles and danmaku, without the OSC, at the
// video's own size (MoCircleTransition letterboxes it like mpv does).
// osd-dimensions: mpv's window (w, h, px) and where the video sits in it (margins ml, mt, mr, mb). False when unknown.
static bool MpvOsdDimensions(mpv_handle* mpv, int64_t out[6]) {
  mpv_node n = {};
  if (::mpv_get_property(mpv, "osd-dimensions", MPV_FORMAT_NODE, &n) < 0) return false;
  static const char* keys[6] = {"w", "h", "ml", "mt", "mr", "mb"};
  int found = 0;
  if (n.format == MPV_FORMAT_NODE_MAP) {
    for (int i = 0; i < n.u.list->num; i++) {
      for (int k = 0; k < 6; k++) {
        if (std::strcmp(n.u.list->keys[i], keys[k]) != 0) continue;
        const mpv_node& v = n.u.list->values[i];
        if (v.format == MPV_FORMAT_INT64) {
          out[k] = v.u.int64;
          found |= 1 << k;
        } else if (v.format == MPV_FORMAT_DOUBLE) {
          out[k] = static_cast<int64_t>(v.u.double_ + 0.5);
          found |= 1 << k;
        }
      }
    }
  }
  ::mpv_free_node_contents(&n);
  return found == 0x3F && out[0] > 0 && out[1] > 0 && out[0] <= 16384 && out[1] <= 16384;
}

// The picture as mpv's window shows it, without asking the screen: the current frame from
// screenshot-raw (video and subtitles, never the OSD: uosc's bars are not in it, whatever is on screen right now),
// drawn where mpv puts it in its window (osd-dimensions) on black, window-sized like a grab from the screen.
// Null when osd-dimensions are unknown (the caller falls back to the screen).
static std::shared_ptr<WindowsNativeVideoPlugin::MoFrame> CaptureMpvFrameForWindow(int64_t player_handle) {
  auto* mpv = reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(player_handle));
  int64_t d[6] = {};
  if (mpv == nullptr || !MpvOsdDimensions(mpv, d)) return nullptr;
  auto src = CaptureMpvFrame(player_handle, false);
  if (!src || src->data.empty() || src->width <= 0 || src->height <= 0) return nullptr;
  const int w = static_cast<int>(d[0]), h = static_cast<int>(d[1]);
  int dx = static_cast<int>(d[2]), dy = static_cast<int>(d[3]);
  int dw = w - dx - static_cast<int>(d[4]), dh = h - dy - static_cast<int>(d[5]);
  if (dw <= 0 || dh <= 0) {
    dx = dy = 0;
    dw = w;
    dh = h;
  }
  auto out = std::make_shared<WindowsNativeVideoPlugin::MoFrame>();
  out->width = w;
  out->height = h;
  out->stride = w * 4;
  out->data.assign(static_cast<size_t>(w) * h * 4, 0);
  for (size_t i = 3; i < out->data.size(); i += 4) out->data[i] = 255;   // opaque black around the video
  const int y0 = std::max(0, dy), y1 = std::min(h, dy + dh);
  const int x0 = std::max(0, dx), x1 = std::min(w, dx + dw);
  for (int y = y0; y < y1; ++y) {
    const int sy = static_cast<int>(static_cast<int64_t>(y - dy) * src->height / dh);
    const uint8_t* srow = src->data.data() + static_cast<size_t>(sy) * src->stride;
    uint8_t* drow = out->data.data() + static_cast<size_t>(y) * out->stride;
    for (int x = x0; x < x1; ++x) {
      const int sx = static_cast<int>(static_cast<int64_t>(x - dx) * src->width / dw);
      const uint8_t* p = srow + static_cast<size_t>(sx) * 4;
      uint8_t* q = drow + static_cast<size_t>(x) * 4;
      q[0] = p[0];
      q[1] = p[1];
      q[2] = p[2];
      q[3] = 255;
    }
  }
  out->ms = src->ms;
  return out;
}

std::shared_ptr<WindowsNativeVideoPlugin::MoFrame> CaptureMpvFrame(int64_t player_handle, bool from_screen) {
  auto frame = std::make_shared<WindowsNativeVideoPlugin::MoFrame>();
  auto* mpv = reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(player_handle));
  if (mpv == nullptr) return frame;
  LARGE_INTEGER freq, a, b;
  ::QueryPerformanceFrequency(&freq);
  ::QueryPerformanceCounter(&a);
  if (from_screen && !TestGrabKeepsUi()) {
    // window-sized, without the screen (see CaptureMpvFrameForWindow); the screen only when that is not possible
    // (and in test profiles with MODUO_TEST_GRAB_KEEP_UI=1: the old way, to compare)
    auto clean = CaptureMpvFrameForWindow(player_handle);
    if (clean && !clean->data.empty()) {
      ::QueryPerformanceCounter(&b);
      clean->ms = 1000.0 * (b.QuadPart - a.QuadPart) / freq.QuadPart;
      return clean;
    }
  }
  if (from_screen && g_mpv_window_for_grab != nullptr) {
    // what DWM shows of mpv's window (window size, letterbox included). The caller hid the OSC just before
    // (HideOscForGrab): two compositions later mpv's frame without it is on screen.
    ::DwmFlush();
    ::DwmFlush();
    RECT r = {};
    ::GetClientRect(g_mpv_window_for_grab, &r);
    const int w = r.right, hgt = r.bottom;
    HDC screen = ::GetDC(nullptr);
    HDC mem = ::CreateCompatibleDC(screen);
    BITMAPINFO bi = {};
    bi.bmiHeader.biSize = sizeof(bi.bmiHeader);
    bi.bmiHeader.biWidth = w;
    bi.bmiHeader.biHeight = -hgt;
    bi.bmiHeader.biPlanes = 1;
    bi.bmiHeader.biBitCount = 32;
    void* bits = nullptr;
    HBITMAP dib = ::CreateDIBSection(screen, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
    HGDIOBJ old = ::SelectObject(mem, dib);
    const BOOL ok = ::PrintWindow(g_mpv_window_for_grab, mem, PW_CLIENTONLY | PW_RENDERFULLCONTENT);
    ::GdiFlush();
    if (ok && bits != nullptr) {
      frame->width = w;
      frame->height = hgt;
      frame->stride = w * 4;
      const uint8_t* p = static_cast<const uint8_t*>(bits);
      frame->data.assign(p, p + static_cast<size_t>(w) * hgt * 4);
    }
    ::SelectObject(mem, old);
    ::DeleteObject(dib);
    ::DeleteDC(mem);
    ::ReleaseDC(nullptr, screen);
    ::QueryPerformanceCounter(&b);
    frame->ms = 1000.0 * (b.QuadPart - a.QuadPart) / freq.QuadPart;
    return frame;
  }
  const char* args[] = {"screenshot-raw", "subtitles", "bgra", nullptr};
  mpv_node res = {};
  if (::mpv_command_ret(mpv, args, &res) >= 0 && res.format == MPV_FORMAT_NODE_MAP) {
    const uint8_t* data = nullptr;
    size_t size = 0;
    for (int i = 0; i < res.u.list->num; i++) {
      const std::string key = res.u.list->keys[i];
      const mpv_node& v = res.u.list->values[i];
      if (key == "w" && v.format == MPV_FORMAT_INT64) frame->width = static_cast<int>(v.u.int64);
      if (key == "h" && v.format == MPV_FORMAT_INT64) frame->height = static_cast<int>(v.u.int64);
      if (key == "stride" && v.format == MPV_FORMAT_INT64) frame->stride = static_cast<int>(v.u.int64);
      if (key == "data" && v.format == MPV_FORMAT_BYTE_ARRAY) {
        data = static_cast<const uint8_t*>(v.u.ba->data);
        size = v.u.ba->size;
      }
    }
    if (data != nullptr && frame->stride > 0 && size >= static_cast<size_t>(frame->stride) * frame->height) {
      frame->data.assign(data, data + static_cast<size_t>(frame->stride) * frame->height);
    } else {
      frame->width = frame->height = 0;
    }
  }
  ::mpv_free_node_contents(&res);
  ::QueryPerformanceCounter(&b);
  frame->ms = 1000.0 * (b.QuadPart - a.QuadPart) / freq.QuadPart;
  return frame;
}

// The frame for the circle (precaptured, or grabbed now: screenshot-raw, synchronous in mpv) is waited for on the mpv
// job thread, never on the platform thread (see RunMpvJob); the circle starts back on the platform thread.
void WindowsNativeVideoPlugin::RunCircle(bool collapse, double ball_x, double ball_y, double ball_radius,
                                         double duration_ms, std::function<void(bool, double, double, bool)> done) {
    LARGE_INTEGER freq, t0;
    ::QueryPerformanceFrequency(&freq);
    ::QueryPerformanceCounter(&t0);
    if (mpv_window_ == nullptr || attached_player_handle_ == 0) {
      done(false, 0, 0, false);
      return;
    }
    if (!circle_) circle_ = std::make_unique<MoCircleTransition>(host_window_);
    const uint64_t gen = NewCollapseGeneration();
    auto start = [this, collapse, ball_x, ball_y, ball_radius, duration_ms, done, freq, t0, gen](
                     std::shared_ptr<MoFrame> frame, bool need_frame, bool precaptured) {
    const HWND mpv_window = mpv_window_;
    const double capture_ms = frame ? frame->ms : 0;
    if (collapse) {
      StoreCollapseFrame(collapse_slot_, gen, frame);   // the ball and the thumbnail ("ownedCollapseFrame")
      DumpCollapseFrameForTest(frame, gen);
    }
    if (mpv_window == nullptr || !circle_ ||
        (need_frame && (!frame || frame->data.empty() ||
                        !circle_->SetFrame(frame->data.data(), frame->width, frame->height, frame->stride)))) {
      done(false, capture_ms, 0, precaptured);
      return;
    }
    if (need_frame) circle_frame_file_gen_ = file_gen_.load();   // the frame just set (checked above)
    const RECT rect = MpvOwnRect();
    POINT origin = {0, 0};
    ::ClientToScreen(host_window_, &origin);
    const double bx = origin.x + LogicalToPhysical(host_window_, ball_x);
    const double by = origin.y + LogicalToPhysical(host_window_, ball_y);
    const double radius = LogicalToPhysical(host_window_, ball_radius);
    const double duration = duration_ms / 1000.0;
    LARGE_INTEGER t1;
    ::QueryPerformanceCounter(&t1);
    const double elapsed = static_cast<double>(t1.QuadPart - t0.QuadPart) / freq.QuadPart;
    circle_->Run(rect, bx, by, radius, duration, elapsed, collapse);
    const uint64_t serial = circle_->Serial();
    LARGE_INTEGER t2;
    ::QueryPerformanceCounter(&t2);
    const double start_ms = 1000.0 * (t2.QuadPart - t0.QuadPart) / freq.QuadPart;
    const double rest = std::max(duration - start_ms / 1000.0, 0.0) + 0.03;
    MoCircleTransition* circle = circle_.get();
    const HWND host = host_window_;
    if (collapse) {
      // the transition window now shows the frame: mpv's window goes (cloaked, like hideOwnWindow)
      mpv_window_suppressed_ = true;
      SetVideoShown(mpv_window, host_window_, false);
      const int64_t handle = attached_player_handle_;
      std::thread([host, circle, rest, handle, serial]() {
        ForegroundThenFocusView(host, host);
        ::Sleep(static_cast<DWORD>(rest * 1000));
        circle->HideAsyncIf(serial);   // a newer transition (an expand right after) keeps its window
        MoInputDiagEvent("circle collapse ends", host, false);
        RestoreOsc(reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(handle)));
      }).detach();
    } else {
      // expanded: mpv's window back under the transition window, composed, then the transition window goes.
      // While collapsed mpv's window is not moved with the host (suppressed), so if Moduo was moved or resized
      // meanwhile it is first put where the transition window ends (still cloaked). Without this it came back at its
      // old place, apart from Moduo. SetWindowPos waits for mpv's thread: done on the worker.
      // A child follows the host's moves by itself but not its resizes (real desktop: resized while on the
      // ball, expanded -> the video kept the old size). Its rect is in the host's client coordinates, as in
      // PlaceMpvOwnWindow.
      const bool child = IsChildOf(mpv_window, host_window_);
      RECT want = rect;
      if (child) {
        POINT tl = {want.left, want.top}, br = {want.right, want.bottom};
        ::ScreenToClient(host_window_, &tl);
        ::ScreenToClient(host_window_, &br);
        want = RECT{tl.x, tl.y, br.x, br.y};
      }
      const bool moved = !::EqualRect(&want, &mpv_window_rect_);
      if (moved) mpv_window_rect_ = want;
      LogNativeVideo(std::string("circle expand: mpv's window ") + (moved ? "moved to the host" : "already in place"));
      std::atomic<bool>* suppressed = &mpv_window_suppressed_;
      std::atomic<bool>* gated = &mpv_window_gated_;
      const HWND host_for_show = host_window_;
      std::thread([mpv_window, circle, rest, suppressed, gated, want, moved, serial, child, host_for_show]() {
        if (moved) {
          ::SetWindowPos(mpv_window, nullptr, want.left, want.top, want.right - want.left, want.bottom - want.top,
                         SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOOWNERZORDER | (child ? SWP_ASYNCWINDOWPOS : 0));
        }
        ::Sleep(static_cast<DWORD>(rest * 1000));
        // a newer transition (a collapse right after) owns the state now; another file opening (gated) is revealed by
        // Moduo when it is ready: the video stays hidden, only the transition window goes
        if (circle->Serial() != serial) {
          MoInputDiagEvent("circle expand ends (a newer transition took over)", host_for_show, false);
          return;
        }
        if (!gated->load()) {
          suppressed->store(false);
          SetVideoShown(mpv_window, host_for_show, true);
          ::DwmFlush();
        }
        circle->HideAsyncIf(serial);
        MoInputDiagEvent("circle expand ends", host_for_show, false);
        ForegroundThenFocusView(child ? host_for_show : mpv_window, host_for_show);
      }).detach();
    }
    MoInputDiagEvent(collapse ? "circle collapse starts" : "circle expand starts", host_window_);
    LogNativeVideo(std::string(collapse ? "circle collapse" : "circle expand") + " capture=" +
                   std::to_string(capture_ms) + "ms precaptured=" + (precaptured ? "1" : "0") + " start=" +
                   std::to_string(start_ms) + "ms");
    if (collapse) collapse_started_at_ = ::GetTickCount64();
    done(true, capture_ms, start_ms, precaptured);
    };
    if (collapse || !circle_->HasFrame()) {
      // the press's grab when there is a fresh one (finished or still running), else one of its own (not while mpv's
      // window is hidden: an expand without a frame switches directly). Never waited for here; none within
      // 500 ms (mpv slow or not answering): the circle does not run, Moduo switches directly.
      // At most 80 ms; a collapse whose frame is late runs the circle with the transition window's last frame
      // when that is this file's, else Moduo switches directly. How long it took goes to the input diagnostics.
      LARGE_INTEGER q0;
      ::QueryPerformanceCounter(&q0);
      GrabThen(true, collapse, collapse, 80, [this, start, collapse, q0, freq](std::shared_ptr<MoFrame> f, bool reused) {
        LARGE_INTEGER q1;
        ::QueryPerformanceCounter(&q1);
        const int waited = static_cast<int>(1000.0 * (q1.QuadPart - q0.QuadPart) / freq.QuadPart);
        const bool got = f && !f->data.empty();
        if (got) {
          MoInputDiagEvent(((collapse ? "collapse" : "expand") + std::string(" frame in ") + std::to_string(waited) +
                            " ms (" + (reused ? "the press's grab" : "its own grab") + ", grab " +
                            std::to_string(static_cast<int>(f->ms)) + " ms)")
                               .c_str(),
                           host_window_);
          start(f, true, reused);
          return;
        }
        const bool fallback = collapse && circle_ && circle_->HasFrame() && circle_frame_file_gen_ == file_gen_.load();
        MoInputDiagEvent(((collapse ? "collapse" : "expand") + std::string(" frame: none within ") +
                          std::to_string(waited) + " ms, " +
                          (fallback ? "the circle runs with the last frame" : "no circle, switched directly"))
                             .c_str(),
                         host_window_);
        if (fallback) start(nullptr, false, false);
        else start(f, true, false);
      });
    } else {
      start(nullptr, false, false);
    }
}

// Back: the control bar goes at once. Before grabbing what mpv's window shows, the OSC is told to stay hidden; it is
// set back to automatic once the collapse is over (mpv's window is cloaked by then).
// Test profiles only (MODUO_PROFILE set): MODUO_TEST_GRAB_KEEP_UI=1 leaves uosc's bars in the grab (as it used to be,
// to compare); MODUO_TEST_DUMP_COLLAPSE_FRAME=<folder> writes each collapse's frame there as a BMP (to look at).
static bool TestProfile() {
  wchar_t p[8] = {};
  return ::GetEnvironmentVariableW(L"MODUO_PROFILE", p, 8) > 0;
}
static bool TestGrabKeepsUi() {
  wchar_t v[4] = {};
  return TestProfile() && ::GetEnvironmentVariableW(L"MODUO_TEST_GRAB_KEEP_UI", v, 4) > 0 && v[0] == L'1';
}

void HideOscForGrab(mpv_handle* mpv) {
  if (mpv == nullptr) return;
  // the OSC fades out over 200 ms by default: no fade for this one hide, so it is gone at once
  const char* nofade[] = {"change-list", "script-opts", "append", "osc-fadeduration=0", nullptr};
  ::mpv_command(mpv, nofade);
  const char* cmd[] = {"script-message-to", "osc", "osc-visibility", "never", "no-osd", nullptr};
  ::mpv_command(mpv, cmd);
  // uosc's top bar and controls too (the expand animation used to show the top bar with the pin as
  // it was at the collapse): gone at once, no fade, shown again only once the cursor really moves after mpv's window
  // is back (moduo-hide-ui, uosc main.lua). The grab from the screen comes two compositions later (CaptureMpvFrame).
  // uosc renders at a limited rate: the message carries a token, uosc renders at once and writes the token back to
  // user-data/moduo/ui-hidden; the grab waits for it (at most 120 ms). Never on the platform thread: the grab thread or
  // the Esc watcher.
  if (!TestGrabKeepsUi()) {
    static std::atomic<int> next_token{0};
    const std::string token = std::to_string(++next_token);
    const char* uosc[] = {"script-message-to", "uosc", "moduo-hide-ui", token.c_str(), nullptr};
    ::mpv_command(mpv, uosc);
    const ULONGLONG until = ::GetTickCount64() + 120;
    bool acked = false;
    while (::GetTickCount64() < until) {
      char* v = ::mpv_get_property_string(mpv, "user-data/moduo/ui-hidden");
      // a user-data string comes back quoted ("1"), as in the Dart side's reads of user-data/moduo/cmd
      acked = v != nullptr && (token == v || "\"" + token + "\"" == v);
      if (v != nullptr) ::mpv_free(v);
      if (acked) break;
      ::Sleep(2);
    }
    if (!acked) MoInputDiagEvent("grab: uosc did not confirm its bars hidden within 120 ms", nullptr, false);
    // while playing, mpv puts the new overlay on screen with the next video frame (a 30 fps video: up to 33 ms; two
    // compositions at 240 Hz are 8 ms): wait for the frame number to move on (at most 80 ms). Paused: redrawn at once.
    char* paused = ::mpv_get_property_string(mpv, "pause");
    const bool playing = paused != nullptr && std::string(paused) == "no";
    if (paused != nullptr) ::mpv_free(paused);
    if (playing) {
      char* f0 = ::mpv_get_property_string(mpv, "estimated-frame-number");
      const std::string first = f0 != nullptr ? f0 : "";
      if (f0 != nullptr) ::mpv_free(f0);
      const ULONGLONG frame_until = ::GetTickCount64() + 80;
      while (!first.empty() && ::GetTickCount64() < frame_until) {
        ::Sleep(2);
        char* f = ::mpv_get_property_string(mpv, "estimated-frame-number");
        const bool moved = f != nullptr && first != f;
        if (f != nullptr) ::mpv_free(f);
        if (moved) break;
      }
    }
  }
}

// MODUO_TEST_DUMP_COLLAPSE_FRAME (see above): the frame as a top-down 32-bit BMP, on a thread of its own.
static void DumpCollapseFrameForTest(const std::shared_ptr<WindowsNativeVideoPlugin::MoFrame>& f, uint64_t gen) {
  wchar_t dir[MAX_PATH] = {};
  if (!f || f->data.empty() || !TestProfile() ||
      ::GetEnvironmentVariableW(L"MODUO_TEST_DUMP_COLLAPSE_FRAME", dir, MAX_PATH) == 0) {
    return;
  }
  const std::wstring path = std::wstring(dir) + L"\\collapse-" + std::to_wstring(gen) + L".bmp";
  std::thread([f, path]() {
    FILE* out = _wfsopen(path.c_str(), L"wb", _SH_DENYNO);
    if (out == nullptr) return;
    BITMAPFILEHEADER fh = {};
    BITMAPINFOHEADER ih = {};
    ih.biSize = sizeof(ih);
    ih.biWidth = f->width;
    ih.biHeight = -f->height;
    ih.biPlanes = 1;
    ih.biBitCount = 32;
    const DWORD row = static_cast<DWORD>(f->width) * 4;
    fh.bfType = 0x4D42;
    fh.bfOffBits = sizeof(fh) + sizeof(ih);
    fh.bfSize = fh.bfOffBits + row * f->height;
    std::fwrite(&fh, sizeof(fh), 1, out);
    std::fwrite(&ih, sizeof(ih), 1, out);
    for (int y = 0; y < f->height; ++y) std::fwrite(f->data.data() + static_cast<size_t>(y) * f->stride, 1, row, out);
    std::fclose(out);
  }).detach();
}

void RestoreOsc(mpv_handle* mpv) {
  if (mpv == nullptr) return;
  const char* cmd[] = {"script-message-to", "osc", "osc-visibility", "auto", "no-osd", nullptr};
  ::mpv_command(mpv, cmd);
  const char* fade[] = {"change-list", "script-opts", "append", "osc-fadeduration=200", nullptr};
  ::mpv_command(mpv, fade);
}

bool WindowsNativeVideoPlugin::FreshGrab() {
  auto state = grab_;
  std::lock_guard<std::mutex> lock(state->mutex);
  const ULONGLONG now = ::GetTickCount64();
  return (state->in_flight && now - state->in_flight_since < 1500) || (state->last && now - state->last_started_at < 1500);
}

// The press's grab (back pressed: Moduo's back key, or mpv's back / Esc). Any thread; never waits. None while another
// grab runs (one at a time) or mpv's window is hidden; kept 1.5 s for the collapse right after.
void WindowsNativeVideoPlugin::StartPrecapture(bool from_screen) {
  JoinOrStartGrab(true, from_screen, false, false, true, "press", nullptr);
}

// mpv's window covers the host's whole client area (the title bar is drawn over the video by the osc).
RECT WindowsNativeVideoPlugin::MpvOwnRect() const {
  RECT client = {};
  ::GetClientRect(host_window_, &client);
  POINT origin = {0, 0};
  ::ClientToScreen(host_window_, &origin);
  return RECT{origin.x, origin.y, origin.x + (client.right - client.left), origin.y + (client.bottom - client.top)};
}

// SetWindowPos on mpv's window waits for mpv's window thread: only when the rect really changed.
void WindowsNativeVideoPlugin::PlaceMpvOwnWindow(bool show) {
  const HWND window = mpv_window_;
  if (window == nullptr) return;
  RECT want = MpvOwnRect();
  const bool child = IsChildOf(window, host_window_);
  if (child) {   // a child: where it sits in the host's client area (moving the host moves it by itself)
    POINT tl = {want.left, want.top}, br = {want.right, want.bottom};
    ::ScreenToClient(host_window_, &tl);
    ::ScreenToClient(host_window_, &br);
    want = RECT{tl.x, tl.y, br.x, br.y};
  }
  const bool moved = !::EqualRect(&want, &mpv_window_rect_);
  if (!moved && !show) return;
  mpv_window_rect_ = want;
  ::SetWindowPos(window, nullptr, want.left, want.top, want.right - want.left, want.bottom - want.top,
                 SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOOWNERZORDER | (show ? SWP_SHOWWINDOW : 0) |
                     (child ? SWP_ASYNCWINDOWPOS : 0));
  if (moved && owned_panel_logical_ > 0) ApplyOwnedPanel(0);   // the panel column follows the new size
}

// The panel column (see "setOwnedPanel"). step: 1 open, -1 close, 0 the window was resized (clip and margin again for
// the new size). Each request only records that the state changed; the worker brings the window to the state wanted
// when it runs (owned_panel_logical_ and the window's size then), one at a time, and a request that a newer one
// overtook does nothing. A thread holding a stale "open" must never clip after a close: that left the window clipped
// (seen in a panel stress test after fullscreen toggles).
static std::mutex g_owned_panel_mutex;

bool WindowsNativeVideoPlugin::ApplyOwnedPanel(int step) {
  auto* mpv = reinterpret_cast<mpv_handle*>(static_cast<intptr_t>(attached_player_handle_));
  const HWND window = mpv_window_;
  if (mpv == nullptr || window == nullptr) return false;
  const uint64_t serial = ++owned_panel_serial_;
  std::thread([this, mpv, window, step, serial]() {
    std::lock_guard<std::mutex> lock(g_owned_panel_mutex);
    if (serial != owned_panel_serial_.load()) return;   // a newer request will bring it to the latest state
    const auto t0 = std::chrono::steady_clock::now();
    const RECT r = MpvOwnRect();
    const int w = r.right - r.left, h = r.bottom - r.top;
    const double want = owned_panel_logical_.load();
    int panel = want > 0 ? LogicalToPhysical(host_window_, want) : 0;
    if (w <= 0 || h <= 0) return;
    // floating (uosc): the panel is a card over the video, a hole is cut in mpv's window where it is
    const bool flt = owned_panel_float_.load();
    const int right = flt ? LogicalToPhysical(host_window_, owned_panel_right_.load()) : 0;
    int top = flt ? LogicalToPhysical(host_window_, owned_panel_top_.load()) : 0;
    const int bottom = flt ? LogicalToPhysical(host_window_, owned_panel_bottom_.load()) : 0;
    // floating with a height: the card sits on the bottom edge and is at most that tall (taller windows: the top moves
    // down; short ones: from the top limit, the content scrolls)
    const double want_h = owned_panel_height_.load();
    if (flt && want_h > 0) top = std::max(top, h - bottom - LogicalToPhysical(host_window_, want_h));
    const int radius = flt ? LogicalToPhysical(host_window_, owned_panel_radius_.load()) : 0;
    if (panel + right >= w || (flt && top + bottom >= h)) panel = 0;
    const bool open = panel > 0;
    if (!open && owned_panel_applied_px_ == 0 && step >= 0) return;   // nothing shown, nothing to undo
    // the share of the width the panel takes from the right edge (floating: with its gap to the edge); uosc keeps its
    // floats and menus out of it
    const std::string ratio = std::to_string(open ? static_cast<double>(panel + right) / w : 0.0);
    int clip_ok = -1;
    // after the region changes mpv has to present again (WM_PAINT -> its expose redraw): paused at the end of a file
    // nothing else makes it present
    auto clip = [&]() {
      HRGN rgn = nullptr;
      if (open && flt) {
        rgn = ::CreateRectRgn(0, 0, w, h);
        // Rounded: GDI regions have no anti-aliasing, so the hole is 1px smaller than the
        // card on every side and that 1px ring, the card's edge, is drawn by uosc along the hole
        // (user-data/moduo/panel-rect) with anti-aliasing, covering the steps; Moduo paints only the card's fill.
        // CreateRoundRectRgn covers x1 .. x2-2 (measured: one column less than a rect region): x2 = card right edge
        // gives columns left+1 .. right-2, the card minus its 1px edge.
        HRGN hole = radius > 0
            ? ::CreateRoundRectRgn(w - right - panel + 1, top + 1, w - right, h - bottom, (radius - 1) * 2,
                                   (radius - 1) * 2)
            : ::CreateRectRgn(w - right - panel, top, w - right, h - bottom);
        ::CombineRgn(rgn, rgn, hole, RGN_DIFF);
        ::DeleteObject(hole);
      } else if (open) {
        rgn = ::CreateRectRgn(0, 0, w - panel, h);
      }
      clip_ok = ::SetWindowRgn(window, rgn, TRUE);
      ::RedrawWindow(window, nullptr, nullptr, RDW_INVALIDATE | RDW_UPDATENOW);
    };
    // the video's margin, and the same share for the osc's bottom bar (Moduo's osc.lua: moduo_reserve_right; the
    // built-in osc only warns about the unknown key)
    auto margin = [&]() {
      if (flt) {   // floating: the video keeps the whole window; only uosc's floats and menus keep out
        SetMpvProperty(mpv, "video-margin-ratio-right", "0");
        SetMpvProperty(mpv, "user-data/moduo/reserve-right", ratio);
        // where the hole is (mpv window pixels: left,top,right,bottom,radius; empty when closed): uosc draws an
        // anti-aliased edge along it
        const std::string rect = open && radius > 0
                                     ? std::to_string(w - right - panel + 1) + "," + std::to_string(top + 1) + "," +
                                           std::to_string(w - right - 1) + "," + std::to_string(h - bottom - 1) + "," +
                                           std::to_string(radius - 1)
                                     : "";
        SetMpvProperty(mpv, "user-data/moduo/panel-rect", rect);
        return;
      }
      SetMpvProperty(mpv, "video-margin-ratio-right", ratio);
      const std::string opt = "osc-moduo_reserve_right=" + ratio;
      SetMpvProperty(mpv, "user-data/moduo/reserve-right", ratio);   // uosc (the default UI)
      const char* cmd[] = {"change-list", "script-opts", "append", opt.c_str(), nullptr};
      ::mpv_command(mpv, cmd);
    };
    // vo-passes (render pass timings) changes after every frame mpv draws. Paused: the margin brings one redraw.
    // Playing: two changes, the first frame may have been in flight already.
    auto passes = [&]() {
      char* s = ::mpv_get_property_string(mpv, "vo-passes");
      std::string v = s != nullptr ? s : "";
      if (s != nullptr) ::mpv_free(s);
      return v;
    };
    auto wait_rendered = [&]() {
      char* p = ::mpv_get_property_string(mpv, "pause");
      const bool paused = p != nullptr && std::string(p) == "yes";
      if (p != nullptr) ::mpv_free(p);
      const int need = paused ? 1 : 2;
      std::string last = passes();
      int changes = 0;
      const auto start = std::chrono::steady_clock::now();
      while (std::chrono::steady_clock::now() - start < std::chrono::milliseconds(200)) {
        const std::string now = passes();
        if (now != last && ++changes >= need) return true;
        last = now;
        const auto pause = std::chrono::steady_clock::now();
        while (std::chrono::steady_clock::now() - pause < std::chrono::microseconds(500)) std::this_thread::yield();
      }
      return false;
    };
    // mpv's window region now, as its width: -1 none. A region the size of the window or larger is sometimes found on
    // it after unclipping (not set by Moduo or mpv) and clips nothing; a narrower one would.
    int region_type = ERROR;
    auto region_width = [&]() {
      HRGN rg = ::CreateRectRgn(0, 0, 0, 0);
      const int t = ::GetWindowRgn(window, rg);
      RECT b = {};
      ::GetRgnBox(rg, &b);
      ::DeleteObject(rg);
      region_type = t;
      return t == ERROR ? -1 : static_cast<int>(b.right - b.left);
    };
    bool drawn = true;
    std::string check;
    wchar_t no_verify[4] = {};   // MODUO_TEST_NO_RECLIP=1: don't verify / redo (to see whether it still happens)
    const bool verify = ::GetEnvironmentVariableW(L"MODUO_TEST_NO_RECLIP", no_verify, 4) == 0 || no_verify[0] != L'1';
    // SetWindowRgn on mpv's window (from this thread) sometimes returns success and the window keeps its old region,
    // or gets it back right away (panel stress test, mostly in fullscreen; cause not found). Check the region and set
    // it again until it is what we asked for: open -> exactly w - panel wide, closed -> none or not narrower than w.
    auto settle = [&](int wait_ms) {
      int tries = 0;
      for (; tries < 10; tries++) {
        std::this_thread::sleep_for(std::chrono::milliseconds(wait_ms));
        const int rw = region_width();
        // floating: the hole makes it a complex region as wide as the window
        const bool ok = open ? (flt ? rw == w && region_type == COMPLEXREGION : rw == w - panel) : (rw < 0 || rw >= w);
        if (ok || !verify) {
          if (!ok) check = ", region " + std::to_string(rw) + "px (not as asked)";
          break;
        }
        clip();
        wait_ms = 20;
      }
      if (tries > 0) check += ", region set again " + std::to_string(tries) + "x";
    };
    if (open) {
      clip();
      margin();
      owned_panel_applied_px_ = panel;
      settle(20);
    } else {
      // Closing: the clip may only go once a frame without the margin is on screen, or the column shows mpv's black
      // margin for a moment (real desktop: fullscreen, paused, once in five closes ~28 ms). vo-passes alone also
      // changes for unrelated redraws (the osc fading), so also wait for osd-dimensions/mr (the video's right margin
      // in the frame mpv laid out last) to move off its value with the panel, then let DWM compose twice.
      auto osd_mr = [&]() {
        char* s = ::mpv_get_property_string(mpv, "osd-dimensions/mr");
        std::string v = s != nullptr ? s : "";
        if (s != nullptr) ::mpv_free(s);
        return v;
      };
      const std::string mr0 = flt ? std::string() : osd_mr();   // floating: no margin to wait for
      margin();
      if (!flt) drawn = wait_rendered();
      const auto mr_start = std::chrono::steady_clock::now();
      while (!mr0.empty() && osd_mr() == mr0 &&
             std::chrono::steady_clock::now() - mr_start < std::chrono::milliseconds(200)) {
        const auto pause = std::chrono::steady_clock::now();
        while (std::chrono::steady_clock::now() - pause < std::chrono::microseconds(500)) std::this_thread::yield();
      }
      if (!mr0.empty() && osd_mr() == mr0) check += ", margin not seen in osd-dimensions";
      if (!flt) {
        ::DwmFlush();
        ::DwmFlush();
      }
      clip();
      owned_panel_applied_px_ = 0;
      settle(150);
    }
    LogNativeVideo(std::string("owned panel ") + (flt ? "(floating) " : "") + (step > 0 ? "open" : step < 0 ? "close" : "resize") + " -> " +
                   std::to_string(panel) + "/" + std::to_string(w) + "px in " +
                   std::to_string(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count()) +
                   " ms" + (drawn ? "" : " (waited 200 ms for mpv to draw)") + check + ", SetWindowRgn " +
                   std::to_string(clip_ok));
  }).detach();
  return true;
}

void WindowsNativeVideoPlugin::ShowMpvOwnWindow() {
  const HWND window = mpv_window_;
  if (window == nullptr) return;
  if (mpv_window_gated_) {   // still opening (gateOwnWindow): keep it hidden, Moduo reveals it when ready
    SetVideoShown(window, host_window_, false);
    return;
  }
  SetVideoShown(window, host_window_, true);
  if (!::IsWindowVisible(host_window_) && !IsChildOf(window, host_window_)) {   // a child comes back with the host
    // the host is hidden (tray): showing mpv's window now would leave it alone on the desktop; it comes back with
    // the host (HostWindowShown)
    mpv_hidden_with_host_ = true;
    LogNativeVideo("ShowMpvOwnWindow: host hidden, shown with it later");
    return;
  }
  if (!::IsWindowVisible(window)) {   // first show after adoption, or after the player layer was left for good
    mpv_window_rect_ = RECT{};
    PlaceMpvOwnWindow(true);
  } else {
    PlaceMpvOwnWindow(false);         // the host moved while it was cloaked
  }
  const HWND fg = IsChildOf(window, host_window_) ? host_window_ : window;   // a child: the host is the window
  const HWND host_now = host_window_;
  if (::IsWindowVisible(host_window_)) std::thread([fg, host_now]() { ForegroundThenFocusView(fg, host_now); }).detach();   // not in the tray
  MoInputDiagEvent("expand (ShowMpvOwnWindow)", host_window_);
  LogNativeVideo("ShowMpvOwnWindow (uncloaked)");
}
