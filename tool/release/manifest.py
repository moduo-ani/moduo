# -*- coding: utf-8 -*-
r"""发版副本的文件清单：每个文件的相对路径（反斜杠）和大小，一行一个；dkp\、Anime\、logs\（用户数据和日志）不算。

  python manifest.py <目录> <输出 files.txt>               写清单
  python manifest.py --diff <旧 files.txt> <新 files.txt>   比两份：多了、少了、大小变了
  python manifest.py names <干净构建的 files.txt>           按清单重新生成 windows/installer/allowed_top.txt
                                                          （构建里加了新产物、有人看过以后再用）
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import release_files  # noqa: E402

SKIP = {"dkp", "anime", "logs"}


def listing(root):
    rows = []
    for d, dirs, files in os.walk(root):
        if os.path.relpath(d, root) == ".":
            dirs[:] = [x for x in dirs if x.lower() not in SKIP]
        for f in files:
            p = os.path.join(d, f)
            rows.append((os.path.relpath(p, root).replace("/", "\\"), os.path.getsize(p)))
    return sorted(rows)


def read(path):
    out = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            name, _, size = line.rstrip("\n").partition("\t")
            if name:
                out[name.replace("/", "\\")] = int(size)
    return out


def main():
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    if sys.argv[1] == "--diff":
        old, new = read(sys.argv[2]), read(sys.argv[3])
        print("多了：", sorted(set(new) - set(old)) or "无")
        print("少了：", sorted(set(old) - set(new)) or "无")
        changed = sorted(k for k in set(old) & set(new) if old[k] != new[k])
        print(f"大小变了 {len(changed)} 个：", changed)
    elif sys.argv[1] == "names":
        tops = sorted({name.split("\\")[0] for name in read(sys.argv[2])} - release_files.COPY_IGNORE, key=str.lower)
        with open(release_files.NAMES, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(tops) + "\n")
        print(len(tops), "个名字 ->", release_files.NAMES)
    else:
        rows = listing(sys.argv[1])
        with open(sys.argv[2], "w", encoding="utf-8", newline="\n") as f:
            for name, size in rows:
                f.write(f"{name}\t{size}\n")
        print(len(rows), "个文件 ->", sys.argv[2])


if __name__ == "__main__":
    main()
