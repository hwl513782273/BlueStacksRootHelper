<p align="center">
  <img src="app-icon.png" width="128" alt="BlueStacksRootHelper">
</p>

<h1 align="center">BlueStacksRootHelper / BlueStacks Root 助手</h1>

<p align="center">
  <b>中文</b> | <a href="#english">English</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2012%2B-black" alt="platform">
  <img src="https://img.shields.io/badge/arch-universal-blue" alt="arch">
  <img src="https://img.shields.io/badge/engine-SwiftUI-orange" alt="engine">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="license">
</p>
<p align="center">
  <img src="https://img.shields.io/badge/network-offline%20100%25-8250df" alt="network">
  <img src="https://img.shields.io/badge/released-2026--12--09-0969da" alt="released">
  <img src="https://img.shields.io/github/last-commit/hwl513782273/BlueStacksRootHelper" alt="last commit">
  <a href="https://github.com/hwl513782273/BlueStacksRootHelper/releases/latest"><img src="https://img.shields.io/github/v/release/hwl513782273/BlueStacksRootHelper?sort=semver" alt="release"></a>
</p>


---

<p align="center">
  <a href="https://github.com/hwl513782273/BlueStacksRootHelper/releases/latest">下载最新版 / Download</a>
  ·
  <a href="https://github.com/hwl513782273/BlueStacksRootHelper/issues">问题反馈 / Issues</a>
</p>

> 给 BlueStacks Air（Apple Silicon 版安卓模拟器）一键开启 root 并装好 Magisk 管理器的 macOS 小工具，替代手工解包引导镜像、注入二进制、反复 adb 安装的整套折腾流程。 / A small macOS utility that roots BlueStacks Air (the Apple Silicon Android emulator) in one click — patches the boot image, installs the Magisk manager and your own APKs, replacing the whole manual unpack-inject-adb routine.
>
> **作者 Author：banqiu** **许可证 License：MIT**（详见 LICENSE）。可自由使用、修改与再分发，须保留版权与许可声明。



## 中文

### 主要功能

- **五步进度一目了然**：检查环境 → 启用 Root 权限开关 → 打补丁 → 装应用 → 修复运行环境，每步实时显示成功/失败原因，下方滚动日志可直接复制。
- **自动改 root 开关**：BlueStacks 设置里那个「启用 Root 权限」不是单个键，而是全局 `bst.feature.rooting` 加每实例的 `enable_root_access`，工具会按目标实例逐个写入并回读校验。
- **引导镜像就地打补丁**：解包 `initrd_hvf.img` → 注入 magisk 四件套与 `magisk.rc` → 改写 `stage2.sh` → 重新打包 → 解包产物二次校验后才写回，任一项不过就中止且不动原文件。
- **多开实例统一处理**：自动读取 `bluestacks.conf` 里所有实例的 ADB 端口，把 33 KB 的 stub 占位壳换成完整版管理器；也可以手填一个 ADB 地址只操作那一个。
- **顺手装你自己的 APK**：任意 APK 拖进面板即 `adb install -r`，安装前会等系统真正启动完成（`boot_completed` + 包管理服务就绪），失败原因翻译成人话。
- **更新弹窗屏蔽**：改写云端地址与版本号（伪装为 `5.21.999.9999`）让升级检查必然失败，不再弹「有可用更新」；自带备份管理，随时一键还原。
- **原生离线工具**：SwiftUI 编写、universal 二进制、内置 adb 与管理器 APK，除「版本下载」会打开浏览器外全程不联网。

> **平台说明 Platform Note：本工具为 macOS 原生应用（SwiftUI + AppKit，打包为 `.app` / `.dmg`），暂无 Windows / Linux 版本。**

### 快速开始

1. 在 [Releases](https://github.com/hwl513782273/BlueStacksRootHelper/releases/latest) 下载 DMG。
2. 打开 DMG，把 `BlueStacks Root 助手.app` 拖入「应用程序」。
3. 首次打开：右键 → 打开（或终端执行 `xattr -dr com.apple.quarantine "/Applications/BlueStacks Root 助手.app"`）。
4. 先完全退出 BlueStacks（⌘Q），再点「一键开始」；系统问「想要修改其他 App」时点允许。

从源码构建（需 macOS 12+ 与 Swift 工具链）：

```
# 先把两个第三方二进制放进 Resources（见 DEVELOPMENT.md）
./build.sh
```

打包 DMG（需 macOS 自带 hdiutil）：

```
./make_dmg.sh
```

### macOS 版本选择

- **Apple Silicon（M1 及更新）— 推荐**：下载 `12-BlueStacksRootHelper-2.1-universal.dmg`（universal 二进制，同时兼容 Intel）。
- BlueStacks Air 本身**只支持 Apple Silicon**，Intel Mac 无法运行该模拟器；DMG 仍提供 x86_64 切片仅为完整性。

> 各档 DMG 均为 ad-hoc 签名、**未公证（notarized）**，首次打开请右键「打开」放行 Gatekeeper；本工具会修改 BlueStacks.app 内部文件，BlueStacks 升级后需重新打补丁。各档均由同一套源码构建，源码零改动。

> 仓库「发行版 / Releases」的命名格式为：`支持最低版本-软件英文名-版本-架构`（如 `12-BlueStacksRootHelper-2.1-universal.dmg`）。第一段数字为该包实际支持的最低 macOS 版本号。

### 支持的功能

| 类别 | 项目 | 说明 |
|------|------|------|
| 环境处理 | 引导镜像补丁 | 解包 `initrd_hvf.img` 注入 magisk，写入前解包产物复查（四件套齐全 / `stage2.sh` 注入正确 / `exec /init` 唯一） |
| 环境处理 | Root 权限开关 | 改写 `bst.feature.rooting` 与 `bst.instance.<名>.enable_root_access`，回读校验并备份原配置 |
| 环境处理 | 机型面板云接口 | 一键放开 / 恢复 `bst.bluestacks_cloud_url`，解决「模拟设备」面板因屏蔽而无机型列表 |
| 应用安装 | Magisk 管理器 | 自动识别 33 KB 的 stub 占位壳并替换成 Kitsune Mask 完整版（v27.2-kitsune-4） |
| 应用安装 | 任意 APK | 手动选文件 `adb install -r`，支持多实例批量，失败原因给出可读提示 |
| 辅助 | 共享文件夹 | 直接打开宿主机 `Engine/UserData/SharedFolder`，并列出 BlueStacks 自带的两个入口 |
| 辅助 | 更新弹窗屏蔽 | 改写云端地址到本机无效端口 + 伪装版本号，附带备份列表、单条还原、打开备份目录 |
| 辅助 | 版本下载 | 内置 25 个历史版本的官方 CDN 直链，可检测可用性并复制 |

### 差异化亮点

- 🔧 **不改官方安装包**：只替换 `initrd_hvf.img` 并留好原版备份，还原时一条命令即可回到初始状态。
- 🧭 **五步可诊断**：每一步都有独立的成功/失败状态与说明，出错时清楚知道卡在哪、为什么。
- 🗂 **真多开支持**：按 `bluestacks.conf` 里的实例逐个处理，不是只认第一个端口。
- 🛡 **写入前先自证**：补丁产物先解包复核三项再写回，校验不过就中止，绝不留下半成品镜像。
- 🧩 **不用装 Homebrew 依赖**：adb 与管理器 APK 已内置，双击即用。
- 🔕 **不再被更新弹窗打扰**：只改本机明文配置，不动 BlueStacks 任何文件，附带备份可随时还原。
- 📴 **隐私友好**：除主动打开浏览器下载外不发起任何网络请求。

### 已知限制

- **首次必须授权**：写入 `/Applications/BlueStacks.app` 会触发 macOS「App 管理」授权，`sudo` 也绕不过；ad-hoc 签名每次重新编译指纹会变，升级版本后需重新授权一次。
- **「修复运行环境」会让整个 BlueStacks 退出**（不是只重启某个实例），多开时只能逐个做：做完一个启动下一个，再点「继续修复下一个」。
- **启用更新屏蔽会连带停用商店与云同步**：被改写的那个云端地址同时用于商店登录和云同步，屏蔽后这些功能一并失效，随时可在面板里「恢复原状」。
- **仅实测一个版本**：当前只在 BlueStacks Air `5.21.745.7536` 上完整验证过；补丁依赖 `boot/stage2.sh` 结构，其他版本会先做结构校验，异常则中止不修改任何文件。

## English

### Highlights

- **Five-step progress with clear states**: environment check → enable root switch → patch boot image → install apps → finish Magisk setup, each step reports success or a readable failure reason with a copyable log.
- **Root switch automation**: the "Enable root access" toggle is stored as a global key plus one per instance — the tool writes each target instance's key and reads everything back to verify.
- **In-place boot image patching**: unpack `initrd_hvf.img`, inject the Magisk binaries and `magisk.rc`, rewrite `stage2.sh`, repack, then unpack the result and re-verify before writing back; any failed check aborts without touching the original.
- **Real multi-instance support**: reads every instance's ADB port from `bluestacks.conf` and replaces the 33 KB stub with the full manager APK; you can also pin a single ADB address.
- **Install your own APKs**: pick any APK and it runs `adb install -r` after the system is genuinely booted (`boot_completed` plus a working package service), with failures translated into plain language.
- **Update-prompt blocking**: rewrites the cloud endpoint and fakes the version string (`5.21.999.9999`) so the update check always fails and the "update available" popup never appears, with built-in backups you can restore anytime.
- **Native and offline**: SwiftUI, universal binary, bundled adb and manager APK; no network calls except the explicit "Version download" link that opens your browser.

> **Platform Note: this is a native macOS app (SwiftUI + AppKit, packaged as `.app` / `.dmg`). There is no Windows / Linux build.**

### Quick start

1. Download the DMG from [Releases](https://github.com/hwl513782273/BlueStacksRootHelper/releases/latest).
2. Open the DMG and drag `BlueStacks Root 助手.app` into "Applications".
3. First launch: right-click → Open (or run `xattr -dr com.apple.quarantine "/Applications/BlueStacks Root 助手.app"`).
4. Quit BlueStacks completely (⌘Q), then press "一键开始"; allow the "wants to modify other apps" prompt.

Build from source (requires macOS 12+ and the Swift toolchain):

```
# drop the two third-party binaries into Resources first (see DEVELOPMENT.md)
./build.sh
```

Package the DMG (requires the built-in hdiutil):

```
./make_dmg.sh
```

### Choose a macOS build

- **Apple Silicon (M1 and later) — Recommended**: download `12-BlueStacksRootHelper-2.1-universal.dmg` (universal binary, also runs on Intel).
- BlueStacks Air itself is **Apple Silicon only**, so Intel Macs cannot run the emulator; the x86_64 slice is shipped only for completeness.

> All DMGs are ad-hoc signed and **not notarized**. Right-click → Open on first launch to pass Gatekeeper. The tool modifies files inside BlueStacks.app, so a BlueStacks update requires re-patching. All variants are built from the same source with zero modification.

> Release naming format: `minimum-macOS-version-AppName-version-arch` (e.g. `12-BlueStacksRootHelper-2.1-universal.dmg`).

### Supported features

| Category | Item | Description |
|----------|------|-------------|
| Environment | Boot image patch | Injects Magisk into `initrd_hvf.img`; the repacked image is unpacked and re-verified before writing back |
| Environment | Root access switch | Writes `bst.feature.rooting` and per-instance `enable_root_access`, verifies by re-reading, backs up the original config |
| Environment | Device profile endpoint | One-click unblock / re-block of `bst.bluestacks_cloud_url` so the "Device" panel can fetch the model list |
| Apps | Magisk manager | Detects the 33 KB stub shell and replaces it with the full Kitsune Mask build (v27.2-kitsune-4) |
| Apps | Any APK | Manual `adb install -r` across instances, with readable failure reasons |
| Utilities | Shared folder | Opens the host `Engine/UserData/SharedFolder` and lists BlueStacks' own two entry points |
| Utilities | Update-prompt blocking | Points the cloud endpoint at a dead local port and fakes the version string, with backup list, per-entry restore and open-backup-folder |
| Utilities | Version download | 25 historical builds with official CDN direct links, availability check and copy |

### Why this tool

- 🔧 **Leaves the installer intact**: only `initrd_hvf.img` is replaced, with a timestamped backup, so restoring is a one-liner.
- 🧭 **Diagnosable five steps**: every step has its own state and explanation, so a failure tells you where and why.
- 🗂 **True multi-instance**: works through each instance listed in `bluestacks.conf` instead of only the first port.
- 🛡 **Proves itself before writing**: the patched image is re-verified three ways before touching the original.
- 🧩 **No Homebrew prerequisites**: adb and the manager APK are bundled; double-click and go.
- 🔕 **No more update popups**: edits only the local plain-text config, never BlueStacks' own files, and every change is backed up for easy restore.
- 📴 **Privacy friendly**: no network requests except the browser link you explicitly click.

### Known limitations

- **One-time authorization required**: writing inside `/Applications/BlueStacks.app` triggers macOS App Management permission, which `sudo` cannot bypass; the ad-hoc signature changes on every rebuild, so each upgrade asks once more.
- **"Fix runtime environment" quits all of BlueStacks**, not just one instance; with multiple instances you finish them one by one and press "continue" for the next.
- **Blocking updates also disables the store and cloud sync**: the rewritten endpoint is shared by store sign-in and cloud sync, so those stop working while blocking is on; restore anytime from the panel.
- **Verified on a single version**: fully tested on BlueStacks Air `5.21.745.7536` only. Patching depends on the `boot/stage2.sh` layout, so other versions are structure-checked first and aborted safely on mismatch.

## 隐私与安全 / Privacy and security

- 除「版本下载」会调用浏览器打开官方链接外，工具不发起任何网络请求，也不上报任何使用数据。 / Apart from the "Version download" action that opens an official link in your browser, the app makes no network requests and reports nothing.
- 所有改动都在本机可见可查：原版镜像与配置会备份到 `~/Library/Application Support/BlueStacksRoot助手/`，完整运行日志同时落盘。 / Every change is local and inspectable: the original image and configs are backed up under `~/Library/Application Support/BlueStacksRoot助手/` and the full run log is written to disk.
- 应用未公证（notarized），请仅从你信任的来源获取，并在首次打开时右键放行。 / The app is not notarized; obtain it only from a source you trust and right-click → Open on first launch.

## 许可证 / License

> **MIT License** — 版权归 **banqiu** 所有（2026）。
>
> - 允许个人与商业免费使用、修改、再分发，须保留版权与许可声明。
> - 完整条款见 [LICENSE](https://github.com/hwl513782273/BlueStacksRootHelper/blob/main/LICENSE)。
>
> 第三方组件遵循其各自许可证：Kitsune Mask（HuskyDG，GPL-3.0）、adb（Android SDK Platform-Tools，Apache-2.0）。 / Third-party components keep their own licenses: Kitsune Mask (HuskyDG, GPL-3.0) and adb (Android SDK Platform-Tools, Apache-2.0).

## 支持 / Support

BlueStacks Root 助手 是一款免费开源工具，基于 MIT 许可发布，离线、无广告。如果你觉得好用，欢迎在 GitHub 上点个 Star，或反馈问题 / 提交 PR 帮它变得更好 —— 纯自愿。 BlueStacksRootHelper is free, open-source, and ad-free. If it helps you, a GitHub Star or an issue/PR is warmly welcome — entirely optional.
