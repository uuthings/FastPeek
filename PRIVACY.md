# 隐私说明

[English](#english)

FastPeek 没有账号，没有统计，不上传读数、历史和进程列表。以下按 0.1.1 版的代码逐项列出。

## 联网

第一次打开时，在欢迎窗口点击“完成”之前不联网。之后只有这几处：

| 用途 | 连接到 | 时间 | 关闭方法 |
| --- | --- | --- | --- |
| 检查更新 | `updates.uuthings.com` | 每次打开时，以及之后每 24 小时。点击“更新”才下载安装包 | 设置 › 关于 › 软件更新 › 不更新 |
| 延迟测试 | 默认按系统首选语言选择：中文为阿里云 223.5.5.5，其他语言为 Cloudflare 1.1.1.1。可改为谷歌 8.8.8.8 或自定义地址 | 平时 5–30 秒一次，默认 10 秒；查看网络读数时 1 秒一次 | 设置 › 读数，在“读取项目”中关闭“网络”；仅关闭测试时，将延迟测试服务器改为“自定义地址”并留空 |
| 公网 IP 查询 | `www.cloudflare.com`，无法连接时改用 `myip.ipip.net` | 默认只在点击查询时。可改为每小时或每天 | 保持“手动查询”且不点击 |
| 到路由器的延迟 | 本地网络中的路由器 | 允许“本地网络”权限后 | 在系统设置中关闭该权限 |

- 检查更新的请求带有 FastPeek 和更新组件 Sparkle 的版本号，以及系统的首选语言，不附带型号、系统版本等其他电脑信息。更新清单和安装包均验证签名。
- 延迟测试发送 ping，不含任何内容。自定义地址为域名时，系统会先查询 DNS。
- 公网 IP 查询带有系统的首选语言，不带软件名称，不保存 Cookie 和缓存，结果只保留在内存中。
- 与任何网络请求一样，对方服务器能看到当前的公网 IP。服务器的处理方式以对方的隐私政策为准。
- “关于”页中的官方网站、GitHub、反馈问题、隐私说明和许可证，点击后由浏览器打开。

## 权限

默认不需要任何系统权限。使用以下功能时才会询问，拒绝后其他功能不受影响：

| 权限 | 用途 |
| --- | --- |
| 定位 | 显示 Wi‑Fi 名称。系统将 Wi‑Fi 名称归为位置信息，FastPeek 不读取所在位置 |
| 本地网络 | 测量到路由器的延迟 |
| 通知 | 灵动岛、吸附球和菜单栏图标都看不到时，用系统通知发出提醒 |

不需要管理员密码、完全磁盘访问、录屏和辅助功能权限。“登录时打开”可在设置中关闭。

## 保存在本机的内容

| 内容 | 位置 |
| --- | --- |
| 历史：每分钟的读数，以及当时占用最高的软件名称和所在路径 | `~/Library/Application Support/FastPeek/history.sqlite`，以及同名的 `-wal`、`-shm` 文件。文件损坏时另存为 `history.sqlite.bad` |
| 压力测试记录 | `~/Library/Application Support/FastPeek/Stress/` |
| 设置、断网记录和提醒状态 | `~/Library/Preferences/com.uuthings.fastpeek.plist`、`com.uuthings.fastpeek.window.plist` |

- 历史默认保留 1 年，可在“设置 › 通用”中改为 30 天、3 个月、1–9999 天或一直保留，也可按类型分别设置。
- Wi‑Fi 名称、IP 地址和序列号不写入历史。序列号只在“本机信息”中点击后显示，“复制全部”不包含序列号。

## 删除

- 删除历史：设置 › 通用 › 删除数据，可按类型选择。
- 全部删除：退出 FastPeek，将软件移到废纸篓，再删除 `~/Library/Application Support/FastPeek/` 和上表中的两个设置文件。

## 联系

一般问题请提交 [Issue](https://github.com/uuthings/FastPeek/issues)，或发送邮件至 support@uuthings.com。Issue 是公开的，请勿附上私人信息。

---

## English

FastPeek has no account and no analytics. It does not upload readings, history, or process lists. This page describes version 0.1.1, item by item, based on its code.

### Network connections

The first time you open FastPeek, it stays offline until you click Done in the welcome window. After that, it connects only for the following:

| Purpose | Connects to | When | How to turn it off |
| --- | --- | --- | --- |
| Update check | `updates.uuthings.com` | Each time FastPeek opens, then every 24 hours. The installer is downloaded only when you choose to update | Settings › About › Software update › Never |
| Latency test | Chosen by your preferred system language: Alibaba DNS 223.5.5.5 for Chinese, Cloudflare 1.1.1.1 for other languages. You can switch to Google 8.8.8.8 or a custom address | Every 5–30 seconds, 10 by default; every second while you view network readings | Settings › Readings: turn off Network under Items to read. To stop only the test, set Latency test server to Custom and leave the address empty |
| Public IP lookup | `www.cloudflare.com`, or `myip.ipip.net` if that fails | Only when you click, by default. You can choose hourly or daily | Keep On click and don’t click it |
| Latency to your router | The router on your local network | After you allow Local Network access | Turn the permission off in System Settings |

- An update check sends the FastPeek version, the version of its update component Sparkle, and your preferred system language. It sends nothing else about your Mac, such as the model or macOS version. The feed and the installer are both verified by signature.
- The latency test sends pings with no content. If a custom address is a domain name, the system looks it up in DNS first.
- Public IP lookups include your preferred system language but not the app’s name. Cookies and caches are not kept, and the result stays in memory.
- As with any network request, the server can see your public IP address. Its handling of that is covered by its own privacy policy.
- Website, GitHub, Report a Problem, Privacy, and the license on the About page open in your browser when you click them.

### Permissions

FastPeek needs no system permissions by default. It asks only when you use the features below, and everything else works if you decline:

| Permission | Used for |
| --- | --- |
| Location | Showing the Wi‑Fi name, which macOS treats as location information. FastPeek does not read your location |
| Local Network | Measuring latency to your router |
| Notifications | Sending alerts when the island, the bubble, and the menu bar icon are all out of sight |

It does not need an administrator password, Full Disk Access, Screen Recording, or Accessibility. You can turn off Open at login in Settings.

### Data stored on your Mac

| Data | Location |
| --- | --- |
| History: readings for each minute, plus the names and paths of the apps that used the most | `~/Library/Application Support/FastPeek/history.sqlite`, with its `-wal` and `-shm` files. A damaged file is kept as `history.sqlite.bad` |
| Stress test records | `~/Library/Application Support/FastPeek/Stress/` |
| Settings, outage records, and alert status | `~/Library/Preferences/com.uuthings.fastpeek.plist` and `com.uuthings.fastpeek.window.plist` |

- History is kept for 1 year by default. In Settings › General you can choose 30 days, 3 months, 1–9999 days, or forever, and set each type separately.
- Wi‑Fi names, IP addresses, and serial numbers are not written to history. The serial number appears in About This Mac only after you click it, and copying all details leaves it out.

### Deleting your data

- To delete history, open Settings › General › Delete data and choose the types to delete.
- To delete everything, quit FastPeek, move the app to the Trash, then delete `~/Library/Application Support/FastPeek/` and the two settings files listed above.

### Contact

For general questions, open an [Issue](https://github.com/uuthings/FastPeek/issues) or email support@uuthings.com. Issues are public, so please leave out private information.
