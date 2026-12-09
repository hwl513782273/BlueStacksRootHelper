// App.swift
// 用途：程序入口——创建主窗口、设置窗口关闭即退出、把「关于」菜单换成自定义窗口
// 调用时机：App 启动

import SwiftUI
import AppKit

/// App 生命周期代理：启动时置前，关闭最后一个窗口即退出
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // 自动化验收通道：defaults write com.banqiu.bsroot testAutoRun -bool true 后启动即自动跑
        // 读到即清除，避免下次启动重复执行
        // 自动化验收通道：预置 ADB 地址与 MT APK 路径（读一次即清）
        if let addr = UserDefaults.standard.string(forKey: "testAdbAddress") {
            UserDefaults.standard.removeObject(forKey: "testAdbAddress")
            Engine.shared.adbInput = addr
        }
        if let mt = UserDefaults.standard.string(forKey: "testMtApk") {
            UserDefaults.standard.removeObject(forKey: "testMtApk")
            Engine.shared.mtApkPath = mt
        }

        // 自动化验收通道：testShowShield=1 启动即打开更新屏蔽面板
        if UserDefaults.standard.bool(forKey: "testShowShield") {
            UserDefaults.standard.removeObject(forKey: "testShowShield")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                ShieldWindow.show()
            }
        }

        // 自动化验收通道：testShowReleases=1 启动即打开版本下载窗口
        if UserDefaults.standard.bool(forKey: "testShowReleases") {
            UserDefaults.standard.removeObject(forKey: "testShowReleases")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                ReleaseLinksWindow.show()
            }
        }

        // 自动化验收通道：testInstallApk=<路径> 启动即装这个 APK
        if let apk = UserDefaults.standard.string(forKey: "testInstallApk") {
            UserDefaults.standard.removeObject(forKey: "testInstallApk")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                Engine.shared.installAPK(at: apk)
            }
        }

        // 自动化验收通道：testOpenShared=1 启动即在访达打开共享文件夹
        if UserDefaults.standard.bool(forKey: "testOpenShared") {
            UserDefaults.standard.removeObject(forKey: "testOpenShared")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                Engine.shared.openSharedFolder()
            }
        }

        // 自动化验收通道：testCloudURL=open|block 启动即放开/恢复云接口
        if let mode = UserDefaults.standard.string(forKey: "testCloudURL") {
            UserDefaults.standard.removeObject(forKey: "testCloudURL")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                Engine.shared.setCloudURL(enable: mode == "open")
            }
        }

        // 自动化验收通道：testProbe=1 启动即跑一次「检测 ADB 连接」
        if UserDefaults.standard.bool(forKey: "testProbe") {
            UserDefaults.standard.removeObject(forKey: "testProbe")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                Engine.shared.probe()
            }
        }

        // 自动化验收通道：testShowAbout=1 启动即弹「关于」窗口
        if UserDefaults.standard.bool(forKey: "testShowAbout") {
            UserDefaults.standard.removeObject(forKey: "testShowAbout")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                AboutWindow.show()
            }
        }

        if ProcessInfo.processInfo.environment["BSROOT_AUTORUN"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                Engine.shared.runAll()
            }
        }

        if UserDefaults.standard.bool(forKey: "testAutoRun") {
            UserDefaults.standard.removeObject(forKey: "testAutoRun")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                Engine.shared.runAll()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

@main
struct BlueStacksRootApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("BlueStacks Root 助手") {
            ContentView()
        }
        .commands {
            // 用自定义「关于」替换系统默认面板，保证版权信息一定显示
            CommandGroup(replacing: .appInfo) {
                Button("关于 BlueStacks Root 助手") {
                    AboutWindow.show()
                }
            }
        }
    }
}

/// 独立的关于窗口控制器（单例，重复点击只前置不重复开窗）
final class AboutWindow {
    private static var window: NSWindow?

    static func show() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingController(rootView: AboutView())
        let w = NSWindow(contentViewController: hosting)
        w.title = "关于"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }
}
