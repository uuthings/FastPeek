import Foundation

/// 采集的入口。读哪几样、多久读一次，由 `feed.needs` 和设置决定；都在后台读，读到的回主线程送进 `Feed`。
///
/// always：常驻程序写 true，不管画面开没开，都按设置里的快慢读全部，黑屏、锁屏时放慢；大窗口程序写 false，只读画面正在看的，一样都没看就一次也不醒。
/// 电脑要睡了调 `stop()`，醒来再 `start()`。
@MainActor public final class Sampler {
    private let feed: Feed, always: Bool, from: Sources
    private var reader: Reader?, plan = Schedule(always: false)
    /// 第几次开始。停掉以后，已经在路上的那一份不要了
    private var turn = 0
    /// 大窗口一开，不管先看哪一页，都把进程读一遍备着，点到进程页就有；读到一份就停。花多少见 docs/02
    private var isEarly = false
    /// 改了设置就整份放进来。和采集无关的改动，后台不会知道
    public var settings = Settings() { didSet { follow() } }
    /// 测不测到路由器的延迟。一测系统就弹“本地网络”的授权窗，用户答应了才设成 true
    public var pingsRouter = false { didSet { follow() } }

    public convenience init(feed: Feed, always: Bool) { self.init(feed: feed, always: always, from: Sources()) }
    init(feed: Feed, always: Bool, from: Sources) { self.feed = feed; self.always = always; self.from = from }

    public func start() {
        guard reader == nil else { return }
        if feed.machine.identifier.isEmpty { feed.machine = .read() }
        feed.onNeeds = { [weak self] _ in self?.follow() }
        turn += 1; let mine = turn; isEarly = !always && feed.procs.all.isEmpty; plan = schedule()
        reader = Reader(plan, from: from) { [weak self] now, procs in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.turn == mine else { return }
                if let now { self.feed.push(now) }
                if let procs { self.feed.push(procs); if self.isEarly { self.isEarly = false; self.follow() } }
            } }
        }
        keepTime()
    }
    public func stop() {
        guard let r = reader else { return }
        turn += 1; reader = nil; feed.onNeeds = nil; r.stop(); keepTime()
    }

    /// 查公网地址和国家，会连一次外面的网站，用户点了才叫。查到的留在读数里，换了网络就没了
    public func findAddress() async -> (address: String, country: String?)? {
        guard let reader else { return await from.address() }; return await reader.findNow()
    }

    // 大窗口不看黑屏没有：窗口被盖住时它自己就不要了，还要的是压力测试
    private func schedule() -> Schedule { Schedule(settings, needs: isEarly ? feed.needs.union([.procs]) : feed.needs, always: always, pingsRouter: pingsRouter, dark: always && feed.dark) }
    private func follow() { let new = schedule(); if new != plan { plan = new; reader?.follow(new) }; keepTime() }

    // MARK: 写着的几点

    /// 隔几秒拨一次钟。平时不用拨，跟着读数走；没在读数时（暂停了，或者大窗口停在不用数的那几页）一分钟一次；
    /// 要写秒就一秒一次，跟着读数走会漏掉一秒，再连跳两秒
    private var step: Double?, hand: Timer?
    private func keepTime() {
        // 开窗时先读的那一遍不算：读一下就停了，也不带别的数
        var plan = plan; if isEarly { plan.needs = feed.needs }
        let new: Double? = reader == nil || feed.dark ? nil : showsSeconds ? 1 : plan.beat() == nil ? 60 : nil
        guard new != step else { return }
        step = new; if new != nil { feed.turn(to: Date()) }; wind()
    }
    /// 开了“显示秒”，又真有地方写着秒：正看着的那一页要，或者自己拼的图标里写着几点。岛、球、面板主页不写秒，时钟细项自己有表
    private var showsSeconds: Bool {
        let s = settings; return s.clockSeconds && (feed.needs.contains(.seconds) || always && s.iconOn && s.icon == .custom && s.iconParts.contains(where: \.showsTime))
    }
    /// 约好下一个整秒、整分。每次只约一下，约的时候重新对：电脑的时间改了，也不会一直偏着
    private func wind() {
        hand?.invalidate(); hand = nil; guard let step else { return }
        // 晚 5 毫秒，免得算出来差一丝，还落在前一秒里
        let at = Date(timeIntervalSince1970: ((Date().timeIntervalSince1970 / step).rounded(.down) + 1) * step + 0.005)
        let t = Timer(fire: at, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated {
            guard let self else { return }
            // 闹钟早响了一点，也写约好的那一刻，不然这一秒里写的还是上一秒
            let now = Date(), early = at.timeIntervalSince(now); self.feed.turn(to: early > 0 && early < 0.5 ? at : now); self.wind()
        } }
        t.tolerance = step > 1 ? 1 : 0.02; RunLoop.main.add(t, forMode: .common); hand = t
    }
}
