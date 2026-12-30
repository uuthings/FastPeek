import Core
import Foundation

// 每个读数列一遍，或者按常驻程序的样子跑一段，看自己花了多少。
//   fastpeek-check                       读到的写数，读不到的写原因
//   fastpeek-check --watch 60            跑 60 秒，报自己用了多少 CPU 和内存
//     --need basics,procs                当作画面开着，要这几样：basics sensors procs memory frames ping
//     --window                           按大窗口程序的样子：没有 --need 就什么也不读
//     --pace save|standard|live          设置里的快慢
//     --dark                             当作黑屏、锁屏
//     --seconds                          当作开了“显示秒”，又正看着世界时钟页：钟对着每个整秒拨
//     --off cpu,gpu 或 --only cpu        关掉这几类，或者只留这几类（none 是全关）：cpu gpu temperature memory disk network battery
//     --toggle 50                        把 --need 的几样连开连关这么多次，看内存涨不涨

let args = CommandLine.arguments
func value(_ name: String) -> String? { args.firstIndex(of: name).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }

/// 自己到现在用了多少：CPU 秒（启动的 ps、top 分开算）、指令数、内存、把闲着的核叫醒了几次。
/// 同样的活，机器忙不忙、在哪种核上跑，CPU 秒能差一倍；指令数差不了多少，前后两版比较看它
struct Cost {
    var own = 0.0, started = 0.0, instructions = 0.0, memory = 0.0, wakes = 0
    init() {
        var r = rusage_info_v6(), kids = rusage(), tick = mach_timebase_info()
        _ = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0) } }
        getrusage(RUSAGE_CHILDREN, &kids); mach_timebase_info(&tick)
        own = Double(r.ri_user_time + r.ri_system_time) * Double(tick.numer) / Double(tick.denom) / 1e9
        started = Double(kids.ru_utime.tv_sec + kids.ru_stime.tv_sec) + Double(kids.ru_utime.tv_usec + kids.ru_stime.tv_usec) / 1e6
        instructions = Double(r.ri_instructions); memory = Double(r.ri_phys_footprint) / 1_048_576; wakes = Int(r.ri_interrupt_wkups)
    }
}

func list() async {
    let rows = await SelfCheck.run(), n = SelfCheck.count(rows); var group = ""
    for r in rows {
        if r.group != group { group = r.group; print("\n\(group)") }
        let mark = switch r.state { case .good: " "; case .absent: "·"; case .locked: "?"; case .bad: "✗" }
        // 中文字占两格
        let width = r.name.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E80 ? 2 : 1) }
        print("  \(mark) \(r.name)\(String(repeating: " ", count: max(2, 26 - width)))\(r.text)")
    }
    print("\n\(n.all) 样读数，\(n.good) 样正常。✗ 该有却没有，? 要授权，· 这台电脑没有或现在用不上")
}

@MainActor func watch(_ seconds: Double) async {
    let names: [String: Feed.Need] = ["basics": .basics, "sensors": .sensors, "procs": .procs, "memory": .systemMemory, "frames": .frameRate, "ping": .ping]
    let needs = Set((value("--need") ?? "").split(separator: ",").compactMap { names[String($0)] } + (args.contains("--seconds") ? [.seconds] : []))
    let feed = Feed(), sampler = Sampler(feed: feed, always: !args.contains("--window")), page = NSObject()
    var s = Settings(); s.greeted = true; s.clockSeconds = args.contains("--seconds"); if let p = value("--pace").flatMap(Pace.init) { s.pace = p }
    func topics(_ name: String) -> Set<Topic>? { value(name).map { Set($0.split(separator: ",").compactMap { Topic(rawValue: String($0)) }) } }
    s.off = topics("--off") ?? topics("--only").map { Set(Topic.allCases).subtracting($0) } ?? []; sampler.settings = s
    var ticks = 0, passes = 0, turns = 0, most = 0.0, cpu = 0.0
    feed.on(.tick, page, inDark: true) { ticks += 1; cpu += feed.now.cpu.use ?? 0; most = max(most, Cost().memory) }
    feed.on(.procs, page, inDark: true) { passes += 1 }; feed.on(.clock, page) { turns += 1 }
    if args.contains("--toggle") {
        // 前几次要装载系统库、建缓存，内存本来就会涨，从第十次起算
        let times = Int(value("--toggle") ?? "") ?? 50; var base = 0.0
        sampler.start()
        for i in 1...times {
            feed.need(needs, for: page); try? await Task.sleep(for: .milliseconds(700))
            feed.need([], for: page); try? await Task.sleep(for: .milliseconds(300))
            if i == 10 { base = Cost().memory }
            if i % 10 == 0 { print("第 \(i) 次：\(String(format: "%.2f", Cost().memory)) MB") }
        }
        print(String(format: "从第 10 次到第 %d 次，内存变了 %+.2f MB", times, Cost().memory - base)); sampler.stop(); return
    }
    feed.need(needs, for: page); feed.dark = args.contains("--dark"); sampler.start()
    // 头几秒要打开各种接口、查每个进程是谁，和平时分开算
    let start = Cost(); try? await Task.sleep(for: .seconds(5)); let a = Cost(), from = ContinuousClock.now
    print(String(format: "启动的 5 秒：CPU %.0f 毫秒，内存 %.1f MB", (a.own - start.own) * 1000, a.memory))
    ticks = 0; passes = 0; turns = 0; cpu = 0
    try? await Task.sleep(for: .seconds(seconds)); let b = Cost(), t = Double((ContinuousClock.now - from) / .seconds(1))
    print(String(format: "之后 %.0f 秒：自己的 CPU %.0f 毫秒，按单个核算 %.2f%%，每秒 %.2f 百万条指令；启动的 ps、top 另有 %.0f 毫秒，%.2f%%", t, (b.own - a.own) * 1000, (b.own - a.own) / t * 100, (b.instructions - a.instructions) / t / 1e6, (b.started - a.started) * 1000, (b.started - a.started) / t * 100))
    print(String(format: "内存 %.1f MB，最多时 %.1f MB；每秒把核叫醒 %.1f 次；送来 %d 份读数、%d 份进程，拨了 %d 次钟", b.memory, most, Double(b.wakes - a.wakes) / t, ticks, passes, turns))
    print(String(format: "这段时间整台电脑平均占用 %.0f%%，负载 %.1f", ticks > 0 ? cpu / Double(ticks) : 0, feed.now.cpu.load.first ?? 0))
    sampler.stop()
}

if let s = value("--watch") { await watch(Double(s) ?? 60) } else if args.contains("--toggle") { await watch(0) } else { await list() }
