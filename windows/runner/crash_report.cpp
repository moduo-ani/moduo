// Crash report (on by default; MODUO_CRASH_REPORT=0 turns it off). Everything stays on this computer, in
// <exe dir>\logs\, nothing is sent anywhere.
//
// - A vectored handler appends a line per access violation / illegal or privileged instruction / breakpoint to
//   logs\crash-<time>-<pid>.log (module + offset, the bytes at the address, a stack walked from the exception's
//   context): it sees them first-chance, also ones some code handles itself, so it only writes text (at most 20).
// - An unhandled-exception filter, installed after Flutter's engine started (which installs its own and keeps such
//   crashes out of Windows Error Reporting), writes a small minidump (stacks and thread list, no heap) next to it,
//   marks the log "fatal", then hands over to the previous filter. Only the newest 5 minidumps are kept.
// - Both, and logs\modules.log 15 s after start, list the modules that are neither Windows' own nor Moduo's
//   (overlays like RTSS, Steam, Discord, OBS, NVIDIA): once, resizing Moduo's window with mpv owning playback
//   crashed inside a dxgi function RTSS (RivaTuner Statistics Server) had hooked.
// - Next to them, logs\stuck.log: Moduo's window thread not handling its messages for 1.5 s (not a crash: Moduo
//   stops responding), with that thread's and mpv's window thread's stacks (windows_native_video.cpp, stuck detector).
#include "crash_report.h"

#include "module_block.h"

#include <windows.h>
#include <dbghelp.h>
#include <psapi.h>

#include <atomic>
#include <cstdio>
#include <cwchar>
#include <thread>

namespace {

wchar_t g_dir[MAX_PATH] = {};       // <exe dir>\logs
wchar_t g_exe_dir[MAX_PATH] = {};
wchar_t g_win_dir[MAX_PATH] = {};
wchar_t g_stem[MAX_PATH] = {};      // logs\crash-<time>-<pid>, made on the first entry
std::atomic<int> g_entries{0};
std::atomic<bool> g_dumped{false};
LPTOP_LEVEL_EXCEPTION_FILTER g_previous_filter = nullptr;
SRWLOCK g_lock = SRWLOCK_INIT;

void ModuleOf(DWORD64 addr, wchar_t* name, size_t n, DWORD64* offset) {
  HMODULE module = nullptr;
  if (::GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           reinterpret_cast<LPCWSTR>(addr), &module) &&
      module != nullptr) {
    wchar_t full[MAX_PATH] = {};
    ::GetModuleFileNameW(module, full, MAX_PATH);
    const wchar_t* base = wcsrchr(full, L'\\');
    wcsncpy_s(name, n, base != nullptr ? base + 1 : full, _TRUNCATE);
    *offset = addr - reinterpret_cast<DWORD64>(module);
  } else {
    wcsncpy_s(name, n, L"?", _TRUNCATE);
    *offset = addr;
  }
}

bool StartsWithNoCase(const wchar_t* s, const wchar_t* prefix) {
  const size_t n = wcslen(prefix);
  return n > 0 && _wcsnicmp(s, prefix, n) == 0 && (s[n] == L'\\' || s[n] == L'\0');
}

// Modules that are neither under Windows' folder nor next to Moduo.exe.
void WriteForeignModules(FILE* f) {
  HMODULE mods[1024];
  DWORD need = 0;
  if (!::EnumProcessModulesEx(::GetCurrentProcess(), mods, sizeof(mods), &need, LIST_MODULES_ALL)) return;
  const DWORD count = need / sizeof(HMODULE) < 1024 ? need / sizeof(HMODULE) : 1024;
  int listed = 0;
  fwprintf(f, L"modules from elsewhere (not Windows', not Moduo's):\n");
  for (DWORD i = 0; i < count; ++i) {
    wchar_t path[MAX_PATH] = {};
    if (::GetModuleFileNameW(mods[i], path, MAX_PATH) == 0) continue;
    if (StartsWithNoCase(path, g_win_dir) || StartsWithNoCase(path, g_exe_dir)) continue;
    fwprintf(f, L"  %ls\n", path);
    ++listed;
  }
  if (listed == 0) fwprintf(f, L"  (none)\n");
}

// The stack from the exception's context (x64 unwind data; modules without it: return address at [rsp]).
void WriteStack(FILE* f, const CONTEXT& start) {
  CONTEXT ctx = start;
  __try {
    for (int i = 0; i < 48 && ctx.Rip != 0; ++i) {
      wchar_t name[MAX_PATH];
      DWORD64 offset = 0;
      ModuleOf(ctx.Rip, name, MAX_PATH, &offset);
      fwprintf(f, L"  #%02d %ls+0x%llx\n", i, name, offset);
      DWORD64 image_base = 0;
      PRUNTIME_FUNCTION fe = ::RtlLookupFunctionEntry(ctx.Rip, &image_base, nullptr);
      if (fe == nullptr) {
        ctx.Rip = *reinterpret_cast<DWORD64*>(ctx.Rsp);
        ctx.Rsp += 8;
        continue;
      }
      PVOID handler_data = nullptr;
      DWORD64 establisher = 0;
      ::RtlVirtualUnwind(UNW_FLAG_NHANDLER, image_base, ctx.Rip, fe, &ctx, &handler_data, &establisher, nullptr);
    }
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    fwprintf(f, L"  (stack walk stopped: bad frame)\n");
  }
}

void WriteBytes(FILE* f, DWORD64 addr) {
  __try {
    const unsigned char* p = reinterpret_cast<const unsigned char*>(addr);
    fwprintf(f, L"bytes at address:");
    for (int i = 0; i < 16; ++i) fwprintf(f, L" %02x", p[i]);
    fwprintf(f, L"\n");
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    fwprintf(f, L"bytes at address: (unreadable)\n");
  }
}

bool Watched(DWORD code) {
  return code == EXCEPTION_ACCESS_VIOLATION || code == EXCEPTION_ILLEGAL_INSTRUCTION ||
         code == EXCEPTION_PRIV_INSTRUCTION || code == EXCEPTION_BREAKPOINT || code == EXCEPTION_STACK_OVERFLOW;
}

// Appends one entry to this run's crash log (makes the file, with the foreign modules, on the first entry).
void AppendEntry(EXCEPTION_POINTERS* ep, const wchar_t* kind) {
  AcquireSRWLockExclusive(&g_lock);
  const int entry = g_entries.fetch_add(1);
  if (entry == 0) {
    SYSTEMTIME st;
    ::GetLocalTime(&st);
    swprintf_s(g_stem, L"%ls\\crash-%04u%02u%02u-%02u%02u%02u-%lu", g_dir, st.wYear, st.wMonth, st.wDay, st.wHour,
               st.wMinute, st.wSecond, ::GetCurrentProcessId());
  }
  wchar_t log_path[MAX_PATH];
  swprintf_s(log_path, L"%ls.log", g_stem);
  FILE* f = nullptr;
  if (_wfopen_s(&f, log_path, L"a") == 0 && f != nullptr) {
    if (entry == 0) {
      wchar_t note[256];
      ModuleBlockNote(note, 256);
      fwprintf(f, L"%ls\n", note);
      WriteForeignModules(f);
    }
    const DWORD code = ep->ExceptionRecord->ExceptionCode;
    const DWORD64 addr = reinterpret_cast<DWORD64>(ep->ExceptionRecord->ExceptionAddress);
    wchar_t name[MAX_PATH];
    DWORD64 offset = 0;
    ModuleOf(addr, name, MAX_PATH, &offset);
    SYSTEMTIME now;
    ::GetLocalTime(&now);
    fwprintf(f, L"[%02u:%02u:%02u.%03u] %ls: exception 0x%08lx at %ls+0x%llx (0x%llx), thread %lu\n", now.wHour,
             now.wMinute, now.wSecond, now.wMilliseconds, kind, code, name, offset, addr, ::GetCurrentThreadId());
    if (code == EXCEPTION_ACCESS_VIOLATION && ep->ExceptionRecord->NumberParameters >= 2) {
      const ULONG_PTR how = ep->ExceptionRecord->ExceptionInformation[0];
      fwprintf(f, L"access: %ls 0x%llx\n", how == 0 ? L"read" : how == 8 ? L"execute" : L"write",
               static_cast<unsigned long long>(ep->ExceptionRecord->ExceptionInformation[1]));
    }
    if (code != EXCEPTION_STACK_OVERFLOW) {
      WriteBytes(f, addr);
      fwprintf(f, L"stack:\n");
      WriteStack(f, *ep->ContextRecord);
    }
    fclose(f);
  }
  ReleaseSRWLockExclusive(&g_lock);
}

LONG CALLBACK OnException(EXCEPTION_POINTERS* ep) {
  if (!Watched(ep->ExceptionRecord->ExceptionCode)) return EXCEPTION_CONTINUE_SEARCH;
  // an exception inside this handler (the stack walk reads memory) comes here again: let it go
  static thread_local bool in_handler = false;
  if (in_handler || g_entries.load() >= 20) return EXCEPTION_CONTINUE_SEARCH;
  in_handler = true;
  AppendEntry(ep, L"seen");
  in_handler = false;
  return EXCEPTION_CONTINUE_SEARCH;
}

// Keeps the newest `keep` files matching logs\crash-*.dmp (names sort by time).
void PruneDumps(int keep) {
  wchar_t pattern[MAX_PATH];
  swprintf_s(pattern, L"%ls\\crash-*.dmp", g_dir);
  WIN32_FIND_DATAW fd;
  HANDLE h = ::FindFirstFileW(pattern, &fd);
  if (h == INVALID_HANDLE_VALUE) return;
  static wchar_t names[64][MAX_PATH];   // not on the stack: the filter may run after a stack overflow
  int n = 0;
  do {
    if (n < 64) wcscpy_s(names[n++], fd.cFileName);
  } while (::FindNextFileW(h, &fd));
  ::FindClose(h);
  for (int i = 0; i < n; ++i)   // a few names: simple sort
    for (int j = i + 1; j < n; ++j)
      if (wcscmp(names[j], names[i]) < 0) {
        wchar_t t[MAX_PATH];
        wcscpy_s(t, names[i]);
        wcscpy_s(names[i], names[j]);
        wcscpy_s(names[j], t);
      }
  for (int i = 0; i + keep < n; ++i) {
    wchar_t path[MAX_PATH];
    swprintf_s(path, L"%ls\\%ls", g_dir, names[i]);
    ::DeleteFileW(path);
  }
}

LONG WINAPI OnUnhandled(EXCEPTION_POINTERS* ep) {
  if (!g_dumped.exchange(true)) {
    AppendEntry(ep, L"fatal");
    using MiniDumpWriteDumpFn = BOOL(WINAPI*)(HANDLE, DWORD, HANDLE, MINIDUMP_TYPE, PMINIDUMP_EXCEPTION_INFORMATION,
                                              PMINIDUMP_USER_STREAM_INFORMATION, PMINIDUMP_CALLBACK_INFORMATION);
    HMODULE dbghelp = ::LoadLibraryW(L"dbghelp.dll");
    auto write_dump =
        dbghelp != nullptr ? reinterpret_cast<MiniDumpWriteDumpFn>(::GetProcAddress(dbghelp, "MiniDumpWriteDump"))
                           : nullptr;
    if (write_dump != nullptr) {
      PruneDumps(4);
      wchar_t dump_path[MAX_PATH];
      swprintf_s(dump_path, L"%ls.dmp", g_stem);
      HANDLE file =
          ::CreateFileW(dump_path, GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
      if (file != INVALID_HANDLE_VALUE) {
        MINIDUMP_EXCEPTION_INFORMATION info{::GetCurrentThreadId(), ep, FALSE};
        // small: stacks, threads, module list; no heap (no user data)
        write_dump(::GetCurrentProcess(), ::GetCurrentProcessId(), file,
                   static_cast<MINIDUMP_TYPE>(MiniDumpNormal | MiniDumpWithThreadInfo | MiniDumpWithUnloadedModules),
                   &info, nullptr, nullptr);
        ::CloseHandle(file);
      }
    }
  }
  return g_previous_filter != nullptr ? g_previous_filter(ep) : EXCEPTION_CONTINUE_SEARCH;
}

bool Enabled() {
  wchar_t value[8] = {};
  return !(::GetEnvironmentVariableW(L"MODUO_CRASH_REPORT", value, 8) > 0 && wcscmp(value, L"0") == 0);
}

}  // namespace

void InstallCrashReport() {
  if (!Enabled()) return;
  wchar_t exe[MAX_PATH] = {};
  ::GetModuleFileNameW(nullptr, exe, MAX_PATH);
  wchar_t* slash = wcsrchr(exe, L'\\');
  if (slash != nullptr) *slash = L'\0';
  wcscpy_s(g_exe_dir, exe);
  swprintf_s(g_dir, L"%ls\\logs", exe);
  ::GetWindowsDirectoryW(g_win_dir, MAX_PATH);
  ::CreateDirectoryW(g_dir, nullptr);
  ::AddVectoredExceptionHandler(1, OnException);
}

void InstallCrashFilterAndModuleLog() {
  if (!Enabled() || g_dir[0] == L'\0') return;
  g_previous_filter = ::SetUnhandledExceptionFilter(OnUnhandled);
  // overlays inject when the process makes its first D3D device: list the modules a little later
  std::thread([]() {
    ::Sleep(15000);
    wchar_t path[MAX_PATH];
    swprintf_s(path, L"%ls\\modules.log", g_dir);
    FILE* f = nullptr;
    if (_wfopen_s(&f, path, L"w") == 0 && f != nullptr) {
      SYSTEMTIME st;
      ::GetLocalTime(&st);
      fwprintf(f, L"%04u-%02u-%02u %02u:%02u:%02u pid %lu, 15 s after start\n", st.wYear, st.wMonth, st.wDay, st.wHour,
               st.wMinute, st.wSecond, ::GetCurrentProcessId());
      wchar_t note[256];
      ModuleBlockNote(note, 256);
      fwprintf(f, L"%ls\n", note);
      WriteForeignModules(f);
      fclose(f);
    }
    // the module block keeps refusing while Windows retries the hook's DLL: its count after 10 minutes
    ::Sleep(585000);
    if (_wfopen_s(&f, path, L"a") == 0 && f != nullptr) {
      wchar_t note[256];
      ModuleBlockNote(note, 256);
      fwprintf(f, L"10 min after start: %ls\n", note);
      fclose(f);
    }
  }).detach();
}
