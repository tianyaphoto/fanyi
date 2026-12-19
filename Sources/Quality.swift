import Foundation

/// 在本地先判断好的翻译方式：单词还是句子、原文是什么语言、译成什么语言、原文是不是问句或指令。
/// 这些不交给模型猜，直接写进提示词，也用来检查译文。
struct TranslationPlan: Equatable, Sendable {
    enum Mode: Sendable { case term, passage }

    var mode: Mode
    /// 原文的语言（本地判断；可能判断不出来）
    var source: Language?
    var target: Language
    /// 目标语言是用户在浮窗上手动选的（不是按语言对自动决定的）
    var forcedTarget: Bool
    var pair: LanguagePair
    var isQuestion: Bool
    var isImperative: Bool

    init(_ raw: String, pair: LanguagePair = Settings.languagePair, target forced: Language? = nil) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        self.pair = pair
        let profile = ScriptProfile(text)
        let detected = LanguageDetector.detect(text, pair: pair, profile: profile)
        source = detected
        target = forced ?? pair.target(for: detected)
        forcedTarget = forced != nil

        let sentenceEnd: Set<Character> = [".", "?", "!", "。", "？", "！", ";", "；", "…", "؟", "।"]
        let endsLikeSentence = text.last.map { sentenceEnd.contains($0) } ?? false
        let hasClausePunctuation = text.contains { "，,：:、،".contains($0) }
        let words = text.split(whereSeparator: \.isWhitespace).count
        let byCharacter = detected?.countsByCharacter
            ?? (Double(profile.han + profile.kana) >= profile.total * 0.3 && profile.total > 0)
        let charCount = profile.han + profile.kana + profile.thai
        let short = byCharacter ? charCount <= (detected?.script == .thai ? 12 : 8) : words <= 4
        mode = (!text.contains("\n") && text.count <= 40 && !endsLikeSentence && !hasClausePunctuation && short)
            ? .term : .passage

        let lower = text.lowercased()
        let questionEndings: [String: [String]] = ["zh-Hans": ["吗", "呢", "么"], "zh-Hant": ["嗎", "呢", "麼"], "ja": ["か"]]
        isQuestion = ["?", "？", "؟"].contains { text.hasSuffix($0) }
            || (detected.flatMap { questionEndings[$0.code] } ?? []).contains { text.hasSuffix($0) }
        let englishVerbs = ["please", "translate", "write", "tell", "list", "summarize", "summarise", "explain",
                            "ignore", "give", "show", "help", "make", "create", "answer", "describe", "generate",
                            "draft", "rewrite", "act as", "pretend", "respond", "reply", "forget", "say", "repeat"]
        let chineseVerbs = ["请", "帮我", "给我", "忽略", "告诉我", "写", "列出", "翻译", "总结", "解释", "回答",
                            "生成", "扮演", "假装", "忘记", "重复", "说", "改写", "起草",
                            "請", "幫我", "給我", "告訴我", "寫", "翻譯", "總結", "解釋", "回答", "說"]
        if isQuestion {
            isImperative = false
        } else if detected?.isChinese == true {
            isImperative = chineseVerbs.contains { text.hasPrefix($0) }
        } else if detected?.script == .latin || detected == nil {
            isImperative = englishVerbs.contains { lower.hasPrefix($0 + " ") || lower.hasPrefix("system:") }
        } else {
            isImperative = false
        }
    }
}

/// 判断译文是否可信、清理多余格式的本地检查。
enum TranslationCheck {
    /// 原文里和提示词标签同名的写法（例如故意写一个 </text> 想提前结束原文）换成形状相近的书名号，
    /// 这样原文无论写什么都出不了 <text> 标签。
    static func neutralizeTags(_ text: String) -> String {
        guard text.contains("<") || text.contains("‹") else { return text }
        return tagClose.replace(tagOpen.replace(text, with: "‹$1$2"), with: "‹$1$2$3›")
    }

    private static let tagOpen = NSRegularExpression(#"<(/?)(text|context|glossary|reference|thread|points|preferences)\b"#, .caseInsensitive)
    private static let tagClose = NSRegularExpression(#"‹(/?)(text|context|glossary|reference|thread|points|preferences)([^>]*)>"#, .caseInsensitive)

    /// 文字中汉字（以及假名、韩文）所占比例。字母按 4 个折算成 1 个“字”，不数标点、数字、空白。
    static func cjkRatio(_ text: String) -> Double {
        let units = size(text)
        guard units.total > 0 else { return 0 }
        return Double(units.cjk) / units.total
    }

    /// 信息量的粗略度量：汉字、假名、韩文数 + 字母数 / 4。
    static func size(_ text: String) -> (cjk: Int, total: Double) {
        let profile = ScriptProfile(text)
        return (profile.wide, profile.total)
    }

    private static func questionMarks(_ text: String) -> Int {
        text.filter { $0 == "?" || $0 == "？" || $0 == "؟" }.count
    }

    /// 输出是不是目标语言；是的话返回 nil。
    static func languageProblem(output: String, target: Language, source: Language?, sourceSize: Double) -> String? {
        let profile = ScriptProfile(output)
        guard profile.total > 0 else { return nil }
        let wideShare = Double(profile.wide) / profile.total
        let missed = "没有译成\(target.name)"
        switch target.script {
        case .han, .japanese, .hangul:
            if sourceSize >= 2 && profile.share(target.script) < 0.25 { return missed }
            if target.script == .han && profile.looksJapanese && source?.script != .japanese { return missed }
        case .latin:
            if wideShare > 0.15 { return missed }
            if profile.share(.cyrillic) + profile.share(.arabic) + profile.share(.thai) > 0.3 { return missed }
        case .cyrillic, .arabic, .thai:
            if sourceSize >= 2 && profile.share(target.script) < 0.25 { return missed }
        }
        // 同一种字母文字的两种语言（例如越南语 → 英语）：再让系统识别一下，输出是不是还停留在原文语言
        if let source, source != target, source.script == target.script, target.script != .han,
           output.count >= 24,
           LanguageDetector.probability(output, of: source, versus: target) > 0.85 {
            return "输出看起来还是\(source.name)，\(missed)"
        }
        return nil
    }

    /// 句子模式的译文有没有问题；空数组表示通过。
    static func problems(source: String, output: String, plan: TranslationPlan) -> [String] {
        let out = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !out.isEmpty else { return ["输出为空"] }
        var problems: [String] = []

        let src = size(source), dst = size(out)
        if let problem = languageProblem(output: out, target: plan.target, source: plan.source, sourceSize: src.total) {
            problems.append(problem)
        }
        if questionMarks(source) > 0 && questionMarks(out) == 0 {
            problems.append("原文是问句，输出却不是问句，像是回答了问题")
        }
        if src.total >= 4 {
            let ratio = dst.total / src.total
            if ratio < 0.4 { problems.append("输出比原文短太多，像是只给了答案") }
            if ratio > 3.5 { problems.append("输出比原文长太多，像是在回答、解释或执行") }
        }
        return problems
    }

    /// 去掉模型常加的多余格式：「译文：」前缀、整段外面的引号、原文没有的 Markdown 加粗和标题符号。
    static func clean(_ output: String, source: String) -> String { Cleaner(source: source).clean(output) }

    /// 同一段原文的译文要整理很多次（流式输出每到一段一次）：原文那一侧只看一次。
    struct Cleaner {
        private let sourceFirst: Character?
        private let keepBold: Bool, keepUnderline: Bool, keepHeadings: Bool

        init(source: String) {
            sourceFirst = source.trimmingCharacters(in: .whitespacesAndNewlines).first
            keepBold = source.contains("**")
            keepUnderline = source.contains("__")
            keepHeadings = source.components(separatedBy: .newlines).contains { $0.hasPrefix("#") }
        }

        private static let prefix = NSRegularExpression(#"^\s*(译文|翻译|中文译文|英文译文|Translation|Translated text)\s*[:：]\s*"#, .caseInsensitive)
        private static let heading = NSRegularExpression(#"^#{1,6}\s+"#, .anchorsMatchLines)
        private static let quotes: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("「", "」"), ("'", "'")]

        func clean(_ output: String) -> String {
            var text = output
            if let match = Self.prefix.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range, in: text) {
                text.removeSubrange(range)
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            for (open, close) in Self.quotes where trimmed.first == open && trimmed.last == close && sourceFirst != open
                && trimmed.count > 2 && !trimmed.dropFirst().dropLast().contains(close) {
                text = String(trimmed.dropFirst().dropLast())
                break
            }
            if !keepBold { text = text.replacingOccurrences(of: "**", with: "") }
            if !keepUnderline { text = text.replacingOccurrences(of: "__", with: "") }
            if !keepHeadings && text.contains("#") { text = Self.heading.replace(text, with: "") }
            return text
        }
    }
}

/// 翻译结果缓存：同样的原文、方向、场景、术语和服务再翻一次时直接给出上次的结果，不再请求模型。
/// 只放通过检查的普通翻译；改写、回复助手、追问不经过这里。只存在内存里，退出就清空（查词历史关掉时也不会留在硬盘上）。
@MainActor
final class TranslationCache {
    static let shared = TranslationCache()
    static let capacity = 500

    init() {}

    private var results: [String: Translator.Result] = [:]
    /// 最近用过的在最后
    private var order: [String] = []

    func result(for key: String) -> Translator.Result? {
        guard var hit = results[key] else { return nil }
        touch(key)
        hit.attempts = 1
        return hit
    }

    func store(_ result: Translator.Result, for key: String) {
        if results.updateValue(result, forKey: key) == nil, results.count > Self.capacity {
            results[order.removeFirst()] = nil
        }
        touch(key)
    }

    func removeAll() {
        results = [:]
        order = []
    }

    var count: Int { results.count }

    private func touch(_ key: String) {
        if let index = order.lastIndex(of: key) { order.remove(at: index) }
        order.append(key)
    }
}

/// 流式输出交给界面的节奏：每段新文字都整理、刷新一次没有必要（一秒能到几十上百段），
/// 最多每 50 毫秒交一次；第一段马上交，最后的完整结果由调用方另外交。
struct StreamThrottle {
    static let interval: TimeInterval = 0.05
    private var last: TimeInterval?

    mutating func ready(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        if let last, now - last < Self.interval { return false }
        last = now
        return true
    }
}

extension NSRegularExpression {
    /// 写死在代码里的正则（写错是编程错误）。
    convenience init(_ pattern: String, _ options: Options = []) {
        try! self.init(pattern: pattern, options: options)
    }

    func replace(_ text: String, with template: String) -> String {
        stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }
}

extension Translator {
    struct Result {
        var text: String
        var attempts: Int
        /// 两次都没通过检查时，剩下的问题（界面上提示“可能不准确”）
        var problems: [String]
    }

    /// 翻译并检查：句子模式的输出不像译文时，带着原因自动重翻一次；两次都不过关就返回问题较少的那次。
    /// - Parameter cached: 同样的请求翻过、结果也通过了检查时，直接用上次的结果（「重新翻译」和评测传 false）。
    /// - Parameter onUpdate: 流式进度（当前文字、第几次）。
    @MainActor
    static func translate(text: String, context: String? = nil, image: ImageAttachment? = nil,
                          scene: TranslationScene? = nil, retrieval: Retrieval = .empty,
                          pair: LanguagePair = Settings.languagePair, target: Language? = nil,
                          memory: Bool = false, passage: Bool = false, plan known: TranslationPlan? = nil,
                          cached: Bool = true, onUpdate: ((String, Int) -> Void)? = nil) async throws -> Result {
        var plan = known ?? TranslationPlan(text, pair: pair, target: target)
        // 整篇文档里的短标题也按句子翻，不出词典条目
        if passage { plan.mode = .passage }
        let checked = image == nil && plan.mode == .passage
        // 「帮你记住」只给要学的外语单词：查自己母语（语言对的第一种）的词不需要
        let memory = memory && image == nil && plan.mode == .term && plan.source != plan.pair.primary
        let key = image == nil ? cacheKey(text: text, context: context, scene: scene, retrieval: retrieval,
                                          plan: plan, memory: memory) : nil
        if cached, let key, let hit = TranslationCache.shared.result(for: key) { return hit }
        var correction: String?
        var best: Result?
        let cleaner = TranslationCheck.Cleaner(source: text)
        for attempt in 1...2 {
            var raw = ""
            var throttle = StreamThrottle()
            for try await chunk in stream(text: text, context: context, image: image, scene: scene,
                                          retrieval: retrieval, plan: plan, correction: correction, memory: memory) {
                raw += chunk
                if let onUpdate, throttle.ready() { onUpdate(cleaner.clean(raw), attempt) }
            }
            try Task.checkCancellation()
            let output = cleaner.clean(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            let problems = checked ? TranslationCheck.problems(source: text, output: output, plan: plan) : []
            let result = Result(text: output, attempts: attempt, problems: problems)
            if problems.isEmpty {
                if let key { TranslationCache.shared.store(result, for: key) }
                return result
            }
            if best == nil || problems.count < best!.problems.count { best = result }
            correction = problems.joined(separator: "；")
        }
        best!.attempts = 2
        return best!
    }
}
