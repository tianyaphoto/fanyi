import AppIntents

/// 快捷指令（App Intents）：在「快捷指令」App 里搜「翻译神器」就能找到这几个动作，
/// 可以接在别的动作后面（例如「获取剪贴板」→「用翻译神器翻译」→「拷贝到剪贴板」）。
/// 和命令行一样走 `Automation`：同一套术语表、资料库和检查，要用大模型服务。

enum IntentLanguage: String, AppEnum {
    case auto
    case chinese = "zh-Hans"
    case english = "en"
    case indonesian = "id"
    case malay = "ms"
    case traditionalChinese = "zh-Hant"
    case japanese = "ja"
    case korean = "ko"
    case vietnamese = "vi"
    case thai = "th"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "目标语言"
    static let caseDisplayRepresentations: [IntentLanguage: DisplayRepresentation] = [
        .auto: "自动（按设置里的语言对）",
        .chinese: "简体中文",
        .english: "英语",
        .indonesian: "印尼语",
        .malay: "马来语",
        .traditionalChinese: "繁体中文",
        .japanese: "日语",
        .korean: "韩语",
        .vietnamese: "越南语",
        .thai: "泰语",
    ]

    var language: Language? { self == .auto ? nil : Language.find(rawValue) }
}

struct TranslateTextIntent: AppIntent {
    static let title: LocalizedStringResource = "用翻译神器翻译"
    static let description = IntentDescription("按你的语言对、术语表和资料库翻译一段文字，返回译文。")
    static let openAppWhenRun = false

    @Parameter(title: "文字")
    var text: String

    @Parameter(title: "译成", default: .auto)
    var target: IntentLanguage

    static var parameterSummary: some ParameterSummary {
        Summary("翻译 \(\.$text)，译成 \(\.$target)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let output = try await Automation.translate(text, to: target.language)
        return .result(value: output)
    }
}

struct PolishTextIntent: AppIntent {
    static let title: LocalizedStringResource = "用翻译神器改写"
    static let description = IntentDescription("把中英夹杂的草稿改写成地道英文；填了改写动作（例如 weekly、写成周报）就执行那个动作。返回结果。")
    static let openAppWhenRun = false

    @Parameter(title: "文字")
    var text: String

    @Parameter(title: "改写动作", description: "动作的名字或 id，留空就是改写成英文")
    var action: String?

    static var parameterSummary: some ParameterSummary {
        Summary("改写 \(\.$text)") {
            \.$action
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let output = try await Automation.polish(text, action: action)
        return .result(value: output)
    }
}

struct FanyiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TranslateTextIntent(), phrases: ["用\(.applicationName)翻译"],
                    shortTitle: "翻译", systemImageName: "character.bubble")
        AppShortcut(intent: PolishTextIntent(), phrases: ["用\(.applicationName)改写"],
                    shortTitle: "改写成英文", systemImageName: "wand.and.stars")
    }
}
