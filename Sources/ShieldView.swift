// ShieldView.swift
// 用途：更新弹窗屏蔽的完整界面——状态检测、启用/放开/还原、备份管理、说明
//       逻辑来自「BlueStacks更新屏蔽器」：改写云端地址到本机无效端口 + 伪装版本号，
//       使 BlueStacks 的升级检查必然失败，从而不再弹「有可用更新」。
// 调用时机：主界面「更新屏蔽…」按钮

import SwiftUI
import AppKit

/// 一条可还原的备份
struct ShieldBackup: Identifiable {
    let url: URL
    let date: Date
    let source: String      // 「本工具」或「BlueStacks 自带」
    var id: String { url.path }

    var displayDate: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }
}

/// 屏蔽状态快照
struct ShieldState {
    var confExists = false
    var cloudURL = ""
    var version = ""
    var launcherVersion = ""
    var realVersion = ""          // 从备份里读到的真实版本
    var bsRunning = false
    var backupCount = 0

    var isBlocked: Bool {
        cloudURL.hasPrefix("http://127.0.0.1") || cloudURL.hasPrefix("http://localhost")
    }
    var isVersionFaked: Bool {
        version.hasPrefix("5.21.999") || launcherVersion.hasPrefix("5.21.999")
    }
    var summary: String {
        if !confExists { return "配置文件不存在（请先启动一次 BlueStacks）" }
        if isBlocked && isVersionFaked { return "已启用屏蔽：云端地址指向本机无效端口，版本号已伪装" }
        if isBlocked { return "仅云端地址被屏蔽（版本号未伪装）" }
        if isVersionFaked { return "仅版本号被伪装（云端地址未屏蔽）" }
        return "未启用屏蔽，会向云端检查更新并弹窗"
    }
}

struct ShieldView: View {
    @State private var state = ShieldState()
    @State private var backups: [ShieldBackup] = []
    @State private var working = false
    @State private var message = ""

    private let confPath = "/Users/Shared/Library/Application Support/BlueStacks/bluestacks.conf"
    private let bsApp = "/Applications/BlueStacks.app"
    private let deadURL = "http://127.0.0.1:9"
    private let officialURL = "https://cloud.bluestacks.com"
    private let fakeVersion = "5.21.999.9999"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    statusSection
                    actionSection
                    backupSection
                    noteSection
                }
                .padding(16)
            }
            Divider()
            footer
        }
        .frame(width: 660, height: 640)
        .onAppear {
            refresh()
            // 自动化验收通道：defaults 里 testShieldAction=block|unblockURLOnly|restoreAll 时自动执行一次
            if let act = UserDefaults.standard.string(forKey: "testShieldAction") {
                UserDefaults.standard.removeObject(forKey: "testShieldAction")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    self.runAction(act)
                }
            }
        }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("更新弹窗屏蔽")
                    .font(.system(size: 14, weight: .semibold))
                Text("改写 BlueStacks 的云端地址与版本号，让升级检查必然失败，不再弹「有可用更新」")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("刷新") { refresh() }
                .disabled(working)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - 状态

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("状态")

            row("配置文件", confPath, mono: true)
            row("BlueStacks", state.bsRunning ? "正在运行（修改前会先请求退出）" : "当前未运行，可安全修改配置",
                color: state.bsRunning ? .orange : .secondary)
            row("屏蔽状态", state.summary,
                color: state.isBlocked && state.isVersionFaked ? .green : .secondary)
            row("云端地址", state.cloudURL.isEmpty ? "—" : state.cloudURL, mono: true)
            row("版本号", state.version.isEmpty ? "—" : state.version, mono: true)
            if !state.realVersion.isEmpty {
                row("真实版本", state.realVersion + "（取自备份）", mono: true, color: .secondary)
            }
        }
    }

    // MARK: - 操作

    private var actionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("操作")
            HStack(spacing: 8) {
                Button("启用屏蔽") { apply(.block) }
                    .disabled(working || !state.confExists)
                    .help("改写云端地址到本机无效端口，并把版本号伪装为 5.21.999.9999")
                Button("临时放开云接口") { apply(.unblockURLOnly) }
                    .disabled(working || !state.confExists)
                    .help("只把云端地址改回官方，不动版本号——用于在「手机」面板拉取机型列表")
                Button("恢复原状") { apply(.restoreAll) }
                    .disabled(working || !state.confExists)
                    .help("云端地址与版本号都还原为备份里的原始值")
                if working { ProgressView().scaleEffect(0.6).frame(width: 16) }
            }
            Text("启用屏蔽后，商店登录与云同步会一并失效（该地址同时用于这些功能），可随时恢复。")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 备份

    private var backupSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                sectionTitle("备份（\(backups.count) 个）")
                Spacer()
                Button("打开备份目录") { openBackupDir() }
                    .font(.system(size: 11))
            }
            if backups.isEmpty {
                Text("还没有备份。点击「启用屏蔽」或「恢复原状」时会自动创建。")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            } else {
                ForEach(backups.prefix(6)) { b in
                    HStack(spacing: 8) {
                        Text(b.displayDate)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(width: 118, alignment: .leading)
                        Text(b.source)
                            .font(.system(size: 10.5))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        Text(b.url.lastPathComponent)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("还原") { restore(b) }
                            .font(.system(size: 11))
                            .disabled(working)
                    }
                }
            }
            Text("还原会把选中备份整份复制回配置文件，需先退出 BlueStacks，否则会被它退出时重写覆盖。")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 说明

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionTitle("说明")
            bullet("只改写本机的明文配置文件，不修改、不打包、不分发 BlueStacks 的任何文件。")
            bullet("无需管理员密码，与系统无关；所有改动都可通过上方备份还原。")
            bullet("本工具为个人开发的非官方工具，与 BlueStacks / now.gg 无任何隶属、授权或关联关系。")
        }
    }

    private var footer: some View {
        HStack {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .lineLimit(2)
            Spacer()
            Button("关闭") { NSApp.keyWindow?.close() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - 小工具视图

    private func sectionTitle(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(.secondary)
    }

    private func row(_ label: String, _ value: String, mono: Bool = false, color: Color = .primary) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)
                .frame(width: 68, alignment: .leading)
            Text(value)
                .font(.system(size: mono ? 10.5 : 11.5, design: mono ? .monospaced : .default))
                .foregroundColor(color)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func bullet(_ s: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Text("·").font(.system(size: 11))
            Text(s)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 读状态

    private func refresh() {
        var st = ShieldState()
        st.confExists = FileManager.default.fileExists(atPath: confPath)
        st.bsRunning = !NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.now.gg.BlueStacks").isEmpty

        if st.confExists, let text = try? String(contentsOfFile: confPath, encoding: .utf8) {
            st.cloudURL = value(of: "bst.bluestacks_cloud_url", in: text)
            st.version = value(of: "bst.version", in: text)
            st.launcherVersion = value(of: "bst.launcher_version", in: text)
        }
        backups = loadBackups()
        st.backupCount = backups.count
        // 真实版本：遍历所有备份（新的在前），取第一个未被伪装的版本号。
        // 不能只看最新那份——刚启用屏蔽后生成的最新备份里存的也是伪装值。
        for b in backups {
            guard let t = try? String(contentsOf: b.url, encoding: .utf8) else { continue }
            let v = value(of: "bst.version", in: t)
            if !v.isEmpty && !v.hasPrefix("5.21.999") {
                st.realVersion = v
                break
            }
        }
        state = st
    }

    private func value(of key: String, in text: String) -> String {
        for line in text.split(separator: "\n") where line.hasPrefix(key + "=") {
            return line.components(separatedBy: "=").dropFirst()
                .joined(separator: "=")
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return ""
    }

    // MARK: - 备份列表

    private func loadBackups() -> [ShieldBackup] {
        var out: [ShieldBackup] = []
        let fm = FileManager.default

        // ① 本工具备份目录
        let ours = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BlueStacksRoot助手/原版initrd")
        if let files = try? fm.contentsOfDirectory(at: ours, includingPropertiesForKeys: [.contentModificationDateKey]) {
            for f in files where f.lastPathComponent.hasPrefix("bluestacks.conf") {
                let d = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
                out.append(ShieldBackup(url: f, date: d, source: "本工具"))
            }
        }

        // ② BlueStacks 自带的 .backup / .bak（早期手动方案）
        let bsDir = URL(fileURLWithPath: "/Users/Shared/Library/Application Support/BlueStacks")
        if let files = try? fm.contentsOfDirectory(at: bsDir, includingPropertiesForKeys: [.contentModificationDateKey]) {
            for f in files {
                let n = f.lastPathComponent
                guard n.hasPrefix("bluestacks.conf.backup") || n.hasPrefix("bluestacks.conf.bak") else { continue }
                let d = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
                out.append(ShieldBackup(url: f, date: d, source: "BlueStacks 自带"))
            }
        }
        return out.sorted { $0.date > $1.date }
    }

    // MARK: - 动作

    enum Mode { case block, unblockURLOnly, restoreAll }

    /// 供自动化验收调用（只在测试通道里用）
    func runAction(_ name: String) {
        switch name {
        case "block": apply(.block)
        case "unblockURLOnly": apply(.unblockURLOnly)
        case "restoreAll": apply(.restoreAll)
        default: break
        }
    }

    private func apply(_ mode: Mode) {
        guard !working else { return }
        working = true
        message = "正在处理…"
        DispatchQueue.global(qos: .userInitiated).async {
            // 1) 先让 BlueStacks 退出，否则它退出时会重写配置覆盖本次修改
            if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.now.gg.BlueStacks").isEmpty {
                for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.now.gg.BlueStacks") {
                    app.terminate()
                }
                let deadline = Date().addingTimeInterval(60)
                while Date() < deadline &&
                        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.now.gg.BlueStacks").isEmpty {
                    Thread.sleep(forTimeInterval: 1)
                }
                if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.now.gg.BlueStacks").isEmpty {
                    DispatchQueue.main.async {
                        self.working = false
                        self.message = "BlueStacks 没有在 60 秒内退出，请在活动监视器中手动结束后重试"
                    }
                    return
                }
                Thread.sleep(forTimeInterval: 3)
            }

            // 2) 备份
            guard let text = try? String(contentsOfFile: self.confPath, encoding: .utf8) else {
                DispatchQueue.main.async { self.working = false; self.message = "无法读取配置文件（权限不足？）" }
                return
            }
            let bak = self.makeBackup(text)
            if bak == nil {
                DispatchQueue.main.async { self.working = false; self.message = "备份失败，已中止修改" }
                return
            }

            // 3) 改写
            var t = text
            switch mode {
            case .block:
                t = self.set("bst.bluestacks_cloud_url", self.deadURL, in: t)
                t = self.set("bst.version", self.fakeVersion, in: t)
                t = self.set("bst.launcher_version", self.fakeVersion, in: t)
            case .unblockURLOnly:
                t = self.set("bst.bluestacks_cloud_url", self.officialURL, in: t)
            case .restoreAll:
                // 从最新备份里取原始值还原
                let origin = self.latestOriginalValues()
                t = self.set("bst.bluestacks_cloud_url", origin.url.isEmpty ? self.officialURL : origin.url, in: t)
                if !origin.version.isEmpty {
                    t = self.set("bst.version", origin.version, in: t)
                    t = self.set("bst.launcher_version", origin.version, in: t)
                }
            }

            do {
                try t.write(toFile: self.confPath, atomically: true, encoding: .utf8)
            } catch {
                DispatchQueue.main.async { self.working = false; self.message = "写入失败：\(error.localizedDescription)" }
                return
            }

            // 4) 回读校验
            let after = (try? String(contentsOfFile: self.confPath, encoding: .utf8)) ?? ""
            let ok: Bool
            switch mode {
            case .block:
                ok = self.value(of: "bst.bluestacks_cloud_url", in: after) == self.deadURL
                    && self.value(of: "bst.version", in: after) == self.fakeVersion
            case .unblockURLOnly:
                ok = self.value(of: "bst.bluestacks_cloud_url", in: after).contains("cloud.bluestacks.com")
            case .restoreAll:
                ok = !self.value(of: "bst.bluestacks_cloud_url", in: after).hasPrefix("http://127.0.0.1")
            }

            DispatchQueue.main.async {
                self.working = false
                self.message = ok
                    ? (mode == .block ? "已启用屏蔽，备份已保存" : "已恢复原状，云端功能将重新可用")
                    : "回读校验不一致，请检查配置文件"
                self.refresh()
            }
        }
    }

    /// 写备份到本工具目录，返回路径
    private func makeBackup(_ text: String) -> String? {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BlueStacksRoot助手/原版initrd")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd_HHmmss"
        let url = dir.appendingPathComponent("bluestacks.conf_屏蔽备份_\(f.string(from: Date())).conf")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url.path
        } catch { return nil }
    }

    /// 从备份里找原始云端地址与版本号（跳过被伪装的值）
    private func latestOriginalValues() -> (url: String, version: String) {
        for b in backups {
            guard let t = try? String(contentsOf: b.url, encoding: .utf8) else { continue }
            let u = value(of: "bst.bluestacks_cloud_url", in: t)
            let v = value(of: "bst.version", in: t)
            if !u.hasPrefix("http://127.0.0.1") && !v.hasPrefix("5.21.999") {
                return (u, v)
            }
        }
        return ("", "")
    }

    /// 改写配置里某个键的整行值
    private func set(_ key: String, _ value: String, in text: String) -> String {
        let pattern = "(?m)^" + NSRegularExpression.escapedPattern(for: key) + "=\"[^\"]*\""
        guard let re = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return re.stringByReplacingMatches(in: text, options: [], range: range,
                                           withTemplate: key + "=\"" + value + "\"")
    }

    private func restore(_ b: ShieldBackup) {
        guard !working else { return }
        working = true
        message = "正在还原…"
        DispatchQueue.global(qos: .userInitiated).async {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.now.gg.BlueStacks").isEmpty {
                for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.now.gg.BlueStacks") {
                    app.terminate()
                }
                let deadline = Date().addingTimeInterval(60)
                while Date() < deadline &&
                        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.now.gg.BlueStacks").isEmpty {
                    Thread.sleep(forTimeInterval: 1)
                }
                Thread.sleep(forTimeInterval: 3)
            }
            guard let text = try? String(contentsOf: b.url, encoding: .utf8) else {
                DispatchQueue.main.async { self.working = false; self.message = "读取备份失败" }
                return
            }
            do {
                try text.write(toFile: self.confPath, atomically: true, encoding: .utf8)
                DispatchQueue.main.async {
                    self.working = false
                    self.message = "已还原：\(b.url.lastPathComponent)"
                    self.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self.working = false
                    self.message = "还原失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func openBackupDir() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BlueStacksRoot助手/原版initrd")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
        message = "已打开备份目录"
    }
}

/// 屏蔽窗口单例
final class ShieldWindow {
    private static var window: NSWindow?

    static func show() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingController(rootView: ShieldView())
        let w = NSWindow(contentViewController: hosting)
        w.title = "更新弹窗屏蔽"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }
}
