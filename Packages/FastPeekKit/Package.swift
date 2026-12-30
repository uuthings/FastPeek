// swift-tools-version: 6.2
// FastPeek 的全部代码。两个程序的壳在仓库根目录的 App/，只管启动和把这里的东西接起来；编出来合成一个库，两个程序共用。
// 谁依赖谁、每个库管什么，见 docs/02-技术方案.md 的“代码怎么分”。
import PackageDescription

/// 发布时按体积优化；本地包才能用 unsafeFlags。后面两样是运行时的检查（同一处数据边读边改、不在主线程上碰界面），
/// 出错时只会让软件当场退出，调试版和测试里一直开着，发布版去掉，安装包少 0.1 MB。
/// 最后一样去掉类型和成员的名字，再少 0.05 MB；所以发布版里 "\(枚举)" 印不出名字，要拿来比较或者显示就写 rawValue。project.yml 里的 OTHER_SWIFT_FLAGS 跟这里一样
let small: [SwiftSetting] = [.unsafeFlags(["-Osize", "-enforce-exclusivity=unchecked", "-Xfrontend", "-disable-dynamic-actor-isolation", "-Xfrontend", "-disable-reflection-metadata"], .when(configuration: .release))]
/// 界面代码默认都在主线程上
let ui: [SwiftSetting] = small + [.defaultIsolation(MainActor.self)]

let tests: [SwiftSetting] = [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "FastPeekKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FastPeekAgent", targets: ["Core", "Kit", "Panel", "Detail", "Island"]),
        .library(name: "FastPeekWindow", targets: ["Core", "Kit", "BigWindow", "ProcsPage", "BodyPage", "WindowPages"]),
        .library(name: "Probe", targets: ["Probe"]),
    ],
    targets: [
        // 采集。只有 C 和一点 Objective-C，别的软件也能直接用
        .target(
            name: "Probe",
            cSettings: [.unsafeFlags(["-Oz"], .when(configuration: .release))],
            linkerSettings: [
                .linkedLibrary("IOReport"), .linkedFramework("IOKit"), .linkedFramework("CoreFoundation"),
                .linkedFramework("Foundation"), .linkedFramework("CoreWLAN"), .linkedFramework("SystemConfiguration"),
            ]
        ),
        // 压力测试：把性能核、能效核、GPU 压满。只有大窗口用
        .target(name: "Stress", cSettings: [.unsafeFlags(["-O2"])], linkerSettings: [.linkedFramework("Metal"), .linkedFramework("Foundation")]),
        // 数据的样子、怎么写成字、调度、历史、设置。不碰界面
        .target(name: "Core", dependencies: ["Probe"], swiftSettings: small, linkerSettings: [.linkedLibrary("sqlite3")]),
        // 共用的部件：颜色、字、圈、各种图、进程列表
        .target(name: "Kit", dependencies: ["Core"], swiftSettings: ui),
        // 菜单栏图标和面板
        .target(name: "Panel", dependencies: ["Core", "Kit"], swiftSettings: ui),
        // 七张细项
        .target(name: "Detail", dependencies: ["Core", "Kit"], swiftSettings: ui),
        // 灵动岛、吸附球、过热提醒
        .target(name: "Island", dependencies: ["Core", "Kit"], swiftSettings: ui),
        // 大窗口的外框、导航和历史页
        .target(name: "BigWindow", dependencies: ["Core", "Kit"], swiftSettings: ui),
        // 大窗口里的进程页
        .target(name: "ProcsPage", dependencies: ["Core", "Kit"], swiftSettings: ui),
        // 大窗口里的机身页
        .target(name: "BodyPage", dependencies: ["Core", "Kit"], swiftSettings: ui),
        // 大窗口里设置和工具的九页：通用、显示、读数、快捷键、提醒、世界时钟、关于、本机信息、压力测试
        .target(name: "WindowPages", dependencies: ["Core", "Kit", "Stress"], swiftSettings: ui),

        // 下面这些只在开发时用，不进软件
        .target(name: "Fixture", dependencies: ["Core"], resources: [.process("Resources")]),
        .target(name: "PreviewHost", dependencies: ["Core", "Kit", "Fixture"], swiftSettings: ui),
        .executableTarget(name: "preview-kit", dependencies: ["PreviewHost", "Kit"], path: "Previews/Kit", swiftSettings: ui),
        .executableTarget(name: "preview-panel", dependencies: ["PreviewHost", "Panel"], path: "Previews/Panel", swiftSettings: ui),
        .executableTarget(name: "preview-detail", dependencies: ["PreviewHost", "Detail"], path: "Previews/Detail", swiftSettings: ui),
        .executableTarget(name: "preview-island", dependencies: ["PreviewHost", "Island"], path: "Previews/Island", swiftSettings: ui),
        .executableTarget(name: "preview-window", dependencies: ["PreviewHost", "BigWindow"], path: "Previews/Window", swiftSettings: ui),
        .executableTarget(name: "preview-procs", dependencies: ["PreviewHost", "ProcsPage"], path: "Previews/Procs", swiftSettings: ui),
        .executableTarget(name: "preview-body", dependencies: ["PreviewHost", "BodyPage"], path: "Previews/Body", swiftSettings: ui),
        .executableTarget(name: "preview-pages", dependencies: ["PreviewHost", "WindowPages"], path: "Previews/Pages", swiftSettings: ui),
        .executableTarget(name: "fastpeek-check", dependencies: ["Core"], path: "Tools/check"),
        .executableTarget(name: "long-run", dependencies: ["Probe", "Core", "Kit", "Panel", "Detail", "Island", "BigWindow", "ProcsPage", "BodyPage", "WindowPages", "Fixture"], path: "Tools/long", swiftSettings: ui),
        .testTarget(name: "CoreTests", dependencies: ["Core", "Fixture"]),
        .testTarget(name: "StressTests", dependencies: ["Stress"]),
        .testTarget(name: "KitTests", dependencies: ["Kit", "Fixture"], swiftSettings: tests),
        .testTarget(name: "PanelTests", dependencies: ["Panel", "Fixture"], swiftSettings: tests),
        .testTarget(name: "DetailTests", dependencies: ["Detail", "Fixture"], swiftSettings: tests),
        .testTarget(name: "IslandTests", dependencies: ["Island", "Fixture"], swiftSettings: tests),
        .testTarget(name: "BigWindowTests", dependencies: ["BigWindow", "Detail", "WindowPages", "Fixture"], swiftSettings: tests),
        .testTarget(name: "ProcsPageTests", dependencies: ["ProcsPage", "Fixture"], swiftSettings: tests),
        .testTarget(name: "BodyPageTests", dependencies: ["BodyPage", "Fixture"], swiftSettings: tests),
        .testTarget(name: "WindowPagesTests", dependencies: ["WindowPages", "Fixture"], swiftSettings: tests),
    ],
    swiftLanguageModes: [.v6]
)
