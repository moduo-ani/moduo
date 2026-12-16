#ifndef RUNNER_MODULE_BLOCK_H_
#define RUNNER_MODULE_BLOCK_H_

#include <cstddef>

// First thing in wWinMain, before any window: user32's LoadLibraryExW import refuses the DLLs on a short list (global
// window hook DLLs that crash Moduo, e.g. RTSS's RTSSHooks64.dll). See module_block.cpp.
void InstallModuleBlock();
// What happened, for logs\modules.log and crash logs ("module block: on ..., refused N load(s)").
void ModuleBlockNote(wchar_t* out, size_t n);

#endif  // RUNNER_MODULE_BLOCK_H_
