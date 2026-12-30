#include "probe.h"
#include <mach/mach.h>
#include <sys/sysctl.h>

bool probe_read_memory(probe_memory *out) {
    static _Atomic mach_port_t host;
    if (!host) host = mach_host_self();
    vm_statistics64_data_t v;
    mach_msg_type_number_t n = HOST_VM_INFO64_COUNT;
    if (host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&v, &n)) return false;
    double page = vm_kernel_page_size;
    // 能清掉的那部分也算在 internal 里，活动监视器把它归到缓存
    out->app = ((double)v.internal_page_count - v.purgeable_count) * page;
    out->wired = v.wire_count * page;
    out->compressed = v.compressor_page_count * page;
    out->cache = ((double)v.external_page_count + v.purgeable_count) * page;

    struct xsw_usage swap;
    size_t size = sizeof swap;
    out->swap = sysctlbyname("vm.swapusage", &swap, &size, NULL, 0) ? __builtin_nan("") : swap.xsu_used;
    int level = -1;
    size = sizeof level;
    out->pressure = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, NULL, 0) ? -1 : level;
    return true;
}
