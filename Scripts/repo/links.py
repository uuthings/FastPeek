#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""查每份 md 里指到仓库内的链接和图片：文件在不在 Git 里，锚点对不对。跑法：python3 Scripts/repo/links.py
没暂存的新文件不算在，所以先 git add 再跑。"""
import os, re, subprocess, sys, unicodedata
from pathlib import Path

os.chdir(Path(__file__).resolve().parents[2])
have = {f for f in subprocess.run(["git", "ls-files", "-z"], capture_output=True, text=True, check=True).stdout.split("\0") if f and os.path.exists(f)}
folders = {str(p) for f in have for p in Path(f).parents}
pages = {f: re.sub(r"```.*?```", "", open(f, encoding="utf-8").read(), flags=re.S) for f in sorted(have) if f.endswith(".md")}


def slug(h):
    """GitHub 给标题起的锚点"""
    h = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", re.sub(r"[`*]", "", h.strip())).lower()
    return "".join(c for c in h if c.isalnum() or c in " -_" or unicodedata.category(c).startswith("L")).replace(" ", "-")


heads = {f: {slug(m) for m in re.findall(r"^#{1,6} (.+)$", t, re.M)} for f, t in pages.items()}
bad = n = 0
for f, t in pages.items():
    for u in re.findall(r"\]\(<?([^)\s>]+)>?\)", t) + re.findall(r'(?:src|srcset|href)="([^"\s]+)"', t):
        if re.match(r"[a-z]+:", u): continue
        n += 1; path, _, anchor = u.partition("#"); to = os.path.normpath(os.path.join(os.path.dirname(f), path)) if path else f
        if to not in have and to not in folders: print(f"没有：{f} → {u}"); bad += 1
        elif anchor and to.endswith(".md") and anchor not in heads[to]: print(f"锚点不对：{f} → {u}"); bad += 1
print(f"{len(pages)} 份，{n} 个链接，不对的 {bad} 个"); sys.exit(bool(bad))
