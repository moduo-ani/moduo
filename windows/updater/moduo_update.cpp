// moduo-update.exe：摩多自己的更新程序（C/C++、只用 Win32、不带依赖；CRT 静态链接）。
//
// 用法一  moduo-update.exe quit --dir <程序目录> [--wait <秒，默认 120>] [--log <文件>]
//   请装在这个目录的摩多自己退出，然后等这个目录里的 Moduo.exe、qbittorrent-nox.exe 都退完。
//   - 走摩多自己的单实例通道：%TEMP%\moduo_instance*.json 里有本机端口和口令，发 {"quit":true}；摩多按托盘「退出」
//     那条流程走（先让下载器 app/shutdown，存好续传数据）。
//   - 只认装在这个目录的 Moduo.exe 和 qbittorrent-nox.exe（卸载程序 unins000.exe 也在这个目录里跑，不算）。
//   - 不结束任何进程，不用 Restart Manager。
//   - 安装、卸载时 Inno 把它解到 {tmp} 去跑（换掉原来隐藏运行的 PowerShell）。
//   退出码：0 没在跑或者都退了；1 等完还在跑；2 参数不对。
//
// 用法二  moduo-update.exe apply --dir <程序目录> --stage <暂存目录> [--wait-pid <摩多的进程号>]
//                                [--launch normal|verify|none] [--start-timeout <秒，默认 90>]
//   自动更新换文件（第 2 步）。摩多下载好、逐个校验过的文件在 <暂存目录>\files\ 下，要换哪些写在 <暂存目录>\plan.txt。
//   1. 等摩多（--wait-pid）和这个目录的下载器退完，最多 120 秒；等不到就什么都不换
//      （normal 时摩多已经退了、只剩下载器没退完的，把没换的摩多起回来）。
//   2. 再核对一遍暂存文件的大小和 sha256；有一个不对，整个更新不换。
//   3. 就地换：旧文件改名成 <名字>.old，新文件挪进来；只动 plan.txt 里的文件，dkp、Anime、logs、.update 一律不碰。
//      每换一个记一行到 .update\applied.txt（断电、出错时照它换回去）。中途出错就把换过的全部换回去。
//   4. --launch normal：起新的摩多（不带参数，和用户自己打开一样），它画好外壳后写 .update\started-<构建号>.txt；
//      --launch verify：「下次退出时更新」用，起新的摩多带 --moduo-update-verify（不显示窗口、不带下载器），
//      写完同一个标记就自己退出；
//      等标记最多 --start-timeout 秒。新的摩多在标记出现前就退出了（起不来）：把旧文件换回去，normal 时重新起旧的摩多。
//      过了时限进程还在、标记没出现：不结束它，只记下来。
//   5. 结果写 .update\result.txt（摩多启动时读一次、告诉用户，读完删）：换好以后、起新版之前先写 ok（新版起来正好读到），
//      新版起不来、换回旧版时改成 fail。.old 由新的摩多跑稳以后自己删。
//   日志：<程序目录>\.update\update.log（不写 logs\）。
//   退出码：0 换好了（或 none 时换完）；3 等不到摩多退出；4 暂存文件没通过核对；5 换文件出错（已换回）；
//          6 新版起不来（已换回）；7 新版在跑但没等到标记；2 参数不对。
//
// plan.txt（UTF-8，一行一项，Tab 分隔）：
//   moduo-update-plan<TAB>1
//   from<TAB><版本><TAB><构建号>
//   to<TAB><版本><TAB><构建号>
//   file<TAB><大小><TAB><sha256 小写十六进制><TAB><相对路径，/ 分隔>
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <bcrypt.h>
#include <shellapi.h>
#include <tlhelp32.h>

#include <string>
#include <vector>

namespace {

// ---------------------------------------------------------------------------------------------------------------
// 字符串
// ---------------------------------------------------------------------------------------------------------------

std::wstring Widen(const std::string& s) {
  if (s.empty()) return std::wstring();
  const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
  std::wstring w(static_cast<size_t>(n), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &w[0], n);
  return w;
}

std::string Narrow(const std::wstring& w) {
  if (w.empty()) return std::string();
  const int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
  std::string s(static_cast<size_t>(n), '\0');
  WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), &s[0], n, nullptr, nullptr);
  return s;
}

bool StartsWithI(const std::wstring& s, const std::wstring& prefix) {
  if (s.size() < prefix.size()) return false;
  return CompareStringOrdinal(s.data(), static_cast<int>(prefix.size()), prefix.data(),
                              static_cast<int>(prefix.size()), TRUE) == CSTR_EQUAL;
}

bool EqualsI(const std::wstring& a, const std::wstring& b) {
  return CompareStringOrdinal(a.data(), static_cast<int>(a.size()), b.data(), static_cast<int>(b.size()), TRUE) ==
         CSTR_EQUAL;
}

std::vector<std::string> SplitTabs(const std::string& line) {
  std::vector<std::string> out;
  size_t start = 0;
  for (;;) {
    const size_t t = line.find('\t', start);
    if (t == std::string::npos) {
      out.push_back(line.substr(start));
      return out;
    }
    out.push_back(line.substr(start, t - start));
    start = t + 1;
  }
}

std::wstring ErrText(DWORD e) { return std::to_wstring(e); }

// ---------------------------------------------------------------------------------------------------------------
// 日志
// ---------------------------------------------------------------------------------------------------------------

std::wstring g_log;

void Log(const std::wstring& msg) {
  if (g_log.empty()) return;
  SYSTEMTIME t;
  GetLocalTime(&t);
  wchar_t stamp[64];
  wsprintfW(stamp, L"%04d-%02d-%02d %02d:%02d:%02d.%03d ", t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond,
            t.wMilliseconds);
  const std::string line = Narrow(std::wstring(stamp) + msg) + "\r\n";
  HANDLE h = CreateFileW(g_log.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS,
                         FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) return;
  DWORD written = 0;
  WriteFile(h, line.data(), static_cast<DWORD>(line.size()), &written, nullptr);
  CloseHandle(h);
}

// ---------------------------------------------------------------------------------------------------------------
// 文件
// ---------------------------------------------------------------------------------------------------------------

bool Exists(const std::wstring& p) { return GetFileAttributesW(p.c_str()) != INVALID_FILE_ATTRIBUTES; }

bool IsFile(const std::wstring& p) {
  const DWORD a = GetFileAttributesW(p.c_str());
  return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

bool ReadAll(const std::wstring& p, std::string* out) {
  HANDLE h = CreateFileW(p.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                         OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) return false;
  LARGE_INTEGER size;
  if (!GetFileSizeEx(h, &size) || size.QuadPart > 16 * 1024 * 1024) {
    CloseHandle(h);
    return false;
  }
  out->assign(static_cast<size_t>(size.QuadPart), '\0');
  DWORD got = 0;
  const BOOL ok = size.QuadPart == 0 ||
                  (ReadFile(h, &(*out)[0], static_cast<DWORD>(size.QuadPart), &got, nullptr) && got == size.QuadPart);
  CloseHandle(h);
  return ok != FALSE;
}

// 先写临时文件、刷盘，再换名替换（写一半断电也不会留下半个文件）。
bool WriteAllAtomic(const std::wstring& p, const std::string& data) {
  const std::wstring tmp = p + L".tmp";
  HANDLE h = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) return false;
  DWORD written = 0;
  const BOOL ok = WriteFile(h, data.data(), static_cast<DWORD>(data.size()), &written, nullptr) &&
                  written == data.size() && FlushFileBuffers(h);
  CloseHandle(h);
  if (!ok) return false;
  return MoveFileExW(tmp.c_str(), p.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) != FALSE;
}

bool AppendLine(const std::wstring& p, const std::string& line) {
  HANDLE h = CreateFileW(p.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ, nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL,
                         nullptr);
  if (h == INVALID_HANDLE_VALUE) return false;
  const std::string data = line + "\n";
  DWORD written = 0;
  const BOOL ok = WriteFile(h, data.data(), static_cast<DWORD>(data.size()), &written, nullptr) &&
                  written == data.size() && FlushFileBuffers(h);
  CloseHandle(h);
  return ok != FALSE;
}

std::vector<std::string> Lines(const std::string& text) {
  std::vector<std::string> out;
  size_t start = 0;
  while (start < text.size()) {
    size_t e = text.find('\n', start);
    if (e == std::string::npos) e = text.size();
    std::string line = text.substr(start, e - start);
    if (!line.empty() && line.back() == '\r') line.pop_back();
    if (!line.empty()) out.push_back(line);
    start = e + 1;
  }
  return out;
}

std::wstring Parent(const std::wstring& p) {
  const size_t i = p.find_last_of(L"\\/");
  return i == std::wstring::npos ? std::wstring() : p.substr(0, i);
}

bool EnsureDir(const std::wstring& dir) {
  if (dir.empty()) return true;
  const DWORD a = GetFileAttributesW(dir.c_str());
  if (a != INVALID_FILE_ATTRIBUTES) return (a & FILE_ATTRIBUTE_DIRECTORY) != 0;
  if (!EnsureDir(Parent(dir))) return false;
  return CreateDirectoryW(dir.c_str(), nullptr) || GetLastError() == ERROR_ALREADY_EXISTS;
}

bool Move(const std::wstring& from, const std::wstring& to) {
  if (!EnsureDir(Parent(to))) return false;
  return MoveFileExW(from.c_str(), to.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH |
                                                   MOVEFILE_COPY_ALLOWED) != FALSE;
}

// 目录的完整长路径，末尾带一个反斜杠，用来比较进程路径。
std::wstring DirKey(const std::wstring& dir) {
  std::wstring d = dir;
  for (auto& c : d) {
    if (c == L'/') c = L'\\';
  }
  wchar_t buf[4096];
  DWORD n = GetFullPathNameW(d.c_str(), 4096, buf, nullptr);
  if (n > 0 && n < 4096) d.assign(buf, n);
  n = GetLongPathNameW(d.c_str(), buf, 4096);
  if (n > 0 && n < 4096) d.assign(buf, n);
  while (!d.empty() && d.back() == L'\\') d.pop_back();
  return d + L"\\";
}

// sha256（Windows 自带的 CNG），小写十六进制；读不了返回空。
std::string Sha256File(const std::wstring& p, unsigned long long* size_out) {
  HANDLE h = CreateFileW(p.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                         FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
  if (h == INVALID_HANDLE_VALUE) return std::string();
  BCRYPT_ALG_HANDLE alg = nullptr;
  BCRYPT_HASH_HANDLE hash = nullptr;
  std::string hex;
  unsigned long long total = 0;
  if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) == 0 &&
      BCryptCreateHash(alg, &hash, nullptr, 0, nullptr, 0, 0) == 0) {
    std::vector<unsigned char> buf(1 << 20);
    bool ok = true;
    for (;;) {
      DWORD got = 0;
      if (!ReadFile(h, buf.data(), static_cast<DWORD>(buf.size()), &got, nullptr)) {
        ok = false;
        break;
      }
      if (got == 0) break;
      total += got;
      if (BCryptHashData(hash, buf.data(), got, 0) != 0) {
        ok = false;
        break;
      }
    }
    unsigned char digest[32];
    if (ok && BCryptFinishHash(hash, digest, 32, 0) == 0) {
      static const char kHex[] = "0123456789abcdef";
      for (unsigned char b : digest) {
        hex.push_back(kHex[b >> 4]);
        hex.push_back(kHex[b & 15]);
      }
    }
  }
  if (hash) BCryptDestroyHash(hash);
  if (alg) BCryptCloseAlgorithmProvider(alg, 0);
  CloseHandle(h);
  if (size_out) *size_out = total;
  return hex;
}

// ---------------------------------------------------------------------------------------------------------------
// 进程
// ---------------------------------------------------------------------------------------------------------------

std::wstring ProcessPath(DWORD pid) {
  HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!h) return std::wstring();
  wchar_t buf[4096];
  DWORD n = 4096;
  std::wstring out;
  if (QueryFullProcessImageNameW(h, 0, buf, &n)) out.assign(buf, n);
  CloseHandle(h);
  return out;
}

// 装在 root（末尾带反斜杠）里、正在跑的 Moduo.exe 和 qbittorrent-nox.exe 的进程号。
std::vector<DWORD> OursRunning(const std::wstring& root) {
  std::vector<DWORD> out;
  HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snap == INVALID_HANDLE_VALUE) return out;
  PROCESSENTRY32W pe;
  pe.dwSize = sizeof(pe);
  for (BOOL ok = Process32FirstW(snap, &pe); ok; ok = Process32NextW(snap, &pe)) {
    const std::wstring name = pe.szExeFile;
    if (!EqualsI(name, L"Moduo.exe") && !EqualsI(name, L"qbittorrent-nox.exe")) continue;
    const std::wstring path = ProcessPath(pe.th32ProcessID);
    if (!path.empty() && StartsWithI(path, root)) out.push_back(pe.th32ProcessID);
  }
  CloseHandle(snap);
  return out;
}

// 等这个目录里的摩多和下载器都退完；到点还在返回 false。
bool WaitOursGone(const std::wstring& root, ULONGLONG deadline) {
  for (;;) {
    if (OursRunning(root).empty()) return true;
    if (GetTickCount64() >= deadline) return false;
    Sleep(500);
  }
}

// ---------------------------------------------------------------------------------------------------------------
// 单实例通道：%TEMP%\moduo_instance*.json，只有一层的 JSON
// ---------------------------------------------------------------------------------------------------------------

struct InstanceInfo {
  std::string app;
  std::string token;
  long long version = -1;
  long long port = 0;
  long long pid = 0;
};

void SkipWs(const std::string& s, size_t& i) {
  while (i < s.size() && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n')) ++i;
}

void PutUtf8(std::string* out, unsigned cp) {
  if (cp < 0x80) {
    out->push_back(static_cast<char>(cp));
  } else if (cp < 0x800) {
    out->push_back(static_cast<char>(0xC0 | (cp >> 6)));
    out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
  } else {
    out->push_back(static_cast<char>(0xE0 | (cp >> 12)));
    out->push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
    out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
  }
}

bool JsonString(const std::string& s, size_t& i, std::string* out) {
  if (i >= s.size() || s[i] != '"') return false;
  ++i;
  while (i < s.size()) {
    const char c = s[i++];
    if (c == '"') return true;
    if (c != '\\') {
      out->push_back(c);
      continue;
    }
    if (i >= s.size()) return false;
    const char e = s[i++];
    switch (e) {
      case 'b': out->push_back('\b'); break;
      case 'f': out->push_back('\f'); break;
      case 'n': out->push_back('\n'); break;
      case 'r': out->push_back('\r'); break;
      case 't': out->push_back('\t'); break;
      case 'u': {
        if (i + 4 > s.size()) return false;
        unsigned cp = 0;
        for (int k = 0; k < 4; ++k) {
          const char h = s[i++];
          cp <<= 4;
          if (h >= '0' && h <= '9') cp |= static_cast<unsigned>(h - '0');
          else if (h >= 'a' && h <= 'f') cp |= static_cast<unsigned>(h - 'a' + 10);
          else if (h >= 'A' && h <= 'F') cp |= static_cast<unsigned>(h - 'A' + 10);
          else return false;
        }
        PutUtf8(out, cp);
        break;
      }
      default: out->push_back(e); break;
    }
  }
  return false;
}

bool ParseInstance(const std::string& s, InstanceInfo* info) {
  size_t i = 0;
  SkipWs(s, i);
  if (i >= s.size() || s[i] != '{') return false;
  ++i;
  for (;;) {
    SkipWs(s, i);
    if (i < s.size() && s[i] == '}') return true;
    std::string key;
    if (!JsonString(s, i, &key)) return false;
    SkipWs(s, i);
    if (i >= s.size() || s[i] != ':') return false;
    ++i;
    SkipWs(s, i);
    if (i >= s.size()) return false;
    if (s[i] == '"') {
      std::string v;
      if (!JsonString(s, i, &v)) return false;
      if (key == "app") info->app = v;
      else if (key == "token") info->token = v;
    } else if (s[i] == '-' || (s[i] >= '0' && s[i] <= '9')) {
      const size_t start = i;
      while (i < s.size() && (s[i] == '-' || s[i] == '+' || s[i] == '.' || s[i] == 'e' || s[i] == 'E' ||
                              (s[i] >= '0' && s[i] <= '9')))
        ++i;
      const long long v = _strtoi64(s.substr(start, i - start).c_str(), nullptr, 10);
      if (key == "version") info->version = v;
      else if (key == "port") info->port = v;
      else if (key == "pid") info->pid = v;
    } else if (s.compare(i, 4, "true") == 0 || s.compare(i, 4, "null") == 0) {
      i += 4;
    } else if (s.compare(i, 5, "false") == 0) {
      i += 5;
    } else {
      return false;   // 这个文件里不该有嵌套的对象、数组
    }
    SkipWs(s, i);
    if (i < s.size() && s[i] == ',') {
      ++i;
      continue;
    }
    if (i < s.size() && s[i] == '}') return true;
    return false;
  }
}

std::string JsonQuote(const std::string& v) {
  std::string out = "\"";
  for (const char c : v) {
    const unsigned char u = static_cast<unsigned char>(c);
    if (c == '"' || c == '\\') {
      out.push_back('\\');
      out.push_back(c);
    } else if (u < 0x20) {
      char buf[8];
      wsprintfA(buf, "\\u%04x", u);
      out += buf;
    } else {
      out.push_back(c);
    }
  }
  return out + "\"";
}

// 连 127.0.0.1:port 发一行「请退出」，等它回一行（最多 5 秒）。
bool SendQuit(const InstanceInfo& info) {
  WSADATA wsa;
  if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) return false;
  bool ok = false;
  SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (s != INVALID_SOCKET) {
    DWORD timeout = 5000;
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&timeout), sizeof(timeout));
    setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, reinterpret_cast<const char*>(&timeout), sizeof(timeout));
    sockaddr_in addr = {};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(static_cast<u_short>(info.port));
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (connect(s, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0) {
      const std::string msg = "{\"app\":" + JsonQuote(info.app) + ",\"version\":" + std::to_string(info.version) +
                              ",\"token\":" + JsonQuote(info.token) + ",\"quit\":true}\n";
      if (send(s, msg.data(), static_cast<int>(msg.size()), 0) == static_cast<int>(msg.size())) {
        std::string reply;
        char buf[256];
        for (;;) {
          const int n = recv(s, buf, sizeof(buf), 0);
          if (n <= 0) break;
          reply.append(buf, static_cast<size_t>(n));
          if (reply.find('\n') != std::string::npos) break;
        }
        ok = reply.rfind("OK", 0) == 0;
        Log(L"摩多回复：" + Widen(reply.substr(0, reply.find_first_of("\r\n"))));
      }
    } else {
      Log(L"连不上单实例端口 " + std::to_wstring(info.port));
    }
    closesocket(s);
  }
  WSACleanup();
  return ok;
}

// 给这个目录里在跑的摩多发「请退出」（可能有好几个测试配置的实例，各发一次）。
void AskToQuit(const std::wstring& root) {
  wchar_t tmp[MAX_PATH + 1];
  const DWORD n = GetTempPathW(MAX_PATH + 1, tmp);
  if (n == 0 || n > MAX_PATH) return;
  const std::wstring dir(tmp, n);
  const std::wstring exe = root + L"Moduo.exe";
  WIN32_FIND_DATAW fd;
  HANDLE f = FindFirstFileW((dir + L"moduo_instance*.json").c_str(), &fd);
  if (f == INVALID_HANDLE_VALUE) return;
  do {
    std::string text;
    InstanceInfo info;
    if (!ReadAll(dir + fd.cFileName, &text) || !ParseInstance(text, &info)) continue;
    if (info.app.rfind("moduo", 0) != 0 || info.port <= 0 || info.port > 65535 || info.pid <= 0) continue;
    const std::wstring path = ProcessPath(static_cast<DWORD>(info.pid));
    if (path.empty() || !EqualsI(path, exe)) continue;
    Log(L"请摩多退出：进程 " + std::to_wstring(info.pid) + L"（" + Widen(info.app) + L"）");
    SendQuit(info);
  } while (FindNextFileW(f, &fd));
  FindClose(f);
}

// ---------------------------------------------------------------------------------------------------------------
// quit
// ---------------------------------------------------------------------------------------------------------------

int RunQuit(const std::wstring& dir, int wait_seconds) {
  const std::wstring root = DirKey(dir);
  if (OursRunning(root).empty()) {
    Log(L"quit：" + root + L" 里没有在跑的摩多和下载器");
    return 0;
  }
  AskToQuit(root);
  const bool gone = WaitOursGone(root, GetTickCount64() + static_cast<ULONGLONG>(wait_seconds) * 1000);
  Log(gone ? L"quit：都退了" : L"quit：等完还在跑");
  return gone ? 0 : 1;
}

// ---------------------------------------------------------------------------------------------------------------
// apply
// ---------------------------------------------------------------------------------------------------------------

struct PlanFile {
  unsigned long long size = 0;
  std::string sha256;
  std::wstring rel;   // 反斜杠分隔
  std::string rel_utf8;
};

struct Plan {
  std::string from_version, from_build, to_version, to_build;
  std::vector<PlanFile> files;
};

// 相对路径能不能动：不能是绝对路径、不能有 .. 和冒号；第一段不能是 dkp、Anime、logs、.update；
// 下载器（qbittorrent-nox\）以后作为组件单独更新，这一步不换。
bool SafeRel(const std::wstring& rel) {
  if (rel.empty() || rel[0] == L'\\' || rel.find(L':') != std::wstring::npos) return false;
  size_t start = 0;
  bool first = true;
  for (;;) {
    const size_t e = rel.find(L'\\', start);
    const std::wstring seg = rel.substr(start, e == std::wstring::npos ? std::wstring::npos : e - start);
    if (seg.empty() || seg == L"." || seg == L"..") return false;
    if (first && (EqualsI(seg, L"dkp") || EqualsI(seg, L"Anime") || EqualsI(seg, L"logs") ||
                  EqualsI(seg, L".update") || EqualsI(seg, L"qbittorrent-nox")))
      return false;
    first = false;
    if (e == std::wstring::npos) return true;
    start = e + 1;
  }
}

bool LoadPlan(const std::wstring& path, Plan* plan, std::wstring* why) {
  std::string text;
  if (!ReadAll(path, &text)) {
    *why = L"读不了 plan.txt";
    return false;
  }
  const auto lines = Lines(text);
  if (lines.empty() || lines[0] != "moduo-update-plan\t1") {
    *why = L"plan.txt 格式不认识";
    return false;
  }
  for (size_t k = 1; k < lines.size(); ++k) {
    const auto f = SplitTabs(lines[k]);
    if (f[0] == "from" && f.size() == 3) {
      plan->from_version = f[1];
      plan->from_build = f[2];
    } else if (f[0] == "to" && f.size() == 3) {
      plan->to_version = f[1];
      plan->to_build = f[2];
    } else if (f[0] == "file" && f.size() == 4) {
      PlanFile pf;
      pf.size = _strtoui64(f[1].c_str(), nullptr, 10);
      pf.sha256 = f[2];
      pf.rel_utf8 = f[3];
      pf.rel = Widen(f[3]);
      for (auto& c : pf.rel) {
        if (c == L'/') c = L'\\';
      }
      if (pf.sha256.size() != 64 || !SafeRel(pf.rel)) {
        *why = L"plan.txt 里有不能动的路径：" + pf.rel;
        return false;
      }
      plan->files.push_back(pf);
    } else {
      *why = L"plan.txt 里有看不懂的行";
      return false;
    }
  }
  if (plan->to_build.empty() || plan->files.empty()) {
    *why = L"plan.txt 不完整";
    return false;
  }
  return true;
}

struct Ctx {
  std::wstring dir;     // 程序目录，末尾带反斜杠
  std::wstring upd;     // 程序目录下的 .update，末尾带反斜杠
  std::wstring stage;   // 暂存目录，末尾带反斜杠
  Plan plan;
};

void WriteResult(const Ctx& c, const std::string& status, const std::string& stage, const std::wstring& detail) {
  std::string line = status + "\t" + c.plan.to_version + "\t" + c.plan.to_build + "\t" + c.plan.from_version + "\t" +
                     c.plan.from_build;
  if (!stage.empty()) line += "\t" + stage + "\t" + Narrow(detail);
  WriteAllAtomic(c.upd + L"result.txt", line + "\n");
}

struct Swapped {
  bool had_old = false;
  std::wstring rel;
};

// 照 applied.txt 把换过的文件换回去（倒着来）：新文件挪回暂存目录，<名字>.old 改回原名。
bool Rollback(const Ctx& c) {
  std::string text;
  if (!ReadAll(c.upd + L"applied.txt", &text)) return true;
  std::vector<Swapped> list;
  for (const auto& line : Lines(text)) {
    const auto f = SplitTabs(line);
    if (f[0] != "swap" || f.size() != 3) continue;
    Swapped s;
    s.had_old = f[1] == "1";
    s.rel = Widen(f[2]);
    for (auto& ch : s.rel) {
      if (ch == L'/') ch = L'\\';
    }
    if (SafeRel(s.rel)) list.push_back(s);
  }
  bool all = true;
  for (auto it = list.rbegin(); it != list.rend(); ++it) {
    const std::wstring dst = c.dir + it->rel;
    const std::wstring old = dst + L".old";
    // 记了这一行、旧文件还没改名就断了：原来的文件还在原处，不用动
    if (it->had_old && !Exists(old)) continue;
    if (IsFile(dst) && !Move(dst, c.stage + L"files\\" + it->rel)) {
      Log(L"换回：挪不走新的 " + it->rel + L"（" + ErrText(GetLastError()) + L"）");
      all = false;
      continue;
    }
    if (it->had_old && !Move(old, dst)) {
      Log(L"换回：" + it->rel + L".old 改不回原名（" + ErrText(GetLastError()) + L"）");
      all = false;
    }
  }
  if (all) DeleteFileW((c.upd + L"applied.txt").c_str());
  Log(all ? L"已换回旧版本" : L"换回时有文件没换成，见上面");
  return all;
}

// 换文件。中途出错就把换过的全部换回去，返回 false。
bool Swap(const Ctx& c, std::wstring* why) {
  const std::wstring applied = c.upd + L"applied.txt";
  if (!WriteAllAtomic(applied, "moduo-update-applied\t1\nfrom\t" + c.plan.from_version + "\t" + c.plan.from_build +
                                   "\nto\t" + c.plan.to_version + "\t" + c.plan.to_build + "\n")) {
    *why = L"写不了 applied.txt（" + ErrText(GetLastError()) + L"）";
    return false;
  }
  for (const auto& f : c.plan.files) {
    const std::wstring dst = c.dir + f.rel;
    const std::wstring old = dst + L".old";
    const std::wstring src = c.stage + L"files\\" + f.rel;
    if (Exists(old) && !DeleteFileW(old.c_str())) {
      *why = L"删不掉上次留下的 " + f.rel + L".old（" + ErrText(GetLastError()) + L"）";
      Rollback(c);
      return false;
    }
    const bool had_old = IsFile(dst);
    // 先记再动：断在两步之间时，换回去的逻辑看到新文件不在、.old 在，照样能改回原名
    if (!AppendLine(applied, "swap\t" + std::string(had_old ? "1" : "0") + "\t" + f.rel_utf8)) {
      *why = L"写不了 applied.txt";
      Rollback(c);
      return false;
    }
    if (had_old && !MoveFileExW(dst.c_str(), old.c_str(), MOVEFILE_WRITE_THROUGH)) {
      *why = L"旧的 " + f.rel + L" 改不了名（" + ErrText(GetLastError()) + L"）";
      Rollback(c);
      return false;
    }
    if (!Move(src, dst)) {
      *why = L"新的 " + f.rel + L" 挪不进去（" + ErrText(GetLastError()) + L"）";
      Rollback(c);
      return false;
    }
    if (!had_old) AppendLine(c.upd + L"added.txt", f.rel_utf8);   // 卸载时照这个删更新新加的文件
  }
  AppendLine(applied, "done");
  return true;
}

std::wstring Env(const wchar_t* name) {
  wchar_t buf[2048];
  const DWORD n = GetEnvironmentVariableW(name, buf, 2048);
  return n > 0 && n < 2048 ? std::wstring(buf, n) : std::wstring();
}

bool LaunchModuo(const Ctx& c, const wchar_t* arg, PROCESS_INFORMATION* pi) {
  const std::wstring exe = c.dir + L"Moduo.exe";
  std::wstring cmd = L"\"" + exe + L"\"";
  if (arg && *arg) cmd += std::wstring(L" ") + arg;
  STARTUPINFOW si = {};
  si.cb = sizeof(si);
  // 只给测试用：测试配置（MODUO_PROFILE）下 MODUO_TEST_UPDATE_STDOUT 指一个文件，新起的摩多的输出接到那里（追加）
  HANDLE out = INVALID_HANDLE_VALUE;
  const std::wstring out_path = Env(L"MODUO_PROFILE").empty() ? std::wstring() : Env(L"MODUO_TEST_UPDATE_STDOUT");
  if (!out_path.empty()) {
    SECURITY_ATTRIBUTES sa = {sizeof(sa), nullptr, TRUE};
    out = CreateFileW(out_path.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_ALWAYS,
                      FILE_ATTRIBUTE_NORMAL, nullptr);
    if (out != INVALID_HANDLE_VALUE) {
      si.dwFlags = STARTF_USESTDHANDLES;
      si.hStdOutput = out;
      si.hStdError = out;
    }
  }
  std::vector<wchar_t> buf(cmd.begin(), cmd.end());
  buf.push_back(L'\0');
  const std::wstring cwd = c.dir.substr(0, c.dir.size() - 1);
  const BOOL ok = CreateProcessW(exe.c_str(), buf.data(), nullptr, nullptr, out != INVALID_HANDLE_VALUE, 0, nullptr,
                                 cwd.c_str(), &si, pi);
  const DWORD err = GetLastError();
  if (out != INVALID_HANDLE_VALUE) CloseHandle(out);
  if (!ok) {
    Log(L"起不了 " + exe + L"（" + ErrText(err) + L"）");
    return false;
  }
  Log(L"起了摩多 " + std::wstring(arg ? arg : L"") + L"，进程 " + std::to_wstring(pi->dwProcessId));
  return true;
}

int RunApply(const std::wstring& dir_in, const std::wstring& stage_in, DWORD wait_pid, const std::wstring& launch,
             int start_timeout) {
  Ctx c;
  c.dir = DirKey(dir_in);
  c.upd = c.dir + L".update\\";
  c.stage = DirKey(stage_in);
  EnsureDir(c.upd.substr(0, c.upd.size() - 1));
  g_log = c.upd + L"update.log";
  Log(L"apply：" + c.dir + L"，暂存 " + c.stage + L"，起法 " + launch);
  if (!StartsWithI(c.stage, c.upd)) {
    Log(L"暂存目录不在 .update 里，不换");
    return 2;
  }

  std::wstring why;
  if (!LoadPlan(c.stage + L"plan.txt", &c.plan, &why)) {
    Log(why);
    WriteResult(c, "fail", "verify", why);
    return 4;
  }
  Log(L"从 " + Widen(c.plan.from_version) + L"（" + Widen(c.plan.from_build) + L"）换到 " +
      Widen(c.plan.to_version) + L"（" + Widen(c.plan.to_build) + L"），" + std::to_wstring(c.plan.files.size()) +
      L" 个文件");

  // 1. 等摩多和下载器退完
  const ULONGLONG deadline = GetTickCount64() + 120 * 1000;
  if (wait_pid) {
    HANDLE h = OpenProcess(SYNCHRONIZE, FALSE, wait_pid);
    if (h) {
      const ULONGLONG now = GetTickCount64();
      WaitForSingleObject(h, now < deadline ? static_cast<DWORD>(deadline - now) : 0);
      CloseHandle(h);
    }
  }
  if (!WaitOursGone(c.dir, deadline)) {
    Log(L"等了 120 秒，摩多或下载器还在跑，不换");
    WriteResult(c, "fail", "busy", L"摩多或下载器没有退出");
    // 用户点的是「重启并更新」：摩多自己退了、只是下载器没退完时，把（没换的）摩多起回来
    bool moduo_left = false;
    for (const DWORD pid : OursRunning(c.dir)) {
      if (EqualsI(ProcessPath(pid), c.dir + L"Moduo.exe")) moduo_left = true;
    }
    if (launch == L"normal" && !moduo_left) {
      PROCESS_INFORMATION pi;
      if (LaunchModuo(c, L"", &pi)) {
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
      }
    }
    return 3;
  }
  Log(L"摩多和下载器都退了");

  // 上次换到一半断了（applied.txt 没有 done）：先换回去
  {
    std::string text;
    if (ReadAll(c.upd + L"applied.txt", &text)) {
      const auto lines = Lines(text);
      if (lines.empty() || lines.back() != "done") {
        Log(L"上次换到一半，先换回去");
        Rollback(c);
      } else {
        // 上次换好了、新版也起来了，只是 .old 还没删（新版没跑满时间就退了）：先删掉上次的 .old
        for (const auto& line : lines) {
          const auto f = SplitTabs(line);
          if (f[0] != "swap" || f.size() != 3 || f[1] != "1") continue;
          std::wstring rel = Widen(f[2]);
          for (auto& ch : rel) {
            if (ch == L'/') ch = L'\\';
          }
          if (SafeRel(rel)) DeleteFileW((c.dir + rel + L".old").c_str());
        }
        DeleteFileW((c.upd + L"applied.txt").c_str());
      }
    }
  }

  // 2. 再核对一遍暂存文件
  for (const auto& f : c.plan.files) {
    unsigned long long size = 0;
    const std::string sha = Sha256File(c.stage + L"files\\" + f.rel, &size);
    if (sha != f.sha256 || size != f.size) {
      why = L"暂存的 " + f.rel + L" 没通过核对";
      Log(why);
      WriteResult(c, "fail", "verify", why);
      if (launch == L"normal") {
        PROCESS_INFORMATION pi;
        if (LaunchModuo(c, L"", &pi)) {
          CloseHandle(pi.hThread);
          CloseHandle(pi.hProcess);
        }
      }
      return 4;
    }
  }
  Log(L"暂存文件都核对过了");

  // 3. 换
  const ULONGLONG t0 = GetTickCount64();
  if (!Swap(c, &why)) {
    Log(L"换文件出错，已换回：" + why);
    WriteResult(c, "fail", "swap", why);
    if (launch == L"normal") {
      PROCESS_INFORMATION pi;
      if (LaunchModuo(c, L"", &pi)) {
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
      }
    }
    return 5;
  }
  Log(L"换好了，用了 " + std::to_wstring(GetTickCount64() - t0) + L" 毫秒");
  // 先写「换好了」：新版起来时读（读完删）、告诉用户；新版起不来时下面改成 fail
  WriteResult(c, "ok", "", L"");
  if (launch == L"none") return 0;

  // 4. 起新版，等它写标记
  const std::wstring marker = c.upd + L"started-" + Widen(c.plan.to_build) + L".txt";
  DeleteFileW(marker.c_str());
  PROCESS_INFORMATION pi = {};
  const bool verify = launch == L"verify";
  bool started = LaunchModuo(c, verify ? L"--moduo-update-verify" : L"", &pi);
  DWORD exit_code = 0;
  bool exited = !started;
  if (started) {
    const ULONGLONG until = GetTickCount64() + static_cast<ULONGLONG>(start_timeout) * 1000;
    for (;;) {
      if (Exists(marker)) break;
      if (WaitForSingleObject(pi.hProcess, 250) == WAIT_OBJECT_0) {
        if (Exists(marker)) break;   // verify 模式写完标记就退出
        GetExitCodeProcess(pi.hProcess, &exit_code);
        exited = true;
        break;
      }
      if (GetTickCount64() >= until) break;
    }
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
  }
  if (Exists(marker)) {
    Log(L"新版起来了（标记 " + marker + L"）");
    return 0;
  }
  if (!exited) {
    Log(L"等了 " + std::to_wstring(start_timeout) + L" 秒，新版还在跑但没写标记；不结束它，留着新版");
    return 7;
  }
  // 起不来：换回旧版
  why = started ? L"新版启动后退出了（退出码 " + std::to_wstring(exit_code) + L"）" : L"新版起不了";
  Log(why + L"，换回旧版");
  Rollback(c);
  WriteResult(c, "fail", "start", why);
  if (!verify) {
    PROCESS_INFORMATION old = {};
    if (LaunchModuo(c, L"", &old)) {
      CloseHandle(old.hThread);
      CloseHandle(old.hProcess);
    }
  }
  return 6;
}

std::wstring Arg(int argc, wchar_t** argv, const wchar_t* name) {
  for (int i = 2; i + 1 < argc; ++i) {
    if (wcscmp(argv[i], name) == 0) return argv[i + 1];
  }
  return std::wstring();
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE, _In_opt_ HINSTANCE, _In_ wchar_t*, _In_ int) {
  int argc = 0;
  wchar_t** argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  if (!argv || argc < 2) return 2;
  const std::wstring mode = argv[1];
  const std::wstring dir = Arg(argc, argv, L"--dir");
  int rc = 2;
  if (mode == L"quit" && !dir.empty()) {
    g_log = Arg(argc, argv, L"--log");
    const std::wstring wait = Arg(argc, argv, L"--wait");
    const int seconds = wait.empty() ? 120 : _wtoi(wait.c_str());
    rc = RunQuit(dir, seconds > 0 ? seconds : 120);
  } else if (mode == L"apply" && !dir.empty()) {
    const std::wstring stage = Arg(argc, argv, L"--stage");
    const std::wstring pid = Arg(argc, argv, L"--wait-pid");
    std::wstring launch = Arg(argc, argv, L"--launch");
    if (launch.empty()) launch = L"normal";
    const std::wstring timeout = Arg(argc, argv, L"--start-timeout");
    const int start_timeout = timeout.empty() ? 90 : _wtoi(timeout.c_str());
    if (!stage.empty() && (launch == L"normal" || launch == L"verify" || launch == L"none")) {
      rc = RunApply(dir, stage, pid.empty() ? 0 : static_cast<DWORD>(_wtoi(pid.c_str())), launch,
                    start_timeout > 0 ? start_timeout : 90);
    }
  }
  LocalFree(argv);
  return rc;
}
