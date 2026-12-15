<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="AwakeLid 图标">
</p>

<h1 align="center">AwakeLid</h1>

<p align="center">
  合上盖子，Mac 继续干活。<br>
  开源的原生 macOS 菜单栏工具：熄屏不睡眠、合盖不睡眠，并能查看全部电源配置。
</p>

<p align="center">
  <a href="https://github.com/aiShuiJiaoDeXioShou/AwakeLid/actions/workflows/ci.yml"><img src="https://github.com/aiShuiJiaoDeXioShou/AwakeLid/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/aiShuiJiaoDeXioShou/AwakeLid/releases/latest"><img src="https://img.shields.io/github/v/release/aiShuiJiaoDeXioShou/AwakeLid?label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC" alt="最新版本"></a>
  <a href="https://github.com/aiShuiJiaoDeXioShou/AwakeLid/releases"><img src="https://img.shields.io/github/downloads/aiShuiJiaoDeXioShou/AwakeLid/total?label=%E4%B8%8B%E8%BD%BD" alt="下载量"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14+">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/aiShuiJiaoDeXioShou/AwakeLid?label=%E8%AE%B8%E5%8F%AF%E8%AF%81" alt="MIT"></a>
</p>

<p align="center">
  <b><a href="https://aishuijiaodexioshou.github.io/AwakeLid/">下载页</a></b> ·
  <a href="https://github.com/aiShuiJiaoDeXioShou/AwakeLid/releases">所有版本</a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="#english">English</a>
</p>

<p align="center">
  <picture>
    <source srcset="docs/screenshots/overview-dark.png" media="(prefers-color-scheme: dark)">
    <img src="docs/screenshots/overview-light.png" width="640" alt="AwakeLid 概览页">
  </picture>
</p>

## 功能

| | |
|---|---|
| **熄屏不睡眠** | 屏幕按设定时间照常熄灭，系统保持运行。下载、SSH、编译、渲染都不会中断。 |
| **合盖不睡眠** | 不接外接显示器、不接电源也能合盖继续运行。 |
| **低电量保护** | 使用电池且电量低于阈值（默认 20%）时，自动恢复正常睡眠并发送通知。 |
| **电源设置** | 对照显示 `pmset` 的电池 / 电源两套配置，每项附中文说明，两套不一致的地方会标出来。 |
| **防睡眠进程** | 列出所有正在阻止睡眠或熄屏的进程，包括类型、持续时间和说明。 |
| **电池** | 电量、剩余时间、最大容量（健康度）、循环次数、电压、电流、实时功率。 |
| **其他** | 立即熄屏（⌘D）、修改显示器熄灭时间、登录时启动、一键配置免密授权。 |

| 电源设置 | 电池 |
|---|---|
| <picture><source srcset="docs/screenshots/power-dark.png" media="(prefers-color-scheme: dark)"><img src="docs/screenshots/power-light.png" alt="电源设置页"></picture> | <picture><source srcset="docs/screenshots/battery-dark.png" media="(prefers-color-scheme: dark)"><img src="docs/screenshots/battery-light.png" alt="电池页"></picture> |

## 安装

**系统要求**：macOS 14 Sonoma 或更高版本，Apple 芯片和 Intel 通用。

1. 在 [下载页](https://aishuijiaodexioshou.github.io/AwakeLid/) 或 [Releases](https://github.com/aiShuiJiaoDeXioShou/AwakeLid/releases/latest) 下载 `AwakeLid-x.y.z.dmg`。
2. 打开 dmg，把 AwakeLid 拖进“应用程序”。
3. AwakeLid 目前**没有经过 Apple 公证**，第一次打开会被 macOS 拦截。在“应用程序”里右键 AwakeLid → 打开，或者执行：
   ```sh
   xattr -dr com.apple.quarantine /Applications/AwakeLid.app
   ```
4. 打开后在 **概览 → 通用 → 免密授权** 点“配置…”（见下文 [为什么需要免密授权](#为什么需要免密授权)）。

也可以 [从源码构建](#从源码构建)。

## 使用

- **菜单栏图标**显示当前状态：
  - 笔记本图标：合盖不睡眠已开启
  - 咖啡杯：只开了熄屏不睡眠
  - 月亮：正常睡眠
- 点菜单栏图标可以快速切换开关；选“打开 AwakeLid…”（⌘,）打开主窗口。
- 主窗口打开时 Dock 里会出现图标，关掉窗口后只留在菜单栏。
- 启动时默认打开“熄屏不睡眠”，并记住你上次的选择。

### 合盖使用注意

- 合盖后**不要放进包里或不透气的地方**。电脑一直醒着，没有散热空间可能过热。
- 长时间合盖运行最好接上电源，并保持“低电量保护”打开。
- “合盖不睡眠”是系统级设置，**退出 AwakeLid 或重启后仍然有效**。退出时 AwakeLid 会提醒你；也可以随时手动关闭：
  ```sh
  sudo pmset -a disablesleep 0
  ```

## 工作原理

| 功能 | 实现 | 生命周期 |
|---|---|---|
| 熄屏不睡眠 | `IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep)` | 跟随进程，退出即释放 |
| 合盖不睡眠 | `pmset -a disablesleep 1` | 系统级，重启后保留 |
| 立即熄屏 | `pmset displaysleepnow` | — |
| 显示器熄灭时间 | `pmset -a displaysleep <分钟>`（通过系统管理员授权框） | 系统级 |
| 读取配置 | `pmset -g`、`pmset -g custom`、`pmset -g assertions`、IOKit `IOPowerSources` / `AppleSmartBattery` | 窗口打开时每 5 秒刷新 |

整个程序只有一个 Swift 源文件（[`Sources/AwakeLid/main.swift`](Sources/AwakeLid/main.swift)），界面用 SwiftUI，不依赖任何第三方库，不联网（除了“项目主页”链接）。

### 为什么需要免密授权

`pmset disablesleep` 需要 root 权限。没有免密授权时，AwakeLid 每次切换“合盖不睡眠”都会弹出管理员密码框，而且**低电量保护无法在后台自动关闭合盖不睡眠**。

点“配置…”后，AwakeLid 会写入 `/etc/sudoers.d/awakelid`，内容只有一行：

```
<你的用户名> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
```

它只放行这两条完整命令，不放行其他任何参数或命令。写入前会先用 `visudo -c` 检查语法。不想要时在同一位置点“移除”，或执行：

```sh
sudo rm /etc/sudoers.d/awakelid
```

命令行用户也可以用 [`Scripts/install-sudoers.sh`](Scripts/install-sudoers.sh)。

## 和其他项目对比

| 项目 | 开源 | 熄屏不睡 | 合盖不睡（无外接显示器） | 查看电源配置 |
|---|---|---|---|---|
| **AwakeLid** | ✅ MIT | ✅ | ✅ | ✅ |
| [KeepingYouAwake](https://github.com/newmarcel/KeepingYouAwake) | ✅ MIT | ✅ | ❌ | ❌ |
| [NoSleep](https://github.com/integralpro/nosleep) | ✅ | ✅ | ✅（内核扩展，新系统基本不可用） | ❌ |
| Amphetamine | ❌ | ✅ | ✅ | ❌ |
| `caffeinate` / `pmset` | 系统自带 | ✅ | ✅ | 命令行 |

## 从源码构建

需要 Xcode 15 或更高版本（或 Command Line Tools），不需要打开 Xcode 工程。

```sh
git clone https://github.com/aiShuiJiaoDeXioShou/AwakeLid.git
cd AwakeLid
Scripts/build.sh --install     # 构建并安装到 ~/Applications，然后启动
```

| 命令 | 作用 |
|---|---|
| `Scripts/build.sh` | 构建 `build/AwakeLid.app`（arm64 + x86_64 通用二进制，ad-hoc 签名） |
| `Scripts/build.sh --install` | 同上，并安装到 `~/Applications` 后启动 |
| `Scripts/build.sh --dist` | 同上，并打包 `dist/AwakeLid-<版本>.dmg`、`.zip` 和 `SHA256SUMS.txt` |
| `Scripts/screenshots.sh` | 用本机真实数据离屏渲染界面截图到 `docs/screenshots/`（不需要屏幕录制权限） |
| `Scripts/install-sudoers.sh [--remove]` | 命令行配置 / 移除免密授权 |

可用环境变量：`VERSION`（默认取最近的 git 标签）、`ARCHS`（默认 `arm64 x86_64`）、`CODESIGN_IDENTITY`（默认 ad-hoc `-`）。

### 项目结构

```
Sources/AwakeLid/main.swift   全部程序代码（SwiftUI + IOKit）
Scripts/                      构建、打包、图标、截图、免密授权脚本
Tools/snapshot.swift          截图工具（以 -D SNAPSHOT 与主程序一起编译）
site/index.html               下载页（GitHub Pages）
docs/                         图标与截图，README 和下载页共用
.github/workflows/            CI / Release / Pages 流水线
```

## 流水线

```mermaid
flowchart LR
  PR[Pull Request / 推送 main] --> CI[CI<br>构建通用二进制<br>校验架构与签名<br>上传构建产物]
  Tag[推送 v* 标签] --> Rel[Release<br>构建 + 打包 dmg/zip<br>从 CHANGELOG 生成说明<br>创建 GitHub Release]
  Site[修改 site/ 或 docs/] --> Pages[Pages<br>部署下载页]
  Rel -. 下载页实时读取 Releases API .-> Pages
```

| 工作流 | 触发 | 内容 |
|---|---|---|
| [CI](.github/workflows/ci.yml) | 推送 `main`、Pull Request、手动 | 在 macOS 构建机（默认 `macos-15-intel`，可用仓库变量 `MACOS_RUNNER` 覆盖）上构建通用二进制并打包，检查 arm64/x86_64 架构、签名、Info.plist 和图标，上传 dmg/zip 作为构建产物（保留 14 天） |
| [Release](.github/workflows/release.yml) | 推送 `v*` 标签 | 用标签作为版本号构建打包，从 `CHANGELOG.md` 取对应一节加上安装说明和 SHA-256 作为发布说明，上传 dmg、zip、`SHA256SUMS.txt`。标签带 `-`（如 `v1.1.0-beta.1`）时发布为预发布版本 |
| [Pages](.github/workflows/pages.yml) | `site/`、`docs/` 变化、手动 | 部署 [下载页](https://aishuijiaodexioshou.github.io/AwakeLid/)。下载页在浏览器里实时读取 Releases，发布新版本后不需要重新部署 |

Dependabot 每月检查一次 Actions 版本更新。

### 发布新版本

```sh
# 1. 在 CHANGELOG.md 里把 [Unreleased] 的内容移到新版本小节，例如 ## [1.1.0] - 2027-01-10
# 2. 提交并打标签
git commit -am "Release 1.1.0"
git tag v1.1.0
git push origin main v1.1.0
```

几分钟后 Release 页和下载页就会出现新版本。

## 路线图

- [ ] Developer ID 签名与 Apple 公证（需要 Apple 开发者账号；`build.sh` 已支持 `CODESIGN_IDENTITY`，之后在 Release 工作流里加证书导入与 `notarytool` 步骤）
- [ ] Homebrew Cask：`brew install --cask awakelid`
- [ ] 应用内检查更新
- [ ] 英文界面
- [ ] 定时模式（例如“保持唤醒 2 小时”）

欢迎提 [Issue](https://github.com/aiShuiJiaoDeXioShou/AwakeLid/issues) 和 Pull Request。

## 许可证

[MIT](LICENSE)

---

<a id="english"></a>

## English

**AwakeLid** is an open-source, native macOS menu bar app that keeps your Mac awake with the display off or the lid closed — no external display required — and shows all your power settings in one window.

- **Display off, system awake** — `PreventUserIdleSystemSleep` power assertion, released when the app quits.
- **Lid closed, system awake** — toggles `pmset -a disablesleep`. Optional one-click sudoers rule (`/etc/sudoers.d/awakelid`) scoped to exactly `pmset -a disablesleep 0|1`.
- **Low-battery guard** — restores normal sleep on battery below a threshold (default 20%).
- **Inspect** — both `pmset` profiles side by side, every process holding a sleep assertion, and battery health / cycle count / live power draw.

Requires macOS 14+, universal (Apple silicon + Intel). Download from [Releases](https://github.com/aiShuiJiaoDeXioShou/AwakeLid/releases/latest). The app is not notarized yet; right-click → Open on first launch, or run `xattr -dr com.apple.quarantine /Applications/AwakeLid.app`. Build from source with `Scripts/build.sh --install`. The UI is currently Chinese-only. MIT licensed.
