#include "probe.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <dispatch/dispatch.h>
#include <mach/mach.h>
#include <notify.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <sys/time.h>

int probe_read_cores(probe_core_ticks *out, int cap) {
    static _Atomic mach_port_t host;    // 每次 mach_host_self 都多占一个引用，只取一次
    if (!host) host = mach_host_self();
    natural_t n = 0;
    processor_info_array_t info;
    mach_msg_type_number_t count;
    if (host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &n, &info, &count)) return -1;
    int k = 0;
    for (; k < (int)n && k < cap; k++) {
        const uint32_t *t = (const uint32_t *)info + k * CPU_STATE_MAX;
        out[k] = (probe_core_ticks){ t[CPU_STATE_USER] + t[CPU_STATE_NICE], t[CPU_STATE_SYSTEM], t[CPU_STATE_IDLE] };
    }
    vm_deallocate(mach_task_self(), (vm_address_t)info, count * sizeof *info);
    return k;
}

/// 有 M 的芯片（M5 Pro、M5 Max）上，P 是超级核，M 才是性能核。没有 M 的看系统怎么叫：普通 M5 设备树里也写 P，系统叫 Super，跟着系统
void probe_name_kinds(char *kinds, int n, bool is_super) {
    for (int i = 0; i < n; i++) is_super |= kinds[i] == 'M';
    for (int i = 0; is_super && i < n; i++) kinds[i] = kinds[i] == 'P' ? 'S' : kinds[i] == 'M' ? 'P' : kinds[i];
}

/// 设备树里每个核写着自己是第几号、属于哪种簇
int probe_core_kinds(char *out, int cap) {
    io_registry_entry_t cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus");
    io_iterator_t it = 0;
    if (!cpus || IORegistryEntryGetChildIterator(cpus, kIODeviceTreePlane, &it)) { if (cpus) IOObjectRelease(cpus); return -1; }
    int n = 0;
    io_registry_entry_t core;
    while ((core = IOIteratorNext(it))) {
        CFTypeRef type = IORegistryEntryCreateCFProperty(core, CFSTR("cluster-type"), NULL, 0);
        CFTypeRef where = IORegistryEntryCreateCFProperty(core, CFSTR("logical-cpu-id"), NULL, 0);
        int i = n;
        if (where && CFGetTypeID(where) == CFNumberGetTypeID()) CFNumberGetValue(where, kCFNumberIntType, &i);
        if (type && CFGetTypeID(type) == CFDataGetTypeID() && CFDataGetLength(type) > 0 && i >= 0 && i < cap) {
            out[i] = CFDataGetBytePtr(type)[0];
            n++;
        }
        if (type) CFRelease(type);
        if (where) CFRelease(where);
        IOObjectRelease(core);
    }
    IOObjectRelease(it);
    IOObjectRelease(cpus);
    char name[32] = "";
    size_t size = sizeof name - 1;
    sysctlbyname("hw.perflevel0.name", name, &size, NULL, 0);
    probe_name_kinds(out, n, !strcmp(name, "Super"));
    return n;
}

bool probe_read_load(double out[3]) { return getloadavg(out, 3) == 3; }

double probe_boot_time(void) {
    struct timeval t;
    size_t size = sizeof t;
    int name[2] = { CTL_KERN, KERN_BOOTTIME };
    return sysctl(name, 2, &t, &size, NULL, 0) ? __builtin_nan("") : t.tv_sec + t.tv_usec / 1e6;
}

int probe_thermal_level(void) {
    static int token = NOTIFY_TOKEN_INVALID;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ notify_register_check("com.apple.system.thermalpressurelevel", &token); });
    uint64_t level = 0;
    return notify_is_valid_token(token) && notify_get_state(token, &level) == NOTIFY_STATUS_OK ? (int)level : -1;
}
