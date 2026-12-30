#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""证明 check.py 该拦的拦得住、该放的放得过。每条都在临时仓库里真的提交、真的查。跑法：python3 Scripts/repo/test_check.py"""
import os, re, shutil, subprocess, sys, tempfile, unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ME = "me <1+me@users.noreply.github.com>"
PNG = b"\x89PNG\r\n\x1a\n" + b"0" * 64
Z = "0" * 40
# 下面这些要是连着写，这个文件自己就过不了检查
HOME = "/Us" + "ers/someone/a"
MAIL = "someone@" + "example.com"
IP = "10.1." + "2.3"
IP6 = "fd00:1234:" + "5678::1"
MAC = "a4:83:" + "e7:12:34:56"
PEM = "-----BEGIN " + "PRIVATE KEY-----"
TOKEN = "gh" + "p_" + "x7Kq2Vb9Lm4Rt8Wz1Ny6Pc3Hd5Jf0Gs7Ua2E"


class Repo:
    def __init__(self):
        self.dir = Path(tempfile.mkdtemp(prefix="fastpeek-test-")); self.words = self.dir.parent / (self.dir.name + ".words")
        self.git("init", "-q", "-b", "main"); self.who(ME); self.put("README.md", "# 好的\n"); self.put("Scripts/repo/images.json", "{}\n"); self.commit()

    def git(self, *a): return subprocess.check_output(["git", "-C", str(self.dir), *a], text=True, stderr=subprocess.STDOUT).strip()
    def who(self, s):
        name, mail = s[:-1].split(" <"); self.git("config", "user.name", name); self.git("config", "user.email", mail)

    def put(self, name, body, add=True):
        f = self.dir / name; f.parent.mkdir(parents=True, exist_ok=True); f.write_bytes(body if isinstance(body, bytes) else body.encode())
        if add: self.git("add", "-f", name)

    def commit(self, text="docs: something"): self.git("-c", "core.hooksPath=/dev/null", "commit", "-q", "--allow-empty", "-m", text); return self.git("rev-parse", "HEAD")

    def check(self, *how, stdin=""):
        env = {**os.environ, "PRIVATE_WORDS": str(self.words)}
        r = subprocess.run([sys.executable, str(HERE / "check.py"), *how], cwd=self.dir, env=env, input=stdin, capture_output=True, text=True)
        return r.returncode, r.stdout + r.stderr

    def end(self): shutil.rmtree(self.dir, ignore_errors=True); self.words.unlink(missing_ok=True)


class Checks(unittest.TestCase):
    def setUp(self): self.r = Repo(); self.addCleanup(self.r.end)
    def ok(self, *how, **k): code, out = self.r.check(*how, **k); self.assertEqual(code, 0, out)
    def no(self, word, *how, **k):
        code, out = self.r.check(*how, **k); self.assertEqual(code, 1, out); self.assertIn(word, out); return out

    def test_clean(self): self.ok("staged"); self.ok("tree"); self.ok("history")

    def test_paths(self):
        for name, word in (("notes/plan.md", "白名单"), ("docs/06-随便.md", "白名单"), ("design/proto/a.js", "白名单"), ("assets/a.svg", "白名单"), ("memory/now.md", "这类文件"), (".local/a.md", "这类文件"),
                           ("App/Agent/key.p12", "这类文件"), ("Vendor/a.txt", "这类文件"), (".env", "这类文件"), ("a.dmg", "这类文件")):
            with self.subTest(name): self.r.put(name, "x\n"); self.no(word, "staged"); self.r.git("rm", "-q", "--cached", "-f", name)

    def test_words_in_text(self):
        for body, word in ((HOME, "本机路径"), (MAIL, "邮箱"), (IP, "IP"), (IP6, "IPv6"), (MAC, "物理地址"), (PEM, "私钥")):
            with self.subTest(word):
                self.r.put("docs/README.md", f"头一行\n{body}\n"); out = self.no(word, "staged"); self.assertIn("docs/README.md:2", out); self.assertNotIn(body, out)

    def test_allowed_text(self):
        self.r.put("docs/README.md", "192.0.2.1 198.51.100.7 203.0.113.9 127.0.0.1 223.5.5.5 1.1.1.1 2001:db8::1 ::1 00:00:5E:00:53:01 02:00:00:00:00:00 12:05:09 版本 2.10.0 /Users/x/a support@uuthings.com\n"); self.ok("staged")

    def test_token(self):
        out = None
        self.r.put("docs/README.md", f'token = "{TOKEN}"\n'); out = self.no("gitleaks", "staged"); self.assertNotIn(TOKEN, out)

    def test_public_key_only_in_its_place(self):
        real = (HERE.parent.parent / "project.yml").read_text(encoding="utf-8"); key = re.search(r"FEED_KEY: (\S+)", real)[1]
        self.r.put("project.yml", f"FEED_KEY: {key}\n"); self.ok("staged")
        self.r.put("docs/README.md", f"FEED_KEY: {key}\n"); self.no("docs/README.md", "staged")
        self.r.git("rm", "-q", "--cached", "docs/README.md"); self.r.put("project.yml", f"FEED_KEY: {key[::-1].strip('=')}=\n"); self.no("project.yml", "staged")

    def test_private_words(self):
        self.r.words.write_text("# 说明\nSecretName\n", encoding="utf-8"); self.r.put("docs/README.md", "这是 secretname 做的\n")
        out = self.no("私人词", "staged"); self.assertNotIn("secretname", out.lower())
        self.r.words.unlink(); code, out = self.r.check("staged"); self.assertEqual(code, 0, out); self.assertIn("没有私人词名单", out)

    def test_images(self):
        import hashlib
        self.r.put("assets/a.png", PNG); out = self.no("还没有人看过", "staged"); sha = hashlib.sha256(PNG).hexdigest(); self.assertIn(sha, out)
        self.r.put("Scripts/repo/images.json", '{"assets/a.png": ["%s"]}' % sha); self.ok("staged")
        self.r.put("assets/a.png", PNG + b"1"); self.no("还没有人看过", "staged")
        self.r.put("assets/a.png", "这不是图"); self.no("不是这种图片", "staged")
        self.r.put("assets/a.png", PNG + b"0" * 400_000); self.no("400 KB", "staged")

    def test_size_and_binary(self):
        self.r.put("docs/README.md", "a" * 1_000_001); self.no("超过 1 MB", "staged")
        self.r.put("docs/README.md", b"\xff\xfe\x00"); self.no("不是文字", "staged")

    def test_link(self): os.symlink("README.md", self.r.dir / "LICENSE"); self.r.git("add", "LICENSE"); self.no("软链接", "staged")

    def test_index_not_worktree(self):
        self.r.put("docs/README.md", MAIL + "\n"); self.r.put("docs/README.md", "改好了，但没有暂存\n", add=False); self.no("邮箱", "staged")
        self.r.put("docs/README.md", "好的\n"); self.r.put("docs/README.md", MAIL + "\n", add=False); self.ok("staged")

    def test_identity(self):
        self.r.who(f"me <{MAIL}>"); self.no("noreply", "staged"); self.r.commit(); self.r.who(ME); self.r.commit(); self.ok("tree"); self.no("noreply", "history")

    def test_history(self):
        self.r.put("docs/README.md", MAIL + "\n"); self.r.commit(); self.r.git("rm", "-q", "docs/README.md"); self.r.commit(); self.ok("tree"); self.no("邮箱", "history")

    def test_message(self): self.r.commit("fix: see " + HOME); self.no("本机路径", "history")

    def test_push(self):
        good = self.r.commit(); line = lambda oid, name="refs/heads/main": f"{name} {oid} {name} {Z}\n"
        self.ok("pre-push", stdin=line(good)); self.ok("pre-push", stdin=f"(delete) {Z} refs/heads/old {good}\n")
        self.r.git("tag", "-a", "v1", "-m", "写给 " + MAIL); self.no("邮箱", "pre-push", stdin=line(self.r.git("rev-parse", "v1"), "refs/tags/v1"))
        self.r.git("checkout", "-q", "-b", "side"); self.r.put("notes/a.md", "x\n"); side = self.r.commit(); self.r.git("checkout", "-q", "main")
        self.ok("pre-push", stdin=line(good)); self.no("白名单", "pre-push", stdin=line(good) + line(side, "refs/heads/side"))

    def test_hook(self):
        for f in ("check.py", "gitleaks.py", "hooks.sh"): self.r.put(f"Scripts/repo/{f}", (HERE / f).read_bytes())
        for f in ("pre-commit", "pre-push"): self.r.put(f".githooks/{f}", (HERE.parents[1] / ".githooks" / f).read_bytes()); (self.r.dir / ".githooks" / f).chmod(0o755)
        self.r.put(".gitleaks.toml", (HERE.parents[1] / ".gitleaks.toml").read_bytes())
        env = {**os.environ, "PRIVATE_WORDS": str(self.r.words), "PATH": f"{HERE.parents[1] / '.local/build/tools'}:{os.environ['PATH']}"}; subprocess.check_output(["sh", "Scripts/repo/hooks.sh"], cwd=self.r.dir, env=env)
        go = lambda: subprocess.run(["git", "-C", str(self.r.dir), "commit", "-q", "-m", "docs: a"], capture_output=True, text=True, env=env)
        r = go(); self.assertEqual(r.returncode, 0, r.stderr)
        self.r.put("docs/README.md", MAIL + "\n"); r = go(); self.assertNotEqual(r.returncode, 0); self.assertIn("邮箱", r.stderr)


if __name__ == "__main__": unittest.main()
