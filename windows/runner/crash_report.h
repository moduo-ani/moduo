#ifndef RUNNER_CRASH_REPORT_H_
#define RUNNER_CRASH_REPORT_H_

// Crash report, on by default (MODUO_CRASH_REPORT=0: off), written to <exe dir>\logs\ only (see crash_report.cpp).
// First thing in wWinMain: the vectored handler (text entries for access violations, illegal instructions...).
void InstallCrashReport();
// After the Flutter engine started: the unhandled-exception filter (small minidump, newest 5 kept) and
// logs\modules.log 15 s later (modules that are neither Windows' nor Moduo's, e.g. overlays).
void InstallCrashFilterAndModuleLog();

#endif  // RUNNER_CRASH_REPORT_H_
