# 图标和示例数据

这里保存软件图标、界面小图标和示例数据的来源，以及将它们写入工程的脚本。界面规则见[设计要求](../docs/04-设计要求.md)。

| 位置 | 内容 |
| --- | --- |
| `icon/` | 软件图标中的喜鹊，浅底版和深底版 |
| `glyphs.json` | 界面小图标，每个画在 24×24 的格子中，为 SVG 的 path、circle 和 rect |
| `sample/` | 示例数据：`data.js` 为三种状态的读数和进程，`past.js` 为最近一年的历史 |
| `tools/` | 生成脚本 |

## 软件图标

FastPeek 的名称和图标用于标识本软件。Apache License 2.0 不授予商标权，修改后另行发布的版本请使用其他名称和图标。

```bash
swift -O design/tools/app-icon.swift
```

将 `icon/` 中的两张图缩小并压缩，写入 `App/Icon/AppIcon.icon/Assets/`。底色和叠放方式在 `App/Icon/AppIcon.icon/icon.json` 中，编译由 `Scripts/icon.sh` 完成。更换原图的方法见脚本开头。图片更改后，需人工查看，并更新 `Scripts/repo/images.json`。

## 界面小图标

```bash
node design/tools/export-glyphs.mjs
```

从 `glyphs.json` 生成 `Packages/FastPeekKit/Sources/Kit/GlyphPaths.swift`。生成的文件不手动修改。

## 示例数据

```bash
node design/tools/export-fixture.mjs
```

从 `sample/` 生成 `Packages/FastPeekKit/Sources/Fixture/Resources/fixture.json`，供预览程序、测试和 README 中的截图使用。

- 大窗口的预览程序 `preview-window` 直接读取 `sample/`，生成历史页使用的示例历史。
- 三种状态：平时，编译的同时导出视频，以及电量低、磁盘和内存不足。
- 进程使用常见的软件名称，数字为编写的示例，不是任何人的真实记录。
- IP 地址只使用文档专用的地址段。

两个脚本需要 Node.js，不需要安装其他依赖。后面加上文件名可存到指定位置，不改动工程中的文件。
