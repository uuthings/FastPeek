#pragma once
#include <stdbool.h>
#include <stdint.h>

// 压力测试：把芯片的一部分压满，看温度和风扇会顶到多少。只有大窗口用。
// 不需要任何权限，也不碰频率和风扇的设置，和同时开很多个重活是一回事。

#pragma clang assume_nonnull begin

typedef enum {
    STRESS_PERFORMANCE = 1,   ///< 性能核，有超级核的连它一起：有几个就开几条最高优先级的线程
    STRESS_EFFICIENCY = 2,    ///< 能效核：有几个就开几条后台线程，系统只会把它们放到能效核上
    STRESS_GPU = 4,           ///< GPU：一直排着算不完的小活，每份几毫秒，画面不至于卡住
} stress_parts;

/// 开始。正在压时先停下再按新的来。GPU 用不了时返回 false，别的照压
bool stress_start(int parts);
/// 停下。返回时线程都已经退出，GPU 上最后一份小活也算完了
void stress_stop(void);
/// 正在压哪几样，没在压是 0
int stress_running(void);
/// 从这次 stress_start 起各算完多少，out 三格：性能核、能效核（一轮算一个）、GPU（按份的大小算）。停了以后还在，下次开始才归零。
/// 分数靠它，算什么、怎么数都不能再改，不然新旧分数没法比
void stress_done(uint64_t *_Nonnull out);

#pragma clang assume_nonnull end
