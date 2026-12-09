# BlueStacks Root 助手

给 **BlueStacks Air（macOS Apple Silicon）** 一键开启 root，并自动装好 **Kitsune Mask** 与 **MT 管理器**。

- 版本：**2.1**（universal，arm64 + x86_64，最低 macOS 12）
- 产物：`16-BlueStacksRoot助手-2.1-universal.dmg`（约 16 MB）
- **已实测通过的 BlueStacks Air 版本：`5.21.745.7536`**（「关于」窗口里也会显示，并与本机安装版本对比）
- 下载：App 内「**版本下载…**」可直接查 25 个历史版本的官方 CDN 直链（含 5.21.745.7536）；官网 <https://www.bluestacks.com/mac> 只给最新版
- 作者：banqiu ｜ MIT License ｜ Copyright © 2026 banqiu

---

## 一、它做什么

BlueStacks Air **没有官方 root 开关**（Windows 版 BlueStacks 5 的「设置 → 高级 → Root 权限」在 Air 上被砍掉了）。
本工具走社区标准路线：给引导镜像 `initrd_hvf.img` 注入 Magisk，再把 Kitsune Mask 作为 root 管理器装进系统。

四步流水线：

| 步骤 | 动作 | 说明 |
|---|---|---|
| ① 检查环境 | 读版本、判断运行状态、检测镜像是否已打补丁 | 解包镜像找 `/boot/magisk` |
| ② 启用 Root 权限开关 | 把 BlueStacks 设置里的「启用 Root 权限」打开 | 改 `bluestacks.conf`，逐实例写 |
| ③ 打补丁 | 备份原版 → 注入 → 自校验 → 写回 app 包 | 已打过自动跳过 |
| ④ 装应用 | 启动模拟器，等系统真正启动完成后装完整版管理器 + 你选的 MT APK | 自动识别 33 KB 的 stub 并替换 |
| ⑤ 修复环境 | 自动点一次「确定」，让 Magisk 完成额外安装 | 点完 BlueStacks 会整体重启 |

### 关于「启用 Root 权限」开关

BlueStacks 设置里那个勾**不是单个键**，而是两层：

| 配置键 | 含义 |
|---|---|
| `bst.feature.rooting` | 全局特性开关（设置面板里是否提供这一项） |
| `bst.instance.<实例名>.enable_root_access` | **每个实例各自的开关**（你看到的那个勾） |

所以多开时每个实例要单独开，本工具会按目标实例逐个写入，写完回读校验，并在流程末尾再复核一次
（防止被 BlueStacks 回写覆盖）。原配置会备份到 `原版initrd/bluestacks.conf_备份_<时间戳>.conf`。

---

## 二、两条绕不过的系统限制（先看这里）

1. **「App 管理」授权**：程序第一次写 `/Applications/BlueStacks.app` 时，macOS 一定弹
   「想要修改其他 App」，必须点**允许**。这是 TCC 安全机制，`sudo` 也绕不过。
   若没弹或误点了拒绝，去 **系统设置 → 隐私与安全性 → App 管理** 勾上本 App 再重试。
2. **「修复运行环境」会让整个 BlueStacks 退出**（不是只重启那一个实例）。
   多开时只能逐个做：做完一个，启动下一个实例，点界面上的「继续修复下一个」。

所以实际体验是「点一次运行 + 最多两次系统交互」，不是全无人值守。

---

## 三、界面上的两个可填项

| 项 | 说明 |
|---|---|
| **ADB 地址** | 留空 = 自动从 `bluestacks.conf` 读出所有实例并逐个处理；填写 = 只操作这一个，支持 `127.0.0.1:5555`、`localhost:5555`、`5555` 三种写法。旁边「检测」按钮只做连接检查，不改任何东西 |
| **MT 管理器** | 点「选择 APK…」挑你自己的 APK，装进模拟器；**不选就跳过这一步**，不影响 root。文件名过长会中间省略，鼠标悬停可看全名（日志里也会打印完整路径） |
| **机型设置** | 见下一节。两键：`临时放开云接口` / `恢复屏蔽`，状态文字显示当前是屏蔽还是放开 |
| **安装 APK** | 手动装：选任意 APK 立刻 `adb install -r` 进目标实例（填了 ADB 地址只装那一个，否则装所有在线实例）。和上面「MT 管理器」那行互不影响——那行只用于流程第 4 步自动安装 |
| **共享文件夹** | `在访达打开` 直接定位到宿主机上的 BstSharedFolder；`复制路径` 把绝对路径放进剪贴板。下方还列了 BlueStacks 自带的两个入口（见下） |

### 「模拟设备」面板报「请确保网络连接正常」是怎么回事

不是你的网络问题。BlueStacks 的机型列表**是云端下发的**（本地不内置），走接口：

```
POST https://cloud.bluestacks.com/bs4/get_device_profile_list
```

而装了更新屏蔽类工具后，`bluestacks.conf` 里的云接口地址会被改成死地址：

```
bst.bluestacks_cloud_url="http://127.0.0.1:9"      # 端口 9 = 丢弃端口，永远拒绝连接
```

于是面板必然报错，日志里能看到 `Connection refused, url http://127.0.0.1:9/bs4/get_device_profile_list`。

**用法**：点「临时放开云接口」→ App 自动退出 BlueStacks、把地址改回 `https://cloud.bluestacks.com`、
重新启动 → 去 设置 → 模拟设备 选机型 → 回来点「恢复屏蔽」，地址改回 `127.0.0.1:9`。

两个方向都会先优雅退出 BlueStacks 再改配置（避免退出时回写覆盖），改完回读校验，原配置备份到
`原版initrd/bluestacks.conf_云接口_<时间戳>.conf`。

如果不想碰云接口，也可以直接改这几个键达到同样效果（全程离线）：

```
bst.instance.<实例名>.device_custom_brand="Samsung"
bst.instance.<实例名>.device_custom_manufacturer="samsung"
bst.instance.<实例名>.device_custom_model="SM-G998B"
bst.instance.<实例名>.dpi="420"
```

### BlueStacks 的共享文件夹在哪

BlueStacks Air 用 9p（virtio）把宿主机的 4 个目录挂进安卓，位于 `/mnt/macos/`：

| 宿主机路径 | 安卓内路径 | 权限 |
|---|---|---|
| `~/Documents` | `/mnt/macos/Documents` | 只读 |
| `~/Pictures` | `/mnt/macos/Pictures` | 只读 |
| `…/BlueStacks/Engine/UserData/InputMapper` | `/mnt/macos/InputMapper` | 读写（按键映射） |
| `…/BlueStacks/Engine/UserData/SharedFolder` | `/mnt/macos/BstSharedFolder` | **读写**，日常用这个 |

**这是全局一份，不是每个多开实例一份**：配置项 `bst.shared_folders` 是全局键（没有 `bst.instance.` 前缀），
宿主目录也在引擎级的 `Engine/UserData/` 下。三个实例看到的是同一个文件夹。

想让多开互相隔离，就在 `BstSharedFolder` 里自己建子目录（如 `5555/`、`5565/`），
或者用各实例独立的 `/sdcard`（在各自的 `data.qcow2` 里，要经 adb 或 MT 管理器搬）。

### 四个入口，同一个目录

| 入口 | 打开方式 | 在哪看 |
|---|---|---|
| 本 App | 点「在访达打开」 | 访达 |
| **BlueStacks 快捷键** | **`Ctrl + Shift + 6`**（菜单项 `Open media folder`） | 访达 |
| **BlueStacks 媒体管理器** | 右侧工具栏的 Media Manager 图标 | BlueStacks 界面内 |
| MT 管理器 | 地址栏输入 `/mnt/macos/BstSharedFolder` | 安卓界面内 |

快捷键是 BlueStacks 自带的（配置键 `bst.shortcut.open_media_folder`），可在 **设置 → 快捷键** 里查看和修改。
往 BlueStacks 窗口里拖文件时会提示「File(s) imported to Media Manager」——那些文件落地的就是这个共享目录。

App 界面上的「共享文件夹」行提供 `在访达打开` / `复制路径` 两个按钮，目录不存在时会自动新建，
并把上面 BlueStacks 自带的两个入口作为提示显示在下面。

### 「版本下载…」：查 BlueStacks 历史版本官方直链

点主界面左下角「版本下载…」，会列出 25 个历史版本，每行可以「下载」（浏览器打开直链，支持断点续传）或「复制直链」。
顶部「检测可用性」会并发探测每个链接是否还在 CDN 上（显示文件大小，失效的标「已失效」）。

**直链规则**（这是关键，之前踩过坑）：

```
https://ak-build.bluestacks.com/public/app-player/mac/nxt_mac2/<版本>/<路径哈希>/BlueStacksInstaller_<版本>.pkg
```

⚠️ **路径哈希 ≠ 安装包文件名里的哈希**。安装日志里看到的
`BlueStacksInstaller_5.21.745.7536_2f541960...pkg` 里那串哈希拼进 URL 会 404，
必须用另一套路径哈希（5.21.745.7536 对应 `17b8c929cbb641779826342bdcd1aec1`）。

**为什么内置一张表**：官方下载接口 `cloud.bluestacks.com/api/getdownloadnow?platform=mac`
只返回**最新版**（实测忽略 `version` 参数，恒返回 5.21.795.7549），也没有旧版本归档页。
所以旧版本只能靠「版本 + 路径哈希」拼直链，哈希无法推算，必须内置。

**注意**：老版本可能已被 CDN 清理（实测 5.21.650.7544 已 404），所以界面提供「检测可用性」，
不要假设列表里每个都还能下。

### 「更新屏蔽」面板（v2.0 新增，功能对齐 BlueStacks更新屏蔽器）

主界面「更新屏蔽 → 打开面板…」打开独立窗口，包含：

| 区块 | 内容 |
|---|---|
| 状态 | 配置文件路径 / BlueStacks 运行状态 / 屏蔽状态 / 云端地址 / 版本号 / **真实版本（取自备份）** |
| 操作 | **启用屏蔽** / **临时放开云接口** / **恢复原状**，三者都会先请求退出 BlueStacks |
| 备份 | 列出本工具备份 + BlueStacks 自带的 `.backup*` `.bak*`（最多显示 6 条），可单个还原、打开备份目录 |
| 说明 | 只改本机明文配置、无需管理员密码、与官方无关 |

**屏蔽到底改了什么**（两个键组，缺一不可）：

```
bst.bluestacks_cloud_url   https://cloud.bluestacks.com  →  http://127.0.0.1:9
bst.version                5.21.745.7536                 →  5.21.999.9999
bst.launcher_version       5.21.745.7536                 →  5.21.999.9999
```

只改地址的话，升级检查失败但 BlueStacks 仍可能比对版本；把版本号伪装成 `5.21.999.9999`
（比任何真实版本都高）才能彻底不弹「有可用更新」。

**三个动作的区别**：

- **启用屏蔽**：地址 → 死端口，版本号 → 伪装值
- **临时放开云接口**：**只**把地址改回官方，不动版本号（用于「手机」面板拉机型列表）
- **恢复原状**：地址与版本号都还原成备份里的真实值（商店登录与云同步随之恢复）

---

## 四、怎么用

1. 打开 DMG，把 **BlueStacks Root 助手.app** 拖进 `/Applications`
2. 先 **⌘Q 完全退出 BlueStacks**（不是关窗口）
3. 运行本 App → 点「一键开始」
4. 弹「想要修改其他 App」→ 点**允许**
5. 等第 ③ 步自动启动模拟器并装好应用
6. 第 ④ 步会自动点「确定」，模拟器重启后 root 生效
7. 多开用户：启动下一个实例，点「继续修复下一个」

验证 root 是否生效：打开 Kitsune Mask，主页应显示 **Magisk 当前 v27.2-kitsune-4**，
并出现「卸载 Magisk」按钮。命令行验证：`adb shell su -c id` 应返回 `uid=0(root)`。

---

## 五、内置资源

| 资源 | 体积 | 来源 |
|---|---|---|
| `bin/adb` | 9.2 MB | Android SDK Platform-Tools 37.0.0，裁掉 x86_64 片 |
| `payload/magisk.apk` | 12.7 MB | Kitsune Mask v27.2-kitsune-4（HuskyDG） |
| `payload/magisk.rc` | 1 KB | Magisk 启动项注入脚本 |
| `scripts/patch_initrd.sh` | 8 KB | 本项目的补丁逻辑 |

MT 管理器**不再内置**，改为运行时选择文件（v1.1 起）。

**打补丁用的是你自己那份原版 initrd**，不是内置固定镜像 —— 所以 BlueStacks 换版本后不用等更新，
只要它的 `boot/stage2.sh` 结构没变就能打（脚本会校验，结构异常直接中止，不动原文件）。

---

## 六、安全设计

- 备份：原版镜像存 `~/Library/Application Support/BlueStacksRoot助手/原版initrd/`，
  文件名带版本号与时间戳，**永不覆盖**
- 校验：写入前解包产物复查（四件套齐全、`stage2.sh` 注入正确、`exec /init` 唯一），
  任一项不过就中止，**原镜像不被改动**
- 幂等：已打过补丁自动跳过，重复运行无副作用
- **防误卸**：只有确认管理器是 `versionName=1.0`（stub 占位壳）时才执行卸载；
  包管理服务没就绪（`Can't find service: package`）时一律跳过，绝不在未知状态下删东西
- **等系统真正就绪**：不只看 ADB 的 `device` 状态，还要求 `sys.boot_completed=1` 且 `pm` 服务可用，
  否则会出现「ADB 已连上但装不上包」的假成功
- 日志：全部写入 `~/Library/Application Support/BlueStacksRoot助手/运行日志.log`，
  出问题直接发这个文件

---

## 七、风险

- 修改 app 包内文件会**破坏 BlueStacks 的代码签名**，一般仍能正常启动
- **BlueStacks 升级会覆盖 initrd**，root 丢失，需要重新跑一次本工具
- 反作弊 / 银行类 App 可能检测 root（Kitsune 有 DenyList 可对抗，不保证）
- 打补丁后首启若黑屏卡住：强退重开；连续两次失败就还原

### 还原方法

```bash
cp ~/Library/Application\ Support/BlueStacksRoot助手/原版initrd/<最新备份>.img \
   /Applications/BlueStacks.app/Contents/img/initrd_hvf.img
```

---

## 八、开发

```bash
./build.sh      # 编译 universal .app 到 build/
./make_dmg.sh   # 打包 DMG（同名已存在会拒绝覆盖）
```

自动化验收通道（写完 defaults 后启动 App）：

```bash
defaults write com.banqiu.bsroot testAutoRun   -bool true   # 启动即跑完整流程
defaults write com.banqiu.bsroot testShowAbout -bool true   # 启动即弹「关于」
defaults write com.banqiu.bsroot testProbe     -bool true   # 启动即检测 ADB 连接
defaults write com.banqiu.bsroot testAdbAddress -string "127.0.0.1:5555"
defaults write com.banqiu.bsroot testMtApk      -string "/path/to/xxx.apk"
```

以上键都是读一次即清除。另有三个环境变量（直接执行二进制时用，不写 defaults）：

```bash
BSROOT_AUTORUN=1          # 启动即跑完整流程
BSROOT_CONF_PATH=<路径>    # 让配置读写指向副本，避免动真文件
BSROOT_IGNORE_RUNNING=1   # 假装 BlueStacks 没在运行（仅测试用）
```

### 工程结构

```
BlueStacksRoot助手/
├── Sources/            Swift 源码（App / ContentView / Engine / AboutView）
├── Resources/          Info.plist、bin/adb、payload/*.apk、scripts/patch_initrd.sh
├── scripts/make_icon.py 图标生成（深蓝紫渐变 + 盾牌锁孔，4 倍超采样）
├── build.sh / make_dmg.sh
└── build/              产物
```

### 踩过的坑

- **补丁脚本必须固定 `PATH=/usr/bin:/bin:/usr/sbin:/sbin`**：homebrew / 第三方 PATH 里的
  GNU sed、toybox sed 对 `sed -i ''` 语义完全不同，会静默失败
- **不要用 `sed -i` 改 `stage2.sh`**，改用 `grep -v` 过滤后覆盖
- **`$VAR` 后面紧跟中文或全角符号时必须写 `${VAR}`**，否则 bash 会把首字节并入变量名
  （`set -u` 下直接报 unbound variable）
- **`adb shell` 会吃掉 `while read` 循环的 stdin**，批量处理多实例要用独立 FD（`<&3`）
- **拖拽 APK 进 BlueStacks 会装成 33 KB 的 stub**，必须用 `adb install`
- **ADB 报 `device` ≠ 系统可用**：刚开机时 adbd 已在线但 `pm` 还没起来，
  此时 `dumpsys package` 会返回 `Can't find service: package`，
  若把它当成「未安装」去卸载，就会在危险状态下删东西。必须等 `boot_completed=1` + `pm path android` 成功
- **`/Applications` 里存在旧版本时，`open -b <bundleid>` 启动的是旧那份**，
  测试新构建要用完整路径 `open "build/xxx.app"`
- **Process 用管道接输出会永久阻塞**：adb 会派生子进程（adb server），子进程继承管道写端后
  `readDataToEndOfFile` 永远等不到 EOF，整个流程卡死。改成重定向到临时文件 + 轮询超时
- **改 `bluestacks.conf` 必须先退出 BlueStacks**：它退出时会回写配置。优雅退出用
  `NSRunningApplication.terminate()`（不需要 TCC 权限，比 osascript 可靠），然后轮询等进程真正消失
- **点完「确定」后不能立刻 `open -a`**：VM 还在关闭中，启动会被吞掉。
  必须等进程真正退出（轮询 `isRunning()`）+ 4 秒收尾，再启动，并在 12 秒后确认没起来就补一次
- 图标描边不要用 `ImageDraw.line(joint="curve")` 画折线，会有毛刺；
  用「外轮廓实心 + 法线等宽内缩」两层 polygon 填充
