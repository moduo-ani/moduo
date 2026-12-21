# -*- coding: utf-8 -*-
"""发版构建带弹弹play 密钥的测试，值都是编的，不碰真的密钥文件，也不真的编。

  python -I tool/release/test_dandanplay_key.py
"""
import base64
import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_release  # noqa: E402
import dandanplay_key as dk  # noqa: E402

ID = "fakeappid1"
SECRET = "Fake0Secret1For2Tests3Only4abcde"

# 固定的一组对照：程序里解码的测试也可以拿它对。随机串是 1、2、…、32。
SEALED = "v1.AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA.R2NoYTVVYmt7b389S2F9IkV3YGBmJVh2dWMvfX99e0U"


def unseal(text):
    """照 v1 的写法解一遍，和 seal 各写各的。"""
    version, pad, mixed = text.split(".")
    pad, mixed = (base64.b64decode(x.replace("-", "+").replace("_", "/") + "=" * (-len(x) % 4), validate=True) for x in (pad, mixed))
    if version != "v1" or len(pad) != len(mixed):
        raise ValueError(text)
    return bytes(p ^ m for p, m in zip(pad, mixed)).decode("ascii")


# 假的 flutter：和真的一样把值写进这几类文件、打到输出里。参数记下来，看命令行里有没有值。
FAKE_FLUTTER = r'''
import base64, json, os, sys
root, args = os.getcwd(), sys.argv[1:]
def write(rel, data):
    path = os.path.join(root, *rel.split("/"))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
write("args.json", json.dumps(args).encode())
defines = [a.partition("=")[2] for a in args if a.startswith("--dart-define-from-file=")]
secret, coded = b"", b""
if defines:
    with open(defines[0], encoding="utf-8") as f:
        values = json.load(f)
    secret = values["MODUO_DANDANPLAY_APP_SECRET"].encode()
    coded = b",".join(base64.b64encode(f"{k}={v}".encode()) for k, v in values.items())
    print("log", secret.decode(), coded.decode())
    print("err", secret.decode(), file=sys.stderr)
mode = os.environ.get("FAKE_MODE", "")
write("windows/flutter/ephemeral/generated_config.cmake", b'"DART_DEFINES=' + coded + b'"')
write("build/windows/x64/flutter/flutter_assemble.vcxproj", b"DART_DEFINES=" + coded)
write("build/windows/x64/flutter/x.tlog/custombuild.command.1.tlog", coded.decode().encode("utf-16"))
write(".dart_tool/flutter_build/0123/app.dill", b"\0\1" + secret + b"\2")
write("flutter_01.log", b"assemble --DartDefines=" + coded)
write("build/windows/x64/other.obj", b"nothing here")
out = "build/windows/x64/runner/Release/"
if mode == "fail":
    sys.exit(3)
write(out + "data/app.so", b"ELF" + (b"" if mode == "unused" else secret))
if mode == "extra":
    write(out + "data/kernel_blob.bin", secret)
if mode.startswith("plain:"):  # 假装原文混进了某个文件
    write(mode.partition(":")[2], b"x" + os.environ["FAKE_PLAIN"].encode() + b"y")
for name in ("Moduo.exe", "moduo-update.exe", "moduo-thumb.exe", "mpv-scripts/osc.lua", "THIRD_PARTY_LICENSES.txt",
             "licenses/README.txt"):
    write(out + name, b"x")
'''


class LoadTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = os.path.join(tmp.name, "key.json")

    def load(self, data):
        with open(self.path, "wb") as f:
            f.write(data if isinstance(data, bytes) else json.dumps(data).encode())
        return dk.load(self.path)

    def problem(self, data):
        with self.assertRaises(dk.NoKey) as c:
            self.load(data)
        self.assertNotIn(SECRET, str(c.exception))
        self.assertIsNone(c.exception.__cause__)
        self.assertTrue(c.exception.__suppress_context__ or c.exception.__context__ is None)
        return str(c.exception).partition("（")[0]

    def test_filled(self):
        text = json.dumps({"appId": ID, "appSecret": SECRET}, indent=2)
        seen = set()
        for data in ({"appId": ID, "appSecret": SECRET}, {"appId": ID, "appSecret": f" {SECRET}\n"}, b"\xef\xbb\xbf" + text.encode()):
            key = self.load(data)
            self.assertEqual((key.app_id, key.secret, unseal(key.sealed)), (ID, SECRET, SECRET))
            seen.add(key.sealed)
        self.assertEqual(len(seen), 3, "随机串每次都重新生成")

    def test_empty(self):
        for data in ({"appId": ID, "appSecret": ""}, {"appId": ID, "appSecret": "  "}, {"appId": ID},
                     {"appId": "", "appSecret": SECRET}, {"appId": ID, "appSecret": None}, {}):
            self.assertEqual(self.problem(data), "没有", data)

    def test_missing_file(self):
        with self.assertRaises(dk.NoKey) as c:
            dk.load(self.path + ".none")
        self.assertTrue(str(c.exception).startswith("没有"))

    def test_malformed(self):
        for data in (b"", b"\xff\xfe\x00", f'{{"appId": "{ID}", "appSecret": "{SECRET}"'.encode(),
                     f'{{"appId": "{ID}", "appSecret": {SECRET}}}'.encode(), [SECRET], {"appId": ID, "appSecret": 5},
                     json.dumps({"appId": ID, "appSecret": SECRET}).encode("utf-16"),
                     {"appId": ID, "appSecret": SECRET + " " + SECRET}, {"appId": ID, "appSecret": "密钥" + SECRET},
                     {"appId": ID, "appSecret": "short"}):
            self.assertEqual(self.problem(data), "格式不对", data)

    def test_command_line_check(self):
        script = os.path.join(os.path.dirname(os.path.abspath(dk.__file__)), "dandanplay_key.py")

        def check():
            r = subprocess.run([sys.executable, "-I", "-X", "utf8", script, self.path], capture_output=True,
                               encoding="utf-8")
            self.assertNotIn(SECRET, r.stdout + r.stderr)
            return r.returncode, (r.stdout + r.stderr).strip()

        self.load({"appId": ID, "appSecret": SECRET})
        self.assertEqual(check(), (0, "弹弹play 密钥：有"))
        with open(self.path, "w") as f:
            f.write("{" + SECRET)
        code, said = check()
        self.assertEqual(code, 1)
        self.assertIn("格式不对", said)


class SealTest(unittest.TestCase):
    def test_known_value(self):
        self.assertEqual(dk.seal(SECRET, bytes(range(1, 33))), SEALED)
        self.assertEqual(unseal(SEALED), SECRET)

    def test_round_trip(self):
        for secret in (SECRET, SECRET[:dk.MIN_SECRET], SECRET[:9], SECRET[:10], "!~" * 20):
            sealed = dk.seal(secret)
            self.assertEqual(unseal(sealed), secret)
            self.assertRegex(sealed, r"\Av1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\Z")
            pad, mixed = sealed.split(".")[1:]
            self.assertEqual(len(pad), len(mixed))
            for form in dk.forms(secret):
                self.assertNotIn(form, sealed.encode())

    def test_pad_must_be_as_long_as_the_secret(self):
        with self.assertRaises(ValueError):
            dk.seal(SECRET, b"short")


class FormsTest(unittest.TestCase):
    def test_every_base64_alignment(self):
        for before in range(7):
            for after in range(7):
                for length in (dk.MIN_SECRET, 9, 10, 32):
                    data = b"a" * before + SECRET[:length].encode() + b"z" * after
                    coded = base64.b64encode(data)
                    self.assertTrue(any(f in coded for f in dk.forms(SECRET[:length])), (before, after, length))

    def test_redact(self):
        line = f"a {SECRET} {ID} {SEALED} ".encode() + b" ".join(
            base64.b64encode(f"{dk.SECRET_DEFINE}={v}".encode()) for v in (SECRET, SEALED))
        clean = dk.redact(line, dk.Key(ID, SECRET, SEALED))
        for form in dk.forms(SECRET) + dk.forms(ID) + dk.forms(SEALED):
            self.assertNotIn(form, clean)
        self.assertTrue(clean.startswith(b"a *** *** *** "))
        self.assertEqual(dk.redact(b"plain line", dk.Key("a", SECRET, SEALED)), b"plain line")


class DefinesFileTest(unittest.TestCase):
    def test_removed_after_use_and_after_errors(self):
        with dk.defines_file(dk.Key(ID, SECRET, SEALED)) as path:
            with open(path, encoding="utf-8") as f:
                self.assertEqual(json.load(f), {dk.ID_DEFINE: ID, dk.SECRET_DEFINE: SEALED})
            self.assertEqual(dk.contains(path, SECRET), [False])
        self.assertFalse(os.path.exists(os.path.dirname(path)))
        with self.assertRaises(KeyError):
            with dk.defines_file(dk.Key(ID, SECRET, SEALED)) as path:
                raise KeyError
        self.assertFalse(os.path.exists(os.path.dirname(path)))

    def test_stale_ones_are_removed(self):
        with tempfile.TemporaryDirectory() as base, mock.patch.object(tempfile, "tempdir", base):
            old, new, other = (os.path.join(base, n) for n in (dk.TEMP_PREFIX + "old", dk.TEMP_PREFIX + "new", "other"))
            for d in (old, new, other):
                os.mkdir(d)
            for d in (old, other):
                os.utime(d, (time.time() - 2 * dk.STALE_SECONDS,) * 2)
            with dk.defines_file(dk.Key(ID, SECRET, SEALED)):
                pass
            self.assertEqual(sorted(os.listdir(base)), sorted(os.path.basename(d) for d in (new, other)))


class BuildTest(unittest.TestCase):
    """build_release.main 从头到尾，flutter 和 libmpv 是假的。"""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = os.path.join(tmp.name, "repo")
        self.out = os.path.join(self.root, "build", "windows", "x64", "runner", "Release")
        self.temp = os.path.join(tmp.name, "temp")
        os.makedirs(self.temp)
        self.source("const a = String.fromEnvironment('MODUO_DANDANPLAY_APP_SECRET');")
        self.key = os.path.join(tmp.name, "key.json")
        with open(self.key, "w", encoding="utf-8") as f:
            json.dump({"appId": ID, "appSecret": SECRET}, f)
        fake = os.path.join(tmp.name, "fake_flutter.py")
        with open(fake, "w", encoding="utf-8") as f:
            f.write(FAKE_FLUTTER)
        for args in (["init", "-q"], ["-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q",
                                      "--allow-empty", "-m", "x"]):
            subprocess.run(["git", "-C", self.root, *args], check=True)
        self.mpv = os.path.join(tmp.name, "libmpv-2.dll")
        open(self.mpv, "wb").close()
        env = {k: v for k, v in os.environ.items() if not k.startswith("MODUO_")}
        for p in (mock.patch.object(build_release, "ROOT", self.root), mock.patch.object(build_release, "OUT", self.out),
                  mock.patch.object(build_release, "flutter_command", lambda: [sys.executable, fake]),
                  mock.patch.object(build_release, "check_libmpv"), mock.patch.object(build_release, "check_update_key"),
                  mock.patch.object(tempfile, "tempdir", self.temp), mock.patch.dict(os.environ, env, clear=True)):
            p.start()
            self.addCleanup(p.stop)

    def source(self, text):
        os.makedirs(os.path.join(self.root, "lib"), exist_ok=True)
        with open(os.path.join(self.root, "lib", "a.dart"), "w") as f:
            f.write(text)

    def main(self, *args, mode=""):
        """跑一遍，返回 (停下的原因或 None, 输出)；顺便查原文哪里都没有，加密过的只在 app.so 里。"""
        raw = io.BytesIO()
        out = io.TextIOWrapper(raw, encoding="utf-8", write_through=True)
        os.environ["FAKE_MODE"] = mode
        os.environ["FAKE_PLAIN"] = SECRET
        self.sealed = None
        real = dk.seal

        def seal(secret):
            self.sealed = real(secret)
            return self.sealed

        reason = None
        with mock.patch.object(sys, "argv", ["build_release.py", "--libmpv", self.mpv, *args]), \
                mock.patch.object(dk, "seal", seal), contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            try:
                build_release.main()
            except SystemExit as e:
                reason = str(e)
        said = raw.getvalue()
        self.assertEqual(os.listdir(self.temp), [])
        args_file = os.path.join(self.root, "args.json")
        places = [*dk.leftovers(self.root), *([args_file] if os.path.exists(args_file) else [])]
        self.assertEqual([p for p in places if dk.contains(p, SECRET) != [False]], [])
        for form in dk.forms(SECRET):
            self.assertNotIn(form, said + str(reason).encode())
        if self.sealed:
            app_so = os.path.join(self.out, "data", "app.so")
            self.assertEqual([p for p in places if p != app_so and dk.contains(p, self.sealed) != [False]], [])
            for form in dk.forms(self.sealed):
                self.assertNotIn(form, said + str(reason).encode())
        return reason, said.decode("utf-8", "replace")

    def built(self):
        """(程序里的那串解开来是什么, 记录里写的)。"""
        with open(os.path.join(self.out, "build-commit.txt"), encoding="utf-8") as f:
            record = f.read()
        self.assertNotIn(SECRET, record)
        self.assertNotIn("v1.", record)
        with open(os.path.join(self.out, "data", "app.so"), "rb") as f:
            sealed = f.read().removeprefix(b"ELF").decode("ascii")
        return (unseal(sealed) if sealed else None,
                [line for line in record.splitlines() if line.startswith("dandanplay_key=")])

    def test_with_key(self):
        reason, said = self.main("--dandanplay-key", self.key)
        self.assertIsNone(reason)
        self.assertIn("log *** ", said)
        self.assertIn("清掉了 5 个", said)
        self.assertIn("弹弹play 密钥有", said)
        self.assertEqual(self.built(), (SECRET, ["dandanplay_key=yes"]))
        self.assertTrue(os.path.exists(os.path.join(self.root, "build", "windows", "x64", "other.obj")))
        # 不重新编时照上次记的写
        reason, said = self.main("--no-build", "--dandanplay-key", self.key + ".none")
        self.assertIsNone(reason)
        self.assertEqual(self.built(), (SECRET, ["dandanplay_key=yes"]))
        # 接着编一份不带的，不会还留着
        reason, _ = self.main("--no-dandanplay-key")
        self.assertIsNone(reason)
        self.assertEqual(self.built(), (None, ["dandanplay_key=no"]))

    def test_key_from_environment(self):
        os.environ["MODUO_DANDANPLAY_KEY_FILE"] = self.key
        self.assertIsNone(self.main()[0])
        self.assertEqual(self.built(), (SECRET, ["dandanplay_key=yes"]))
        self.assertIsNone(self.main("--no-dandanplay-key")[0])
        self.assertEqual(self.built(), (None, ["dandanplay_key=no"]))

    def test_no_key_given_still_builds(self):
        self.assertIsNone(self.main()[0])
        self.assertEqual(self.built(), (None, ["dandanplay_key=no"]))
        with open(os.path.join(self.root, "args.json")) as f:
            self.assertEqual(json.load(f), ["build", "windows", "--release", "--no-pub"])

    def test_unusable_key_stops_before_building(self):
        with open(self.key, "w") as f:
            json.dump({"appId": ID, "appSecret": ""}, f)
        for path, said in ((self.key, "没有"), (self.key + ".none", "没有")):
            reason, _ = self.main("--dandanplay-key", path)
            self.assertIn(f"弹弹play 密钥：{said}", reason)
            self.assertIn("--no-dandanplay-key", reason)
        with open(self.key, "w") as f:
            f.write(SECRET)
        self.assertIn("弹弹play 密钥：格式不对", self.main("--dandanplay-key", self.key)[0])
        self.assertFalse(os.path.exists(os.path.join(self.root, "args.json")))

    def test_failed_build_is_cleaned_too(self):
        reason, said = self.main("--dandanplay-key", self.key, mode="fail")
        self.assertIn("flutter build 失败（3）", reason)
        self.assertIn("清掉了 5 个", said)

    def test_key_must_reach_the_program(self):
        self.assertIn("编出来的程序里没有", self.main("--dandanplay-key", self.key, mode="unused")[0])
        self.source("// 不读密钥的旧代码")
        reason, said = self.main("--dandanplay-key", self.key, mode="unused")
        self.assertIsNone(reason)
        self.assertIn("这份代码不读弹弹play 密钥", said)
        self.assertEqual(self.built(), (None, ["dandanplay_key=no"]))

    def test_plain_text_anywhere_stops_the_release(self):
        for place in ("build/windows/x64/runner/Release/data/app.so", "build/windows/x64/other.obj", ".dart_tool/x.txt"):
            reason, _ = self.main("--dandanplay-key", self.key, mode="plain:" + place)
            self.assertIn("没加密的弹弹play 密钥", reason)
            self.assertIn(os.path.basename(place), reason)
            self.assertFalse(os.path.exists(os.path.join(self.root, *place.split("/"))))

    def test_nothing_else_in_the_release_folder(self):
        self.assertIn("kernel_blob.bin", self.main("--dandanplay-key", self.key, mode="extra")[0])


if __name__ == "__main__":
    unittest.main()
