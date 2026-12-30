#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""找密钥用的 gitleaks，固定一个版本。

  python3 Scripts/repo/gitleaks.py            说一声用的是哪一份
  python3 Scripts/repo/gitleaks.py --install  从它的 GitHub 发布页下载（约 10 MB），核对校验值，放进 .local/build/tools/

本机装着同一个版本的就用本机的，不用下载。
"""
import hashlib, io, json, os, platform, shutil, subprocess, sys, tarfile, tempfile, urllib.request
from pathlib import Path

VERSION = "8.30.1"
# 官方发布页上 checksums 文件里的值。换版本时一起换
SUMS = {
    ("darwin", "arm64"): "b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5",
    ("darwin", "x64"): "dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709",
    ("linux", "arm64"): "e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080",
    ("linux", "x64"): "551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb",
}
OWN = Path(__file__).resolve().parents[2] / ".local/build/tools/gitleaks"


def find():
    for f in (str(OWN), shutil.which("gitleaks")):
        if f and os.access(f, os.X_OK) and subprocess.run([f, "version"], capture_output=True, text=True).stdout.strip() == VERSION: return f
    raise SystemExit(f"没有 gitleaks {VERSION}。先跑 python3 Scripts/repo/gitleaks.py --install，或者用 Homebrew 装同一个版本")


def install():
    system, chip = platform.system().lower(), {"aarch64": "arm64", "x86_64": "x64"}.get(platform.machine(), platform.machine())
    want = SUMS.get((system, chip)) or sys.exit("这种电脑没有核对过的安装包")
    with urllib.request.urlopen(f"https://github.com/gitleaks/gitleaks/releases/download/v{VERSION}/gitleaks_{VERSION}_{system}_{chip}.tar.gz", timeout=60) as r: data = r.read()
    if hashlib.sha256(data).hexdigest() != want: raise SystemExit("校验值不对，没有装")
    with tarfile.open(fileobj=io.BytesIO(data)) as t: body = t.extractfile("gitleaks").read()
    OWN.parent.mkdir(parents=True, exist_ok=True); OWN.write_bytes(body); OWN.chmod(0o755)
    print(f"gitleaks {VERSION} 放在 {OWN}")


def scan(folder, config):
    """扫一个文件夹，返回 [(规则, 文件)]。不印找到的内容"""
    with tempfile.TemporaryDirectory(prefix="fastpeek-leaks-") as d:
        out = Path(d) / "report.json"; none = Path(d) / "none"; none.touch()
        r = subprocess.run([find(), "dir", str(folder), "--config", str(config), "--gitleaks-ignore-path", str(none), "--ignore-gitleaks-allow", "--redact=100", "--no-banner", "--log-level", "error", "--report-format", "json", "--report-path", str(out)], capture_output=True)
        if r.returncode not in (0, 1) or not out.is_file(): raise SystemExit("gitleaks 没跑成，当作没通过")
        found = json.loads(out.read_text() or "[]") or []
        if r.returncode and not found: raise SystemExit("gitleaks 没跑成，当作没通过")
        top = os.path.realpath(folder) + os.sep
        return [(f["RuleID"], os.path.realpath(f["File"]).removeprefix(top)) for f in found]


if __name__ == "__main__":
    install() if sys.argv[1:] == ["--install"] else print(find())
