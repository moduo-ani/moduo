#ifndef FLUTTER_PLUGIN_RUST_LIB_NIPAPLAY_PLUGIN_H_
#define FLUTTER_PLUGIN_RUST_LIB_NIPAPLAY_PLUGIN_H_

#include <Windows.h>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/texture_registrar.h>

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

namespace rust_lib_nipaplay {

class RustLibNipaplayPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

  explicit RustLibNipaplayPlugin(flutter::PluginRegistrarWindows* registrar);
  ~RustLibNipaplayPlugin() override;

  RustLibNipaplayPlugin(const RustLibNipaplayPlugin&) = delete;
  RustLibNipaplayPlugin& operator=(const RustLibNipaplayPlugin&) = delete;

 private:
  struct SurfaceState;
  struct TextureBinding;
  struct CreatedEngine;
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      Result result);

  // getTextureInfo's tail (shared texture, registration, frame event, reply); mutex_ held.
  void FinishTextureInfo(SurfaceState* state, bool is_new_engine, Result result);
  // next2_engine_create builds a wgpu D3D12 device (300+ ms, every adapter's driver): it runs on worker_, the result
  // comes back to the platform thread through msg_window_ (OnEngineCreated).
  void RunOnWorker(std::function<void()> job);
  void OnEngineCreated(std::unique_ptr<CreatedEngine> created);
  static LRESULT CALLBACK MessageWindowProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);

  void EnsureTickThreadRunning();
  void StopTickThread();
  void DisposeSurface(const std::string& surface_id);
  void ReleaseTexture(SurfaceState* state);
  void Tick();

  flutter::PluginRegistrarWindows* registrar_;
  flutter::TextureRegistrar* texture_registrar_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::unordered_map<std::string, std::unique_ptr<SurfaceState>> surfaces_;
  std::mutex mutex_;
  std::thread tick_thread_;
  std::atomic<bool> tick_running_{false};
  HANDLE frame_ready_event_ = nullptr;
  HANDLE stop_event_ = nullptr;

  HWND msg_window_ = nullptr;          // message-only, made on the platform thread
  std::thread worker_;
  std::mutex worker_mutex_;
  std::condition_variable worker_cv_;
  std::deque<std::function<void()>> worker_jobs_;
  bool worker_stop_ = false;
};

}  // namespace rust_lib_nipaplay

#endif  // FLUTTER_PLUGIN_RUST_LIB_NIPAPLAY_PLUGIN_H_
