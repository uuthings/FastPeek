#!/usr/bin/env python3
"""查界面文字的英文齐不齐：代码里每个 L("中文") 在 App/Shared/en.lproj/Localizable.strings 里都要有，占位符要对得上，没人用的要删，带字的不能存成 static let。

用法：python3 Scripts/strings.py         只查，有问题就退出 1
      python3 Scripts/strings.py --todo  把还没翻的按出现的地方列出来，粘进去填
"""
import collections, glob, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); os.chdir(ROOT)
TABLE = "App/Shared/en.lproj/Localizable.strings"
SKIP = ("/Fixture/", "/PreviewHost/")
EMPTY = ("个", "次")          # 英文里数后面不用跟字的
text = r'"((?:[^"\\]|\\.)*)"'
holes = lambda s: sorted(re.findall(r"%(?:\d+\$)?(?:\.\d+)?[@dfs]", re.sub(r"%%", "", s)), key=lambda h: h)
plain = lambda s: sorted(re.sub(r"\d+\$", "", h) for h in holes(s))

used, bad = collections.OrderedDict(), []
used_files = [f for f in sorted(glob.glob("Packages/FastPeekKit/Sources/**/*.swift", recursive=True) + glob.glob("App/**/*.swift", recursive=True)) if not any(s in f for s in SKIP)]
for f in used_files:
    src = re.sub(r"//[^\n]*", "", open(f, encoding="utf-8").read())
    for m in re.finditer(r"\bL\(\s*" + text + r"(?:\s*,\s*of:\s*" + text + ")?", src):
        key = m.group(1) + ("｜" + m.group(2) if m.group(2) else "")   # 同一个中文、两种英文：L("空闲", of: "内存")
        if "\\(" in key: bad.append(f"{f}：钥匙里不能拼变量：{key}")
        used.setdefault(key, f)
    # L(条件 ? "甲" : "乙") 上面认不出来，写成 条件 ? L("甲") : L("乙")
    for m in re.finditer(r'\bL\([^")\n]*\?\s*"[^\n]{0,30}', src): bad.append(f"{f}：L 里面套了条件，这样查不出来：{m.group(0)}")
    # 写成表的（传感器名字这类）在行末标 // L 才算；这里用原文再找一遍
    for line in open(f, encoding="utf-8"):
        if line.rstrip().endswith("// L"):
            for key in re.findall(text, line.split("// L")[0]):
                if re.search(r"[\u4e00-\u9fff]", key): used.setdefault(key, f)

# 语言在设置里换了以后界面会重建，存成 static let 的字不会跟着换
for f in used_files:
    src = re.sub(r"//[^\n]*", "", open(f, encoding="utf-8").read())
    for m in re.finditer(r"\bstatic let (\w+)[^\n]*?=", src):
        i, depth = m.end(), 0
        while i < len(src) and (depth or src[i] != "\n"): depth += (src[i] in "([{") - (src[i] in ")]}"); i += 1
        if re.search(r"\bL\(", src[m.end():i]): bad.append(f"{f}：{m.group(1)} 存成了 static let，换了语言它不会变")

have = {}
if os.path.exists(TABLE):
    for k, v in re.findall(r"^" + text + r"\s*=\s*" + text + r"\s*;", open(TABLE, encoding="utf-8").read(), re.M):
        if k in have: bad.append(f"写了两遍：{k}")
        have[k] = v
missing = [k for k in used if k not in have]
if "--todo" in sys.argv:
    last = None
    for k in missing:
        if used[k] != last: last = used[k]; print(f"\n// {last}")
        print(f'"{k}" = "";')
    sys.exit()
for k, v in have.items():
    if k not in used: bad.append(f"没人用了：{k}")
    elif plain(k) != plain(v): bad.append(f"占位符对不上：{k} → {v}")
    elif not v and k not in EMPTY: bad.append(f"还空着：{k}")
    elif re.search(r"[\u4e00-\u9fff]", v): bad.append(f"英文里还有中文：{k} → {v}")
bad += [f"没翻：{k}（{used[k]}）" for k in missing]
print("\n".join(bad) if len(bad) < 40 or "--all" in sys.argv else "\n".join(bad[:20]) + f"\n……一共 {len(bad)} 处")
print(f"界面上 {len(used)} 句，翻了 {len(used) - len(missing)} 句"); sys.exit(bool(bad))
