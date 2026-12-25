<div align="center">

<img src="docs/assets/logo.svg" width="120" height="120" alt="AltLoad">

# AltLoad

**直接用你自己的 Apple ID 在 iPhone 上安装 AltStore、SideStore 和 LiveContainer。无需电脑，不共享证书。**

**支持 iOS 17.4 及更高版本，包括 iOS 27。** iOS 27 上无需电脑。更早的版本需要一个在电脑上制作一次的配对文件。

[![Latest release](https://img.shields.io/github/v/release/mirazbakis/AltLoad?label=release&style=for-the-badge)](https://github.com/mirazbakis/AltLoad/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/mirazbakis/AltLoad/total?style=for-the-badge)](https://github.com/mirazbakis/AltLoad/releases)
[![iOS](https://img.shields.io/badge/iOS-17.4%2B-blue?style=for-the-badge)](#系统要求)
[![Stars](https://img.shields.io/github/stars/mirazbakis/AltLoad?style=for-the-badge)](https://github.com/mirazbakis/AltLoad/stargazers)
[![Discord](https://img.shields.io/badge/JOIN-5865F2?logo=discord&logoColor=white&style=for-the-badge)](https://discord.gg/KZQFCpcrss)

[安装](https://altload.org/) · [下载 IPA](https://github.com/mirazbakis/AltLoad/releases/latest/download/AltLoad.ipa) · [添加源](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json) · [发布版本](https://github.com/mirazbakis/AltLoad/releases) · [Discord](https://discord.gg/KZQFCpcrss)

[English](README.md) · 简体中文 · [Русский](README.ru.md) · [Français](README.fr.md) · [한국어](README.ko.md) · [Türkçe](README.tr.md)

</div>

> [!CAUTION]
> **[altload.org](https://altload.org/) 和本仓库是仅有的官方来源。** AltLoad 免费，并会处理你的 Apple ID 密码和配对数据，所以来自其他地方的副本可能被修改以窃取它们。已经用过？请删除它，并在 [account.apple.com](https://account.apple.com) 修改你的 Apple ID 密码。

## 为什么选择 AltLoad

**一切都由你的 iPhone 完成。** 在一个应用中用你自己的证书完成配对、签名、安装、刷新和 JIT。

- **用你自己的证书，不用别人的。** 应用用你自己的 Apple ID 签名，免费或付费均可，因此没有人能一次性吊销所有人的应用
- **几秒完成刷新。** AltLoad 原地更新应用的描述文件，无需重新下载和安装，也能刷新它自己
- **任何应用，不只是商店。** 从“文件”、链接和源安装 IPA，还可以先更改名称、图标、插件等
- **看清你要安装什么。** AltLoad 会将应用与源中的说明进行比对，显示它可能使用的权限，还能让你查看内部
- **内置 JIT。** 轻点、Siri 或主屏幕即可启动，支持脚本
- **数据始终属于你。** 备份应用数据，或将应用从 iPhone 上移除，之后带着原来的数据装回来
- **完整的开发者门户。** 在 iPhone 上管理证书、App ID、设备、App 群组和描述文件
- **自动化。** 31 个快捷指令操作、自动刷新、提醒和小组件
- **出问题时有帮助。** 一个按钮检查整套设置，错误会附带含义说明和解决办法
- **也可以自己安装。** [altpair](https://github.com/mirazbakis/AltPair) 只需一条命令和你自己的 Apple ID，就能把 AltLoad 装到 iPhone 上，并逐步引导
- **45 种语言**，免费，无广告

## 功能简介

侧载通常需要一台为应用签名并每 7 天刷新一次的电脑，或者一个 Apple 随时可能吊销的共享证书。AltLoad 在 iPhone 上完成电脑的工作：它让手机与自身配对，用你自己的 Apple ID 为商店签名并安装，然后在同一台设备上充当 AltServer，让 AltStore 能够刷新。它可以使用免费的 Apple ID，你的密码只会发送给 Apple。

| | 使用电脑 | 使用共享证书 | 使用 AltLoad |
| :-- | :-- | :-- | :-- |
| 需要电脑 | 是，安装和每次刷新都需要 | 通常只在设置时需要 | iOS 27 上不需要。iOS 17.4 至 26 需要一个配对文件 |
| 可能被无预警吊销 | 否 | 是，由 Apple 或证书所有者吊销 | 否。证书属于你 |
| 每周刷新 | 电脑需与其处于同一网络 | 与你的 Apple ID 无关 | 在 iPhone 上完成 |
| JIT | 需要电脑端工具 | 不属于证书的功能 | 内置 |
| 费用 | 免费 Apple ID 即可 | 由运行证书的人决定 | 免费 |

## 系统要求

无需电脑使用 AltLoad 需要 iOS 27 或更高版本。iOS 17.4 至 26 导入配对文件后也可使用。

| iOS | 安装与签名 | 配对 |
| :-- | :-- | :-- |
| **27 及更高版本** | 支持 | 在 iPhone 上完成，无需电脑 |
| **26.4 至 26.x** | 支持 | 导入一次性在电脑上用 [iloader](https://github.com/nab138/iloader) 或 [idevice_pair](https://github.com/jkcoxson/idevice_pair) 制作的远程配对文件 |
| **17.4 至 26.3** | 支持 | 导入一次性在电脑上用上述任一工具制作的配对文件 |
| **17.3 及更早版本** | 不支持 | 不支持 |

你还需要：

- 开启[开发者模式](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
- App Store 中的 [WireGuard](https://apps.apple.com/app/wireguard/id1441195209)。AltLoad 会为你添加其中的“AltLoad”隧道
- 所有安装方式都需要的 **AltLoad DNS** 配置描述文件
- 一个 Apple ID。使用免费 Apple ID 时，应用有效期为 7 天

## 安装

**1. 获取 AltLoad。** 选择一种方式：

| 方式 | 适用场景 | 做法 |
| :-- | :-- | :-- |
| **Apple ID 安装**（推荐） | 使用你自己的 Apple ID 签名，无需电脑，也无需 DNS 描述文件 | 安装三款免费的 App Store 应用，并按照 [altload.org](https://altload.org/) 上的步骤操作。参见 [AltPair](https://github.com/mirazbakis/AltPair) |
| **直接安装** | 最快的方式。使用共享证书，因此可能被吊销 | 在 Safari 中打开 [altload.org](https://altload.org/)，接受条款，添加 DNS 描述文件，然后点按已签名的安装 |
| **AltStore 或 SideStore** | 你已经在使用其中之一 | [添加源](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json)并在那里获取更新 |
| **你自己的签名工具** | 你自己为 IPA 签名 | 从[发布版本](https://github.com/mirazbakis/AltLoad/releases)下载 `AltLoad.ipa` |

**2. 配对你的 iPhone。** 在 AltLoad 中打开 **工具 › 配对**，然后前往 **设置 › 隐私与安全性 › 开发者模式 › 与 AltLoad 配对**，输入验证码。

**3. 安装商店。** 在 WireGuard 中打开 AltLoad 隧道（AltLoad 会在 **设置 › VPN** 或“安装”标签页的 VPN 步骤中添加它），在 **安装** 标签页中选择一个商店并登录。

**4. 安装更多应用（可选）。** 在“安装”标签页的 **+** 菜单中，打开 **源** 添加源并安装其中的应用，或选择 **来自“文件”的 IPA** 安装你已有的 IPA。参见 [Sources](docs/SOURCES.md)（英文）。

## 功能

### 安装
- **商店：** AltStore Classic 与 Beta、SideStore 以及 SideStore + LiveContainer，可选稳定版或每夜版。还有 Husk、UTM、MeloNX 和 Madeira
- **你自己的 IPA：** 来自“文件”、链接或其他应用的共享菜单。它们会自动获得提高内存上限
- **源：** 添加 AltStore、ESign、Scarlet 以及普通的应用列表。应用页面包含截图、权限、更新说明和旧版本
- **新闻：** 在一个页面查看各个源发布的消息
- **安装前检查：** 将大小、版本、Bundle ID 和 SHA-256 与源进行比对，并查看应用可能请求的权限
- **队列：** 选择多个应用，依次安装
- **朋友的 iPhone：** 在 iOS 27 上与另一台 iPhone 配对，用你的手机给它安装

### 自定义
- **改成你想要的样子：** 更改 IPA 的名称、图标、Bundle ID、版本、Info.plist 和权限，或强制开启或关闭 Liquid Glass
- **插件：** 添加 `.dylib`、`.deb` 和 `.zip` 插件，并去掉不需要的部分
- **查看内部：** IPA 的文件、Info.plist、权限和库
- **导出：** 将修改后或签名后的应用保存为 IPA

### 刷新
- **原地续期：** 几秒换上新的描述文件，无需重新安装
- **AltLoad 也一样：** 用你自己的 Apple ID 签名后，它会像其他应用一样刷新和更新自己
- **自动刷新：** 在应用过期前续期，并为被吊销的应用重新签名，前提是已开启隧道且已保存密码
- **全部刷新**、刷新历史，以及应用过期前的提醒
- **小组件：** 在主屏幕和锁定屏幕上显示应用剩余天数。适用于用你自己的 Apple ID 签名的 AltLoad
- **iPhone 上的 AltServer：** AltStore 像查找电脑一样查找 AltLoad

### 你的应用及其数据
- **App 数据备份：** 保存应用数据、恢复数据，或以 `.zip` 形式转移
- **停用与激活：** 腾出免费 Apple ID 的 3 个名额之一，之后可带着数据把应用装回来
- **配对文件：** 将此 iPhone 的配对文件放入 SideStore、StikDebug 及其他应用中

### 签名与你的 Apple ID
- **开发者门户：** 查看并管理证书、App ID、设备、App 群组和描述文件
- **多个 Apple ID 和团队：** 每个应用都会记住签名它的那一个
- **你已有的证书：** 使用 SideStore、AltStore 或电脑工具的证书签名，而不是吊销它
- **导出：**受密码保护的 `.p12` 和你的 `.mobileprovision`
- **权限：** 按应用设置功能，提供模拟器和网络工具的预设

### JIT、位置和快捷指令
- **JIT：** 可从“工具”、快捷指令、Siri、主屏幕或链接启动，包括 `stikjit://`。可固定常用应用并运行脚本
- **位置：** 模拟某个地点、保存收藏、规划前往图钉的路线，并播放来自 GPX、KML、GeoJSON、CSV 和文本文件的路线
- **快捷指令：** 刷新、安装、设置位置、检查 VPN、放置配对文件、修复 SideStore 登录等
- **链接：** `altload://install?url=…`、`altload://source?url=…`、`altload://refresh`、`altload://portal`、`altload://jit` 等

### 设置与帮助
- **在 iPhone 上配对：** 在 iOS 27 上，输入灵动岛显示的验证码即可。无需电脑
- **修复连接：** 检查网络、VPN、配对、开发者模式、Apple ID 和 anisette 服务器，并帮助修复问题
- **错误帮助和连接详情：** 错误是什么意思，以及 AltLoad 在你的网络上看到了什么
- **移动数据（测试版）：** 没有 Wi-Fi 时，通过飞行模式或两个快捷指令连接
- **备份与恢复：** 将设置和源保存到文件，不含密码和密钥。单独的加锁账户文件可将你的 Apple ID 转移到另一台 iPhone
- **日志：** 拷贝报告，或打开一个已填好内容的 GitHub 问题反馈。邮箱会被遮蔽，密码从不记录

**语言：** 阿拉伯语、孟加拉语、中文（简体和繁体）、荷兰语、英语、法语、德语、希腊语、印地语、印度尼西亚语、意大利语、日语、韩语、波兰语、葡萄牙语（巴西）、罗马尼亚语、俄语、西班牙语、瑞典语、泰米尔语、泰语、土耳其语、乌克兰语、越南语、马来语、波斯语、希伯来语、乌尔都语、菲律宾语、阿塞拜疆语、哈萨克语、泰卢固语、马拉地语、乌兹别克语、古吉拉特语、丹麦语、挪威语、芬兰语、冰岛语、捷克语、匈牙利语、卡纳达语、马拉雅拉姆语和斯瓦希里语。

## 故障排除

出现问题时，打开 **设置 › 日志** 并点按 **拷贝**，或在错误页面点按 **拷贝日志**。然后将其粘贴到[问题反馈](https://github.com/mirazbakis/AltLoad/issues)中。下面是最常见的问题，完整列表见 [Troubleshooting](docs/TROUBLESHOOTING.md)（英文）。

<details>
<summary><b>“无法连接到此 iPhone”或“连接被拒绝”</b></summary>
<br>

必须在 WireGuard 中打开 AltLoad 隧道，开启开发者模式，并且已在 **工具 › 配对** 中与此 iPhone 配对。如果 AltLoad 请求访问，请允许本地网络访问。关闭其他 VPN 或代理应用。如果仍然失败，请在 WireGuard 中关闭再重新打开 AltLoad，或重新配对。
</details>

<details>
<summary><b>“Couldn't open a tunnel to this device”</b></summary>
<br>

配对服务已响应，但之后的连接卡住了。在 WireGuard 中关闭再打开 AltLoad，等几秒后重试。
</details>

<details>
<summary><b>登录失败</b></summary>
<br>

将 **设置 › Anisette** 保持为 **自动**。如果仍然无法登录，请点按 **重置 Anisette 数据**，几分钟后再试。如果 AltLoad 提示 Apple 的登录服务器繁忙（503），请等待约 10 分钟：AltLoad 会在这段时间内暂停登录。如果 AltLoad 提示登录已暂停，请等待它显示的时间。
</details>

<details>
<summary><b>“可用 App ID 不足”</b></summary>
<br>

免费 Apple ID 每周只能创建 10 个 App ID，而每个 App 扩展通常都需要一个。安装前，请将 **App 扩展** 设置为 **保留，使用主描述文件** 或 **移除扩展**。
</details>

<details>
<summary><b>“已达到证书上限”</b></summary>
<br>

免费 Apple ID 只能获得少量开发证书。如果你有来自 SideStore 或其他工具的证书，请点按 **使用我已有的证书**，用它签名而无需吊销任何证书。否则 AltLoad 会询问你要吊销哪一个。用它在其他地方签名的应用会停止打开，直到重新签名。
</details>

<details>
<summary><b>商店无法下载</b></summary>
<br>

如果某个商店的所有源都无法访问，请通过其他途径获取它的 IPA，然后在“安装”标签页的 **+** 菜单中使用 **来自“文件”的 IPA**。
</details>

## 文档

指南为英文。

| 指南 | 内容 |
| :-- | :-- |
| [FAQ](docs/FAQ.md) | 密码、限制、证书撤销，以及 AltLoad 与 AltStore 和 SideStore 的区别 |
| [Sources](docs/SOURCES.md) | 添加源、更新，以及 AltLoad 读取的源字段 |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | 各种错误及解决方法 |
| [工作原理](docs/HOW-IT-WORKS.md) | 配对、隧道、签名和安装的每一步 |
| [altpair](https://github.com/mirazbakis/AltPair) | 无需电脑，用你的 Apple ID 安装 AltLoad |
| [Contributing](CONTRIBUTING.md) | 构建、项目结构和 pull request |

## 构建

你需要 Xcode、安装了 `aarch64-apple-ios` 和 `aarch64-apple-ios-sim` 目标的 Rust，以及 XcodeGen。

```sh
make test   # 核心与 altpair 的 Rust 测试
make ipa    # 生成 build/AltLoad.ipa，采用与发布版本相同的 ad-hoc 签名
make sim    # 构建模拟器版本
```

提交 pull request 前请先阅读 [Contributing](CONTRIBUTING.md)。

| 路径 | 内容 |
| :-- | :-- |
| `ios/` | SwiftUI 应用、实时活动扩展和翻译 |
| `core/` | 用于配对、设备隧道、登录、签名和安装的 Rust 核心 |
| `altpair/` | AltLoad 自带的工具，用于在无需电脑的情况下使用你的 Apple ID 安装它。参见其 [README](https://github.com/mirazbakis/AltPair) |
| `site/` | GitHub Pages 上的安装页面 |
| `signing/` | 已签名安装所用的脚本和证书包 |
| `docs/` | 指南、[工作原理](docs/HOW-IT-WORKS.md)和发布说明 |

## 许可证

AltLoad 是基于自定义 MIT 许可证的开源软件。你可以阅读、修改、为自己构建它，并在非商业项目中复用其部分内容，但须注明 *"Based on AltLoad by mirazbakis"*。构建版本只能通过本仓库和官方网站分发。参见 [LICENSE.md](LICENSE.md)。

按照 [SECURITY.md](SECURITY.md) 中的说明报告安全问题。使用 AltLoad 即表示你同意[服务条款](https://altload.org/terms.html)。AltLoad 与 Apple 以及它安装的任何应用均无关联。

有关 AltLoad 所依赖的项目，请参见 [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md)；有关许可证，请参见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
