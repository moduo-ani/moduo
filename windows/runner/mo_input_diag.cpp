// See mo_input_diag.h. A line per event:
//   11:42:07.315 t=1234 FLUTTERVIEW#1a2b WM_LBUTTONDOWN cap=-  foc=FLUTTERVIEW#1a2b fg=FLUTTER_RUNNER_WIN32_WINDOW#3c4d lbtn=down
// t = the calling thread's id. cap / foc / lbtn are what the calling thread's input queue says (Moduo's window and
// mpv's child share one), fg is the system's foreground window. A user's "switch away and back" shows as a
// WM_ACTIVATEAPP 0 / 1 pair: the seconds before it are the state that did not answer.
#include "mo_input_diag.h"

#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <atomic>
#include <cwchar>
#include <vector>

namespace {

constexpr long long kFileLimit = 1024 * 1024;   // per file; input-diag.log + input-diag.1.log <= 2 MB
constexpr size_t kQueueLimit = 4000;            // lines waiting to be written (dropped beyond, counted)

struct Diag {
  std::mutex mutex;
  std::condition_variable wake;
  std::deque<std::string> lines;
  size_t dropped = 0;
  std::wstring path, old_path;
  bool started = false;

  void Start() {   // under mutex
    if (started) return;
    started = true;
    wchar_t exe[MAX_PATH] = {};
    ::GetModuleFileNameW(nullptr, exe, MAX_PATH);
    std::wstring dir(exe);
    dir = dir.substr(0, dir.find_last_of(L'\\')) + L"\\logs";
    ::CreateDirectoryW(dir.c_str(), nullptr);
    path = dir + L"\\input-diag.log";
    old_path = dir + L"\\input-diag.1.log";
    lines.push_front("---- Moduo started (pid " + std::to_string(::GetCurrentProcessId()) + ")");
    std::thread([this]() { Writer(); }).detach();
  }

  void Writer() {
    for (;;) {
      std::deque<std::string> batch;
      size_t lost = 0;
      {
        std::unique_lock<std::mutex> lock(mutex);
        wake.wait_for(lock, std::chrono::milliseconds(500), [this]() { return lines.size() >= 200; });
        batch.swap(lines);
        lost = dropped;
        dropped = 0;
      }
      if (batch.empty() && lost == 0) continue;
      WIN32_FILE_ATTRIBUTE_DATA info = {};
      if (::GetFileAttributesExW(path.c_str(), GetFileExInfoStandard, &info) &&
          ((static_cast<long long>(info.nFileSizeHigh) << 32) | info.nFileSizeLow) > kFileLimit) {
        ::MoveFileExW(path.c_str(), old_path.c_str(), MOVEFILE_REPLACE_EXISTING);
      }
      FILE* f = nullptr;
      if (_wfopen_s(&f, path.c_str(), L"ab") != 0 || f == nullptr) continue;
      if (lost) fprintf(f, "---- %zu lines dropped (queue full)\n", lost);
      for (const auto& line : batch) {
        fwrite(line.data(), 1, line.size(), f);
        fputc('\n', f);
      }
      fclose(f);
    }
  }

  void Add(std::string line) {
    {
      std::lock_guard<std::mutex> lock(mutex);
      Start();
      if (lines.size() >= kQueueLimit) {
        ++dropped;
        return;
      }
      lines.push_back(std::move(line));
    }
  }
};

Diag& D() {
  static Diag* d = new Diag();   // never destroyed: the writer thread outlives static destruction
  return *d;
}

std::string Win(HWND h) {
  if (h == nullptr) return "-";
  wchar_t cls[64] = L"?";
  ::GetClassNameW(h, cls, 64);   // reads the class from the window object, sends no message
  char buf[160];
  snprintf(buf, sizeof(buf), "%ls#%llx", cls, static_cast<unsigned long long>(reinterpret_cast<uintptr_t>(h)));
  return buf;
}

std::string Stamp() {
  SYSTEMTIME t;
  ::GetLocalTime(&t);
  char buf[64];
  snprintf(buf, sizeof(buf), "%02u:%02u:%02u.%03u t=%lu", t.wHour, t.wMinute, t.wSecond, t.wMilliseconds,
           ::GetCurrentThreadId());
  return buf;
}

std::string State() {
  return " cap=" + Win(::GetCapture()) + " foc=" + Win(::GetFocus()) + " fg=" + Win(::GetForegroundWindow()) +
         " lbtn=" + ((::GetKeyState(VK_LBUTTON) & 0x8000) ? "down" : "up") +
         " lbtn_sys=" + ((::GetAsyncKeyState(VK_LBUTTON) & 0x8000) ? "down" : "up");
}

const char* Name(UINT m) {
  switch (m) {
    case WM_LBUTTONDOWN: return "WM_LBUTTONDOWN";
    case WM_LBUTTONUP: return "WM_LBUTTONUP";
    case WM_LBUTTONDBLCLK: return "WM_LBUTTONDBLCLK";
    case WM_RBUTTONDOWN: return "WM_RBUTTONDOWN";
    case WM_RBUTTONUP: return "WM_RBUTTONUP";
    case WM_NCLBUTTONDOWN: return "WM_NCLBUTTONDOWN";
    case WM_NCLBUTTONUP: return "WM_NCLBUTTONUP";
    case WM_MOUSEACTIVATE: return "WM_MOUSEACTIVATE";
    case WM_ACTIVATE: return "WM_ACTIVATE";
    case WM_ACTIVATEAPP: return "WM_ACTIVATEAPP";
    case WM_SETFOCUS: return "WM_SETFOCUS";
    case WM_KILLFOCUS: return "WM_KILLFOCUS";
    case WM_CAPTURECHANGED: return "WM_CAPTURECHANGED";
    case WM_ENTERSIZEMOVE: return "WM_ENTERSIZEMOVE";
    case WM_EXITSIZEMOVE: return "WM_EXITSIZEMOVE";
    case WM_CANCELMODE: return "WM_CANCELMODE";
    case WM_SYSCOMMAND: return "WM_SYSCOMMAND";
    default: return nullptr;
  }
}

}  // namespace

bool MoInputDiagRelevant(UINT message) { return Name(message) != nullptr; }

void MoInputDiag(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam, LRESULT result) {
  const char* name = Name(message);
  if (name == nullptr) return;
  char extra[96] = "";
  switch (message) {
    case WM_SYSCOMMAND: {
      const UINT sc = static_cast<UINT>(wparam & 0xFFF0);
      if (sc != SC_MOVE && sc != SC_SIZE) return;   // only the move / size loop
      snprintf(extra, sizeof(extra), " %s side=%llu", sc == SC_MOVE ? "SC_MOVE" : "SC_SIZE",
               static_cast<unsigned long long>(wparam & 0xF));
      break;
    }
    case WM_ACTIVATE:
      snprintf(extra, sizeof(extra), " state=%u", static_cast<unsigned>(LOWORD(wparam)));
      break;
    case WM_ACTIVATEAPP:
      snprintf(extra, sizeof(extra), " active=%u", static_cast<unsigned>(wparam != 0));
      break;
    case WM_MOUSEACTIVATE:
      snprintf(extra, sizeof(extra), " hit=%d button=0x%x", static_cast<short>(LOWORD(lparam)),
               static_cast<unsigned>(HIWORD(lparam)));
      break;
    case WM_NCLBUTTONDOWN:
    case WM_NCLBUTTONUP:
      snprintf(extra, sizeof(extra), " hit=%llu", static_cast<unsigned long long>(wparam));
      break;
    default:
      break;
  }
  std::string line = Stamp() + " " + Win(hwnd) + " " + name + extra;
  if (message == WM_CAPTURECHANGED) line += " new=" + Win(reinterpret_cast<HWND>(lparam));
  if ((message == WM_SETFOCUS || message == WM_KILLFOCUS) && wparam != 0) {
    line += std::string(message == WM_SETFOCUS ? " from=" : " to=") + Win(reinterpret_cast<HWND>(wparam));
  }
  if (result != -1) line += " ret=" + std::to_string(static_cast<long long>(result));
  D().Add(line + State());
}

void MoInputDiagEvent(const char* what, HWND hwnd, bool with_state) {
  D().Add(Stamp() + " " + (hwnd ? Win(hwnd) + " " : std::string()) + "** " + what +
          (with_state ? State() : " (worker thread) fg=" + Win(::GetForegroundWindow())));
}

// ---- Press hooks (see mo_input_diag.h)
namespace {

std::atomic<HWND> g_press_host{nullptr};

bool PressHooksOff() {
  wchar_t v[4] = {};
  return ::GetEnvironmentVariableW(L"MODUO_NO_PRESS_HOOK", v, 4) > 0 && v[0] == L'1';
}

bool IsPress(WPARAM m) {
  switch (m) {
    case WM_LBUTTONDOWN: case WM_RBUTTONDOWN: case WM_MBUTTONDOWN: case WM_XBUTTONDOWN:
    case WM_LBUTTONDBLCLK: case WM_RBUTTONDBLCLK: case WM_MBUTTONDBLCLK: case WM_XBUTTONDBLCLK:
    case WM_NCLBUTTONDOWN: case WM_NCRBUTTONDOWN: case WM_NCMBUTTONDOWN: case WM_NCXBUTTONDOWN:
    case WM_NCLBUTTONDBLCLK: case WM_NCRBUTTONDBLCLK: case WM_NCMBUTTONDBLCLK: case WM_NCXBUTTONDBLCLK:
      return true;
    default:
      return false;
  }
}

const char* PressName(WPARAM m) {
  switch (m) {
    case WM_LBUTTONDOWN: return "left";
    case WM_RBUTTONDOWN: return "right";
    case WM_MBUTTONDOWN: return "middle";
    case WM_XBUTTONDOWN: return "x";
    case WM_LBUTTONDBLCLK: return "left-dbl";
    case WM_RBUTTONDBLCLK: return "right-dbl";
    case WM_NCLBUTTONDOWN: return "nc-left";
    case WM_NCRBUTTONDOWN: return "nc-right";
    case WM_NCLBUTTONDBLCLK: return "nc-left-dbl";
    default: return "other";
  }
}

// Moduo's window, its view, mpv's window: the three the rest of this log follows
bool IsOneOfTheThree(HWND h) {
  if (h == nullptr) return false;
  wchar_t cls[64] = L"";
  ::GetClassNameW(h, cls, 64);
  return wcscmp(cls, L"FLUTTER_RUNNER_WIN32_WINDOW") == 0 || wcscmp(cls, L"FLUTTERVIEW") == 0 || wcscmp(cls, L"mpv") == 0;
}

std::string Where(HWND h) {
  RECT r = {};
  ::GetWindowRect(h, &r);
  char buf[96];
  snprintf(buf, sizeof(buf), " %s %ld,%ld %ldx%ld", ::IsWindowVisible(h) ? "shown" : "hidden", r.left, r.top,
           r.right - r.left, r.bottom - r.top);
  return buf;
}

// Our threads (WH_MOUSE): a press this thread takes out of its queue. Runs on that thread: queue a line, nothing else.
LRESULT CALLBACK ThreadPressProc(int code, WPARAM wparam, LPARAM lparam) {
  if (code == HC_ACTION && IsPress(wparam)) {
    const auto* m = reinterpret_cast<const MOUSEHOOKSTRUCT*>(lparam);
    if (m != nullptr) {
      char extra[96];
      snprintf(extra, sizeof(extra), " hit=%u at %ld,%ld", m->wHitTestCode, m->pt.x, m->pt.y);
      D().Add(Stamp() + " ** press taken (" + PressName(wparam) + ") for " + Win(m->hwnd) + Where(m->hwnd) + extra +
              (IsOneOfTheThree(m->hwnd) ? "" : " OTHER"));
    }
  }
  return ::CallNextHookEx(nullptr, code, wparam, lparam);
}

// The primary button seen going down (nothing hooked: a diagnostics thread reads its state every 16 ms), only while
// Moduo is the foreground app and the cursor is inside Moduo's window rect; nothing at all otherwise. The window under
// the cursor is named only when it is ours; another process's is written as "another process", no class, no title.
void WatchPrimaryButton() {
  bool was_down = false;
  for (;;) {
    ::Sleep(16);
    const HWND host = g_press_host.load();
    if (host == nullptr || !::IsWindow(host)) return;
    const int vk = ::GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
    const bool down = (::GetAsyncKeyState(vk) & 0x8000) != 0;
    const bool went_down = down && !was_down;
    was_down = down;
    if (!went_down) continue;
    const HWND fg = ::GetForegroundWindow();
    DWORD fg_pid = 0;
    if (fg != nullptr) ::GetWindowThreadProcessId(fg, &fg_pid);
    if (fg_pid != ::GetCurrentProcessId()) continue;   // Moduo is not the foreground app
    POINT pt = {};
    RECT hr = {};
    if (!::GetCursorPos(&pt) || !::IsWindowVisible(host) || ::IsIconic(host) || !::GetWindowRect(host, &hr) ||
        !::PtInRect(&hr, pt)) {
      continue;   // not inside Moduo's window
    }
    // WindowFromPoint sends WM_NCHITTEST only to windows of the calling thread: this thread has none
    const HWND top = ::WindowFromPoint(pt);
    DWORD pid = 0;
    if (top != nullptr) ::GetWindowThreadProcessId(top, &pid);
    char at[64];
    snprintf(at, sizeof(at), " at %ld,%ld in Moduo's window", pt.x - hr.left, pt.y - hr.top);
    std::string under;
    if (top == nullptr) {
      under = "nothing";
    } else if (pid == ::GetCurrentProcessId()) {
      under = Win(top) + Where(top) + (IsOneOfTheThree(top) ? "" : " OTHER");
    } else {
      under = "another process";
    }
    D().Add(Stamp() + " ** primary button went down" + at + ", under the cursor " + under);
  }
}

}  // namespace

void MoPressHooksStart(HWND host) {
  static bool started = false;
  if (started || host == nullptr || PressHooksOff()) return;
  started = true;
  g_press_host = host;
  MoPressHookThread(::GetCurrentThreadId());
  std::thread(WatchPrimaryButton).detach();
  D().Add(Stamp() + " ** primary button watch on (Moduo in front, cursor in its window only)");
}

void MoPressHookThread(DWORD thread_id) {
  static std::mutex mu;
  static std::vector<DWORD> hooked;
  if (thread_id == 0 || PressHooksOff()) return;
  std::lock_guard<std::mutex> lock(mu);
  for (DWORD t : hooked) {
    if (t == thread_id) return;
  }
  // our own threads only: a thread of another process is never hooked
  HANDLE th = ::OpenThread(THREAD_QUERY_LIMITED_INFORMATION, FALSE, thread_id);
  const DWORD owner = th != nullptr ? ::GetProcessIdOfThread(th) : 0;
  if (th != nullptr) ::CloseHandle(th);
  if (owner != ::GetCurrentProcessId()) {
    D().Add(Stamp() + " ** press hook not set on t" + std::to_string(thread_id) + ": not a thread of Moduo's");
    return;
  }
  HHOOK hook = ::SetWindowsHookExW(WH_MOUSE, ThreadPressProc, nullptr, thread_id);
  if (hook != nullptr) hooked.push_back(thread_id);
  D().Add(Stamp() + " ** press hook on t" + std::to_string(thread_id) + (hook ? " on" : " could not be set"));
}
