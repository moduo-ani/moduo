#ifndef RUNNER_MO_CIRCLE_TRANSITION_H_
#define RUNNER_MO_CIRCLE_TRANSITION_H_

#include <windows.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <vector>

struct ID3D11Device;
struct ID3D11DeviceContext;
struct IDCompositionDevice;
struct IDCompositionTarget;
struct IDCompositionVisual;
struct IDCompositionSurface;
struct IDCompositionRectangleClip;
struct IDCompositionEffectGroup;

// Circle collapse / expand for mpv owning playback.
// A transition window owned by the host sits over mpv's window and shows the paused frame through DirectComposition:
// a root visual clipped by a rounded rectangle whose corner radius is half its size (a circle), a black backing and
// the frame scaled to fit like mpv letterboxes it. DWM runs the circle animation (linear) at every composition, so it
// does not depend on any of our threads producing frames on time. Everything here runs on the platform thread.
class MoCircleTransition {
 public:
  explicit MoCircleTransition(HWND owner);
  ~MoCircleTransition();

  // The frame to show (BGRA / BGR0, top-down). Copied into a DirectComposition surface.
  bool SetFrame(const uint8_t* data, int width, int height, int stride);
  // A frame of the file playing now. Opening another file forgets it (ForgetFrame): an expand without a frame of
  // this file grabs one first, it never shows the previous file's last frame.
  bool HasFrame() const { return frame_w_ > 0 && frame_current_; }
  void ForgetFrame() { frame_current_ = false; }

  // Creates the device and the (hidden) window ahead of time: the first collapse otherwise pays ~25 ms for it.
  bool Prepare() { return EnsureDevice(); }

  // Shows the window over `rect` (screen pixels) and animates the circle around (bx, by) (screen pixels) between the
  // radius that covers the whole rect and `ball_radius`: collapse shrinks, expand grows. `elapsed` seconds of the
  // animation are already gone (the clock started at the press). Returns once DWM has composed the first frame.
  // Each Run also arms a hard timeout: the window is hidden at the end of the animation plus a margin, whatever the
  // caller still waits for, unless a newer Run took over by then.
  bool Run(const RECT& rect, double bx, double by, double ball_radius, double duration, double elapsed, bool collapse);
  // The Run now on screen (counts up with every Run).
  uint64_t Serial() const { return serial_.load(); }

  void Hide();
  // from any thread (ShowWindowAsync)
  void HideAsync();
  // from any thread: hides only if no newer Run started since `serial`
  void HideAsyncIf(uint64_t serial);

  // Runs `fn` on the platform thread (the window's thread) when Post() is called from any thread.
  void SetPostedHandler(std::function<void()> fn) { posted_ = std::move(fn); }
  void Post();
  bool Visible() const;

 private:
  bool EnsureDevice();
  bool EnsureWindow();

  HWND owner_ = nullptr;
  HWND window_ = nullptr;
  ID3D11Device* d3d_ = nullptr;
  ID3D11DeviceContext* ctx_ = nullptr;
  IDCompositionDevice* dcomp_ = nullptr;
  IDCompositionTarget* target_ = nullptr;
  IDCompositionVisual* root_ = nullptr;
  IDCompositionVisual* backing_ = nullptr;
  IDCompositionVisual* picture_ = nullptr;
  IDCompositionSurface* black_ = nullptr;
  IDCompositionSurface* frame_ = nullptr;
  IDCompositionRectangleClip* clip_ = nullptr;
  IDCompositionEffectGroup* effect_ = nullptr;   // opacity: the picture fades into the ball (MoMiniPlayer.fade)
  std::function<void()> posted_;
  int frame_w_ = 0;
  int frame_h_ = 0;
  bool frame_current_ = false;
  std::atomic<uint64_t> serial_{0};
};

#endif  // RUNNER_MO_CIRCLE_TRANSITION_H_
