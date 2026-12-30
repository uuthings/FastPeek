#import <Metal/Metal.h>
#include <arm_neon.h>
#include <pthread.h>
#include <stdatomic.h>
#include <sys/sysctl.h>
#include "stress.h"

#define MOST 64
static atomic_bool quit;
static int running, threads;
static pthread_t pool[MOST];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
/// 每条线程算完了几轮，前 fast 条是性能核、超级核上的。各占一条缓存行（128 字节），挨着放的话，几个核会来回抢同一行
static struct { _Alignas(128) atomic_ullong rounds; } done[MOST];
static int fast;
static atomic_ullong drawn;

/// 每一拍都塞满浮点单元：八组数各乘各加，互不等待。系数选得让数一直在中间，不会变成无穷或 0
static void *burn(void *arg) {
    atomic_ullong *rounds = arg; uint64_t n = 0;
    float32x4_t v[8]; const float32x4_t k = vdupq_n_f32(0.9999f), b = vdupq_n_f32(0.0001f);
    for (int i = 0; i < 8; i++) v[i] = vdupq_n_f32(1.0f + 0.1f * (float)i);
    while (!atomic_load_explicit(&quit, memory_order_relaxed)) {
        float32x4_t a0 = v[0], a1 = v[1], a2 = v[2], a3 = v[3], a4 = v[4], a5 = v[5], a6 = v[6], a7 = v[7];
        for (int i = 0; i < 100000; i++) {
            a0 = vfmaq_f32(b, a0, k); a1 = vfmaq_f32(b, a1, k); a2 = vfmaq_f32(b, a2, k); a3 = vfmaq_f32(b, a3, k);
            a4 = vfmaq_f32(b, a4, k); a5 = vfmaq_f32(b, a5, k); a6 = vfmaq_f32(b, a6, k); a7 = vfmaq_f32(b, a7, k);
        }
        v[0] = a0; v[1] = a1; v[2] = a2; v[3] = a3; v[4] = a4; v[5] = a5; v[6] = a6; v[7] = a7;
        // 一轮约 0.1 毫秒，只有自己写这一格，写一下不耽误算
        atomic_store_explicit(rounds, ++n, memory_order_relaxed);
    }
    // 结果要有人用，不然编译器会把上面整段省掉
    float32x4_t s = vdupq_n_f32(0); for (int i = 0; i < 8; i++) s = vaddq_f32(s, v[i]);
    return (void *)(uintptr_t)(vaddvq_f32(s) > 1e9f);
}
/// 能效核有几个，或者别的一共有几个。系统把核按快慢分档，从 0 起。不能认档号：有的芯片没有能效核，两档是超级核和性能核，都算快的
static int cores(bool slow) {
    int all = 0;
    for (int i = 0; i < 8; i++) {
        char key[40], name[32] = ""; int n = 0; size_t len = sizeof n, room = sizeof name - 1;
        snprintf(key, sizeof key, "hw.perflevel%d.logicalcpu", i); if (sysctlbyname(key, &n, &len, NULL, 0)) break;
        snprintf(key, sizeof key, "hw.perflevel%d.name", i); sysctlbyname(key, name, &room, NULL, 0);
        if (!strcmp(name, "Efficiency") == slow) all += n;
    }
    return all;
}
static void spawn(int n, qos_class_t qos) {
    pthread_attr_t a; pthread_attr_init(&a); pthread_attr_set_qos_class_np(&a, qos, 0); pthread_attr_setstacksize(&a, 128 * 1024);
    for (int i = 0; i < n && threads < MOST; i++) if (!pthread_create(&pool[threads], &a, burn, &done[threads].rounds)) threads++;
    pthread_attr_destroy(&a);
}

static NSString *const source = @"#include <metal_stdlib>\nusing namespace metal;\n"
    "kernel void burn(device float4 *out [[buffer(0)]], uint id [[thread_position_in_grid]]) {\n"
    "  float4 a = float4(id & 255) * 0.01 + 1, b = a * 0.7, c = a * 0.3, d = a * 0.9;\n"
    "  for (int i = 0; i < 1024; i++) { a = fma(a, 0.999f, b * 0.0005f); b = fma(b, 0.999f, c * 0.0005f); c = fma(c, 0.999f, d * 0.0005f); d = fma(d, 0.999f, a * 0.0005f); }\n"
    "  out[id & 1023] = a + b + c + d;\n}\n";

/// 一份几毫秒的小活，手上一直排着两份：一份在算、一份等着，GPU 就不会闲下来
@interface StressGPU : NSObject
@end
@implementation StressGPU {
    id<MTLCommandQueue> queue; id<MTLComputePipelineState> pipe; id<MTLBuffer> buffer; dispatch_group_t group; NSUInteger size; NSLock *guard;
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice(); id<MTLLibrary> lib = [dev newLibraryWithSource:source options:nil error:nil]; id<MTLFunction> f = [lib newFunctionWithName:@"burn"];
    if (!f) return nil;
    pipe = [dev newComputePipelineStateWithFunction:f error:nil]; queue = [dev newCommandQueueWithMaxCommandBufferCount:4]; buffer = [dev newBufferWithLength:1024 * 16 options:MTLResourceStorageModePrivate];
    if (!pipe || !queue || !buffer) return nil;
    group = dispatch_group_create(); guard = [NSLock new]; size = 1 << 16; return self;
}
- (void)push {
    if (atomic_load(&quit)) return;
    id<MTLCommandBuffer> cb = [queue commandBuffer]; id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder]; if (!e) return;
    [guard lock]; NSUInteger n = size; [guard unlock];
    [e setComputePipelineState:pipe]; [e setBuffer:buffer offset:0 atIndex:0]; [e dispatchThreads:MTLSizeMake(n, 1, 1) threadsPerThreadgroup:MTLSizeMake(pipe.maxTotalThreadsPerThreadgroup, 1, 1)]; [e endEncoding];
    dispatch_group_enter(group);
    [cb addCompletedHandler:^(id<MTLCommandBuffer> it) {
        if (it.status == MTLCommandBufferStatusCompleted) atomic_fetch_add_explicit(&drawn, n, memory_order_relaxed);
        // 每份凑到 6 毫秒左右：太长画面会卡，太短来回交接的空当多，压不满
        double ms = (it.GPUEndTime - it.GPUStartTime) * 1000;
        if (ms > 0) { [self->guard lock]; double want = (double)self->size * 6 / ms; self->size = (NSUInteger)fmin(fmax(want, 1 << 14), 1 << 24); [self->guard unlock]; }
        [self push]; dispatch_group_leave(self->group);
    }];
    [cb commit];
}
- (void)wait { dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)); }
@end

static StressGPU *gpu;

static void halt(void) {
    atomic_store(&quit, true);
    for (int i = 0; i < threads; i++) pthread_join(pool[i], NULL);
    threads = 0; [gpu wait]; gpu = nil; running = 0;
}
bool stress_start(int parts) {
    pthread_mutex_lock(&lock); halt(); atomic_store(&quit, false);
    for (int i = 0; i < MOST; i++) atomic_store(&done[i].rounds, 0); atomic_store(&drawn, 0);
    bool ok = true;
    if (parts & STRESS_PERFORMANCE) spawn(cores(false), QOS_CLASS_USER_INTERACTIVE);
    fast = threads;
    if (parts & STRESS_EFFICIENCY) spawn(cores(true), QOS_CLASS_BACKGROUND);
    if (parts & STRESS_GPU) { gpu = [StressGPU new]; if (gpu) { [gpu push]; [gpu push]; } else { ok = false; parts &= ~STRESS_GPU; } }
    running = parts; pthread_mutex_unlock(&lock); return ok;
}
void stress_stop(void) { pthread_mutex_lock(&lock); halt(); pthread_mutex_unlock(&lock); }
void stress_done(uint64_t *out) {
    pthread_mutex_lock(&lock); out[0] = out[1] = 0; out[2] = atomic_load(&drawn);
    for (int i = 0; i < MOST; i++) out[i < fast ? 0 : 1] += atomic_load_explicit(&done[i].rounds, memory_order_relaxed);
    pthread_mutex_unlock(&lock);
}
int stress_running(void) { pthread_mutex_lock(&lock); int r = running; pthread_mutex_unlock(&lock); return r; }
