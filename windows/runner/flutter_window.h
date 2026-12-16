#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "mo_window_snap.h"
#include "win32_window.h"
#include "windows_native_video.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // MessageHandler's body; marks (MODUO_MSG_TRACE only, else null) get the time the plugin delegates start and end.
  LRESULT HandleMessage(HWND window, UINT const message, WPARAM const wparam, LPARAM const lparam,
                        long long* marks) noexcept;

  // 第一帧时最大化显示（Dart 通过 moduo/window 的 startMaximized 告诉，OnCreate）。
  bool start_maximized_ = false;

  // 冷启动：第一帧画好、Dart 也说了「show」（窗口已经放好）两样都到了才显示；Dart 一直没说时第一帧后
  // kShowFallbackMs 毫秒照样显示。开机自动启动的不显示。
  bool autostart_ = false;
  bool first_frame_done_ = false;
  bool show_requested_ = false;
  bool shown_ = false;
  void MaybeShow(bool force);
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  std::unique_ptr<WindowsNativeVideoPlugin> windows_native_video_plugin_;
  // edge snapping while the window is moved (mo_window_snap.h)
  MoWindowSnap window_snap_;

  // 关机、注销时叫 Dart 先让下载器（qbittorrent-nox）正常退出。
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      session_channel_;
  bool ending_session_ = false;

  // WM_ENDSESSION：调 Dart 的 endSession，转着消息循环等它回复（上限 15 秒）。
  void EndSessionAndWait();

  // 播放统计（I 键）用：窗口所在那块屏的刷新率和分辨率，还有 DWM 合成的刷新率（Flutter 按它出帧）。
  flutter::EncodableMap DisplayInfo();
};

// MODUO_MSG_TRACE（platform-thread audit）: main.cpp's message loop times every DispatchMessage (all windows on the
// platform thread: the engine's task runner window, plugins' message windows, mpv's job window) and logs the slow ones.
bool MoMsgTraceOn();
long long MoMsgTraceNow();
void MoMsgTraceDispatch(const MSG& msg, long long t0, long long t1);

#endif  // RUNNER_FLUTTER_WINDOW_H_
