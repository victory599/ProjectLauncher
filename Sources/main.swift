import AppKit
import SwiftUI

let productName = Bundle.main.infoDictionary?["CFBundleName"] as? String ?? "Project Launcher"
let launcherName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "项目启动器"

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let list = ServiceList()
    private var window: NSWindow!
    private var timer: Timer?
    private var finishing = false
    private var clearOnQuit = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)
        AppLanguage.shared.onChange = { [weak self] in
            self?.refreshLocalization()
        }
        configureMenu()
        let visibleHeight = NSScreen.main?.visibleFrame.height ?? 900
        let initialHeight = min(780, max(640, floor(visibleHeight - 40)))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: initialHeight),
                          styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = L(launcherName, productName)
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

    private func refreshLocalization() {
        window?.title = L(launcherName, productName)
        configureMenu()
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
            let separator = L("、", ", ")
            confirm.messageText = L("停止服务并退出？", "Stop services and quit?")
            confirm.informativeText = L("以下服务仍在运行，退出时会一起停止。\n\n",
                                        "The following services are still running and will be stopped before quitting.\n\n")
                + list.active.map { $0.config.name }.joined(separator: separator)
            confirm.addButton(withTitle: L("停止并退出", "Stop & Quit"))
            confirm.addButton(withTitle: L("取消", "Cancel")).keyEquivalent = "\u{1b}"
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
                AppLanguage.shared.reset()
            } catch {
                list.quitting = false
                let alert = NSAlert()
                alert.messageText = L("未能清除本机数据，已取消退出", "Failed to clear local data; quit canceled")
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
        if menuItem.action == #selector(selectLanguage(_:)),
           let raw = menuItem.representedObject as? String,
           let target = LanguagePreference(rawValue: raw) {
            menuItem.state = AppLanguage.shared.preference == target ? .on : .off
        }
        return !list.isEditing && !list.quitting
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard !list.isEditing, !list.quitting,
              let raw = sender.representedObject as? String,
              let target = LanguagePreference(rawValue: raw) else { return }
        AppLanguage.shared.preference = target
    }

    @objc private func clearLocalDataAndQuit() {
        guard !list.isEditing, !list.quitting else { return }
        let confirm = NSAlert()
        confirm.alertStyle = .warning
        confirm.messageText = L("清除本机数据并退出？", "Clear local data and quit?")
        confirm.informativeText = L("将清空已保存的分组、服务列表和窗口设置。下次打开时可以重新添加服务。项目文件会保留。",
                                    "Saved groups, services, and window preferences will be cleared. Project files stay intact.")
        if !list.active.isEmpty {
            let separator = L("、", ", ")
            confirm.informativeText += L("\n\n将同时停止以下服务\n", "\n\nThe following services will also be stopped:\n")
                + list.active.map { $0.config.name }.joined(separator: separator)
        }
        confirm.addButton(withTitle: L("取消", "Cancel")).keyEquivalent = "\u{1b}"
        confirm.addButton(withTitle: L("清除并退出", "Clear & Quit")).hasDestructiveAction = true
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
        let appTitle = L(launcherName, productName)
        let app = section(appTitle)
        app.addItem(withTitle: L("关于" + launcherName, "About " + productName),
                    action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())

        let languageMenu = NSMenu(title: L("语言", "Language"))
        let languageItems: [(String, LanguagePreference)] = [
            (L("跟随系统", "Follow System"), .system),
            ("简体中文", .chinese),
            ("English", .english)
        ]
        for (title, pref) in languageItems {
            let item = NSMenuItem(title: title, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = pref.rawValue
            item.state = AppLanguage.shared.preference == pref ? .on : .off
            languageMenu.addItem(item)
        }
        let languageParent = NSMenuItem(title: L("语言 / Language", "Language / 语言"), action: nil, keyEquivalent: "")
        languageParent.submenu = languageMenu
        app.addItem(languageParent)

        app.addItem(.separator())
        app.addItem(withTitle: L("隐藏" + launcherName, "Hide " + productName),
                    action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: L("清除本机数据并退出…", "Clear Local Data & Quit…"),
                    action: #selector(clearLocalDataAndQuit), keyEquivalent: "").target = self
        app.addItem(withTitle: L("退出" + launcherName, "Quit " + productName),
                    action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let services = section(L("服务", "Services"))
        services.addItem(withTitle: L("添加服务…", "Add Service…"), action: #selector(addService), keyEquivalent: "n").target = self
        services.addItem(withTitle: L("新建分组…", "New Group…"), action: #selector(addGroup), keyEquivalent: "N").target = self
        services.addItem(withTitle: L("启动或停止当前服务", "Start / Stop Current Service"), action: #selector(toggleCurrent), keyEquivalent: "r").target = self

        let edit = section(L("编辑", "Edit"))
        edit.addItem(withTitle: L("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: L("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("复制", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let windows = section(L("窗口", "Window"))
        windows.addItem(withTitle: L("最小化", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: L("关闭", "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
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
