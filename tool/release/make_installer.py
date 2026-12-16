# -*- coding: utf-8 -*-
r"""编摩多的安装包：拿一份 release 构建（build_release.py 的输出），按名单生成 Inno Setup 的文件清单，调 ISCC 编。

  python make_installer.py --build-dir <release 构建目录> --out <输出目录> [--test]
                           [--version X.Y.Z --build N]   （默认读仓库 pubspec.yaml 的 version: X.Y.Z+N）
                           [--iscc <ISCC.exe>]            （默认环境变量 MODUO_ISCC，再找 Inno Setup 6 的默认安装位置）

- 要 Python 3 和 Pillow（画向导图），Inno Setup 6.7 以上。
- 文件清单：名单 windows/installer/allowed_top.txt 里的顶层名字；build-commit.txt、Moduo.exp、Moduo.lib、logs\ 不收。
  构建里有名单以外的顶层名字、或缺名单上的，就停下。
- --test：AppId 换成 Moduo-Test、名字带「（测试）」，和正式安装分开。
- 安装脚本和中文语言文件在 windows/installer/；生成的 files.iss、images.iss 只写在临时目录。
- 编完打印安装包的路径、大小、sha256。
"""
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import release_files  # noqa: E402

REPO = release_files.ROOT
ISCC_CANDIDATES = [
    os.path.join(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)"), "Inno Setup 6", "ISCC.exe"),
    os.path.join(os.environ.get("ProgramFiles", r"C:\Program Files"), "Inno Setup 6", "ISCC.exe"),
    os.path.join(os.environ.get("LOCALAPPDATA", ""), "Programs", "Inno Setup 6", "ISCC.exe"),
]


def arg(name, default=None):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default


def find_iscc():
    given = arg("--iscc") or os.environ.get("MODUO_ISCC")
    if given:
        return given
    for p in ISCC_CANDIDATES:
        if os.path.isfile(p):
            return p
    found = shutil.which("ISCC")
    if found:
        return found
    raise SystemExit("找不到 ISCC.exe：装 Inno Setup 6，或者用 --iscc / 环境变量 MODUO_ISCC 指过去")


def pubspec_version(repo):
    with open(os.path.join(repo, "pubspec.yaml"), encoding="utf-8") as f:
        m = re.search(r"^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$", f.read(), re.M)
    if not m:
        raise SystemExit("pubspec.yaml 里的 version 不是 X.Y.Z+N")
    return m.group(1), m.group(2)


# 向导的两张图：右上角小图是应用图标；完成页左边的大图是 #121516 铺满、中间偏上放应用图标（100% 时宽 96），不放字。
# 按 Inno 6 现代样式要的几种缩放各出一份（100%～250%），源是 windows/runner/resources/app_icon.ico 里最大的那张。
WIZARD_SIZES = [(164, 314), (192, 386), (246, 459), (273, 556), (328, 628), (355, 697), (410, 797)]
SMALL_SIZES = [(55, 55), (64, 68), (83, 80), (92, 97), (110, 106), (119, 123), (138, 140)]


def make_images(work, repo):
    from PIL import Image
    icon = Image.open(os.path.join(repo, "windows", "runner", "resources", "app_icon.ico"))
    icon.size = max(icon.info.get("sizes", [icon.size]))
    icon = icon.convert("RGBA")
    big, small = [], []
    for i, (w, h) in enumerate(WIZARD_SIZES):
        side = round(96 * w / 164)
        im = Image.new("RGB", (w, h), (0x12, 0x15, 0x16))
        ic = icon.resize((side, side), Image.LANCZOS)
        im.paste(ic, ((w - side) // 2, round(h * 0.38) - side // 2), ic)
        p = os.path.join(work, f"wizard-{i}.bmp")
        im.save(p)
        big.append(p)
    for i, (w, h) in enumerate(SMALL_SIZES):
        side = min(w, h)
        im = Image.new("RGB", (w, h), (255, 255, 255))
        ic = icon.resize((side, side), Image.LANCZOS)
        im.paste(ic, ((w - side) // 2, (h - side) // 2), ic)
        p = os.path.join(work, f"small-{i}.bmp")
        im.save(p)
        small.append(p)
    with open(os.path.join(work, "images.iss"), "w", encoding="utf-8-sig", newline="\r\n") as f:
        f.write(f'#define WizardImages "{",".join(big)}"\n#define WizardSmallImages "{",".join(small)}"\n')


def main():
    build_dir = os.path.abspath(arg("--build-dir") or sys.exit(__doc__))
    out = os.path.abspath(arg("--out") or sys.exit(__doc__))
    test = "--test" in sys.argv
    pv, pb = pubspec_version(REPO)
    version, build = arg("--version", pv), arg("--build", pb)
    for need in ("Moduo.exe", "moduo-update.exe"):
        if not os.path.isfile(os.path.join(build_dir, need)):
            raise SystemExit(f"{build_dir} 里没有 {need}")
    iscc = find_iscc()
    names = release_files.check_tops(build_dir, extra_ignore={"logs"})
    src = os.path.join(REPO, "windows", "installer")
    work = tempfile.mkdtemp(prefix="moduo-installer-")
    try:
        for f in ("moduo.iss", "ChineseSimplified.isl"):
            shutil.copy(os.path.join(src, f), work)
        lines = []
        for n in sorted(names):
            if os.path.isdir(os.path.join(build_dir, n)):
                lines.append(f'Source: "{{#SourceDir}}\\{n}\\*"; DestDir: "{{app}}\\{n}"; Flags: ignoreversion recursesubdirs createallsubdirs')
            else:
                lines.append(f'Source: "{{#SourceDir}}\\{n}"; DestDir: "{{app}}"; Flags: ignoreversion')
        with open(os.path.join(work, "files.iss"), "w", encoding="utf-8-sig", newline="\r\n") as f:
            f.write("\n".join(lines) + "\n")
        make_images(work, REPO)
        os.makedirs(out, exist_ok=True)
        cmd = [iscc, "/Q", f"/DSourceDir={build_dir}", f"/DAppVersion={version}", f"/DAppBuild={build}", f"/DOutputDir={out}",
               f"/DIconFile={os.path.join(REPO, 'windows', 'runner', 'resources', 'app_icon.ico')}"]
        if test:
            cmd.append("/DTestInstall")
        cmd.append(os.path.join(work, "moduo.iss"))
        r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
        if r.returncode != 0:
            print(r.stdout[-3000:], r.stderr[-3000:])
            raise SystemExit(f"ISCC 失败（{r.returncode}）")
    finally:
        shutil.rmtree(work, ignore_errors=True)
    exe = os.path.join(out, f"Moduo-{version}-setup.exe")
    with open(exe, "rb") as f:
        h = hashlib.sha256(f.read()).hexdigest()
    print(f"安装包：{exe}，{os.path.getsize(exe) / 1048576:.1f} MB，sha256 {h}，版本 {version}（构建 {build}）"
          f"{'，测试用 AppId Moduo-Test' if test else ''}")


if __name__ == "__main__":
    main()
