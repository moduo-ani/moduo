# -*- coding: utf-8 -*-
"""汇总 Windows 构建编进 rust_lib_nipaplay.dll 的 Rust crate 的许可证，写 licenses/rust-crates.txt。

  python tool/release/rust_licenses.py

用 `cargo tree --offline --locked --target x86_64-pc-windows-msvc -e normal` 列出 crate，从本机 cargo registry
（或仓库里的路径依赖）读各 crate 根目录的 LICENSE* / COPYING* / NOTICE* / UNLICENSE*。内容一样的许可证文本合成一段，
段头列出用到它的 crate。不联网：crate 要已经在本机 registry 里（构建过一次就有）。换了 Cargo.lock 以后重跑。
"""
import glob
import hashlib
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RUST = os.path.join(ROOT, "rust")
OUT = os.path.join(ROOT, "licenses", "rust-crates.txt")
CARGO_HOME = os.environ.get("CARGO_HOME", os.path.join(os.path.expanduser("~"), ".cargo"))
LICENSE_FILE = re.compile(r"^(licen[cs]e|copying|notice|unlicense)([-_.].*)?$", re.I)


def crates():
    out = subprocess.run(
        ["cargo", "tree", "--offline", "--locked", "--target", "x86_64-pc-windows-msvc", "-e", "normal",
         "--prefix", "none", "-f", "{p}|{l}"],
        cwd=RUST, capture_output=True, text=True, encoding="utf-8")
    if out.returncode != 0:
        raise SystemExit(out.stderr[-2000:])
    seen = {}
    for line in out.stdout.splitlines():
        line = line.replace(" (*)", "").strip()
        if not line:
            continue
        pkg, _, lic = line.partition("|")
        m = re.match(r"^(\S+) v(\S+)(?: \((.+)\))?$", pkg)
        if not m:
            continue
        name, ver, path = m.groups()
        seen[(name, ver)] = (lic.strip(), path)
    return seen


def crate_dir(name, ver, path):
    if path and os.path.isdir(path):
        return path
    hits = glob.glob(os.path.join(CARGO_HOME, "registry", "src", "*", f"{name}-{ver}"))
    return hits[0] if hits else None


def main():
    groups = {}      # 文本哈希 -> (文本, [crate...])
    no_file = []
    for (name, ver), (lic, path) in sorted(crates().items()):
        if name == "rust_lib_nipaplay":
            continue
        d = crate_dir(name, ver, path)
        label = f"{name} {ver}" + (f" ({lic})" if lic else "")
        files = sorted(f for f in os.listdir(d) if LICENSE_FILE.match(f) and os.path.isfile(os.path.join(d, f))) if d else []
        if not files:
            no_file.append(label)
            continue
        for f in files:
            with open(os.path.join(d, f), "rb") as fh:
                text = fh.read().decode("utf-8", "replace").replace("\r\n", "\n").strip()
            key = hashlib.sha256(text.encode("utf-8")).hexdigest()
            groups.setdefault(key, (text, []))[1].append(f"{label} [{f}]")
    lines = [
        "Rust crates compiled into rust_lib_nipaplay.dll (Windows build).",
        "编进 rust_lib_nipaplay.dll 的 Rust crate 和它们的许可证（tool/release/rust_licenses.py 生成，不要手改）。",
        "Where a crate offers a choice (e.g. \"MIT OR Apache-2.0\"), Moduo uses it under any of the listed licenses.",
        "",
    ]
    for text, users in sorted(groups.values(), key=lambda g: g[1][0].lower()):
        lines.append("=" * 80)
        lines.append("Used by:")
        lines += [f"  {u}" for u in users]
        lines.append("-" * 80)
        lines.append(text)
        lines.append("")
    if no_file:
        lines.append("=" * 80)
        lines.append("No license file in the published crate; licensed as declared (texts in licenses/texts/):")
        lines += [f"  {x}" for x in no_file]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"{sum(len(g[1]) for g in groups.values())} 个许可证文件、{len(groups)} 段不同的文本、{len(no_file)} 个 crate 没带文件 -> {OUT}")


if __name__ == "__main__":
    sys.exit(main())
