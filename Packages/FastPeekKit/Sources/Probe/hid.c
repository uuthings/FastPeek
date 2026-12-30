#include "probe.h"
#include <IOKit/hidsystem/IOHIDEventSystemClient.h>
#include <IOKit/hidsystem/IOHIDServiceClient.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

// 前两个的头文件公开了，下面几个没有，但都是 IOKit 导出的函数
typedef const struct __IOHIDEvent *event;
extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef, CFDictionaryRef);
extern event IOHIDServiceClientCopyEvent(IOHIDServiceClientRef, int64_t type, int32_t options, int64_t time);
extern double IOHIDEventGetFloatValue(event, int32_t field);
enum { TEMPERATURE = 15 };

typedef struct { IOHIDServiceClientRef service; char name[48]; } hid_sensor;
struct probe_hid { IOHIDEventSystemClientRef client; CFArrayRef services; int count; hid_sensor *sensor; };

probe_hid *probe_hid_open(void) {
    probe_hid *h = calloc(1, sizeof *h);
    // 厂商自己定的第 0xff00 页第 5 项，就是温度
    int page = 0xff00, usage = 5;
    CFNumberRef values[] = { CFNumberCreate(NULL, kCFNumberIntType, &page), CFNumberCreate(NULL, kCFNumberIntType, &usage) };
    CFDictionaryRef want = CFDictionaryCreate(NULL, (const void *[]){ CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") }, (const void **)values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    h->client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (h->client) {
        IOHIDEventSystemClientSetMatching(h->client, want);
        h->services = IOHIDEventSystemClientCopyServices(h->client);
    }
    CFRelease(want);
    CFRelease(values[0]);
    CFRelease(values[1]);
    CFIndex n = h->services ? CFArrayGetCount(h->services) : 0;
    h->sensor = calloc(n + 1, sizeof *h->sensor);
    for (CFIndex i = 0; i < n; i++) {
        IOHIDServiceClientRef s = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(h->services, i);
        CFTypeRef name = IOHIDServiceClientCopyProperty(s, CFSTR("Product"));
        hid_sensor *out = &h->sensor[h->count];
        if (name && CFGetTypeID(name) == CFStringGetTypeID() && CFStringGetCString(name, out->name, sizeof out->name, kCFStringEncodingUTF8)) { out->service = s; h->count++; }
        if (name) CFRelease(name);
    }
    if (h->count) return h;
    probe_hid_close(h);
    return NULL;
}

void probe_hid_close(probe_hid *h) {
    if (h->services) CFRelease(h->services);
    if (h->client) CFRelease(h->client);
    free(h->sensor);
    free(h);
}

int probe_hid_read(probe_hid *h, probe_hid_sensor *out, int cap) {
    int n = 0;
    for (; n < h->count && n < cap; n++) {
        event e = IOHIDServiceClientCopyEvent(h->sensor[n].service, TEMPERATURE, 0, 0);
        memcpy(out[n].name, h->sensor[n].name, sizeof out[n].name);
        out[n].value = e ? IOHIDEventGetFloatValue(e, TEMPERATURE << 16) : NAN;
        if (e) CFRelease(e);
    }
    return n;
}
