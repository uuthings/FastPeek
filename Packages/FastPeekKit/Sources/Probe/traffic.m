#import "probe.h"
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <os/lock.h>

// NetworkStatistics 没有公开，活动监视器和 nettop 用的就是它
static struct {
    void *(*create)(CFAllocatorRef, dispatch_queue_t, void (^)(void *source, void *));
    void (*destroy)(void *);
    int (*add_tcp)(void *, int, int), (*add_udp)(void *, int, int);
    void (*on_counts)(void *, void (^)(CFDictionaryRef)), (*on_owner)(void *, void (^)(CFDictionaryRef)), (*on_removed)(void *, void (^)(void));
    void (*ask_owner)(void *source), (*query)(void *, void (^)(void));
} api;

static bool load(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *lib = dlopen("/System/Library/PrivateFrameworks/NetworkStatistics.framework/NetworkStatistics", RTLD_LAZY);
        if (!lib) return;
        api.create = dlsym(lib, "NStatManagerCreate");
        api.destroy = dlsym(lib, "NStatManagerDestroy");
        api.add_tcp = dlsym(lib, "NStatManagerAddAllTCPWithFilter");
        api.add_udp = dlsym(lib, "NStatManagerAddAllUDPWithFilter");
        api.on_counts = dlsym(lib, "NStatSourceSetCountsBlock");
        api.on_owner = dlsym(lib, "NStatSourceSetDescriptionBlock");
        api.on_removed = dlsym(lib, "NStatSourceSetRemovedBlock");
        api.ask_owner = dlsym(lib, "NStatSourceQueryDescription");
        api.query = dlsym(lib, "NStatManagerQueryAllSources");
    });
    return api.create && api.destroy && api.add_tcp && api.add_udp && api.on_counts && api.on_owner && api.on_removed && api.ask_owner && api.query;
}

// pid 0：还没问到是谁的。told：上次读的时候已经报过多少。old：订阅之前就在，总数还没给过；
// 系统给不及会漏掉一些（几百条里漏过一百条），晚到的那个总数是它一辈子的，也只能当起点
typedef struct { void *source; int32_t pid; double bytes, told; bool old; } connection;
typedef struct { probe_traffic_user *user; int count, room; } sums;
struct probe_traffic {
    void *manager;
    dispatch_queue_t queue;             // 回调都在这条队列上，下面几样只在它上面碰
    connection *open;
    int count, room;
    sums closed;                        // 断开的连接还没报的那一截
    bool started;
    double time;                        // 上次报到什么时候为止
};

static void add(sums *s, int32_t pid, double bytes) {
    for (int i = 0; i < s->count; i++) if (s->user[i].pid == pid) { s->user[i].bytes += bytes; return; }
    if (s->count == s->room) { s->room = s->room ? s->room * 2 : 32; s->user = reallocf(s->user, s->room * sizeof *s->user); }
    s->user[s->count++] = (probe_traffic_user){ pid, bytes };
}

static connection *seek(probe_traffic *t, void *source) {
    for (int i = 0; i < t->count; i++) if (t->open[i].source == source) return &t->open[i];
    return NULL;
}
static connection *find(probe_traffic *t, void *source) {
    connection *c = seek(t, source);
    if (c) return c;
    if (t->count == t->room) { t->room = t->room ? t->room * 2 : 256; t->open = reallocf(t->open, t->room * sizeof *t->open); }
    t->open[t->count] = (connection){ .source = source, .old = !t->started };
    return &t->open[t->count++];
}
static void counted(probe_traffic *t, void *source, NSDictionary *d) {
    connection *c = find(t, source);
    c->bytes = [d[@"rxBytes"] doubleValue] + [d[@"txBytes"] doubleValue];
    if (c->old) c->told = c->bytes;
    c->old = false;
}
static void removed(probe_traffic *t, void *source) {
    connection *c = seek(t, source);
    if (!c) return;
    if (c->pid) add(&t->closed, c->pid, c->bytes - c->told);
    *c = t->open[--t->count];
}

probe_traffic *probe_traffic_open(void) {
    if (!load()) return NULL;
    probe_traffic *t = calloc(1, sizeof *t);
    t->queue = dispatch_queue_create("probe.traffic", dispatch_queue_attr_make_with_autorelease_frequency(DISPATCH_QUEUE_SERIAL, DISPATCH_AUTORELEASE_FREQUENCY_WORK_ITEM));
    t->manager = api.create(kCFAllocatorDefault, t->queue, ^(void *source, void *unused) {
        find(t, source);
        // 两个字典里什么都有，但字节数只有这里是新的，是谁的只有问过以后才有，断开时系统会自己再报一遍
        api.on_counts(source, ^(CFDictionaryRef d) { counted(t, source, (__bridge NSDictionary *)d); });
        // 断开以后才答到的不算，不然已经没了的连接又被记回来，一直占着
        api.on_owner(source, ^(CFDictionaryRef d) { connection *c = seek(t, source); if (c) c->pid = [((__bridge NSDictionary *)d)[@"processID"] intValue]; });
        api.on_removed(source, ^{ removed(t, source); });
    });
    if (!t->manager) { t->queue = nil; free(t); return NULL; }
    // 不筛网卡，本机内部的连接也算：走本地代理时，这样才看得出是哪个软件在下载
    api.add_tcp(t->manager, 0, 0);
    api.add_udp(t->manager, 0, 0);
    return t;
}

void probe_traffic_close(probe_traffic *t) {
    // 关掉后系统还会把每条连接的“断开”逐个叫一遍，等它叫完才能放。destroy 只是停掉，打开时拿到的那份引用要自己放，不放每次漏 4.5 KB
    api.destroy(t->manager);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), t->queue, ^{
        CFRelease(t->manager);
        free(t->open);
        free(t->closed.user);
        t->queue = nil;
        free(t);
    });
}

int probe_traffic_read(probe_traffic *t, probe_traffic_user *out, int cap, double *seconds) {
    dispatch_sync(t->queue, ^{ for (int i = 0; i < t->count; i++) if (!t->open[i].pid) api.ask_owner(t->open[i].source); });
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    api.query(t->manager, ^{ dispatch_semaphore_signal(done); });
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2))) return -1;
    __block int n = -1;
    dispatch_sync(t->queue, ^{
        sums all = t->closed;
        t->closed = (sums){ 0 };
        for (int i = 0; i < t->count; i++) {
            connection *c = &t->open[i];
            if (!c->pid && t->started) continue;    // 新开的连接，等问到是谁的再算，不丢
            if (c->bytes > c->told) add(&all, c->pid, c->bytes - c->told);
            c->told = c->bytes;
        }
        // 第一次里是每条连接从建立起的总数，不是刚才这一会儿的
        if (t->started) { n = MIN(all.count, cap); if (n) memcpy(out, all.user, n * sizeof *out); }
        double now = probe_awake_seconds();
        *seconds = now - t->time;
        t->time = now;
        t->started = true;
        free(all.user);
    });
    return n;
}
