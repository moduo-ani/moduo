// Refuses a few DLLs that other programs push into every process through a global window hook (e.g. RTSS,
// RivaTuner Statistics Server, gets RTSSHooks64.dll in that way and rewrites DXGI functions at run time; with mpv
// owning playback, resizing Moduo's window crashed inside such a rewritten function).
//
// A global hook's DLL is loaded by user32 in our process (its kernel callback calls LoadLibraryExW). Only user32's
// import of LoadLibraryExW is replaced: the replacement refuses the names on the list and passes everything else on
// unchanged; nothing else in the process is touched. Windows' extension point disable policy would also keep the hook
// out, but it cuts Flutter's IMM32 text input from the input methods (no Chinese input, real desktop).
// MODUO_MODULE_BLOCK=0 turns it off (for comparisons). Must run before the first window is made.
#include "module_block.h"

#include <windows.h>

#include <atomic>
#include <cwchar>

namespace {

using LoadLibraryExWFn = HMODULE(WINAPI*)(LPCWSTR, HANDLE, DWORD);
LoadLibraryExWFn g_real = nullptr;
std::atomic<long> g_refused{0};
std::atomic<long long> g_refused_max_ns{0};
std::atomic<unsigned long long> g_first_tick{0};   // GetTickCount64 of the first / last refusal
std::atomic<unsigned long long> g_last_tick{0};
wchar_t g_note[160] = L"module block: not installed";

const wchar_t* const kBlocked[] = {
    L"RTSSHooks64.dll",   // RivaTuner Statistics Server (MSI Afterburner's on-screen display)
};

bool IsBlocked(LPCWSTR path) {
  if (path == nullptr) return false;
  const wchar_t* base = path;
  for (const wchar_t* p = path; *p != L'\0'; ++p) {
    if (*p == L'\\' || *p == L'/') base = p + 1;
  }
  for (const wchar_t* name : kBlocked) {
    if (_wcsicmp(base, name) == 0) return true;
  }
  return false;
}

HMODULE WINAPI FilteredLoadLibraryExW(LPCWSTR name, HANDLE file, DWORD flags) {
  if (IsBlocked(name)) {
    LARGE_INTEGER t0, t1, f;
    ::QueryPerformanceCounter(&t0);
    g_refused.fetch_add(1);
    const unsigned long long now = ::GetTickCount64();
    unsigned long long zero = 0;
    g_first_tick.compare_exchange_strong(zero, now);
    g_last_tick.store(now);
    ::SetLastError(ERROR_ACCESS_DENIED);
    ::QueryPerformanceCounter(&t1);
    ::QueryPerformanceFrequency(&f);
    const long long ns = (t1.QuadPart - t0.QuadPart) * 1000000000LL / f.QuadPart;
    long long prev = g_refused_max_ns.load();
    while (ns > prev && !g_refused_max_ns.compare_exchange_weak(prev, ns)) {
    }
    return nullptr;
  }
  return g_real(name, file, flags);
}

// user32's import address table entry for LoadLibraryExW (whatever DLL it is imported from: api sets or kernelbase)
FARPROC* FindImport(HMODULE module, const char* function) {
  auto* base = reinterpret_cast<BYTE*>(module);
  auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(base);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE) return nullptr;
  auto* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(base + dos->e_lfanew);
  const IMAGE_DATA_DIRECTORY& dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
  if (dir.VirtualAddress == 0) return nullptr;
  for (auto* imp = reinterpret_cast<IMAGE_IMPORT_DESCRIPTOR*>(base + dir.VirtualAddress); imp->Name != 0; ++imp) {
    if (imp->OriginalFirstThunk == 0) continue;
    auto* names = reinterpret_cast<IMAGE_THUNK_DATA*>(base + imp->OriginalFirstThunk);
    auto* slots = reinterpret_cast<IMAGE_THUNK_DATA*>(base + imp->FirstThunk);
    for (; names->u1.AddressOfData != 0; ++names, ++slots) {
      if (IMAGE_SNAP_BY_ORDINAL(names->u1.Ordinal)) continue;
      auto* by_name = reinterpret_cast<IMAGE_IMPORT_BY_NAME*>(base + names->u1.AddressOfData);
      if (strcmp(reinterpret_cast<const char*>(by_name->Name), function) == 0) {
        return reinterpret_cast<FARPROC*>(&slots->u1.Function);
      }
    }
  }
  return nullptr;
}

}  // namespace

void InstallModuleBlock() {
  wchar_t value[8] = {};
  if (::GetEnvironmentVariableW(L"MODUO_MODULE_BLOCK", value, 8) > 0 && wcscmp(value, L"0") == 0) {
    wcscpy_s(g_note, L"module block: off (MODUO_MODULE_BLOCK=0)");
    return;
  }
  HMODULE user32 = ::GetModuleHandleW(L"user32.dll");
  if (user32 == nullptr) user32 = ::LoadLibraryW(L"user32.dll");
  FARPROC* slot = user32 != nullptr ? FindImport(user32, "LoadLibraryExW") : nullptr;
  if (slot == nullptr) {
    wcscpy_s(g_note, L"module block: UNAVAILABLE (user32 has no LoadLibraryExW import on this Windows; Moduo runs as usual, RTSS can get in)");
    return;
  }
  DWORD old = 0;
  if (!::VirtualProtect(slot, sizeof(*slot), PAGE_READWRITE, &old)) {
    swprintf_s(g_note, L"module block: UNAVAILABLE (VirtualProtect failed, error %lu; Moduo runs as usual, RTSS can get in)", ::GetLastError());
    return;
  }
  g_real = reinterpret_cast<LoadLibraryExWFn>(*slot);
  *slot = reinterpret_cast<FARPROC>(&FilteredLoadLibraryExW);
  ::VirtualProtect(slot, sizeof(*slot), old, &old);
  wcscpy_s(g_note, L"module block: on (user32 LoadLibraryExW; RTSSHooks64.dll)");
}

void ModuleBlockNote(wchar_t* out, size_t n) {
  const unsigned long long first = g_first_tick.load(), last = g_last_tick.load();
  swprintf_s(out, n, L"%ls, refused %ld load(s), longest %lld ns in Moduo's check, first..last %.1f s apart", g_note,
             g_refused.load(), g_refused_max_ns.load(), first ? (last - first) / 1000.0 : 0.0);
}
