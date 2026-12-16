#include "mo_window_snap.h"

#include <cmath>
#include <cstdlib>

namespace {

long long QpcNow() {
  LARGE_INTEGER c;
  ::QueryPerformanceCounter(&c);
  return c.QuadPart;
}

double QpcMs(long long ticks) {
  static const double per_ms = [] {
    LARGE_INTEGER f;
    ::QueryPerformanceFrequency(&f);
    return static_cast<double>(f.QuadPart) / 1000.0;
  }();
  return static_cast<double>(ticks) / per_ms;
}

// How far the visible content (the client area) is inside the window rect: the invisible resize borders.
RECT InsetsOf(HWND window) {
  RECT outer{}, client{};
  if (!::GetWindowRect(window, &outer) || !::GetClientRect(window, &client)) return RECT{};
  POINT tl{client.left, client.top}, br{client.right, client.bottom};
  ::ClientToScreen(window, &tl);
  ::ClientToScreen(window, &br);
  RECT in{tl.x - outer.left, tl.y - outer.top, outer.right - br.x, outer.bottom - br.y};
  // anything odd (a minimised or not yet laid out window): no insets
  if (in.left < 0 || in.top < 0 || in.right < 0 || in.bottom < 0 || in.left > 64 || in.top > 64 || in.right > 64 ||
      in.bottom > 64) {
    return RECT{};
  }
  return in;
}

}  // namespace

RECT MoSnapRect(const RECT& proposed, const RECT& insets, const RECT& work, int distance) {
  const LONG left = proposed.left + insets.left, right = proposed.right - insets.right;
  const LONG top = proposed.top + insets.top, bottom = proposed.bottom - insets.bottom;
  LONG dx = 0, dy = 0;
  if (std::labs(left - work.left) <= distance) {
    dx = work.left - left;
  } else if (std::labs(right - work.right) <= distance) {
    dx = work.right - right;
  }
  if (std::labs(top - work.top) <= distance) {
    dy = work.top - top;
  } else if (std::labs(bottom - work.bottom) <= distance) {
    dy = work.bottom - bottom;
  }
  RECT r = proposed;
  ::OffsetRect(&r, dx, dy);
  return r;
}

void MoWindowSnap::Begin(HWND window) {
  active_ = ::GetCursorPos(&cursor_start_) && ::GetWindowRect(window, &rect_start_);
  last_cursor_ = cursor_start_;
  last_qpc_ = QpcNow();
  speed_ = 0.0;
}

bool MoWindowSnap::Moving(HWND window, RECT* rect) {
  if (!active_ || rect == nullptr || ::IsZoomed(window) || ::IsIconic(window)) return false;
  POINT cursor{};
  if (!::GetCursorPos(&cursor)) return false;
  // the throw speed: the cursor's speed, smoothed over about 40 ms
  const long long now = QpcNow();
  const double ms = QpcMs(now - last_qpc_);
  if (ms > 0.0) {
    const double instant = std::hypot(static_cast<double>(cursor.x - last_cursor_.x),
                                      static_cast<double>(cursor.y - last_cursor_.y)) / ms;
    speed_ = ms >= 40.0 ? instant : speed_ + (instant - speed_) * (ms / 40.0);
  }
  last_cursor_ = cursor;
  last_qpc_ = now;
  // where the cursor puts the window, not where the last snap put it: the start rect moved with the cursor. A DPI change
  // between monitors or a restore from maximised changes the size: then Windows' rect is the base.
  RECT base = *rect;
  if (rect->right - rect->left == rect_start_.right - rect_start_.left &&
      rect->bottom - rect->top == rect_start_.bottom - rect_start_.top) {
    base = rect_start_;
    ::OffsetRect(&base, cursor.x - cursor_start_.x, cursor.y - cursor_start_.y);
  }
  const double scale = ::GetDpiForWindow(window) / 96.0;
  RECT out = base;
  if (speed_ <= kMoSnapFlingPxPerMs * scale) {
    MONITORINFO info{};
    info.cbSize = sizeof(info);
    const HMONITOR monitor = ::MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
    if (monitor != nullptr && ::GetMonitorInfoW(monitor, &info)) {
      out = MoSnapRect(base, InsetsOf(window), info.rcWork, static_cast<int>(std::lround(kMoSnapDistance * scale)));
    }
  }
  const bool snapped = !::EqualRect(&out, &base);
  *rect = out;
  return snapped;
}
