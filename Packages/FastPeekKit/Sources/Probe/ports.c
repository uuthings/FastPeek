#include "probe.h"
#include <arpa/inet.h>
#include <libproc.h>
#include <stdlib.h>
#include <sys/proc_info.h>

/// 只在本机里通的地址：127 开头的、::1，和写成 IPv6 的 127（::ffff:127.0.0.1）
static bool is_loopback(const struct in_sockinfo *s) {
    if (s->insi_vflag & INI_IPV4) return ntohl(s->insi_laddr.ina_46.i46a_addr4.s_addr) >> 24 == 127;
    const struct in6_addr *a = &s->insi_laddr.ina_6;
    return IN6_IS_ADDR_LOOPBACK(a) || (IN6_IS_ADDR_V4MAPPED(a) && a->s6_addr[12] == 127);
}

/// 列它开着的文件用的那块地方，不够大就换个大一倍的，几个进程共用
typedef struct { struct proc_fdinfo *at; int size; } room;

/// 把一个进程占着的接在 out 的第 n 个后面，返回一共几个；没有地方放了是 -1
static int read_one(int32_t pid, room *files, probe_port *out, int n, int cap) {
    // 它开着的文件都列出来。装满了就是没列完，换个大一倍的再来；别的用户的不给看，是 0
    int size;
    while (!files->at || (size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, files->at, files->size)) == files->size) {
        files->size = files->size ? files->size * 2 : 1024 * (int)sizeof(struct proc_fdinfo);
        files->at = reallocf(files->at, files->size);
        if (!files->at) return -1;
    }
    for (int k = 0, first = n; k < size / (int)sizeof *files->at && n < cap; k++) {
        struct socket_fdinfo s;
        if (files->at[k].proc_fdtype != PROX_FDTYPE_SOCKET || proc_pidfdinfo(pid, files->at[k].proc_fd, PROC_PIDFDSOCKETINFO, &s, sizeof s) < (int)sizeof s) continue;
        const struct tcp_sockinfo *tcp = &s.psi.soi_proto.pri_tcp;
        if (s.psi.soi_kind != SOCKINFO_TCP || tcp->tcpsi_state != TSI_S_LISTEN) continue;
        probe_port p = { pid, ntohs((uint16_t)tcp->tcpsi_ini.insi_lport), !is_loopback(&tcp->tcpsi_ini) };
        int at = first;
        while (at < n && out[at].port != p.port) at++;
        if (at == n) out[n++] = p; else out[at].outside |= p.outside;
    }
    return n;
}

int probe_read_ports_of(int32_t pid, probe_port *out, int cap) {
    room files = { 0 };
    int n = read_one(pid, &files, out, 0, cap);
    free(files.at);
    return n;
}

int probe_read_ports(probe_port *out, int cap) {
    int space = proc_listallpids(NULL, 0) + 64, n = 0;      // 问完有几个到真的读之间，可能又多几个
    int *pids = malloc(space * sizeof *pids), count = pids ? proc_listallpids(pids, space * (int)sizeof *pids) : -1;
    room files = { 0 };
    for (int i = 0; i < count && n >= 0 && n < cap; i++) n = read_one(pids[i], &files, out, n, cap);
    free(files.at);
    free(pids);
    return count < 0 ? -1 : n;
}
