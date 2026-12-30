#import "probe.h"
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>

// IOReport 没有公开，下面几个是它导出的函数
typedef struct IOReportSubscription *Subscription;
extern CFMutableDictionaryRef IOReportCopyChannelsInGroup(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t);
extern Subscription IOReportCreateSubscription(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef);
extern CFDictionaryRef IOReportCreateSamples(Subscription, CFMutableDictionaryRef, CFTypeRef);
extern CFStringRef IOReportChannelGetGroup(CFDictionaryRef), IOReportChannelGetChannelName(CFDictionaryRef), IOReportChannelGetUnitLabel(CFDictionaryRef);
extern CFStringRef IOReportStateGetNameForIndex(CFDictionaryRef, int);
extern int64_t IOReportSimpleGetIntegerValue(CFDictionaryRef, int *), IOReportStateGetResidency(CFDictionaryRef, int);
extern int IOReportStateGetCount(CFDictionaryRef);

typedef enum {
    NONE,
    E_STATES, P_STATES, M_STATES, G_STATES, ANE_STATES,     // 每一档停了多久
    GPU_ENERGY, CPU_ENERGY,                                 // 一直往上加的数
    MEMORY_READ, MEMORY_WRITE, ANE_READ, ANE_WRITE,
    SWAPS,                                                  // SWAPS + n 是第 n 块屏的
} role;
enum { SCREENS = 6, STATES = 64, ROLES = SWAPS + SCREENS };
static const char *const screens[SCREENS] = { "DCP", "DCP0", "DCPEXT0", "DCPEXT1", "DCPEXT2", "DCPEXT3" };

typedef struct { role role; int states, asleep; double unit; int64_t *last; } channel;
typedef struct { int count; double mhz[STATES], top; } clocks;
struct probe_report {
    CFMutableDictionaryRef wanted;
    Subscription subscription;
    CFIndex count;
    channel *channels;
    clocks e, p, m, g;
    bool has_super;         // 这台电脑有超级核
    double time;
};

static bool starts(const char *s, const char *with) { return !strncmp(s, with, strlen(with)); }
static bool contains(const char *s, const char *part) { return strstr(s, part) != NULL; }
static bool ends(const char *s, const char *with) { size_t n = strlen(s), k = strlen(with); return n >= k && !strcmp(s + n - k, with); }
static void copy(CFStringRef s, char *out, CFIndex cap) { if (!s || !CFStringGetCString(s, out, cap, kCFStringEncodingUTF8)) out[0] = 0; }

/// 这个通道管什么。整组订阅很贵，不管什么的都不订
static role role_of(CFDictionaryRef c, probe_report_kind kind) {
    char group[32], name[96];
    copy(IOReportChannelGetGroup(c), group, sizeof group);
    copy(IOReportChannelGetChannelName(c), name, sizeof name);
    // 两块芯片拼的 Ultra，名字前面据说多一截 DIE_0_，所以不要求正好在开头。没有机器试过
    switch (kind) {
    case PROBE_CPU:
        return ends(name, "CPU Energy") ? CPU_ENERGY : !strcmp(group, "Energy Model") ? NONE
             : contains(name, "ECPU") ? E_STATES : contains(name, "PCPU") ? P_STATES : contains(name, "MCPU") ? M_STATES : contains(name, "ANE") ? ANE_STATES : NONE;
    case PROBE_GPU:
        return ends(name, "GPU Energy") ? GPU_ENERGY : contains(name, "GPUPH") ? G_STATES : NONE;
    case PROBE_MEMORY_SPEED:            // 名字正好是这两个的是全机合计，前面带部件的是那个部件自己的
        if (!strcmp(name, "DCS RD")) return MEMORY_READ;
        if (!strcmp(name, "DCS WR")) return MEMORY_WRITE;
        return !contains(name, "ANE") ? NONE : ends(name, "DCS RD") ? ANE_READ : ends(name, "DCS WR") ? ANE_WRITE : NONE;
    case PROBE_FRAMES:                  // 一块屏有十来个通道，加起来才是它的帧数
        for (int i = 0; i < SCREENS; i++) if (!strcmp(group, screens[i])) return SWAPS + i;
        return NONE;
    }
}

/// 每一种要的通道在哪类设备上、属于哪一组
typedef struct { probe_report_kind kind; __unsafe_unretained NSString *device, *group, *subgroup; } source;
static const source sources[] = {
    { PROBE_CPU, @"ApplePMGR", @"CPU Stats", @"CPU Complex Performance States" },
    { PROBE_CPU, @"ApplePMGR", @"SoC Stats", @"Cluster Power States" },
    { PROBE_CPU, @"ApplePMGR", @"Energy Model", nil },
    { PROBE_GPU, @"IOAccelerator", @"GPU Stats", @"GPU Performance States" },
    { PROBE_GPU, @"IOAccelerator", @"Energy Model", nil },
    { PROBE_MEMORY_SPEED, @"AppleMemCacheController", @"AMC Stats", @"Perf Counters" },
    { PROBE_FRAMES, @"RTBuddyIOReportingEndpoint", @"DCP", @"swap" },
    { PROBE_FRAMES, @"RTBuddyIOReportingEndpoint", @"DCP0", @"swap" },
    { PROBE_FRAMES, @"RTBuddyIOReportingEndpoint", @"DCPEXT0", @"swap" },
    { PROBE_FRAMES, @"RTBuddyIOReportingEndpoint", @"DCPEXT1", @"swap" },
    { PROBE_FRAMES, @"RTBuddyIOReportingEndpoint", @"DCPEXT2", @"swap" },
    { PROBE_FRAMES, @"RTBuddyIOReportingEndpoint", @"DCPEXT3", @"swap" },
};

/// IOReport 自己找一组，就要把整棵设备树走一遍：50 多毫秒，还多占 2 MB。
/// 通道其实写在各个设备的图例里，直接问那类设备，照 IOReport 的格式抄下来，不到 1 毫秒
static void copy_channels(NSMutableArray *list, source from) {
    io_iterator_t it = 0;
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(from.device.UTF8String), &it);
    for (io_service_t s; (s = IOIteratorNext(it)); IOObjectRelease(s)) @autoreleasepool {
        uint64_t id = 0;
        io_name_t class;
        IORegistryEntryGetRegistryEntryID(s, &id);
        IOObjectGetClass(s, class);
        for (NSDictionary *legend in (NSArray *)CFBridgingRelease(IORegistryEntryCreateCFProperty(s, CFSTR("IOReportLegend"), NULL, 0))) {
            if (![legend[@"IOReportGroupName"] isEqual:from.group] || (from.subgroup && ![legend[@"IOReportSubGroupName"] isEqual:from.subgroup])) continue;
            for (NSArray *channel in legend[@"IOReportChannels"]) {
                NSMutableDictionary *c = [legend mutableCopy];
                [c removeObjectForKey:@"IOReportChannels"];
                c[@"LegendChannel"] = channel;
                c[@"DriverID"] = @(id);
                c[@"DriverName"] = [NSString stringWithFormat:@"%s <id 0x%llx>", class, id];
                if (role_of((__bridge CFDictionaryRef)c, from.kind)) [list addObject:c];
            }
        }
    }
    if (it) IOObjectRelease(it);
}

/// 上面抄不到，多半是新系统换了格式，这时才让 IOReport 自己找
static void find_channels(NSMutableArray *list, source from) {
    NSDictionary *found = CFBridgingRelease(IOReportCopyChannelsInGroup((__bridge CFStringRef)from.group, (__bridge CFStringRef)from.subgroup, 0, 0, 0));
    for (id c in found[@"IOReportChannels"]) if (role_of((__bridge CFDictionaryRef)c, from.kind)) [list addObject:c];
}

static NSArray *channels_for(probe_report_kind kind) {
    NSMutableArray *list = [NSMutableArray new];
    for (size_t i = 0; i < sizeof sources / sizeof *sources; i++) {
        // CPU 功耗：macOS 27 起恒为 0，读它又要 1 毫秒，就不订了
        if (@available(macOS 27, *)) if (kind == PROBE_CPU && !sources[i].subgroup) continue;
        NSUInteger before = list.count;
        if (sources[i].kind == kind) copy_channels(list, sources[i]);
        if (sources[i].kind == kind && list.count == before && kind != PROBE_FRAMES) find_channels(list, sources[i]);
    }
    // 不是每块屏都有通道，一块也没有才算抄不到
    for (size_t i = 0; i < sizeof sources / sizeof *sources && kind == PROBE_FRAMES && !list.count; i++) if (sources[i].kind == kind) find_channels(list, sources[i]);
    return list;
}

/// 每一档是多少兆赫：每 8 个字节的前 4 个。M4 起 CPU 的改成千赫，看大小就分得出来。M6 的表据说挪到了 pmgr-child 上，没有机器试
static clocks clocks_of(CFStringRef key) {
    clocks out = { 0 };
    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleARMIODevice"), &it)) return out;
    io_object_t s;
    while ((s = IOIteratorNext(it))) {
        io_name_t name;
        CFTypeRef d = !out.count && !IORegistryEntryGetName(s, name) && starts(name, "pmgr") ? IORegistryEntryCreateCFProperty(s, key, NULL, 0) : NULL;
        if (d && CFGetTypeID(d) == CFDataGetTypeID()) {
            const uint8_t *bytes = CFDataGetBytePtr(d);
            for (CFIndex i = 0; i + 8 <= CFDataGetLength(d) && out.count < STATES; i += 8) {
                uint32_t v;
                memcpy(&v, bytes + i, 4);
                if (!v) continue;       // GPU 的第一档是 0，说的是关着
                double mhz = v >= 100000000 ? v / 1e6 : v / 1e3;
                out.mhz[out.count++] = mhz;
                out.top = fmax(out.top, mhz);
            }
        }
        if (d) CFRelease(d);
        IOObjectRelease(s);
    }
    IOObjectRelease(it);
    return out;
}

/// 哪张表是谁的。有超级核的芯片，5 号是超级核的，性能核（普通 M5 没有）的在 23 号：照公开的 macmon 源码里记的 M5 Max 写的，手上没有这种机器，没试过
#define E_TABLE CFSTR("voltage-states1-sram")
#define P_TABLE CFSTR("voltage-states5-sram")
#define M_TABLE CFSTR("voltage-states23-sram")
#define G_TABLE CFSTR("voltage-states9")

/// 这台电脑有哪几种核，按字母记
static void find_kinds(bool has[128]) {
    char kinds[64];
    for (int i = 0, n = probe_core_kinds(kinds, sizeof kinds); i < n; i++) has[kinds[i] & 127] = true;
}

void probe_read_top_clocks(probe_top_clocks *out) {
    bool has[128] = { false };
    find_kinds(has);
    double e = clocks_of(E_TABLE).top, p = clocks_of(P_TABLE).top, m = has['S'] && has['P'] ? clocks_of(M_TABLE).top : 0, g = clocks_of(G_TABLE).top;
    out->efficiency = has['E'] && e > 0 ? e : NAN;
    out->superb = has['S'] && p > 0 ? p : NAN;
    // 性能核不会比超级核还快，更快就是找错了表
    out->performance = !has['P'] ? NAN : has['S'] ? (m > 0 && m < p ? m : NAN) : p > 0 ? p : NAN;
    out->gpu = g > 0 ? g : NAN;
}

probe_report *probe_report_open(probe_report_kind kind) {
    probe_report *r = calloc(1, sizeof *r);
    if (kind == PROBE_CPU) {
        r->e = clocks_of(E_TABLE); r->p = clocks_of(P_TABLE); r->m = clocks_of(M_TABLE);
        bool has[128] = { false };
        find_kinds(has); r->has_super = has['S'];
    }
    if (kind == PROBE_GPU) r->g = clocks_of(G_TABLE);
    @autoreleasepool {
        NSArray *list = channels_for(kind);
        if (list.count) {
            r->wanted = (CFMutableDictionaryRef)CFBridgingRetain([@{ @"IOReportChannels": list, @"QueryOpts": @0 } mutableCopy]);
            CFMutableDictionaryRef subscribed = NULL;
            r->subscription = IOReportCreateSubscription(NULL, r->wanted, &subscribed, 0, NULL);
            if (subscribed) CFRelease(subscribed);
        }
    }
    CFDictionaryRef sample = r->subscription ? IOReportCreateSamples(r->subscription, r->wanted, NULL) : NULL;
    CFArrayRef got = sample ? CFDictionaryGetValue(sample, CFSTR("IOReportChannels")) : NULL;
    if (got && CFArrayGetCount(got) > 0) {
        // 以后每次采样的顺序都一样，名字只认这一次
        r->count = CFArrayGetCount(got);
        r->channels = calloc(r->count, sizeof *r->channels);
        for (CFIndex i = 0; i < r->count; i++) {
            CFDictionaryRef c = CFArrayGetValueAtIndex(got, i);
            channel *k = &r->channels[i];
            char text[32];
            k->role = role_of(c, kind);
            k->states = k->role <= ANE_STATES ? IOReportStateGetCount(c) : 1;
            if (k->states < 0 || k->states > STATES) k->states = 0;
            k->last = calloc(k->states + 1, sizeof *k->last);
            copy(IOReportChannelGetUnitLabel(c), text, sizeof text);
            k->unit = text[0] == 'n' ? 1e-9 : text[0] == 'u' ? 1e-6 : text[0] == 'm' ? 1e-3 : text[0] == 'K' ? 1024 : text[0] == 'M' ? 1048576 : 1;
            // 前面几档是没在跑：DOWN、IDLE、OFF、INACT
            for (; k->role <= ANE_STATES && k->asleep < k->states; k->asleep++) {
                copy(IOReportStateGetNameForIndex(c, k->asleep), text, sizeof text);
                if (strcmp(text, "DOWN") && strcmp(text, "IDLE") && strcmp(text, "OFF") && strcmp(text, "INACT")) break;
            }
        }
    }
    if (sample) CFRelease(sample);
    if (r->count) return r;
    probe_report_close(r);
    return NULL;
}

void probe_report_close(probe_report *r) {
    for (CFIndex i = 0; i < r->count; i++) free(r->channels[i].last);
    free(r->channels);
    if (r->subscription) CFRelease((CFTypeRef)r->subscription);
    if (r->wanted) CFRelease(r->wanted);
    free(r);
}

bool probe_report_read(probe_report *r, probe_report_values *out) {
    for (double *v = (double *)out; v < (double *)(out + 1); v++) *v = NAN;
    CFDictionaryRef sample = IOReportCreateSamples(r->subscription, r->wanted, NULL);
    if (!sample) return false;
    CFArrayRef list = CFDictionaryGetValue(sample, CFSTR("IOReportChannels"));
    if (!list || CFArrayGetCount(list) != r->count) { CFRelease(sample); return false; }
    double now = probe_awake_seconds(), elapsed = now - r->time;
    bool first = r->time == 0;
    r->time = now;
    // 每种通道：醒着多久、一共多久、醒着的时候每一档的兆赫乘以时间；一直往上加的那些就是总数
    double awake[ROLES] = { 0 }, whole[ROLES] = { 0 }, cycles[ROLES] = { 0 }, sum[ROLES] = { 0 };
    bool have[ROLES] = { false };
    for (CFIndex i = 0; i < r->count; i++) {
        channel *k = &r->channels[i];
        if (k->role == NONE) continue;
        CFDictionaryRef c = CFArrayGetValueAtIndex(list, i);
        have[k->role] = true;
        if (k->role > ANE_STATES) {
            int64_t v = IOReportSimpleGetIntegerValue(c, NULL);
            sum[k->role] += (v - k->last[0]) * k->unit;
            k->last[0] = v;
            continue;
        }
        // 性能核那张表是听来的：档数和通道对得上才用，对不上就当不知道
        const clocks *mhz = k->role == E_STATES ? &r->e : k->role == P_STATES ? &r->p : k->role == G_STATES ? &r->g
                          : k->role == M_STATES && r->m.count == k->states - k->asleep ? &r->m : NULL;
        for (int j = 0; j < k->states; j++) {
            int64_t v = IOReportStateGetResidency(c, j);
            double d = v - k->last[j];
            k->last[j] = v;
            whole[k->role] += d;
            if (j < k->asleep) continue;
            awake[k->role] += d;
            // GPU 的通道比频率表多几档，多出来的从来不用
            if (mhz && j - k->asleep < mhz->count) cycles[k->role] += d * mhz->mhz[j - k->asleep];
        }
    }
    CFRelease(sample);
    if (first || elapsed <= 0) return false;

    double mhz[ROLES], share[ROLES], rate[ROLES];
    for (int i = 0; i < ROLES; i++) {
        mhz[i] = awake[i] > 0 && cycles[i] > 0 ? cycles[i] / awake[i] : NAN;
        share[i] = have[i] && whole[i] > 0 ? 100 * awake[i] / whole[i] : NAN;
        rate[i] = have[i] ? sum[i] / elapsed : NAN;
    }
    // 有超级核的芯片，P 开头的是超级核，M 开头的才是性能核（普通 M5 没有这种，读出来是 NAN）
    bool super = r->has_super || have[M_STATES];
    out->efficiency_mhz = mhz[E_STATES];
    out->performance_mhz = mhz[super ? M_STATES : P_STATES];
    out->super_mhz = super ? mhz[P_STATES] : NAN;
    out->gpu_mhz = mhz[G_STATES];
    out->gpu_max_mhz = r->g.count ? r->g.top : NAN;
    out->gpu_busy = share[G_STATES];
    out->gpu_watts = rate[GPU_ENERGY];
    out->cpu_watts = rate[CPU_ENERGY];
    out->ane_use = share[ANE_STATES];
    out->memory_read = rate[MEMORY_READ];
    out->memory_write = rate[MEMORY_WRITE];
    out->ane_read = rate[ANE_READ];
    out->ane_write = rate[ANE_WRITE];
    for (int i = 0; i < SCREENS; i++) out->frames = fmax(out->frames, rate[SWAPS + i]);     // fmax 会跳过 NAN
    return true;
}
