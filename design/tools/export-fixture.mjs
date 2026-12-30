// 把 design/sample/ 里的示例数据导出成 JSON，给预览程序和测试用。
//
//   node design/tools/export-fixture.mjs
//
// 改了 data.js 或 past.js 就再跑一遍。单位在这里换成工程里用的：字节、字节每秒、秒。
// 后面写一个文件名，就存到那里，不动工程里的那份。
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const here = dirname(fileURLToPath(import.meta.url)), root = join(here, '..');
const box = { window: {}, console, Math, Date, Object, Array, Set, Infinity, JSON };
box.window = box; vm.createContext(box);
for (const f of ['sample/data.js', 'sample/past.js']) vm.runInContext(readFileSync(join(root, f), 'utf8'), box, { filename: f });
const { FP } = box, G = 1024 ** 3;
const r = (v, d = 2) => (v == null ? null : +v.toFixed(d)), list = (a, k = 1, d = 2) => a.map((v) => (v == null ? null : r(v * k, d)));
// 示例数据里网速的单位是 KB/s，读写是 MB/s，这里换成字节每秒
const SCALE = { net: 1e3, up: 1e3, disk: 1e6, read: 1e6, write: 1e6 };
const speed = (s) => { const [v, u] = s.split(' '); return v * { 'KB/s': 1e3, 'MB/s': 1e6, 'GB/s': 1e9 }[u]; };

// 网速和读写是一阵一阵的
const KEYS = ['cpu', 'sys', 'temp', 'gpu', 'gpuTemp', 'mem', 'power', 'read', 'write', 'net', 'up'], BURST = ['read', 'write', 'net', 'up'];
const rnd = (n) => { const x = Math.sin(n * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); };
const burst = (st, s, t) => { const a = rnd(t * 7 + s * 131), b = rnd(Math.floor(t / 5) * 13 + s * 57); return st === 'busy' ? 1 - 0.42 * a * a - (b > 0.86 ? 0.3 : 0) : 0.18 + 1.5 * a ** 3 + (b > 0.8 ? 1.3 * a : 0); };
const minute = (st, k) => FP.minute(st, k).map((v, i) => (BURST.includes(k) && i < 60 ? v * burst(st, KEYS.indexOf(k), i - 60) : v));

const state = (st) => {
  FP.mode = st;          // “快见底”的内存、磁盘、电量是另一套曲线
  const s = FP.state[st], proc = (p) => ({ name: p.name, cpu: p.cpu, gpu: p.gpu, memory: Math.round(p.mem * G), read: p.read == null ? null : p.read * 1e6, write: p.write == null ? null : p.write * 1e6, net: p.net * 1e3, watts: p.watt, system: !!p.sys });
  const now = FP.now[st], start = FP.sleep[1], days = {};
  for (const m of ['cpu', 'temp', 'gpu', 'mem', 'disk', 'net', 'power', 'batt']) days[m] = Array.from({ length: now - start + 1 }, (_, i) => r(FP.past.val(m, start + i) * (SCALE[m] || 1), SCALE[m] ? 0 : 2));
  return {
    now, start,
    cpu: { user: s.cpu.user, system: s.cpu.sys, temperature: s.cpu.temp, eMHz: s.cpu.eGHz * 1000, pMHz: s.cpu.pGHz * 1000, watts: +s.cpu.watt, load: s.cpu.load.map(Number), uptime: st === 'busy' ? 6 * 86400 + 2 * 3600 : 6 * 86400 + 4 * 3600, throttled: s.cpu.throttled },
    cores: s.cores, gpu: { use: s.gpu.use, renderer: s.gpu.render, tiler: s.gpu.tiler, temperature: s.gpu.temp, mhz: s.gpu.mhz, maxMHz: 1398, watts: +s.gpu.watt, memory: parseFloat(s.gpu.vram) * G, fps: s.gpu.fps }, ane: s.ane.use,
    memory: { use: s.mem.use, app: s.mem.app * G, wired: s.mem.wired * G, compressed: s.mem.compressed * G, cache: s.mem.cache * G, pressure: s.mem.level, swap: parseFloat(s.mem.swap) * G, speed: speed(s.mem.speed) },
    disk: { total: s.disk.total * 1e9, free: s.disk.free * 1e9, purgeable: s.disk.purgeable * 1e9, read: speed(s.disk.read), write: speed(s.disk.write), temperature: s.disk.temp },
    net: { down: s.net.downKB * 1e3, up: s.net.upKB * 1e3, ping: s.net.ping, rate: 300 },
    battery: { percent: s.batt.pct, plugged: s.batt.plugged, minutes: s.batt.plugged ? null : +s.batt.text.match(/\d+/)[0], health: s.batt.health, cycles: s.batt.cycles, temperature: s.batt.temp }, power: s.power.total,
    fans: [s.fan.left, s.fan.right], fanMax: s.fan.max, sense: s.sense,
    procs: FP.procs[st].map(proc),
    minute: Object.fromEntries(['cpu', 'sys', 'temp', 'gpu', 'gpuTemp', 'mem', 'read', 'write', 'net', 'up', 'power', 'batt'].map((k) => [k, list(minute(st, k), SCALE[k] || 1, SCALE[k] ? 0 : 2)])),
    coreMinute: s.cores.map((_, i) => list(FP.coreMinute(st, i))),
    days,
  };
};
const out = { machine: { ...FP.machine, modelID: 'Mac14,6' }, date: '2026-12-22', peaks: FP.peaks, idle: state('idle'), busy: state('busy'), low: state('low') };
const to = process.argv[2] ?? join(root, '../Packages/FastPeekKit/Sources/Fixture/Resources/fixture.json');
writeFileSync(to, JSON.stringify(out));
console.log(`写好了 ${to}，${Math.round(JSON.stringify(out).length / 1024)} KB`);
