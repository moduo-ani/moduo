#ifndef RUNNER_MODUO_IME_H_
#define RUNNER_MODUO_IME_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

/// 摩多：注册 "moduo/ime" 通道。
///
/// setEnabled({enabled: bool})：打开或关闭本窗口（Flutter 视图）的输入法上下文。
/// 没有文本输入框获得焦点时关掉，中文输入法的中文模式就不会截走字母键、
/// `[` `]`、退格等快捷键；输入框获得焦点时恢复系统默认的输入法上下文。
/// 只作用于摩多自己的窗口，不改系统的输入法设置。
void RegisterModuoImeChannel(flutter::BinaryMessenger* messenger,
                             HWND flutter_view);

#endif  // RUNNER_MODUO_IME_H_
