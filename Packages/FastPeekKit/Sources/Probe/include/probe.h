#pragma once
#include <stdbool.h>
#include <stdint.h>

// 把一台苹果芯片 Mac 的读数从系统和硬件里读出来。只有 C 和一点 Objective-C，每个 .c、.m 各管一类，互不依赖。
// 每个数从哪来、有什么坑，见 docs/03-读数方法.md。
//
// 几条通用的规矩：
// - 单位只用一种：字节、秒、摄氏度、瓦、伏、安、兆赫、毫安时、0 到 100 的百分比。
// - 读不到：小数是 NAN，整数是 -1，字串是空的，返回 bool 的是 false。不拿 0 代替。
// - 这里不判断数的真假，读到什么给什么，只在注明的地方除外。判断在 Core 的 Trust.swift。
// - 写着“累计”的从开机（或进程启动）起一直往上加。要速度就读两次，相减，除以两次 probe_awake_seconds 的差。
// - 没有锁。带句柄的，同一个句柄只在一个串行队列上用；不带句柄的哪条线程都能调。
// - 写到 out 里的个数是返回值，不超过 cap。读失败是 -1。
// - “一次约”是 CPU 时间，2026-12-22 在 M2 Max、macOS 27.0 上量的：在 utility 队列上每秒读一次。连着读会显得便宜好几倍，不能当真。

#pragma clang assume_nonnull begin

/// 开机以来醒着的秒数。电脑睡着时它不走，所以睡一觉醒来算速度，不会把睡着的时间摊进去
double probe_awake_seconds(void);

// MARK: 这台电脑（machine.c）。启动时读一次就够

typedef struct {
    char identifier[32];    ///< Mac14,6
    char name[64];          ///< MacBook Pro (16-inch, 2023)
    char chip[32];          ///< Apple M2 Max
    int efficiency_cores, performance_cores, super_cores, gpu_cores;
    double memory;
} probe_machine;
void probe_read_machine(probe_machine *out);

/// 序列号。只给“本机信息”那一页看，别存、别打印
bool probe_read_serial(char *out, int cap);

// MARK: CPU（cpu.c）

/// 一个核从开机起的忙闲计数，累计，100 格一秒。32 位会绕回，相减要用无符号减法（Swift 的 &-）
typedef struct { uint32_t user, system, idle; } probe_core_ticks;
/// 每个核各一份；全部加起来就是总占用。一秒一次，一次约 0.03 毫秒
int probe_read_cores(probe_core_ticks *out, int cap);

/// 每个核是哪一种：'E' 能效核，'P' 性能核，'S' 超级核。顺序和 probe_read_cores 一样。启动时读一次
int probe_core_kinds(char *out, int cap);
/// 把设备树里写的 E、P、M 换成上面三种，不碰硬件。is_super 是系统把最快的那一档核叫 Super
void probe_name_kinds(char *kinds, int n, bool is_super);

/// 1、5、15 分钟的负载。系统 5 秒才更新一次
bool probe_read_load(double out[_Nonnull 3]);

/// 哪一刻开的机，1970 年起的秒数
double probe_boot_time(void);

/// 系统给的散热压力（libkern/OSThermalNotification.h）：0 正常，1 有点热，2 重，3、4 更重；问不到是 -1。从 2 起才明显压频率。系统自己发的通知，读它不花什么
int probe_thermal_level(void);

// MARK: 内存（memory.c）

typedef struct {
    /// 应用、联动、压缩：三个加起来就是活动监视器的“已使用内存”
    double app, wired, compressed;
    /// 随时能腾出来的
    double cache;
    double swap;
    /// 系统给的压力：1 正常，2 偏紧，4 紧张
    int pressure;
} probe_memory;
/// 一秒一次，一次约 0.02 毫秒
bool probe_read_memory(probe_memory *out);

// MARK: GPU（gpu.c）

typedef struct { double use, renderer, tiler, memory; } probe_gpu;
/// 占用、渲染、几何（百分比，整数）和占着的内存。一秒一次，一次约 0.09 毫秒。
/// 前三样说的是从上一次有人读到现在，不管是谁读的：别的监视软件刚读过，这里就是 0。总占用用 PROBE_GPU 的 gpu_busy，它不受别人影响
bool probe_read_gpu(probe_gpu *out);

/// 一个连着 GPU 的客户，它用掉的 GPU 秒数是累计的。一个进程可能有好几个
typedef struct { uint64_t id; int32_t pid; double seconds; } probe_gpu_client;
/// 系统进程的也在里面。各客户的速度加起来就是 GPU 忙的比例。客户关掉时它的计数也没了，要按 id 相减。跟着进程一起读，一次约 1.1 毫秒
int probe_read_gpu_clients(probe_gpu_client *out, int cap);

// MARK: 传感器和风扇（smc.c）。走未公开的 AppleSMC

typedef struct probe_smc probe_smc;
typedef struct {
    char id[5];             ///< SMC 编号，例如 Tp01
    char kind;              ///< 'T' 温度，'V' 电压，'I' 电流，'P' 功率
    const char *_Nullable name;     ///< 对照表里的英文名，例如 CPU performance core 1；苹果没说是什么的是空的。一直有效，不用放
    double value;
} probe_sensor;
typedef struct { double rpm, target, min, max; } probe_fan;

/// 没有 SMC 返回空。unnamed：苹果没说是什么的温度编号也列出来，两百多个，头一次读要约 40 毫秒，以后每次读也贵好几倍
probe_smc *_Nullable probe_smc_open(bool unnamed);
void probe_smc_close(probe_smc *smc);
/// 头一次先拿对照表里这一代芯片的编号逐个试一遍，留下这台机器有的，约 3 毫秒。从没读到过大于 0 的数的不列，当作这台机器没有。核闲着时温度会给 5° 左右的假值，这里照给。
/// 三秒一次；要一直看着时一秒一次。一次约 0.9 毫秒
int probe_smc_sensors(probe_smc *smc, probe_sensor *out, int cap);
/// 转速 0 就是真的停着
int probe_smc_fans(probe_smc *smc, probe_fan *out, int cap);
/// 单独问一个编号：对照表里没有的，例如 TCMb（芯片里最热的地方）、PHPS（整块芯片的功率）；或者只要其中几个，不想全列一遍。没有是 NAN
double probe_smc_value(probe_smc *smc, const char *id);

// MARK: 另一组温度（hid.c）。只有代号，例如 PMU tdie1，苹果没说量的是哪里，不能拿来当 CPU 温度。设置里开了才读

typedef struct probe_hid probe_hid;
typedef struct { char name[48]; double value; } probe_hid_sensor;   ///< 名字可能有重的
/// 不要权限，不弹窗。没有返回空。打开约 3 毫秒，读一次约 2 到 4 毫秒（64 个）
probe_hid *_Nullable probe_hid_open(void);
void probe_hid_close(probe_hid *hid);
int probe_hid_read(probe_hid *hid, probe_hid_sensor *out, int cap);

// MARK: 频率、功耗、神经引擎、内存读写、帧率（report.m）。走未公开的 IOReport

typedef struct probe_report probe_report;
typedef enum {
    PROBE_CPU,              ///< 频率、神经引擎占用，老系统还有功耗。三秒一次，一次约 1.5 毫秒，花在电源管理那个设备上
    PROBE_GPU,              ///< 占用、频率、功耗。一秒一次，一次约 0.6 毫秒
    PROBE_MEMORY_SPEED,     ///< 全机和神经引擎读写内存。一次约 0.3 毫秒
    PROBE_FRAMES,           ///< 屏幕每秒换了多少帧。看着时才开，一秒一次，一次约 0.8 毫秒
} probe_report_kind;
typedef struct {
    double efficiency_mhz, performance_mhz, super_mhz, gpu_mhz;
    double gpu_max_mhz;
    /// GPU 忙着的时间，百分比，累计相减得来的。和各客户的时间加起来对得上
    double gpu_busy;
    double gpu_watts;
    /// macOS 27 起系统只给 0，这里就是 NAN，改用 PHPS 减 GPU；之前的系统是准的
    double cpu_watts;
    double ane_use;
    /// 字节每秒
    double memory_read, memory_write, ane_read, ane_write;
    /// 几块屏里换得最多的那块
    double frames;
} probe_report_values;

/// 这台机器没有这几样返回空
probe_report *_Nullable probe_report_open(probe_report_kind kind);
void probe_report_close(probe_report *report);
/// 从上次读到这次的平均。第一次读只记下起点，返回 false。这一种不管的几样是 NAN；一直没醒过的核，频率也是 NAN
bool probe_report_read(probe_report *report, probe_report_values *out);

/// 每种核和 GPU 最快能到多少兆赫：频率表里最高的一档。写在设备树里，不会变，用到时读一次，约 0.9 毫秒。没有这种核、不知道的是 NAN
typedef struct { double efficiency, performance, superb, gpu; } probe_top_clocks;
void probe_read_top_clocks(probe_top_clocks *out);

// MARK: 磁盘（disk.m）

typedef struct {
    char path[1024];
    char file_system[32];   ///< APFS
    char model[64];         ///< APPLE SSD AP1024Z
    char link[32];          ///< Apple Fabric、USB、Thunderbolt
    double total;
    bool internal, ejectable;
    uint64_t drive;         ///< 它在哪块盘上，交给 probe_read_drive；几个卷可能在同一块盘上。0 是找不到
} probe_volume;
/// 本机的盘，第一个是系统盘。网络盘、磁盘映像和系统自己藏起来的卷不算。一次约 0.5 毫秒，插拔了才用再读。
/// 都是内核和设备登记里现成的，不去问盘，有一块不回话也不会卡住
int probe_read_volumes(probe_volume *out, int cap);
/// 挂着的卷变没变：数和上次不一样就再读一遍 probe_read_volumes。一次约 0.02 毫秒
uint64_t probe_volumes_mark(void);

typedef struct {
    char name[256];         ///< 卷名。也要问盘才知道，所以不在上面的名单里
    double available;       ///< 含系统随时能清掉的，和访达一致
    double empty;           ///< 真正空着的
} probe_space;
/// 剩余空间。慢，一次约 18 毫秒，一分钟一次就够。这一样和 probe_read_drive_health 是真的去问盘：它不回话，这里就一直等着，每块盘各用一个线程
bool probe_read_space(const char *path, probe_space *out);

/// 这块盘开机（或插上）以来读写的字节，累计。一秒一次，一次约 0.26 毫秒
bool probe_read_drive(uint64_t drive, double *read, double *written);

typedef struct {
    double life_used, spare, temperature, read, written, power_on_hours;
    int64_t unsafe_shutdowns, errors;
} probe_drive_health;
/// 硬盘自己记的健康数据。十分钟一次就够，第一次约 6 毫秒；别的软件正好也在问，就等它一下，最多 0.2 秒。不是 NVMe、或者硬盘盒不给读，返回 false
bool probe_read_drive_health(uint64_t drive, probe_drive_health *out);

// MARK: 网络（network.m、traffic.m、ping.c、ask.c）

/// 一块网卡收发的字节，累计。有的系统可能只给 32 位的，约 4 GB 绕一圈，每块卡要分开减
typedef struct { char name[16]; uint64_t received, sent; double speed; /**< 连接速率，字节每秒。Wi‑Fi 的一直在变，只能当个大概；0 是不知道：没插着，或者是网桥这类虚拟的 */ } probe_link;
/// only 写了 bridge0 这样的名字，就只读那一块，不管它是哪种；没有这块，返回 0 个。
/// 不写就只列真的网卡：Wi‑Fi、网线、隔空投送。VPN 和虚拟机的不列，它们的流量最后也从这些卡走，列了会重复。一秒一次，一次约 0.02 毫秒
int probe_read_links(const char *_Nullable only, probe_link *out, int cap);

typedef struct {
    char interface[16];     ///< en0
    char kind;              ///< 'w' Wi‑Fi，'e' 网线，'o' 别的
    char address[46], router[46];
    char hardware_address[18]; ///< 网卡出厂时的地址。开着“私有 Wi‑Fi 地址”时，路由器看到的是另一个
    uint64_t mark;          ///< 认是不是同一个网络的记号，从路由器的物理地址算的：两个地方的内网地址可能一模一样。开着 VPN、代理时把它们也算进去。只在这一次运行里比得。0 是系统还没找到路由器，或者没有
    char dns[4][46];
} probe_route;
/// 现在走哪块网卡；开着 VPN 时给的是它底下那块真的。only 写了 en0 这样的名字，就只看那一块。没有连着网返回 false。五秒一次，一次约 0.4 毫秒
bool probe_read_route(const char *_Nullable only, probe_route *out);

typedef struct {
    char name[33];          ///< 要“定位”权限，没给就是空的
    int generation;         ///< 4、5、6、7，更老的是 0
    int channel;
    double band;            ///< 2.4、5、6
    double signal, noise;   ///< dBm
    double rate;            ///< Mbps
} probe_wifi;
/// 不要权限，也不会弹窗。没连 Wi‑Fi 返回 false。五秒一次，一次约 0.6 毫秒，另要等 3 毫秒左右
bool probe_read_wifi(probe_wifi *out);

/// 每个进程收发多少。走未公开的 NetworkStatistics，订阅着每一条连接，约多占 0.7 MB
typedef struct probe_traffic probe_traffic;
typedef struct { int32_t pid; double bytes; /**< 收加发 */ } probe_traffic_user;
probe_traffic *_Nullable probe_traffic_open(void);
void probe_traffic_close(probe_traffic *traffic);
/// 从上次读成到这次，每个进程收发了多少；没列出来的就是没有。seconds 是中间隔了多少秒。第一次读只记下起点，返回 -1；
/// 系统半秒没回话也是 -1，这一段的字节不丢，下一次一起给，seconds 也就长一截。
/// 只看得到当前用户自己的进程。走本机内部的连接也算在里面。跟着进程一起读，一次约 1.3 毫秒，要等几毫秒
int probe_traffic_read(probe_traffic *traffic, probe_traffic_user *out, int cap, double *seconds);

/// 发一个 ping，等回来，最多等 timeout 秒，会一直占着线程。毫秒，没回来是 NAN。
/// address 是 IPv4 地址或域名；域名要先查地址，那一段不算在 timeout 里。局域网里的地址（路由器）会弹“本地网络”的授权窗，没得到用户同意别填。
/// 有的代理软件把每个域名都解析成自己的假地址（198.18 开头），ping 它是它自己在回，不到 1 毫秒，不是真的，也算没回来
double probe_ping(const char *address, double timeout);

// MARK: 供电（power.m）

typedef struct {
    double percent;
    bool charging, plugged;
    double minutes;                     ///< 充着是还要多久充满，用着电池是还能用多久；没有是 NAN
    int cycles;
    double capacity, design_capacity;   ///< 毫安时：现在能充到多少，出厂设计多少
    double volts, amps;                 ///< 充电是正的，放电是负的
    double adapter_watts;
} probe_battery;
/// 没有电池返回 false。五秒一次，一次约 0.3 毫秒
bool probe_read_battery(probe_battery *out);

typedef struct {
    char id[64];            ///< 同一副耳机的左右两只、盒子是同一个
    char name[128];         ///< 用户自己起的名字
    char part;              ///< 耳机：'L' 左，'R' 右，'C' 盒子；别的是 0
    double percent;
} probe_accessory;
/// 键盘、鼠标、触控板、耳机的电量，和“电池”小组件同一个来源，不要“蓝牙”权限。五秒一次，一次约 0.1 毫秒
int probe_read_accessories(probe_accessory *out, int cap);

// MARK: 进程（process.c）

typedef struct { int32_t pid, parent; uint32_t user; double started; /**< 1970 年起的秒数 */ char name[33]; /**< 最多 15 个字，长的会截断 */ } probe_process;
/// 全部进程，含系统的。一次约 0.45 毫秒
int probe_list_processes(probe_process *out, int cap);
/// 只问一个，已经不在了是 false。进程号会重用，started 对得上才是同一个进程
bool probe_find_process(int32_t pid, probe_process *out);
/// 可执行文件在哪。系统进程的也能问。一次约 2 微秒
bool probe_process_path(int32_t pid, char *out, int cap);
/// 替谁干活：网页的内容进程归浏览器，系统服务归用着它的软件。别的用户的问不到，是 -1
int32_t probe_process_owner(int32_t pid);

/// 全部是累计，只有 memory 是现在的。cpu 是秒，energy 是焦。
/// children：它的子进程（连同孙子）已经退出的那些，一共用了多少 CPU 秒。编译时大半的 CPU 都花在活不到两秒的进程上，靠它补回来
typedef struct { double cpu, children, memory, read, written, energy; } probe_process_usage;
/// 只读得到当前用户自己的进程，别的返回 false。一次约 6 微秒
bool probe_read_process(int32_t pid, probe_process_usage *out);
/// 看详情时才问的：几个线程、内存最高到过多少。也只读得到自己的，一次约 3 微秒
typedef struct { int32_t threads; double peak; } probe_process_more;
bool probe_read_process_more(int32_t pid, probe_process_more *out);

typedef struct { int32_t pid; double value; } probe_process_value;
/// 全部进程用掉的 CPU 秒数，累计。启动 /bin/ps，系统给了它读别的用户的权限；内核自己不在里面。要等，一次约 20 毫秒 CPU，开着面板或进程页时才跑
int probe_run_ps(probe_process_value *out, int cap);
typedef struct { int32_t pid, threads; double memory; } probe_top_value;
/// 全部进程的内存和几个线程，内核是 0 号。启动 /usr/bin/top，要等一秒多，一次约 0.9 秒 CPU，开着进程页时才跑，一分钟一次
int probe_run_top(probe_top_value *out, int cap);
/// 系统设置里“最大容量”那个百分数，没有电池、没给都是 NAN。系统只肯告诉自己的工具，所以启动 /usr/sbin/system_profiler 问它。
/// 要等 0.2 秒，一次约 60 毫秒 CPU；几个星期才变一次，几小时读一次就够
double probe_run_battery_health(void);
/// 上面三个的文字怎么认。单独拿出来是为了测试
int probe_parse_ps(const char *text, probe_process_value *out, int cap);
int probe_parse_top(const char *text, probe_top_value *out, int cap);
double probe_parse_battery_health(const char *text);

// MARK: 端口（ports.c）

/// 一个进程占着的一个 TCP 端口，它在那儿等别人来连。连出去用的、UDP 的都不算。
/// outside：别的电脑也连得上；只在 127.0.0.1、::1 上等的，只有本机连得上
typedef struct { int32_t pid; uint16_t port; bool outside; } probe_port;
/// 同一个进程在同一个端口上 IPv4、IPv6 各等一份的，合成一条。只看得到当前用户自己的进程，别的要管理员权限。
/// 看着时跟着进程一起读，两秒一次，一次约 4 毫秒 CPU（2026-12-23，950 个进程）
int probe_read_ports(probe_port *out, int cap);
/// 只看一个进程占着的，一次约 4 微秒
int probe_read_ports_of(int32_t pid, probe_port *out, int cap);

#pragma clang assume_nonnull end
