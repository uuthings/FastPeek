#!/usr/bin/env python3
"""把另外写好的英文并进 App/Shared/en.lproj/Localizable.strings。

用法：python3 Scripts/merge-strings.py 文件.strings …   新的放进同名的那一段（文件里写 /* 段名 */），没有这一段就在末尾新开一段；
                                                      表里已有、写得不一样的只列出来，加 --take 才换掉
      python3 Scripts/merge-strings.py --prune        删掉没人用的（照 Scripts/strings.py 说的），连空了的段一起删
"""
import os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TABLE = f"{ROOT}/App/Shared/en.lproj/Localizable.strings"
PAIR = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;\s*$')
files = [os.path.abspath(a) for a in sys.argv[1:] if not a.startswith("--")]
if set(a for a in sys.argv[1:] if a.startswith("--")) - {"--take", "--prune"} or not files and "--prune" not in sys.argv: sys.exit(__doc__)
lines = open(TABLE, encoding="utf-8").read().split("\n")


def save(): open(TABLE, "w", encoding="utf-8").write(re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).rstrip() + "\n")


def where(key):
    for i, l in enumerate(lines):
        m = PAIR.match(l)
        if m and m[1] == key: return i, m[2]
    return None, None


def section(name):
    """这一段最后一条的下一行"""
    at = next((i for i, l in enumerate(lines) if l.strip() == f"/* {name} */"), None)
    if at is None:
        while lines and not lines[-1].strip(): lines.pop()
        lines.extend(["", f"/* {name} */"]); return len(lines)
    end = at + 1
    for i in range(at + 1, len(lines)):
        if lines[i].startswith("/*"): break
        if lines[i].strip(): end = i + 1
    return end


if "--prune" in sys.argv:
    out = subprocess.run([sys.executable, f"{ROOT}/Scripts/strings.py", "--all"], capture_output=True, text=True).stdout
    dead = {l.split("：", 1)[1] for l in out.split("\n") if l.startswith("没人用了：")}
    keep = [l for l in lines if not (PAIR.match(l) and PAIR.match(l)[1] in dead)]; lines = []
    for i, l in enumerate(keep):
        if l.startswith("/*") and l.rstrip().endswith("*/") and not PAIR.match(next((x for x in keep[i + 1:] if x.strip()), "")): continue
        lines.append(l)
    save(); print(f"删了 {len(dead)} 句没人用的")
new = same = took = 0
for f in files:
    part = os.path.splitext(os.path.basename(f))[0]
    for l in open(f, encoding="utf-8"):
        c = re.match(r"^/\*\s*(.+?)\s*\*/\s*$", l)
        if c: part = c[1]; continue
        m = PAIR.match(l.rstrip("\n"))
        if not m:
            if l.strip() and not l.lstrip().startswith("//"): print("看不懂：", l.rstrip())
            continue
        k, v = m.groups(); i, old = where(k)
        if i is None: lines.insert(section(part), f'"{k}" = "{v}";'); new += 1
        elif old == v: same += 1
        elif "--take" in sys.argv: lines[i] = f'"{k}" = "{v}";'; took += 1
        else: print(f"不一样：{k}\n   表里 {old}\n   新的 {v}")
if files: save(); print(f"新加 {new}，原来就有 {same}，换掉 {took}")
