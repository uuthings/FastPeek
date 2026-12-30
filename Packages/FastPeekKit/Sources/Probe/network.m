#import "probe.h"
#import <CoreWLAN/CoreWLAN.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <SystemConfiguration/SystemConfiguration.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <net/if_mib.h>
#include <net/if_types.h>
#include <sys/sysctl.h>

int probe_read_links(const char *only, probe_link *out, int cap) {
    // 不用 NET_RT_IFLIST2：它给普通程序的只有 32 位，约 4 GB 绕一圈，还按 1 KB 取整（macOS 27.0）
    int count[5] = { CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_SYSTEM, IFMIB_IFCOUNT }, last = 0, n = 0;
    size_t size = sizeof last;
    if (sysctl(count, 5, &last, &size, NULL, 0)) return -1;
    for (int i = 1; i <= last && n < cap; i++) {
        int one[6] = { CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, i, IFDATA_GENERAL };
        struct ifmibdata d;
        size = sizeof d;
        // 拔掉的网卡，编号空着
        if (sysctl(one, 6, &d, &size, NULL, 0)) continue;
        // en 是 Wi‑Fi 和网线，awdl、llw 是隔空投送。anpi、ap、nan 也自称以太网，是电脑里面自己用的
        bool isReal = d.ifmd_data.ifi_type == IFT_ETHER && (!strncmp(d.ifmd_name, "en", 2) || !strncmp(d.ifmd_name, "awdl", 4) || !strncmp(d.ifmd_name, "llw", 3));
        if (only ? strcmp(d.ifmd_name, only) : !isReal) continue;
        probe_link *l = &out[n++];
        strlcpy(l->name, d.ifmd_name, sizeof l->name);
        l->received = d.ifmd_data.ifi_ibytes;
        l->sent = d.ifmd_data.ifi_obytes;
        l->speed = d.ifmd_data.ifi_baudrate / 8.0;
    }
    return n;
}

static NSDictionary *state(NSString *key) {
    static SCDynamicStoreRef store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = SCDynamicStoreCreate(NULL, CFSTR("probe"), NULL, NULL); });
    id v = store ? CFBridgingRelease(SCDynamicStoreCopyValue(store, (__bridge CFStringRef)key)) : nil;
    return [v isKindOfClass:NSDictionary.class] ? v : nil;
}
static void copy(NSString *s, char *out, size_t cap) { if (![s isKindOfClass:NSString.class] || ![s getCString:out maxLength:cap encoding:NSUTF8StringEncoding]) out[0] = 0; }
/// 隔空投送、VPN 这些不算
static bool is_hardware(NSString *interface) { return [interface hasPrefix:@"en"]; }

/// 网卡出厂时的地址，写在设备树里它上面那一层。
/// 不用 getifaddrs：它给普通程序的是假的 02:00:00:00:00:00（macOS 27.0，签没签名都碰到过）。
/// SCNetworkInterfaceGetHardwareAddressString 给的也是这一个，可要多占 0.4 MB
static void hardware_address(const char *interface, char *out, size_t cap) {
    io_service_t card = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, interface));
    if (!card) return;
    NSData *address = CFBridgingRelease(IORegistryEntrySearchCFProperty(card, kIOServicePlane, CFSTR("IOMACAddress"), NULL, kIORegistryIterateRecursively | kIORegistryIterateParents));
    IOObjectRelease(card);
    if (![address isKindOfClass:NSData.class] || address.length != 6) return;
    const uint8_t *b = address.bytes;
    snprintf(out, cap, "%02x:%02x:%02x:%02x:%02x:%02x", b[0], b[1], b[2], b[3], b[4], b[5]);
}

/// 照用户在系统设置里排的顺序，第一个连着的真网卡；写了 only 就只要它
static NSString *service_on(NSString *family, NSString *only) {
    for (NSString *s in state(@"Setup:/Network/Global/IPv4")[@"ServiceOrder"]) {
        NSString *on = state([NSString stringWithFormat:@"State:/Network/Service/%@/%@", s, family])[@"InterfaceName"];
        if (only ? [on isEqual:only] : is_hardware(on)) return s;
    }
    return nil;
}

/// 去外面，会从自己的哪个地址出去。开着 VPN 就是它给的那个。不能看系统登记的“正在走的网卡”：
/// OpenVPN 只加两条路由，那里写的还是 en0（macOS 27.0）。UDP 的 connect 只查路由，不发包，问的又是留给文档用的地址
static NSString *way_out(void) {
    struct sockaddr_in to = { .sin_len = sizeof to, .sin_family = AF_INET, .sin_port = htons(443) }, from = { 0 };
    socklen_t size = sizeof from;
    char text[INET_ADDRSTRLEN];
    inet_pton(AF_INET, "203.0.113.1", &to.sin_addr);
    int s = socket(AF_INET, SOCK_DGRAM, 0);
    bool ok = s >= 0 && !connect(s, (void *)&to, sizeof to) && !getsockname(s, (void *)&from, &size) && inet_ntop(AF_INET, &from.sin_addr, text, sizeof text);
    if (s >= 0) close(s);
    return ok ? @(text) : nil;
}
/// 系统设置里开着的代理，查公网地址走的也是它。没开是空的
static NSString *proxy(void) {
    NSDictionary *all = state(@"State:/Network/Global/Proxies");
    NSMutableString *used = [NSMutableString string];
    for (NSArray *one in @[@[@"HTTPSEnable", @"HTTPSProxy", @"HTTPSPort"], @[@"SOCKSEnable", @"SOCKSProxy", @"SOCKSPort"], @[@"ProxyAutoConfigEnable", @"ProxyAutoConfigURLString"]])
        if ([all[one[0]] boolValue]) for (NSString *key in one) [used appendFormat:@"%@ ", all[key]];
    return used;
}

bool probe_read_route(const char *only, probe_route *out) {
    @autoreleasepool {
        memset(out, 0, sizeof *out);
        for (NSString *family in @[@"IPv4", @"IPv6"]) {
            NSDictionary *global = state([@"State:/Network/Global/" stringByAppendingString:family]);
            NSString *service = only ? service_on(family, @(only)) : global[@"PrimaryService"];
            // 开着 VPN 时，走的是一块虚拟网卡，找它底下那块真的
            if (!only && global && !is_hardware(global[@"PrimaryInterface"])) service = service_on(family, nil) ?: service;
            NSString *place = [@"State:/Network/Service/" stringByAppendingString:service ?: @""];
            NSDictionary *mine = service ? state([NSString stringWithFormat:@"%@/%@", place, family]) : nil;
            NSString *interface = mine[@"InterfaceName"] ?: only ? nil : global[@"PrimaryInterface"];
            if (!interface) continue;
            copy(interface, out->interface, sizeof out->interface);
            copy([mine[@"Addresses"] firstObject], out->address, sizeof out->address);
            copy(mine[@"Router"], out->router, sizeof out->router);
            out->mark = [mine[@"NetworkSignature"] hash];
            // 开关 VPN、开关代理，网卡和内网地址都不变，外面看到的地址却变了，也得当成换了网
            NSString *way = way_out(), *through = proxy();
            if (out->mark && way && ![way isEqual:@(out->address)]) out->mark ^= way.hash;
            if (out->mark && through.length) out->mark ^= through.hash * 31;
            NSArray *dns = (only ? state([place stringByAppendingString:@"/DNS"]) : state(@"State:/Network/Global/DNS"))[@"ServerAddresses"];
            for (NSUInteger i = 0; i < MIN(dns.count, 4); i++) copy(dns[i], out->dns[i], sizeof out->dns[i]);
            hardware_address(out->interface, out->hardware_address, sizeof out->hardware_address);
            out->kind = !is_hardware(interface) ? 'o' : state([NSString stringWithFormat:@"State:/Network/Interface/%@/AirPort", interface]) ? 'w' : 'e';
            return true;
        }
        return false;
    }
}

bool probe_read_wifi(probe_wifi *out) {
    @autoreleasepool {
        memset(out, 0, sizeof *out);
        CWInterface *w = CWWiFiClient.sharedWiFiClient.interface;
        CWChannel *channel = w.wlanChannel;
        if (!channel) return false;
        copy(w.ssid, out->name, sizeof out->name);
        NSInteger mode = w.activePHYMode;               // 11n 是 4，11ac 是 5，11ax 是 6，11be 是 7，正好是第几代
        out->generation = mode >= kCWPHYMode11n ? (int)mode : 0;
        out->channel = (int)channel.channelNumber;
        out->band = channel.channelBand == kCWChannelBand2GHz ? 2.4 : channel.channelBand == kCWChannelBand5GHz ? 5 : channel.channelBand == kCWChannelBand6GHz ? 6 : NAN;
        out->signal = w.rssiValue;
        out->noise = w.noiseMeasurement;
        out->rate = w.transmitRate;
        return true;
    }
}
