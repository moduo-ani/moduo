// Input diagnostics (after expanding / collapsing the player, presses could stop doing anything until another app
// was switched to). Only the user meets that state, so the runner keeps a small log of where presses, activation, focus
// and capture went: <exe dir>\logs\input-diag.log (and input-diag.1.log; at most 2 MB together, the oldest dropped).
// On during development, no switch. No mouse moves, no keys, no window titles, no file names: class names and handles.
// Any thread may call these; the caller only queues a line, a background thread writes them.
#ifndef RUNNER_MO_INPUT_DIAG_H_
#define RUNNER_MO_INPUT_DIAG_H_

#include <windows.h>

// The window messages that are logged (presses and releases, mouse activation, activation, focus, capture, the
// system's move / size loop).
bool MoInputDiagRelevant(UINT message);

// One message seen by [hwnd]'s window procedure; [result] is what it answered (WM_MOUSEACTIVATE), or -1 when it is
// logged before it is handled.
void MoInputDiag(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam, LRESULT result = -1);

// One of our own steps (a drag or resize handed to Moduo's window, the foreground handed back, expand / collapse).
// [with_state] false on a worker thread: its own input state (capture, focus, button) says nothing about Moduo's, so
// the line carries only the system's foreground window.
void MoInputDiagEvent(const char* what, HWND hwnd = nullptr, bool with_state = true);

// Where presses land (some stretches in a user's log show no press at all in Moduo's three windows,
// others show presses that did nothing). Presses only (no moves, no keys, no titles); nothing system-wide is hooked:
// - a thread hook (WH_MOUSE) on our own threads only (the platform thread; mpv's window thread once it exists): each
//   press our thread takes out of its queue, with the window it is for (class, handle, shown, rect, hit test); one
//   that is not for Moduo's window, its view or mpv's window is marked OTHER;
// - a diagnostics thread reading the primary button's state every 16 ms: when it goes down while Moduo is the
//   foreground app and the cursor is inside Moduo's window rect (nothing is logged otherwise), the cursor position in
//   Moduo's window and the window under the cursor - named when it is ours, "another process" when it is not.
// MODUO_NO_PRESS_HOOK=1 turns both off.
// [host] Moduo's top-level window; call on the platform thread, once.
void MoPressHooksStart(HWND host);
// Hooks another thread of ours (mpv's window thread). Call on the platform thread (it owns the hook); once per thread.
void MoPressHookThread(DWORD thread_id);

#endif  // RUNNER_MO_INPUT_DIAG_H_
