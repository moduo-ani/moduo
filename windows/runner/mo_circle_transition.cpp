#include "mo_circle_transition.h"
#include "mo_input_diag.h"

#include <d2d1helper.h>
#include <d3d11.h>
#include <dcomp.h>
#include <dwmapi.h>
#include <dxgi1_2.h>

#include <algorithm>
#include <cmath>
#include <thread>

#pragma comment(lib, "d3d11.lib")
#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "dcomp.lib")

namespace {

template <typename T>
void SafeRelease(T*& p) {
  if (p != nullptr) p->Release();
  p = nullptr;
}

constexpr UINT kPostedMessage = WM_APP + 0x31;

LRESULT CALLBACK TransitionProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == kPostedMessage) {
    auto* self = reinterpret_cast<std::function<void()>*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (self != nullptr && *self) (*self)();
    return 0;
  }
  if (message == WM_NCHITTEST) return HTTRANSPARENT;
  // input diagnostics (mo_input_diag.h): a press reaching the transition window would be one Moduo never sees
  if (MoInputDiagRelevant(message)) MoInputDiag(hwnd, message, wparam, lparam, message == WM_MOUSEACTIVATE ? MA_NOACTIVATE : -1);
  if (message == WM_MOUSEACTIVATE) return MA_NOACTIVATE;
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

}  // namespace

MoCircleTransition::MoCircleTransition(HWND owner) : owner_(owner) {}

MoCircleTransition::~MoCircleTransition() {
  SafeRelease(effect_);
  SafeRelease(clip_);
  SafeRelease(frame_);
  SafeRelease(black_);
  SafeRelease(picture_);
  SafeRelease(backing_);
  SafeRelease(root_);
  SafeRelease(target_);
  SafeRelease(dcomp_);
  SafeRelease(ctx_);
  SafeRelease(d3d_);
  if (window_ != nullptr) DestroyWindow(window_);
}

bool MoCircleTransition::EnsureWindow() {
  if (window_ != nullptr) return true;
  static bool registered = false;
  if (!registered) {
    WNDCLASSW wc = {};
    wc.lpfnWndProc = TransitionProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = L"ModuoCircleTransition";
    RegisterClassW(&wc);
    registered = true;
  }
  // owned by the host (above it and above mpv's window once shown on top), never activated, clicks fall through
  window_ = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_NOREDIRECTIONBITMAP | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW,
                            L"ModuoCircleTransition", L"", WS_POPUP, 0, 0, 16, 16, owner_, nullptr,
                            GetModuleHandleW(nullptr), nullptr);
  if (window_ == nullptr) return false;
  MoInputDiagEvent("transition window created", window_);
  SetWindowLongPtrW(window_, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(&posted_));
  const BOOL no_transitions = TRUE;
  DwmSetWindowAttribute(window_, DWMWA_TRANSITIONS_FORCEDISABLED, &no_transitions, sizeof(no_transitions));
  return true;
}

bool MoCircleTransition::EnsureDevice() {
  if (dcomp_ != nullptr) return true;
  if (!EnsureWindow()) return false;
  if (FAILED(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0,
                               D3D11_SDK_VERSION, &d3d_, nullptr, &ctx_))) {
    return false;
  }
  IDXGIDevice* dxgi = nullptr;
  if (FAILED(d3d_->QueryInterface(__uuidof(IDXGIDevice), reinterpret_cast<void**>(&dxgi)))) return false;
  const HRESULT hr = DCompositionCreateDevice(dxgi, __uuidof(IDCompositionDevice), reinterpret_cast<void**>(&dcomp_));
  dxgi->Release();
  if (FAILED(hr)) return false;
  if (FAILED(dcomp_->CreateTargetForHwnd(window_, TRUE, &target_))) return false;
  if (FAILED(dcomp_->CreateVisual(&root_)) || FAILED(dcomp_->CreateVisual(&backing_)) ||
      FAILED(dcomp_->CreateVisual(&picture_)) || FAILED(dcomp_->CreateRectangleClip(&clip_)) ||
      FAILED(dcomp_->CreateEffectGroup(&effect_))) {
    return false;
  }
  // 16x16 black surface, scaled over the whole rect (the letterbox bars)
  if (FAILED(dcomp_->CreateSurface(16, 16, DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_ALPHA_MODE_IGNORE, &black_))) return false;
  {
    ID3D11Texture2D* tex = nullptr;
    POINT offset = {};
    if (SUCCEEDED(black_->BeginDraw(nullptr, __uuidof(ID3D11Texture2D), reinterpret_cast<void**>(&tex), &offset))) {
      std::vector<uint32_t> px(16 * 16, 0xFF000000u);
      D3D11_BOX box = {static_cast<UINT>(offset.x), static_cast<UINT>(offset.y), 0, static_cast<UINT>(offset.x + 16),
                       static_cast<UINT>(offset.y + 16), 1};
      ctx_->UpdateSubresource(tex, 0, &box, px.data(), 16 * 4, 0);
      tex->Release();
      black_->EndDraw();
    }
  }
  backing_->SetContent(black_);
  root_->AddVisual(backing_, FALSE, nullptr);
  root_->AddVisual(picture_, TRUE, backing_);
  root_->SetClip(clip_);
  root_->SetEffect(effect_);
  target_->SetRoot(root_);
  return true;
}

bool MoCircleTransition::SetFrame(const uint8_t* data, int width, int height, int stride) {
  if (data == nullptr || width <= 0 || height <= 0 || !EnsureDevice()) return false;
  if (frame_ == nullptr || width != frame_w_ || height != frame_h_) {
    SafeRelease(frame_);
    if (FAILED(dcomp_->CreateSurface(width, height, DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_ALPHA_MODE_IGNORE, &frame_))) {
      return false;
    }
    frame_w_ = width;
    frame_h_ = height;
  }
  ID3D11Texture2D* tex = nullptr;
  POINT offset = {};
  if (FAILED(frame_->BeginDraw(nullptr, __uuidof(ID3D11Texture2D), reinterpret_cast<void**>(&tex), &offset))) {
    return false;
  }
  D3D11_BOX box = {static_cast<UINT>(offset.x), static_cast<UINT>(offset.y), 0, static_cast<UINT>(offset.x + width),
                   static_cast<UINT>(offset.y + height), 1};
  ctx_->UpdateSubresource(tex, 0, &box, data, stride, 0);
  tex->Release();
  frame_->EndDraw();
  picture_->SetContent(frame_);
  frame_current_ = true;
  return true;
}

bool MoCircleTransition::Run(const RECT& rect, double bx, double by, double ball_radius, double duration, double elapsed,
                             bool collapse) {
  if (!EnsureDevice() || frame_ == nullptr) return false;
  const int w = rect.right - rect.left;
  const int h = rect.bottom - rect.top;
  if (w <= 0 || h <= 0) return false;
  // window over the video area, on top of the host's owned windows (mpv's included); uncloaked (it is hidden by
  // cloaking, which works from any thread: see HideAsync)
  const BOOL uncloak = FALSE;
  DwmSetWindowAttribute(window_, DWMWA_CLOAK, &uncloak, sizeof(uncloak));
  SetWindowPos(window_, HWND_TOP, rect.left, rect.top, w, h, SWP_NOACTIVATE | SWP_SHOWWINDOW | SWP_NOOWNERZORDER);
  MoInputDiagEvent("transition window shown (uncloaked)", window_);
  // hard timeout: gone at the end of the animation plus 400 ms, whatever the caller's own hide still waits for
  const uint64_t serial = ++serial_;
  const DWORD timeout_ms = static_cast<DWORD>(std::max(duration - elapsed, 0.0) * 1000.0) + 400;
  const HWND window = window_;
  std::thread([this, window, serial, timeout_ms]() {
    Sleep(timeout_ms);
    if (serial_.load() == serial && IsWindowVisible(window)) {
      // cloaked first: that needs no thread of the window's, so it goes even when the platform thread is stuck (the
      // frozen frame over the video); the hide that follows needs the platform thread's queue
      const BOOL cloak = TRUE;
      DwmSetWindowAttribute(window, DWMWA_CLOAK, &cloak, sizeof(cloak));
      ShowWindowAsync(window, SW_HIDE);
    }
  }).detach();
  // backing fills the rect; the picture is scaled to fit and centred (mpv's letterbox)
  backing_->SetTransform(D2D1::Matrix3x2F::Scale(w / 16.0f, h / 16.0f));
  const double scale = std::min(static_cast<double>(w) / frame_w_, static_cast<double>(h) / frame_h_);
  const double pw = frame_w_ * scale, ph = frame_h_ * scale;
  picture_->SetTransform(D2D1::Matrix3x2F::Scale(static_cast<float>(scale), static_cast<float>(scale)) *
                         D2D1::Matrix3x2F::Translation(static_cast<float>((w - pw) / 2), static_cast<float>((h - ph) / 2)));
  // circle around the ball, in window coordinates; full radius reaches the farthest corner
  const double cx = bx - rect.left, cy = by - rect.top;
  double cover = 0;
  for (const double x : {0.0, static_cast<double>(w)}) {
    for (const double y : {0.0, static_cast<double>(h)}) cover = std::max(cover, std::hypot(x - cx, y - cy));
  }
  cover += 2.0;
  const double from = collapse ? cover : ball_radius;
  const double to = collapse ? ball_radius : cover;
  const double u0 = duration > 0 ? std::clamp(elapsed / duration, 0.0, 1.0) : 1.0;
  const double left = std::max(duration - elapsed, 0.0);
  auto animate = [&](double a, double b) {
    IDCompositionAnimation* anim = nullptr;
    dcomp_->CreateAnimation(&anim);
    const double start = a + (b - a) * u0;
    if (left > 0) {
      anim->AddCubic(0.0, static_cast<float>(start), static_cast<float>((b - a) / duration), 0.0f, 0.0f);
      anim->End(left, static_cast<float>(b));
    } else {
      anim->AddCubic(0.0, static_cast<float>(b), 0.0f, 0.0f, 0.0f);
    }
    return anim;
  };
  IDCompositionAnimation* l = animate(cx - from, cx - to);
  IDCompositionAnimation* t = animate(cy - from, cy - to);
  IDCompositionAnimation* r = animate(cx + from, cx + to);
  IDCompositionAnimation* b = animate(cy + from, cy + to);
  IDCompositionAnimation* rad = animate(from, to);
  clip_->SetLeft(l);
  clip_->SetTop(t);
  clip_->SetRight(r);
  clip_->SetBottom(b);
  clip_->SetTopLeftRadiusX(rad);
  clip_->SetTopLeftRadiusY(rad);
  clip_->SetTopRightRadiusX(rad);
  clip_->SetTopRightRadiusY(rad);
  clip_->SetBottomLeftRadiusX(rad);
  clip_->SetBottomLeftRadiusY(rad);
  clip_->SetBottomRightRadiusX(rad);
  clip_->SetBottomRightRadiusY(rad);
  // the last quarter of a collapse fades the picture out (the ball drawn underneath shows through), the first
  // quarter of an expand fades it in, like MoMiniPlayer.fade
  IDCompositionAnimation* fade = nullptr;
  dcomp_->CreateAnimation(&fade);
  const double fd = duration * 0.25;
  if (collapse) {
    const double t1 = std::max(duration - fd - elapsed, 0.0);
    const double o1 = elapsed > duration - fd && fd > 0 ? std::max(1.0 - (elapsed - (duration - fd)) / fd, 0.0) : 1.0;
    if (t1 > 0) fade->AddCubic(0.0, 1.0f, 0.0f, 0.0f, 0.0f);
    if (fd > 0) fade->AddCubic(t1, static_cast<float>(o1), static_cast<float>(-1.0 / fd), 0.0f, 0.0f);
    fade->End(left, 0.0f);
  } else {
    const double o0 = fd > 0 ? std::min(elapsed / fd, 1.0) : 1.0;
    const double t1 = std::max(fd - elapsed, 0.0);
    if (t1 > 0) fade->AddCubic(0.0, static_cast<float>(o0), static_cast<float>(1.0 / fd), 0.0f, 0.0f);
    fade->AddCubic(t1, 1.0f, 0.0f, 0.0f, 0.0f);
    fade->End(std::max(left, t1), 1.0f);
  }
  effect_->SetOpacity(fade);
  const HRESULT hr = dcomp_->Commit();
  for (IDCompositionAnimation* a : {l, t, r, b, rad, fade}) a->Release();
  DwmFlush();   // the first animated frame is on screen before the caller hides / shows mpv's window
  return SUCCEEDED(hr);
}

void MoCircleTransition::Hide() {
  if (window_ != nullptr) {
    ShowWindow(window_, SW_HIDE);
    MoInputDiagEvent("transition window hidden", window_);
  }
}

void MoCircleTransition::Post() {
  if (window_ != nullptr) PostMessageW(window_, kPostedMessage, 0, 0);
}

void MoCircleTransition::HideAsync() {
  if (window_ == nullptr) return;
  const BOOL cloak = TRUE;   // works from any thread, whatever the platform thread is doing
  DwmSetWindowAttribute(window_, DWMWA_CLOAK, &cloak, sizeof(cloak));
  ShowWindowAsync(window_, SW_HIDE);
  MoInputDiagEvent("transition window cloaked, hide posted", window_, false);   // any thread
}

void MoCircleTransition::HideAsyncIf(uint64_t serial) {
  if (window_ != nullptr && serial_.load() == serial) HideAsync();
}

bool MoCircleTransition::Visible() const { return window_ != nullptr && IsWindowVisible(window_); }
