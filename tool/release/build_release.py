# -*- coding: utf-8 -*-
r"""编 Windows 的 release 构建，换上带 Lua 的 libmpv，核对结果。

  python tool/release/build_release.py --libmpv <libmpv-2.dll> [--qbt-nox <qbittorrent-nox 目录>] [--no-build]

外部二进制（都不进 git，构建前准备好）：
- libmpv（必须）：shinchiro/mpv-winbuild-cmake 的发布 20261111 里的 mpv-dev-x86_64-v3-20261111-git-bcde6b93cc.7z
  （33,056,349 字节，sha256 19d9bb4c5f8249f48c2413a0b7c473116552b8cf55404a67a5a568b2d8b09bcb），取里面的 libmpv-2.dll
  （mpv v0.42.0-38-gbcde6b93c，GPL 构建，124,694,016 字节，sha256 见 LIBMPV_SHA256）。也可以用环境变量 MODUO_LIBMPV 指过来。
  media_kit 自己下的那份 libmpv 没有 Lua，由 mpv 接管播放时界面和按键会不工作，所以编完要换成这一份。
- qbittorrent-nox（可选）：另外编译的无界面 qBittorrent 目录（里面有 qbittorrent-nox.exe），用 --qbt-nox 或环境变量
  MODUO_QBT_NOX_DIR 指过来；不给就不带下载器，应用里显示「下载组件缺失」。
- 构建时 media_kit 的 Windows 插件还会从 GitHub 下两个包（带 MD5 校验，放在 build\windows\x64\ 下）：
  media-kit/libmpv-win32-video-cmake 的 mpv-dev-x86_64-20241021-git-0f78584.7z、alexmercerind/flutter-windows-ANGLE-OpenGL-ES
  的 ANGLE.7z。离线构建时先把这两个文件放到 build\windows\x64\。

做的事：清掉缓存的 app.so 和 Moduo.exe（不然只改了一边的构建会拿到旧的时间戳）→ flutter build windows --release --no-pub →
拷 libmpv → 核对 libmpv、osc.lua、许可证文件（先自己跑过 flutter pub get） → 写 build-commit.txt（从哪个提交编的、工作区干不干净）。
"""
import argparse
import datetime
import glob
import hashlib
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "build", "windows", "x64", "runner", "Release")
LIBMPV_SIZE = 124694016
LIBMPV_SHA256 = "fd80c3f48015a6956b8b13c05fa1599a8e3df2d3c76e1d58ee19ccc2cdb56ce4"


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def check_libmpv(path, what):
    size = os.path.getsize(path)
    if size != LIBMPV_SIZE or sha256(path) != LIBMPV_SHA256:
        raise SystemExit(f"{what} 不是要的那一份 libmpv：{path}（{size} 字节）")


def check_update_key(root=ROOT):
    """内置的更新公钥是测试钥匙时不能填正式发布地址（和 Dart 的 moUpdateReleaseKeyProblem 同一条）。"""
    upd = os.path.join(root, "lib", "moduo", "update")
    with open(os.path.join(upd, "mo_update_keys.dart"), encoding="utf-8") as f:
        keys = f.read()
    with open(os.path.join(upd, "mo_update_check.dart"), encoding="utf-8") as f:
        check = f.read()
    m_test = re.search(r"const bool moUpdateKeyIsTest = (true|false);", keys)
    m_urls = re.search(r"const List<String> moUpdateManifestUrls = \[(.*?)\];", check, re.S)
    if not m_test or not m_urls:
        raise SystemExit("找不到 moUpdateKeyIsTest 或 moUpdateManifestUrls，没法核对更新钥匙")
    urls = re.sub(r"//[^\n]*", "", m_urls.group(1))
    if m_test.group(1) == "true" and re.search(r"['\"]", urls):
        raise SystemExit("内置的更新公钥是测试钥匙（mo_update_keys.dart），不能和正式发布地址（moUpdateManifestUrls）一起发版")


def git(*args):
    return subprocess.run(["git", "-C", ROOT, *args], capture_output=True, encoding="utf-8",
                          errors="replace").stdout.strip()


def main():
    # 输出编码装不下中文时（GitHub 的 Windows 机器上默认是 cp1252）转义掉，不让一行输出把构建弄成失败。
    # 编码本身不改，本机管道和 PowerShell 里看到的和原来一样。
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(errors="backslashreplace")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--libmpv", default=os.environ.get("MODUO_LIBMPV"))
    ap.add_argument("--qbt-nox", default=os.environ.get("MODUO_QBT_NOX_DIR"))
    ap.add_argument("--no-build", action="store_true", help="不重新编，只换 libmpv 和核对")
    a = ap.parse_args()
    check_update_key()
    if not a.libmpv:
        raise SystemExit("要给 --libmpv（或者环境变量 MODUO_LIBMPV）")
    check_libmpv(a.libmpv, "给的")

    if not a.no_build:
        for p in glob.glob(os.path.join(ROOT, ".dart_tool", "flutter_build", "*", "app.so")) + [
                os.path.join(OUT, "data", "app.so"), os.path.join(ROOT, "build", "windows", "app.so"),
                os.path.join(OUT, "Moduo.exe")]:
            if os.path.exists(p):
                os.remove(p)
        env = dict(os.environ)
        if a.qbt_nox:
            env["MODUO_QBT_NOX_DIR"] = a.qbt_nox
        flutter = shutil.which("flutter") or shutil.which("flutter.bat") or "flutter"
        r = subprocess.run([flutter, "build", "windows", "--release", "--no-pub"], cwd=ROOT, env=env)
        if r.returncode != 0:
            raise SystemExit(f"flutter build 失败（{r.returncode}）")

    shutil.copyfile(a.libmpv, os.path.join(OUT, "libmpv-2.dll"))
    check_libmpv(os.path.join(OUT, "libmpv-2.dll"), "构建里的")
    for need in ("Moduo.exe", "moduo-update.exe", "moduo-thumb.exe", os.path.join("mpv-scripts", "osc.lua"),
                 "THIRD_PARTY_LICENSES.txt", os.path.join("licenses", "README.txt")):
        if not os.path.exists(os.path.join(OUT, need)):
            raise SystemExit(f"构建里缺 {need}")
    nox = os.path.isfile(os.path.join(OUT, "qbittorrent-nox", "qbittorrent-nox.exe"))

    head = git("rev-parse", "HEAD")
    clean = "clean" if subprocess.run(["git", "-C", ROOT, "diff", "--quiet", "HEAD", "--"]).returncode == 0 else "dirty"
    with open(os.path.join(OUT, "build-commit.txt"), "w", encoding="utf-8", newline="\n") as f:
        f.write(f"commit={head}\nworktree={clean}\nbuilt={datetime.datetime.now():%Y-%m-%d %H:%M:%S}\n")
    print(f"ok: {OUT}\\Moduo.exe，libmpv {LIBMPV_SIZE} 字节，下载器{'有' if nox else '没带'}，"
          f"{git('log', '--oneline', '-1')}，工作区 {clean}")


if __name__ == "__main__":
    main()
