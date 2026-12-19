import AppKit
import SwiftUI
import Carbon.HIToolbox
import Vision

/// 串联：划词监听 → 小图标 → 翻译浮窗；截图 → OCR → 翻译浮窗。
@MainActor
final class Coordinator {
    static let shared = Coordinator()

    private let monitor = SelectionMonitor()
    private let icon = IconPanelController()
    private let popup = PopupController()
    private var capturing = false

    /// 划词出小图标、点别处收起小图标和浮窗。
    private func startMonitor() {
        monitor.onSelection = { [weak self] capture, point in
            guard let self else { return }
            self.icon.show(near: point) { [weak self] origin in
                self?.popup.show(capture, near: origin)
            }
        }
        monitor.onMouseDown = { [weak self] in
            self?.icon.hide()
            self?.popup.closeIfNotPinned()
        }
        monitor.onActivity = { [weak self] in self?.icon.hide() }
        monitor.start()
    }

    func start() {
        if let surface = VerifyMode.surface {
            // 和正式版同一套“点别处就关”的监听；不弹辅助功能授权、不注册快捷键
            startMonitor()
            VerifyMode.run(surface, popup: popup)
            return
        }
        if let name = SelfTest.name {
            SelfTest.run(name)
            return
        }
        if let target = AXProbe.target {
            AXProbe.run(target)
            return
        }
        if let bundle = ClipboardSelfTest.bundle {
            ClipboardSelfTest.run(bundle)
            return
        }
        if let mode = PolishSelfTest.mode {
            PolishSelfTest.run(mode)
            return
        }
        if let url = EvalMode.casesURL {
            EvalMode.run(url)
            return
        }
        if let dir = DemoMode.directory {
            DemoMode.run(in: dir, popup: popup)
            return
        }
        if !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            AXIsProcessTrustedWithOptions(options)
        }

        startMonitor()

        // 划词自测：在指定屏幕坐标模拟双击选词，看划词手势能不能读到文字（会出小图标）
        if let point = DragSelfTest.point {
            DragSelfTest.run(at: point, monitor: monitor)
            return
        }
        // 点击自测要真实的全局监听，但不注册快捷键（免得和正在用的 App 抢）
        if let button = ClickSelfTest.button {
            ClickSelfTest.run(button, popup: popup)
            return
        }
        ClipboardHistory.shared.start()
        ShortcutCenter.shared.handler = { [weak self] action in self?.perform(action) }
        ShortcutCenter.shared.apply()
    }

    func perform(_ action: HotKeyAction) {
        switch action {
        case .selection: translateSelection()
        case .screenshot: captureAndTranslate()
        case .input: showInput()
        case .polishField: PolishCoordinator.shared.polishField()
        case .polishClipboard: PolishCoordinator.shared.polishClipboard()
        case .clipboardHistory: ClipboardPanelController.shared.toggle()
        case .ocrCopy: captureAndCopyText()
        case .polishAction: PolishActionMenu.show()
        case .reply: ReplyAssistant.shared.start()
        case .meeting: MeetingCaptions.shared.toggle()
        }
    }

    /// 翻译一段给定的文字（fanyi:// 链接、服务菜单）：浮窗出现在鼠标旁边。
    func translateText(_ text: String, target: Language? = nil, source: SourceInfo? = nil) {
        icon.hide()
        popup.show(Capture(text: text, source: source), near: NSEvent.mouseLocation, target: target)
    }

    // MARK: 输入翻译

    func showInput() {
        icon.hide()
        popup.showInput()
    }

    // MARK: 划词（快捷键）

    func translateSelection() {
        icon.hide()
        let point = NSEvent.mouseLocation
        guard AXIsProcessTrusted() else {
            popup.showMessage("需要「辅助功能」权限才能读取选中的文字，请在设置中授权。", near: point)
            return
        }
        let log = DiagnosticsLog.shared
        let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? "未知应用"
        log.add("收到快捷键：翻译选中文字（\(app)）", category: .translate)
        Task {
            if let capture = await SelectionReader.capture(forceCopy: true) {
                log.add("读到选中文字 \(capture.text.count) 字", category: .translate)
                popup.show(capture, near: point)
            } else {
                log.add("没有读取到选中的文字（\(app)）", .warning, category: .translate)
                popup.showMessage("没有读取到选中的文字。", near: point)
            }
        }
    }

    // MARK: 截图翻译

    func captureAndTranslate() { capture(copyOnly: false) }

    /// 截图识别文字，直接放进剪贴板：不翻译、不弹浮窗，只在屏幕上方提示一下。
    func captureAndCopyText() { capture(copyOnly: true) }

    /// 把识别出的文字放进剪贴板并提示。返回提示文字（自测用）。
    @discardableResult
    static func copyRecognized(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            Toast.shared.show("截图中没有识别到文字", style: .warning)
            return "截图中没有识别到文字"
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(trimmed, forType: .string)
        let preview = trimmed.replacingOccurrences(of: "\n", with: " ")
        let message = "已复制识别出的 \(trimmed.count) 个字：\(preview.prefix(40))\(preview.count > 40 ? "…" : "")"
        Toast.shared.show(message)
        return message
    }

    private func capture(copyOnly: Bool) {
        guard !capturing else { return }
        icon.hide()
        if !copyOnly { popup.close() }

        if !CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess() {
            popup.showMessage("需要「屏幕录制」权限才能截图翻译。请在 系统设置 → 隐私与安全性 → 录屏与系统录音 中允许本 App，然后重新打开 App。", near: NSEvent.mouseLocation)
            return
        }

        var source = ContextReader.sourceInfo()
        source?.suffix = "（截图）"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fanyi-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", url.path] // -i 交互式框选，-x 静音
        let useVision = !copyOnly && Settings.screenshotVisionEnabled && Settings.provider.supportsVision
        process.terminationHandler = { _ in
            let shot = Self.readScreenshot(at: url, withImage: useVision)
            try? FileManager.default.removeItem(at: url)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let coordinator = Coordinator.shared
                    coordinator.capturing = false
                    let point = NSEvent.mouseLocation
                    guard let shot else { return } // 用户按 Esc 取消了截图
                    if copyOnly {
                        Coordinator.copyRecognized(shot.text)
                    } else if shot.text.isEmpty && shot.image == nil {
                        coordinator.popup.showMessage("截图中没有识别到文字。", near: point)
                    } else {
                        coordinator.popup.show(Capture(text: shot.text, source: source ?? SourceInfo(suffix: "（截图）"),
                                                       image: shot.image), near: point)
                    }
                }
            }
        }
        do {
            try process.run()
            capturing = true
        } catch {
            popup.showMessage("无法启动截图：\(error.localizedDescription)", near: NSEvent.mouseLocation)
        }
    }

    struct Shot {
        var text: String
        var image: ImageAttachment?
    }

    /// 读取截图：本地 OCR（Apple Vision），看图翻译时再附上图片本身。返回 nil 表示没有截图文件（用户取消）。
    nonisolated static func readScreenshot(at url: URL, withImage: Bool) -> Shot? {
        guard let image = NSImage(contentsOf: url),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return Shot(text: recognizeText(in: cgImage), image: withImage ? attachment(from: cgImage) : nil)
    }

    /// 压到模型接口能接受的大小：长边不超过 2000 像素，PNG 过大时改用 JPEG。
    nonisolated private static func attachment(from cgImage: CGImage) -> ImageAttachment? {
        let width = CGFloat(cgImage.width), height = CGFloat(cgImage.height)
        let scale = min(1, 2000 / max(width, height))
        var output = cgImage
        if scale < 1 {
            let size = CGSize(width: (width * scale).rounded(), height: (height * scale).rounded())
            guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(origin: .zero, size: size))
            guard let scaled = context.makeImage() else { return nil }
            output = scaled
        }
        let rep = NSBitmapImageRep(cgImage: output)
        if let png = rep.representation(using: .png, properties: [:]), png.count <= 3_000_000 {
            return ImageAttachment(data: png, mediaType: "image/png")
        }
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return nil }
        return ImageAttachment(data: jpeg, mediaType: "image/jpeg")
    }

    /// 识别语言：英文、设置里的两种语言（系统支持的话）、中文；配合 automaticallyDetectsLanguage 由系统逐段判断。
    /// 不开自动判断时，排第一的语言会压过其它语言：英文排第一，中文整段认成乱码；中文排第一，英文变成全角标点、of 认成 0f。
    nonisolated private static func ocrLanguages(_ request: VNRecognizeTextRequest) -> [String] {
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let pair = Settings.languagePair
        var result: [String] = ["en-US"]
        for language in pair.languages {
            let match = supported.first { $0 == language.code }
                ?? (language.isChinese ? nil : supported.first { $0.hasPrefix(language.code + "-") })
            if let match, !result.contains(match) { result.append(match) }
        }
        for code in ["en-US", "zh-Hans", "zh-Hant"] where !result.contains(code) { result.append(code) }
        return result
    }

    /// 本地 OCR。先用「英文优先 + 系统自动判断语言」认一遍；结果里一个汉字、假名、韩文都没有时，
    /// 再用「中文（或设置里的日语、韩语）优先」认一遍，认出的这类文字更多就用第二遍。
    /// 原因：自动判断有时会把整张中文截图判成英文，中文被认成「REE É ₩」之类的乱码（Claude 桌面版截图实际遇到过）。
    nonisolated private static func recognizeText(in cgImage: CGImage) -> String {
        func run(cjkFirst: Bool) -> String {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            var languages = ocrLanguages(request)
            if cjkFirst {
                let pair = Settings.languagePair
                let wide = [pair.primary, pair.secondary].first { $0.script == .japanese || $0.script == .hangul }
                let lead = wide.flatMap { lang in languages.first { $0.hasPrefix(lang.code + "-") } } ?? "zh-Hans"
                languages.removeAll { $0 == lead }
                languages.insert(lead, at: 0)
            }
            request.recognitionLanguages = languages
            request.automaticallyDetectsLanguage = !cjkFirst
            try? VNImageRequestHandler(cgImage: cgImage).perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let first = run(cjkFirst: false)
        guard ScriptProfile(first).wide == 0 else { return first }
        let second = run(cjkFirst: true)
        let profile = ScriptProfile(second)
        return Double(profile.wide) >= max(2, profile.total * 0.15) ? second : first
    }
}

// MARK: - 小图标

private final class IconView: NSView {
    var onClick: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        let symbol = NSImage(systemSymbolName: "translate", accessibilityDescription: "翻译")
            ?? NSImage(systemSymbolName: "character.bubble.fill", accessibilityDescription: "翻译")
        let imageView = NSImageView(frame: bounds.insetBy(dx: 4, dy: 4))
        imageView.image = symbol
        imageView.contentTintColor = .white
        imageView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(imageView)
        toolTip = "翻译"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
}

@MainActor
final class IconPanelController {
    private let size: CGFloat = 26
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(near point: NSPoint, onClick: @escaping (NSPoint) -> Void) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        var origin = NSPoint(x: point.x + 10, y: point.y - size - 10)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x, visible.minX), visible.maxX - size)
            origin.y = min(max(origin.y, visible.minY), visible.maxY - size)
        }
        panel.setFrameOrigin(origin)
        (panel.contentView as? IconView)?.onClick = { [weak self] in
            self?.hide()
            onClick(origin)
        }
        panel.orderFrontRegardless()

        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.hide() }
        }
    }

    func hide() {
        hideTask?.cancel()
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let rect = NSRect(x: 0, y: 0, width: size, height: size)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = IconView(frame: rect)
        return panel
    }
}

// MARK: - 翻译浮窗

/// 无边框浮窗：没有系统标题栏（标题栏会吃掉顶部按钮的点击，还会露出红黄绿三个按钮），圆角和阴影自己画。
private final class PopupPanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

/// 浮窗不是当前窗口时，第一次点击也直接交给按钮，而不是只用来激活窗口。
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class PopupController {
    let model = TranslationModel()
    private var panel: PopupPanel?
    /// 单词、短句的浮窗大小
    private let compactSize = NSSize(width: 420, height: 300)
    /// 整段、多段长文本的浮窗大小（会按屏幕缩小）
    private let largeSize = NSSize(width: 580, height: 560)
    /// 开始追问后浮窗至少这么高
    private let chatMinHeight: CGFloat = 480

    func show(_ capture: Capture, near point: NSPoint, target: Language? = nil) {
        present(near: point, anchor: capture.anchor, large: TranslationModel.isLong(capture.text))
        model.inputMode = false
        model.translate(capture, target: target)
    }

    func showMessage(_ message: String, near point: NSPoint) {
        present(near: point, anchor: nil, large: false)
        model.showMessage(message)
    }

    /// 输入翻译：像 Spotlight 一样出现在当前屏幕上方居中，并接收键盘输入。
    func showInput() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if !(panel.isVisible && model.pinned) {
            let mouse = NSEvent.mouseLocation
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
                let visible = screen.visibleFrame
                let size = compactSize
                let origin = NSPoint(x: visible.midX - size.width / 2,
                                     y: visible.maxY - visible.height * 0.22 - size.height)
                panel.setFrame(NSRect(origin: origin, size: size), display: true)
            }
        }
        model.startInput()
        panel.makeKeyAndOrderFront(nil)
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    /// 点了别处：没固定、也没在追问时才关（聊到一半去别的窗口看一眼，对话还在）。
    func closeIfNotPinned() {
        if !model.pinned && !model.chatActive { close() }
    }

    /// 开始追问时把小浮窗加高（顶边不动，往下长；下面不够就往上挪），放得下对话。
    func growForChat() {
        guard let panel, panel.isVisible, panel.frame.height < chatMinHeight else { return }
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame.insetBy(dx: 8, dy: 8) ?? panel.frame
        var frame = panel.frame
        let height = min(chatMinHeight, visible.height)
        frame.origin.y = max(frame.maxY - height, visible.minY)
        frame.size.height = height
        panel.setFrame(frame, display: true, animate: true)
    }

    func close() {
        model.cancel()
        model.pinned = false
        panel?.orderOut(nil)
    }

    private func present(near point: NSPoint, anchor: NSRect?, large: Bool) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if !(panel.isVisible && model.pinned) {
            let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main
            let visible = (screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)).insetBy(dx: 8, dy: 8)
            var size = large ? largeSize : compactSize
            size.width = min(size.width, visible.width)
            size.height = min(size.height, visible.height * 0.75)
            panel.setFrame(Self.placement(size: size, point: point, anchor: anchor, visible: visible), display: true)
        }
        panel.orderFrontRegardless()
    }

    /// 选浮窗的位置：优先放在选中文字的下方、上方、右侧、左侧，不挡住选中的文字；
    /// 上下空间不够整窗时允许变矮（不低于 220）；都放不下时贴到空间较大的一侧屏幕边缘。
    static func placement(size: NSSize, point: NSPoint, anchor: NSRect?, visible: NSRect) -> NSRect {
        let gap: CGFloat = 8
        let minHeight: CGFloat = 220
        let a = anchor ?? NSRect(x: point.x, y: point.y - 4, width: 1, height: 8)
        func clampX(_ x: CGFloat) -> CGFloat { min(max(x, visible.minX), visible.maxX - size.width) }
        func clampY(_ y: CGFloat, _ h: CGFloat) -> CGFloat { min(max(y, visible.minY), visible.maxY - h) }
        let x = clampX(point.x - 24)

        let below = a.minY - gap - visible.minY
        let above = visible.maxY - (a.maxY + gap)
        if below >= size.height { return NSRect(x: x, y: a.minY - gap - size.height, width: size.width, height: size.height) }
        if above >= size.height { return NSRect(x: x, y: a.maxY + gap, width: size.width, height: size.height) }

        let right = visible.maxX - (a.maxX + gap)
        let left = a.minX - gap - visible.minX
        let y = clampY(point.y - size.height / 2, size.height)
        if right >= size.width { return NSRect(x: a.maxX + gap, y: y, width: size.width, height: size.height) }
        if left >= size.width { return NSRect(x: a.minX - gap - size.width, y: y, width: size.width, height: size.height) }

        // 上下都放不下整窗：放进空间大的那边并变矮
        if max(below, above) >= minHeight {
            let h = max(below, above)
            let originY = below >= above ? a.minY - gap - h : a.maxY + gap
            return NSRect(x: x, y: originY, width: size.width, height: h)
        }
        // 选区几乎占满屏幕：贴到左右空间较大的一侧
        let edgeX = (point.x - visible.minX) > (visible.maxX - point.x) ? visible.minX : visible.maxX - size.width
        return NSRect(x: edgeX, y: y, width: size.width, height: size.height)
    }

    private func makePanel() -> PopupPanel {
        let panel = PopupPanel(contentRect: NSRect(origin: .zero, size: compactSize),
                               styleMask: [.borderless, .resizable, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 320, height: 180)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.onEscape = { [weak self] in self?.close() }
        let root = TranslationView(model: model, onClose: { [weak self] in self?.close() },
                                   onChatStart: { [weak self] in self?.growForChat() })
            .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        let host = FirstClickHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host
        panel.setContentSize(compactSize)
        return panel
    }

    private static let cornerRadius: CGFloat = 12
}

extension PopupController {
    /// 开发用（见 Debug.swift）：显示假的原文和译文，不调用翻译服务。
    func showDemo(_ capture: Capture, result: String, sceneID: String?, near point: NSPoint) {
        show(capture, near: point)
        model.cancel()
        if let sceneID { model.scene = SceneStore.shared.scene(id: sceneID) }
        if let dir = DemoMode.directory,
           let glossary = try? String(contentsOf: dir.appendingPathComponent("glossary.txt"), encoding: .utf8) {
            model.retrieval = Retrieval(glossary: KnowledgeStore.parseGlossary(glossary))
        }
        if ProcessInfo.processInfo.environment["FANYI_DEMO_STREAM"] == nil { model.result = result; return }
        model.isLoading = true
        Task {
            var rest = Substring(result)
            while !rest.isEmpty {
                model.result += rest.prefix(12)
                rest = rest.dropFirst(12)
                try? await Task.sleep(for: .milliseconds(8))
            }
            model.isLoading = false
        }
    }

    func resizeForDemo(height: Double) {
        guard let panel = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible && $0.frame.width > 100 }) else { return }
        var frame = panel.frame
        frame.origin.y -= height - frame.height
        frame.size.height = height
        panel.setFrame(frame, display: true)
    }

    /// 模拟在固定按钮的位置按下、松开鼠标（走窗口正常的事件分发，标题栏会不会吃掉点击也能测出来）。
    func clickPinForTesting() {
        guard let panel = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible && $0.frame.width > 100 }) else { return }
        // 固定按钮在关闭按钮左边：右边距 8 + 一个按钮宽 26 + 半个按钮宽 13；纵向在顶部 10 + 按钮高的一半 12
        let point = NSPoint(x: panel.frame.width - 8 - 26 - 13, y: panel.frame.height - 10 - 12)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                panel.sendEvent(event)
            }
        }
    }

    func snapshot(to url: URL) {
        // 连窗口边框一起截（标题栏按钮在 contentView 的上一层）
        guard let window = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible && $0.frame.width > 100 }),
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
