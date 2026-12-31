#!/usr/bin/env python3
"""把更新真跑一遍：旧版查到新版、点了才下载、换上、重启；以后再说、下到一半停下、断网、签名不对、隔了几版也各来一次。

用法：先 Scripts/build.sh Debug，再 python3 Scripts/update/test.py [Debug|Release|某个 FastPeek.app] [只跑哪几种，写函数名]
每种情况一份独立的软件、标识名、钥匙和服务器，几份一起跑，约一分钟。
钥匙临时生成，服务器只开在本机，不碰正在用的设置，跑完全部删掉。菜单栏上会闪过几个图标。
"""
import glob, json, os, plistlib, shutil, socket, subprocess as sp, sys, tempfile, threading, time
from concurrent.futures import ThreadPoolExecutor
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WHICH = sys.argv[1] if len(sys.argv) > 1 else "Debug"
APP = os.path.abspath(WHICH) if WHICH.endswith(".app") else f"{ROOT}/.local/build/app/Build/Products/{WHICH}/FastPeek.app"
SIGN, REGISTER = f"{ROOT}/Vendor/bin/sign_update", "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
work = tempfile.mkdtemp(prefix="fastpeek-update-"); helper = f"{work}/helper"
def run(*a): return sp.run(a, check=True, capture_output=True, text=True).stdout.strip()

class Peek:
    """一台“电脑”：装着旧版 0.1.0，服务器上放着新版，平时是 0.1.1。others 是清单里另外几版：版本、构建号、写了什么、日期"""
    def __init__(self, name, mode, title, dmg=False, slow=0, drip=0, cut=False, spoil=False, wrong_key=False, down=False, new=("0.1.1", "2", "第一条变化", ""), others=()):
        self.id = f"com.uuthings.fastpeek.updatetest.{name}"; self.dir = f"{work}/{name}"; self.www = f"{self.dir}/www"; self.app = f"{self.dir}/old/FastPeek.app"
        self.out, self.fails, self.seen, self.said, self.slow = [f"\n{title}："], 0, [], [], slow
        os.makedirs(self.www); peek = self
        class Web(SimpleHTTPRequestHandler):
            def __init__(self, *a): super().__init__(*a, directory=peek.www)
            def do_GET(self):
                peek.seen.append(self.path)
                if self.path == "/appcast.xml": time.sleep(peek.slow)
                elif drip or cut: return self.pour()
                super().do_GET()
            def pour(self):
                """慢慢给；cut 是给到一半就断"""
                with open(peek.www + self.path, "rb") as f: body = f.read()
                self.send_response(200); self.send_header("Content-Length", str(len(body))); self.end_headers()
                try:
                    for i in range(0, len(body), 1 << 16):
                        if cut and i > len(body) / 2: self.wfile.flush(); self.close_connection = True; return self.connection.shutdown(socket.SHUT_RDWR)
                        self.wfile.write(body[i:i + (1 << 16)]); time.sleep(drip)
                except OSError: pass
            def log_message(self, *a): pass
        self.web = ThreadingHTTPServer(("127.0.0.1", 0), Web); self.port = self.web.server_port
        private, public = run(helper, "key").split(); key = f"{self.dir}/key"
        with open(key, "w") as f: f.write(private)
        self.make(self.app, "0.1.0", "1", public); fresh = f"{self.dir}/new/FastPeek.app"; self.make(fresh, new[0], new[1], public)
        package = f"{self.www}/FastPeek-{new[0]}.{'dmg' if dmg else 'zip'}"
        if dmg: run(f"{ROOT}/Scripts/dmg.sh", fresh, package)
        else: run("ditto", "-c", "-k", "--keepParent", fresh, package)
        signature = run(SIGN, package, "--ed-key-file", key)
        def item(version, build, notes, date): return f'<item><title>{version}</title>{f"<pubDate>{date}</pubDate>" if date else ""}<sparkle:version>{build}</sparkle:version><sparkle:shortVersionString>{version}</sparkle:shortVersionString><description sparkle:format="plain-text">{notes}</description><enclosure url="http://127.0.0.1:{self.port}/{os.path.basename(package)}" type="application/octet-stream" {signature}/></item>'
        with open(f"{self.www}/appcast.xml", "w") as f:
            f.write(f'<?xml version="1.0" encoding="utf-8"?>\n<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><title>FastPeek</title>{"".join(item(*i) for i in (*others, new))}</channel></rss>\n')
        if spoil:
            # 签好名以后再改掉中间一个字节
            with open(package, "r+b") as f: f.seek(os.path.getsize(package) // 2); b = f.read(1)[0] ^ 255; f.seek(-1, 1); f.write(bytes([b]))
        if wrong_key:
            with open(key, "w") as f: f.write(run(helper, "key").split()[0])
        run(SIGN, f"{self.www}/appcast.xml", "--ed-key-file", key)
        if down: self.web.server_close()
        else: threading.Thread(target=self.web.serve_forever, daemon=True).start()
        # 图标关着，几份一起跑也不会占菜单栏
        run("defaults", "write", self.id, "settings", "-string", json.dumps({"greeted": True, "update": mode, "iconOn": False}))
        self.ear = sp.Popen([helper, "listen", self.id], stdout=sp.PIPE, text=True)
        threading.Thread(target=lambda: [self.said.append(json.loads(l)) for l in self.ear.stdout if l.strip()], daemon=True).start()
        time.sleep(0.5); run("open", "-g", self.app)
    def make(self, to, version, build, key):
        run("ditto", APP, to)
        for p, name in ((f"{to}/Contents/Info.plist", self.id), (f"{to}/Contents/Helpers/FastPeekWindow.app/Contents/Info.plist", self.id + ".window")):
            with open(p, "rb") as f: d = plistlib.load(f)
            d.update(CFBundleIdentifier=name, CFBundleShortVersionString=version, CFBundleVersion=build, SUFeedURL=f"http://127.0.0.1:{self.port}/appcast.xml", SUPublicEDKey=key, NSAppTransportSecurity={"NSAllowsLocalNetworking": True})
            with open(p, "wb") as f: plistlib.dump(d, f)
        run("codesign", "-f", "-s", "-", "--deep", to)
    def check(self, ok, what, more=""): self.fails += not ok; self.out.append(("过  " if ok else "没过 ") + what + ("" if ok else f"  {more}"))
    def wait(self, ok, seconds=30):
        end = time.time() + seconds
        while time.time() < end:
            if ok(): return True
            time.sleep(0.05)
        return False
    @property
    def now(self): return self.said[-1] if self.said else {}
    def phase(self, name): return self.wait(lambda: self.now.get("phase") == name)
    def phases(self): return [s["phase"] for i, s in enumerate(self.said) if i == 0 or self.said[i - 1]["phase"] != s["phase"]]
    def ask(self, what): run(helper, "ask", self.id, what)
    def hello(self):
        """问到回话为止：刚打开时它可能还没开始听"""
        while not self.said and self.wait(lambda: self.said, 0.5) is False: self.ask("state")
    def pids(self): return run(helper, "running", self.id).split()
    def version(self):
        try:
            with open(f"{self.app}/Contents/Info.plist", "rb") as f: return plistlib.load(f)["CFBundleShortVersionString"]
        except OSError: return "正在换"
    def quit(self): run(helper, "quit", self.id); return self.wait(lambda: not self.pids(), 15)
    def open(self): run("open", "-g", self.app); return self.wait(lambda: self.pids())
    def found(self): return self.wait(lambda: self.now.get("found"))
    def trouble(self): return self.now.get("trouble") or {}
    def close(self):
        self.quit(); self.ear.kill(); self.web.server_close(); sp.run(["defaults", "delete", self.id], capture_output=True)
        for a in ("old", "new"): sp.run([REGISTER, "-u", f"{self.dir}/{a}/FastPeek.app"], capture_output=True)
        for d in ("Caches", "HTTPStorages"): shutil.rmtree(os.path.expanduser(f"~/Library/{d}/{self.id}"), ignore_errors=True)
        # 这一份自己的历史，名字照 Core/Place.swift
        shutil.rmtree(os.path.expanduser(f"~/Library/Application Support/FastPeek {self.id.split('.', 3)[3].title()}"), ignore_errors=True)
        return self

def whole():
    p = Peek("whole", "auto", "查到、点更新、换上，用 DMG", dmg=True)
    p.check(p.found(), "打开以后自己查到了新版", p.said); time.sleep(1)
    p.check(p.seen == ["/appcast.xml"], "只拿了清单，没有自己下载", p.seen); p.check(p.now["found"]["version"] == "0.1.1" and p.now["found"]["notes"] == "第一条变化", "版本和更新说明都对", p.now)
    before = p.pids(); p.ask("install")
    p.check(p.wait(lambda: p.version() == "0.1.1" and p.pids() and p.pids() != before), "点了更新：下载、换上、自己重新打开", (p.phases(), p.version(), p.pids()))
    p.check([x for x in p.phases() if x in ("loading", "unpacking", "installing")] == ["loading", "unpacking", "installing"], "每一步都说了", p.phases())
    p.check(p.wait(lambda: not p.now.get("found") and (p.now.get("swapped") or {}).get("version") == "0.1.1"), "换上以后不再挂着“有新版”，说一声换成了哪一版", p.now)
    p.ask("seen"); p.check(p.wait(lambda: not p.now.get("swapped")), "看过就收起来", p.now); return p
def later():
    p = Peek("later", "auto", "以后再说"); p.found(); p.ask("later"); p.check(p.wait(lambda: p.now.get("skipped") == "2"), "记下这一版不再提", p.now)
    p.check(p.now.get("found"), "通用页里还在", p.now); time.sleep(1); p.quit(); n = len(p.seen); p.said.clear(); p.open()
    p.check(p.wait(lambda: len(p.seen) > n), "刚查过一分钟，重新打开还是再查一次", p.seen); p.check(p.wait(lambda: p.now.get("phase") == "idle" and p.now.get("found")) and p.now.get("skipped") == "2", "重开以后还是不提", p.now)
    p.check(p.version() == "0.1.0" and p.seen.count("/appcast.xml") == len(p.seen), "一直没有自己下载、自己换", (p.version(), p.seen)); return p
def stop():
    p = Peek("stop", "auto", "下到一半不要了", drip=0.05); p.found(); p.ask("install"); p.check(p.wait(lambda: p.now.get("phase") == "loading" and p.now.get("done", 0) > 0.1), "在下载，说得出下了多少", p.now)
    p.ask("cancel"); p.check(p.phase("idle") and p.now.get("found") and not p.trouble(), "停下来了，新版还在，不当成出错", p.now); p.check(p.quit(), "能退出"); time.sleep(3); p.check(p.version() == "0.1.0", "退出以后还是旧版", p.version()); return p
def cut():
    p = Peek("cut", "auto", "下到一半断了", cut=True); p.found(); p.ask("install"); p.check(p.wait(lambda: p.trouble()), "说了：" + "，".join(str(p.trouble().get(k)) for k in ("title", "note")), p.now)
    p.check(p.trouble().get("again") == "install" and p.now.get("phase") == "idle", "再试一次是接着下", p.now); p.check(p.version() == "0.1.0", "还是旧版"); return p
def spoiled():
    p = Peek("spoiled", "auto", "包被改过一个字节", spoil=True); p.found(); p.ask("install"); p.check(p.wait(lambda: p.trouble()), "没有装，说了：" + "，".join(str(p.trouble().get(k)) for k in ("title", "note")), p.now)
    time.sleep(2); p.check(p.version() == "0.1.0" and len(p.pids()) == 1, "还是旧版，没有重启", (p.version(), p.pids())); return p
def gap():
    """清单里先后故意乱着：更旧的、正在用的都不收，中间那版收下"""
    day = "Tue, 22 Dec 2026 23:30:00 +0800"; p = Peek("gap", "auto", "隔了一版没更新", new=("0.1.2", "3", "新增：丙", day), others=(("0.0.9", "0", "甲", ""), ("0.1.1", "2", "修复：乙", "Mon, 21 Dec 2026 08:00:00 +0800"), ("0.1.0", "1", "自己", "")))
    p.check(p.found() and p.now["found"]["version"] == "0.1.2" and p.now["found"]["notes"] == "新增：丙" and p.now["found"].get("date") == day, "查到最新的那版，日期照原样", p.now); older = (p.now.get("found") or {}).get("older") or []
    p.check([(o["version"], o["notes"], o["date"]) for o in older] == [("0.1.1", "修复：乙", "Mon, 21 Dec 2026 08:00:00 +0800")], "中间那版也收下，正在用的和更旧的不收", older)
    time.sleep(1); p.check(p.seen == ["/appcast.xml"], "没有多拿东西", p.seen); p.quit(); p.said.clear(); p.web.shutdown(); p.web.server_close(); p.open(); p.hello()
    p.check(p.wait(lambda: [o["version"] for o in (p.now.get("found") or {}).get("older") or []] == ["0.1.1"]), "重开以后还在", p.now); return p
def once():
    p = Peek("once", "auto", "后台正查着，又点了两次", slow=2); p.phase("checking"); p.ask("check"); p.ask("check")
    p.check(p.found(), "查到了"); p.check(p.seen == ["/appcast.xml"], "只发了一次请求", p.seen); return p
def off():
    p = Peek("off", "off", "选了不更新"); p.hello(); time.sleep(12); p.check(p.seen == [], "一次网都没连", p.seen); p.ask("check"); p.check(p.found(), "自己点还是能查"); return p
def wrong():
    p = Peek("wrong", "off", "清单换了一把钥匙签", wrong_key=True); p.hello(); p.ask("check")
    p.check(p.wait(lambda: p.trouble()) and not p.now.get("found"), "不认，说了：" + str(p.trouble().get("title")), p.now); p.check(not any(s.get("found") for s in p.said), "清单里的话一句也没收", p.said); return p
def down():
    p = Peek("down", "auto", "服务器不通", down=True); p.check(p.wait(lambda: p.now.get("clock", {}).get("fails") == 1), "后台没查成，记下来", p.now); p.check(not p.trouble(), "不出声", p.now)
    p.ask("check"); p.check(p.wait(lambda: p.trouble()), "自己点的说了：" + str(p.trouble().get("title")), p.now); return p

fails = 0; ALL = (whole, later, stop, cut, spoiled, gap, once, off, wrong, down)
try:
    run("swiftc", "-O", "-o", helper, f"{ROOT}/Scripts/update/helper.swift")
    with ThreadPoolExecutor(5) as pool:
        for job in [pool.submit(lambda f=f: f().close()) for f in ALL if f.__name__ in sys.argv[2:] or not sys.argv[2:]]:
            p = job.result(); fails += p.fails; print("\n".join(p.out), flush=True)
finally:
    shutil.rmtree(work, ignore_errors=True)
    # 系统删设置时会留一个空文件，晚一点才落盘
    time.sleep(1)
    for f in glob.glob(os.path.expanduser("~/Library/Preferences/com.uuthings.fastpeek.updatetest.*.plist")): os.remove(f)
print("\n" + ("全过" if not fails else f"{fails} 项没过")); sys.exit(bool(fails))
