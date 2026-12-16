#include "moduo_ime.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <imm.h>

#include <memory>

namespace {

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
    g_ime_channel;
HWND g_flutter_view = nullptr;

bool SetImeEnabled(bool enabled) {
  if (g_flutter_view == nullptr || !::IsWindow(g_flutter_view)) {
    return false;
  }
  // 关闭：把空的输入法上下文关联到视图窗口；恢复：还原窗口默认的上下文。
  const BOOL ok = ::ImmAssociateContextEx(g_flutter_view, nullptr,
                                          enabled ? IACE_DEFAULT : 0);
  return ok != FALSE;
}

}  // namespace

void RegisterModuoImeChannel(flutter::BinaryMessenger* messenger,
                             HWND flutter_view) {
  g_flutter_view = flutter_view;
  g_ime_channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "moduo/ime",
          &flutter::StandardMethodCodec::GetInstance());

  g_ime_channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() != "setEnabled") {
          result->NotImplemented();
          return;
        }
        bool enabled = true;
        const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments());
        if (args != nullptr) {
          auto it = args->find(flutter::EncodableValue("enabled"));
          if (it != args->end()) {
            if (const auto* value = std::get_if<bool>(&it->second)) {
              enabled = *value;
            }
          }
        }
        result->Success(flutter::EncodableValue(SetImeEnabled(enabled)));
      });
}
