#include "probe.h"
#include <arpa/inet.h>
#include <mach/mach_time.h>
#include <math.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/ip.h>
#include <netinet/ip_icmp.h>
#include <poll.h>
#include <stdatomic.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

// 包是什么时候到的，问内核。电脑忙的时候，等回音的线程醒得晚，醒来才看表，延迟会多算几十到一百多毫秒

/// 让内核给每个收到的包记下时刻。发之前调
static void stamp(int s) { setsockopt(s, SOL_SOCKET, SO_TIMESTAMP_MONOTONIC, &(int){ 1 }, sizeof(int)); }

/// 和 recv 一样收一个包。ago：它到了多少秒，才轮到我们来收
static ssize_t receive(int s, void *out, size_t cap, double *ago) {
    union { struct cmsghdr align; char room[CMSG_SPACE(sizeof(uint64_t))]; } extra;
    struct iovec part = { out, cap };
    struct msghdr message = { .msg_iov = &part, .msg_iovlen = 1, .msg_control = &extra, .msg_controllen = sizeof extra };
    ssize_t size = recvmsg(s, &message, 0);
    const struct cmsghdr *h = size >= 0 ? CMSG_FIRSTHDR(&message) : NULL;
    *ago = 0;
    if (h && h->cmsg_level == SOL_SOCKET && h->cmsg_type == SCM_TIMESTAMP_MONOTONIC) {
        uint64_t at;
        memcpy(&at, CMSG_DATA(h), sizeof at);
        mach_timebase_info_data_t base;
        mach_timebase_info(&base);
        *ago = (double)(mach_absolute_time() - at) * base.numer / base.denom / 1e9;
    }
    return size;
}

static uint16_t checksum(const void *data, int size) {
    const uint16_t *w = data;
    uint32_t sum = 0;
    for (; size > 1; size -= 2) sum += *w++;
    sum = (sum >> 16) + (sum & 0xffff);
    return ~(sum + (sum >> 16));
}

double probe_ping(const char *address, double timeout) {
    struct sockaddr_in to = { .sin_len = sizeof to, .sin_family = AF_INET };
    if (inet_pton(AF_INET, address, &to.sin_addr) != 1) {       // 不是数字的，是域名
        struct addrinfo hint = { .ai_family = AF_INET }, *found = NULL;
        if (getaddrinfo(address, NULL, &hint, &found) || !found) return NAN;
        to.sin_addr = ((struct sockaddr_in *)found->ai_addr)->sin_addr;
        freeaddrinfo(found);
    }
    if ((ntohl(to.sin_addr.s_addr) & 0xfffe0000) == 0xc6120000) return NAN;     // 198.18.0.0/15，代理软件的假地址
    int s = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP);      // 数据报方式的 ICMP 不要管理员
    if (s < 0) return NAN;
    stamp(s);

    // 别的程序的回信也会送到这里，靠编号和序号认自己的
    static _Atomic uint16_t next;
    struct { struct icmp header; uint8_t padding[28]; } packet = { 0 };
    packet.header.icmp_type = ICMP_ECHO;
    packet.header.icmp_id = htons((uint16_t)getpid());
    packet.header.icmp_seq = htons(atomic_fetch_add(&next, 1));
    packet.header.icmp_cksum = checksum(&packet, sizeof packet);

    double start = probe_awake_seconds(), result = NAN, left = timeout;
    if (sendto(s, &packet, sizeof packet, 0, (struct sockaddr *)&to, sizeof to) == sizeof packet) while (isnan(result) && left > 0) {
        struct pollfd wait = { .fd = s, .events = POLLIN };
        if (poll(&wait, 1, (int)ceil(left * 1000)) <= 0) break;
        uint8_t buffer[256];
        double ago;
        ssize_t size = receive(s, buffer, sizeof buffer, &ago);
        double now = probe_awake_seconds();
        // 前面带着 IP 头，长度写在第一个字节里
        int skip = size > 0 && buffer[0] >> 4 == 4 ? (buffer[0] & 15) * 4 : 0;
        const struct icmp *reply = (const struct icmp *)(buffer + skip);
        if (size - skip >= ICMP_MINLEN && reply->icmp_type == ICMP_ECHOREPLY && reply->icmp_id == packet.header.icmp_id && reply->icmp_seq == packet.header.icmp_seq) result = (now - ago - start) * 1000;
        left = timeout - (now - start);
    }
    close(s);
    return result;
}
