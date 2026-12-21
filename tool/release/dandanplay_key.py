# -*- coding: utf-8 -*-
r"""发版构建带的弹弹play 开放平台密钥：从仓库外的文件读，交给 flutter，用完把留下的痕迹清掉。

  python tool/release/dandanplay_key.py <密钥文件>        只说这个文件里有没有填好：有 / 没有 / 格式不对

密钥文件是 JSON：{"appId": "…", "appSecret": "…"}，不放进仓库。这里任何输出都不带值，出错时也只说是哪一种问题。

值怎么走：
- appSecret 的原文只在这个脚本里用。交给 flutter 的是简单加密过的一串：v1.<base64url(随机串)>.<base64url(密钥 XOR 随机串)>，
  两段一样长，不带 =，随机串每次编都重新生成；程序签名时按同样的办法解出来。appId 不加密。
- 这只是让人在程序、中间文件和进程列表里一搜搜不到原文。解开要的东西都在那一串里，程序的源码也是公开的，懂技术的人照样能
  还原；程序自己要用它，这一点避免不了。
- 加密过的那串写进一个临时文件，用 flutter 的 --dart-define-from-file 传，编完就删；我们自己起的命令行里只有这个文件的路径。
- flutter 自己会把它留在中间文件里（windows/flutter/ephemeral/generated_config.cmake、build 下由它生成的工程文件和
  MSBuild 记录、.dart_tool/flutter_build 下的 .dill 和 app.so），也会放进它起的子进程的命令行。文件编完由 scrub 按内容
  找出来删掉，下次构建会重新生成；子进程的命令行只在编的那一会儿存在，不落盘。
- 最后只有发版目录的 data\app.so 里有。哪里都不该有原文：scrub 顺便找一遍，找到就停下。
"""
import base64
import contextlib
import json
import os
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
from typing import NamedTuple

ID_DEFINE = "MODUO_DANDANPLAY_APP_ID"
SECRET_DEFINE = "MODUO_DANDANPLAY_APP_SECRET"

# 太短的值按内容找会误伤别的文件；真的密钥比这长得多。
MIN_SECRET = 8

TEMP_PREFIX = "moduo-defines-"
STALE_SECONDS = 3600


class Key(NamedTuple):
    app_id: str
    secret: str  # 原文，不交给别的程序
    sealed: str  # 交给 flutter 的那串


class NoKey(Exception):
    """没有可用的密钥；文字只说是哪一种情况，不带文件内容。"""


def seal(secret, pad=None):
    """appSecret 简单加密成 v1.<随机串>.<密钥 XOR 随机串>；pad 只在测试里给。"""
    raw = secret.encode("ascii")
    pad = secrets.token_bytes(len(raw)) if pad is None else pad
    mixed = bytes(a ^ b for a, b in zip(raw, pad, strict=True))
    return ".".join(["v1", *(base64.urlsafe_b64encode(x).decode("ascii").rstrip("=") for x in (pad, mixed))])


def load(path):
    """读密钥文件，返回 Key（每次加密得都不一样）；没有、没填、格式不对都抛 NoKey。"""
    try:
        with open(path, "rb") as f:
            raw = f.read()
    except FileNotFoundError:
        raise NoKey("没有（密钥文件不存在）") from None
    except OSError:
        raise NoKey("没有（密钥文件打不开）") from None
    # 解析的异常里带着文件原文，不能往外传。
    try:
        data = json.loads(raw.decode("utf-8-sig"))
    except ValueError:
        data = None
    if not isinstance(data, dict):
        raise NoKey("格式不对（不是 UTF-8 的 JSON 对象）")
    values = []
    for name in ("appId", "appSecret"):
        value = data.get(name)
        if value is None or value == "":
            raise NoKey(f"没有（{name} 是空的）")
        if not isinstance(value, str):
            raise NoKey(f"格式不对（{name} 不是字符串）")
        value = value.strip()
        if not value:
            raise NoKey(f"没有（{name} 是空的）")
        if any(not "!" <= c <= "~" for c in value):
            raise NoKey(f"格式不对（{name} 里有空格或别的不该有的字符）")
        values.append(value)
    if len(values[1]) < MIN_SECRET:
        raise NoKey("格式不对（appSecret 太短）")
    return Key(*values, seal(values[1]))


def forms(value):
    """一个值在文件和输出里可能的样子：原文、base64（三种对齐），各按 UTF-8 和 UTF-16（MSBuild 的记录）。"""
    raw = value.encode("ascii")
    texts = [raw]
    for shift in range(3):
        coded = base64.b64encode(b"\0" * shift + raw)
        # 只取完全由这个值决定的那一段：头尾的字符里混着相邻内容的位。
        texts.append(coded[-(-8 * shift // 6):8 * (shift + len(raw)) // 6])
    texts = [t for t in texts if len(t) >= 6]  # 太短的会到处都对得上
    return texts + [t.decode("ascii").encode("utf-16-le") for t in texts]


def redact(data, key):
    """把 key 的几个值从一段输出里抹掉。"""
    for value in key:
        for form in forms(value):
            data = data.replace(form, b"***")
    return data


@contextlib.contextmanager
def defines_file(key):
    """给 --dart-define-from-file 用的临时文件，出了 with 就删；顺手删掉以前被强行结束的构建留下的。"""
    base = tempfile.gettempdir()
    for name in os.listdir(base):
        old = os.path.join(base, name)
        if name.startswith(TEMP_PREFIX) and time.time() - os.path.getmtime(old) > STALE_SECONDS:
            shutil.rmtree(old, ignore_errors=True)
    folder = tempfile.mkdtemp(prefix=TEMP_PREFIX)
    try:
        path = os.path.join(folder, "defines.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump({ID_DEFINE: key.app_id, SECRET_DEFINE: key.sealed}, f)
        yield path
    finally:
        shutil.rmtree(folder)


def run(command, key, **kw):
    """跑 command，输出照原样转出来但抹掉 key 的值；返回退出码。"""
    sys.stdout.flush()
    p = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, **kw)
    out = getattr(sys.stdout, "buffer", None)
    for line in iter(p.stdout.readline, b""):
        line = redact(line, key)
        if out is None:
            sys.stdout.write(line.decode("utf-8", "replace"))
        else:
            out.write(line)
            out.flush()
    p.stdout.close()
    return p.wait()


def contains(path, *values):
    """文件里有没有 values（任何一种样子），按次序各返回一个。"""
    with open(path, "rb") as f:
        data = f.read()
    return [any(form in data for form in forms(value)) for value in values]


def leftovers(root):
    """flutter 会写东西、不进仓库的地方：build、.dart_tool、windows/flutter/ephemeral，和它崩溃时写的 flutter_NN.log。"""
    for part in ("build", ".dart_tool", os.path.join("windows", "flutter", "ephemeral")):
        for folder, _, names in os.walk(os.path.join(root, part)):
            for name in names:
                yield os.path.join(folder, name)
    for name in os.listdir(root):
        if name.startswith("flutter_") and name.endswith(".log"):
            yield os.path.join(root, name)


def scrub(root, key, keep=()):
    """删掉 leftovers 里带着密钥（加密过的也算）的文件，返回删了哪些（相对路径）；keep 里的留着。删不掉、或者哪个文件里有
    原文（keep 里的也算），就停下，有原文的都删掉。"""
    keep = {os.path.normcase(os.path.abspath(p)) for p in keep}
    removed, stuck, plain = [], [], []
    for path in leftovers(root):
        rel = os.path.relpath(path, root)
        try:
            bare, sealed = contains(path, key.secret, key.sealed)
            if bare:
                plain.append(rel)
            if bare or (sealed and os.path.normcase(os.path.abspath(path)) not in keep):
                os.remove(path)
                removed.append(rel)
        except OSError:
            stuck.append(rel)
    if stuck:
        raise SystemExit(f"这些文件打不开或删不掉，没法确认里面没有留下弹弹play 密钥：{stuck}")
    if plain:
        raise SystemExit(f"这些文件里有没加密的弹弹play 密钥（已删，这份构建不能用）：{plain}")
    return removed


def source_reads_key(root):
    """这份代码读不读构建时给的密钥。"""
    needle = SECRET_DEFINE.encode("ascii")
    for folder, _, names in os.walk(os.path.join(root, "lib")):
        for name in names:
            if name.endswith(".dart"):
                with open(os.path.join(folder, name), "rb") as f:
                    if needle in f.read():
                        return True
    return False


def main():
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(errors="backslashreplace")
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    try:
        load(sys.argv[1])
    except NoKey as e:
        raise SystemExit(f"弹弹play 密钥：{e}") from None
    print("弹弹play 密钥：有")


if __name__ == "__main__":
    main()
