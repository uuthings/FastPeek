<p align="center"><img src="assets/icon.png" width="128" height="128" alt="FastPeek 图标"></p>

<h1 align="center">FastPeek</h1>

<p align="center">轻快的 Mac 监视器。平时只占一个菜单栏图标，点开即可查看 CPU、GPU、温度、内存、磁盘、网络和电池。</p>

<p align="center">简体中文 · <a href="README.en.md">English</a></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/panel-dark.png">
    <img src="assets/panel-light.png" width="420" alt="FastPeek 面板">
  </picture>
</p>

## 功能

- 菜单栏图标和面板显示 CPU、GPU、温度、内存、磁盘、网络和电池
- 可启用灵动岛和吸附球，吸附在屏幕任意一边，并选择平时显示的读数
- 历史曲线和峰值，记录默认保留一年，可查看当时占用最高的软件
- 按 CPU、内存、GPU、网速、耗电等排列进程，可直接退出
- 温度过高、空间不足、网络断开等情况可发出提醒
- 压力测试给出分数，可与历史结果对比

![灵动岛和吸附球](assets/island.png)

![历史](assets/history.png)

截图均为示例数据。完整列表见[功能清单](docs/01-功能清单.md)。

## 下载

[下载 FastPeek 0.1.1](https://updates.uuthings.com/fastpeek/macos/releases/0.1.1-3/FastPeek-0.1.1-macOS-arm64.dmg)，或前往 [GitHub Releases](https://github.com/uuthings/FastPeek/releases)。

- 需要苹果芯片的 Mac，macOS 14 或更新版本，不支持 Intel。
- 目前只在 M2 Max、macOS 27 上实测，其他机型和系统尚未实测。
- 打开 DMG，将 FastPeek 拖入“应用程序”。安装包已签名，并经苹果公证。
- 默认自动检查更新，点击后才下载安装。可在“设置 › 关于”中改为“不更新”。

安装、校验、更新和卸载的详细步骤见[安装与更新](docs/安装与更新.md)。

## 占用

安装包约 2 MB。只开菜单栏图标时，后台约占 19 MB 内存，CPU 约为单个核的 1%（M2 Max，macOS 27.0，2026 年 12 月 30 日实测）。

## 权限与隐私

- 默认不需要任何系统权限，不需要管理员密码。
- 读数和历史只保存在本机。没有账号，没有统计，不上传。
- 会联网的只有检查更新、延迟测试和公网 IP 查询，均可关闭。

逐项说明见[隐私说明](PRIVACY.md)。

## 编译

需要苹果芯片、Xcode 27 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```bash
Scripts/build.sh
```

首次编译会从 Sparkle 的 GitHub 发布页下载约 10 MB，并核对校验值。默认生成调试版，设置和历史与正式版分开存放。没有开发者证书也可以编译。代码结构见[技术方案](docs/02-技术方案.md)，全部文档见 [docs](docs/README.md)。

## 反馈

问题和建议请提交 [Issue](https://github.com/uuthings/FastPeek/issues)，中英文均可。请勿附上序列号、IP 地址和完整的进程列表。安全问题请按[安全说明](SECURITY.md)私下报告。

本仓库不接受 Pull Request。

## 许可

FastPeek 使用 [Apache License 2.0](LICENSE)。更新功能使用 [Sparkle](https://sparkle-project.org)，传感器名称表来自 [Stats](https://github.com/exelban/stats)，两者均为 MIT 许可，见[第三方声明](THIRD_PARTY_NOTICES.md)。

FastPeek 与苹果公司无关。Mac、macOS 是苹果公司的商标。
