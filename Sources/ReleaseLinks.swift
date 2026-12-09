// ReleaseLinks.swift
// 用途：BlueStacks Air 各版本官方安装包直链的列表与下载窗口
//       数据来自官方 CDN 的路径规则：<base>/<版本>/<路径哈希>/BlueStacksInstaller_<版本>.pkg
//       路径哈希不是安装包文件名里的哈希，两者不同，别混用
// 调用时机：由主界面「版本下载…」按钮打开

import SwiftUI
import AppKit

/// 一条版本记录
struct BSRelease: Identifiable {
    let version: String
    let hash: String
    var id: String { version }

    /// 官方 CDN 直链（可断点续传，浏览器直接下载）
    var url: String {
        "https://ak-build.bluestacks.com/public/app-player/mac/nxt_mac2/\(version)/\(hash)/BlueStacksInstaller_\(version).pkg"
    }
}

/// 内置版本表（从新到旧）。哈希取自官方 CDN 路径，已抽样验证可下载。
enum BSReleaseTable {
    static let all: [BSRelease] = [
        BSRelease(version: "5.21.750.7536", hash: "2b3bb04d595445778cae4b4cd220c034"),
        BSRelease(version: "5.21.745.7536", hash: "17b8c929cbb641779826342bdcd1aec1"),
        BSRelease(version: "5.21.740.7519", hash: "5406bf9d6a7a43658cc61009e7746079"),
        BSRelease(version: "5.21.735.7518", hash: "e367bd246009485ea7f7121aff818f32"),
        BSRelease(version: "5.21.730.7536", hash: "79692e3bf5404ee7b894f219d776d6b6"),
        BSRelease(version: "5.21.725.7518", hash: "d0b44477d68443e6a604c8e55ac1ee20"),
        BSRelease(version: "5.21.720.7530", hash: "bd0101c4e81149f3950cc3dc1efd233b"),
        BSRelease(version: "5.21.715.7538", hash: "0cfdd0b090594e07b9583474283914fa"),
        BSRelease(version: "5.21.713.7501", hash: "d24600ad80ec4d9498f62f3608894309"),
        BSRelease(version: "5.21.712.7503", hash: "2bd470f104b24269876dcced2a54ae07"),
        BSRelease(version: "5.21.710.7517", hash: "fe89fe5c549f4588934c2489c79478a4"),
        BSRelease(version: "5.21.705.7515", hash: "4609e383645949ee9e314c38b2d3d9b4"),
        BSRelease(version: "5.21.700.7523", hash: "cb51c37107f2436f82aeada1b74dbb18"),
        BSRelease(version: "5.21.695.7506", hash: "587b80c712484fa9a510f7ba0111f1ff"),
        BSRelease(version: "5.21.690.7506", hash: "179be7d758ae485f9262045a0e71a0e2"),
        BSRelease(version: "5.21.680.7532", hash: "3af9cb183d35401cbf56c9b922f1bed2"),
        BSRelease(version: "5.21.680.7528", hash: "20c0245458d84349a01c8f41031700d1"),
        BSRelease(version: "5.21.675.7521", hash: "dae1692061f54eb2a135ef125ee014e0"),
        BSRelease(version: "5.21.675.7520", hash: "dd393d1267864cd48bb3a7091ea1c8a6"),
        BSRelease(version: "5.21.675.7511", hash: "fcf651b22c8e45c38a1a5b20bc338c54"),
        BSRelease(version: "5.21.670.7509", hash: "6c973c3d266b456bbe61dbfc32c1d5db"),
        BSRelease(version: "5.21.660.7512", hash: "528c9b6ff4744cedb7ae2665640e2eda"),
        BSRelease(version: "5.21.650.7551", hash: "984850527781404690be4953b09152d2"),
        BSRelease(version: "5.21.650.7550", hash: "02f3ddb119654af69d5d863b8bcb2607"),
        BSRelease(version: "5.21.650.7549", hash: "dfc634529d194e2883f7094ce30b4374")
    ]
}

/// 版本下载窗口
struct ReleaseLinksView: View {
    /// 检测结果：版本 → （是否可用, 文件大小字节）
    @State private var status: [String: (ok: Bool, size: Int64)] = [:]
    @State private var checking = false
    @State private var copiedVersion: String? = nil

    private var currentVersion: String {
        let plist = "/Applications/BlueStacks.app/Contents/Info.plist"
        guard let data = FileManager.default.contents(atPath: plist),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let v = dict["CFBundleVersion"] as? String else { return "" }
        return v
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(BSReleaseTable.all) { rel in
                        row(rel)
                        Divider().opacity(0.35)
                    }
                }
            }
            Divider()
            footer
        }
        .frame(width: 620, height: 520)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("BlueStacks Air 版本下载")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(checking ? "检测中…" : "检测可用性") { verifyAll() }
                    .disabled(checking)
            }
            Text("直链来自 BlueStacks 官方 CDN（ak-build.bluestacks.com），可断点续传；仅供个人回滚到指定版本使用。")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func row(_ rel: BSRelease) -> some View {
        let st = status[rel.version]
        let isCurrent = rel.version == currentVersion
        return HStack(spacing: 10) {
            Text(rel.version)
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 108, alignment: .leading)

            if isCurrent {
                Text("当前")
                    .font(.system(size: 10))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                    .foregroundColor(.accentColor)
            }

            // 检测状态
            Group {
                if let st = st {
                    if st.ok {
                        Text(byteText(st.size))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    } else {
                        Text("已失效")
                            .font(.system(size: 11))
                            .foregroundColor(.orange)
                    }
                } else {
                    Text("未检测")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary.opacity(0.6))
                }
            }

            Spacer()

            if copiedVersion == rel.version {
                Text("已复制")
                    .font(.system(size: 11))
                    .foregroundColor(.green)
            }

            Button("复制直链") {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(rel.url, forType: .string)
                copiedVersion = rel.version
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                    if copiedVersion == rel.version { copiedVersion = nil }
                }
            }
            .font(.system(size: 11))

            Button("下载") {
                if let u = URL(string: rel.url) { NSWorkspace.shared.open(u) }
            }
            .font(.system(size: 11))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .opacity(st?.ok == false ? 0.55 : 1)
    }

    private var footer: some View {
        HStack {
            Text("共 \(BSReleaseTable.all.count) 个版本")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Spacer()
            Text("官方下载接口只提供最新版；旧版能否下载取决于 CDN 是否仍保留")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// 文件大小转人类可读
    private func byteText(_ b: Int64) -> String {
        if b <= 0 { return "可下载" }
        let mb = Double(b) / 1024 / 1024
        return mb >= 1024 ? String(format: "%.2f GB", mb / 1024) : String(format: "%.0f MB", mb)
    }

    /// 并发 HEAD 检测每个直链（限 6 并发，走 curl）
    private func verifyAll() {
        checking = true
        status = [:]
        let list = BSReleaseTable.all
        let lock = NSLock()
        var snapshot: [String: (Bool, Int64)] = [:]

        DispatchQueue.global(qos: .userInitiated).async {
            DispatchQueue.concurrentPerform(iterations: list.count) { i in
                let rel = list[i]
                let cmd = "/usr/bin/curl -sS -I -L --max-time 20 '\(rel.url)' 2>/dev/null | tr -d '\\r' | grep -iE '^(HTTP/|content-length)'"
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/bash")
                p.arguments = ["-c", cmd]
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                try? p.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let out = String(data: data, encoding: .utf8) ?? ""

                // 注意：curl 走代理时会先输出一行 "HTTP/1.1 200 Connection Established"，
                // 那是握手行不是结果，只认 "200 OK"
                let finalOK = out.contains("200 OK") || out.contains("HTTP/2 200")
                var size: Int64 = 0
                for line in out.split(separator: "\n") where line.lowercased().hasPrefix("content-length:") {
                    let n = line.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)
                    size = Int64(n) ?? 0
                }
                // 200 但只有 10 字节是 CDN 的 404 页
                let ok = finalOK && size > 1_000_000

                lock.lock()
                snapshot[rel.version] = (ok, size)
                lock.unlock()

                DispatchQueue.main.async {
                    status[rel.version] = (ok, size)
                }
            }
            DispatchQueue.main.async {
                checking = false
            }
        }
    }
}

/// 版本窗口（单例，重复打开只前置）
final class ReleaseLinksWindow {
    private static var window: NSWindow?

    static func show() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingController(rootView: ReleaseLinksView())
        let w = NSWindow(contentViewController: hosting)
        w.title = "BlueStacks 版本下载"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }
}
