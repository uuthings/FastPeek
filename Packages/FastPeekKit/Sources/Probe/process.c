#include "probe.h"
#include <errno.h>
#include <fcntl.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <poll.h>
#include <pthread/spawn.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

static probe_process entry(const struct kinfo_proc *k) {
    const struct extern_proc *p = &k->kp_proc;
    probe_process out = { p->p_pid, k->kp_eproc.e_ppid, k->kp_eproc.e_ucred.cr_uid, p->p_starttime.tv_sec + p->p_starttime.tv_usec / 1e6, "" };
    strlcpy(out.name, p->p_comm, sizeof out.name);
    return out;
}

int probe_list_processes(probe_process *out, int cap) {
    int name[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 }, n = 0;
    size_t size = 0;
    if (sysctl(name, 3, NULL, &size, NULL, 0)) return -1;
    size += 32 * sizeof(struct kinfo_proc);                 // 问完大小到真的读之间，可能又多几个
    struct kinfo_proc *list = malloc(size);
    if (!list || sysctl(name, 3, list, &size, NULL, 0)) { free(list); return -1; }
    for (; n < (int)(size / sizeof *list) && n < cap; n++) out[n] = entry(&list[n]);
    free(list);
    return n;
}

bool probe_find_process(int32_t pid, probe_process *out) {
    int name[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, pid };
    struct kinfo_proc p;
    size_t size = sizeof p;
    if (sysctl(name, 4, &p, &size, NULL, 0) || size < sizeof p) return false;
    *out = entry(&p);
    return true;
}

bool probe_process_path(int32_t pid, char *out, int cap) {
    if (proc_pidpath(pid, out, cap) > 0) return true;
    out[0] = 0;
    return false;
}

// 没有公开，在 libSystem 里。活动监视器和隐私弹窗都靠它认“这是谁的”
extern pid_t responsibility_get_pid_responsible_for_pid(pid_t);
int32_t probe_process_owner(int32_t pid) { return responsibility_get_pid_responsible_for_pid(pid); }

bool probe_read_process(int32_t pid, probe_process_usage *out) {
    static _Atomic double tick;                             // 苹果芯片上一格不是一纳秒，不换算会差四十多倍
    if (!tick) { mach_timebase_info_data_t t; mach_timebase_info(&t); tick = (double)t.numer / t.denom / 1e9; }
    struct rusage_info_v6 r;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&r)) return false;
    *out = (probe_process_usage){ (r.ri_user_time + r.ri_system_time) * tick, (r.ri_child_user_time + r.ri_child_system_time) * tick, r.ri_phys_footprint, r.ri_diskio_bytesread, r.ri_diskio_byteswritten, r.ri_energy_nj / 1e9 };
    return true;
}

bool probe_read_process_more(int32_t pid, probe_process_more *out) {
    struct proc_taskinfo t;
    struct rusage_info_v6 r;
    if (proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &t, sizeof t) < (int)sizeof t || proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&r)) return false;
    *out = (probe_process_more){ t.pti_threadnum, r.ri_lifetime_max_phys_footprint };
    return true;
}

// MARK: ps、top、system_profiler。有的数系统只给它们看，所以要启动它们

/// 启动一个系统工具，收下它打印的字，最多等 timeout 秒。用完要 free
/// 不排省电档：电脑压满时 ps 会从 46 毫秒拖到 1.1 秒以上，最慢 2 秒（2026-12-23，M2 Max），那正是人开着面板看谁在占的时候
static char *run(char *const arguments[], double timeout) {
    int ends[2];
    if (pipe(ends)) return NULL;
    posix_spawn_file_actions_t files;
    posix_spawnattr_t options;
    posix_spawn_file_actions_init(&files);
    posix_spawnattr_init(&options);
    posix_spawn_file_actions_addopen(&files, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_adddup2(&files, ends[1], STDOUT_FILENO);
    posix_spawn_file_actions_addopen(&files, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    posix_spawnattr_setflags(&options, POSIX_SPAWN_CLOEXEC_DEFAULT);        // 自己开着的文件一个也不传给它
    char *const environment[] = { "LC_ALL=C", NULL };      // 不传自己的：有的地区小数点写成逗号，就认错了
    pid_t pid = 0;
    int failed = posix_spawn(&pid, arguments[0], &files, &options, arguments, environment);
    posix_spawn_file_actions_destroy(&files);
    posix_spawnattr_destroy(&options);
    close(ends[1]);
    if (failed) { close(ends[0]); return NULL; }

    size_t size = 0, room = 65536;
    char *text = malloc(room);
    double until = probe_awake_seconds() + timeout;
    bool finished = false;
    while (text) {
        double left = until - probe_awake_seconds();
        struct pollfd wait = { .fd = ends[0], .events = POLLIN };
        int ready = left > 0 ? poll(&wait, 1, (int)(left * 1000) + 1) : 0;
        if (ready < 0 && errno == EINTR) continue;
        if (ready <= 0) break;
        if (size + 4096 > room) { room *= 2; text = reallocf(text, room); if (!text) break; }
        ssize_t got = read(ends[0], text + size, room - size - 1);
        if (got <= 0) { finished = got == 0; break; }
        size += got;
    }
    close(ends[0]);
    if (!finished) kill(pid, SIGKILL);
    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
    if (!finished || !text) { free(text); return NULL; }
    text[size] = 0;
    return text;
}

/// [[天-]时:]分:秒.百分秒
int probe_parse_ps(const char *text, probe_process_value *out, int cap) {
    int n = 0;
    for (const char *line = text; line && *line && n < cap; line = strchr(line, '\n'), line += line != NULL) {
        char *p;
        long pid = strtol(line, &p, 10);
        if (p == line) continue;
        double seconds = 0, part = strtod(p, &p);
        for (; *p == ':' || *p == '-'; part = strtod(p + 1, &p)) seconds = (seconds + part) * (*p == '-' ? 24 : 60);
        out[n++] = (probe_process_value){ (int32_t)pid, seconds + part };
    }
    return n;
}

/// 前面一段是总览，到“PID MEM #TH”那一行以后才是进程。内存后面带 B、K、M、G，变了的还跟着加减号；线程写成 12/3 的，正在跑的是后一个数
int probe_parse_top(const char *text, probe_top_value *out, int cap) {
    const char *line = strstr(text, "\nPID");
    int n = 0;
    if (line) line = strchr(line + 1, '\n');
    for (; line && n < cap; line = strchr(line + 1, '\n')) {
        char *p, *end;
        long pid = strtol(line + 1, &p, 10);
        double size = strtod(p, &end);
        if (p == line + 1 || end == p) continue;
        size *= *end == 'G' ? 1073741824.0 : *end == 'M' ? 1048576.0 : *end == 'K' ? 1024.0 : 1;
        end += strcspn(end, " \n");
        out[n++] = (probe_top_value){ (int32_t)pid, *end == ' ' ? (int32_t)strtol(end, NULL, 10) : 0, size };
    }
    return n;
}

/// "sppower_battery_health_maximum_capacity" : "84%"
double probe_parse_battery_health(const char *text) {
    const char *at = strstr(text, "maximum_capacity\"");
    double v = 0;
    return at && sscanf(at, "maximum_capacity\" : \"%lf%%", &v) == 1 && v > 0 ? v : __builtin_nan("");
}

int probe_run_ps(probe_process_value *out, int cap) {
    char *text = run((char *const[]){ "/bin/ps", "-Axo", "pid=,time=", NULL }, 3);
    int n = text ? probe_parse_ps(text, out, cap) : -1;
    free(text);
    return n;
}

int probe_run_top(probe_top_value *out, int cap) {
    char *text = run((char *const[]){ "/usr/bin/top", "-l", "1", "-stats", "pid,mem,th", NULL }, 15);
    int n = text ? probe_parse_top(text, out, cap) : -1;
    free(text);
    return n;
}

double probe_run_battery_health(void) {
    char *text = run((char *const[]){ "/usr/sbin/system_profiler", "SPPowerDataType", "-json", NULL }, 10);
    double v = text ? probe_parse_battery_health(text) : __builtin_nan("");
    free(text);
    return v;
}
