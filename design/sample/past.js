/* 示例历史：最近一年，每一次忙起来是什么时候、冲到多高、是谁。预览程序 preview-window 照它造历史库，README 里历史页的截图就是这么来的。
   昨天 15 点以后用 data.js 里的曲线，再早的按天编出来，只为了看图长什么样。
   时刻和 data.js 一样，用从昨天 0 点起的分钟数，照北京的钟排。
   外面可以先设好 window.S = { st: 哪种时候, rec: 记了多久 }，rec 是 year 一年、days 断断续续三天、new 刚装好、none 一条都没有；不设就是平时、一年。 */
(() => {
const FP = window.FP, at = FP.at, clamp = (v, a, b) => Math.min(b, Math.max(a, v)), START = at(0, 15);
const rnd = (n) => { const x = Math.sin(n * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); };
const noise = (s, x) => { const i = Math.floor(x), f = x - i, u = f * f * (3 - 2 * f); return (rnd(i + s * 971) * (1 - u) + rnd(i + 1 + s * 971) * u) * 2 - 1; };
const mix = (a, b, f) => a + (b - a) * f;

/** 每种活把各个读数冲到多高（从轻到重），干多少分钟 */
const KIND = {
  build: { len: [16, 48], temp: [76, 102], cpu: [88, 100], gpu: [8, 14], mem: [72, 83], power: [54, 71], net: [90, 260], disk: [280, 460] },
  cut: { len: [30, 95], temp: [72, 97], cpu: [46, 72], gpu: [80, 93], mem: [72, 84], power: [50, 64], net: [60, 160], disk: [1200, 2100] },
  photo: { len: [18, 40], temp: [62, 74], cpu: [28, 44], gpu: [18, 36], mem: [66, 72], power: [22, 31], net: [80, 300], disk: [160, 420] },
  call: { len: [30, 65], temp: [54, 62], cpu: [14, 23], gpu: [8, 16], mem: [63, 68], power: [14, 19], net: [2400, 4200], disk: [8, 20] },
  get: { len: [14, 24], temp: [52, 60], cpu: [12, 20], gpu: [3, 6], mem: [61, 64], power: [12, 16], net: [14000, 24000], disk: [30, 60] },
};
const REST = { temp: 45, cpu: 8, gpu: 3, mem: 60, power: 9, net: 60, disk: 5 }, SWING = { temp: 0.06, cpu: 0.45, gpu: 0.5, mem: 0.04, power: 0.2, net: 0.7, disk: 0.7 };
const RISE = { temp: 7, mem: 9 }, FALL = { temp: 16, mem: 8 }, WOBBLE = { temp: 0.07, cpu: 0.14, gpu: 0.12, mem: 0.03, power: 0.12, net: 0.35, disk: 0.3 }, KEYS = Object.keys(REST);

const AWAKE = 3;
/** 编一天：几点开盖、几点合上，中间忙了哪几次，有没有拔过电源。忙不忙按周分，夏天更热一点 */
const make = (back) => {
  const r = (k) => rnd(back * 31.7 + k * 3.1), date = new Date(2026, 11, 22 - back), off = date.getDay() % 6 === 0, hot = Math.max(0, 1 - Math.abs(date.getMonth() + date.getDate() / 31 - 6.8) / 1.8), wk = rnd(Math.floor((back + 2) / 7) * 9.1 + 4), o = at(1 - back, 0);
  if (off && back > 6 && r(1) < 0.3) return { up: 1, down: 0, list: [] };
  // 三天前那一晚没合盖，只是锁了屏、黑了屏：照样一直记到天亮
  const up = back === AWAKE ? o : Math.round(o + (off ? 620 : 505) + r(2) * 60), down = back === AWAKE + 1 ? o + 1440 : Math.round(o + 1350 + r(3) * 70), w = wk < 0.3 ? 0 : wk, list = [];
  const slots = off ? [[850, { cut: w * 0.3, photo: 0.35 }], [1170, { photo: 0.2, call: 0.35 }]] : [[590, { build: w * 0.6, call: 0.3 }], [860, { build: w * 0.4, cut: w * 0.35, call: 0.2, get: 0.12 }], [1160, { cut: w * 0.35, photo: 0.2, get: 0.12 }]];
  slots.forEach(([m, odds], i) => {
    let x = r(10 + i); const kind = Object.keys(odds).find((k) => (x -= odds[k]) < 0); if (!kind) return;
    const k = KIND[kind], u = clamp(w * w * 0.72 + r(20 + i) * 0.34 + hot * 0.2 - 0.2, 0, 1), a = Math.round(o + m + r(30 + i) * 55), len = Math.round(mix(...k.len, r(40 + i))), P = Object.fromEntries(KEYS.map((q) => [q, mix(...k[q], q === 'temp' || q === 'cpu' ? u : r(50 + i * 9 + KEYS.indexOf(q)))]));
    P.temp += hot * 3; if (back < 8) P.temp = Math.min(P.temp, 94); if (back > 1 || a + len < START - 30) list.push({ kind, a, b: a + len, top: a + Math.round(mix(10, len - 3, 0.3 + r(60 + i) * 0.6)), P });
  });
  const away = r(70) < (off ? 0.4 : 0.22) && back > 1 ? { a: Math.round(o + 780 + r(71) * 200), len: Math.round(70 + r(72) * 120), to: 100 - Math.round(25 + r(73) * 45) } : null;
  return { up, down, list, away };
};
const days = {}, dayOf = (back) => (days[back] ??= make(back)), madeOf = (t) => 1 - Math.floor(t / 1440), midnight = (back) => (1 - back) * 1440;

/** 一天半以内忙的那几次：和 data.js 的曲线对得上 */
const RECENT = [['call', at(0, 20), at(0, 21, 8)], ['cut', at(0, 21, 18), at(0, 23, 6)], ['build', at(1, 11, 8), at(1, 11, 44)], ['both', at(1, 14, 48), at(1, 16, 14)]].map(([kind, a, b]) => ({ kind, a, b }));
const jobAt = (t) => (t >= START ? RECENT : dayOf(madeOf(t)).list).find((s) => t >= s.a && t <= s.b + 6);

const recent = (m, t) => {
  const v = FP.valueAt(m, t); if (v == null || (m !== 'temp' && m !== 'cpu')) return v;
  const s = RECENT.find((x) => t >= x.a && t <= x.b), p = s && FP.peaks.find((x) => x.t >= s.a && x.t <= s.b); return p && t !== p.t ? Math.min(v, p[m] - 0.4) : v;      // 一次里只有最高的那一分钟等于最高值
};
const older = (m, t) => {
  const d = dayOf(madeOf(t)); if (t < d.up || t > d.down) return null;
  if (m === 'batt') { const w = d.away; if (!w || t < w.a) return 100; const x = t - w.a; return x <= w.len ? mix(100, w.to, x / w.len) : Math.min(100, w.to + (x - w.len) * 0.9); }
  const i = KEYS.indexOf(m), rest = REST[m]; let v = rest * (1 + SWING[m] * noise(i + 1, t / 9));
  for (const s of d.list) { const tail = FALL[m] ?? 2; if (t < s.a || t > s.b + tail) continue; const f = Math.min(1, (t - s.a) / (RISE[m] ?? 2), (s.b + tail - t) / tail) * (1 - Math.min(1, Math.abs(t - s.top) / 4) * WOBBLE[m] * (0.5 + 0.5 * noise(i + 20, t / 6))); v = Math.max(v, rest + (s.P[m] - rest) * f); }
  return v;
};
/** 从哪一刻开始有记录。none 是刚清空，一条都没有 */
const REC = () => window.S?.rec || 'year', SINCE = { year: () => -1e9, days: () => at(-2, 19, 40), new: (st) => FP.now[st] - 26, none: () => 1e9 }, since = () => SINCE[REC()](window.S?.st || 'idle');
/** 八张小卡以外还能看的。真软件里每个核、每个传感器都有，这里照八项推出来，只为了看长什么样。
    data.js 只给了平时和干重活那两个时刻的数：照它跟着走的那一项推，两个时刻正好落在给的数上，离远了才加一点起伏。
    from 是跟着谁走，a、b 是两个时刻的数，wob 是起伏多大 */
const IDLE = FP.state.idle, BUSY = FP.state.busy, NOW = FP.now, near = (t) => Math.min(1, Math.abs(t - NOW.idle) / 20, Math.abs(t - NOW.busy) / 20), by = (m) => (t) => base(m, t);
const plain = (f) => { const m = FP.mode; FP.mode = 'idle'; try { return f(); } finally { FP.mode = m; } };          // 两个时刻的数按平时那条线取，正演着快见底也不受影响
const two = (from, a, b, wob = 0, seed = 0, each = 7) => { let ends = null; return (t) => { const v = from(t); if (v == null) return null; const [x, y] = (ends ??= plain(() => [from(NOW.idle), from(NOW.busy)])); return a + ((b - a) * (v - x)) / (y - x) + (wob ? wob * near(t) * noise(seed, t / each) : 0); }; };
/** 热得慢的那些（硬盘、电池、风道）：跟着 CPU 温度慢半拍。一天算一次记着；前天和更早的五分钟一步 */
const lags = {}, slow = (t) => {
  const back = madeOf(t), o = at(1 - back, 0), step = back > 1 ? 5 : 1, day = (lags[`${FP.mode === 'low'}|${back}`] ??= (() => { const out = [], k = 1 - 0.93 ** step; let x = null; for (let i = 0; i < 1440; i += step) { const v = base('temp', o + i); x = v == null ? null : x == null ? v : x + (v - x) * k; out.push(x); } return out; })());
  return day[Math.floor((t - o) / step)] ?? null;
};
const lift = (v, lo, hi = Infinity) => (v == null ? null : clamp(v, lo, hi)), over0 = (f, hi) => (t) => lift(f(t), 0, hi), ping = two(by('net'), IDLE.net.ping, BUSY.net.ping, 4, 41);
/** 那一刻接着电源没有：电在往下掉就是没接。idle 是接着电源的，别的两种时候正用着电池 */
const fed = (t) => { const a = base('batt', t - 1), b = base('batt', t + 1); return a == null || b == null || b >= a - 0.05; }, still = (v, wob, seed) => (t) => (base('cpu', t) == null ? null : v + wob * near(t) * noise(seed, t / 11));
/** 传感器里的电：充电器给的够整机用、够两个雷雳口用，电不满时再多给一份去充电 */
const input = (t) => { const p = base('power', t); return p == null ? null : fed(t) ? Math.min(140, p + 17 + (base('batt', t) < 90 ? 38 : 0)) : 0; };          // 充电器最多给 140 W
const MORE = {
  sys: over0(two(by('cpu'), IDLE.cpu.sys, BUSY.cpu.sys, 0.8, 61, 3)), eHz: over0(two(by('cpu'), +IDLE.cpu.eGHz, +BUSY.cpu.eGHz, 0.08, 62, 3)), pHz: over0(two(by('cpu'), +IDLE.cpu.pGHz, +BUSY.cpu.pGHz, 0.12, 63, 3)), cpuW: over0(two(by('cpu'), +IDLE.cpu.watt, +BUSY.cpu.watt, 0.6, 64, 3)),
  gHz: over0(two(by('gpu'), IDLE.gpu.mhz, BUSY.gpu.mhz, 30, 65, 3)), gpuW: over0(two(by('gpu'), +IDLE.gpu.watt, +BUSY.gpu.watt, 0.1, 66, 3)), ane: over0(two(by('gpu'), IDLE.ane.use, BUSY.ane.use), 100),
  read: over0(two(by('disk'), 0.3, 1800)), write: over0(two(by('disk'), 1.1, 920)), loss: (t) => (base('net', t) == null ? null : Math.max(0, noise(67, t / 13) - 0.8) * near(t) * 9), memSpeed: over0(two(by('cpu'), 8, 96, 2, 68, 3)),
  /* 快见底那一回，是下午拷大文件拷满的 */
  diskFree: (t) => { if (base('cpu', t) == null) return null; const x = FP.mode === 'low' ? clamp((t - at(1, 16, 8)) / 94, 0, 1) : 0, v = IDLE.disk.free + Math.max(0, madeOf(t)) * 0.4 + Math.sin(madeOf(t) / 5) * 3; return v + (FP.state.low.disk.free - v) * x; },
  inW: input, inA: (t) => { const w = input(t); return w == null ? null : w / 27.8; }, inV: (t) => (base('cpu', t) == null ? null : fed(t) ? 27.8 : 0), cellW: (t) => { const p = base('power', t); return p == null ? null : !fed(t) ? p : base('batt', t) < 90 ? 38 : 0.3; }, v12: still(12.5, 0.08, 69), light: still(0.1, 0.02, 70), leftA: still(0.2, 0.02, 71), rightA: still(1.1, 0.06, 72), leftW: still(2.5, 0.2, 73), rightW: still(14, 0.7, 74),
  battTemp2: two(slow, IDLE.sense.batt2, BUSY.sense.batt2, 0.3, 75, 30), gpu1: two(by('gpu'), IDLE.sense.gpu1, BUSY.sense.gpu1, 0.8, 43, 9), gpu2: two(by('gpu'), IDLE.sense.gpu2, BUSY.sense.gpu2, 0.8, 76, 9),
  ...Object.fromEntries(IDLE.cores.map(([, a], i) => [`heat${i}`, two(by('temp'), a ?? 39, BUSY.cores[i][1], 1.2, 80 + i, 5)])),
  up: (t) => { const v = base('net', t); return v == null ? null : Math.min(v * 0.3, 190 + v * 0.005); }, ping: (t) => lift(ping(t), 8), swap: (t) => { const v = base('mem', t); return v == null ? null : Math.max(0, (v - 80) * 0.26); },
  fan: (t) => { const v = base('temp', t); return v == null ? null : Math.round(clamp((v - 85) / 16, 0, 1.2) * 135) * 10; }, fan2: (t) => { const v = MORE.fan(t); return v ? v + Math.round(3 * near(t)) * 10 : v; },
  gpuTemp: two(by('gpu'), IDLE.gpu.temp, BUSY.gpu.temp, 0.8, 43, 9), ssdTemp: two(slow, IDLE.sense.ssd, BUSY.sense.ssd), battTemp: two(slow, IDLE.batt.temp, BUSY.batt.temp), wifiTemp: two(slow, IDLE.sense.wifi, BUSY.sense.wifi), airL: two(slow, IDLE.sense.airL, BUSY.sense.airL), airR: two(slow, IDLE.sense.airR, BUSY.sense.airR), sinkTemp: two(slow, IDLE.sense.heatsink, BUSY.sense.heatsink),
  ...Object.fromEntries(Array.from({ length: 12 }, (_, i) => { const f = two(by('cpu'), IDLE.cores[i][0], BUSY.cores[i][0], 7, 50 + i, 3); return [`core${i}`, (t) => lift(f(t), 0, 100)]; })),
};
const base = (m, t) => (t >= START ? recent(m, t) : older(m, t));
/** 某个读数在某一分钟是多少；没有记录、还没开始记，都是 null */
const AWAY = [[at(-1, 11, 20), at(-1, 15, 5)], [at(0, 12, 30), at(0, 17, 10)], [at(0, 18, 25), at(0, 19, 50)], [at(1, 9, 5), at(1, 10, 55)], [at(1, 12, 15), at(1, 14, 5)]], off = (t) => REC() === 'days' && AWAY.some(([a, b]) => t > a && t < b);
const val = (m, t) => (t < since() || off(t) ? null : MORE[m] ? MORE[m](t) : base(m, t));

/* ———— 是谁 ———— */
const total = { cpu: (t) => base('cpu', t), gpu: (t) => base('gpu', t), mem: (t) => (base('mem', t) / 100) * FP.machine.memory, net: (t) => base('net', t), io: (t) => base('disk', t), watt: (t) => base('power', t) };
/** 平时和一边编译一边导出，照 data.js 的进程表算每个占几成 */
const share = (st) => { const s = FP.state[st], sum = { cpu: s.cpu.use, gpu: s.gpu.use, mem: +s.mem.usedGB, net: s.net.downKB, io: FP.minute(st, 'disk').at(-1), watt: s.power.total }; return Object.fromEntries(Object.keys(sum).map((k) => [k, FP.procs[st].map((p) => [p.name, (k === 'io' ? (p.read == null ? 0 : p.read + p.write) : p[k] || 0) / sum[k]])])); };
const SHARE = {
  idle: share('idle'), both: share('busy'), low: share('low'),
  build: { cpu: [['Xcode', 0.81], ['Safari', 0.04], ['WindowServer', 0.03]], gpu: [['WindowServer', 0.45], ['Xcode', 0.2], ['Safari', 0.12]], mem: [['Xcode', 0.36], ['Safari', 0.12], ['WindowServer', 0.04]], net: [['Safari', 0.7], ['Mail', 0.15], ['Music', 0.08]], io: [['Xcode', 0.94], ['Safari', 0.03], ['Finder', 0.01]], watt: [['Xcode', 0.56], ['Safari', 0.03], ['Music', 0.01]] },
  cut: { cpu: [['Final Cut Pro', 0.73], ['WindowServer', 0.08], ['Safari', 0.04]], gpu: [['Final Cut Pro', 0.9], ['WindowServer', 0.07], ['Safari', 0.02]], mem: [['Final Cut Pro', 0.33], ['Safari', 0.13], ['WindowServer', 0.05]], net: [['Safari', 0.7], ['Mail', 0.15], ['Music', 0.08]], io: [['Final Cut Pro', 0.97], ['Safari', 0.01], ['Finder', 0.01]], watt: [['Final Cut Pro', 0.62], ['Safari', 0.03], ['Music', 0.01]] },
  photo: { cpu: [['Photos', 0.78], ['WindowServer', 0.09], ['Safari', 0.06]], gpu: [['Photos', 0.7], ['WindowServer', 0.2], ['Safari', 0.05]], mem: [['Safari', 0.16], ['Photos', 0.15], ['WindowServer', 0.05]], net: [['Photos', 0.75], ['Safari', 0.15], ['Mail', 0.05]], io: [['Photos', 0.95], ['Finder', 0.02], ['Safari', 0.01]], watt: [['Photos', 0.55], ['Safari', 0.06], ['Music', 0.02]] },
  call: { cpu: [['Safari', 0.62], ['WindowServer', 0.2], ['Music', 0.05]], gpu: [['Safari', 0.6], ['WindowServer', 0.32], ['Finder', 0.02]], mem: [['Safari', 0.22], ['WindowServer', 0.05], ['Photos', 0.03]], net: [['Safari', 0.96], ['Mail', 0.01], ['Music', 0.01]], io: [['Safari', 0.7], ['Finder', 0.1], ['Mail', 0.08]], watt: [['Safari', 0.38], ['Music', 0.03], ['Finder', 0.02]] },
};
SHARE.get = { ...SHARE.call, net: [['Safari', 0.98], ['Mail', 0.005], ['Music', 0.005]] };
/** 那一刻占得最多的三个：[[名字, 多少], …]。by 是按什么排：cpu gpu mem net io watt。少到写出来是 0 的不算 */
const LEAST = { net: 0.5, watt: 0.05 };
const who = (by, t) => { if (t < since() || off(t)) return []; const sum = total[by](t); return SHARE[jobAt(t)?.kind ?? (FP.mode === 'low' && t > NOW.low - 40 ? 'low' : 'idle')][by].map(([n, f]) => [n, f * sum]).filter(([, v]) => v >= (LEAST[by] || 0.02)).sort((a, b) => b[1] - a[1]).slice(0, 3); };

/* ———— 一段时间：图上的点、冲得最高的几次、平均、过线多久 ———— */
/** 挑最高（电池挑最低）的三次，两次之间至少隔开 gap 分钟；一样高的先说近的 */
const pick = (list, low) => { const out = [], gap = low ? 360 : 90; for (const p of list.filter((x) => !low || x.v < 95).sort((a, b) => (low ? a.v - b.v : b.v - a.v) || b.t - a.t)) { if (out.every((o) => Math.abs(o.t - p.t) >= gap)) out.push(p); if (out.length === 3) break; } return out; };
const sum = (list, low) => { let s = 0, over = 0, hi = null, lo = null; for (const p of list) { s += p.v; if (p.v >= FP.heat.hot) over++; if (!hi || p.v > hi.v) hi = p; if (!lo || p.v < lo.v) lo = p; } return list.length ? { s, n: list.length, over, hi, lo, best: low ? lo : hi } : null; };
const memo = {}, once = (m, k, f) => (memo[`${REC()}|${m}|${k}`] ??= f()), LOW = { batt: true };
/** 从 a 到 b 的小结，最多一天。前天和更早的五分钟看一次，再补上每一次的最高点，所以最高值不会漏。 */
const span = (st, m, a, b) => once(m, `${st}|${a}|${b}`, () => {
  const back = madeOf(a), step = back > 1 ? 5 : 1, list = [], low = LOW[m], add = (t) => { const v = val(m, t); if (v != null) list.push({ t, v }); }; for (let t = a; t < Math.min(FP.now[st] + 1, b); t += step) add(t);
  const s = sum(list, low); if (!s) return { tops: [] }; if (back > 1) for (const d of new Set([dayOf(back), dayOf(Math.max(1, madeOf(b - 1)))])) [...d.list.map((x) => x.top), ...(d.away ? [d.away.a + d.away.len] : [])].forEach((t) => { if (t >= a && t < b) add(t); });
  const all = sum(list, low); return { ...s, over: s.over * step, hi: all.hi, lo: all.lo, best: all.best, tops: pick(list, low) };
});
const join = (list) => { const l = list.filter((x) => x.n); if (!l.length) return null; const by = (f, k) => l.reduce((a, x) => (f(x[k].v, a[k].v) ? x : a))[k], up = (x, y) => x > y, down = (x, y) => x < y; return { s: l.reduce((a, x) => a + x.s, 0), n: l.reduce((a, x) => a + x.n, 0), over: l.reduce((a, x) => a + x.over, 0), hi: by(up, 'hi'), lo: by(down, 'lo') }; };
/** 那天头一格有记录的是第几格 */
const dayStart = (st, m, a, step) => { let i = 0; while (i < 1440 / step - 1 && !span(st, m, a + i * step, a + (i + 1) * step).n) i++; return i; };
const DAYS = { d7: 7, d30: 30, y1: 364 }, HOURS36 = 2160;
/** 一段时间画成什么样，看真的记了多久：
      line  一条曲线     1 小时、24 小时；别的几段里，一共还没记满一天半的
      part  4 小时一根   记了不到 8 天；四天以内的两小时一根。头上还没开始记的、今天还没到的那几格裁掉
      day   一天一根     记了不到 45 天
      week  一周一根     再长的
    返回 { kind, tops, avg, lo, hi, over, from, whole }：from 是第一条记录，whole 是不是把这段时间记满了；
    part 另有 step（一根几分钟）、skip（第一天裁掉了几格）；line 另有 data [[t, v], …]，一分钟一个，没记录的不列；柱另有 bars [{ v, lo, hi, avg, t, a, b }, …]，没记录的只有 a、b；一条都没有时 kind 是 none */
const calc = (st, m, r) => once(m, `${st}|${r}`, () => {
  const now = FP.now[st], low = LOW[m], len = { h1: 60, h24: 1440 }[r], start = len ? now - len : midnight(DAYS[r] - 1), born = since(), whole = born <= start + 1, a0 = Math.max(start, born);
  if (now - a0 < 1) return { kind: 'none', tops: [] };
  if (len || now - a0 <= HOURS36) {
    const all = []; for (let t = a0; t <= now; t++) { const v = val(m, t); if (v != null) all.push({ t, v }); } const s = sum(all, low), tops = pick(all, low);
    return { kind: 'line', data: all.map((p) => [p.t, p.v]), tops: tops.length ? tops : [s.best], avg: s.s / s.n, lo: s.lo.v, hi: s.hi.v, over: s.over, from: all[0].t, whole };
  }
  const days = Math.min(DAYS[r], madeOf(a0) + 1), kind = days <= 8 ? 'part' : days <= 45 ? 'day' : 'week', o = midnight, day = (back) => span(st, m, o(back), o(back - 1));
  const all = Array.from({ length: days }, (_, i) => day(days - 1 - i)), s = join(all), tops = pick(all.flatMap((x) => x.tops), low), one = (g, a, b) => (g?.n ? { v: low ? g.lo.v : g.hi.v, t: low ? g.lo.t : g.hi.t, lo: g.lo.v, hi: g.hi.v, avg: g.s / g.n, a, b } : { v: null, a, b });
  const step = days <= 4 ? 120 : 240, skip = Math.floor((all[0].n ? dayStart(st, m, o(days - 1), step) : 0)), bars = kind === 'part' ? Array.from({ length: Math.floor((now - o(days - 1)) / step) + 1 - skip }, (_, i) => { const a = o(days - 1) + (i + skip) * step; return one(span(st, m, a, a + step), a, a + step); })
    : kind === 'day' ? all.map((g, i) => one(g, o(days - 1 - i), o(days - 2 - i)))
      : Array.from({ length: Math.ceil(days / 7) }, (_, i) => { const n = Math.ceil(days / 7) - 1 - i, f = Math.max(0, days - (n + 1) * 7); return one(join(all.slice(f, days - n * 7)), o(days - 1 - f), o(n * 7 - 1)); });
  return { kind, bars, tops: tops.length ? tops : [low ? s.lo : s.hi], avg: s.s / s.n, lo: s.lo.v, hi: s.hi.v, over: s.over, from: a0, whole, ...(kind === 'part' ? { step, skip } : {}) };
});
/** val(读数, 时刻) 是多少，没有记录是 null；who(排名, 时刻) 是占得最多的三个；calc(哪种时候, 读数, 哪段时间) 是一段时间的小结 */
FP.past = { val, who, calc };
})();
