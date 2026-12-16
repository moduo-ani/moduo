// moduo-thumb.exe：做缩略图用的无界面播放器。链接随包的 libmpv-2.dll，不另带 mpv.exe。
//
// 用法  moduo-thumb.exe [--选项=值 ...] [--] <文件或地址> ...
//   命令行上的 --名字=值 逐个设成 libmpv 的选项（--名字 等于 =yes，--no-名字 等于 名字=no），-- 后面的（以及不以 -- 开头的）
//   逐个 loadfile。两种用法：
//   - 进度条悬停缩略图：uosc 用的缩略图脚本 thumbfast 把它当 mpv 起（thumbfast 的选项 mpv_path），带 --idle、
//     --input-ipc-server=<命名管道>、--o=<原始 BGRA 文件> 等，之后从管道发命令；一直跑到收到 quit。
//   - 来源目录的视频截图：摩多带 --start、--frames=1、--o=<图片> 起它，截完一帧就退出。
//   不出声（ao=null）、不读 mpv 的配置和脚本、不响应按键；编码输出时没有视频窗口。优先级比正常低一档，不和播放抢 CPU。
//
// 跟着父进程走：起来时找到父进程（核对它比自己先起，防进程号被重用），父进程一退出（正常退出、崩溃、被结束）就叫 mpv 退出、
// 等它关上输出文件（最多 2 秒）后退出，并删掉输出文件（悬停缩略图的临时文件本来就该清，截图写到一半的也没用）；输出在父进程的临时目录里时连目录一起删。
// --idle 时输出是临时文件，正常退出（收到 quit）也删。
//
// 退出码：0 正常结束；1 参数或 libmpv 出错；2 文件打不开、或者要输出却没有写出文件；3 父进程不在了。
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <shellapi.h>
#include <tlhelp32.h>

#include <client.h>

#include <cstring>
#include <string>
#include <utility>
#include <vector>

namespace {

std::wstring g_out;        // --o 的输出文件
HANDLE g_parent = nullptr;
CRITICAL_SECTION g_lock;   // 管 g_mpv：父进程不在时 WatchParent 用它叫 mpv 退出
mpv_handle* g_mpv = nullptr;
bool g_mpv_created = false;
HANDLE g_done = nullptr;   // mpv 已经销毁、输出文件已经关上

std::string Utf8(const std::wstring& w) {
  const int len = ::WideCharToMultiByte(CP_UTF8, 0, w.c_str(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
  std::string out(len > 0 ? len : 0, '\0');
  if (len > 0) {
    ::WideCharToMultiByte(CP_UTF8, 0, w.c_str(), static_cast<int>(w.size()), out.data(), len, nullptr, nullptr);
  }
  return out;
}

std::wstring Wide(const std::string& s) {
  const int len = ::MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), nullptr, 0);
  std::wstring out(len > 0 ? len : 0, L'\0');
  if (len > 0) ::MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), out.data(), len);
  return out;
}

// 继承来的 stderr（有的话）。界面程序没有控制台，父进程不接就丢掉。
void Err(const std::string& s) {
  const HANDLE h = ::GetStdHandle(STD_ERROR_HANDLE);
  if (h == nullptr || h == INVALID_HANDLE_VALUE) return;
  const std::string line = "moduo-thumb: " + s + "\n";
  DWORD n = 0;
  ::WriteFile(h, line.data(), static_cast<DWORD>(line.size()), &n, nullptr);
}

ULONGLONG CreationTime(HANDLE process) {
  FILETIME c{}, e{}, k{}, u{};
  if (!::GetProcessTimes(process, &c, &e, &k, &u)) return 0;
  return (static_cast<ULONGLONG>(c.dwHighDateTime) << 32) | c.dwLowDateTime;
}

// 父进程的句柄（只要等它退出、查起来的时间）；找不到、或者号码已经被后起的进程占了，回 nullptr。
HANDLE OpenParent() {
  const DWORD self = ::GetCurrentProcessId();
  DWORD parent = 0;
  const HANDLE snap = ::CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snap == INVALID_HANDLE_VALUE) return nullptr;
  PROCESSENTRY32W pe{};
  pe.dwSize = sizeof(pe);
  for (BOOL ok = ::Process32FirstW(snap, &pe); ok; ok = ::Process32NextW(snap, &pe)) {
    if (pe.th32ProcessID == self) {
      parent = pe.th32ParentProcessID;
      break;
    }
  }
  ::CloseHandle(snap);
  if (parent == 0) return nullptr;
  const HANDLE h = ::OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, parent);
  if (h == nullptr) return nullptr;
  const ULONGLONG theirs = CreationTime(h), mine = CreationTime(::GetCurrentProcess());
  if (theirs == 0 || mine == 0 || theirs > mine || ::WaitForSingleObject(h, 0) == WAIT_OBJECT_0) {
    ::CloseHandle(h);
    return nullptr;
  }
  return h;
}

// 输出文件所在的目录名就是父进程号时（摩多给悬停缩略图开的 %TEMP%\moduo-thumb\<进程号>\），那是这个摩多的临时目录。
bool InParentTempDir() {
  const size_t slash = g_out.find_last_of(L"\\/");
  if (slash == std::wstring::npos) return false;
  const std::wstring dir = g_out.substr(0, slash);
  const size_t prev = dir.find_last_of(L"\\/");
  return dir.substr(prev == std::wstring::npos ? 0 : prev + 1) == std::to_wstring(::GetProcessId(g_parent));
}

std::wstring Parent(const std::wstring& path) { return path.substr(0, path.find_last_of(L"\\/")); }
std::wstring OutDir() { return Parent(g_out); }

// 删掉输出文件。parent_gone：摩多已经不在了，在摩多的临时目录里时把缩略图脚本由它派生的两个文件、这个目录、
// 以及空了的 moduo-thumb 目录一起删（里面还有别的就删不掉，留着，下次摩多启动时清）。摩多还在时只删输出文件：
// 脚本可能马上在同一个目录里再起一个。
void RemoveOutput(bool parent_gone) {
  if (g_out.empty()) return;
  ::DeleteFileW(g_out.c_str());
  if (!parent_gone || !InParentTempDir()) return;
  ::DeleteFileW((g_out + L".tmp").c_str());
  ::DeleteFileW((g_out + L".bgra").c_str());
  // 刚删的文件、目录在别的程序（杀毒、索引）还开着时会「待删除」一小会儿，上一级目录看着不空：各多试几次（最多约 0.2 秒）
  const auto gone = [](const std::wstring& dir) {   // 删掉了，或者已经不在了（另一个线程删的）
    if (::RemoveDirectoryW(dir.c_str())) return true;
    const DWORD e = ::GetLastError();
    return e == ERROR_FILE_NOT_FOUND || e == ERROR_PATH_NOT_FOUND;
  };
  bool dir_gone = false;
  for (int i = 0; i < 10 && !(dir_gone = gone(OutDir())); i++) ::Sleep(20);
  if (!dir_gone) return;
  for (int i = 0; i < 10 && !gone(Parent(OutDir())); i++) {
    if (::GetLastError() != ERROR_DIR_NOT_EMPTY) break;   // 别的错（没权限之类）不等
    ::Sleep(20);
  }
}

DWORD WINAPI WatchParent(LPVOID) {
  ::WaitForSingleObject(g_parent, INFINITE);
  // 先叫 mpv 退出、等它把输出文件关上（最多 2 秒）再删：直接删的话，mpv 收尾时可能又写一帧，把文件建回来
  ::EnterCriticalSection(&g_lock);
  const bool created = g_mpv_created;
  if (g_mpv != nullptr) {
    const char* quit[] = {"quit", nullptr};
    ::mpv_command_async(g_mpv, 0, quit);
  }
  ::LeaveCriticalSection(&g_lock);
  if (created) ::WaitForSingleObject(g_done, 2000);
  RemoveOutput(true);
  ::ExitProcess(3);
}

// 销毁 mpv（之后 WatchParent 不再碰它），通知 WatchParent 输出文件已经关上。
void Destroy(mpv_handle* mpv) {
  ::EnterCriticalSection(&g_lock);
  g_mpv = nullptr;
  ::LeaveCriticalSection(&g_lock);
  ::mpv_terminate_destroy(mpv);
  ::SetEvent(g_done);
}

bool Set(mpv_handle* mpv, const std::string& name, const std::string& value) {
  return ::mpv_set_option_string(mpv, name.c_str(), value.c_str()) >= 0;
}

// --名字=值 / --名字 / --no-名字（mpv 命令行的三种写法）设成选项。
bool SetFromArg(mpv_handle* mpv, const std::string& arg) {
  const size_t eq = arg.find('=');
  if (eq != std::string::npos) return Set(mpv, arg.substr(0, eq), arg.substr(eq + 1));
  if (arg.rfind("no-", 0) == 0 && Set(mpv, arg.substr(3), "no")) return true;
  return Set(mpv, arg, "yes") || Set(mpv, arg, "");
}

}  // namespace

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
  ::SetPriorityClass(::GetCurrentProcess(), BELOW_NORMAL_PRIORITY_CLASS);
  g_parent = OpenParent();
  if (g_parent == nullptr) return 3;
  int argc = 0;
  LPWSTR* argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) return 1;
  std::vector<std::string> options, files;
  bool rest = false, idle = false;
  for (int i = 1; i < argc; i++) {
    const std::string a = Utf8(argv[i]);
    if (rest || a.rfind("--", 0) != 0) {
      files.push_back(a);
    } else if (a == "--") {
      rest = true;
    } else {
      const std::string opt = a.substr(2);
      options.push_back(opt);
      const size_t eq = opt.find('=');
      const std::string name = opt.substr(0, eq), value = eq == std::string::npos ? "yes" : opt.substr(eq + 1);
      if (name == "o") g_out = Wide(value);
      if (name == "idle") idle = value != "no";
    }
  }
  ::LocalFree(argv);
  if (!g_out.empty()) {
    ::DeleteFileW(g_out.c_str());   // 上一次留下的旧图不能当成这一次的结果
    // 摩多的临时目录可能被上一个退出的 moduo-thumb 收掉了，补上
    if (InParentTempDir()) {
      ::CreateDirectoryW(Parent(OutDir()).c_str(), nullptr);
      ::CreateDirectoryW(OutDir().c_str(), nullptr);
    }
  }
  ::InitializeCriticalSection(&g_lock);
  g_done = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  const HANDLE watcher = ::CreateThread(nullptr, 0, WatchParent, nullptr, 0, nullptr);

  mpv_handle* mpv = ::mpv_create();
  if (mpv == nullptr) return 1;
  ::EnterCriticalSection(&g_lock);
  g_mpv = mpv;
  g_mpv_created = true;
  ::LeaveCriticalSection(&g_lock);
  // 默认：不读配置和脚本、不出声、不接按键；命令行上给了的照命令行
  for (const auto& kv : std::vector<std::pair<const char*, const char*>>{
           {"config", "no"}, {"load-scripts", "no"}, {"ytdl", "no"}, {"osc", "no"}, {"terminal", "no"}, {"ao", "null"},
           {"input-default-bindings", "no"}, {"input-vo-keyboard", "no"}, {"input-cursor", "no"}}) {
    Set(mpv, kv.first, kv.second);
  }
  int rc = 0;
  for (const auto& opt : options) {
    if (!SetFromArg(mpv, opt)) {
      Err("option not accepted: --" + opt);
      rc = 1;
    }
  }
  if (rc != 0 || ::mpv_initialize(mpv) < 0) {
    Destroy(mpv);
    return 1;
  }
  if (files.empty() && !idle) {   // 没有文件又不等命令：没事可做
    Destroy(mpv);
    return 1;
  }
  ::mpv_observe_property(mpv, 0, "idle-active", MPV_FORMAT_FLAG);
  bool first = true;
  for (const auto& f : files) {
    const char* cmd[] = {"loadfile", f.c_str(), first ? "replace" : "append-play", nullptr};
    ::mpv_command(mpv, cmd);
    first = false;
  }
  bool started = false;
  for (;;) {
    mpv_event* e = ::mpv_wait_event(mpv, -1);
    if (e->event_id == MPV_EVENT_SHUTDOWN) break;
    if (e->event_id == MPV_EVENT_START_FILE) started = true;
    if (e->event_id == MPV_EVENT_END_FILE) {
      const auto* end = static_cast<mpv_event_end_file*>(e->data);
      if (end != nullptr && end->reason == MPV_END_FILE_REASON_ERROR) rc = 2;
    }
    if (e->event_id == MPV_EVENT_PROPERTY_CHANGE && !idle && started) {
      const auto* p = static_cast<mpv_event_property*>(e->data);
      if (p != nullptr && p->format == MPV_FORMAT_FLAG && std::strcmp(p->name, "idle-active") == 0 &&
          *static_cast<int*>(p->data) != 0) {
        break;   // 不是 --idle：命令行上的文件都放完了
      }
    }
  }
  Destroy(mpv);
  if (::WaitForSingleObject(g_parent, 0) == WAIT_OBJECT_0) {   // 父进程不在了（WatchParent 叫的退出）：输出没用了
    // 由 WatchParent 一个线程删、结束进程（等它就不会回来）。两个线程一起删的话，先删完的结束进程，另一个可能刚删了
    // 目录、还没删上一级的 moduo-thumb 目录。
    if (watcher != nullptr) ::WaitForSingleObject(watcher, INFINITE);
    RemoveOutput(true);
    return 3;
  }
  if (idle) RemoveOutput(false);   // 悬停缩略图的原始帧是临时文件，退出时删
  if (!idle && !g_out.empty() && rc == 0) {
    WIN32_FILE_ATTRIBUTE_DATA fa{};
    if (!::GetFileAttributesExW(g_out.c_str(), GetFileExInfoStandard, &fa) || (fa.nFileSizeHigh == 0 && fa.nFileSizeLow == 0)) {
      rc = 2;
    }
  }
  return rc;
}
