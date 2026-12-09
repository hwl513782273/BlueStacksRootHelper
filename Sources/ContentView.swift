// ContentView.swift
// 用途：主界面——四步流程卡片、实时日志、操作按钮
// 调用时机：App 启动后作为主窗口内容

import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject private var engine = Engine.shared
    @State private var showAbout = false

    // 四个步骤的固定标题与副标题
    /// 版本号（显示在标题后面）
    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    private let stepTitles = ["检查环境", "启用 Root 权限开关", "给引导镜像打补丁", "安装 Kitsune Mask 与 MT 管理器", "修复运行环境"]
    private let stepHints = [
        "确认 BlueStacks 版本、运行状态、镜像是否已处理",
        "打开 BlueStacks 设置里的「启用 Root 权限」（需先退出 BlueStacks）",
        "备份原版 → 注入 magisk → 自校验 → 写回 app 包",
        "遍历目标实例，把 33KB 的 stub 换成完整版并装你选的 APK",
        "自动点一次「确定」，让 Magisk 完成额外安装"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            configSection
            Divider()
            stepsSection
            Divider()
            logSection
            Divider()
            bottomBar
        }
        .frame(minWidth: 720, minHeight: 860)
        .onAppear { engine.refreshCloudState() }
    }

    // MARK: - 顶部标题

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                // 用垂直居中对齐：firstTextBaseline 会让带内边距的标签整体偏低
                HStack(alignment: .center, spacing: 6) {
                    Text("BlueStacks Root 助手")
                        .font(.system(size: 17, weight: .semibold))
                    Text(appVersion)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.secondary.opacity(0.12))
                        )
                }
                Text("给 BlueStacks Air 开启 root，并装好 Kitsune Mask 与 MT 管理器")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(engine.statusLine)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                if engine.busy {
                    ProgressView().scaleEffect(0.6).frame(height: 12)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - 配置区（ADB 地址 / MT 管理器）

    private var configSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("ADB 地址")
                    .font(.system(size: 12))
                    .frame(width: 64, alignment: .leading)
                TextField("留空自动探测，例：127.0.0.1:5555", text: $engine.adbInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .disabled(engine.busy)
                Button("检测") { engine.probe() }
                    .disabled(engine.busy)
            }

            HStack(spacing: 8) {
                Text("MT 管理器")
                    .font(.system(size: 12))
                    .frame(width: 64, alignment: .leading)
                Text(engine.mtApkPath.isEmpty
                     ? "未选择（流程第 4 步将跳过安装）"
                     : URL(fileURLWithPath: engine.mtApkPath).lastPathComponent)
                    .font(.system(size: 12))
                    .foregroundColor(engine.mtApkPath.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("选择 APK…") { pickMT() }
                    .disabled(engine.busy)
                if !engine.mtApkPath.isEmpty {
                    Button("清除") { engine.mtApkPath = "" }
                        .disabled(engine.busy)
                }
            }

            HStack(spacing: 8) {
                Text("更新屏蔽")
                    .font(.system(size: 12))
                    .frame(width: 64, alignment: .leading)
                Text(engine.cloudURLState)
                    .font(.system(size: 12))
                    .foregroundColor(engine.cloudURLState.hasPrefix("已屏蔽") ? .secondary : .primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("打开面板…") { ShieldWindow.show() }
                    .disabled(engine.busy)
                    .help("更新弹窗屏蔽：启用/放开/还原、备份管理、说明")
            }

            HStack(spacing: 8) {
                Text("安装 APK")
                    .font(.system(size: 12))
                    .frame(width: 64, alignment: .leading)
                Text(engine.lastApkName.isEmpty
                     ? "手动装：选任意 APK 直接 adb 安装（与上面的 MT 管理器互不影响）"
                     : "上次：\(engine.lastApkName)")
                    .font(.system(size: 12))
                    .foregroundColor(engine.lastApkName.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("选择 APK 并安装…") { pickAndInstallAPK() }
                    .disabled(engine.busy)
                    .help("选择任意 APK，用它 adb install -r 到目标实例（填了 ADB 地址只装那一个，否则装所有在线实例）")
            }

            HStack(spacing: 8) {
                Text("共享文件夹")
                    .font(.system(size: 12))
                    .frame(width: 64, alignment: .leading)
                Text("…/BlueStacks/Engine/UserData/SharedFolder")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(engine.sharedFolderPath + "\n安卓内对应 /mnt/macos/BstSharedFolder，所有多开实例共用")
                Button("在访达打开") { engine.openSharedFolder() }
                    .disabled(engine.busy)
                    .help("打开宿主机上的 BstSharedFolder，往里面丢文件安卓立刻可见")
                Button("复制路径") { engine.copySharedFolderPath() }
                    .disabled(engine.busy)
            }

            // BlueStacks 自带的两个入口，作为提示列出来
            VStack(alignment: .leading, spacing: 2) {
                Text("BlueStacks 内也有入口：")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Text("· 快捷键  Ctrl + Shift + 6  →  打开媒体文件夹（Open media folder）")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Text("· 右侧工具栏「媒体管理器 Media Manager」→  拖进窗口的文件都在这里")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .padding(.leading, 72)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    /// 选任意 APK 并立即安装
    private func pickAndInstallAPK() {
        let panel = NSOpenPanel()
        panel.title = "选择要安装的 APK"
        panel.prompt = "安装"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "选择要装进 BlueStacks 的 APK 文件"
        if panel.runModal() == .OK, let url = panel.url {
            engine.installAPK(at: url.path)
        }
    }

    /// 打开文件面板选 MT 管理器 APK
    private func pickMT() {
        let panel = NSOpenPanel()
        panel.title = "选择 MT 管理器 APK"
        panel.prompt = "选择"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "选择要装进模拟器的 APK 文件（建议 .apk）"
        if panel.runModal() == .OK, let url = panel.url {
            engine.mtApkPath = url.path
        }
    }

    // MARK: - 步骤列表

    private var stepsSection: some View {
        VStack(spacing: 8) {
            ForEach(0..<5, id: \.self) { i in
                stepRow(index: i)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func stepRow(index i: Int) -> some View {
        let state = engine.steps[i]
        return HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.secondary.opacity(0.12))
                    .frame(width: 24, height: 24)
                if case .running = state {
                    ProgressView().scaleEffect(0.5)
                } else {
                    Text("\(i + 1)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(stepTitles[i])
                    .font(.system(size: 13, weight: .medium))
                Text(detailText(for: state) ?? stepHints[i])
                    .font(.system(size: 11.5))
                    .foregroundColor(detailColor(for: state))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            statusIcon(for: state)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.06))
        )
    }

    private func detailText(for state: StepState) -> String? {
        switch state {
        case .done(let m), .skipped(let m), .failed(let m): return m
        default: return nil
        }
    }

    private func detailColor(for state: StepState) -> Color {
        switch state {
        case .failed: return .red
        case .done: return .green
        default: return .secondary
        }
    }

    @ViewBuilder
    private func statusIcon(for state: StepState) -> some View {
        switch state {
        case .idle:
            Image(systemName: "circle")
                .foregroundColor(.secondary.opacity(0.5))
        case .running:
            Image(systemName: "arrow.triangle.2.circlepath")
                .foregroundColor(.accentColor)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
        case .skipped:
            Image(systemName: "minus.circle.fill").foregroundColor(.secondary)
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundColor(.red)
        }
    }

    // MARK: - 日志

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("运行日志")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                Button("清空") { engine.logText = "" }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
            }
            ScrollViewReader { proxy in
                ScrollView {
                    Text(engine.logText.isEmpty ? "（尚未开始）" : engine.logText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(engine.logText.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(8)
                        .id("logBottom")
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2)))
                .onChange(of: engine.logText) { _ in
                    withAnimation { proxy.scrollTo("logBottom", anchor: .bottom) }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity)
    }

    // MARK: - 底部按钮

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button {
                showAbout = true
            } label: {
                Label("关于", systemImage: "info.circle")
            }
            .buttonStyle(.link)
            .sheet(isPresented: $showAbout) { AboutView() }

            Button {
                ReleaseLinksWindow.show()
            } label: {
                Label("版本下载…", systemImage: "arrow.down.circle")
            }
            .buttonStyle(.link)
            .help("查找 BlueStacks Air 各版本官方安装包直链，可下载旧版本")

            Spacer()

            if engine.needsMoreFix > 0 {
                Button("继续修复下一个（剩 \(engine.needsMoreFix) 个）") {
                    engine.runFixOnly()
                }
                .disabled(engine.busy)
            }

            Button("一键开始") {
                engine.runAll()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(engine.busy)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}
