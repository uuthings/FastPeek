#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""公开范围检查：不该公开的，拦在提交和推送之前。查的是 Git 里的内容，不是工作区。

  python3 Scripts/repo/check.py staged            整个暂存区，就是下一次提交的全部内容；连同提交用的身份
  python3 Scripts/repo/check.py tree [提交]       某一次提交的全部文件，不写是 HEAD
  python3 Scripts/repo/check.py history [引用 …]  能走到的每一次提交：全部文件版本、作者、提交说明；不写是 HEAD
  python3 Scripts/repo/check.py pre-push          给 .githooks/pre-push 用，从标准输入读要推的引用

查这些：路径和类型在不在白名单里、多大、图片有没有人看过（images.json）、本机路径、私钥、邮箱、
不是文档专用的 IP 和物理地址、私人词、密钥（gitleaks）。
私人词不写在仓库里，从 .local/private-words.txt 读，一行一个，# 开头的不算；也可以用 PRIVATE_WORDS 指到别的文件。没有这个文件就不查这一样。
"""
import hashlib, ipaddress, json, os, re, subprocess, sys, tempfile
from pathlib import Path, PurePosixPath

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import gitleaks

MB = 1_000_000
# 路径和类型的白名单。要公开新的目录、新的类型，先想清楚为什么，再加在这里
ALLOWED = [re.compile(p) for p in (
    r"(README|README\.en|THIRD_PARTY_NOTICES|PRIVACY|SECURITY|AGENTS|CLAUDE)\.md|LICENSE|project\.yml|\.gitignore|\.gitleaks\.toml",
    r"\.githooks/(pre-commit|pre-push)",
    r"\.github/ISSUE_TEMPLATE/(bug_report|feature_request|config)\.yml|\.github/workflows/check\.yml",
    r"App/Signing\.xcconfig|App/(Agent|Window|Shared)/(en\.lproj/)?\w+\.(swift|c|plist|strings|entitlements)|App/Window/Licenses\.txt",
    r"App/Icon/AppIcon\.icon/(icon\.json|Assets/(light|dark)\.heic)",
    r"Packages/FastPeekKit/Package\.swift|Packages/FastPeekKit/(Sources|Tests|Previews|Tools)/([\w+-]+/)*[\w+-]+\.(swift|c|m|h|inc|py|sh)",
    r"Packages/FastPeekKit/Sources/Probe/LICENSE-Stats\.txt|Packages/FastPeekKit/Sources/Probe/include/module\.modulemap|Packages/FastPeekKit/Sources/Fixture/Resources/fixture\.json",
    r"Scripts/([a-z]+/)?[a-z_-]+\.(sh|py|swift|c)|Scripts/repo/images\.json",
    r"docs/(README|01-功能清单|02-技术方案|03-读数方法|04-设计要求|安装与更新|install\.en|发布流程)\.md",
    r"design/README\.md|design/glyphs\.json|design/sample/\w+\.js|design/icon/(light|dark)\.png|design/tools/(app-icon\.swift|export-(fixture|glyphs)\.mjs)",
    r"assets/[a-z0-9-]+\.png",
)]
# 再加白名单也不许进的：装好的东西、密钥、数据库、日志、录像
FORBIDDEN = re.compile(r"(^|/)(memory|\.local|\.build|build|DerivedData|Vendor|node_modules|xcuserdata|\.ssh)(/|$)|(^|/)(\.env(\..+)?|auth\.json|credentials(\..+)?|\.DS_Store|\.gitleaksignore)$"
                       r"|\.(p8|p12|pfx|pem|key|cer|keychain(-db)?|mobileprovision|provisionprofile|app|dmg|pkg|zip|gz|tar|xcarchive|xcresult|dSYM|log|sqlite|db|mov|mp4|plist\.bak)(/|$)", re.I)
IMAGES = {".png": b"\x89PNG\r\n\x1a\n", ".heic": b"ftyp"}
TEXT_MAX, IMAGE_MAX = MB, 400_000

HOME = re.compile(r"/(?:Users|home)/([A-Za-z0-9._-]+)")
KEY = re.compile(r"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----")
MAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}")
IPV4 = re.compile(r"(?<![\w.])(?:\d{1,3}\.){3}\d{1,3}(?![\w]|\.\d)")
IPV6 = re.compile(r"(?<![\w:.])(?=[0-9a-fA-F:]*[0-9a-fA-F]{3})(?:[0-9a-fA-F]{0,4}:){3,7}[0-9a-fA-F]{0,4}(?![\w:]|\.\d)")
MAC = re.compile(r"(?<![\w:-])[0-9a-fA-F]{2}(?:[:-][0-9a-fA-F]{2}){5}(?![\w:-])")
NOREPLY = re.compile(r"(?:\d+\+)?[A-Za-z0-9-]+@users\.noreply\.github\.com|noreply@github\.com", re.I)

# 写在公开内容里没关系的：文档专用的地址段、本机、家家都知道的公共 DNS，和几个假的物理地址
NETS = [ipaddress.ip_network(n) for n in ("192.0.2.0/24", "198.51.100.0/24", "203.0.113.0/24", "198.18.0.0/15", "127.0.0.0/8", "0.0.0.0/32", "2001:db8::/32", "::1/128", "::ffff:127.0.0.0/104")]
PUBLIC_DNS = {"223.5.5.5", "1.1.1.1", "8.8.8.8"}
MACS = re.compile(r"00[:-]00[:-]5e[:-]00[:-]53[:-]..|02[:-]00[:-]00[:-](00[:-]00[:-]00|aa[:-]bb[:-]cc)", re.I)
MAILS = {"support@uuthings.com", "git@github.com"}
# 第三方许可的原文，里面有作者自己写的邮箱，照原样留着
MAILS_FREE = {"App/Window/Licenses.txt"}
HOMES = {"x", "Shared"}


def private_words(repo):
    f = Path(os.environ.get("PRIVATE_WORDS") or repo / ".local/private-words.txt")
    if not f.is_file(): return []
    return [w for w in (l.strip() for l in f.read_text(encoding="utf-8").splitlines()) if w and not w.startswith("#")]


class Check:
    def __init__(self, repo="."):
        self.repo = Path(subprocess.check_output(["git", "-C", str(repo), "rev-parse", "--show-toplevel"], text=True).strip())
        self.words = private_words(self.repo)
        # 图片名单照要提交的那一份算，不看工作区
        self.bad, self.seen, self.commits, self.scan, self.images = set(), set(), 0, {}, {}

    def git(self, *a):
        r = subprocess.run(["git", "-C", str(self.repo), *a], capture_output=True)
        if r.returncode: raise SystemExit(f"git {a[0]} 没成")
        return r.stdout

    def say(self, where, what): self.bad.add(f"{where}：{what}")

    # ———— 一份文字里有没有不该有的 ————
    def text(self, name, s):
        def line(m): return f"{name}:{s.count(chr(10), 0, m.start()) + 1}"
        for m in HOME.finditer(s):
            if m[1] not in HOMES: self.say(line(m), "有本机路径")
        for m in KEY.finditer(s): self.say(line(m), "有私钥")
        for m in MAIL.finditer(s):
            if name not in MAILS_FREE and m[0] not in MAILS and not NOREPLY.fullmatch(m[0]): self.say(line(m), "有邮箱")
        for m in IPV4.finditer(s):
            try: ip = ipaddress.ip_address(m[0])
            except ValueError: continue
            if m[0] not in PUBLIC_DNS and not any(ip in n for n in NETS): self.say(line(m), "有不是文档专用的 IP")
        for m in MAC.finditer(s):
            if not MACS.fullmatch(m[0]): self.say(line(m), "有不是文档专用的物理地址")
        for m in IPV6.finditer(s):
            if MAC.fullmatch(m[0]): continue
            try: ip = ipaddress.ip_address(m[0])
            except ValueError: continue
            if not any(ip in n for n in NETS): self.say(line(m), "有不是文档专用的 IPv6")
        low = s.casefold()
        for w in self.words:
            i = low.find(w.casefold())
            if i >= 0: self.say(f"{name}:{low.count(chr(10), 0, i) + 1}", "有私人词")          # 不把词印出来，日志也可能被人看到

    def file(self, mode, oid, name):
        if (mode, oid, name) in self.seen: return
        self.seen.add((mode, oid, name))
        if FORBIDDEN.search(name): return self.say(name, "这类文件不能进仓库")
        if not any(p.fullmatch(name) for p in ALLOWED): return self.say(name, "不在公开范围的白名单里")
        if mode not in ("100644", "100755"): return self.say(name, "是软链接或者子模块")
        for w in self.words:
            if w.casefold() in name.casefold(): self.say("文件名", "有私人词")
        data, kind = self.git("cat-file", "blob", oid), PurePosixPath(name).suffix
        if kind in IMAGES:
            if len(data) > IMAGE_MAX: self.say(name, f"图片超过 {IMAGE_MAX // 1000} KB")
            if IMAGES[kind] not in data[:12]: self.say(name, "内容不是这种图片")
            sha = hashlib.sha256(data).hexdigest()
            if sha not in self.images.get(name, []): self.say(name, f"图片还没有人看过。放大看一遍，确认没有私人内容，再记进 Scripts/repo/images.json：{sha}")
            return
        if len(data) > TEXT_MAX: return self.say(name, f"超过 {TEXT_MAX // MB} MB")
        try: s = data.decode("utf-8")
        except UnicodeDecodeError: return self.say(name, "不是文字，也不是认得的图片")
        if "\0" in s: return self.say(name, "不是文字，也不是认得的图片")
        self.text(name, s); self.scan[f"files/{oid}/{name}"] = data

    def reviewed(self, spec):
        """看过的图片名单。历史里删掉过的图也要留在名单里"""
        r = subprocess.run(["git", "-C", str(self.repo), "show", f"{spec}:Scripts/repo/images.json"], capture_output=True)
        for name, shas in (json.loads(r.stdout) if r.returncode == 0 else {}).items(): self.images.setdefault(name, []).extend(shas)

    def email(self, where, who):
        m = re.search(r"<([^<>]*)>", who)
        if not m or not NOREPLY.fullmatch(m[1]): self.say(where, "邮箱要用 GitHub 的 noreply 地址")

    # ———— 三种查法 ————
    def staged(self):
        self.reviewed("")
        for r in filter(None, self.git("ls-files", "--stage", "-z").split(b"\0")):
            head, name = r.split(b"\t", 1); mode, oid, stage = head.decode().split(); name = name.decode()
            if stage != "0": self.say(name, "还有没解决的冲突")
            else: self.file(mode, oid, name)
        for role in ("GIT_AUTHOR_IDENT", "GIT_COMMITTER_IDENT"): self.email(role, self.git("var", role).decode())

    def tree(self, ref):
        for r in filter(None, self.git("ls-tree", "-rz", "--full-tree", ref).split(b"\0")):
            head, name = r.split(b"\t", 1); mode, _, oid = head.decode().split(); self.file(mode, oid, name.decode())

    def history(self, refs):
        tips = []
        for ref in refs:
            oid = self.git("rev-parse", "--verify", "--end-of-options", ref).decode().strip()
            while self.git("cat-file", "-t", oid).strip() == b"tag":          # 标签上也写着人和话
                s = self.git("cat-file", "tag", oid).decode("utf-8", "replace"); who = re.search(r"^tagger (.*)$", s, re.M)
                if who: self.email("标签 " + oid[:9], who[1])
                self.text("标签 " + oid[:9], re.sub(r"^tagger .*$", "", s, flags=re.M)); self.scan[f"tags/{oid}"] = s.encode(); oid = s.split("\n")[0].split()[1]
            self.reviewed(oid); tips.append(oid)
        for c in self.git("rev-list", *tips).decode().split():
            self.commits += 1; raw = self.git("cat-file", "commit", c); s = raw.decode("utf-8", "replace")
            for role in ("author", "committer"): self.email(f"提交 {c[:9]} 的 {role}", re.search(rf"^{role} (.*)$", s, re.M)[1])
            self.text("提交 " + c[:9], re.sub(r"^(author|committer) .*$", "", s, flags=re.M)); self.scan[f"commits/{c}"] = raw; self.tree(c)

    def secrets(self):
        with tempfile.TemporaryDirectory(prefix="fastpeek-check-") as d:
            src = Path(d) / "src"
            for name, data in self.scan.items():
                f = src / name; f.parent.mkdir(parents=True, exist_ok=True); f.write_bytes(data)
            src.mkdir(exist_ok=True)
            for rule, where in gitleaks.scan(src, HERE.parents[1] / ".gitleaks.toml"):
                self.say(re.sub(r"^files/[0-9a-f]+/", "", where), f"像是密钥（gitleaks：{rule}）")

    def finish(self):
        self.secrets()
        if self.bad:
            for b in sorted(self.bad)[:60]: print("✘ " + b, file=sys.stderr)
            if len(self.bad) > 60: print(f"还有 {len(self.bad) - 60} 条", file=sys.stderr)
            raise SystemExit(1)
        print(f"公开范围没问题：{len(self.seen)} 份文件" + (f"，{self.commits} 次提交" if self.commits else "") + ("" if self.words else "。没有私人词名单，那一样没查"))


def main():
    a = sys.argv[1:]; how = a[0] if a else ""
    c = Check()
    if how == "staged" and len(a) == 1: c.staged()
    elif how == "tree" and len(a) < 3: ref = a[1] if len(a) > 1 else "HEAD"; c.reviewed(ref); c.tree(ref)
    elif how == "history": c.history(a[1:] or ["HEAD"])
    elif how == "pre-push" and len(a) == 1:
        refs = [f[1] for f in (l.split() for l in sys.stdin) if len(f) == 4 and set(f[1]) != {"0"}]
        if not refs: return print("没有要推的内容")
        c.history(refs)
    else: raise SystemExit(__doc__)
    c.finish()


if __name__ == "__main__": main()
