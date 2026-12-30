#import "probe.h"
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/ps/IOPSKeys.h>
#import <IOKit/ps/IOPowerSources.h>

bool probe_read_battery(probe_battery *out) {
    @autoreleasepool {
        static _Atomic io_service_t battery;
        if (!battery) battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
        if (!battery) return false;
        // 一项一项问：整份要出来有一百多项，贵得多
        id (^read)(NSString *) = ^id(NSString *key) { return CFBridgingRelease(IORegistryEntryCreateCFProperty(battery, (__bridge CFStringRef)key, NULL, 0)); };
        double (^number)(id) = ^double(id v) { return [v isKindOfClass:NSNumber.class] ? [v doubleValue] : NAN; };
        double now = number(read(@"CurrentCapacity")), full = number(read(@"MaxCapacity"));
        if (![read(@"BatteryInstalled") boolValue] || !(full > 0)) return false;
        out->percent = now / full * 100;
        out->charging = [read(@"IsCharging") boolValue];
        out->plugged = [read(@"ExternalConnected") boolValue];
        double minutes = number(read(@"TimeRemaining"));        // 还没算出来是 65535
        out->minutes = minutes > 0 && minutes < 6000 && (out->charging || !out->plugged) ? minutes : NAN;
        NSNumber *cycles = read(@"CycleCount");
        out->cycles = cycles ? cycles.intValue : -1;
        // 真正的容量各个系统放的地方不一样，macOS 27 在 BatteryData 里
        NSDictionary *data = read(@"BatteryData");
        out->capacity = number(read(@"NominalChargeCapacity") ?: data[@"NominalChargeCapacity"]);
        out->design_capacity = number(read(@"DesignCapacity") ?: data[@"DesignCapacity"]);
        out->volts = number(read(@"Voltage")) / 1000;
        NSNumber *amps = read(@"Amperage");                     // 放电是负的，按无符号存着
        out->amps = amps ? amps.longLongValue / 1000.0 : NAN;
        out->adapter_watts = out->plugged ? number(read(@"AdapterDetails")[@"Watts"]) : NAN;
        return true;
    }
}

// 没有公开。4 是配件：键盘、鼠标、触控板、耳机。公开的那个只给电脑自己的电池
extern CFTypeRef IOPSCopyPowerSourcesByType(int type);

int probe_read_accessories(probe_accessory *out, int cap) {
    @autoreleasepool {
        CFTypeRef sources = IOPSCopyPowerSourcesByType(4);
        if (!sources) return -1;
        NSArray *list = CFBridgingRelease(IOPSCopyPowerSourcesList(sources));
        int n = 0;
        for (id source in list) {
            NSDictionary *d = (__bridge NSDictionary *)IOPSGetPowerSourceDescription(sources, (__bridge CFTypeRef)source);
            NSNumber *now = d[@kIOPSCurrentCapacityKey], *full = d[@kIOPSMaxCapacityKey];
            if (n == cap || !now || full.doubleValue <= 0 || [d[@kIOPSIsPresentKey] isEqual:@NO]) continue;
            probe_accessory *a = &out[n++];
            memset(a, 0, sizeof *a);
            id identity = d[@"Group Identifier"] ?: d[@"Accessory Identifier"] ?: d[@kIOPSPowerSourceIDKey];
            strlcpy(a->id, [identity description].UTF8String ?: "", sizeof a->id);
            strlcpy(a->name, [d[@kIOPSNameKey] description].UTF8String ?: "", sizeof a->name);
            NSString *part = d[@"Part Identifier"];
            a->part = [part isEqual:@"Left"] ? 'L' : [part isEqual:@"Right"] ? 'R' : [part isEqual:@"Case"] ? 'C' : 0;
            a->percent = now.doubleValue / full.doubleValue * 100;
        }
        CFRelease(sources);
        return n;
    }
}
