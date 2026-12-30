#include "probe.h"
#include <IOKit/IOKitLib.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>

// AppleSMC 没有公开，下面是它收发的 80 字节。一问一答都用它，要干什么写在 command 里
typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } smc_version;
typedef struct { uint16_t version, length; uint32_t cpu, gpu, memory; } smc_limits;
typedef struct { uint32_t size, type; uint8_t attributes; } smc_info;
typedef struct {
    uint32_t key;
    smc_version version;
    smc_limits limits;
    smc_info info;
    uint8_t result, status, command;
    uint32_t argument;
    uint8_t bytes[32];
} smc_message;
_Static_assert(sizeof(smc_message) == 80, "和 AppleSMC 对不上");
enum { SMC_READ = 5, SMC_NAME = 8, SMC_INFO = 9 };

static const struct { char id[5]; const char *name; char kind; const char *chips; } table[] = {
#include "table.inc"
};

/// 一个编号：问过一次类型以后，读值只要发一次
typedef struct { uint32_t key, size, type; } smc_key;
typedef struct { smc_key key; char id[5], kind; const char *name; bool seen; } smc_sensor;
struct probe_smc {
    io_connect_t connection;
    bool unnamed, listed;
    int sensors, fans;
    smc_sensor *sensor;
    smc_key fan[8][4];                  // 转速、目标、下限、上限
};

static bool call(io_connect_t c, const smc_message *in, smc_message *out) {
    size_t size = sizeof *out;
    out->result = 0;
    return IOConnectCallStructMethod(c, 2, in, sizeof *in, out, &size) == kIOReturnSuccess && size == sizeof *out && out->result == 0;
}
static bool find(io_connect_t c, const char *id, smc_key *out) {
    uint32_t key = (uint32_t)(uint8_t)id[0] << 24 | (uint32_t)(uint8_t)id[1] << 16 | (uint32_t)(uint8_t)id[2] << 8 | (uint8_t)id[3];
    smc_message in = { .key = key, .command = SMC_INFO }, answer;
    if (!call(c, &in, &answer)) return false;
    *out = (smc_key){ key, answer.info.size, answer.info.type };
    return true;
}
static double value(io_connect_t c, smc_key k) {
    smc_message in = { .key = k.key, .info.size = k.size, .command = SMC_READ }, answer;
    if (!k.key || !call(c, &in, &answer)) return NAN;
    if (k.type == 'flt ' && k.size == 4) { float v; memcpy(&v, answer.bytes, 4); return v; }
    if (k.type == 'ioft' && k.size == 8) { uint64_t v; memcpy(&v, answer.bytes, 8); return v / 65536.0; }
    if (k.type == 'ui8 ' && k.size == 1) return answer.bytes[0];
    if (k.type == 'ui32' && k.size == 4) return (double)answer.bytes[0] * 16777216 + answer.bytes[1] * 65536 + answer.bytes[2] * 256 + answer.bytes[3];
    return NAN;
}

/// 这一行是不是给这台机器的芯片的。chips 里 4 是 M4 全系，4b 只给基础款，4p 只给 Pro 和 Max
static bool fits(const char *chips, char generation, bool base) {
    if (!*chips) return true;
    for (const char *p = chips; *p; p++) if (*p == generation && (p == chips || p[-1] == ' ')) return p[1] == 'b' ? base : p[1] == 'p' ? !base : true;
    return false;
}

/// 这个编号读得出数，就记下来
static void keep(probe_smc *smc, const char *id, char kind, const char *name) {
    smc_sensor s = { .kind = kind, .name = name };
    if (!find(smc->connection, id, &s.key) || isnan(value(smc->connection, s.key))) return;
    memcpy(s.id, id, 4);
    if (smc->sensors % 64 == 0) smc->sensor = reallocf(smc->sensor, (smc->sensors + 64) * sizeof s);
    smc->sensor[smc->sensors++] = s;
}

/// 认一遍这台机器有哪些传感器。真要列的时候才认：只问几个编号的（关了“温度”），用不着先试上几百个
static void list(probe_smc *smc) {
    char chip[64] = "";                 // Apple M2 Max
    size_t size = sizeof chip;
    sysctlbyname("machdep.cpu.brand_string", chip, &size, NULL, 0);
    const char *m = strstr(chip, " M");
    char generation = m ? m[2] : 0;
    bool base = m && !m[3];

    smc->listed = true;
    for (size_t i = 0; i < sizeof table / sizeof *table; i++) if (fits(table[i].chips, generation, base)) keep(smc, table[i].id, table[i].kind, table[i].name);
    int named = smc->sensors, all = smc->unnamed ? (int)probe_smc_value(smc, "#KEY") : 0;
    for (int i = 0; i < all; i++) {     // 挨个问第几个编号叫什么，两千多个
        smc_message in = { .command = SMC_NAME, .argument = i }, answer;
        if (!call(smc->connection, &in, &answer) || answer.key >> 24 != 'T') continue;
        char id[5] = { answer.key >> 24, answer.key >> 16, answer.key >> 8, answer.key };
        bool known = false;
        for (int j = 0; j < named; j++) known |= !memcmp(smc->sensor[j].id, id, 4);
        if (!known) keep(smc, id, 'T', NULL);
    }
}

probe_smc *probe_smc_open(bool unnamed) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    io_connect_t c = 0;
    kern_return_t failed = service ? IOServiceOpen(service, mach_task_self(), 0, &c) : KERN_FAILURE;
    if (service) IOObjectRelease(service);
    if (failed) return NULL;

    probe_smc *smc = calloc(1, sizeof *smc);
    smc->connection = c;
    smc->unnamed = unnamed;
    double fans = probe_smc_value(smc, "FNum");
    smc->fans = isnan(fans) ? 0 : (int)fmin(fans, 8);
    for (int i = 0; i < smc->fans; i++) {
        const char *part[4] = { "Ac", "Tg", "Mn", "Mx" };
        for (int j = 0; j < 4; j++) find(c, (char[]){ 'F', '0' + i, part[j][0], part[j][1], 0 }, &smc->fan[i][j]);
    }
    return smc;
}

void probe_smc_close(probe_smc *smc) {
    IOServiceClose(smc->connection);
    free(smc->sensor);
    free(smc);
}

int probe_smc_sensors(probe_smc *smc, probe_sensor *out, int cap) {
    if (!smc->listed) list(smc);
    int n = 0;
    for (int i = 0; i < smc->sensors && n < cap; i++) {
        smc_sensor *s = &smc->sensor[i];
        double v = value(smc->connection, s->key);
        s->seen |= v > 0;
        if (!s->seen) continue;
        out[n] = (probe_sensor){ .kind = s->kind, .name = s->name, .value = v };
        memcpy(out[n++].id, s->id, 5);
    }
    return n;
}

int probe_smc_fans(probe_smc *smc, probe_fan *out, int cap) {
    int n = 0;
    for (; n < smc->fans && n < cap; n++) {
        const smc_key *k = smc->fan[n];
        io_connect_t c = smc->connection;
        out[n] = (probe_fan){ value(c, k[0]), value(c, k[1]), value(c, k[2]), value(c, k[3]) };
    }
    return n;
}

double probe_smc_value(probe_smc *smc, const char *id) {
    smc_key k;
    return find(smc->connection, id, &k) ? value(smc->connection, k) : NAN;
}
