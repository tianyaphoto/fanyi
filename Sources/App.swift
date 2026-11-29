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
        Button("改写当前输入框" + suffix(.polishField)) { PolishCoordinator.shared.polishField() }
        Button("改写剪贴板内容" + suffix(.polishClipboard)) { PolishCoordinator.shared.polishClipboard() }
        if polish.isRunning {
            Button("取消改写") { polish.cancel() }
        }
        Button("撤回上次改写") { polish.revert() }
            .disabled(!polish.canRevert || polish.isRunning)
        Divider()
        Text(shortcuts.display(for: .selection).map { "划词后点击小图标，或按 \($0) 翻译选中文字" } ?? "划词后点击小图标翻译选中文字")
        Button("输入翻译" + suffix(.input)) { Coordinator.shared.showInput() }
        Button("截图翻译" + suffix(.screenshot)) { Coordinator.shared.captureAndTranslate() }
        Divider()
        Menu("更多") {
            Button("截图识别文字（只复制）" + suffix(.ocrCopy)) { Coordinator.shared.captureAndCopyText() }
            if ClipboardHistory.isEnabled {
                Button("剪贴板历史" + suffix(.clipboardHistory)) { ClipboardPanelController.shared.show() }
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
        Divider()
        Button("退出") { NSApp.terminate(nil) }
    }

    private func suffix(_ action: HotKeyAction) -> String {
        shortcuts.display(for: action).map { "（\($0)）" } ?? ""
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Onboarding.prepare()
        Settings.registerDefaults()
        if !FanyiApp.isDevRun { APIKeyStore.migrateFromKeychain() }
        ensureEditMenu()
        Coordinator.shared.start()
        Updater.shared.start()
        if !FanyiApp.isDevRun, !Onboarding.showIfPending(), !Settings.provider.isConfigured {
            Windows.showSettings()
        }
    }

    /// 菜单栏 App 没有可见主菜单，但文本框的 ⌘C/⌘V/⌘A 依赖"编辑"菜单里的快捷键。
    private func ensureEditMenu() {
        let hasEdit = NSApp.mainMenu?.items.contains { $0.submenu?.items.contains { $0.action == #selector(NSText.paste(_:)) } ?? false } ?? false
        guard !hasEdit else { return }
        let main = NSApp.mainMenu ?? NSMenu()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        item.submenu = edit
        main.addItem(item)
        NSApp.mainMenu = main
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

    static func showSettings() {
        show(id: "settings", title: "翻译神器设置", size: NSSize(width: 520, height: 700), resizable: true) {
            SettingsView()
        }
    }

    private static func show<V: View>(id: String, title: String, size: NSSize, resizable: Bool, @ViewBuilder content: () -> V) {
        if windows[id] == nil {
            var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
            if resizable { style.insert(.resizable) }
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
            window.title = title
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: content())
            window.setContentSize(size)
            window.center()
            windows[id] = window
        }
        NSApp.activate(ignoringOtherApps: true)
        windows[id]?.makeKeyAndOrderFront(nil)
    }
}
