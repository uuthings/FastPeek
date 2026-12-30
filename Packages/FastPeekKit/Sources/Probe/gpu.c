#include "probe.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <math.h>
#include <stdio.h>

static io_service_t accelerator(void) {
    static _Atomic io_service_t gpu;    // 苹果芯片只有一块，不会插拔
    if (!gpu) gpu = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"));
    return gpu;
}
static double number(CFTypeRef dictionary, CFStringRef key) {
    double v = NAN;
    if (!dictionary || CFGetTypeID(dictionary) != CFDictionaryGetTypeID()) return v;
    CFTypeRef n = CFDictionaryGetValue(dictionary, key);
    if (n && CFGetTypeID(n) == CFNumberGetTypeID()) CFNumberGetValue(n, kCFNumberDoubleType, &v);
    return v;
}

bool probe_read_gpu(probe_gpu *out) {
    io_service_t gpu = accelerator();
    CFTypeRef s = gpu ? IORegistryEntryCreateCFProperty(gpu, CFSTR("PerformanceStatistics"), NULL, 0) : NULL;
    if (!s) return false;
    *out = (probe_gpu){ number(s, CFSTR("Device Utilization %")), number(s, CFSTR("Renderer Utilization %")),
                        number(s, CFSTR("Tiler Utilization %")), number(s, CFSTR("In use system memory")) };
    CFRelease(s);
    return true;
}

int probe_read_gpu_clients(probe_gpu_client *out, int cap) {
    io_service_t gpu = accelerator();
    io_iterator_t it;
    if (!gpu || IORegistryEntryGetChildIterator(gpu, kIOServicePlane, &it)) return -1;
    int n = 0;
    io_object_t client;
    while ((client = IOIteratorNext(it))) {
        // 用过 GPU 的客户才有 AppUsage，先问它，省得每个都去问是谁
        CFTypeRef usage = n < cap ? IORegistryEntryCreateCFProperty(client, CFSTR("AppUsage"), NULL, 0) : NULL;
        if (usage && CFGetTypeID(usage) == CFArrayGetTypeID() && CFArrayGetCount(usage) > 0) {
            double ns = 0;
            for (CFIndex i = 0; i < CFArrayGetCount(usage); i++) ns += fmax(0, number(CFArrayGetValueAtIndex(usage, i), CFSTR("accumulatedGPUTime")));
            CFTypeRef who = IORegistryEntryCreateCFProperty(client, CFSTR("IOUserClientCreator"), NULL, 0);     // pid 123, 名字
            char text[64] = "";
            int pid = -1;
            if (who && CFGetTypeID(who) == CFStringGetTypeID()) CFStringGetCString(who, text, sizeof text, kCFStringEncodingUTF8);
            uint64_t id = 0;
            if (sscanf(text, "pid %d", &pid) == 1 && !IORegistryEntryGetRegistryEntryID(client, &id)) out[n++] = (probe_gpu_client){ id, pid, ns / 1e9 };
            if (who) CFRelease(who);
        }
        if (usage) CFRelease(usage);
        IOObjectRelease(client);
    }
    IOObjectRelease(it);
    return n;
}
