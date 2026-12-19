import AppKit
import SwiftUI
import Carbon.HIToolbox
import Translation

/// 开发用：不调用翻译服务，把假的原文和译文塞进浮窗并截图，用来检查长文本的排版。
///
///     FANYI_DEMO_DIR=/path/to/dir build/Build/Products/Release/Fanyi.app/Contents/MacOS/Fanyi
///
/// 目录里放 source.txt（原文）、result.txt（译文），可选 context.txt（原句）、origin.txt（来源）、
/// scene.txt（场景 id）、glossary.txt（假装命中的术语）。截图写到同目录的 snapshot.png，然后退出。
@MainActor
enum DemoMode {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["FANYI_DEMO_DIR"].map { URL(fileURLWithPath: $0) }
    }

    static func run(in dir: URL, popup: PopupController) {
        func read(_ name: String) -> String? { readTrimmed(name, in: dir) }
        let capture = Capture(text: read("source.txt") ?? "", context: read("context.txt"),
                              source: read("origin.txt").map { SourceInfo(appName: $0) })
        let screen = NSScreen.main?.visibleFrame ?? .zero
        // FANYI_DEMO_LIVE=1：真的调用翻译服务（来源信息来自 app.txt / bundle.txt / title.txt / url.txt，
        // 场景自动识别；scene.txt 可强制场景；glossary.txt 临时术语表；input=1 文件存在时走输入翻译）。
        // 翻完截图，并把译文写到 result-live.txt、场景写到 scene-live.txt。
        if ProcessInfo.processInfo.environment["FANYI_DEMO_LIVE"] != nil {
            KnowledgeStore.shared.demoGlossary = read("glossary.txt").map { KnowledgeStore.parseGlossary($0) } ?? []
            let source = SourceInfo(appName: read("app.txt") ?? "", bundleID: read("bundle.txt") ?? "",
                                    windowTitle: read("title.txt") ?? "", url: read("url.txt") ?? "")
            var live = Capture(text: read("source.txt") ?? "", context: read("context.txt"),
                               source: source.appName.isEmpty && source.url.isEmpty ? nil : source)
            // shot.png：当作截图翻译的截图（走本地 OCR，设置里开了看图翻译时也附上图片），识别结果写到 ocr.txt
            let shotURL = dir.appendingPathComponent("shot.png")
            if FileManager.default.fileExists(atPath: shotURL.path),
               let shot = Coordinator.readScreenshot(at: shotURL, withImage: Settings.screenshotVisionEnabled && Settings.provider.supportsVision) {
                try? shot.text.write(to: dir.appendingPathComponent("ocr.txt"), atomically: true, encoding: .utf8)
                live.text = shot.text
                live.image = shot.image
            }
            if read("input") != nil {
                popup.showInput()
                popup.model.inputText = live.text
                popup.model.submitInput()
            } else {
                popup.show(live, near: NSPoint(x: screen.midX - 200, y: screen.midY + 250))
                if let forced = read("scene.txt") { popup.model.translate(live, isRetry: true, sceneID: forced) }
                if let h = read("height.txt").flatMap(Double.init) { popup.resizeForDemo(height: h) }
            }
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                for _ in 0..<900 where popup.model.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .milliseconds(800))
                try? popup.model.result.write(to: dir.appendingPathComponent("result-live.txt"), atomically: true, encoding: .utf8)
                try? popup.model.scene.name.write(to: dir.appendingPathComponent("scene-live.txt"), atomically: true, encoding: .utf8)
                await ask(read("ask.txt"), dir: dir, popup: popup)
                popup.snapshot(to: dir.appendingPathComponent("snapshot.png"))
                NSApp.terminate(nil)
            }
            return
        }
        // FANYI_DEMO_SETTINGS=1：截设置窗口（滚到一键改写那一节）
        if ProcessInfo.processInfo.environment["FANYI_DEMO_SETTINGS"] != nil {
            Windows.showSettings(tab: .polish)
            Task {
                try? await Task.sleep(for: .milliseconds(1200))
                if let window = Windows.window("settings"), let view = window.contentView {
                    window.setContentSize(NSSize(width: 520, height: 1900))
                    try? await Task.sleep(for: .milliseconds(600))
                    // 从顶部截（窗口会记住上次的滚动位置）
                    func scrollViews(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? v.subviews.flatMap(scrollViews) }
                    for scroll in scrollViews(view) {
                        let flipped = scroll.documentView?.isFlipped ?? true
                        let top = flipped ? NSPoint.zero : NSPoint(x: 0, y: max(0, (scroll.documentView?.bounds.height ?? 0) - scroll.contentView.bounds.height))
                        scroll.contentView.scroll(to: top); scroll.reflectScrolledClipView(scroll.contentView)
                    }
                    try? await Task.sleep(for: .milliseconds(300))
                    if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("settings.png"))
                    }
                }
                NSApp.terminate(nil)
            }
            return
        }
        // FANYI_DEMO_POLISH=1：截改写后的对比浮窗。original.txt / result.txt 是改写前后；tone.txt 可选（formal 等）；
        // replace=0 文件存在时模拟「改写剪贴板」（没有撤回和语气按钮）。图片写到 polish.png，逐词对比写到 diff.txt。
        if ProcessInfo.processInfo.environment["FANYI_DEMO_POLISH"] != nil {
            let original = read("original.txt") ?? "", result = read("result.txt") ?? ""
            let tone = read("tone.txt").flatMap(PolishRules.Tone.init) ?? .standard
            let pieces = TextDiff.pieces(from: original, to: result) ?? []
            let marked = pieces.map { $0.kind == .same ? $0.text : $0.kind == .removed ? "[-\($0.text)-]" : "{+\($0.text)+}" }.joined()
            try? marked.write(to: dir.appendingPathComponent("diff.txt"), atomically: true, encoding: .utf8)
            PolishPanelController.shared.show(PolishOutcome(original: original, result: result, tone: tone,
                                                            canReplace: read("replace") != "0",
                                                            label: tone == .standard ? nil : tone.title,
                                                            note: read("note.txt"), job: .tone(tone)),
                                              anchor: nil, seconds: 30)
            Task {
                try? await Task.sleep(for: .milliseconds(1000))
                PolishPanelController.shared.snapshot(to: dir.appendingPathComponent("polish.png"))
                NSApp.terminate(nil)
            }
            return
        }
        // FANYI_DEMO_INPUT=1：截输入翻译的空窗口
        if ProcessInfo.processInfo.environment["FANYI_DEMO_INPUT"] != nil {
            popup.showInput()
            finish(dir: dir, popup: popup)
            return
        }
        popup.showDemo(capture, result: read("result.txt") ?? "", sceneID: read("scene.txt"),
                       near: NSPoint(x: screen.midX - 200, y: screen.midY + 200))
        // chat.txt（要 FANYI_DEMO_CHAT=1）：假的追问，一行问一行答交替；最后多出的一行留在提问框里
        if let lines = read("chat.txt")?.split(separator: "\n").map(String.init), popup.model.canChat {
            popup.model.chat = stride(from: 0, to: lines.count - 1, by: 2).map {
                ChatTurn(question: lines[$0], answer: lines[$0 + 1].replacingOccurrences(of: "\\n", with: "\n"))
            }
            popup.model.chatInput = lines.count % 2 == 1 ? lines[lines.count - 1] : ""
            popup.growForChat()
        }
        Task {
            await ask(read("ask.txt"), dir: dir, popup: popup)
            finish(dir: dir, popup: popup)
        }
    }

    /// ask.txt（要 FANYI_DEMO_CHAT=1）：对着浮窗里的译文真的追问，每行一问，问答写到 answer-live.txt。
    private static func ask(_ questions: String?, dir: URL, popup: PopupController) async {
        var answers: [String] = []
        for question in (questions ?? "").split(separator: "\n") {
            popup.model.chatInput = String(question)
            popup.model.sendChat()
            await popup.model.chatTask?.value
            let last = popup.model.chat.last.flatMap { $0.question == question ? $0 : nil }
            answers.append(last.map { "问：\($0.question)\n答：\($0.error.map { "【出错】" + $0 } ?? $0.answer)" } ?? "【没有发出去】\(question)")
        }
        guard !answers.isEmpty else { return }
        try? answers.joined(separator: "\n\n").write(to: dir.appendingPathComponent("answer-live.txt"), atomically: true, encoding: .utf8)
        try? await Task.sleep(for: .milliseconds(800))
    }

    /// 等界面画好；FANYI_DEMO_CLICK=pin 时先模拟点一下固定按钮并打印结果；然后截图退出。
    private static func finish(dir: URL, popup: PopupController) {
        Task {
            try? await Task.sleep(for: .milliseconds(1200))
            if ProcessInfo.processInfo.environment["FANYI_DEMO_CLICK"] == "pin" {
                let before = popup.model.pinned
                popup.clickPinForTesting()
                try? await Task.sleep(for: .milliseconds(300))
                print("pin: \(before) -> \(popup.model.pinned)")
            }
            // FANYI_DEMO_CLICK=copysource：调一次「复制原文」，打印剪贴板是否等于原文（会改剪贴板）
            if ProcessInfo.processInfo.environment["FANYI_DEMO_CLICK"] == "copysource" {
                popup.model.copySource()
                print("copysource: \(NSPasteboard.general.string(forType: .string) == popup.model.source)")
            }
            popup.snapshot(to: dir.appendingPathComponent("snapshot.png"))
            NSApp.terminate(nil)
        }
    }
}

/// 开发用：一键改写的端到端自测。先让测试窗口到最前面，再用本进程跑一次改写，打印诊断日志后退出。
///
///     FANYI_POLISH_SELFTEST=field|clipboard FANYI_SELFTEST_BUNDLE=<测试窗口的 Bundle ID> \
///     [FANYI_SELFTEST_CLIPBOARD=<剪贴板文字文件>] /Applications/Fanyi.app/Contents/MacOS/Fanyi
///
/// 必须用已授权辅助功能的那个签名版本运行。
@MainActor
enum PolishSelfTest {
    static var mode: String? { ProcessInfo.processInfo.environment["FANYI_POLISH_SELFTEST"] }

    static func run(_ mode: String) {
        setvbuf(stdout, nil, _IOLBF, 0)
        let env = ProcessInfo.processInfo.environment
        let bundle = env["FANYI_SELFTEST_BUNDLE"] ?? ""
        print("辅助功能已授权：\(AXIsProcessTrusted())")
        // 旧版模拟按键可能让系统以为 ⌘ 一直按着；测试前补发一次 ⌘ 松开把状态清掉
        if let up = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: CGKeyCode(kVK_Command), keyDown: false) {
            up.flags = []
            up.post(tap: .cghidEventTap)
        }
        Task {
            for _ in 0..<100 where NSWorkspace.shared.frontmostApplication?.bundleIdentifier != bundle {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle else {
                print("测试窗口没有到最前面，放弃"); exit(2)
            }
            try? await Task.sleep(for: .milliseconds(500))
            let polish = PolishCoordinator.shared
            if mode == "clipboard", let path = env["FANYI_SELFTEST_CLIPBOARD"],
               let text = try? String(contentsOfFile: path, encoding: .utf8) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                polish.polishClipboard()
                // FANYI_SELFTEST_SWITCH=<文件>：等待模型时打开另一个文档，模拟用户换了输入框
                if let other = env["FANYI_SELFTEST_SWITCH"],
                   let app = NSWorkspace.shared.frontmostApplication?.bundleURL {
                    try? await Task.sleep(for: .milliseconds(150))
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = true
                    _ = try? await NSWorkspace.shared.open([URL(fileURLWithPath: other)], withApplicationAt: app, configuration: config)
                    print("已切换到 \(other)")
                }
            } else {
                polish.polishField()
            }
            try? await Task.sleep(for: .milliseconds(200))
            for _ in 0..<600 where polish.isRunning { try? await Task.sleep(for: .milliseconds(100)) }
            // FANYI_SELFTEST_STEPS=again,concise,revert：改写完接着做几步，每步后打印输入框内容。
            // again = 再按一次改写快捷键（浮窗还在时应该是换下一种语气）；formal / concise / casual = 点浮窗上的语气；revert = 撤回
            for step in (env["FANYI_SELFTEST_STEPS"] ?? "").split(separator: ",").map(String.init) {
                try? await Task.sleep(for: .milliseconds(600))
                switch step {
                case "again": polish.polishField()
                case "revert": polish.revert()
                default: if let tone = PolishRules.Tone(rawValue: step) { polish.retone(tone) }
                }
                try? await Task.sleep(for: .milliseconds(200))
                for _ in 0..<600 where polish.isRunning { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .milliseconds(300))
                print("步骤 \(step) 之后：\(FocusTarget.current()?.value() ?? "（读不到）")")
            }
            for entry in DiagnosticsLog.shared.entries { print("  \(entry.message)") }
            if let now = FocusTarget.current() {
                var title: CFTypeRef?
                if let window = now.window { AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title) }
                print("当前窗口：\(title as? String ?? "?")；内容：\(now.value() ?? "（读不到）")")
            }
            exit(0)
        }
    }
}

/// 开发用：用真实的鼠标事件点击翻译浮窗上的按钮，检查浮窗会不会被误关。
///
///     FANYI_CLICK_SELFTEST=speak|pin|copy /Applications/Fanyi.app/Contents/MacOS/Fanyi
///
/// 需要已授权辅助功能的签名版本；屏幕锁定时无法运行。鼠标会被移到按钮上点一下。
@MainActor
enum ClickSelfTest {
    static var button: String? { ProcessInfo.processInfo.environment["FANYI_CLICK_SELFTEST"] }

    static func run(_ button: String, popup: PopupController) {
        setvbuf(stdout, nil, _IOLBF, 0)
        let screen = NSScreen.main?.visibleFrame ?? .zero
        popup.showDemo(Capture(text: "regression", context: "We caught a silent regression before release."),
                       result: "n. 回归；退步", sceneID: nil, near: NSPoint(x: screen.midX - 200, y: screen.midY + 150))
        Task {
            try? await Task.sleep(for: .milliseconds(1000))
            guard let panel = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible && $0.frame.width > 100 }),
                  let primary = NSScreen.screens.first else { print("浮窗没出现"); exit(2) }
            // 右上角按钮从右往左：关闭、固定、收藏、复制、朗读；每个 26 宽，右边距 8，纵向在顶部 10 + 12
            let index = ["close": 0, "pin": 1, "star": 2, "copy": 3, "speak": 4][button] ?? 4
            let x = panel.frame.maxX - 8 - CGFloat(index) * 26 - 13
            let y = panel.frame.maxY - 10 - 12
            let point = CGPoint(x: x, y: primary.frame.maxY - y) // 转成左上角为原点的屏幕坐标
            let pinnedBefore = popup.model.pinned
            for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                    .post(tap: .cghidEventTap)
                try? await Task.sleep(for: .milliseconds(60))
            }
            try? await Task.sleep(for: .milliseconds(600))
            print("点击 \(button) 之后：浮窗\(panel.isVisible ? "还在" : "被关掉了")；固定 \(pinnedBefore) → \(popup.model.pinned)；朗读中 \(popup.model.isSpeaking)")
            exit(panel.isVisible || button == "close" ? 0 : 1)
        }
    }
}

/// 开发用：FANYI_DRAG_SELFTEST="x,y"（左上角为原点的屏幕坐标）在那里模拟一次鼠标双击选词，
/// 走真实的划词手势流程，打印读到的文字（读到就是会出小图标）。需要辅助功能权限；鼠标会被移动。
enum DragSelfTest {
    static var point: CGPoint? {
        guard let raw = ProcessInfo.processInfo.environment["FANYI_DRAG_SELFTEST"] else { return nil }
        let parts = raw.split(separator: ",").compactMap { Double($0) }
        return parts.count == 2 ? CGPoint(x: parts[0], y: parts[1]) : nil
    }

    @MainActor
    static func run(at point: CGPoint, monitor: SelectionMonitor) {
        setvbuf(stdout, nil, _IOLBF, 0)
        monitor.onSelection = { capture, _ in
            print("划词读到：\(capture.text)")
            exit(0)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            for click in 1...2 {
                for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
                    event?.setIntegerValueField(.mouseEventClickState, value: Int64(click))
                    event?.post(tap: .cghidEventTap)
                    try? await Task.sleep(for: .milliseconds(40))
                }
            }
            try? await Task.sleep(for: .seconds(3))
            print("划词没有读到文字（不会出小图标）")
            exit(1)
        }
    }
}

/// 开发用：探测辅助功能接口在当前环境（例如沙盒）里能读到什么。
///
///     FANYI_AX_PROBE=<目标 App 的 Bundle ID> /Applications/Fanyi.app/Contents/MacOS/Fanyi
enum AXProbe {
    static var target: String? { ProcessInfo.processInfo.environment["FANYI_AX_PROBE"] }

    static func run(_ bundle: String) {
        setvbuf(stdout, nil, _IOLBF, 0)
        print("辅助功能已授权：\(AXIsProcessTrusted())")
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else {
            print("找不到 \(bundle)"); exit(2)
        }
        func copy(_ element: AXUIElement, _ attr: String) -> (AXError, CFTypeRef?) {
            var value: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(element, attr as CFString, &value)
            return (err, value)
        }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        let (e1, windows) = copy(axApp, kAXWindowsAttribute)
        print("App 元素 → 窗口列表：err=\(e1.rawValue) 数量=\((windows as? [AXUIElement])?.count ?? -1)")
        let (e2, focused) = copy(axApp, kAXFocusedUIElementAttribute)
        print("App 元素 → 焦点元素：err=\(e2.rawValue)")
        if let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() {
            let el = focused as! AXUIElement
            let (e3, value) = copy(el, kAXValueAttribute)
            print("焦点元素 → 文字：err=\(e3.rawValue) 长度=\((value as? String)?.count ?? -1)")
            let (e4, sel) = copy(el, kAXSelectedTextAttribute)
            print("焦点元素 → 选中文字：err=\(e4.rawValue) 长度=\((sel as? String)?.count ?? -1)")
        }
        let (e5, _) = copy(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute)
        print("系统元素 → 焦点元素：err=\(e5.rawValue)")
        exit(0)
    }
}

/// 开发用：剪贴板历史自测。先把测试窗口（例如 TextEdit 的空文档）放到最前面，再运行
///     FANYI_CLIPHIST_SELFTEST=<测试窗口的 Bundle ID> [FANYI_DEMO_DIR=<截图目录>] /Applications/Fanyi.app/Contents/MacOS/Fanyi
/// 依次复制三段文字 → 弹出列表（截图 cliphist.png）→ 搜索 beta → 回车，检查剪贴板第一条和输入框内容。
@MainActor
enum ClipboardSelfTest {
    static var bundle: String? { ProcessInfo.processInfo.environment["FANYI_CLIPHIST_SELFTEST"] }

    static func run(_ bundle: String) {
        setvbuf(stdout, nil, _IOLBF, 0)
        print("辅助功能已授权：\(AXIsProcessTrusted())")
        ClipboardHistory.shared.start()
        Task {
            for _ in 0..<100 where NSWorkspace.shared.frontmostApplication?.bundleIdentifier != bundle {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle else { print("测试窗口没有到最前面"); exit(2) }
            for text in ["alpha 第一条", "beta 第二条：Please review the PR before Friday.", "gamma 第三条"] {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                try? await Task.sleep(for: .milliseconds(700))
            }
            print("历史：\(ClipboardHistory.shared.items.map(\.text))")
            let controller = ClipboardPanelController.shared
            controller.show()
            try? await Task.sleep(for: .milliseconds(800))
            if let dir = ProcessInfo.processInfo.environment["FANYI_DEMO_DIR"],
               let panel = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible && $0.frame.width > 400 }),
               let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("cliphist.png"))
            }
            let before = FocusTarget.current()?.value()
            // 真实按键：输入 beta，再回车
            for code in [kVK_ANSI_B, kVK_ANSI_E, kVK_ANSI_T, kVK_ANSI_A, kVK_Return, kVK_Return] {
                let source = CGEventSource(stateID: .privateState)
                for down in [true, false] {
                    CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)?.post(tap: .cghidEventTap)
                    try? await Task.sleep(for: .milliseconds(30))
                }
                try? await Task.sleep(for: .milliseconds(120))
            }
            try? await Task.sleep(for: .milliseconds(1200))
            let after = FocusTarget.current()?.value()
            print("剪贴板第一条：\(NSPasteboard.general.string(forType: .string) ?? "")")
            print("历史顺序：\(ClipboardHistory.shared.items.map(\.text))")
            print("输入框之前：\(before ?? "（读不到）")")
            print("输入框之后：\(after ?? "（读不到）")")
            exit(after?.contains("beta 第二条") == true ? 0 : 1)
        }
    }
}


/// 开发用：不需要屏幕操作的功能自测。
///
///     FANYI_SELFTEST=<名字> [FANYI_DATA_DIR=<临时目录>] build/Build/Products/Release/Fanyi.app/Contents/MacOS/Fanyi
///
/// - `anki`：把 3 条假生词发到 FANYI_ANKI_URL（假的 AnkiConnect，见 tests/anki-mock.py），打印结果和导出文件的内容。
/// - `system`：用系统翻译翻 FANYI_SELFTEST_TEXT（多条用 `||` 隔开），打印译文。FANYI_SELFTEST_TO=ja 指定目标语言。
/// - `ocr`：识别 FANYI_SELFTEST_IMAGE 里的文字并放进剪贴板（会改剪贴板），打印提示和剪贴板内容。
/// - `review`：在 FANYI_DATA_DIR 的假生词本上跑一遍复习规则（必须给 FANYI_DATA_DIR，不碰真实数据）。
/// - `onboarding`：截首次启动引导的第 FANYI_ONBOARDING_STEP 步，写到 FANYI_DATA_DIR 的 onboarding-<步>.png（不写任何设置）。
/// - `reviewshot`：用 FANYI_DATA_DIR 里的生词本和历史截一张复习窗口，写到该目录的 review.png（step=reveal 文件存在时先翻开）。
@MainActor
enum SelfTest {
    static var name: String? { ProcessInfo.processInfo.environment["FANYI_SELFTEST"] }

    /// 生词本、历史、资料库的目录。自测、验证时用 FANYI_DATA_DIR 指到临时目录（密钥文件不跟着走）。
    nonisolated static var dataDirectory: URL {
        guard let custom = ProcessInfo.processInfo.environment["FANYI_DATA_DIR"] else { return AppPaths.support }
        let dir = URL(fileURLWithPath: custom, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func run(_ name: String) {
        setvbuf(stdout, nil, _IOLBF, 0)
        let env = ProcessInfo.processInfo.environment
        Task {
            var ok = true
            func check(_ condition: Bool, _ what: String) { print("\(condition ? "✓" : "✗") \(what)"); if !condition { ok = false } }
            switch name {
            case "features":
                // 新功能里不碰窗口和网络的部分：自动语气、改写提示词、改写动作、用词习惯、会议纪要提示词。
                ok = FeatureSelfTest.run() && ok
            case "anki":
                let entries = [
                    VocabEntry(text: "redundant", translation: "adj. 多余的\n\(Translator.memoryMarker)\n拆开记：re + und",
                               context: "The second check is <redundant> & slow.", origin: "预览：paper.pdf"),
                    VocabEntry(text: "mitigate", translation: "v. 减轻"),
                    VocabEntry(text: "tab\there", translation: "带制表符", context: "line1\nline2"),
                ]
                print("可用：\(await AnkiExport.isAvailable())")
                do {
                    let summary = try await AnkiExport.send(entries)
                    print("新增 \(summary.added)，重复 \(summary.duplicates)")
                } catch {
                    print("失败：\(error.localizedDescription)")
                    ok = false
                }
                print("--- 导出文件内容\n" + AnkiExport.fileContents(entries))
            case "system":
                let target = env["FANYI_SELFTEST_TO"].flatMap(Language.find)
                for text in (env["FANYI_SELFTEST_TEXT"] ?? "").components(separatedBy: "||") {
                    let start = Date()
                    do {
                        let output = try await SystemTranslator.translate(text, plan: TranslationPlan(text, target: target))
                        print(String(format: "✓ [%.2fs] %@ → %@", Date().timeIntervalSince(start),
                                     text.replacingOccurrences(of: "\n", with: " ⏎ "), output.replacingOccurrences(of: "\n", with: " ⏎ ")))
                    } catch {
                        print("✗ \(text) → \(error.localizedDescription)")
                        ok = false
                    }
                }
            case "langpack":
                // 打开语言包下载窗口（会弹系统的确认框），截屏写到 FANYI_DATA_DIR/langpack.png；下好后打印结果
                let pair = (env["FANYI_SELFTEST_PAIR"] ?? "en,zh-Hans").split(separator: ",").map { Locale.Language(identifier: String($0)) }
                var done = false
                Windows.showLanguagePackDownload(LanguagePackMissing(source: pair[0], target: pair[1], sourceName: "英语", targetName: "简体中文")) { done = true }
                let wait = Int(env["FANYI_SELFTEST_WAIT"] ?? "8") ?? 8
                for _ in 0..<(wait * 2) where !done { try? await Task.sleep(for: .milliseconds(500)) }
                print("下载完成：\(done)")
                if #available(macOS 15.0, *) {
                    print("状态：\(await LanguageAvailability().status(from: pair[0], to: pair[1]))")
                }
                ok = done
            case "ocr":
                let url = URL(fileURLWithPath: env["FANYI_SELFTEST_IMAGE"] ?? "")
                let shot = Coordinator.readScreenshot(at: url, withImage: false)
                print("提示：" + Coordinator.copyRecognized(shot?.text ?? ""))
                print("剪贴板：" + (NSPasteboard.general.string(forType: .string) ?? ""))
                try? await Task.sleep(for: .milliseconds(300))
            case "review":
                ok = reviewRules()
            case "bench":
                ok = await Benchmark.run()
            case "bench-seed":
                ok = Benchmark.seed()
            case "reviewshot":
                Windows.showReview()
                try? await Task.sleep(for: .milliseconds(900))
                if let window = NSApp.windows.first(where: { $0.title == "今日复习与统计" }), let view = window.contentView {
                    if FileManager.default.fileExists(atPath: dataDirectory.appendingPathComponent("step=reveal").path) {
                        // 回车 = 「翻开看释义」
                        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, characters: "\r",
                                                        charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: UInt16(kVK_Return)) {
                            window.sendEvent(event)
                        }
                        try? await Task.sleep(for: .milliseconds(700))
                    }
                    if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: dataDirectory.appendingPathComponent("review.png"))
                    }
                }
            case "onboarding":
                // 截引导窗口的某一步：FANYI_ONBOARDING_STEP=1|2|3，写到 FANYI_DATA_DIR 的 onboarding-<步>.png
                let step = Int(env["FANYI_ONBOARDING_STEP"] ?? "1") ?? 1
                Windows.showOnboarding(step: step)
                try? await Task.sleep(for: .milliseconds(1500))
                if let window = NSApp.windows.first(where: { $0.title == "欢迎使用翻译神器" }), let view = window.contentView,
                   let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: dataDirectory.appendingPathComponent("onboarding-\(step).png"))
                } else { ok = false }
            case "keys":
                // 窗口里的标准按键：⌘F 到搜索框、↓ 选中一条、Delete 删除、⌘W 关窗口、⌘, 开设置。
                // 必须给 FANYI_DATA_DIR（会删掉临时生词本里的一条）。
                guard env["FANYI_DATA_DIR"] != nil else { print("必须给 FANYI_DATA_DIR"); ok = false; break }
                @MainActor func press(_ code: Int, _ chars: String, _ flags: NSEvent.ModifierFlags = [], in window: NSWindow) async {
                    for type in [NSEvent.EventType.keyDown, .keyUp] {
                        if let event = keyEvent(type, chars, flags, code: code, in: window) { NSApp.sendEvent(event) }
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                }
                // 菜单栏菜单里显示的快捷键（系统画在右边）
                for action in HotKeyAction.allCases {
                    let shortcut = action.defaultShortcut, menu = shortcut.menuShortcut
                    print("  \(action.title) \(shortcut.display) → 菜单：\(menu.map { "\($0.modifiers) + \($0.key.character)" } ?? "（写进标题）")")
                }
                print("  ⌥F5 → \(Shortcut(keyCode: kVK_F5, modifiers: optionKey, display: "⌥F5").menuShortcut == nil ? "写进标题" : "菜单")")
                Windows.showVocabulary()
                try? await Task.sleep(for: .milliseconds(1200))
                guard let window = Windows.window("vocabulary") else { ok = false; break }
                window.makeKeyAndOrderFront(nil)
                let before = VocabularyStore.shared.entries.count
                print("窗口是否为当前窗口：\(window.isKeyWindow)，App 是否在前台：\(NSApp.isActive)；工具栏项：\(window.toolbar?.items.map { String(describing: type(of: $0)) } ?? [])")
                await press(kVK_ANSI_F, "f", .command, in: window)
                check(window.firstResponder is NSText && (window.firstResponder as? NSText)?.delegate is NSSearchField,
                      "⌘F 后焦点在搜索框（实际：\(String(describing: window.firstResponder.map { type(of: $0) })))")
                // 把焦点交给列表，再按 ↓ 选中第一条、按 Delete 删除
                if let table = window.contentView.flatMap({ descendants(of: $0, NSTableView.self).first }) { window.makeFirstResponder(table) }
                await press(kVK_DownArrow, String(UnicodeScalar(NSDownArrowFunctionKey)!), .function, in: window)
                await press(kVK_Delete, "\u{7f}", in: window)
                check(VocabularyStore.shared.entries.count == before - 1, "Delete 删掉一条：\(before) → \(VocabularyStore.shared.entries.count)")
                await press(kVK_ANSI_W, "w", .command, in: window)
                check(!window.isVisible, "⌘W 关掉窗口")
                Windows.showHistory()
                try? await Task.sleep(for: .milliseconds(800))
                if let history = Windows.window("history") {
                    await press(kVK_ANSI_Comma, ",", .command, in: history)
                    check(Windows.window("settings")?.isVisible == true, "⌘, 打开设置")
                }
            case "paste":
                // 设置窗口输入框里的 ⌘V、⌘A + ⌘C（EditShortcuts 接，不靠主菜单）。
                // 会写设置，只能在换了 bundle id 的副本里跑。FANYI_PASTE_REAL=1：不自己造按键，
                // 等外面用 System Events 真按 ⌘V（屏幕要解锁），只查框里有没有粘进来。
                guard Bundle.main.bundleIdentifier != "com.local.fanyi" else { print("只能在换了 bundle id 的副本里跑"); ok = false; break }
                Windows.showSettings(tab: .service)
                try? await Task.sleep(for: .milliseconds(1500))
                guard let window = Windows.window("settings"),
                      let field = window.contentView.flatMap({ descendants(of: $0, NSTextField.self).first { $0.isEditable } })
                else { print("没找到输入框"); ok = false; break }
                window.makeFirstResponder(field)
                let saved = NSPasteboard.general.string(forType: .string)
                defer {
                    NSPasteboard.general.clearContents()
                    if let saved { NSPasteboard.general.setString(saved, forType: .string) }
                }
                @MainActor func press(_ chars: String) -> Bool { keyEvent(.keyDown, chars, .command, in: window).map(EditShortcuts.handle) ?? false }
                var text: String { (window.firstResponder as? NSText)?.string ?? "" }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("sonnet-paste-test", forType: .string)
                if env["FANYI_PASTE_REAL"] != nil {
                    print("等待真按 ⌘V…")
                    try? await Task.sleep(for: .seconds(5))
                    check(text == "sonnet-paste-test", "真按 ⌘V 粘进「\(field.placeholderString ?? "")」（框里：\(text)）")
                    break
                }
                check(press("v") && text == "sonnet-paste-test", "⌘V 粘进「\(field.placeholderString ?? "")」（框里：\(text)）")
                NSPasteboard.general.clearContents()
                check(press("a") && press("c") && NSPasteboard.general.string(forType: .string) == "sonnet-paste-test", "⌘A + ⌘C 拷出来")
                check(!press("q"), "别的 ⌘ 键不接（⌘Q 不动）")
                window.makeFirstResponder(nil)
                check(!press("v"), "焦点不在文字框时不接")
            case "windowshot":
                // 截任意窗口：FANYI_WINDOW=settings|vocabulary|history|library|review|diagnostics|onboarding，
                // FANYI_APPEARANCE=dark|light，写到 FANYI_DATA_DIR 的 window-<名字>-<外观>.png
                let which = env["FANYI_WINDOW"] ?? "settings"
                let look = env["FANYI_APPEARANCE"] ?? "light"
                NSApp.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua)
                // FANYI_SETTINGS_SWITCH=1：先开「通用」再切过去，看切页后的样子
                if which == "settings", env["FANYI_SETTINGS_SWITCH"] != nil {
                    Windows.showSettings(tab: .general)
                    try? await Task.sleep(for: .milliseconds(800))
                }
                if !showWindow(named: which, env: env) { print("不认识的窗口：\(which)"); ok = false; break }
                try? await Task.sleep(for: .milliseconds(1500))
                if let window = Windows.window(which),
                   let frameView = window.contentView?.superview,
                   let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) {
                    frameView.cacheDisplay(in: frameView.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: dataDirectory.appendingPathComponent("window-\(which)\(which == "settings" ? "-" + (env["FANYI_SETTINGS_TAB"] ?? "general") : "")-\(look).png"))
                } else { ok = false }
            case "filelog":
                // 客户端日志：FANYI_LOG_DIR=<临时目录>。检查能写进文件、换行压成一行、超过上限会换文件。
                // 结束时走正常退出（FANYI_LOG_CRASH=1 则直接 exit，模拟闪退），下次启动据此判断上次有没有正常退出。
                guard let directory = FileLog.directory, env["FANYI_LOG_DIR"] != nil else { print("必须给 FANYI_LOG_DIR"); ok = false; break }
                DiagnosticsLog.shared.add("自测：第一行\n第二行", .warning, category: .translate)
                let fill = env["FANYI_LOG_FILL"] != nil
                if fill {
                    let filler = String(repeating: "x", count: 1000)
                    for index in 0..<1200 { FileLog.write("填充 \(index) \(filler)", category: .app) }
                }
                FileLog.flush()
                let size: (String) -> UInt64 = { name in
                    ((try? FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent(name).path))?[.size] as? UInt64) ?? 0
                }
                let text = (try? String(contentsOf: directory.appendingPathComponent("fanyi.log"), encoding: .utf8)) ?? ""
                print("fanyi.log \(size("fanyi.log")) 字节，fanyi.1.log \(size("fanyi.1.log")) 字节")
                ok = fill
                    ? size("fanyi.1.log") > 0 && size("fanyi.1.log") <= FileLog.maxBytes && size("fanyi.log") <= FileLog.maxBytes
                    : text.contains("[translate] [注意] 自测：第一行 ⏎ 第二行") && text.contains("启动：翻译神器")
                print(ok ? "全部通过" : "失败")
                if env["FANYI_LOG_CRASH"] == nil, ok { NSApp.terminate(nil); return }
            case "usage":
                // 匿名使用统计和闪退报告：用临时设置域和假的发送函数，不碰真实设置、不联网。
                // FANYI_USAGE_CRASH=<一份 Fanyi-*.ips> 时顺带测闪退报告（拷到临时目录里当作新报告）。
                ok = await UsageStatsSelfTest.run(crashSample: env["FANYI_USAGE_CRASH"])
            default:
                print("没有这个自测：\(name)")
                ok = false
            }
            exit(ok ? 0 : 1)
        }
    }

    /// 复习规则：每天上限、记得后的间隔、忘了重来、走完全部间隔算掌握。
    private static func reviewRules() -> Bool {
        guard ProcessInfo.processInfo.environment["FANYI_DATA_DIR"] != nil else {
            print("必须给 FANYI_DATA_DIR，免得改到真实的生词本")
            return false
        }
        // 复习次数记在偏好设置里：测完恢复原值
        let defaults = UserDefaults.standard
        let savedDay = defaults.object(forKey: "review.day"), savedDone = defaults.object(forKey: "review.doneToday")
        defaults.removeObject(forKey: "review.day"); defaults.removeObject(forKey: "review.doneToday")
        defer {
            if let savedDay { defaults.set(savedDay, forKey: "review.day") } else { defaults.removeObject(forKey: "review.day") }
            if let savedDone { defaults.set(savedDone, forKey: "review.doneToday") } else { defaults.removeObject(forKey: "review.doneToday") }
        }
        let store = VocabularyStore.shared
        var failures = 0
        func expect(_ condition: Bool, _ what: String) {
            print("\(condition ? "✓" : "✗") \(what)")
            if !condition { failures += 1 }
        }
        let now = Date()
        for index in 0..<8 { store.save(text: "old\(index)", translation: "旧词 \(index)") }
        store.save(text: "fresh", translation: "今天刚收藏")
        // 前 8 个改成几天前收藏的（越靠前越早），最后一个是今天的
        for (offset, entry) in store.entries.filter({ $0.text.hasPrefix("old") }).enumerated() {
            var changed = entry
            changed.createdAt = now.addingTimeInterval(-Double(10 + offset) * 86400)
            store.update(changed)
        }
        expect(store.dueEntries().count == 8, "到期 8 个（今天刚收藏的不算）：实际 \(store.dueEntries().count)")
        expect(store.todayQueue().count == 5, "今天只给 5 个：实际 \(store.todayQueue().count)")
        let first = store.todayQueue()[0]
        store.review(id: first.id, remembered: true, now: now)
        var after = store.entries.first { $0.id == first.id }!
        expect(after.reviewStage == 1 && abs(after.nextReview!.timeIntervalSince(now) - 3 * 86400) < 1, "记得一次：3 天后再出现")
        expect(store.todayQueue().count == 4 && store.reviewedToday == 1, "复习 1 个后今天还剩 4 个")
        let second = store.todayQueue()[0]
        store.review(id: second.id, remembered: false, now: now)
        after = store.entries.first { $0.id == second.id }!
        expect(after.reviewStage == 0 && abs(after.nextReview!.timeIntervalSince(now) - 86400) < 1, "忘了：明天再出现")
        // 同一个词一路记得到底
        var later = now
        for _ in 0..<4 {
            later = store.entries.first { $0.id == first.id }!.nextReview!.addingTimeInterval(60)
            store.review(id: first.id, remembered: true, now: later)
        }
        after = store.entries.first { $0.id == first.id }!
        expect(after.mastered && after.reviewStage == 5, "连续记得 5 次：标记为已掌握（实际第 \(after.reviewStage ?? -1) 次，掌握 \(after.mastered)）")
        expect(!store.dueEntries(now: later.addingTimeInterval(365 * 86400)).contains { $0.id == first.id }, "已掌握的不再出现")
        expect(store.todayQueue().isEmpty, "今天复习满 5 次后不再给：实际还给 \(store.todayQueue().count) 个")
        // 旧版本的生词本文件（没有复习字段）能读
        let legacy = #"[{"id":"7C9E6679-7425-40DE-944B-E07FC1F90AE7","text":"legacy","translation":"旧数据","createdAt":700000000,"mastered":false}]"#
        let decoded = try? JSONDecoder().decode([VocabEntry].self, from: Data(legacy.utf8))
        expect(decoded?.first?.text == "legacy" && decoded?.first?.reviewStage == nil, "旧版生词本文件能读")
        print(failures == 0 ? "全部通过" : "失败 \(failures) 项")
        return failures == 0
    }
}

/// `FANYI_SELFTEST=usage` 的内容，见上面。
@MainActor
enum UsageStatsSelfTest {
    static func run(crashSample: String?) async -> Bool {
        let suite = "fanyi.selftest.usage.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return false }
        defer { defaults.removePersistentDomain(forName: suite) }
        let stats = UsageStats(defaults: defaults)
        var sent: [(String, [String: Any])] = []
        var reply = UsageStats.Delivery.accepted
        stats.post = { path, body in
            guard reply == .accepted else { return reply }
            sent.append((path, (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]))
            return .accepted
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        stats.crashDirectory = tmp
        var day = Date(timeIntervalSince1970: 1_765_000_000)  // 固定的一天，中午前后
        stats.now = { day }
        var ok = true
        func check(_ name: String, _ condition: Bool) {
            print("\(condition ? "通过" : "失败")：\(name)")
            if !condition { ok = false }
        }

        // A1：一天里翻译 3 次、改写 2 次（1 次失败），当天不发，第二天发一条
        for _ in 0..<3 { stats.note(.translated) }
        stats.note(.polished)
        stats.note(.polishFailed)
        await stats.flush()
        check("当天不发", sent.isEmpty)
        day += 86400
        await stats.flush()
        let usage = sent.filter { $0.0 == "usage" }.map(\.1)
        check("第二天发一条", usage.count == 1)
        if let report = usage.first {
            check("次数对", report["translated"] as? Int == 3 && report["polished"] as? Int == 1
                  && report["polishFailed"] as? Int == 1 && report["translateFailed"] as? Int == 0)
            check("近 7 天 1 天", report["active7"] as? Int == 1)
            check("只有这些字段", Set(report.keys) == ["v", "day", "version", "os", "service", "translated",
                                                    "translateFailed", "polished", "polishFailed", "active7"])
        }
        sent.removeAll()
        await stats.flush()
        check("发过的不重发", sent.isEmpty)

        // A6：发不出去时留着，恢复后补发
        stats.note(.translated)
        day += 86400
        reply = .retryLater
        await stats.flush()
        reply = .accepted
        await stats.flush()
        check("断网后补发", sent.filter { $0.0 == "usage" }.count == 1)
        sent.removeAll()

        // 被服务器拒收（4xx）的那天跳过，不堵住后面的
        stats.note(.translated)
        day += 86400
        reply = .rejected
        await stats.flush()
        reply = .accepted
        stats.note(.translated)
        day += 86400
        await stats.flush()
        check("拒收的跳过、后面照发", sent.filter { $0.0 == "usage" }.count == 1)
        sent.removeAll()

        // A2：关掉开关后什么都不发，打开后也不补发关着期间的
        defaults.set(false, forKey: UsageStats.enabledKey)
        stats.note(.translated)
        day += 86400
        await stats.flush()
        check("关着不发", sent.isEmpty)
        defaults.set(true, forKey: UsageStats.enabledKey)
        await stats.flush()
        check("打开后不补发关着期间的", sent.isEmpty)

        // A3：闪退报告
        if let crashSample {
            let sample = URL(fileURLWithPath: crashSample)
            stats.now = { Date() }
            let old = tmp.appendingPathComponent("Fanyi-2099-01-01-000000.ips")
            try? FileManager.default.copyItem(at: sample, to: old)
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: old.path)
            defaults.set(false, forKey: UsageStats.enabledKey)
            await stats.flush()
            defaults.set(true, forKey: UsageStats.enabledKey)
            await stats.flush()
            check("关着期间的闪退打开后也不发", sent.isEmpty)
            let fresh = tmp.appendingPathComponent("Fanyi-2099-01-02-000000.ips")
            try? FileManager.default.copyItem(at: sample, to: fresh)
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: fresh.path)
            await stats.flush()
            let crashes = sent.filter { $0.0 == "crash" }.map(\.1)
            check("发一份闪退报告", crashes.count == 1)
            if let crash = crashes.first, let frames = crash["frames"] as? [String] {
                print("  \(crash["version"] ?? "")（\(crash["build"] ?? "")）\(crash["type"] ?? "") \(crash["signal"] ?? "")，\(frames.count) 帧：")
                frames.prefix(5).forEach { print("    \($0)") }
                check("有异常类型和 UUID", !(crash["type"] as? String ?? "").isEmpty && (crash["uuid"] as? String ?? "").count == 36)
                check("自己的帧只有偏移", frames.contains { $0.hasPrefix("Fanyi +0x") })
                check("不含路径", !frames.contains { $0.contains("/") })
                check("每帧不超过 300 字", frames.allSatisfy { $0.count <= 300 })
                check("不发崩溃时间", crash["time"] == nil)
            }
            sent.removeAll()
            await stats.flush()
            check("同一份不重发", sent.isEmpty)
        }
        print(ok ? "全部通过" : "有失败")
        return ok
    }
}

/// 视图树里所有某类控件（自测用）。
@MainActor
private func descendants<T: NSView>(of view: NSView, _ type: T.Type) -> [T] {
    ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { descendants(of: $0, type) }
}

/// 造一个发给某个窗口的按键事件（自测用）。
@MainActor
private func keyEvent(_ type: NSEvent.EventType, _ chars: String, _ flags: NSEvent.ModifierFlags, code: Int = 0, in window: NSWindow) -> NSEvent? {
    NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                     windowNumber: window.windowNumber, context: nil, characters: chars,
                     charactersIgnoringModifiers: chars, isARepeat: false, keyCode: UInt16(code))
}

/// 验收用（.claude/skills/verify-fanyi）：打开一个界面后一直开着，等外面用真实的鼠标键盘去操作。
///
///     FANYI_VERIFY=popup|input|settings|vocabulary|history|library|review|diagnostics \
///     FANYI_VERIFY_DIR=<目录> FANYI_DATA_DIR=<临时数据目录> <换了 bundle id 的副本>/Contents/MacOS/Fanyi
///
/// - 只能在换了 bundle id 的副本里跑（设置、生词本都写到副本自己的地方，不碰正在用的那份）。
/// - popup：目录里放 source.txt（原文），可选 context.txt（原句）；有 result.txt 就显示它（不调翻译服务），没有就真的翻译。
/// - settings：FANYI_SETTINGS_TAB 选分页。
/// - 不注册快捷键、划不了词（副本没有辅助功能权限）；浮窗“点别处就关”用的是正式版同一套监听。
/// - 浮窗状态一变就写到目录里的 state.json（0.1 秒看一次）；FANYI_VERIFY_SECONDS（默认 600）秒后自己退出。
@MainActor
enum VerifyMode {
    static var surface: String? { ProcessInfo.processInfo.environment["FANYI_VERIFY"] }

    private struct State: Encodable {
        struct Turn: Encodable { let question: String; let answer: String; let error: String? }
        let visible: Bool
        let source: String
        let result: String
        let loading: Bool
        let error: String?
        let pinned: Bool
        let favorited: Bool
        let chatInput: String
        let chatLoading: Bool
        let chat: [Turn]
    }

    static func run(_ surface: String, popup: PopupController) {
        setvbuf(stdout, nil, _IOLBF, 0)
        let env = ProcessInfo.processInfo.environment
        guard Bundle.main.bundleIdentifier != "com.local.fanyi" else { print("只能在换了 bundle id 的副本里跑"); exit(2) }
        guard let path = env["FANYI_VERIFY_DIR"] else { print("必须给 FANYI_VERIFY_DIR"); exit(2) }
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        func read(_ name: String) -> String? { readTrimmed(name, in: dir) }
        let screen = NSScreen.main?.visibleFrame ?? .zero
        switch surface {
        case "popup":
            let capture = Capture(text: read("source.txt") ?? "", context: read("context.txt"))
            let point = NSPoint(x: screen.midX - 200, y: screen.midY + 200)
            if let result = read("result.txt") {
                popup.showDemo(capture, result: result, sceneID: nil, near: point)
            } else {
                popup.show(capture, near: point)
            }
        case "input": popup.showInput()
        default:
            guard showWindow(named: surface, env: env) else { print("不认识的界面：\(surface)"); exit(2) }
        }
        NSApp.activate(ignoringOtherApps: true)
        print("verify ready: \(surface) pid=\(ProcessInfo.processInfo.processIdentifier)")
        let seconds = env["FANYI_VERIFY_SECONDS"].flatMap(Double.init) ?? 600
        Task {
            let deadline = Date().addingTimeInterval(seconds)
            var written = Data()
            while Date() < deadline {
                let model = popup.model
                let state = State(visible: popup.isVisible, source: model.source, result: model.result,
                                  loading: model.isLoading, error: model.errorMessage, pinned: model.pinned,
                                  favorited: model.isFavorited, chatInput: model.chatInput, chatLoading: model.chatLoading,
                                  chat: model.chat.map { .init(question: $0.question, answer: $0.answer, error: $0.error) })
                if let data = try? JSONEncoder().encode(state), data != written {
                    try? data.write(to: dir.appendingPathComponent("state.json"), options: .atomic)
                    written = data
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            exit(0)
        }
    }
}

/// 读目录里的一个文本文件（去掉首尾空白）；没有这个文件返回 nil。
private func readTrimmed(_ name: String, in dir: URL) -> String? {
    (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// 按名字打开一个普通窗口（截图自测和验证模式共用）；不认识的名字返回 false。
@MainActor
private func showWindow(named name: String, env: [String: String]) -> Bool {
    switch name {
    case "settings": Windows.showSettings(tab: env["FANYI_SETTINGS_TAB"].flatMap(SettingsTab.init(rawValue:)) ?? .general)
    case "vocabulary": Windows.showVocabulary()
    case "history": Windows.showHistory()
    case "library": Windows.showLibrary()
    case "review": Windows.showReview()
    case "diagnostics": Windows.showDiagnostics()
    case "onboarding": Windows.showOnboarding(step: Int(env["FANYI_ONBOARDING_STEP"] ?? "1") ?? 1)
    default: return false
    }
    return true
}
