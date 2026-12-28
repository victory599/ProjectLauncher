import AppKit
import SwiftUI

let productName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Project Launcher"
let launcherName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "项目启动器"

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let list = ServiceList()
    private var window: NSWindow!
    private var timer: Timer?
    private var finishing = false
    private var clearOnQuit = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)
        configureMenu()
        let visibleHeight = NSScreen.main?.visibleFrame.height ?? 900
        let initialHeight = min(780, max(640, floor(visibleHeight - 40)))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: initialHeight),
                          styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = launcherName
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        let content = NSHostingView(rootView: Dashboard(list: list))
        content.sizingOptions = [.minSize]
        window.contentView = content
        window.minSize = NSSize(width: 940, height: 560)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        let poll = Timer(timeInterval: 0.10, target: self, selector: #selector(update), userInfo: nil, repeats: true)
        poll.tolerance = 0.025
        RunLoop.main.add(poll, forMode: .common)
        timer = poll
    }

    @objc private func update() {
        list.poll()
        if list.quitting && list.active.isEmpty {
            NSApp.reply(toApplicationShouldTerminate: finishQuit())
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !finishing else { return true }
        if !list.quitting { NSApp.terminate(nil) }
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !list.quitting else { return .terminateLater }
        guard !list.active.isEmpty else { return finishQuit() ? .terminateNow : .terminateCancel }
        if !clearOnQuit {
            let confirm = NSAlert()
            confirm.messageText = "停止服务并退出？"
            confirm.informativeText = "以下服务仍在运行，退出时会一起停止。\n\n" + list.active.map { $0.config.name }.joined(separator: "、")
            confirm.addButton(withTitle: "停止并退出")
            confirm.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
            guard confirm.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        }
        list.quitting = true
        list.stopAll()
        return .terminateLater
    }

    private func finishQuit() -> Bool {
        if clearOnQuit {
            clearOnQuit = false
            do {
                try list.removeConfigurationFile()
                // 兼容旧版通过 AppKit 保存的窗口位置
                NSWindow.removeFrame(usingName: "LauncherWindow")
                UserDefaults.standard.removeObject(forKey: "sidebarWidth")
                UserDefaults.standard.removeObject(forKey: "sidebarCollapsed")
            } catch {
                list.quitting = false
                let alert = NSAlert()
                alert.messageText = "未能清除本机数据，已取消退出"
                alert.informativeText = error.localizedDescription
                alert.runModal()
                return false
            }
        }
        timer?.invalidate()
        finishing = true
        return true
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        !list.isEditing && !list.quitting
    }

    @objc private func clearLocalDataAndQuit() {
        guard !list.isEditing, !list.quitting else { return }
        let confirm = NSAlert()
        confirm.alertStyle = .warning
        confirm.messageText = "清除本机数据并退出？"
        confirm.informativeText = "将清空已保存的分组、服务列表和窗口设置。下次打开时可以重新添加服务。项目文件会保留。"
        if !list.active.isEmpty {
            confirm.informativeText += "\n\n将同时停止以下服务\n" + list.active.map { $0.config.name }.joined(separator: "、")
        }
        confirm.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        confirm.addButton(withTitle: "清除并退出").hasDestructiveAction = true
        guard confirm.runModal() == .alertSecondButtonReturn else { return }
        clearOnQuit = true
        NSApp.terminate(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil)
        return true
    }

    @objc private func toggleCurrent() {
        guard !list.isEditing, !list.quitting, let current = list.current else { return }
        list.toggle(current)
    }
    @objc private func addService() {
        if !list.isEditing && !list.quitting { list.editing = ServiceConfig() }
    }

    @objc private func addGroup() {
        if !list.isEditing && !list.quitting { list.editingGroup = ServiceGroup() }
    }

    private func configureMenu() {
        let bar = NSMenu()
        func section(_ name: String) -> NSMenu {
            let menu = NSMenu(title: name)
            bar.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = menu
            return menu
        }
        let app = section(launcherName)
        app.addItem(withTitle: "关于" + launcherName, action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏" + launcherName, action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "清除本机数据并退出…", action: #selector(clearLocalDataAndQuit), keyEquivalent: "").target = self
        app.addItem(withTitle: "退出" + launcherName, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let services = section("服务")
        services.addItem(withTitle: "添加服务…", action: #selector(addService), keyEquivalent: "n").target = self
        services.addItem(withTitle: "新建分组…", action: #selector(addGroup), keyEquivalent: "N").target = self
        services.addItem(withTitle: "启动或停止当前服务", action: #selector(toggleCurrent), keyEquivalent: "r").target = self
        let edit = section("编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let windows = section("窗口")
        windows.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = bar
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
}
