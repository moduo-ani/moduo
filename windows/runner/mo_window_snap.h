// Edge snapping while the main window is moved: dragged to a screen edge, the window sticks there like Steam or
// PotPlayer until it is dragged further. Mainstream behaviour:
// - within [kMoSnapDistance] px (scaled by the window's DPI) of an edge of the work area of the monitor under the cursor,
//   the window's visible edge sits on it;
// - dragging on past that distance leaves it (the position always comes from the cursor, so the stick holds only
//   while the cursor stays within the distance);
// - a fast throw (cursor faster than [kMoSnapFlingPxPerMs] px/ms at 96 DPI) goes straight through.
// Only the monitor work area, not other programs' windows. Done in the window's own WM_MOVING (no hooks); Windows' own
// snapping (drag to the top to maximise, to the sides for half the screen) goes by the cursor and is untouched.
#ifndef RUNNER_MO_WINDOW_SNAP_H_
#define RUNNER_MO_WINDOW_SNAP_H_

#include <windows.h>

constexpr int kMoSnapDistance = 15;          // px at 96 DPI
constexpr double kMoSnapFlingPxPerMs = 2.5;  // px per ms at 96 DPI

// Pure part (tested on its own): [proposed] is the window rect the move would give, [insets] how far the visible
// content is inside it (left, top, right, bottom: the invisible resize borders), [work] the work area, [distance] the
// snap distance in px. Returns the rect to use (the same size, moved so that a near visible edge lies on the work area's
// edge; left / top win when both sides are near).
RECT MoSnapRect(const RECT& proposed, const RECT& insets, const RECT& work, int distance);

// The move loop of one window: Begin on WM_ENTERSIZEMOVE, Moving on each WM_MOVING (changes *rect in place, returns
// true when it moved it), End on WM_EXITSIZEMOVE.
class MoWindowSnap {
 public:
  void Begin(HWND window);
  bool Moving(HWND window, RECT* rect);
  void End() { active_ = false; }

 private:
  bool active_ = false;
  POINT cursor_start_{};
  RECT rect_start_{};
  RECT insets_{};
  // the cursor a moment ago, for the throw speed
  POINT last_cursor_{};
  long long last_qpc_ = 0;
  double speed_ = 0.0;   // px per ms, smoothed
};

#endif  // RUNNER_MO_WINDOW_SNAP_H_
