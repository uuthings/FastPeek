#include "probe.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <string.h>
#include <sys/sysctl.h>

static void text(const char *name, char *out, size_t cap) {
    if (sysctlbyname(name, out, &cap, NULL, 0)) out[0] = 0;
}

void probe_read_machine(probe_machine *out) {
    memset(out, 0, sizeof *out);
    text("hw.model", out->identifier, sizeof out->identifier);
    text("machdep.cpu.brand_string", out->chip, sizeof out->chip);
    uint64_t bytes = 0;
    size_t size = sizeof bytes;
    sysctlbyname("hw.memsize", &bytes, &size, NULL, 0);
    out->memory = bytes;

    char kinds[64];
    int n = probe_core_kinds(kinds, sizeof kinds);
    for (int i = 0; i < n; i++) *(kinds[i] == 'E' ? &out->efficiency_cores : kinds[i] == 'S' ? &out->super_cores : &out->performance_cores) += 1;

    // 设备树里写着带年份的全名，是一串以 0 结尾的字节
    io_registry_entry_t product = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product");
    CFTypeRef name = product ? IORegistryEntryCreateCFProperty(product, CFSTR("product-name"), NULL, 0) : NULL;
    if (name && CFGetTypeID(name) == CFDataGetTypeID()) {
        CFIndex length = CFDataGetLength(name);
        if (length > (CFIndex)sizeof out->name - 1) length = sizeof out->name - 1;
        CFDataGetBytes(name, CFRangeMake(0, length), (UInt8 *)out->name);
    }
    if (name) CFRelease(name);
    if (product) IOObjectRelease(product);

    io_service_t gpu = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"));
    CFTypeRef cores = gpu ? IORegistryEntrySearchCFProperty(gpu, kIOServicePlane, CFSTR("gpu-core-count"), NULL, kIORegistryIterateRecursively | kIORegistryIterateParents) : NULL;
    if (cores && CFGetTypeID(cores) == CFNumberGetTypeID()) CFNumberGetValue(cores, kCFNumberIntType, &out->gpu_cores);
    if (cores) CFRelease(cores);
    if (gpu) IOObjectRelease(gpu);
}

bool probe_read_serial(char *out, int cap) {
    out[0] = 0;
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"));
    if (!s) return false;
    CFTypeRef v = IORegistryEntryCreateCFProperty(s, CFSTR(kIOPlatformSerialNumberKey), NULL, 0);
    IOObjectRelease(s);
    bool ok = v && CFGetTypeID(v) == CFStringGetTypeID() && CFStringGetCString(v, out, cap, kCFStringEncodingUTF8);
    if (v) CFRelease(v);
    return ok;
}
