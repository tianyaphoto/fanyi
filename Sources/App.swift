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
        || ProcessInfo.processInfo.environment["FANYI_VERIFY"] != nil
        || CommandLineTool.isActive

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
    private var meeting: MeetingCaptions { .shared }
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
        Menu("改写动作" + (shortcuts.display(for: .polishAction).map { "（\($0)）" } ?? "")) {
            ForEach(PolishActionStore.shared.actions) { action in
                Button(action.name) { PolishCoordinator.shared.runAction(action) }
            }
            Divider()
            Button("编辑动作…") { Windows.showSettings(tab: .polish) }
        }
        item("回复助手", .reply) { ReplyAssistant.shared.start() }
        item(meeting.running ? "结束会议字幕" : "会议实时字幕", .meeting) { MeetingCaptions.shared.toggle() }
        Divider()
        Text(shortcuts.display(for: .selection).map { "划词后点击小图标，或按 \($0) 翻译选中文字" } ?? "划词后点击小图标翻译选中文字")
        item("输入翻译", .input) { Coordinator.shared.showInput() }
        item("截图翻译", .screenshot) { Coordinator.shared.captureAndTranslate() }
        Button("整篇文档翻译…") { Windows.showDocument() }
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
            Button("会议记录…") { Windows.showMeeting() }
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
        // fanyi 命令行：不开菜单栏图标、不注册快捷键，跑完就退出
        if CommandLineTool.isActive {
            Settings.registerDefaults()
            CommandLineTool.run()
            return
        }
        SessionLog.begin()
        MainThreadWatchdog.shared.start()
        Onboarding.prepare()
        Settings.registerDefaults()
        if !FanyiApp.isDevRun { APIKeyStore.migrateFromKeychain() }
        EditShortcuts.install()
        Coordinator.shared.start()
        if !FanyiApp.isDevRun {
            Automation.installURLHandler()
            Automation.installServices()
        }
        Updater.shared.start()
        UsageStats.shared.start()
        if !FanyiApp.isDevRun, !Onboarding.showIfPending(), !Settings.provider.isConfigured {
            Windows.showSettings(tab: .service)
        }
    }

    /// fanyi:// 链接（另见 Automation.installURLHandler）
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !CommandLineTool.isActive else { return }
        for url in urls { MainActor.assumeIsolated { URLCommand.handle(url) } }
    }

    func applicationWillTerminate(_ notification: Notification) {
        SessionLog.end()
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

    static func showReplyAssistant() {
        show(id: "reply", title: "回复助手", size: NSSize(width: 600, height: 680), resizable: true) {
            ReplyAssistantView()
        }
    }

    static func showDocument() {
        show(id: "document", title: "整篇文档翻译", size: NSSize(width: 900, height: 640), resizable: true) {
            DocumentTranslationView()
        }
    }

    static func showMeeting() {
        show(id: "meeting", title: "会议实时字幕", size: NSSize(width: 720, height: 640), resizable: true) {
            MeetingView()
        }
    }

    static func close(_ id: String) {
        windows[id]?.orderOut(nil)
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
            let window = EditingWindow(contentViewController: tabs)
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
            let window = EditingWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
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

/// 文字框里的 ⌘X / ⌘C / ⌘V / ⌘A / ⌘Z / ⇧⌘Z：焦点在文字框里时直接交给它，所有窗口和浮窗都管。
/// 不能靠自己建的主菜单：App 一到前台，SwiftUI 就把 NSApp.mainMenu 换成它自己的（没有「编辑」），
/// 设置、翻译浮窗、剪贴板搜索的输入框能打字、⌘V 却粘不进去（2.1–2.2 的问题）。
/// 焦点不在文字框（例如正在录快捷键）时不接，按键照常往下走。
@MainActor
enum EditShortcuts {
    private static let actions: [String: Selector] = [
        "x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)), "v": #selector(NSText.paste(_:)),
        "a": #selector(NSText.selectAll(_:)), "z": Selector(("undo:")),
    ]

    static func install() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event) } ? nil : event
        }
    }

    /// 接住了返回 true。
    static func handle(_ event: NSEvent) -> Bool {
        guard let text = (event.window ?? NSApp.keyWindow)?.firstResponder as? NSText else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let action = flags == .command ? actions[key] : (flags == [.command, .shift] && key == "z" ? Selector(("redo:")) : nil)
        guard let action else { return false }
        return text.tryToPerform(action, with: nil)
    }
}

/// 窗口自己接 ⌘W 关闭、⌘M 最小化、⌘H 隐藏、⌘, 设置、⌘F 跳到工具栏搜索框（同样不靠主菜单，原因见 EditShortcuts）。
/// 故意不接 ⌘Q：常驻后台的工具，顺手按 ⌘Q 整个退掉，划词和快捷键就悄悄失灵了；退出走菜单栏图标。
final class EditingWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard event.type == .keyDown,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]) == .command
        else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "w": performClose(nil)
        case "m": if styleMask.contains(.miniaturizable) { performMiniaturize(nil) }
        case "h": NSApp.hide(nil)
        case ",": Windows.showSettings()
        case "f": focusSearch()
        default: return false
        }
        return true
    }

    /// 系统不会自动把焦点交给 SwiftUI 放进工具栏的搜索框。
    private func focusSearch() {
        if let search = toolbar?.items.lazy.compactMap({ $0 as? NSSearchToolbarItem }).first {
            search.beginSearchInteraction()
        } else if let field = toolbar?.items.lazy.compactMap({ $0.view as? NSSearchField }).first {
            makeFirstResponder(field)
        }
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
