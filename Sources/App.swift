import SwiftUI
import AppKit

@main
struct FanyiApp: App {
    static let isDevRun = ProcessInfo.processInfo.environment["FANYI_EVAL"] != nil
        || ProcessInfo.processInfo.environment["FANYI_DEMO_DIR"] != nil
        || ProcessInfo.processInfo.environment["FANYI_POLISH_SELFTEST"] != nil
        || ProcessInfo.processInfo.environment["FANYI_CLIPHIST_SELFTEST"] != nil
        || ProcessInfo.processInfo.environment["FANYI_CLICK_SELFTEST"] != nil
        || ProcessInfo.processInfo.environment["FANYI_AX_PROBE"] != nil
        || ProcessInfo.processInfo.environment["FANYI_SELFTEST"] != nil

    /// 带任何 `FANYI_` 环境变量的运行（评测、自测、演示）：不写真实日志、不记不发使用统计。
    static let hasDevEnvironment = ProcessInfo.processInfo.environment.keys.contains { $0.hasPrefix("FANYI_") }

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // 评测、演示截图模式（开发用）不在菜单栏放图标，免得和正在用的 App 并排出现两个
        MenuBarExtra(isInserted: .constant(!Self.isDevRun)) {
            MenuContent()
        } label: {
            // 资源里标记为模板图：系统按浅色 / 深色菜单栏自动着色
            Image("MenuBarIcon")
                .accessibilityLabel("翻译神器")
        }
    }
}

private struct MenuContent: View {
    private var shortcuts: ShortcutCenter { .shared }
    private var polish: PolishCoordinator { .shared }
    private var dueToday: Int { VocabularyStore.shared.todayQueue().count }

    var body: some View {
        // 最常用的两件事放最上面：改写、翻译。其余收进「更多」。
        // 快捷键交给系统画在右边（和别的 Mac 菜单一样）；换算不了的组合键才写进标题。
        item("改写当前输入框", .polishField) { PolishCoordinator.shared.polishField() }
        item("改写剪贴板内容", .polishClipboard) { PolishCoordinator.shared.polishClipboard() }
        if polish.isRunning {
            Button("取消改写") { polish.cancel() }
        }
        Button("撤回上次改写") { polish.revert() }
            .disabled(!polish.canRevert || polish.isRunning)
        Divider()
        Text(shortcuts.display(for: .selection).map { "划词后点击小图标，或按 \($0) 翻译选中文字" } ?? "划词后点击小图标翻译选中文字")
        item("输入翻译", .input) { Coordinator.shared.showInput() }
        item("截图翻译", .screenshot) { Coordinator.shared.captureAndTranslate() }
        Divider()
        Menu("更多") {
            item("截图识别文字（只复制）", .ocrCopy) { Coordinator.shared.captureAndCopyText() }
            if ClipboardHistory.isEnabled {
                item("剪贴板历史", .clipboardHistory) { ClipboardPanelController.shared.show() }
            }
            Divider()
            Button("生词本") { Windows.showVocabulary() }
            Button(dueToday > 0 ? "今日复习（\(dueToday)）" : "今日复习与统计") { Windows.showReview() }
            Text(LearningStats.menuLine)
            Button("查词历史") { Windows.showHistory() }
            Button("场景与资料库…") { Windows.showLibrary() }
            Divider()
            Button("复制上次改写结果") { polish.copyLastResult() }
                .disabled(polish.lastResult == nil)
            Button("复制上次改写原文") { polish.copyLastOriginal() }
                .disabled(polish.lastOriginal == nil)
            Button("诊断日志…") { Windows.showDiagnostics() }
            Divider()
            Button("使用引导…") { Windows.showOnboarding() }
            if Updater.shared.isAvailable {
                Button("检查更新…") { Updater.shared.checkForUpdates() }
                    .disabled(!Updater.shared.canCheckForUpdates)
            }
        }
        Button("设置…") { Windows.showSettings() }
            .keyboardShortcut(",")
        Divider()
        Button("退出翻译神器") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    /// 带全局快捷键的菜单项。
    @ViewBuilder
    private func item(_ title: String, _ action: HotKeyAction, perform: @escaping () -> Void) -> some View {
        if let key = shortcuts.shortcuts[action].flatMap(\.menuShortcut) {
            Button(title, action: perform).keyboardShortcut(key)
        } else {
            Button(title + (shortcuts.display(for: action).map { "（\($0)）" } ?? ""), action: perform)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        SessionLog.begin()
        MainThreadWatchdog.shared.start()
        Onboarding.prepare()
        Settings.registerDefaults()
        if !FanyiApp.isDevRun { APIKeyStore.migrateFromKeychain() }
        ensureEditMenu()
        Coordinator.shared.start()
        Updater.shared.start()
        UsageStats.shared.start()
        if !FanyiApp.isDevRun, !Onboarding.showIfPending(), !Settings.provider.isConfigured {
            Windows.showSettings(tab: .service)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        SessionLog.end()
    }

    /// 菜单栏 App 没有可见的主菜单，但窗口里的标准快捷键（⌘W 关闭、⌘, 设置、⌘C/⌘V、⌘F 搜索）
    /// 都要靠主菜单里的菜单项才生效，所以自己建一份。故意不放 ⌘Q：这是常驻后台的工具，
    /// 在设置窗口里顺手按 ⌘Q 把它整个退掉，划词和快捷键就悄悄失灵了；退出走菜单栏图标里的「退出翻译神器」。
    private func ensureEditMenu() {
        let main = NSMenu()

        let app = NSMenu(title: "翻译神器")
        app.addItem(withTitle: "关于翻译神器", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏翻译神器", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")

        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "查找", action: #selector(focusSearch), keyEquivalent: "f").target = self

        let window = NSMenu(title: "窗口")
        window.addItem(withTitle: "关闭", action: #selector(closeWindow), keyEquivalent: "w").target = self
        window.addItem(withTitle: "最小化", action: #selector(minimizeWindow), keyEquivalent: "m").target = self

        for menu in [app, edit, window] {
            let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.mainMenu = main
    }

    @MainActor @objc private func openSettings() { Windows.showSettings() }

    /// 平时就是当前窗口；没有当前窗口时（例如锁屏下的自测）取最前面的那个带标题的窗口。
    @MainActor private var targetWindow: NSWindow? {
        NSApp.keyWindow ?? NSApp.orderedWindows.first { $0.isVisible && $0.styleMask.contains(.titled) && !$0.title.isEmpty }
    }
    @MainActor @objc private func closeWindow() { targetWindow?.performClose(nil) }
    @MainActor @objc private func minimizeWindow() {
        if let window = targetWindow, window.styleMask.contains(.miniaturizable) { window.performMiniaturize(nil) }
    }

    /// ⌘F：跳到当前窗口工具栏里的搜索框（系统不会自动把焦点交给 SwiftUI 放进工具栏的搜索框）。
    @MainActor @objc private func focusSearch() {
        guard let window = targetWindow else { return }
        if let search = window.toolbar?.items.compactMap({ $0 as? NSSearchToolbarItem }).first {
            search.beginSearchInteraction()
        } else if let field = window.toolbar?.items.compactMap({ $0.view as? NSSearchField }).first {
            window.makeFirstResponder(field)
        }
    }
}

/// 生词本和设置窗口（用 AppKit 管理，便于从任何地方打开）。
@MainActor
enum Windows {
    private static var windows: [String: NSWindow] = [:]

    static func showVocabulary() {
        show(id: "vocabulary", title: "生词本", size: NSSize(width: 780, height: 520), resizable: true) {
            VocabularyView()
        }
    }

    static func showHistory() {
        show(id: "history", title: "查词历史", size: NSSize(width: 780, height: 520), resizable: true) {
            HistoryView()
        }
    }

    static func showReview() {
        // 每次打开都重新抽今天的词
        windows["review"]?.close()
        windows["review"] = nil
        show(id: "review", title: "今日复习与统计", size: NSSize(width: 720, height: 500), resizable: true) {
            ReviewView()
        }
    }

    /// 下载系统翻译的语言包（macOS 15 起才会走到这里）。
    static func showLanguagePackDownload(_ missing: LanguagePackMissing, onDone: @escaping () -> Void) {
        guard #available(macOS 15.0, *) else { return }
        windows["languagePack"]?.close()
        windows["languagePack"] = nil
        show(id: "languagePack", title: "系统翻译", size: NSSize(width: 420, height: 190), resizable: false) {
            LanguagePackDownloadView(missing: missing, onDone: onDone) {
                windows["languagePack"]?.close()
            }
        }
    }

    static func showLibrary() {
        show(id: "library", title: "场景与资料库", size: NSSize(width: 820, height: 580), resizable: true) {
            LibraryView()
        }
    }

    static func showDiagnostics() {
        show(id: "diagnostics", title: "诊断日志", size: NSSize(width: 640, height: 460), resizable: true) {
            DiagnosticsView()
        }
    }

    static func showOnboarding(step: Int = 1) {
        // 每次打开都从头开始
        windows["onboarding"]?.close()
        windows["onboarding"] = nil
        show(id: "onboarding", title: "欢迎使用翻译神器", size: NSSize(width: 520, height: 470), resizable: false) {
            OnboardingView(step: step) { windows["onboarding"]?.close() }
        }
    }

    /// 设置窗口：顶部一排图标分页（和系统设置、Safari 设置一样），窗口标题跟着当前页，
    /// 下次打开停在上次那页。传 tab 时直接翻到那页（例如还没配服务时打开「翻译服务」）。
    static func showSettings(tab: SettingsTab? = nil) {
        if windows["settings"] == nil {
            let tabs = SettingsTabsController()
            tabs.tabStyle = .toolbar
            tabs.transitionOptions = [.allowUserInteraction]
            for page in SettingsTab.allCases {
                let host = NSHostingController(rootView: SettingsView(tab: page))
                host.sizingOptions = .preferredContentSize
                host.title = page.title
                let item = NSTabViewItem(viewController: host)
                item.label = page.title
                item.identifier = page.rawValue
                item.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: page.title)
                tabs.addTabViewItem(item)
            }
            // 建窗口前先翻到要显示的那页，窗口一开始就是那页的大小
            tabs.select(tab ?? SettingsTab(rawValue: UserDefaults.standard.string(forKey: SettingsTabsController.savedKey) ?? "") ?? .general)
            let window = NSWindow(contentViewController: tabs)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.toolbarStyle = .preference
            window.isReleasedWhenClosed = false
            windows["settings"] = window
            window.center()
            // 自测截图时不记位置，免得写进真实设置
            if !FanyiApp.isDevRun {
                window.setFrameAutosaveName("fanyi.settings")
                window.setFrameUsingName("fanyi.settings")
            }
        }
        else if let tab, let tabs = windows["settings"]?.contentViewController as? SettingsTabsController {
            tabs.select(tab)
        }
        NSApp.activate(ignoringOtherApps: true)
        windows["settings"]?.makeKeyAndOrderFront(nil)
    }

    /// 已经打开过的窗口（自测截图用）。
    static func window(_ id: String) -> NSWindow? { windows[id] }

    private static func show<V: View>(id: String, title: String, size: NSSize, resizable: Bool, @ViewBuilder content: () -> V) {
        if windows[id] == nil {
            var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
            if resizable { style.insert(.resizable) }
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
            window.title = title
            window.isReleasedWhenClosed = false
            let host = NSHostingController(rootView: content())
            // 让 SwiftUI 的 .toolbar / .searchable 放进这个窗口的工具栏
            host.sceneBridgingOptions = [.toolbars]
            window.contentViewController = host
            window.setContentSize(size)
            // 记住大小和位置；第一次打开放屏幕中间
            window.center()
            if !FanyiApp.isDevRun {
                window.setFrameAutosaveName("fanyi.\(id)")
                window.setFrameUsingName("fanyi.\(id)")
            }
            windows[id] = window
        }
        NSApp.activate(ignoringOtherApps: true)
        windows[id]?.makeKeyAndOrderFront(nil)
    }
}

/// 设置窗口的分页控制器：记住最后看的那页。
final class SettingsTabsController: NSTabViewController {
    static let savedKey = "settings.tab"

    func select(_ tab: SettingsTab) {
        if let index = tabViewItems.firstIndex(where: { $0.identifier as? String == tab.rawValue }) {
            selectedTabViewItemIndex = index
        }
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        if let id = tabViewItem?.identifier as? String, !FanyiApp.isDevRun {
            UserDefaults.standard.set(id, forKey: Self.savedKey)
        }
    }
}
