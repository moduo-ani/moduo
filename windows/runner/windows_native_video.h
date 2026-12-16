#ifndef RUNNER_WINDOWS_NATIVE_VIDEO_H_
#define RUNNER_WINDOWS_NATIVE_VIDEO_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>
#include <optional>
#include <string>
#include <atomic>
#include <thread>
#include <future>
#include <mutex>
#include <condition_variable>
#include <functional>
#include <vector>

#include "mo_circle_transition.h"

#include <windows.h>

namespace flutter {
class BinaryMessenger;
template <typename T>
class MethodResult;
}  // namespace flutter

// Moduo's window has no top border of its own (the title bar is drawn in the client area), so the top edge and the
// top corners are resized from a band at the top of the client area. For a point in screen
// coordinates: HTTOP / HTTOPLEFT / HTTOPRIGHT inside that band, HTNOWHERE elsewhere, when maximised, fullscreen or not
// resizable. The host answers it to WM_NCHITTEST; its children pass it on (windows_native_video.cpp).
LRESULT ModuoTopResizeHit(HWND host, int screen_x, int screen_y);
// Subclass Moduo's view (FLUTTERVIEW) as soon as it exists (platform thread): the top band's hit test, the stuck beat,
// the video's wanted state. Calling it again does nothing.
void ModuoHookView(HWND view);
// Right before Moduo exits (Dart calls it on moduo/window, then exit(0); mpv is never shut down): delete the seekbar
// thumbnail's temp files and folder. A thumbnail process that mpv already ended (on a file switch) leaves them behind;
// one still running cleans up after itself once Moduo is gone.
void ModuoCleanThumbTemp();

class WindowsNativeVideoPlugin {
 public:
  WindowsNativeVideoPlugin(HWND host_window,
                           HWND flutter_view,
                           flutter::BinaryMessenger* messenger);
  ~WindowsNativeVideoPlugin();

  WindowsNativeVideoPlugin(const WindowsNativeVideoPlugin&) = delete;
  WindowsNativeVideoPlugin& operator=(const WindowsNativeVideoPlugin&) = delete;

  void SetFlutterView(HWND flutter_view);
  void HostWindowDidChange();
  void HostWindowShown(bool shown);
  void RegisterMpvDropTarget();
  void HostWindowDidActivate();
  void HostWindowDidDeactivate();
  void HostWindowZOrderDidChange();
  void Destroy();

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void HandleDesktopWindowMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  HWND EnsureOverlayWindow();
  void HideOverlayWindow(bool reset_generation = true);
  void UpdateHostWindowForFlutterView(int64_t flutter_view_id);
  void UpdateOverlayFrame(const flutter::EncodableMap& args);
  void SyncOverlayWindowToHost(bool force_log = false);
  HWND CreateOverlayOnOwnThread();
  void AttachMpvOwnWindow(int64_t player_handle);
  // Calls into mpv that can make it create or change its own window run on one worker thread, never on the platform
  // thread: mpv builds its window on its own thread and, showing and activating it, sends messages to our windows;
  // a platform thread blocked in mpv_set_property can't answer them and both wait for ever (real desktop: 1 of
  // 5 opens stuck at force-window=yes). `done` runs back on the platform thread (reply to Dart there), in order.
  void RunMpvJob(std::function<void()> work, std::function<void()> done);
  HWND EnsureMpvJobWindow();
  std::thread mpv_jobs_thread_;
  std::mutex mpv_jobs_mutex_;
  std::condition_variable mpv_jobs_cv_;
  std::vector<std::function<void()>> mpv_jobs_;
  bool mpv_jobs_stop_ = false;
  HWND mpv_job_window_ = nullptr;
  void ShowMpvOwnWindow();
  RECT MpvOwnRect() const;
  void PlaceMpvOwnWindow(bool show);
  bool ApplyOwnedPanel(int step);
  flutter::EncodableMap BuildHandles() const;
  flutter::EncodableMap BuildDiagnostics() const;
  std::string BuildDiagnosticsSummary() const;

  HWND host_window_ = nullptr;
  HWND flutter_view_ = nullptr;
  HWND main_host_window_ = nullptr;
  HWND main_flutter_view_ = nullptr;
  int64_t active_flutter_view_id_ = 0;
  HWND overlay_window_ = nullptr;
  std::optional<int64_t> overlay_frame_generation_;
  bool overlay_frame_rect_valid_ = false;
  int64_t attached_player_handle_ = 0;
  bool overlay_visible_ = false;
  bool host_window_active_ = true;
  bool host_transparent_background_enabled_ = false;
  // mpv's own window, a child of the host.
  HWND mpv_window_ = nullptr;
  std::atomic<bool> mpv_watch_running_{false};
  // hideOwnWindow (collapse) until showOwnWindow (expand finished): frame reports must not bring it back
  std::atomic<bool> mpv_window_suppressed_{false};
  // gateOwnWindow: a file is opening and Moduo is not done setting it up (tracks, resume seek, danmaku): mpv's window
  // stays cloaked, Moduo's loading page shows, until Moduo reveals it
  std::atomic<bool> mpv_window_gated_{false};
  std::atomic<bool> topbar_watch_running_{false};   // setOwnedTopBar: the bar's height read on a worker
  // circle collapse / expand over mpv's window (MoCircleTransition); frame grabbed at the press when possible
 public:
  struct MoFrame {
    std::vector<uint8_t> data;
    int width = 0;
    int height = 0;
    int stride = 0;
    double ms = 0;
  };

 private:
  std::unique_ptr<MoCircleTransition> circle_;
  // Every grab of mpv's picture: on a thread of its own, one at a time, and the platform thread never waits for
  // one (no std::async future: its last copy waits for the task when it goes, and a grab can stay stuck in mpv). The
  // grabbing thread hands the frame to whoever asked through a message to the platform thread; a frame not waited for
  // stays as [last] for 1.5 s (the press's precapture, taken by the collapse right after). Shared with that thread.
  struct MoGrabState {
    std::mutex mutex;
    bool in_flight = false;
    ULONGLONG in_flight_since = 0;
    std::shared_ptr<MoFrame> last;
    ULONGLONG last_started_at = 0;
    std::vector<std::function<void(std::shared_ptr<MoFrame>)>> waiters;   // called on the grabbing thread
  };
  std::shared_ptr<MoGrabState> grab_ = std::make_shared<MoGrabState>();
  // Joins the grab in flight (when it started less than 1.5 s ago) or, with [allow_start], starts one - not while mpv's
  // window is hidden (collapsed) or Moduo is minimized. [waiter] (may be empty) gets the frame, null when the grab got
  // none, on the grabbing thread; joined = it was already running. False: no grab (none started, the running one is
  // older than 1.5 s: stuck in mpv, not asked again). Any thread.
  bool JoinOrStartGrab(bool allow_start, bool from_screen, bool hide_osc, bool only_if_paused, bool keep, const char* why,
                       std::function<void(std::shared_ptr<MoFrame>, bool joined)> waiter);
  // Platform thread: a frame for [then] - the last grab when it started less than 1.5 s ago (taken), else the one in
  // flight, else (with [allow_start]) a new one. [then] runs on the platform thread, once: with the frame, or with null
  // when there is none or it did not come within [timeout_ms]. Never blocks.
  void GrabThen(bool allow_start, bool from_screen, bool hide_osc, DWORD timeout_ms,
                std::function<void(std::shared_ptr<MoFrame>, bool reused)> then);
  // The frame of the last collapse: the ball's picture and Moduo's "continue watching" thumbnail are made from
  // it ("ownedCollapseFrame"); Dart never asks mpv for a frame on the collapse path. Grabbed on the mpv job thread (circle
  // collapse) or on a thread of its own (direct switch), never under media_kit's player lock, never on the platform
  // thread. Each collapse, expand, show and attach starts a new generation and empties it, so a frame is never one from
  // an earlier collapse. Shared with the grabbing threads (a grab stuck in mpv outlives nothing it writes into).
  struct MoCollapseFrameSlot {
    std::mutex mutex;
    uint64_t gen = 0;
    std::shared_ptr<MoFrame> frame;
  };
  std::shared_ptr<MoCollapseFrameSlot> collapse_slot_ = std::make_shared<MoCollapseFrameSlot>();
  uint64_t NewCollapseGeneration();
  static void StoreCollapseFrame(const std::shared_ptr<MoCollapseFrameSlot>& slot, uint64_t gen,
                                 const std::shared_ptr<MoFrame>& frame);
  std::atomic<bool> esc_watch_running_{false};
  // uosc's back key seen by the command watcher: whether mpv was playing right before the watcher paused it,
  // and when (Dart takes it once, "ownedBackWasPlaying", so the early pause does not change "paused by leaving")
  // which file the transition window's frame is from (attach counts files): a collapse whose own frame is late runs
  // the circle with that frame only when it is this file's
  std::atomic<uint64_t> file_gen_{0};
  uint64_t circle_frame_file_gen_ = 0;   // platform thread
  bool FreshGrab();                      // a grab finished or running that started less than 1.5 s ago
  std::atomic<int> back_was_playing_{-1};
  std::atomic<ULONGLONG> back_was_playing_at_{0};
  void StartPrecapture(bool from_screen);
  // circle collapse / expand on the platform thread; false when it could not run (no window, no frame)
  // done(ok, capture_ms, start_ms, precaptured), on the platform thread (the frame comes from GrabThen)
  void RunCircle(bool collapse, double ball_x, double ball_y, double ball_radius, double duration_ms,
                 std::function<void(bool, double, double, bool)> done);
  // the ball (logical client coordinates) and the switch, pushed from Dart while mpv's window is up: Esc in mpv's
  // window starts the collapse from the runner, without waiting for Dart's 30 ms poll
  double ball_x_ = 0, ball_y_ = 0, ball_radius_ = 0;
  std::atomic<bool> circle_enabled_{false};
  ULONGLONG collapse_started_at_ = 0;
  RECT mpv_window_rect_ = {};
  HWND drop_registered_window_ = nullptr;  // RegisterMpvDropTarget: mpv's window whose drops come to Moduo
  bool mpv_hidden_with_host_ = false;  // HostWindowShown: hidden because the host was hidden
  // Moduo's panel column on the right while mpv owns playback (logical px, 0 = closed); see ApplyOwnedPanel
  std::atomic<double> owned_panel_logical_{0};
  // the panel floats over the video (uosc): a hole in mpv's window, the video keeps its full size.
  // Distances of the panel from the window's right, top and bottom edges, logical px.
  std::atomic<bool> owned_panel_float_{false};
  std::atomic<double> owned_panel_right_{0};
  std::atomic<double> owned_panel_top_{0};
  std::atomic<double> owned_panel_bottom_{0};
  // floating panel: at most this tall (logical; 0 = from top to bottom), sitting on the
  // bottom edge; the hole is a rounded rectangle of this radius (logical)
  std::atomic<double> owned_panel_height_{0};
  std::atomic<double> owned_panel_radius_{0};
  std::atomic<uint64_t> owned_panel_serial_{0};   // ApplyOwnedPanel: only the newest request does the work
  int owned_panel_applied_px_ = 0;                // what the window shows now (only touched by that worker)
  // the overlay window lives on its own thread (see CreateOverlayOnOwnThread).
  std::thread overlay_thread_;
  DWORD overlay_thread_id_ = 0;
  static constexpr UINT kOverlayThreadQuit = WM_APP + 0x4D;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      desktop_window_channel_;
};

#endif  // RUNNER_WINDOWS_NATIVE_VIDEO_H_
