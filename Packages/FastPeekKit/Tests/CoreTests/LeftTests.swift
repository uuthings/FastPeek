import Foundation
import Testing
@testable import Core

/// 问“要不要退”和点头之间，名单会换好几次。退的得是问过的那些
@Suite struct 问过的那些 {
    private let t = Date(timeIntervalSince1970: 1_800_000_000)
    private func one(_ id: Int32, _ ago: Double, _ path: String = "/x/demo") -> Proc { var p = Proc(id: id, name: "示例"); p.started = t - ago; p.path = path; return p }
    private func row(_ all: [Proc]) -> Proc { var p = all[0]; p.children = all.count > 1 ? all : []; return p }

    @Test func 软件退了又打开就是另一个() {
        let app = "/x/Editor.app", old = one(10, 60, app); #expect(old.left(of: old)?.id == 10); #expect(one(77, 1, app).left(of: old) == nil)
        #expect(one(10, 1, app).left(of: old) == nil, "进程号又轮到它，也是新的")
        var more = old; more.children = [one(10, 60), one(11, 5)]; #expect(more.left(of: old)?.children.count == 2, "帮手来来去去，还是它")
    }
    @Test func 合成一行的只算问过的几个() {
        let a = one(1, 90), b = one(2, 80), c = one(3, 5), d = one(4, 3), asked = row([a, b])
        #expect(row([a, b, c, d]).left(of: asked)?.children.map(\.id) == [1, 2]); #expect(row([a, c]).left(of: a)?.id == 1 && row([a, c]).left(of: a)?.children.isEmpty == true, "问的时候只有一个")
        let last = row([b, c]).left(of: asked); #expect(last?.id == 2 && last?.started == b.started && last?.children.isEmpty == true, "领头的先走了，剩下的那个顶上")
        let odd = row([c, b]).left(of: asked); #expect(odd?.id == 2 && odd?.started == b.started, "领头的没问过，换成问过的那个")
        #expect(row([b]).left(of: asked)?.id == 2); #expect(row([c, d]).left(of: asked) == nil && row([d]).left(of: asked) == nil)
    }
}
