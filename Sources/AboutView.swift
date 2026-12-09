// AboutView.swift
// 用途：关于界面——图标、版本、版权、许可与免责说明
// 调用时机：点「关于」按钮或菜单项

import SwiftUI

struct AboutView: View {
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    /// 已经实测通过的 BlueStacks Air 版本（发布时固定写在这里）
    private let testedBSVersion = "5.21.745.7536"

    /// 本机当前安装的 BlueStacks Air 版本
    private var currentBSVersion: String {
        let plist = "/Applications/BlueStacks.app/Contents/Info.plist"
        guard let data = FileManager.default.contents(atPath: plist),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let v = dict["CFBundleVersion"] as? String else { return "未安装" }
        return v
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)

            Text("BlueStacks Root 助手")
                .font(.system(size: 16, weight: .semibold))

            Text("版本 \(version)（\(build)）")
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)

            Text("给 BlueStacks Air 的引导镜像注入 Magisk，\n并自动装好 Kitsune Mask 与 MT 管理器。")
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider().padding(.horizontal, 24)

            // BlueStacks 版本与实测状态
            VStack(spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.green)
                    Text("已测试通过：BlueStacks Air \(testedBSVersion)")
                        .font(.system(size: 11.5))
                }
                Text(currentBSVersion == testedBSVersion
                     ? "当前安装的版本与实测版本一致"
                     : "当前安装：\(currentBSVersion)" + (currentBSVersion == "未安装" ? "" : "（未验证）"))
                    .font(.system(size: 11))
                    .foregroundColor(currentBSVersion == testedBSVersion ? .secondary : .orange)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                // 下载入口：只放官方地址（第三方镜像不保证长期有效，故不内置）
                Button {
                    if let url = URL(string: "https://www.bluestacks.com/mac") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 10.5))
                        Text("下载 BlueStacks Air（官方）")
                            .font(.system(size: 11.5))
                    }
                }
                .buttonStyle(.link)
                .help("https://www.bluestacks.com/mac")
                .padding(.top, 2)

                Text("官方下载页始终提供最新版；需要锁定 5.21.745.7536 请留存安装包")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().padding(.horizontal, 24)

            VStack(spacing: 4) {
                Text("Copyright © 2026 banqiu. Released under the MIT License.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Text("Kitsune Mask 由 HuskyDG 开发，遵循 GPL-3.0；adb 来自 Android SDK，遵循 Apache-2.0。")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Text("修改系统镜像会破坏 BlueStacks 的代码签名，BlueStacks 升级后需重新打补丁。")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 400)
    }
}
