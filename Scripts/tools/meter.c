// 从外面量几个程序的内存和 CPU，可以把别的软件一起放进来比。
// 用法：meter 秒数 名称=进程号 …
// 内存和活动监视器的“内存”是同一个口径。CPU 百分比会随核心频率变：机器闲的时候频率低，同样的活显得占用高。
// 不同时间量的结果要比，看“每秒指令”，它不受频率影响。
#include <libproc.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

typedef struct { double cpu, mb, peak, wake, instr, cycles; } sample;

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }

static int take(int pid, sample *o) {
    static mach_timebase_info_data_t tb;
    if (!tb.denom) mach_timebase_info(&tb);
    struct rusage_info_v4 r;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&r)) return -1;
    double k = (double)tb.numer / tb.denom / 1e9;
    o->cpu = (r.ri_user_time + r.ri_system_time + r.ri_child_user_time + r.ri_child_system_time) * k;
    o->mb = r.ri_phys_footprint / 1048576.0;
    o->peak = r.ri_lifetime_max_phys_footprint / 1048576.0;
    o->wake = r.ri_pkg_idle_wkups + r.ri_interrupt_wkups;
    o->instr = r.ri_instructions;
    o->cycles = r.ri_cycles;
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 3) { puts("用法：meter 秒数 名称=进程号 …"); return 1; }
    int seconds = atoi(argv[1]), n = argc - 2;
    if (n > 16) n = 16;
    sample a[16], b;
    double t = now();
    for (int i = 0; i < n; i++) {
        char *e = strchr(argv[i + 2], '=');
        if (!e || take(atoi(e + 1), &a[i])) { printf("%s：写法不对，或者没有这个进程\n", argv[i + 2]); return 1; }
    }
    sleep(seconds);
    double d = now() - t;
    for (int i = 0; i < n; i++) {
        char *s = argv[i + 2], *e = strchr(s, '=');
        if (take(atoi(e + 1), &b)) { printf("  %.*s：进程已退出\n", (int)(e - s), s); continue; }
        double cpu = b.cpu - a[i].cpu;
        printf("  %-14.*s 内存 %5.1f MB（峰值 %5.1f）  CPU %5.2f%%  每秒指令 %6.1f 百万  平均频率 %.2f GHz  唤醒 %5.1f 次/秒\n",
               (int)(e - s), s, b.mb, b.peak, cpu / d * 100, (b.instr - a[i].instr) / d / 1e6, cpu > 0 ? (b.cycles - a[i].cycles) / cpu / 1e9 : 0, (b.wake - a[i].wake) / d);
    }
    return 0;
}
