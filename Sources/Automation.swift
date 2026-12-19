import AppKit
import Carbon

/// 不开浮窗的翻译和改写：命令行、快捷指令、fanyi:// 链接、服务菜单共用。
/// 和浮窗、一键改写用同一套提示词、术语表、资料库和检查，只是结果直接交回给调用方。
@MainActor
enum Automation {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// 这些入口都要用大模型：系统翻译离不开浮窗（Apple 的翻译框架要挂在界面上）。
    static func requireLLM() throws {
        let provider = Settings.provider
        guard provider.isLLM else {
            throw Failure(message: "命令行、快捷指令和文档翻译要用大模型服务（DeepSeek、Claude、OpenAI 等）。系统翻译只能在翻译浮窗里用。请在 设置 → 翻译服务 里换一个。")
        }
        guard provider.isConfigured else {
            throw Failure(message: "翻译服务还没配置好（\(provider.title) 缺 API Key 或模型名）。请先在 设置 → 翻译服务 里填好。")
        }
    }

    /// 翻译一段文字，返回译文。target 为 nil 时按设置里的语言对自动决定。
    static func translate(_ raw: String, to target: Language? = nil, source: SourceInfo? = nil) async throws -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure(message: "没有要翻译的文字。") }
        try requireLLM()
        let scene = SceneStore.shared.detect(for: source)
        let retrieval = KnowledgeStore.shared.retrieve(text: text, context: nil, sceneID: scene.id)
        let result = try await Translator.translate(text: text, scene: scene, retrieval: retrieval, target: target)
        return result.text
    }

    /// 改写一段文字：不指定动作时改写成地道英文（按来源自动选语气）；指定时执行那个改写动作。
    /// - Parameter action: 动作的 id 或名字，例如 weekly、「写成周报」。
    static func polish(_ raw: String, action: String? = nil, source: SourceInfo? = nil) async throws -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure(message: "没有要改写的文字。") }
        try requireLLM()
        let context = PolishContextBuilder.make(source: source, text: text)
        let job: PolishJob
        if let action, !action.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let found = findAction(action) else {
                let names = PolishActionStore.shared.actions.map { "\($0.id)（\($0.name)）" }.joined(separator: "、")
                throw Failure(message: "没有叫「\(action)」的改写动作。可以用：\(names)")
            }
            job = .action(found)
        } else {
            job = .tone(context.autoTone ?? .standard)
        }
        return try await PolishService.process(text, job: job, context: context)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func findAction(_ key: String) -> PolishAction? {
        let key = key.trimmingCharacters(in: .whitespaces)
        let actions = PolishActionStore.shared.actions
        return actions.first { $0.id == key }
            ?? actions.first { $0.name == key }
            ?? actions.first { $0.id.lowercased() == key.lowercased() }
    }
}

// MARK: - fanyi:// 链接

/// fanyi:// 链接能做的事。
///
///     fanyi://translate?text=Hello&to=zh-Hans   翻译这段文字，浮窗显示（不给 text 时翻译当前选中的文字）
///     fanyi://polish?text=这个需求下周上线&action=weekly   改写（或执行改写动作），结果放进剪贴板（不给 text 时改写剪贴板）
///     fanyi://input      打开输入翻译
///     fanyi://document   打开整篇文档翻译窗口
///     fanyi://settings   打开设置
///
/// 故意不接受文件路径：网页也能打开这种链接，不能让它替用户选文件。
enum URLCommand: Equatable {
    case translate(text: String?, target: Language?)
    case polish(text: String?, action: String?)
    case input
    case document
    case settings

    static let scheme = "fanyi"

    static func parse(_ url: URL) -> URLCommand? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        // fanyi://translate?… 的命令在 host；fanyi:translate?… 这种写法在 path
        let name = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ key: String) -> String? {
            guard let raw = items.first(where: { $0.name == key })?.value else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : raw
        }
        switch name {
        case "translate", "t": return .translate(text: value("text"), target: value("to").flatMap(Language.find))
        case "polish", "p", "rewrite": return .polish(text: value("text"), action: value("action"))
        case "input": return .input
        case "document", "doc", "documents": return .document
        case "settings", "preferences": return .settings
        default: return nil
        }
    }

    @MainActor
    static func handle(_ url: URL) {
        guard let command = parse(url) else {
            DiagnosticsLog.shared.add("认不出的链接：\(url.absoluteString.prefix(80))", .warning, category: .app)
            Toast.shared.show("翻译神器认不出这个链接", style: .warning)
            return
        }
        DiagnosticsLog.shared.add("收到链接：fanyi://\(url.host ?? "")", category: .app)
        switch command {
        case .translate(let text, let target):
            if let text { Coordinator.shared.translateText(text, target: target) } else { Coordinator.shared.translateSelection() }
        case .polish(let text, let action):
            guard let text else {
                PolishCoordinator.shared.polishClipboard()
                return
            }
            Automation.polishToClipboard(text, action: action)
        case .input: Coordinator.shared.showInput()
        case .document: Windows.showDocument()
        case .settings: Windows.showSettings()
        }
    }
}

extension Automation {
    /// 改写后把结果放进剪贴板，屏幕上方提示一下（链接和服务菜单用）。
    static func polishToClipboard(_ text: String, action: String?, source: SourceInfo? = nil) {
        Toast.shared.show(action == nil ? "正在改写…" : "正在执行改写动作…", seconds: 30)
        Task {
            do {
                let output = try await polish(text, action: action, source: source)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(output, forType: .string)
                Toast.shared.show("改写结果已复制到剪贴板")
                UsageStats.shared.note(.polished)
            } catch {
                Toast.shared.show("改写失败：\(error.localizedDescription)", style: .error, seconds: 6)
                UsageStats.shared.note(.polishFailed)
            }
        }
    }

    /// 收 fanyi:// 链接。SwiftUI 的 App 也会把链接交给 AppDelegate 的 application(_:open:)，两条路都接，
    /// 同一个链接只会走其中一条。
    static func installURLHandler() {
        NSAppleEventManager.shared().setEventHandler(
            URLEventReceiver.shared, andSelector: #selector(URLEventReceiver.handle(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    /// 服务菜单（右键 → 服务）。
    static func installServices() {
        NSApp.servicesProvider = ServiceProvider.shared
        NSUpdateDynamicServices()
    }
}

final class URLEventReceiver: NSObject {
    static let shared = URLEventReceiver()

    @objc func handle(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: string) else { return }
        MainActor.assumeIsolated { URLCommand.handle(url) }
    }
}

// MARK: - 服务菜单

/// 在任何 App 里选中文字 → 右键 → 服务：「用翻译神器翻译」「用翻译神器改写成英文」；
/// 在访达里选中文件 → 右键 → 服务（或「快速操作」）：「用翻译神器翻译整篇文档」。
/// 方法名要和 project.yml 里 NSServices 的 NSMessage 一致。
final class ServiceProvider: NSObject {
    static let shared = ServiceProvider()

    @objc func translateService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = Self.text(from: pboard) else {
            error.pointee = "没有读到选中的文字" as NSString
            return
        }
        MainActor.assumeIsolated { Coordinator.shared.translateText(text) }
    }

    @objc func polishService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = Self.text(from: pboard) else {
            error.pointee = "没有读到选中的文字" as NSString
            return
        }
        MainActor.assumeIsolated { Automation.polishToClipboard(text, action: nil) }
    }

    @objc func translateDocumentService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard let url = urls.first else {
            error.pointee = "没有读到文件" as NSString
            return
        }
        MainActor.assumeIsolated {
            Windows.showDocument()
            DocumentTranslator.shared.open(url)
        }
    }

    private static func text(from pboard: NSPasteboard) -> String? {
        let text = pboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }
}
