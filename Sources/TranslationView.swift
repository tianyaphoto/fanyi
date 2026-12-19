import SwiftUI
import AVFoundation

@MainActor
@Observable
final class TranslationModel {
    var source = ""
    /// 选中词所在的原句、来源 App / 文档
    var context: String?
    var origin: String?
    var result = ""
    var localDefinition: String?
    var isLoading = false
    var errorMessage: String?
    var needsAPIKey = false
    var pinned = false
    var isFavorited = false
    /// 这是第几次查这个词（0 表示未记录历史）。
    var lookupCount = 0
    /// 这次查词附带了「帮你记住」
    var wantsMemory = false
    /// 第一次查这个词的时间和来源（第 2 次起才有）
    var firstSeen: (date: Date, origin: String?)?

    /// 释义和「帮你记住」分开显示
    var definitionText: String { Translator.splitMemory(result).definition }
    var memoryText: String? { Translator.splitMemory(result).memory }
    /// 看图翻译：截图本身发给了模型，source 是本地 OCR 的文字（可能为空）。
    var fromImage = false
    /// 来源信息（App、窗口标题、网址），用于选场景和「以后这里都用这个场景」
    var sourceInfo: SourceInfo?
    /// 本次使用的翻译场景
    var scene: TranslationScene = TranslationScene.defaults[0]
    /// 本次参考的术语和资料片段
    var retrieval: Retrieval = .empty
    /// 浮窗上临时指定的目标语言；nil 表示按设置里的语言对自动决定。换一段新文字时清空。
    var targetOverride: Language?
    /// 本次实际译成的语言（看图翻译又没识别出文字时为 nil）
    var targetLanguage: Language?
    /// 第几次翻译（第一次的输出不像译文时会自动重翻）
    var attempt = 1
    /// 两次都没通过检查时的问题说明
    var qualityWarning: String?

    /// 这次用的是系统翻译（只有译文，没有语境释义等）
    var usedSystemTranslation = false

    /// 系统翻译缺语言包：出错提示里给「下载语言包」按钮
    var missingLanguagePack: LanguagePackMissing?

    /// 下载语言包，下完自动重翻。
    func downloadLanguagePack() {
        guard let missingLanguagePack else { return }
        Windows.showLanguagePackDownload(missingLanguagePack) { [weak self] in self?.retry() }
    }

    /// 输入翻译模式：浮窗顶部显示输入框。
    var inputMode = false
    var inputText = ""
    var focusRequest = 0

    /// 最近一次请求，出错后重试用
    private var lastCapture: Capture?
    var canRetry: Bool { errorMessage != nil && lastCapture != nil }

    /// 正在朗读原文
    var isSpeaking = false

    /// 翻译后的追问（见 Chat.swift）：每翻译一段新文字就清空
    var chat: [ChatTurn] = []
    var chatInput = ""
    var chatLoading = false
    @ObservationIgnored var chatTask: Task<Void, Never>?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let speaker = AVSpeechSynthesizer()
    @ObservationIgnored private let speechDelegate = SpeechDelegate()
    @ObservationIgnored private var speakingID: ObjectIdentifier?

    init() {
        speechDelegate.onEnd = { [weak self] id in
            Task { @MainActor in
                // 只处理当前这一段：上一段被打断时的回调可能晚于新一段开始
                guard let self, self.speakingID == id else { return }
                self.speakingID = nil
                self.isSpeaking = false
            }
        }
        speaker.delegate = speechDelegate
    }

    func retry() {
        if let lastCapture { translate(lastCapture, isRetry: true, sceneID: scene.id) }
    }

    /// 换一个目标语言重新翻译（不算新的查询）。nil 表示恢复自动。
    func changeTarget(_ language: Language?) {
        guard let lastCapture, language != targetOverride || errorMessage != nil else { return }
        targetOverride = language
        translate(lastCapture, isRetry: true, sceneID: scene.id)
    }

    /// 换一个场景重新翻译（不算新的查询）。
    func changeScene(_ id: String) {
        guard let lastCapture, id != scene.id || errorMessage != nil else { return }
        translate(lastCapture, isRetry: true, sceneID: id)
    }

    /// 「以后这里都用这个场景」可以记住的关键词（网站域名或 App）。
    var rememberKeyword: String? { sourceInfo.flatMap(SceneStore.rememberKeyword(for:)) }

    func rememberScene() {
        if let sourceInfo { SceneStore.shared.remember(sourceInfo, as: scene.id) }
    }

    /// - Parameter sceneID: 指定场景；为 nil 时按来源自动选择。
    /// - Parameter target: 新查询一开始就指定的目标语言（fanyi:// 链接、服务菜单用）；nil 表示按语言对自动决定。
    func translate(_ capture: Capture, isRetry: Bool = false, sceneID: String? = nil, target: Language? = nil) {
        let text = capture.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || capture.image != nil else { return }
        cancel()
        clearChat()
        if !isRetry { targetOverride = target }
        lastCapture = capture
        fromImage = capture.image != nil
        source = text
        context = capture.context
        origin = capture.origin
        sourceInfo = capture.source
        scene = sceneID.map { SceneStore.shared.scene(id: $0) } ?? SceneStore.shared.detect(for: capture.source)
        let system = !Settings.provider.isLLM
        usedSystemTranslation = system
        retrieval = text.isEmpty || system ? .empty : KnowledgeStore.shared.retrieve(text: text, context: capture.context, sceneID: scene.id)
        targetLanguage = text.isEmpty && targetOverride == nil
            ? nil : TranslationPlan(text, target: targetOverride).target
        attempt = 1
        qualityWarning = nil
        result = ""
        errorMessage = nil
        needsAPIKey = false
        missingLanguagePack = nil
        // 看图翻译而本地又没识别出文字时，没有可以查词典、记历史的原文
        isFavorited = !text.isEmpty && VocabularyStore.shared.contains(text)
        localDefinition = text.isEmpty ? nil : LocalDictionary.lookup(text)
        // 重试不算一次新的查询
        if !isRetry {
            lookupCount = text.isEmpty ? 0 : HistoryStore.shared.record(text, context: context, origin: origin)
            firstSeen = lookupCount >= 2 ? HistoryStore.shared.firstSeen(text) : nil
            wantsMemory = !text.isEmpty && !system && Settings.wantsMemoryAid(lookupCount: lookupCount)
            ReviewReminder.nudgeIfNeeded()
        }

        isLoading = true
        if system {
            task = Task {
                do {
                    guard !text.isEmpty else { throw TranslateError(message: "截图中没有识别到文字。") }
                    let output = try await SystemTranslator.translate(text, plan: TranslationPlan(text, target: targetOverride))
                    if Task.isCancelled { return }
                    result = output
                    HistoryStore.shared.updateTranslation(text, translation: localDefinition.map { output + "\n" + $0 } ?? output)
                    if isFavorited { saveToVocabulary() }
                } catch {
                    if Task.isCancelled || error is CancellationError { return }
                    missingLanguagePack = error as? LanguagePackMissing
                    errorMessage = error.localizedDescription
                    DiagnosticsLog.shared.add("系统翻译失败：\(error.localizedDescription)", .error, category: .translate)
                    needsAPIKey = (error as? TranslateError)?.needsSetup ?? false
                    if let local = localDefinition { HistoryStore.shared.updateTranslation(text, translation: local) }
                }
                UsageStats.shared.note(errorMessage == nil ? .translated : .translateFailed)
                isLoading = false
            }
            return
        }
        task = Task {
            do {
                let outcome = try await Translator.translate(
                    text: text, context: context, image: capture.image, scene: scene, retrieval: retrieval,
                    target: targetOverride, memory: wantsMemory
                ) { [weak self] partial, attempt in
                    guard let self, !Task.isCancelled else { return }
                    // 第二次开始时清空第一次的输出，并说明为什么重翻
                    if attempt > self.attempt { self.attempt = attempt }
                    self.result = partial
                }
                if Task.isCancelled { return }
                result = outcome.text
                qualityWarning = outcome.problems.isEmpty ? nil : outcome.problems.joined(separator: "；")
                HistoryStore.shared.updateTranslation(text, translation: result)
                if isFavorited { saveToVocabulary() }
            } catch {
                if Task.isCancelled { return }
                errorMessage = error.localizedDescription
                DiagnosticsLog.shared.add("翻译失败（\(Settings.provider.title)）：\(error.localizedDescription)", .error, category: .translate)
                needsAPIKey = (error as? TranslateError)?.needsSetup ?? false
                // AI 失败时，至少把系统词典的释义存进历史
                if let local = localDefinition { HistoryStore.shared.updateTranslation(text, translation: local) }
            }
            UsageStats.shared.note(errorMessage == nil ? .translated : .translateFailed)
            isLoading = false
        }
    }

    func startInput() {
        cancel()
        inputMode = true
        inputText = ""
        reset()
        focusRequest += 1
    }

    func submitInput() {
        translate(Capture(text: inputText))
    }

    func showMessage(_ message: String) {
        cancel()
        inputMode = false
        reset()
        errorMessage = message
    }

    private func reset() {
        clearChat()
        source = ""
        lastCapture = nil
        fromImage = false
        context = nil
        origin = nil
        sourceInfo = nil
        retrieval = .empty
        targetLanguage = nil
        targetOverride = nil
        attempt = 1
        qualityWarning = nil
        result = ""
        localDefinition = nil
        errorMessage = nil
        needsAPIKey = false
        isFavorited = false
        lookupCount = 0
        wantsMemory = false
        firstSeen = nil
        usedSystemTranslation = false
        missingLanguagePack = nil
    }

    func cancel() {
        task?.cancel()
        task = nil
        isLoading = false
        stopChat()
        stopSpeaking()
    }

    private func stopSpeaking() {
        speakingID = nil
        isSpeaking = false
        speaker.stopSpeaking(at: .immediate)
    }

    func toggleFavorite() {
        guard !source.isEmpty else { return }
        if isFavorited {
            VocabularyStore.shared.remove(text: source)
        } else {
            saveToVocabulary()
        }
        isFavorited.toggle()
    }

    private func saveToVocabulary() {
        // 系统翻译只有一个词的译法，连同系统词典的释义一起存
        let systemEntry = usedSystemTranslation && !result.isEmpty ? localDefinition.map { result + "\n\n" + $0 } : nil
        VocabularyStore.shared.save(text: source,
                                    translation: systemEntry ?? (result.isEmpty ? (localDefinition ?? "") : result),
                                    context: context, origin: origin)
    }

    func speak() {
        guard !source.isEmpty else { return }
        // 朗读中再点一次就是停止
        let wasSpeaking = isSpeaking
        stopSpeaking()
        if wasSpeaking { return }
        let utterance = AVSpeechUtterance(string: source)
        let language = LanguageDetector.detect(source, pair: Settings.languagePair) ?? .english
        utterance.voice = AVSpeechSynthesisVoice(language: language.speechCode)
            ?? AVSpeechSynthesisVoice(language: "en-US")
        speakingID = ObjectIdentifier(utterance)
        isSpeaking = true
        speaker.speak(utterance)
    }

    func copyResult() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result.isEmpty ? (localDefinition ?? "") : result, forType: .string)
    }

    /// 复制原文。截图翻译时是本地 OCR 识别出的文字。
    func copySource() {
        guard !source.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(source, forType: .string)
    }
}

/// 朗读结束或被打断时通知模型。
private final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    var onEnd: (@Sendable (ObjectIdentifier) -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onEnd?(ObjectIdentifier(utterance))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onEnd?(ObjectIdentifier(utterance))
    }
}


extension TranslationModel {
    /// 整段、多段的长文本：浮窗开大一些，原文收进正文区。
    static func isLong(_ text: String) -> Bool { text.count > 200 || text.contains("\n") }

    var isLong: Bool { Self.isLong(source) }
}

/// 按行拆开，空行保留为段落间距。长译文拆成多个 Text，避免一整块大文本在流式刷新时重绘出错。
private func lines(_ text: String) -> [String] {
    text.components(separatedBy: "\n")
}

private func paragraphs(_ text: String) -> [String] {
    text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

struct TranslationView: View {
    @Bindable var model: TranslationModel
    var onClose: () -> Void
    /// 浮窗里开始有对话了（小浮窗要加高才放得下）
    var onChatStart: () -> Void = {}

    @FocusState private var inputFocused: Bool
    @State private var showFullLocal = false
    @State private var showFullSource = false
    @State private var showReferences = false
    @State private var bilingual = false
    @State private var copied = false
    @State private var copiedSource = false
    @State private var copyTick = 0
    @State private var favoriteBounce = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if showMetaBar {
                metaBar
            }
            if model.lookupCount >= 2 {
                repeatHint
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.gapM) {
                        if model.isLong && !canShowBilingual {
                            sourceSection
                        }
                        if let local = model.localDefinition {
                            localSection(local)
                        }
                        aiSection
                        if let memory = model.memoryText, !memory.isEmpty {
                            memorySection(memory)
                        }
                        if let error = model.errorMessage {
                            messageSection(error)
                        }
                        if model.inputMode && model.source.isEmpty && model.errorMessage == nil {
                            Text("输入单词或句子后按 ↩ 翻译，⌥↩ 换行。")
                                .font(Theme.body)
                                .foregroundStyle(.secondary)
                        }
                        ChatTranscript(model: model)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(ChatScrollDriver(model: model, proxy: proxy, onChatStart: onChatStart))
            }
            if model.canChat {
                Divider()
                ChatInputBar(model: model, onClose: onClose)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial)
        .modifier(SystemTranslationHost())
        .onChange(of: model.source) {
            showFullLocal = false
            showFullSource = false
            showReferences = false
            copied = false
            copiedSource = false
        }
        .task(id: copyTick) {
            // 复制成功的对勾停留一会儿再换回
            guard copyTick > 0 else { return }
            try? await Task.sleep(for: .milliseconds(1200))
            if !Task.isCancelled {
                copied = false
                copiedSource = false
            }
        }
        .task(id: model.focusRequest) {
            guard model.inputMode else { return }
            try? await Task.sleep(for: .milliseconds(60))
            inputFocused = true
        }
    }

    // MARK: 顶部

    /// 查的是单词或短语时，把它当标题显示；整句、整段则缩成一行小字，全文放进正文区。
    private var isTerm: Bool {
        !model.source.isEmpty && model.source.count <= 40 && !model.source.contains("\n")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Theme.gapS) {
            if model.inputMode {
                TextField("输入要翻译的内容", text: $model.inputText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Theme.reading)
                    .lineLimit(1...5)
                    .focused($inputFocused)
                    .onSubmit { model.submitInput() }
                    .onExitCommand { onClose() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)
            } else {
                VStack(alignment: .leading, spacing: Theme.gapXS) {
                    if isTerm {
                        Text(model.source)
                            .font(Theme.heading)
                            .lineLimit(2)
                    } else if model.isLong {
                        // 长文本：标题只放第一行和字数，全文在下面的「原文」里
                        Text(paragraphs(model.source).first ?? model.source)
                            .font(Theme.body)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.top, 3)
                        Text("共 \(model.source.count) 字 · \(paragraphs(model.source).count) 段")
                            .font(Theme.caption)
                            .foregroundStyle(.tertiary)
                            .monospacedDigit()
                    } else {
                        Text(model.source.isEmpty ? (model.fromImage ? "截图（看图翻译）" : "翻译神器") : model.source)
                            .font(Theme.body)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .padding(.top, 3)
                    }
                    if let context = model.context {
                        Text(highlighted(context, term: model.source))
                            .font(Theme.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .help(context)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 0) {
                if !model.source.isEmpty {
                    IconButton(symbol: "speaker.wave.2", help: model.isSpeaking ? "停止朗读" : "朗读原文",
                               tint: model.isSpeaking ? Theme.accent : nil,
                               isActive: model.isSpeaking) { model.speak() }
                    IconButton(symbol: copiedSource ? "checkmark" : "doc.plaintext",
                               help: copiedSource ? "已复制" : (model.fromImage ? "复制原文（截图里识别出的文字）" : "复制原文"),
                               tint: copiedSource ? Theme.success : nil) {
                        model.copySource()
                        copiedSource = true
                        copied = false
                        copyTick += 1
                    }
                }
                if !model.source.isEmpty || model.fromImage {
                    IconButton(symbol: copied ? "checkmark" : "doc.on.doc", help: copied ? "已复制" : "复制译文",
                               tint: copied ? Theme.success : nil) {
                        model.copyResult()
                        copied = true
                        copiedSource = false
                        copyTick += 1
                    }
                        .disabled(model.result.isEmpty && model.localDefinition == nil)
                }
                if !model.source.isEmpty {
                    IconButton(symbol: model.isFavorited ? "star.fill" : "star",
                               help: model.isFavorited ? "从生词本移除" : "收藏到生词本",
                               tint: model.isFavorited ? Theme.favorite : nil,
                               bounce: favoriteBounce) { toggleFavorite() }
                }
                IconButton(symbol: model.pinned ? "pin.fill" : "pin", help: model.pinned ? "取消固定" : "固定浮窗",
                           tint: model.pinned ? Theme.accent : nil) { model.pinned.toggle() }
                IconButton(symbol: "xmark", help: "关闭（Esc）") { onClose() }
            }
            .fixedSize()
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
    }

    private var repeatHint: some View {
        HStack(spacing: 6) {
            Text("这是你第 \(model.lookupCount) 次查询")
                .monospacedDigit()
            Spacer()
            if !model.isFavorited {
                Button("加入生词本") { toggleFavorite() }
                    .buttonStyle(.link)
            } else {
                Text("已在生词本中").foregroundStyle(.secondary)
            }
        }
        .font(Theme.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background(Theme.repeated.opacity(model.lookupCount >= 3 ? 0.18 : 0.10))
    }

    /// 收藏时让星标弹一下；取消收藏不弹。
    private func toggleFavorite() {
        if !model.isFavorited { favoriteBounce += 1 }
        model.toggleFavorite()
    }

    // MARK: 场景、参考资料、来源

    private var showMetaBar: Bool {
        !model.source.isEmpty || model.fromImage
    }

    private var metaBar: some View {
        HStack(spacing: Theme.gapS) {
            sceneMenu
            languageMenu
            if !model.retrieval.isEmpty {
                Button { showReferences.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "books.vertical")
                        Text("参考 \(model.retrieval.glossary.count + model.retrieval.passages.count)")
                    }
                }
                .buttonStyle(ChipStyle())
                .help("这次翻译参考了术语表和资料库")
                .popover(isPresented: $showReferences, arrowEdge: .bottom) { referenceList }
            }
            if bilingualAvailable {
                Button { withAnimation(reduceMotion ? nil : Theme.quick) { bilingual.toggle() } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "text.alignleft")
                        Text("对照")
                    }
                }
                .buttonStyle(ChipStyle(active: bilingual))
                .help("原文和译文逐段对照")
            }
            Spacer(minLength: 0)
            if let origin = model.origin {
                Text(displayOrigin(origin))
                    .font(Theme.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(displayOrigin(origin))
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private var sceneMenu: some View {
        Menu {
            Section("翻译场景") {
                ForEach(SceneStore.shared.scenes) { scene in
                    Button {
                        model.changeScene(scene.id)
                    } label: {
                        if scene.id == model.scene.id {
                            Label(scene.name, systemImage: "checkmark")
                        } else {
                            Text(scene.name)
                        }
                    }
                }
            }
            if let keyword = model.rememberKeyword {
                Divider()
                Button("以后「\(keyword)」都用「\(model.scene.name)」") { model.rememberScene() }
            }
            Divider()
            Button("管理场景和资料库…") {
                Windows.showLibrary()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "theatermasks")
                Text(model.scene.name)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .buttonStyle(ChipStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .help("翻译场景：不同场景用不同的翻译要求，换一个会重新翻译")
    }

    private var languageMenu: some View {
        Menu {
            Section("译成") {
                Button {
                    model.changeTarget(nil)
                } label: {
                    let auto = "自动（\(Settings.languagePair.label)）"
                    if model.targetOverride == nil { Label(auto, systemImage: "checkmark") } else { Text(auto) }
                }
                ForEach(Language.all) { language in
                    Button {
                        model.changeTarget(language)
                    } label: {
                        if model.targetOverride == language {
                            Label(language.name, systemImage: "checkmark")
                        } else {
                            Text(language.name)
                        }
                    }
                }
            }
            Divider()
            Button("设置默认语言…") { Windows.showSettings(tab: .translate) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe")
                Text("→ " + (model.targetLanguage?.name ?? "自动"))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .buttonStyle(ChipStyle(active: model.targetOverride != nil))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("译成哪种语言：默认按设置里的语言对自动决定，换一个会重新翻译")
    }

    private var referenceList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gapM) {
                if !model.retrieval.glossary.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.gapXS) {
                        SectionLabel("术语表")
                        ForEach(model.retrieval.glossary, id: \.self) { entry in
                            Text("\(entry.source) = \(entry.target)")
                                .font(Theme.body)
                                .textSelection(.enabled)
                        }
                    }
                }
                ForEach(model.retrieval.passages) { passage in
                    VStack(alignment: .leading, spacing: Theme.gapXS) {
                        SectionLabel(passage.docName)
                        Text(passage.text)
                            .font(Theme.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(8)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(Theme.gapM)
            .frame(width: 360, alignment: .leading)
        }
        .frame(maxHeight: 320)
    }

    // MARK: 内容

    /// 长文本的原文：默认收起成三行，展开后可选中。
    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionLabel("原文")
                Spacer()
                Button(showFullSource ? "收起" : "展开") {
                    withAnimation(reduceMotion ? nil : Theme.expand) { showFullSource.toggle() }
                }
                .buttonStyle(.link)
                .font(Theme.caption)
            }
            if showFullSource {
                LineStack(text: model.source, font: Theme.body, color: .secondary)
            } else {
                Text(paragraphs(model.source).joined(separator: " "))
                    .font(Theme.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .surface()
    }

    private func localSection(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("系统词典")
            Text(text)
                .font(Theme.body)
                .lineSpacing(3)
                .lineLimit(showFullLocal ? nil : 6)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if text.split(separator: "\n").count > 6 || text.count > 300 {
                Button(showFullLocal ? "收起" : "展开全部") {
                    withAnimation(reduceMotion ? nil : Theme.expand) { showFullLocal.toggle() }
                }
                    .buttonStyle(.link)
                    .font(Theme.caption)
            }
        }
        .surface()
    }

    /// 原文、译文段数一致时才能逐段对照（翻译完成后）。
    private var bilingualAvailable: Bool {
        guard model.isLong, !model.isLoading, !model.result.isEmpty else { return false }
        let count = paragraphs(model.source).count
        return count > 1 && count == paragraphs(model.result).count
    }

    private var canShowBilingual: Bool { bilingual && bilingualAvailable }

    @ViewBuilder
    private var aiSection: some View {
        if !model.result.isEmpty || model.isLoading {
            VStack(alignment: .leading, spacing: 6) {
                if model.localDefinition != nil {
                    SectionLabel(model.usedSystemTranslation ? "系统翻译" : "AI 释义")
                }
                if model.attempt > 1 && model.isLoading {
                    Label("第一次的输出不像译文，正在重新翻译…", systemImage: "arrow.triangle.2.circlepath")
                        .font(Theme.caption)
                        .foregroundStyle(.secondary)
                }
                if let warning = model.qualityWarning, !model.isLoading {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.repeated)
                        Text("这段译文可能不准确：\(warning)。可以点「重试」，或在设置里换一个更强的模型。")
                            .fixedSize(horizontal: false, vertical: true)
                        Button("重试") { model.retry() }
                            .buttonStyle(.link)
                    }
                    .font(Theme.caption)
                }
                if model.usedSystemTranslation, !model.result.isEmpty, !model.isLoading {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("系统翻译，在本机完成。想要语境释义、帮你记住和一键改写，可以配置大模型服务。")
                            .fixedSize(horizontal: false, vertical: true)
                        Button("去设置") { Windows.showSettings(tab: .service) }
                            .buttonStyle(.link)
                    }
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
                }
                if canShowBilingual {
                    bilingualList
                } else if !model.result.isEmpty {
                    // 单词释义条目多，用正文字号；整句译文用大一号方便阅读
                    LineStack(text: model.definitionText, font: isTerm ? Theme.body : Theme.reading, color: .primary)
                    if model.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .padding(.top, 2)
                    }
                } else {
                    SkeletonLines()
                        .padding(.top, 2)
                }
            }
        }
    }

    /// 「帮你记住」：拆词、近义词区别、反义词、搭配、易混词，再加上第一次在哪遇到这个词。
    private func memorySection(_ memory: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SectionLabel("帮你记住")
                if model.lookupCount >= 3 {
                    Text("第 \(model.lookupCount) 次查了，多看两眼")
                        .font(Theme.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            LineStack(text: memory, font: Theme.body, color: .primary)
            if let seen = model.firstSeen {
                let place = seen.origin.map { "，在\($0)" } ?? ""
                Text("第一次遇到：\(seen.date.formatted(date: .abbreviated, time: .omitted))\(place)")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.repeated.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private var bilingualList: some View {
        LazyVStack(alignment: .leading, spacing: Theme.gapM) {
            ForEach(Array(zip(paragraphs(model.source), paragraphs(model.result)).enumerated()), id: \.offset) { _, pair in
                VStack(alignment: .leading, spacing: Theme.gapXS) {
                    Text(pair.0)
                        .font(Theme.body)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(pair.1)
                        .font(Theme.reading)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// 出错（可以重试）或普通提示（例如没有读取到选中的文字）。
    private func messageSection(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.gapS) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if model.canRetry {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.danger)
                        .accessibilityLabel("出错")
                }
                Text(message)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(Theme.body)
            if model.canRetry {
                HStack(spacing: Theme.gapS) {
                    if model.missingLanguagePack != nil {
                        Button("下载语言包") { model.downloadLanguagePack() }
                            .keyboardShortcut(.defaultAction)
                        Button("换成大模型服务…") {
                            onClose()
                            Windows.showSettings(tab: .service)
                        }
                    }
                    Button("重试") { model.retry() }
                    if model.needsAPIKey {
                        Button("打开设置") {
                            onClose()
                            Windows.showSettings(tab: .service)
                        }
                    }
                }
                .controlSize(.small)
            }
        }
    }
}

/// 多行文字逐行渲染（空行变成段落间距），每行可选中。
struct LineStack: View {
    let text: String
    let font: Font
    let color: Color

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(Array(lines(text).enumerated()), id: \.offset) { _, line in
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    Color.clear.frame(height: 6)
                } else {
                    Text(line)
                        .font(font)
                        .foregroundStyle(color)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// 浮窗里的小标签按钮：场景、参考、对照。
struct ChipStyle: ButtonStyle {
    var active = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.caption)
            .foregroundStyle(active ? Theme.accent : Color.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(active ? Theme.accent.opacity(0.15) : (hovering ? Theme.hover : Theme.surface)))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { hovering = $0 }
            .contentShape(Capsule())
    }
}
