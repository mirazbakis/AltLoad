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

**[AltLoad 的功能](#altload-的功能) · [系统要求](#系统要求) · [获取 AltLoad](#获取-altload) · [入门](#入门) · [使用 AltLoad](#使用-altload) · [隐私](#你的-apple-id-与隐私) · [帮助](#出现问题时) · [构建](#面向开发者)**

[English](README.md) · 简体中文 · [Русский](README.ru.md) · [Français](README.fr.md) · [한국어](README.ko.md) · [Türkçe](README.tr.md)

</div>

> [!CAUTION]
> **[altload.org](https://altload.org/) 和本仓库是仅有的官方来源。** AltLoad 免费，并会处理你的 Apple ID 密码和配对数据，所以来自其他地方的副本可能被修改以窃取它们。已经用过？请删除它，并在 [account.apple.com](https://account.apple.com) 修改你的 Apple ID 密码。

## 只需要你的 iPhone

**只需配对一次、登录一次，之后 AltLoad 会自动处理。** 它用你自己的 Apple ID 为应用签名、安装应用，并能在应用过期前自动续期。无需数据线，无需等待电脑，也不会出现一夜之间失效的证书。

<table>
<tr>
<td width="25%" align="center"><b>0</b><br><sub>iOS 27 上所需的电脑数量</sub></td>
<td width="25%" align="center"><b>数秒</b><br><sub>即可刷新一个应用，无需重新安装</sub></td>
<td width="25%" align="center"><b>31</b><br><sub>快捷指令操作，轻松实现自动化</sub></td>
<td width="25%" align="center"><b>80</b><br><sub>支持的语言</sub></td>
</tr>
</table>

- **也为你的朋友。** 在你的 iPhone 上为朋友的 iPhone 安装应用，对方同样无需电脑
- **免费 Apple ID 即可使用。** 付费 Apple ID 同样适用，应用的有效期也长得多
- **兼容 AltStore。** AltLoad 同时也是 AltServer，因此 AltStore 无需电脑即可刷新
- **免费，无广告。** 你的密码只会发送给 Apple

## AltLoad 的功能

<table>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/install.svg" width="56" alt=""><br><b>安装任何应用</b><br><sub>商店、模拟器、源、链接和你自己的 IPA，可逐个安装，也可排队安装</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/friend.svg" width="56" alt=""><br><b>朋友的 iPhone 也能装</b><br><sub>在 iOS 27 上与朋友的 iPhone 配对，直接从你的 iPhone 为其安装商店或 IPA</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/refresh.svg" width="56" alt=""><br><b>数秒完成刷新</b><br><sub>原地更换新描述文件，无需重新安装。应用过期前自动完成</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/signing.svg" width="56" alt=""><br><b>你自己的证书</b><br><sub>使用你的 Apple ID 签名，免费或付费均可。其他人无法为所有人一并吊销</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/customize.svg" width="56" alt=""><br><b>按你的喜好定制</b><br><sub>名称、图标、插件、Bundle ID、权限等，每次更新都会保留</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/jit.svg" width="56" alt=""><br><b>内置 JIT</b><br><sub>轻点一下、通过 Siri 或主屏幕启动，支持脚本和 LiveContainer</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/data.svg" width="56" alt=""><br><b>保留你的数据</b><br><sub>备份应用，或将应用从 iPhone 移除后，再原样装回</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/location.svg" width="56" alt=""><br><b>设置位置</b><br><sub>地点、多站点路线，以及 GPX、KML 或 GeoJSON 文件</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/history.svg" width="56" alt=""><br><b>回退到旧版本</b><br><sub>只要 AltLoad 或某个源仍保有，你安装过的每个版本都可一键找回</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/shortcuts.svg" width="56" alt=""><br><b>自动化操作</b><br><sub>31 个快捷指令操作、Siri、链接、小组件和提醒</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/help.svg" width="56" alt=""><br><b>了解出了什么问题</b><br><sub>一键检查设置，崩溃报告会用简明的语言说明应用为何关闭</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/logs.svg" width="56" alt=""><br><b>实时查看应用</b><br><sub>使用应用时查看它写入的日志，然后筛选并分享</sub></td>
</tr>
</table>

所有功能都列在 [全部功能](#全部功能) 中。

## 系统要求

| iOS | 是否可用 | 配对 |
| :-- | :-- | :-- |
| **27 及更高版本** | 是 | 在 iPhone 上完成，无需电脑 |
| **26.4 至 26.x** | 是 | 导入在电脑上用 [iloader](https://github.com/nab138/iloader) 或 [idevice_pair](https://github.com/jkcoxson/idevice_pair) 一次性生成的远程配对文件 |
| **17.4 至 26.3** | 是 | 导入在电脑上用任一工具一次性生成的配对文件 |
| **17.3 及更早版本** | 否 | 不支持 |

你还需要：

- **一个 Apple ID。** 使用免费 Apple ID 时，应用有效期为 7 天，且同时最多 3 个。使用付费开发者账户时，有效期为一年
- **开发者模式，** 在 **设置 › 隐私与安全性 › 开发者模式** 中开启
- App Store 中的 **[WireGuard](https://apps.apple.com/app/wireguard/id1441195209)**。它运行“AltLoad”隧道，使 iPhone 能连接到自身。[为何需要](docs/FAQ.md#why-does-it-need-wireguard)
- **AltLoad DNS 描述文件，** 所有安装方式都需要。可在 [altload.org](https://altload.org/) 获取

## 获取 AltLoad

选择一种方式。无论选哪种，之后 AltLoad 安装的应用都会使用你自己的 Apple ID 签名。

| 方式 | 适用场景 | 做法 |
| :-- | :-- | :-- |
| **[Apple ID 安装](https://altload.org/altpair/)** | 从一开始就使用你自己的证书，iOS 27 及更高版本 | [altpair](https://github.com/mirazbakis/AltPair) 在免费的 a-Shell mini 应用中运行，并在你的 iPhone 上为 AltLoad 签名 |
| **[直接安装](https://altload.org/direct)** | 最快上手 | 在 Safari 中打开页面，添加 DNS 描述文件，然后点按安装。它使用共享证书，因此可能被撤销 |
| **[AltStore 或 SideStore](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json)** | 你已在使用其中之一 | 添加源，并在那里获取更新 |
| **[你自己的签名工具](https://github.com/mirazbakis/AltLoad/releases/latest)** | 你自己签名 IPA | 从最新版本下载 `AltLoad.ipa` |

如果 AltLoad 无法打开，请在 **设置 › 通用 › VPN 与设备管理** 中信任其开发者。

## 入门

**1. 配对你的 iPhone。** 只需做一次。如果你使用了 Apple ID 安装，则已经完成。

- **iOS 27 及更高版本：** 在 AltLoad 中打开 **工具 › 配对**，然后前往 **设置 › 隐私与安全性 › 开发者模式 › Pair with AltLoad** 并输入代码
- **iOS 17.4 至 26：** 在 **工具 › 配对** 中点按 **导入配对文件**，并选择你在电脑上生成的文件

**2. 开启隧道。** AltLoad 会通过 **设置 › VPN** 或安装标签页中的 VPN 步骤将其添加到 WireGuard。在 WireGuard 中打开 **AltLoad**。

**3. 安装商店。** 在 **安装** 标签页中选择一个，并用你的 Apple ID 登录。

**4. 添加更多应用。** 安装标签页的 **+** 菜单中有 **来自“文件”的 IPA**、**来自链接的 IPA** 和 **源**。

## 使用 AltLoad

### 避免应用过期

开启自动刷新后，AltLoad 会在应用过期前为其续期。它需要隧道已开启且你的密码已保存。刷新通常只是替换描述文件，因此只需几秒，数据也会保留。你也可以使用 **全部刷新**、快捷指令，或者 AltStore，它会像查找电脑一样找到 AltLoad。

### 安装到朋友的 iPhone

你朋友的 iPhone 需要 iOS 27 并开启开发者模式，并且与你连接同一 Wi-Fi 或你的个人热点。

1. 打开 **工具 › 另一台 iPhone**，点按 **配对另一台 iPhone**。
2. 在另一台 iPhone 上，打开 **设置 › 隐私与安全性 › 开发者模式**，点按 **Pair with AltLoad**。输入你的 iPhone 显示的代码。
3. 用 Apple ID 登录，选择一个商店或 IPA，然后安装。

### 开启 JIT

打开 **工具 › JIT** 并选择应用。Siri、快捷指令、主屏幕快捷方式和链接也能做到。LiveContainer 中的应用同样可用。

### 用快捷指令自动化

AltLoad 有 31 个操作。主要操作如下：

| 用于 | 操作 |
| :-- | :-- |
| **应用** | 全部刷新 App、刷新 App、获取 App、获取剩余天数 |
| **安装** | 安装商店、安装 IPA、从链接安装 IPA、添加源 |
| **JIT** | 启用 JIT、使用 JIT 打开 App |
| **位置** | 设置位置、前往已保存的地点、前往某地、播放路线、重置位置 |
| **设置** | 打开 AltLoad VPN、AltLoad VPN 是否已打开、放置配对文件、修复 SideStore 登录 |

Siri 能通过语音识别其中几个，例如 *"Refresh my apps with AltLoad"* 和 *"Reset my location with AltLoad"*。

### 从链接打开 AltLoad

| 链接 | 作用 |
| :-- | :-- |
| `altload://install?url=…` | 在下载前显示 IPA 以供检查 |
| `altload://source?url=…` | 提供添加源的选项 |
| `altload://enable-jit?bundle-id=…` | 请求为某个应用开启 JIT。`stikjit://enable-jit` 链接同样可用 |
| `altload://refresh` | 立即开始刷新 |
| `altload://pair`, `jit`, `location`, `certificates`, `portal`, `app-ids`, `apps` | 打开对应的工具 |

请对放在 `url=` 后面的地址进行百分号编码。

## 全部功能

<details>
<summary><img src="docs/assets/icons/install.svg" width="20" align="top" alt=""> <b>安装</b></summary>
<br>

- **商店：** AltStore Classic 与 Beta、SideStore 以及 SideStore + LiveContainer，可选稳定版或每夜版。另有 Husk、UTM、MeloNX 和 Madeira
- **你自己的 IPA：** 来自“文件”、链接或其他应用的共享菜单。它们会自动获得提高内存上限
- **源：** 添加 AltStore、ESign、Scarlet 以及普通应用列表。应用页面包含截图、权限、更新说明和旧版本
- **新闻：** 在一个页面查看你的源发布的内容
- **安装前检查：** 将大小、版本、Bundle ID 和 SHA-256 与源进行比对，并显示应用可能请求的权限
- **历史记录：** 你安装过的每个版本，以及返回它的方式
- **队列：** 选择多个应用，依次安装
- **朋友的 iPhone：** 在 iOS 27 上与另一部 iPhone 配对，并从你的 iPhone 为其安装商店或你自己的 IPA
- **在灵动岛中：** 显示安装进度，以及何时需要你操作。你使用其他应用时也会继续进行
- **提前告知无法运行的情况：** 需要更新 iOS 或更多空间的应用，会在签名前停止

</details>

<details>
<summary><img src="docs/assets/icons/customize.svg" width="20" align="top" alt=""> <b>自定义</b></summary>
<br>

- **按你的喜好定制：** 更改 IPA 的名称、图标、Bundle ID、版本、Info.plist 和权限，或强制开启或关闭 Liquid Glass
- **插件：** 添加 `.dylib`、`.deb` 和 `.zip` 插件、框架与扩展，并去掉不需要的部分
- **URL 方案：** 添加你自己的方案，以区分同一应用的两个副本
- **查看内部：** IPA 的文件、Info.plist、权限和库
- **导出：** 将修改后或签名后的应用保存为 IPA
- **商店同样适用：** SideStore、AltStore 等会在每次更新时保留你的更改

</details>

<details>
<summary><img src="docs/assets/icons/refresh.svg" width="20" align="top" alt=""> <b>刷新</b></summary>
<br>

- **原地续期：** 几秒钟换上新的描述文件，无需重新安装
- **AltLoad 也是：** 用你的 Apple ID 签名后，它会像其他应用一样自行刷新和更新
- **自动刷新：** 在应用过期前续期，并为被吊销的应用重新签名，前提是已开启隧道并保存了密码
- **备注：** 为应用写一句说明，显示在应用名称下方
- **每个应用的进度**，在刷新时直接显示在列表中
- **跳过不需要的更新**，直到出现更新的版本
- **全部刷新、全部更新**、刷新历史，以及应用过期前或有更新时的通知
- **小组件：** 在主屏幕和锁定屏幕上显示应用剩余天数。适用于用你的 Apple ID 签名的 AltLoad
- **iPhone 上的 AltServer：** AltStore 像查找电脑一样查找 AltLoad

</details>

<details>
<summary><img src="docs/assets/icons/data.svg" width="20" align="top" alt=""> <b>你的应用及其数据</b></summary>
<br>

- **应用数据备份：** 保存应用数据、恢复数据，或以 `.zip` 形式迁移
- **停用与激活：** 腾出免费 Apple ID 的 3 个名额之一，之后可带着数据把应用装回来
- **配对文件：** 将此 iPhone 的配对文件放入 SideStore、StikDebug 及其他应用

</details>

<details>
<summary><img src="docs/assets/icons/signing.svg" width="20" align="top" alt=""> <b>签名与你的 Apple ID</b></summary>
<br>

- **开发者门户：** 查看并管理证书、App ID、设备、App 群组和描述文件
- **多个 Apple ID 与团队：** 每个应用都会记住签名它的那一个
- **你已有的证书：** 使用 SideStore、AltStore 或电脑工具中的证书签名，无需吊销
- **导出：** 受密码保护的 `.p12` 和你的 `.mobileprovision`
- **权限：** 为每个应用设置功能，并提供模拟器和网络工具的预设

</details>

<details>
<summary><img src="docs/assets/icons/jit.svg" width="20" align="top" alt=""> <b>JIT、位置与快捷指令</b></summary>
<br>

- **JIT：** 可从“工具”、快捷指令、Siri、主屏幕或链接启动，包括 `stikjit://`。LiveContainer 再次打开自身时会跟随。可固定应用并运行脚本
- **位置：** 模拟某个地点、保存收藏、规划多站点路线、暂停、选择结束方式，并播放来自 GPX、KML、GeoJSON、CSV 和文本文件的路线。可在一段时间后自动停止
- **快捷指令：** 刷新、安装、设置位置、检查 VPN、放置配对文件、修复 SideStore 登录等
- **链接：** `altload://install?url=…`、`altload://source?url=…`、`altload://refresh`、`altload://portal`、`altload://jit` 等

</details>

<details>
<summary><img src="docs/assets/icons/help.svg" width="20" align="top" alt=""> <b>设置与帮助</b></summary>
<br>

- **在 iPhone 上配对：** 在 iOS 27 上，输入灵动岛中显示的代码即可。无需电脑
- **修复连接：** 检查网络、VPN、配对、开发者模式、Apple ID 和 anisette 服务器，并帮助修复存在的问题
- **实时日志：** 应用运行时写入的内容，可针对单个或所有应用
- **此 iPhone：** 电池健康度与充电次数、可用空间和重新启动
- **家中无需 VPN：** 适用于已设置为将 10.7.0.1 回传至 iPhone 的路由器
- **崩溃报告：** 你的哪些应用崩溃了、用简明语言说明原因，以及可分享给开发者的报告
- **错误帮助与连接详情：** 错误的含义，以及 AltLoad 在你的网络中看到的内容
- **无需 VPN（测试版）：** 仅适用于在电脑上制作的配对文件，例如使用 iloader 制作的。AltLoad 随后会自动通过 Wi-Fi 或个人热点连接。如果你是在 AltLoad 中自行配对的，仍然需要 VPN
- **服务器状态：** 当前有哪些 anisette 服务器响应，以及响应速度
- **外观：** AltLoad 的颜色和声音
- **移动数据（测试版）：** 没有 Wi-Fi 时，通过飞行模式或两个快捷指令连接
- **备份与恢复：** 将设置和源保存到文件中；只有在你开启该选项时才包含 Apple ID 密码，文件使用你选择的密码加锁。单独的加锁账户文件可将你的 Apple ID 转移到另一台 iPhone
- **日志：** 复制报告，或打开一个已填好内容的 GitHub 问题。邮箱会被遮蔽，密码从不记录在日志中

</details>

## 你的 Apple ID 与隐私

- **你的密码只发送给 Apple。** 如果你保存它，它会留在此 iPhone 的钥匙串中
- **anisette 服务器永远看不到它。** 该服务器只提供 Apple 登录所需的数据
- **AltStore 和 SideStore 可以在你的 iPhone 上替你登录。** 如果你更希望自己操作，安装时可关闭此选项
- **没有分析功能，也没有 AltLoad 账户。** 日志保留在你的 iPhone 上，直到你分享它们；电子邮件会被遮盖，密码从不被记录
- **代码是公开的，** 因此任何人都可以核查这一切

这适用于来自 **altload.org** 和本仓库的版本。对于来自其他任何地方的副本，没有人能作出此保证。

## 出现问题时

1. 运行 **设置 › 修复连接**。它会检查安装所需的一切，并说明如何修复出现的问题。
2. 在下方或完整的 [故障排除](docs/TROUBLESHOOTING.md) 指南中查找你的错误。
3. 仍然无法解决？在 **设置 › 日志** 中点按 **拷贝**，或在错误界面点按 **拷贝日志**，然后粘贴到 [问题反馈](https://github.com/mirazbakis/AltLoad/issues) 中。你也可以在 [Discord](https://discord.gg/KZQFCpcrss) 上提问。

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

将 **设置 › Anisette** 保持为 **自动**。如果仍然无法登录，请点按 **重置 Anisette 数据**，几分钟后再试。如果 AltLoad 提示 Apple 的登录服务器繁忙（503），请等待约 10 分钟。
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

## 面向开发者

你需要 Xcode、安装了 `aarch64-apple-ios` 和 `aarch64-apple-ios-sim` 目标的 Rust，以及 XcodeGen。

```sh
make test   # 核心与 altpair 的 Rust 测试
make ipa    # 生成 build/AltLoad.ipa，采用与发布版本相同的 ad-hoc 签名
make sim    # 构建模拟器版本
```

| 路径 | 内容 |
| :-- | :-- |
| `ios/` | SwiftUI 应用、实时活动扩展和翻译 |
| `core/` | 用于配对、设备隧道、登录、签名和安装的 Rust 核心 |
| `altpair/` | AltLoad 自带的工具，用于在无需电脑的情况下使用你的 Apple ID 安装它。参见其 [README](https://github.com/mirazbakis/AltPair) |
| `site/` | GitHub Pages 上的安装页面 |
| `signing/` | 已签名安装所用的脚本和证书包 |
| `docs/` | 指南、[工作原理](docs/HOW-IT-WORKS.md)和发布说明 |

欢迎提交 Issue 和 Pull Request。提交 Pull Request 前请阅读 [贡献指南](CONTRIBUTING.md)，安全问题请按 [SECURITY.md](SECURITY.md) 中的说明报告。

## 许可证

AltLoad 是基于自定义 MIT 许可证的开源软件。你可以阅读、修改、为自己构建它，并在非商业项目中复用其部分内容，但须注明 *"Based on AltLoad by mirazbakis"*。构建版本只能通过本仓库和官方网站分发。参见 [LICENSE.md](LICENSE.md)。

使用 AltLoad 即表示你同意 [服务条款](https://altload.org/terms.html)。AltLoad 与 Apple 及其安装的任何应用均无关联。

有关 AltLoad 所依赖的项目，请参见 [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md)；有关许可证，请参见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
