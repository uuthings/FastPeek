#import "probe.h"
#import <Foundation/Foundation.h>
#import <IOKit/IOBSD.h>
#import <IOKit/IOCFPlugIn.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/storage/IOBlockStorageDriver.h>
#import <IOKit/storage/IOStorageDeviceCharacteristics.h>
#import <IOKit/storage/IOStorageProtocolCharacteristics.h>
#include <sys/attr.h>
#include <sys/mount.h>
#include <sys/param.h>

static id property(io_registry_entry_t e, NSString *key) {
    return CFBridgingRelease(IORegistryEntryCreateCFProperty(e, (__bridge CFStringRef)key, NULL, 0));
}
/// 自己没有就往上找
static id above(io_registry_entry_t e, NSString *key) {
    return CFBridgingRelease(IORegistryEntrySearchCFProperty(e, kIOServicePlane, (__bridge CFStringRef)key, NULL, kIORegistryIterateRecursively | kIORegistryIterateParents));
}
static io_service_t drive_of(uint64_t drive) { return drive ? IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(drive)) : 0; }
static void copy(NSString *s, char *out, size_t cap) { if (![s getCString:out maxLength:cap encoding:NSUTF8StringEncoding]) out[0] = 0; }

/// 从一个卷往上找它的盘。系统卷和外接盘都是先有盘，再切出卷；磁盘映像也有一个假的盘
static io_service_t drive_under(const char *device) {
    const char *bsd = strrchr(device, '/');
    io_service_t media = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, bsd ? bsd + 1 : device));
    io_iterator_t it = 0;
    if (!media || IORegistryEntryCreateIterator(media, kIOServicePlane, kIORegistryIterateRecursively | kIORegistryIterateParents, &it)) { if (media) IOObjectRelease(media); return 0; }
    io_service_t e, found = 0;
    while (!found && (e = IOIteratorNext(it))) { if (IOObjectConformsTo(e, kIOBlockStorageDriverClass)) found = e; else IOObjectRelease(e); }
    IOObjectRelease(it);
    IOObjectRelease(media);
    return found;
}
static void volume_name(const char *path, char *out, size_t cap) {
    struct attrlist want = { .bitmapcount = ATTR_BIT_MAP_COUNT, .volattr = ATTR_VOL_INFO | ATTR_VOL_NAME };
    struct { uint32_t length; attrreference_t name; char text[256 * 3]; } __attribute__((packed)) got;
    if (getattrlist(path, &want, &got, sizeof got, 0)) { const char *last = strrchr(path, '/'); strlcpy(out, last ? last + 1 : path, cap); return; }
    strlcpy(out, (const char *)&got.name + got.name.attr_dataoffset, cap);
}

int probe_read_volumes(probe_volume *out, int cap) {
    struct statfs list[64];
    int count = getfsstat(list, sizeof list, MNT_NOWAIT), n = 0;        // NOWAIT：只要内核手里现成的，不去问盘，坏了的、断了的会一直卡住
    if (count < 0) return -1;
    for (int i = 0; i < count && n < cap; i++) @autoreleasepool {
        const struct statfs *f = &list[i];
        bool root = !strcmp(f->f_mntonname, "/");
        if (!(f->f_flags & MNT_LOCAL) || f->f_flags & MNT_DONTBROWSE || strncmp(f->f_mntfromname, "/dev/", 5)) continue;
        io_service_t drive = drive_under(f->f_mntfromname);
        NSDictionary *protocol = drive ? above(drive, @kIOPropertyProtocolCharacteristicsKey) : nil, *device = drive ? above(drive, @kIOPropertyDeviceCharacteristicsKey) : nil;
        NSString *link = protocol[@kIOPropertyPhysicalInterconnectTypeKey], *model = device[@kIOPropertyProductNameKey];
        if (!root && [link isEqual:@kIOPropertyPhysicalInterconnectTypeVirtual]) { IOObjectRelease(drive); continue; }

        probe_volume *v = &out[n++];
        memset(v, 0, sizeof *v);
        strlcpy(v->path, f->f_mntonname, sizeof v->path);
        NSString *type = @(f->f_fstypename), *known = @{ @"apfs": @"APFS", @"hfs": @"HFS+", @"exfat": @"ExFAT", @"msdos": @"FAT", @"ntfs": @"NTFS" }[type];
        copy(known ?: type, v->file_system, sizeof v->file_system);
        copy([model stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet], v->model, sizeof v->model);
        copy(link, v->link, sizeof v->link);
        v->total = (double)f->f_blocks * f->f_bsize;
        v->internal = root || [protocol[@kIOPropertyPhysicalInterconnectLocationKey] isEqual:@kIOPropertyInternalKey];
        v->ejectable = !v->internal || (f->f_flags & MNT_REMOVABLE);    // 内置读卡器里的卡也能推出
        if (drive) { IORegistryEntryGetRegistryEntryID(drive, &v->drive); IOObjectRelease(drive); }
        if (root && n > 1) { probe_volume first = out[0]; out[0] = *v; *v = first; }
    }
    return n;
}

uint64_t probe_volumes_mark(void) {
    struct statfs list[64];
    int count = getfsstat(list, sizeof list, MNT_NOWAIT);
    uint64_t mark = count;
    for (int i = 0; i < count; i++) mark = mark * 31 + ((uint64_t)(uint32_t)list[i].f_fsid.val[0] << 32 | (uint32_t)list[i].f_fsid.val[1]);
    return mark;
}

bool probe_read_space(const char *path, probe_space *out) {
    @autoreleasepool {
        // 系统卷是只读的快照，占用都记在数据卷上
        NSURL *url = [NSURL fileURLWithPath:strcmp(path, "/") ? @(path) : @"/System/Volumes/Data" isDirectory:YES];
        NSDictionary *v = [url resourceValuesForKeys:@[NSURLVolumeAvailableCapacityForImportantUsageKey, NSURLVolumeAvailableCapacityKey] error:nil];
        NSNumber *free = v[NSURLVolumeAvailableCapacityKey], *most = v[NSURLVolumeAvailableCapacityForImportantUsageKey];
        if (!free) return false;
        volume_name(path, out->name, sizeof out->name);
        out->empty = free.doubleValue;
        out->available = MAX(most.doubleValue, free.doubleValue);       // 不是 APFS 的盘没有前一项，给的是 0
        return true;
    }
}

bool probe_read_drive(uint64_t drive, double *read, double *written) {
    @autoreleasepool {
        io_service_t d = drive_of(drive);
        if (!d) return false;
        NSDictionary *s = property(d, @kIOBlockStorageDriverStatisticsKey);
        IOObjectRelease(d);
        NSNumber *r = s[@kIOBlockStorageDriverStatisticsBytesReadKey], *w = s[@kIOBlockStorageDriverStatisticsBytesWrittenKey];
        if (!r || !w) return false;
        *read = r.doubleValue;
        *written = w.doubleValue;
        return true;
    }
}

// MARK: 健康数据。系统自带的 NVMe SMART 插件，不要权限；头文件没有公开，下面照 NVMe 规范的健康日志写

#define PLUGIN CFUUIDGetConstantUUIDWithBytes(NULL, 0xAA, 0x0F, 0xA6, 0xF9, 0xC2, 0xD6, 0x45, 0x7F, 0xB1, 0x0B, 0x59, 0xA1, 0x32, 0x53, 0x29, 0x2F)
#define SMART CFUUIDGetConstantUUIDWithBytes(NULL, 0xCC, 0xD1, 0xDB, 0x19, 0xFD, 0x9A, 0x4D, 0xAF, 0xBF, 0x95, 0x12, 0x45, 0x4B, 0x23, 0x0A, 0xB6)
typedef struct {
    uint8_t warning, temperature[2], spare, spare_limit, used, reserved[26];
    uint8_t read[16], written[16], reads[16], writes[16], busy[16], cycles[16], hours[16], unsafe_shutdowns[16], media_errors[16], log_entries[16];
    uint8_t rest[4096];                 // 规范是 512 字节，多留一些，防它多写
} health_log;
typedef struct { IUNKNOWN_C_GUTS; UInt16 version, revision; IOReturn (*SMARTReadData)(void *, health_log *); } smart_interface;

static double big(const uint8_t bytes[16]) { double v = 0; for (int i = 15; i >= 0; i--) v = v * 256 + bytes[i]; return v; }

/// 系统一次只让一边开着，别人正开着就答“没有资源”。每次只占一两毫秒，等它放手再开
static IOCFPlugInInterface **open_health(io_service_t e) {
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score;
    for (int i = 0; i < 20 && IOCreatePlugInInterfaceForService(e, PLUGIN, kIOCFPlugInInterfaceID, &plugin, &score) == kIOReturnNoResources; i++) usleep(10000);
    return plugin;
}

bool probe_read_drive_health(uint64_t drive, probe_drive_health *out) {
    io_service_t d = drive_of(drive), e;
    io_iterator_t it = 0;
    if (!d || IORegistryEntryCreateIterator(d, kIOServicePlane, kIORegistryIterateRecursively | kIORegistryIterateParents, &it)) { if (d) IOObjectRelease(d); return false; }
    bool ok = false;
    while (!ok && (e = IOIteratorNext(it))) @autoreleasepool {
        IOCFPlugInInterface **plugin = [property(e, @"NVMe SMART Capable") boolValue] ? open_health(e) : NULL;
        if (plugin) {
            smart_interface **smart = NULL;
            health_log *log = calloc(1, sizeof *log);
            (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(SMART), (LPVOID *)&smart);
            if (smart && log && (*smart)->SMARTReadData(smart, log) == kIOReturnSuccess) {
                *out = (probe_drive_health){
                    .life_used = log->used, .spare = log->spare,
                    .temperature = (log->temperature[0] | log->temperature[1] << 8) - 273.15,       // 给的是开尔文
                    .read = big(log->read) * 512000, .written = big(log->written) * 512000,         // 一千个 512 字节算一个
                    .power_on_hours = big(log->hours), .unsafe_shutdowns = big(log->unsafe_shutdowns), .errors = big(log->media_errors),
                };
                ok = true;
            }
            free(log);
            if (smart) (*smart)->Release(smart);
            IODestroyPlugInInterface(plugin);
        }
        IOObjectRelease(e);
    }
    IOObjectRelease(it);
    IOObjectRelease(d);
    return ok;
}
