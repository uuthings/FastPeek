/* 预览和测试用的示例数据。进程名都是大家认识的软件，数字在一台 MacBook Pro 16（M2 Max）的实测范围里，不是谁的真实记录。
   三种时候：idle 是平时（今天 17:42），busy 是一边编译一边导出视频（今天 15:08），
   low 是快见底：没插电、电快没了，磁盘快满了，内存紧张，也是 17:42，用来看到了线以后的颜色。
   level：0 没事，1 橙，2 红。温度的两条界线见 FP.heat。
   进程的 CPU 按整机 12 个核算，所有进程加起来等于总数。改完跑 node design/tools/export-fixture.mjs */
(() => {
const FP = (window.FP = window.FP || {});

FP.machine = { model: 'MacBook Pro 16', chip: 'M2 Max', eCores: 4, pCores: 8, gpuCores: 38, memory: 32, disk: 995, link: 37500, version: '0.1.0' }; // link 是 Wi-Fi 的连接速率 300 Mbps，换成 KB/s

/** 温度的两条界线，全软件只有这一套：到 warm 算偏高，到 hot 算很高 */
FP.heat = { warm: 80, hot: 95 };

FP.state = {
  idle: {
    clock: '17:42', date: '12月22日 周二',
    cpu:   { use: 9, user: 6, sys: 3, free: 91, temp: 43, level: 0, tempLevel: 0, eGHz: '1.3', pGHz: '2.4', watt: '2', throttle: '没有降速', throttled: false,
             load: ['2.1', '2.4', '2.6'], uptime: '6 天 4 小时', peak: { use: 100, temp: 104, watt: 49, at: '15:26' } },
    // 每个核：占用 %、温度（null 是核闲着、系统给了假值，画面上写“—”）。前 4 个是能效核，后 8 个是性能核
    cores: [[31, 40], [26, 41], [19, 40], [14, 39], [7, 43], [5, 42], [3, 41], [1, null], [0, null], [2, 40], [0, null], [0, null]],
    gpu:   { use: 3, render: 3, tiler: 1, temp: 41, level: 0, tempLevel: 0, mhz: 444, watt: '0.2', vram: '1.4 GB', fps: 3 },
    ane:   { use: 0 },
    mem:   { use: 62, usedGB: '19.8', app: '15.6', wired: '2.9', compressed: '1.3', cache: '9.1', free: '3.1', pressure: '正常', level: 0, swap: '0', speed: '8 GB/s' },
    disk:  { free: 234, total: 995, usedPct: 76, purgeable: 73, read: '0.3 MB/s', write: '1.1 MB/s', temp: 31, level: 0 },
    net:   { down: '40 KB/s', up: '12 KB/s', downKB: 40, upKB: 12, ping: 16, level: 0 },
    batt:  { pct: 90, plugged: true, text: '接着电源', health: 84, cycles: 552, temp: 30, level: 0 },
    power: { total: 8, level: 0 },
    fan:   { left: 0, right: 0, max: 5349, text: '停转', level: 0 },
    sense: { heatsink: 30, airL: 36, airR: 37, wifi: 36, ssd: 31, batt1: 30, batt2: 30, gpu1: 41, gpu2: 40 },
  },
  busy: {
    clock: '15:08', date: '12月22日 周二',
    cpu:   { use: 96, user: 84, sys: 12, free: 4, temp: 101, level: 2, tempLevel: 2, eGHz: '2.0', pGHz: '3.5', watt: '48', throttle: '开始降速', throttled: true,
             load: ['14.2', '9.8', '5.1'], uptime: '6 天 2 小时', peak: { use: 100, temp: 102, watt: 49, at: '11:26' } },
    cores: [[98, 97], [97, 96], [96, 95], [95, 94], [99, 98], [98, 100], [99, 101], [97, 97], [96, 96], [95, 99], [92, 95], [90, 93]],
    gpu:   { use: 88, render: 88, tiler: 21, temp: 55, level: 1, tempLevel: 0, mhz: 1338, watt: '25', vram: '4.6 GB', fps: 60 },
    ane:   { use: 100 },
    mem:   { use: 88, usedGB: '28.2', app: '20.4', wired: '3.6', compressed: '4.2', cache: '3.1', free: '0.7', pressure: '偏紧', level: 1, swap: '2.1 GB', speed: '96 GB/s' },
    disk:  { free: 234, total: 995, usedPct: 76, purgeable: 73, read: '1.8 GB/s', write: '920 MB/s', temp: 35, level: 0 },
    net:   { down: '24 MB/s', up: '310 KB/s', downKB: 24000, upKB: 310, ping: 21, level: 0 },
    batt:  { pct: 62, plugged: false, text: '还能用 35 分钟', health: 84, cycles: 552, temp: 33, level: 0 },
    power: { total: 90, level: 0 },
    fan:   { left: 1350, right: 1350, max: 5349, text: '1350 转', level: 0 },
    sense: { heatsink: 32, airL: 47, airR: 49, wifi: 42, ssd: 35, batt1: 33, batt2: 33, gpu1: 55, gpu2: 54 },
  },
  low: {
    clock: '17:42', date: '12月22日 周二',
    cpu:   { use: 22, user: 15, sys: 7, free: 78, temp: 52, level: 0, tempLevel: 0, eGHz: '1.6', pGHz: '2.6', watt: '6', throttle: '没有降速', throttled: false,
             load: ['3.4', '3.0', '2.8'], uptime: '6 天 4 小时', peak: { use: 100, temp: 104, watt: 49, at: '15:26' } },
    cores: [[41, 50], [37, 49], [31, 49], [26, 48], [21, 52], [19, 51], [17, 51], [15, 50], [14, 50], [16, 51], [14, 49], [13, 49]],
    gpu:   { use: 8, render: 8, tiler: 2, temp: 42, level: 0, tempLevel: 0, mhz: 462, watt: '0.9', vram: '1.9 GB', fps: 24 },
    ane:   { use: 0 },
    mem:   { use: 94, usedGB: '30.1', app: '21.5', wired: '3.7', compressed: '4.9', cache: '1.5', free: '0.4', pressure: '紧张', level: 2, swap: '3.6 GB', speed: '14 GB/s' },
    disk:  { free: 31, total: 995, usedPct: 97, purgeable: 4, read: '40 MB/s', write: '62 MB/s', temp: 32, level: 2 },
    net:   { down: '120 KB/s', up: '36 KB/s', downKB: 120, upKB: 36, ping: 16, level: 0 },
    batt:  { pct: 14, plugged: false, text: '还能用 40 分钟', health: 84, cycles: 552, temp: 31, level: 2 },
    power: { total: 18, level: 0 },
    fan:   { left: 0, right: 0, max: 5349, text: '停转', level: 0 },
    sense: { heatsink: 30, airL: 38, airR: 39, wifi: 37, ssd: 32, batt1: 31, batt2: 31, gpu1: 42, gpu2: 41 },
  },
};

/* 进程，按 CPU 从高到低。cpu、gpu 是占整机的百分比，mem 是 GB，read/write 是 MB/s，net 是 KB/s，watt 是瓦。
   sys 是系统进程：只能看，没有退出按钮；它的磁盘和耗电不给管理员密码读不到，写 null，画面上写“读不到”，量算在“其他”里。
   note 是给看不懂名字的人的一句话。 */
const P = (name, cpu, mem, gpu, read, write, net, watt, more) => ({ name, cpu, mem, gpu, read, write, net, watt, ...more });
FP.procs = {
  idle: [
    P('WindowServer', 2.8, 1.1, 1.9, null, null, 0, null, { sys: true, note: '系统进程，负责把画面显示到屏幕上' }),
    P('Safari', 2.1, 3.4, 0.6, 0, 0.2, 28, 0.8),
    P('Music', 0.9, 0.4, 0.1, 0.1, 0, 5, 0.3),
    P('Finder', 0.4, 0.3, 0, 0.1, 0.2, 0, 0.1),
    P('Mail', 0.3, 0.5, 0, 0, 0.2, 6, 0.1),
    P('Photos', 0.3, 0.7, 0.1, 0.1, 0.2, 1, 0.1),
    P('Notes', 0.2, 0.3, 0, 0, 0, 0, 0.1),
    P('Calendar', 0.1, 0.2, 0, 0, 0, 0, 0.0),
  ],
  busy: [
    P('Xcode', 61.2, 9.8, 0.4, 290, 270, 2, 31),
    P('Final Cut Pro', 22.4, 7.4, 79, 1480, 610, 0, 33),
    P('Safari', 3.9, 3.1, 2.4, 1, 24, 23800, 3.2),
    P('WindowServer', 3.2, 1.2, 6, null, null, 0, null, { sys: true, note: '系统进程，负责把画面显示到屏幕上' }),
    P('Music', 0.6, 0.4, 0, 0.1, 0, 0, 0.3),
    P('Finder', 0.5, 0.3, 0, 0.1, 0, 0, 0.1),
    P('Photos', 0.4, 0.7, 0, 0, 0.1, 1, 0.1),
    P('Mail', 0.3, 0.5, 0, 0, 0, 4, 0.1),
  ],
  low: [
    P('Safari', 8.4, 9.6, 3.1, 2, 4, 92, 5.2),
    P('Xcode', 4.2, 8.2, 0.2, 3, 6, 2, 2.4),
    P('WindowServer', 3, 1.4, 3.2, null, null, 0, null, { sys: true, note: '系统进程，负责把画面显示到屏幕上' }),
    P('Photos', 2.1, 2.9, 1, 6, 2, 18, 1.2),
    P('Music', 0.8, 0.5, 0.1, 0.1, 0, 3, 0.3),
    P('Mail', 0.6, 0.9, 0, 0, 0.3, 4, 0.3),
    P('Finder', 0.4, 0.4, 0, 0.2, 0.2, 0, 0.1),
    P('Notes', 0.2, 0.4, 0, 0, 0, 0, 0.1),
  ],
};
// 剩下没单独列出来的进程合在一起占多少，和上面加起来正好等于总数
FP.others = {
  idle: { cpu: 1.9, mem: 12.9, gpu: 0.3, read: 0, write: 0.3, net: 0, watt: 6.5 },
  busy: { cpu: 3.5, mem: 4.8, gpu: 0.2, read: 28.8, write: 15.9, net: 193, watt: 22.2 },
  low: { cpu: 2.3, mem: 5.8, gpu: 0.4, read: 28.7, write: 49.5, net: 1, watt: 8.4 },
};

/* 历史：横轴是从昨天 0 点起的分钟数。昨晚 23:48 到今早 8:32 没有记录，画面上线落到底、贴着底边走，不能把两头连成一条线。 */
const at = (day, h, m = 0) => day * 1440 + h * 60 + m;            // day 0 是昨天，1 是今天
FP.at = at;
FP.now = { idle: at(1, 17, 42), busy: at(1, 15, 8), low: at(1, 17, 42) };
FP.sleep = [at(0, 23, 48), at(1, 8, 32)];

const K = {
  cpu:  [[0,15,0,12],[0,16,30,18],[0,17,42,14],[0,18,30,9],[0,20,30,7],[0,21,18,10],[0,21,21,46],[0,21,40,52],[0,22,5,64],[0,22,10,71],[0,22,20,58],[0,23,0,47],[0,23,4,12],[0,23,47,5],
         [1,8,33,22],[1,8,40,12],[1,9,30,16],[1,10,20,11],[1,11,8,15],[1,11,12,88],[1,11,20,97],[1,11,26,100],[1,11,34,92],[1,11,38,20],[1,12,10,6],[1,13,20,5],[1,14,10,14],[1,14,48,18],[1,14,52,88],[1,15,8,96],[1,15,26,100],[1,15,50,95],[1,16,4,88],[1,16,8,24],[1,16,40,15],[1,17,20,10],[1,17,42,9]],
  temp: [[0,15,0,48],[0,17,42,50],[0,18,30,46],[0,20,30,43],[0,21,18,45],[0,21,32,78],[0,22,4,92],[0,22,10,97],[0,22,25,90],[0,23,0,84],[0,23,12,58],[0,23,47,44],
         [1,8,33,38],[1,8,45,48],[1,9,30,52],[1,10,20,47],[1,11,8,50],[1,11,14,89],[1,11,26,102],[1,11,34,98],[1,11,44,66],[1,12,10,48],[1,13,20,42],[1,14,10,48],[1,14,48,52],[1,14,56,88],[1,15,2,95],[1,15,8,101],[1,15,26,104],[1,15,50,101],[1,16,4,97],[1,16,14,64],[1,16,40,50],[1,17,20,45],[1,17,42,43]],
  gpu:  [[0,15,0,7],[0,17,42,6],[0,21,18,4],[0,21,22,82],[0,22,10,91],[0,23,0,84],[0,23,3,5],[0,23,47,2],[1,8,33,9],[1,9,30,7],[1,11,10,12],[1,12,0,3],[1,13,20,2],[1,14,50,8],[1,14,55,84],[1,15,8,88],[1,15,26,92],[1,16,2,86],[1,16,6,6],[1,17,42,3]],
  mem:  [[0,15,0,57],[0,17,42,58],[0,21,18,61],[0,21,30,76],[0,23,0,80],[0,23,10,64],[0,23,47,60],[1,8,33,57],[1,10,20,61],[1,11,10,66],[1,11,30,79],[1,11,50,70],[1,14,10,66],[1,14,54,80],[1,15,8,88],[1,15,26,90],[1,16,4,87],[1,16,20,68],[1,17,42,62]],
  disk: [[0,15,0,8],[0,17,42,6],[0,21,18,4],[0,21,24,1500],[0,22,10,2100],[0,23,0,1600],[0,23,4,10],[0,23,47,2],[1,8,33,60],[1,9,30,9],[1,11,10,30],[1,11,14,420],[1,11,34,380],[1,11,40,12],[1,13,20,3],[1,14,50,20],[1,14,56,2100],[1,15,8,2720],[1,15,26,2600],[1,16,2,1900],[1,16,8,16],[1,17,42,1.4]],
  net:  [[0,15,0,120],[0,17,42,90],[0,20,0,80],[0,20,4,3100],[0,21,6,2900],[0,21,10,60],[0,23,47,30],[1,8,33,900],[1,8,50,160],[1,10,20,240],[1,12,0,60],[1,13,20,30],[1,14,58,120],[1,15,1,21000],[1,15,8,24000],[1,15,14,23000],[1,15,16,180],[1,16,40,300],[1,17,42,40]],
  power:[[0,15,0,13],[0,17,42,12],[0,21,18,10],[0,21,24,52],[0,22,10,63],[0,23,0,55],[0,23,6,11],[0,23,47,8],[1,8,33,14],[1,10,20,12],[1,11,8,13],[1,11,13,58],[1,11,26,69],[1,11,36,60],[1,11,40,14],[1,13,20,8],[1,14,48,15],[1,14,56,82],[1,15,8,90],[1,15,26,92],[1,16,4,84],[1,16,10,17],[1,17,20,9],[1,17,42,8]],
  batt: [[0,15,0,100],[0,23,47,100],[1,8,33,100],[1,14,20,100],[1,14,50,91],[1,15,8,62],[1,15,20,46],[1,16,6,52],[1,17,0,80],[1,17,42,90]],
};
/** 快见底那一回：前面和平时是同一天，最后一段换成这几样。从哪一刻换起，看每样的第一个点 */
const LOW = {
  cpu: [[1,16,40,15],[1,17,20,19],[1,17,42,22]], temp: [[1,16,40,50],[1,17,20,50],[1,17,42,52]], gpu: [[1,16,6,6],[1,17,42,8]], mem: [[1,16,20,68],[1,17,0,82],[1,17,42,94]],
  disk: [[1,16,8,16],[1,17,20,60],[1,17,42,102]], net: [[1,16,40,300],[1,17,42,120]], power: [[1,16,10,17],[1,17,20,16],[1,17,42,18]], batt: [[1,15,20,46],[1,16,10,52],[1,17,0,31],[1,17,42,14]],
};
const wob = { cpu: 2.2, temp: 0.8, gpu: 1.4, mem: 0.3, disk: 0, net: 0, power: 0.9, batt: 0 };
const hash = (n) => { const x = Math.sin(n * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); };
const noise = (seed, t) => { const i = Math.floor(t), f = t - i, u = f * f * (3 - 2 * f); return (hash(i + seed * 971) * (1 - u) + hash(i + 1 + seed * 971) * u) * 2 - 1; };
const seedOf = Object.fromEntries(Object.keys(K).map((k, i) => [k, i + 1]));
const point = ([d, h, m, v]) => [at(d, h, m), v], keys = Object.fromEntries(Object.entries(K).map(([k, list]) => [k, list.map(point)])), lows = Object.fromEntries(Object.entries(LOW).map(([k, list]) => { const l = list.map(point); return [k, [...keys[k].filter(([t]) => t < l[0][0]), ...l]]; }));

/** 某个读数在某一分钟的值；睡眠时返回 null。metric：cpu temp gpu mem disk net power batt（disk 是读加写 MB/s，net 是下载 KB/s）。
    FP.mode 是取哪种时候，只有 low 用得上 */
FP.valueAt = (metric, t) => {
  if (t > FP.sleep[0] && t < FP.sleep[1]) return null;
  const k = (FP.mode === 'low' ? lows : keys)[metric];
  let i = k.findIndex(([x]) => x >= t);
  if (i <= 0) return k[i < 0 ? k.length - 1 : 0][1];
  const [x0, a] = k[i - 1], [x1, b] = k[i];
  if (x0 < FP.sleep[0] && x1 > FP.sleep[1]) return t <= FP.sleep[0] ? a : b;
  let v = a + (b - a) * ((t - x0) / (x1 - x0));
  const edge = Math.min(1, (x1 - t) / 3, (t - x0) / 3);           // 关键点上不加抖动，最高点的数才对得上
  if (metric === 'disk' || metric === 'net') v *= 1 + 0.35 * edge * noise(seedOf[metric], t / 4) ;
  else v += wob[metric] * edge * (noise(seedOf[metric], t / 5) * 1.6 + noise(seedOf[metric] + 20, t / 1.7));
  return metric === 'temp' ? Math.min(104, v) : metric === 'cpu' || metric === 'gpu' || metric === 'mem' ? Math.min(100, Math.max(0, v)) : Math.max(0, v);
};
/** 最近 60 秒，每秒一个点，共 61 个，最后一个正好是现在的读数 */
const live = {
  idle: { cpu: [9, 4.5], sys: [3, 1.4], temp: [43, 0.8], gpu: [3, 2.4], gpuTemp: [41, 0.5], mem: [62, 0.15], disk: [1.4, 1.6], read: [0.3, 0.5], write: [1.1, 1.3], net: [40, 34], up: [12, 11], power: [8, 1.3], batt: [90, 0] },
  low: { cpu: [22, 4.5], sys: [7, 1.6], temp: [52, 0.8], gpu: [8, 2.6], gpuTemp: [42, 0.5], mem: [94, 0.2], disk: [102, 30], read: [40, 12], write: [62, 18], net: [120, 60], up: [36, 18], power: [18, 1.6], batt: [14, 0] },
  busy: { cpu: [96, 3.2], sys: [12, 2.4], temp: [101, 1.1], gpu: [88, 4.5], gpuTemp: [55, 0.6], mem: [88, 0.4], disk: [2720, 420], read: [1800, 420], write: [920, 260], net: [24000, 2600], up: [310, 120], power: [90, 2.6], batt: [62, 0] },
};
/* metric 除了 valueAt 那些，还有 sys（系统占用，已含在 cpu 里）、gpuTemp、read、write（MB/s）、up（上传 KB/s） */
FP.minute = (state, metric) => {
  const [now, amp] = live[state][metric];
  return Array.from({ length: 61 }, (_, i) => {
    if (i === 60) return now;
    const k = Math.min(1, (60 - i) / 4), s = (seedOf[metric] ?? { sys: 11, gpuTemp: 12, read: 13, write: 14, up: 15 }[metric]) + (state === 'busy' ? 40 : 60);
    let v = now + k * amp * (noise(s, i / 2.3) * 0.9 + noise(s + 7, i / 7) * 0.8);
    if (state === 'busy' && metric === 'temp') v -= (60 - i) * 0.055;                       // 还在往上升
    const cap = { cpu: 100, gpu: 100, mem: 100, batt: 100, temp: 104 }[metric] ?? Infinity;
    return Math.min(cap, Math.max(metric === 'cpu' || metric === 'gpu' ? 0.5 : 0, v));
  });
};

/** 第 i 个核（0–3 能效核，4–11 性能核）最近 60 秒的占用，最后一个是现在 */
FP.coreMinute = (state, i) => {
  const now = FP.state[state].cores[i][0], amp = state === 'busy' ? 5 : Math.max(2, now * 0.7);
  return Array.from({ length: 61 }, (_, k) => (k === 60 ? now : Math.min(100, Math.max(0, now + Math.min(1, (60 - k) / 4) * amp * (noise(100 + i, k / 2.1) + noise(130 + i, k / 6) * 0.7)))));
};

/** 24 小时里冲高的三次：时间、CPU 温度、占用，和当时最占 CPU 的 3 个进程（历史里每分钟只存前 3 名） */
FP.peaks = [
  { t: at(1, 15, 26), day: '今天', clock: '15:26', temp: 104, cpu: 100, power: 92, top: [['Xcode', 58], ['Final Cut Pro', 24], ['Safari', 4]] },
  { t: at(1, 11, 26), day: '今天', clock: '11:26', temp: 102, cpu: 100, power: 69, top: [['Xcode', 81], ['Safari', 4], ['WindowServer', 3]] },
  { t: at(0, 22, 10), day: '昨天', clock: '22:10', temp: 97, cpu: 71, power: 63, top: [['Final Cut Pro', 52], ['WindowServer', 6], ['Safari', 3]] },
];
})();
