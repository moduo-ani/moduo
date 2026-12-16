# -*- coding: utf-8 -*-
"""发版副本里哪些顶层名字算程序文件（安装包、更新清单、换版共用这一份名单）。

名单在 windows/installer/allowed_top.txt，一行一个顶层名字，按一份干净构建生成（manifest.py names）。
构建里多出名单以外的名字、或者缺名单上的，打包脚本都会停下：新产物先有人看过再进名单。
"""
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
NAMES = os.path.join(ROOT, "windows", "installer", "allowed_top.txt")

# 构建目录里有、不算程序文件的：build-commit.txt 是 build_release.py 写的来源记录；Moduo.exp、Moduo.lib 是
# 链接器顺带生成的（Moduo.exe 导出一个给 Dart FFI 按名字找的函数），运行时用不到；native_assets.json 只在有包提供
# native assets 构建钩子时才生成（现在没有这样的包，干净构建里没有它，旧构建目录里可能还留着一份空的）。
COPY_IGNORE = {"build-commit.txt", "Moduo.exp", "Moduo.lib", "native_assets.json"}


def allowed(names_file=NAMES):
    """名单里的顶层名字。"""
    with open(names_file, encoding="utf-8") as f:
        return {line.strip() for line in f if line.strip()}


def check_tops(build_dir, names=None, extra_ignore=()):
    """build_dir 的顶层名字和名单对得上就返回名单；对不上抛 SystemExit 并写明多了、少了什么。"""
    names = allowed() if names is None else names
    tops = set(os.listdir(build_dir)) - COPY_IGNORE - set(extra_ignore)
    if tops - names:
        raise SystemExit(f"{build_dir} 里有名单以外的顶层名字 {sorted(tops - names)}，停下")
    if names - tops:
        raise SystemExit(f"{build_dir} 里缺名单上的 {sorted(names - tops)}，停下")
    return names
