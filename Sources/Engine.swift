// Engine.swift
// 用途：BlueStacksRoot助手 的核心逻辑引擎——四步流水线（检查 / 打补丁 / 装应用 / 修复环境）
//       所有系统操作都通过 Process 调用 shell 或内置 adb 完成，结果以 @Published 推给界面。
// 调用时机：由 ContentView 的「开始」按钮触发 run()；单步重试调用 runSingle(_:)。

import Foundation
import AppKit

// MARK: - 步骤状态

/// 单个步骤的运行状态，驱动界面上的图标与文案
enum StepState: Equatable {
    case idle            // 未开始
    case running         // 进行中
    case done(String)    // 成功（附带说明）
    case skipped(String) // 无需处理（附带原因）
    case failed(String)  // 失败（附带原因）

    /// 是否已经结束（成功/跳过/失败都算结束）
    var isFinished: Bool {
        switch self {
        case .idle, .running: return false
        default: return true
        }
    }
}

/// 一个 BlueStacks 多开实例
struct BSInstance {
    let name: String   // 实例名，如 Tiramisu64_1
    let port: Int      // ADB 端口
}

// MARK: - 引擎

final class Engine: ObservableObject {

    /// 全局单例：界面与 AppDelegate（自动化测试通道）共用同一个引擎
    static let shared = Engine()

    // 界面绑定的状态
    @Published var steps: [StepState] = [.idle, .idle, .idle, .idle, .idle]
    @Published var logText: String = ""
    @Published var busy: Bool = false
    @Published var statusLine: String = "准备就绪"
    @Published var needsMoreFix: Int = 0   // 还有几个实例没做「修复运行环境」
    @Published var adbInput: String = ""    // 用户手填的 ADB 地址，留空则自动探测所有实例
    @Published var mtApkPath: String = ""   // 用户选择的 MT 管理器 APK，空则跳过安装

    // 固定路径
    let bsApp = "/Applications/BlueStacks.app"
    let confPath = "/Users/Shared/Library/Application Support/BlueStacks/bluestacks.conf"

    /// 实际使用的配置路径：环境变量 BSROOT_CONF_PATH 可指向副本，用于自动化测试时不碰真文件
    var effectiveConfPath: String {
        if let p = ProcessInfo.processInfo.environment["BSROOT_CONF_PATH"], !p.isEmpty { return p }
        return confPath
    }
    let magiskPkg = "io.github.huskydg.magisk"
    let wantMagiskVer = "v27.2-kitsune-4"

    /// 原版镜像备份目录（带版本号与时间戳，永不覆盖）
    var backupDir: String {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BlueStacksRoot助手/原版initrd")
        return base.path
    }

    // 内置资源路径
    var resPath: String { Bundle.main.resourcePath ?? "" }
    var adbPath: String { resPath + "/bin/adb" }
    var payloadPath: String { resPath + "/payload" }
    var scriptPath: String { resPath + "/scripts/patch_initrd.sh" }

    private let queue = DispatchQueue(label: "bsroot.engine", qos: .userInitiated)

    // MARK: - 日志

    /// 日志文件路径：~/Library/Application Support/BlueStacksRoot助手/运行日志.log
    var logFilePath: String {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BlueStacksRoot助手")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("运行日志.log").path
    }

    private func log(_ text: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        let line = "[\(f.string(from: Date()))] \(text)\n"
        DispatchQueue.main.async { self.logText += line }

        // 同时追加写入日志文件（用户反馈问题时可直接发这个文件）
        let path = logFilePath
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: path),
               let h = FileHandle(forWritingAtPath: path) {
                h.seekToEndOfFile()
                h.write(data)
                h.closeFile()
            } else {
                try? data.write(to: URL(fileURLWithPath: path))
            }
        }
    }

    private func setStep(_ index: Int, _ state: StepState) {
        DispatchQueue.main.async { self.steps[index] = state }
    }

    private func setStatus(_ s: String) {
        DispatchQueue.main.async { self.statusLine = s }
    }

    // MARK: - 进程执行

    /// 执行一段 shell 命令，返回（退出码, 合并输出）
    /// - 输出重定向到临时文件而不是管道：adb 会派生子进程（如 adb server），
    ///   子进程继承管道写端后 readDataToEndOfFile 永远等不到 EOF，会把整个流程卡死
    /// - 带超时：超时直接 terminate，返回退出码 -2
    /// - Parameters:
    ///   - cmd: 要执行的命令（用 /bin/bash -c 运行）
    ///   - env: 追加的环境变量
    ///   - timeout: 超时秒数，默认 60
    @discardableResult
    func sh(_ cmd: String, env: [String: String]? = nil, timeout: TimeInterval = 60) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", cmd]
        if let env = env {
            var e = ProcessInfo.processInfo.environment
            for (k, v) in env { e[k] = v }
            p.environment = e
        }

        let tmp = NSTemporaryDirectory() + "bsroot_out_\(UUID().uuidString).txt"
        FileManager.default.createFile(atPath: tmp, contents: nil)
        defer { try? FileManager.default.removeItem(atPath: tmp) }
        guard let fh = FileHandle(forWritingAtPath: tmp) else { return (-1, "无法创建临时文件") }
        p.standardOutput = fh
        p.standardError = fh

        do {
            try p.run()
        } catch {
            fh.closeFile()
            return (-1, "启动进程失败：\(error.localizedDescription)")
        }

        let deadline = Date().addingTimeInterval(timeout)
        var timedOut = false
        while p.isRunning {
            if Date() > deadline {
                timedOut = true
                p.terminate()
                break
            }
            Thread.sleep(forTimeInterval: 0.15)
        }
        p.waitUntilExit()
        fh.closeFile()

        let out = (try? String(contentsOfFile: tmp, encoding: .utf8)) ?? ""
        if timedOut {
            log("⚠️ 命令超时（\(Int(timeout))s）：\(cmd.prefix(120))")
            return (-2, out)
        }
        return (p.terminationStatus, out)
    }

    /// 调用内置 adb；install 这类慢命令给更长的超时
    @discardableResult
    func adb(_ args: [String]) -> (Int32, String) {
        let slow = args.contains("install")
        return sh("'\(adbPath)' " + args.map { "'" + $0 + "'" }.joined(separator: " "),
                  timeout: slow ? 240 : 60)
    }

    /// 针对某个实例端口执行 adb
    @discardableResult
    func adb(port: Int, _ args: [String]) -> (Int32, String) {
        return adb(["-s", "127.0.0.1:\(port)"] + args)
    }

    // MARK: - 环境探测

    /// BlueStacks 是否在运行
    func isRunning() -> Bool {
        // 仅测试用：BSROOT_IGNORE_RUNNING=1 时假装 BlueStacks 没在跑，
        // 便于在配置副本上验证「写入 Root 开关」这条路径
        if ProcessInfo.processInfo.environment["BSROOT_IGNORE_RUNNING"] == "1" { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: "com.now.gg.BlueStacks").isEmpty
    }

    /// 读 BlueStacks 版本号
    func bsVersion() -> String {
        let (_, out) = sh("/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' '\(bsApp)/Contents/Info.plist' 2>/dev/null")
        let v = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? "未知" : v
    }

    /// 从 bluestacks.conf 解析所有实例及其 ADB 端口
    func allInstances() -> [BSInstance] {
        guard let text = try? String(contentsOfFile: effectiveConfPath, encoding: .utf8) else { return [] }
        var result: [BSInstance] = []
        let pattern = #"^bst\.instance\.([^.]+)\.adb_port="(\d+)"$"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        let ns = text as NSString
        for m in re.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) {
            guard m.numberOfRanges == 3 else { continue }
            let name = ns.substring(with: m.range(at: 1))
            let port = Int(ns.substring(with: m.range(at: 2))) ?? 0
            if port > 0 { result.append(BSInstance(name: name, port: port)) }
        }
        return result
    }

    /// 解析用户手填的 ADB 地址；支持 "127.0.0.1:5555"、"localhost:5555"、"5555" 三种写法
    /// 返回 nil 表示留空或格式不合法（此时走自动探测）
    func manualInstance() -> BSInstance? {
        var s = adbInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: "adb://", with: "")

        // 只写了端口
        if !s.contains(":") {
            if let p = Int(s), p > 0, p < 65536 { return BSInstance(name: "手动", port: p) }
            return nil
        }
        let parts = s.split(separator: ":")
        guard parts.count == 2, let p = Int(parts[1]), p > 0, p < 65536 else { return nil }
        return BSInstance(name: "手动", port: p)
    }

    /// 本次要操作的实例列表：填了地址就只操作那一个，否则用配置里所有实例
    func targetInstances() -> [BSInstance] {
        if let m = manualInstance() { return [m] }
        return allInstances()
    }

    /// 判定某个端口当前是否在线（连得上且状态为 device）
    func isOnline(port: Int) -> Bool {
        _ = adb(["connect", "127.0.0.1:\(port)"])
        let (_, out) = adb(["devices"])
        return out.split(separator: "\n").contains { line in
            let parts = line.split(separator: "\t")
            return parts.count >= 2 && parts[0] == "127.0.0.1:\(port)"
                && parts[1].trimmingCharacters(in: .whitespaces) == "device"
        }
    }

    /// 探测哪些实例当前在线（能连上 ADB 且状态为 device）
    func onlineInstances() -> [BSInstance] {
        return targetInstances().filter { isOnline(port: $0.port) }
    }

    /// 只做连接检测，不修改任何东西——给界面上的「检测」按钮用
    func probe() {
        guard !busy else { return }
        DispatchQueue.main.async {
            self.busy = true
            self.statusLine = "正在检测 ADB 连接…"
        }
        queue.async {
            self.log("=== 检测 ADB 连接 ===")
            let targets = self.targetInstances()
            if targets.isEmpty {
                self.log("✗ 没读到任何实例端口，请检查 BlueStacks 配置或手填地址")
            }
            for inst in targets {
                if self.isOnline(port: inst.port) {
                    let (_, rel) = self.adb(port: inst.port, ["shell", "getprop ro.build.version.release"])
                    let (ok, ver) = self.queryManagerVersion(port: inst.port)
                    let mgr = !ok ? "系统未就绪" : (ver.isEmpty ? "未安装" : ver)
                    self.log("✓ 127.0.0.1:\(inst.port)（\(inst.name)）在线，Android \(rel.trimmingCharacters(in: .whitespacesAndNewlines))，管理器：\(mgr)")
                } else {
                    self.log("✗ 127.0.0.1:\(inst.port)（\(inst.name)）连不上")
                }
            }
            DispatchQueue.main.async {
                self.busy = false
                self.statusLine = "检测完成"
            }
        }
    }

    /// 系统是否真正启动完成：boot_completed=1 且包管理服务可用
    /// 只判断 ADB 的 device 状态是不够的——刚开机时 adbd 已在线但 pm 还没起来，
    /// 此时 adb install / dumpsys package 都会报 "Can't find service: package"
    func isBootCompleted(port: Int) -> Bool {
        let (_, bc) = adb(port: port, ["shell", "getprop sys.boot_completed"])
        guard bc.trimmingCharacters(in: .whitespacesAndNewlines) == "1" else { return false }
        let (c, _) = adb(port: port, ["shell", "pm path android"])
        return c == 0
    }

    /// 等待至少一个实例「系统就绪」，最多等 timeout 秒
    private func waitForBooted(timeout: TimeInterval) -> [BSInstance] {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            var booted: [BSInstance] = []
            for inst in targetInstances() where isOnline(port: inst.port) {
                if isBootCompleted(port: inst.port) { booted.append(inst) }
            }
            if !booted.isEmpty { return booted }
            Thread.sleep(forTimeInterval: 4)
        }
        return []
    }

    /// 查询某个实例上管理器版本
    /// 返回 ok=false 表示「包管理服务还没就绪」，此时绝不能当作未安装去卸载
    func queryManagerVersion(port: Int) -> (ok: Bool, ver: String) {
        let (code, out) = adb(port: port, ["shell", "dumpsys package \(magiskPkg) | grep versionName"])
        if out.contains("Can't find service") || out.contains("Error:") { return (false, "") }
        if code != 0 { return (false, "") }
        let v = out.components(separatedBy: "=").last?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (true, v)
    }

    // MARK: - 主流程

    /// 一键跑完四步
    func runAll() {
        guard !busy else { return }
        DispatchQueue.main.async {
            self.busy = true
            self.steps = [.idle, .idle, .idle, .idle, .idle]
            self.logText = ""
            self.needsMoreFix = 0
        }
        queue.async {
            let ok1 = self.stepCheck()
            let ok2 = ok1 && self.stepRootToggle()
            let ok3 = ok2 && self.stepPatch()
            let ok4 = ok3 && self.stepInstall()
            if ok4 { _ = self.stepFix() }
            self.verifyRootSwitches()
            DispatchQueue.main.async {
                self.busy = false
                self.statusLine = self.needsMoreFix > 0
                    ? "还有 \(self.needsMoreFix) 个实例待修复，启动它后点「继续修复」"
                    : "流程结束"
            }
        }
    }

    /// 流程末尾复核：Root 开关是否还在（防止被 BlueStacks 回写覆盖）
    private func verifyRootSwitches() {
        guard let text = try? String(contentsOfFile: effectiveConfPath, encoding: .utf8) else { return }
        var off: [String] = []
        for inst in allInstances() where !text.contains("bst.instance.\(inst.name).enable_root_access=\"1\"") {
            off.append(inst.name)
        }
        if off.isEmpty {
            log("· 配置复核：所有实例的 Root 开关均为开启状态")
        } else {
            log("⚠️ 配置复核：\(off.joined(separator: "、")) 的 Root 开关被关掉了（可能被 BlueStacks 回写），请再跑一次本工具")
        }
    }

    /// 只重跑「修复运行环境」这一步（多实例时逐个来）
    func runFixOnly() {
        guard !busy else { return }
        DispatchQueue.main.async {
            self.busy = true
            self.steps[4] = .idle
        }
        queue.async {
            _ = self.stepFix()
            DispatchQueue.main.async {
                self.busy = false
                self.statusLine = self.needsMoreFix > 0
                    ? "还有 \(self.needsMoreFix) 个实例待修复，启动它后点「继续修复」"
                    : "流程结束"
            }
        }
    }

    // MARK: - 手动安装 APK

    @Published var lastApkName: String = ""   // 界面上显示上次装的包名

    /// 把任意 APK 用 adb 装进当前目标实例
    /// - 目标：填了 ADB 地址就装那一个，否则装所有在线且系统就绪的实例
    /// - 会先等系统就绪（boot_completed + pm 可用），避免刚开机时安装失败
    func installAPK(at path: String) {
        guard !busy else { return }
        guard FileManager.default.fileExists(atPath: path) else {
            log("✗ 文件不存在：\(path)")
            return
        }
        let name = URL(fileURLWithPath: path).lastPathComponent

        DispatchQueue.main.async {
            self.busy = true
            self.statusLine = "正在安装 \(name)…"
            self.lastApkName = name
        }
        queue.async {
            self.log("=== 安装 APK：\(name) ===")

            // 找可用的目标实例
            var targets: [BSInstance] = []
            for inst in self.targetInstances() where self.isOnline(port: inst.port) {
                if self.isBootCompleted(port: inst.port) { targets.append(inst) }
            }
            // 没就绪就等一会（最多 120 秒）
            if targets.isEmpty {
                self.log("等待模拟器系统就绪…")
                targets = self.waitForBooted(timeout: 120)
            }
            guard !targets.isEmpty else {
                self.log("✗ 没有可用实例：请先启动 BlueStacks，或检查 ADB 地址")
                DispatchQueue.main.async { self.busy = false; self.statusLine = "没有可用实例" }
                return
            }

            var okCount = 0
            for inst in targets {
                self.log("· \(inst.name)（\(inst.port)）安装中…")
                let (code, out) = self.adb(port: inst.port, ["install", "-r", path])
                let text = out.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { self.log(text) }
                if code == 0 && text.contains("Success") {
                    okCount += 1
                    self.log("  ✓ 安装成功")
                } else {
                    // 常见失败原因给个提示
                    if text.contains("INSTALL_FAILED_VERSION_DOWNGRADE") {
                        self.log("  ⚠️ 版本降级被拒，需先卸载旧版")
                    } else if text.contains("INSTALL_FAILED_UPDATE_INCOMPATIBLE") {
                        self.log("  ⚠️ 签名不一致，需先卸载同包名的旧版本")
                    } else if text.contains("INSTALL_FAILED_INSUFFICIENT_STORAGE") {
                        self.log("  ⚠️ 实例存储空间不足")
                    } else {
                        self.log("  ✗ 安装失败（退出码 \(code)）")
                    }
                }
            }
            self.log("=== 完成：\(okCount)/\(targets.count) 个实例安装成功 ===")
            DispatchQueue.main.async {
                self.busy = false
                self.statusLine = okCount == targets.count
                    ? "\(name) 已装到 \(okCount) 个实例"
                    : "\(name)：\(okCount)/\(targets.count) 成功，详见日志"
            }
        }
    }

    // MARK: - 共享文件夹

    /// BlueStacks 的 BstSharedFolder 在宿主机的真实路径
    /// 安卓侧对应 /mnt/macos/BstSharedFolder（9p 挂载，读写）
    /// 注意：这是引擎级公共目录，所有多开实例共用同一个，不是每实例一份
    var sharedFolderPath: String {
        "/Users/Shared/Library/Application Support/BlueStacks/Engine/UserData/SharedFolder"
    }

    /// 共享目录是否存在
    func sharedFolderExists() -> Bool {
        FileManager.default.fileExists(atPath: sharedFolderPath)
    }

    /// 在访达里打开共享文件夹；不存在就先建一个
    func openSharedFolder() {
        let url = URL(fileURLWithPath: sharedFolderPath)
        if !sharedFolderExists() {
            do {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                log("· 共享目录不存在，已新建：\(sharedFolderPath)")
            } catch {
                log("✗ 无法创建共享目录：\(error.localizedDescription)")
                return
            }
        }
        NSWorkspace.shared.open(url)
        log("已在访达打开共享文件夹：\(sharedFolderPath)")
    }

    /// 把共享文件夹路径复制到剪贴板
    func copySharedFolderPath() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(sharedFolderPath, forType: .string)
        log("已复制共享文件夹路径：\(sharedFolderPath)")
    }

    // MARK: - 机型设置：临时放开 / 恢复屏蔽 BlueStacks 云接口

    /// 屏蔽器写入的死地址
    let blockedCloudURL = "http://127.0.0.1:9"
    /// 官方云接口地址
    let officialCloudURL = "https://cloud.bluestacks.com"

    @Published var cloudURLState: String = "未知"   // 显示在界面上

    /// 读当前 cloud_url，刷新界面状态
    func refreshCloudState() {
        guard let text = try? String(contentsOfFile: effectiveConfPath, encoding: .utf8) else {
            DispatchQueue.main.async { self.cloudURLState = "读取失败" }
            return
        }
        let v = currentCloudURL(in: text)
        DispatchQueue.main.async {
            if v == self.blockedCloudURL { self.cloudURLState = "已屏蔽（机型面板不可用）" }
            else if v.contains("cloud.bluestacks.com") { self.cloudURLState = "已放开（可拉机型列表）" }
            else { self.cloudURLState = v.isEmpty ? "未设置" : v }
        }
    }

    private func currentCloudURL(in text: String) -> String {
        for line in text.split(separator: "\n") where line.hasPrefix("bst.bluestacks_cloud_url=") {
            return line.components(separatedBy: "=").dropFirst().joined(separator: "=")
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return ""
    }

    /// 临时放开 / 恢复屏蔽云接口
    /// - Parameter enable: true = 放开（写官方地址）；false = 恢复屏蔽（写 127.0.0.1:9）
    /// 流程：优雅退出 BlueStacks → 改 conf → 回读校验 → 重新启动，避免配置被退出时回写覆盖
    func setCloudURL(enable: Bool) {
        guard !busy else { return }
        DispatchQueue.main.async {
            self.busy = true
            self.statusLine = enable ? "正在放开云接口…" : "正在恢复屏蔽…"
        }
        queue.async {
            let target = enable ? self.officialCloudURL : self.blockedCloudURL
            self.log("=== \(enable ? "临时放开云接口" : "恢复云接口屏蔽") ===")

            // 1) 先退出 BlueStacks，避免它退出时回写覆盖
            if self.isRunning() {
                self.log("正在退出 BlueStacks…")
                for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.now.gg.BlueStacks") {
                    app.terminate()
                }
                let deadline = Date().addingTimeInterval(60)
                while Date() < deadline && self.isRunning() {
                    Thread.sleep(forTimeInterval: 1)
                }
                if self.isRunning() {
                    self.log("⚠️ BlueStacks 没有在 60 秒内退出，请手动 ⌘Q 后重试")
                    DispatchQueue.main.async { self.busy = false; self.statusLine = "BlueStacks 未退出" }
                    return
                }
                Thread.sleep(forTimeInterval: 3)
            }

            // 2) 备份 + 改写
            guard let text = try? String(contentsOfFile: self.effectiveConfPath, encoding: .utf8) else {
                self.log("✗ 读不到配置：\(self.effectiveConfPath)")
                DispatchQueue.main.async { self.busy = false; self.statusLine = "读取配置失败" }
                return
            }
            try? FileManager.default.createDirectory(atPath: self.backupDir, withIntermediateDirectories: true)
            let f = DateFormatter(); f.dateFormat = "yyyyMMdd_HHmmss"
            let bak = self.backupDir + "/bluestacks.conf_云接口_\(f.string(from: Date())).conf"
            try? text.write(toFile: bak, atomically: true, encoding: .utf8)

            let newText = self.replaceKey(text, key: "bst.bluestacks_cloud_url", value: target)
            do {
                try newText.write(toFile: self.effectiveConfPath, atomically: true, encoding: .utf8)
            } catch {
                self.log("✗ 写入失败：\(error.localizedDescription)")
                DispatchQueue.main.async { self.busy = false; self.statusLine = "写入失败" }
                return
            }

            // 3) 回读校验
            let after = (try? String(contentsOfFile: self.effectiveConfPath, encoding: .utf8)) ?? ""
            if self.currentCloudURL(in: after) != target {
                self.log("✗ 回读校验不一致，当前值：\(self.currentCloudURL(in: after))")
                DispatchQueue.main.async { self.busy = false; self.statusLine = "校验失败" }
                return
            }
            self.log("✓ 已写入：bst.bluestacks_cloud_url=\(target)")
            self.log("  原配置备份：\(bak)")
            self.refreshCloudState()

            // 4) 重新启动
            self.log("正在启动 BlueStacks…")
            self.sh("open -a '\(self.bsApp)'")
            if enable {
                self.log("")
                self.log("接下来：打开 BlueStacks → 设置 → 模拟设备 → 选好机型")
                self.log("选完回到本 App 点「恢复屏蔽」，把云接口重新关掉。")
            } else {
                self.log("已恢复屏蔽，云请求重新指向 \(self.blockedCloudURL)")
            }
            DispatchQueue.main.async {
                self.busy = false
                self.statusLine = enable ? "云接口已放开，请去选机型" : "云接口已恢复屏蔽"
            }
        }
    }

    // MARK: - 第 1 步：环境检查

    private func stepCheck() -> Bool {
        setStep(0, .running)
        setStatus("正在检查环境…")
        log("=== 第 1 步：环境检查 ===")

        guard FileManager.default.fileExists(atPath: bsApp) else {
            setStep(0, .failed("未找到 /Applications/BlueStacks.app"))
            log("✗ 没找到 BlueStacks，请先安装 BlueStacks Air")
            return false
        }
        let ver = bsVersion()
        log("BlueStacks 版本：\(ver)")

        if let m = manualInstance() {
            log("使用手填 ADB 地址：127.0.0.1:\(m.port)")
        } else if !adbInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            log("⚠️ ADB 地址格式无法识别，已回退为自动探测。示例：127.0.0.1:5555")
        }

        let running = isRunning()
        log(running ? "当前 BlueStacks 正在运行" : "当前 BlueStacks 未运行")

        guard FileManager.default.fileExists(atPath: scriptPath) else {
            setStep(0, .failed("内置补丁脚本缺失"))
            log("✗ 内置资源不完整：\(scriptPath)")
            return false
        }

        let (code, out) = sh("BS_APP='\(bsApp)' /bin/bash '\(scriptPath)' check")
        let parsed = parseMarkers(out)
        log(out.trimmingCharacters(in: .whitespacesAndNewlines))
        if code != 0 {
            setStep(0, .failed(parsed.err ?? "镜像检测失败"))
            return false
        }
        let patched = (parsed.ok ?? "").contains("已打过补丁")
        setStep(0, .done("BlueStacks \(ver) · " + (patched ? "镜像已打补丁" : "镜像为原版")))
        return true
    }

    // MARK: - 第 2 步：启用 BlueStacks 的 Root 权限开关

    /// 把 bluestacks.conf 里指定 key 的整行值改成 value（只动这一行）
    private func replaceKey(_ text: String, key: String, value: String) -> String {
        let pattern = "(?m)^" + NSRegularExpression.escapedPattern(for: key) + "=\"[^\"]*\""
        guard let re = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return re.stringByReplacingMatches(in: text, options: [], range: range,
                                           withTemplate: key + "=\"" + value + "\"")
    }

    /// 按 ADB 端口反查实例名
    private func instanceName(forPort port: Int, in text: String) -> String? {
        let pattern = "(?m)^bst\\.instance\\.([^.]+)\\.adb_port=\"\(port)\""
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges == 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    /// 第 2 步：打开 BlueStacks 设置里的「启用 Root 权限」
    /// 对应 bluestacks.conf 的 bst.feature.rooting（全局）与 bst.instance.<名>.enable_root_access（每实例）
    /// 注意：BlueStacks 退出时会把内存里的配置写回，所以必须在它关闭状态下改
    private func stepRootToggle() -> Bool {
        setStep(1, .running)
        setStatus("正在开启 BlueStacks 的 Root 权限开关…")
        log("=== 第 2 步：启用 Root 权限开关 ===")

        guard let text = try? String(contentsOfFile: effectiveConfPath, encoding: .utf8) else {
            setStep(1, .failed("读不到 bluestacks.conf"))
            log("✗ 读不到配置：\(effectiveConfPath)")
            return false
        }

        // 目标实例：填了地址就按端口反查那一个，否则全部
        var names: [String] = []
        if let m = manualInstance() {
            if let n = instanceName(forPort: m.port, in: text) {
                names = [n]
            } else {
                log("· 端口 \(m.port) 在配置里没有对应实例，只改全局特性开关")
            }
        } else {
            names = allInstances().map { $0.name }
        }

        // 先看是不是都已经开着
        var need: [String] = []
        if !text.contains("bst.feature.rooting=\"1\"") { need.append("全局特性") }
        for n in names where !text.contains("bst.instance.\(n).enable_root_access=\"1\"") {
            need.append(n)
        }

        if need.isEmpty {
            setStep(1, .done("已全部开启（\(names.count) 个实例）"))
            log("✓ 全局特性与目标实例的 Root 开关都已是开启状态，无需改动")
            return true
        }

        // 实测 BlueStacks 退出时不会回写这个键，所以运行时也允许写；
        // 但仍在日志里提示，并在流程末尾复核一次
        if isRunning() {
            log("· 待开启：\(need.joined(separator: "、"))（BlueStacks 正在运行，仍会直接写入，末尾会复核）")
        }

        // 备份配置文件（带时间戳，永不覆盖）
        let fm = FileManager.default
        try? fm.createDirectory(atPath: backupDir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd_HHmmss"
        let bak = backupDir + "/bluestacks.conf_备份_\(f.string(from: Date())).conf"
        try? text.write(toFile: bak, atomically: true, encoding: .utf8)

        // 改写并写回
        var newText = replaceKey(text, key: "bst.feature.rooting", value: "1")
        for n in names {
            newText = replaceKey(newText, key: "bst.instance.\(n).enable_root_access", value: "1")
        }
        do {
            try newText.write(toFile: effectiveConfPath, atomically: true, encoding: .utf8)
        } catch {
            setStep(1, .failed("写入配置失败：\(error.localizedDescription)"))
            log("✗ 写入失败：\(error.localizedDescription)")
            return false
        }

        // 回读校验
        let after = (try? String(contentsOfFile: effectiveConfPath, encoding: .utf8)) ?? ""
        var allOn = after.contains("bst.feature.rooting=\"1\"")
        for n in names {
            allOn = allOn && after.contains("bst.instance.\(n).enable_root_access=\"1\"")
        }
        if allOn {
            setStep(1, .done("已开启（\(names.count) 个实例）"))
            log("✓ 已写入并校验通过：全局特性=1" + (names.isEmpty ? "" : "，" + names.map { "\($0)=1" }.joined(separator: "、")))
            log("  原配置已备份：\(bak)")
            return true
        }
        setStep(1, .failed("写入后校验不一致"))
        log("✗ 写入后回读校验不一致，请检查配置是否被占用")
        return false
    }

    // MARK: - 第 3 步：打补丁

    private func stepPatch() -> Bool {
        setStep(2, .running)
        setStatus("正在给引导镜像打补丁…")
        log("=== 第 3 步：打补丁 ===")

        // 先看是否已打过补丁：已打过就完全不需要退出 BlueStacks
        let (cc, cout) = sh("BS_APP='\(bsApp)' /bin/bash '\(scriptPath)' check")
        if cc == 0, (parseMarkers(cout).ok ?? "").contains("已打过补丁") {
            setStep(2, .done("已打过补丁，无需重复"))
            log("当前镜像已含 Magisk，跳过打补丁")
            return true
        }

        if isRunning() {
            setStep(2, .failed("请先退出 BlueStacks 再打补丁"))
            log("✗ BlueStacks 正在运行，写镜像会失败。请 ⌘Q 退出后重试")
            return false
        }

        let env = ["BS_APP": bsApp, "PAYLOAD": payloadPath, "BACKUP_DIR": backupDir]
        let (code, out) = sh("/bin/bash '\(scriptPath)' patch", env: env)
        log(out.trimmingCharacters(in: .whitespacesAndNewlines))
        let parsed = parseMarkers(out)

        if code == 0 {
            let msg = parsed.ok ?? "补丁完成"
            if msg.contains("跳过") {
                setStep(2, .done("已打过补丁，无需重复"))
            } else {
                setStep(2, .done("补丁已写入，原版已备份"))
            }
            return true
        }
        setStep(2, .failed(parsed.err ?? "打补丁失败（退出码 \(code)）"))
        return false
    }

    // MARK: - 第 4 步：启动并装应用

    private func stepInstall() -> Bool {
        setStep(3, .running)
        setStatus("正在启动 BlueStacks 并安装应用…")
        log("=== 第 4 步：安装 Kitsune Mask 与 MT 管理器 ===")

        if !isRunning() {
            log("启动 BlueStacks…")
            sh("open -a '\(bsApp)'")
        }
        setStatus("等待模拟器系统就绪（最多 240 秒）…")
        log("等待系统启动完成（boot_completed + 包管理服务就绪）…")
        let online = waitForBooted(timeout: 240)
        if online.isEmpty {
            setStep(3, .failed("等不到模拟器系统就绪"))
            log("✗ 240 秒内没有实例完成启动，请确认 BlueStacks 已正常进入桌面")
            return false
        }
        log("系统就绪的实例：" + online.map { "\($0.name)(\($0.port))" }.joined(separator: "、"))

        var installedAny = false   // 目标实例是否都具备可用管理器
        var didInstall = false     // 本次是否真的装了什么（用于文案区分）
        for inst in online {
            // 3.1 Kitsune Mask：只有确认是 stub（versionName=1.0）才卸载重装；
            //     包管理服务没就绪时一律跳过，绝不误卸
            let (qok, curVer) = queryManagerVersion(port: inst.port)
            if !qok {
                log("⚠️ \(inst.name)：包管理服务尚未就绪，跳过本实例（避免误卸管理器）")
                continue
            }
            if curVer == wantMagiskVer {
                log("· \(inst.name)：Kitsune Mask 已是 \(wantMagiskVer)，跳过")
                installedAny = true
            } else if curVer == "1.0" {
                log("· \(inst.name)：检测到 stub 占位壳（1.0），卸载后装完整版…")
                _ = adb(port: inst.port, ["uninstall", magiskPkg])
                let (ic, iout) = adb(port: inst.port, ["install", "-r", payloadPath + "/magisk.apk"])
                log(iout.trimmingCharacters(in: .whitespacesAndNewlines))
                if ic == 0 { installedAny = true; didInstall = true } else { log("⚠️ \(inst.name) 安装 Kitsune Mask 失败") }
            } else {
                // 未安装，或版本不同：直接覆盖安装（不卸载，保留原有数据）
                log("· \(inst.name)：当前管理器「\(curVer.isEmpty ? "未安装" : curVer)」，安装完整版…")
                let (ic, iout) = adb(port: inst.port, ["install", "-r", payloadPath + "/magisk.apk"])
                log(iout.trimmingCharacters(in: .whitespacesAndNewlines))
                if ic == 0 { installedAny = true; didInstall = true } else { log("⚠️ \(inst.name) 安装 Kitsune Mask 失败") }
            }

            // 3.2 MT 管理器（用户自选文件，未选就跳过）
            let mtPath = mtApkPath
            if mtPath.isEmpty {
                log("· \(inst.name)：未选择 MT 管理器 APK，跳过")
            } else if !FileManager.default.fileExists(atPath: mtPath) {
                log("⚠️ 选定的 MT 管理器文件不存在：\(mtPath)")
            } else {
                log("· \(inst.name)：安装 MT 管理器（\(URL(fileURLWithPath: mtPath).lastPathComponent)）…")
                let (mc, mout) = adb(port: inst.port, ["install", "-r", mtPath])
                log(mout.trimmingCharacters(in: .whitespacesAndNewlines))
                if mc == 0 { didInstall = true } else { log("⚠️ \(inst.name) 安装 MT 管理器失败（可能是系统版本或签名冲突）") }
            }
        }

        if installedAny {
            setStep(3, .done(didInstall ? "已在 \(online.count) 个实例装好" : "\(online.count) 个实例均已就绪"))
            return true
        }
        setStep(3, .failed("管理器安装失败"))
        return false
    }

    // MARK: - 第 5 步：修复运行环境

    private func stepFix() -> Bool {
        setStep(4, .running)
        setStatus("正在完成 Magisk 的额外安装…")
        log("=== 第 5 步：修复运行环境 ===")

        let online = onlineInstances()
        guard let inst = online.first else {
            setStep(4, .failed("没有在线实例"))
            log("✗ 当前没有在线实例，无法继续")
            return false
        }
        log("处理实例：\(inst.name)（端口 \(inst.port)）")

        // 4.1 启动管理器界面
        _ = adb(port: inst.port, ["shell", "am force-stop \(magiskPkg)"])
        _ = adb(port: inst.port, ["shell", "am start -n \(magiskPkg)/com.topjohnwu.magisk.ui.MainActivity"])
        log("已打开 Kitsune Mask，等待弹窗…")
        Thread.sleep(forTimeInterval: 8)

        // 4.2 找「确定」按钮
        guard let bounds = findConfirmButton(port: inst.port) else {
            // 没有弹窗说明已经完成过
            log("未发现「需要修复运行环境」弹窗，判定该实例已完成")
            setStep(4, .done("该实例已完成额外安装"))
            refreshRemainingFixCount(excluding: inst)
            return true
        }
        log("找到弹窗按钮，坐标 \(bounds.x),\(bounds.y)，点击…")
        _ = adb(port: inst.port, ["shell", "input tap \(bounds.x) \(bounds.y)"])

        // 4.3 等 BlueStacks 退出（整机会退出，不只是重启那个实例）
        setStatus("等待 BlueStacks 重启…")
        let quitDeadline = Date().addingTimeInterval(150)
        while Date() < quitDeadline {
            if !isRunning() { break }
            if onlineInstances().isEmpty { break }
            Thread.sleep(forTimeInterval: 3)
        }
        // 等进程真正退出（只看 onlineInstances 会过早，VM 还在关闭中）
        let exitDeadline = Date().addingTimeInterval(150)
        while Date() < exitDeadline && isRunning() {
            Thread.sleep(forTimeInterval: 1)
        }
        Thread.sleep(forTimeInterval: 4)   // 给 VM 收尾留点时间
        log("BlueStacks 已退出，重新启动…")
        sh("open -a '\(bsApp)'")
        // 启动被吞掉时补一次
        Thread.sleep(forTimeInterval: 12)
        if !isRunning() {
            log("· 首次启动未生效，重试一次")
            sh("open -a '\(bsApp)'")
        }

        // 4.4 等回来并校验
        let back = waitForBooted(timeout: 240)
        guard !back.isEmpty else {
            setStep(4, .failed("重启后等不到模拟器上线"))
            log("✗ 重启后 240 秒内没有实例完成启动，请手动打开 BlueStacks 检查")
            return false
        }
        Thread.sleep(forTimeInterval: 6)

        if findConfirmButton(port: back[0].port) != nil {
            setStep(4, .failed("弹窗仍在，额外安装未完成"))
            log("✗ 重启后仍出现「需要修复运行环境」，请手动点一次「确定」")
            return false
        }
        log("✓ 弹窗已消失，额外安装完成")
        let (_, suOut) = adb(port: back[0].port, ["shell", "su -c id"])
        if suOut.contains("uid=0") {
            log("✓ root 验证通过：\(suOut.trimmingCharacters(in: .whitespacesAndNewlines))")
            setStep(4, .done("完成，root 已生效（uid=0）"))
        } else {
            log("· su 未直接放行（Magisk 默认只给 App 授权，属正常）")
            setStep(4, .done("完成，额外安装已生效"))
        }
        refreshRemainingFixCount(excluding: nil)
        return true
    }

    /// 统计还有多少在线实例没做额外安装（用于提示「继续修复」）
    private func refreshRemainingFixCount(excluding: BSInstance?) {
        var need = 0
        for inst in onlineInstances() {
            if let ex = excluding, ex.port == inst.port { continue }
            if findConfirmButton(port: inst.port, launch: false) != nil { need += 1 }
        }
        DispatchQueue.main.async { self.needsMoreFix = need }
    }

    // MARK: - UI 自动化小工具

    /// 在实例里找「确定」按钮，返回屏幕坐标；找不到返回 nil
    /// - Parameter launch: 是否先尝试拉起 Magisk 界面
    private func findConfirmButton(port: Int, launch: Bool = true) -> (x: Int, y: Int)? {
        if launch {
            _ = adb(port: port, ["shell", "uiautomator dump /sdcard/bsroot_ui.xml"])
        } else {
            _ = adb(port: port, ["shell", "uiautomator dump /sdcard/bsroot_ui.xml"])
        }
        let (_, xml) = adb(port: port, ["shell", "cat /sdcard/bsroot_ui.xml"])
        guard xml.contains("需要修复运行环境") || xml.contains("需要下载完整版") else { return nil }

        // 优先找 resource-id 含 dialog_base_button_1 的「确定」
        let pattern = #"text="确定"[^>]*?bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]""#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = xml as NSString
        let matches = re.matches(in: xml, options: [], range: NSRange(location: 0, length: ns.length))
        guard let m = matches.last, m.numberOfRanges == 5 else { return nil }
        let x1 = Int(ns.substring(with: m.range(at: 1))) ?? 0
        let y1 = Int(ns.substring(with: m.range(at: 2))) ?? 0
        let x2 = Int(ns.substring(with: m.range(at: 3))) ?? 0
        let y2 = Int(ns.substring(with: m.range(at: 4))) ?? 0
        return ((x1 + x2) / 2, (y1 + y2) / 2)
    }

    // MARK: - 输出解析

    /// 解析脚本输出的 OK: / ERR: / INFO: 标记
    private func parseMarkers(_ text: String) -> (ok: String?, err: String?, info: [String]) {
        var ok: String?
        var err: String?
        var info: [String] = []
        for line in text.split(separator: "\n") {
            let s = String(line)
            if s.hasPrefix("OK:") { ok = String(s.dropFirst(3)) }
            else if s.hasPrefix("ERR:") { err = String(s.dropFirst(4)) }
            else if s.hasPrefix("INFO:") { info.append(String(s.dropFirst(5))) }
        }
        return (ok, err, info)
    }
}
