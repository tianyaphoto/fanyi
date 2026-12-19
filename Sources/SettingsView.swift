import SwiftUI
import ServiceManagement

/// 设置窗口的分页（窗口顶部的图标标签，见 App.swift 的 Windows.showSettings）。
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, service, polish, translate, learning, shortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "通用"
        case .service: return "翻译服务"
        case .polish: return "改写"
        case .translate: return "翻译"
        case .learning: return "单词"
        case .shortcuts: return "快捷键"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .service: return "cloud"
        case .polish: return "wand.and.stars"
        case .translate: return "character.bubble"
        case .learning: return "book"
        case .shortcuts: return "keyboard"
        }
    }

    /// 每页的窗口高度：内容放得下就不滚动，切页时窗口跟着伸缩。
    var height: CGFloat {
        switch self {
        case .general: return 760
        case .service: return 520
        case .polish: return 900
        case .translate: return 900
        case .learning: return 560
        case .shortcuts: return 420
        }
    }
}

struct SettingsView: View {
    let tab: SettingsTab

    @AppStorage(Settings.providerKey) private var provider = Provider.claude
    @AppStorage(Settings.selectionIconKey) private var selectionIcon = true
    @AppStorage(Settings.copyFallbackKey) private var copyFallback = true
    @AppStorage(Settings.enhancedAccessibilityKey) private var enhancedAccessibility = true
    @AppStorage(Settings.historyEnabledKey) private var historyEnabled = true
    @AppStorage(UsageStats.enabledKey) private var usageStats = true
    @AppStorage(Settings.memoryAidKey) private var memoryAid = Settings.MemoryAid.off
    @AppStorage(Settings.screenshotVisionKey) private var screenshotVision = false
    @AppStorage(Settings.chatEnabledKey) private var chatEnabled = false
    @AppStorage(ClipboardHistory.enabledKey) private var clipboardHistory = true
    @AppStorage(Settings.modelKey(for: .deepseek)) private var deepSeekModel = Settings.deepSeekModels[0]
    @AppStorage(Settings.bedrockGatewayAuthKey) private var gatewayAuth = Settings.GatewayAuth.apiKey
    @AppStorage(PolishRules.spellingKey) private var spelling = PolishRules.Spelling.british
    @AppStorage(PolishPanelController.enabledKey) private var polishShowChanges = false
    @AppStorage(ReviewReminder.enabledKey) private var reviewReminder = true
    @AppStorage(PolishRules.translateInstructionsKey) private var translateInstructions = ""
    @AppStorage(PolishRules.polishInstructionsKey) private var polishInstructions = ""
    @AppStorage(PolishAutoTone.enabledKey) private var autoTone = true
    @AppStorage(PolishAutoTone.casualKey) private var casualApps = PolishAutoTone.defaultCasual
    @AppStorage(PolishAutoTone.formalKey) private var formalApps = PolishAutoTone.defaultFormal
    @AppStorage(PolishAutoTone.technicalKey) private var technicalApps = PolishAutoTone.defaultTechnical
    @AppStorage(PolishContextBuilder.useSceneKey) private var polishUseScene = true
    @AppStorage(PolishContextBuilder.useKnowledgeKey) private var polishUseKnowledge = true
    @AppStorage(PolishLearning.enabledKey) private var polishLearn = true
    @AppStorage(MeetingCaptions.languageKey) private var meetingLanguage = MeetingLanguage.enUS
    @AppStorage(MeetingCaptions.includeMicKey) private var meetingMic = false
    @AppStorage(Settings.primaryLanguageKey) private var primaryLanguage = Language.chinese.code
    @AppStorage(Settings.secondaryLanguageKey) private var secondaryLanguage = Language.english.code
    @AppStorage(Settings.readLanguagesKey) private var readLanguages = ""
    @State private var testing = false
    @State private var cliInstalled = CommandLineTool.installedURL
    @State private var cliMessage: String?
    @State private var testResult: (ok: Bool, message: String)?

    @State private var apiKey = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var accessibilityGranted = AXIsProcessTrusted()
    @State private var screenGranted = CGPreflightScreenCaptureAccess()

    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            switch tab {
            case .general: generalPage
            case .service: servicePage
            case .polish: polishPage
            case .translate: translatePage
            case .learning: learningPage
            case .shortcuts: shortcutsPage
            }
        }
        .formStyle(.grouped)
        // 小屏（13 寸笔记本）放不下最高的那页时按屏幕封顶，表单自己会滚动
        .frame(width: 560, height: min(tab.height, (NSScreen.main?.visibleFrame.height ?? 900) - 110))
        .onAppear { apiKey = APIKeyStore.apiKey(for: provider) ?? "" }
        .onReceive(timer) { _ in
            guard tab == .general else { return }
            accessibilityGranted = AXIsProcessTrusted()
            screenGranted = CGPreflightScreenCaptureAccess()
        }
    }

    // MARK: 翻译服务

    @ViewBuilder
    private var servicePage: some View {
        Section("翻译服务") {
            Picker("服务", selection: $provider) {
                ForEach(Provider.available) { Text($0.title).tag($0) }
            }
            .onChange(of: provider) { _, value in apiKey = APIKeyStore.apiKey(for: value) ?? "" }

            Group {
                switch provider {
                case .apple:
                    note("用 macOS 自带的翻译，在本机完成，不用 API Key，也不把文字发到网上。只会翻译：没有语境释义、「帮你记住」、翻译场景、术语表、看图翻译和一键改写，这些要换成下面任一个大模型服务。第一次翻某种语言时要下载语言包：翻译浮窗会给「下载语言包」按钮，点一下、在系统的确认框里点「下载」即可（也可以在 系统设置 → 通用 → 语言与地区 → 翻译语言 里下载）。")
                case .claude:
                    keyField(prompt: "sk-ant-…")
                    urlField()
                    modelField()
                    note("模型名在 Anthropic 的模型列表里查，需要自己填写。")
                case .bedrock:
                    keyField(prompt: "Amazon Bedrock API Key")
                    StoredField("区域", key: Settings.bedrockRegionKey, prompt: Settings.defaultBedrockRegion)
                    modelField()
                    note("通过 Amazon Bedrock 使用 Claude，模型名带 anthropic. 前缀。在 AWS 控制台的 Amazon Bedrock → API keys 中生成 Key，并确认账号已开通所选模型。短期 Key 最长 12 小时有效，过期后要重新填写。")
                case .bedrockGateway:
                    keyField(prompt: "网关的 API Key")
                    Picker("认证方式", selection: $gatewayAuth) {
                        ForEach(Settings.GatewayAuth.allCases) { Text($0.title).tag($0) }
                    }
                    urlField(prompt: "https://你的网关地址")
                    modelField()
                    headersField()
                    note("通过企业网关或代理调用 Bedrock 上的 Claude：请求发到「API 地址/model/模型ID/invoke」（地址里已经带 /invoke 时原样使用）。不做 AWS 签名，也不读取本机的 AWS 凭据。模型 ID 例如 us.anthropic.claude-sonnet-4-5-20250929-v1:0。")
                case .openai:
                    keyField(prompt: "sk-…")
                    urlField()
                    modelField()
                    note("使用 Chat Completions 接口。")
                case .deepseek:
                    keyField(prompt: "sk-…")
                    urlField()
                    Picker("模型", selection: $deepSeekModel) {
                        Text("deepseek-flash（快，默认）").tag("deepseek-flash")
                        Text("deepseek-v4-pro（更强，较慢）").tag("deepseek-v4-pro")
                    }
                    note("在 platform.deepseek.com 获取 API Key。DeepSeek 不能看图，截图翻译会先在本机识别文字。")
                case .qwen:
                    keyField(prompt: "sk-…")
                    urlField()
                    modelField()
                    note("阿里云百炼的 OpenAI 兼容接口。截图翻译会先在本机识别文字，再发给模型。")
                case .custom:
                    keyField(prompt: "不需要时留空")
                    urlField(prompt: "https://…/v1")
                    modelField()
                    headersField()
                    note("任何兼容 OpenAI Chat Completions 的服务，例如 Kimi、智谱、硅基流动、OpenRouter，或本机的 Ollama（地址填 http://localhost:11434/v1，API Key 留空）。")
                case .claudeCLI:
                    modelField()
                    StoredField("claude 路径", key: Settings.cliPathKey, prompt: "留空自动查找")
                    note("调用本机的 Claude Code（claude -p），使用你已登录的 Claude 账号，不需要 API Key。每次翻译要启动一次命令，比直接调 API 慢 1-2 秒。")
                }
            }
            .id(provider)
        }

        Section {
            HStack {
                Button(testing ? "测试中…" : "测试连接") {
                    testing = true
                    testResult = nil
                    Task {
                        testResult = await PolishService.testConnection()
                        testing = false
                    }
                }
                .disabled(testing)
                Button("诊断日志…") { Windows.showDiagnostics() }
                Spacer()
            }
            if let testResult {
                Text(testResult.message)
                    .font(Theme.caption)
                    .foregroundStyle(testResult.ok ? Color.secondary : Theme.danger)
                    .textSelection(.enabled)
            }
        } footer: {
            note("翻译和一键改写都用这里选的服务。测试会发一句短话，看能不能连上、Key 和模型对不对。")
        }

        Section {
            note("所有服务的 API Key 都以明文保存在本机 ~/Library/Application Support/Fanyi/ 下（文件权限仅本人可读写），翻译和一键改写共用，不写入安装包或源码。")
        }
    }

    // MARK: 改写

    @ViewBuilder
    private var polishPage: some View {
        Section {
            Picker("英文拼写", selection: $spelling) {
                ForEach(PolishRules.Spelling.allCases) { Text($0.title).tag($0) }
            }
            Toggle("改写后弹出浮窗，显示改了哪里（可撤回、换语气）", isOn: $polishShowChanges)
                .accessibilityIdentifier("polishShowChanges")
            instructionsEditor("中文译成英文时的额外要求", text: $translateInstructions,
                               placeholder: "例如：保留产品名 GrabPay 不翻译；称呼同事用名字")
            instructionsEditor("英文纠错润色时的额外要求", text: $polishInstructions,
                               placeholder: "例如：语气友好但简短；不要用感叹号")
        } header: {
            Text("一键改写")
        } footer: {
            note("在聊天框或文档里按「改写当前输入框」（默认 \(HotKeyAction.polishField.defaultShortcut.display)）：自动全选、复制，中文和中英混合译成英文，英文纠错并改得自然简洁，然后替换原文，不会按回车发送。也可以先复制文字，再按「改写剪贴板内容」（默认 \(HotKeyAction.polishClipboard.defaultShortcut.display)），改完自动粘贴到当时有焦点的输入框（等待时切换了窗口也会贴到新位置），结果同时留在剪贴板里。使用「翻译服务」里选的服务；链接和代码原样保留；最多 10,000 字，30 秒超时。需要「辅助功能」权限。")
        }

        Section {
            Toggle("按所在的网站或应用套用翻译场景的要求", isOn: $polishUseScene)
            Toggle("用上术语表和资料库", isOn: $polishUseKnowledge)
            Toggle("按应用自动选语气", isOn: $autoTone)
            if autoTone {
                keywordField("更口语", text: $casualApps)
                keywordField("更正式", text: $formalApps)
                keywordField("技术", text: $technicalApps)
                Button("恢复默认的应用列表") {
                    casualApps = PolishAutoTone.defaultCasual
                    formalApps = PolishAutoTone.defaultFormal
                    technicalApps = PolishAutoTone.defaultTechnical
                }
            }
        } header: {
            Text("改写时的语境")
        } footer: {
            note("改写前先看你在哪儿写：Slack、Teams 里默认更口语，邮件里更正式，GitHub、Jira 里按技术写法；术语表里的词用你定的英文写法，资料库里的相关片段帮模型认出专有名词。关键词命中 App 名、Bundle ID、窗口标题或网址就算，用逗号分隔。改写浮窗上会写出这次用了哪种语气和哪些语境。")
        }

        Section {
            PolishActionsEditor()
        } header: {
            Text("改写动作")
        } footer: {
            note("按「改写动作」（默认 \(HotKeyAction.polishAction.defaultShortcut.display)）弹出菜单，按数字或点一下，把当前输入框里的话改成周报、Jira 工单、给 AI 的指令等，然后替换原文。菜单栏「改写动作」里也能点。前 4 个也出现在改写浮窗上，可以把刚改写的原文一键换成别的形式。")
        }

        Section {
            Toggle("从我对改写结果的修改里学习", isOn: $polishLearn)
            if polishLearn {
                PolishLearningEditor()
            }
        } header: {
            Text("用词习惯")
        } footer: {
            note("改写结果放进输入框后，在本机看一眼你发出去之前又改了什么（最多看 5 分钟，不上传）。同一处改动出现两次，这里会提出一条「不写 A，写 B」的建议，采纳后以后改写都照着用；改动不大的版本还会当成示范，让模型学你的写法。")
        }

        Section {
            Picker("会议语言", selection: $meetingLanguage) {
                ForEach(MeetingLanguage.allCases) { Text($0.title).tag($0) }
            }
            Toggle("会议字幕也听我的麦克风", isOn: $meetingMic)
        } header: {
            Text("回复助手和会议字幕")
        } footer: {
            note("回复助手（默认 \(HotKeyAction.reply.defaultShortcut.display)）：在 Slack、Teams 或邮件的回复框里按，先用中文告诉你对方要你做什么，你写中文要点，它起草英文回复并放回输入框，不会替你发送。会议实时字幕（默认 \(HotKeyAction.meeting.defaultShortcut.display)）：只录电脑播放的声音，屏幕下方显示双语字幕，结束后可以生成中文纪要。需要「屏幕录制」和「语音识别」权限，听麦克风还要「麦克风」权限。")
        }
    }

    private func keywordField(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text, axis: .vertical)
            .lineLimit(1...3)
            .font(Theme.caption)
    }

    // MARK: 翻译

    @ViewBuilder
    private var translatePage: some View {
        Section("翻译语言") {
            Picker("主要语言", selection: $primaryLanguage) {
                ForEach(Language.all) { Text($0.name).tag($0.code) }
            }
            HStack {
                Picker("另一种语言", selection: $secondaryLanguage) {
                    ForEach(Language.all) { Text($0.name).tag($0.code) }
                }
                Button {
                    (primaryLanguage, secondaryLanguage) = (secondaryLanguage, primaryLanguage)
                } label: { Image(systemName: "arrow.up.arrow.down") }
                .help("对调两种语言")
            }
            note("主要语言的文字译成另一种语言，另一种语言的文字译成主要语言，其它语言一律译成主要语言。默认是简体中文 ⇄ 英语。翻译浮窗上的「→ 语言」可以临时换成任意一种语言。一键改写不受影响，总是输出英文。")
            if primaryLanguage == secondaryLanguage {
                note("两种语言相同时，所有文字都译成\(Language.find(primaryLanguage)?.name ?? "")。")
            }
            readLanguagesRow
            note("三语模式：勾上的语言也译成主要语言，而且本地会认准是哪种语言（例如印尼语、马来语不再被当成英文，提示词和译文检查都按真实语言来）。写出去不变：一键改写、回复助手仍然输出英文。适合同时读印尼、马来西亚同事的消息和 OJK、BNM 监管文件。")
        }

        Section("划词翻译") {
            Toggle("选中文字后显示翻译小图标", isOn: $selectionIcon)
                .accessibilityIdentifier("selectionIcon")
            Toggle("增强取词：直接读取 Chrome、VS Code 等应用里的文字", isOn: $enhancedAccessibility)
                .accessibilityIdentifier("enhancedAccessibility")
            Text("这类应用默认不提供文字内容。打开后会让它们开启辅助功能支持，这样不经过剪贴板也能取词，还能读到原句。它们可能因此略微变慢；如果窗口管理工具的动画变得异常，请关闭这一项并重启对应的应用。Google 文档的正文画在画布上，读不到，会自动改用拷贝取词（需要打开下面的兼容模式）。")
                .font(Theme.caption)
                .foregroundStyle(.secondary)
            Toggle("兼容模式：读取不到选中文字时执行一次拷贝", isOn: $copyFallback)
                .accessibilityIdentifier("copyFallback")
            Text("优先触发应用的「拷贝」菜单项，没有时模拟 ⌘C，取词后会自动恢复剪贴板。")
                .font(Theme.caption)
                .foregroundStyle(.secondary)
        }

        Section("截图翻译") {
            Toggle("看图翻译：把截图直接发给模型", isOn: $screenshotVision)
                .accessibilityIdentifier("screenshotVision")
            note("对表格、公式、手写体效果更好，但更慢、更费额度，截图本身会上传给所选的翻译服务。关闭时只在本机识别文字，再发送文字。使用自定义服务时，所选模型需要支持图片输入；DeepSeek 和通义千问不看图，仍按本机识别处理。")
        }

        Section("追问") {
            Toggle("翻译后可以继续问 AI", isOn: $chatEnabled)
                .accessibilityIdentifier("chatEnabled")
            note("打开后，翻译浮窗底部多一个提问框：围绕这次翻译的内容接着问（例如这个缩写是什么、怎么用），可以连着问几轮。用上面选的大模型服务，每问一次会把原文、译文和前面的问答一起发过去，另算额度；系统翻译不能追问。对话不保存，翻译下一段文字时清空。聊着的时候点别处浮窗不会关，按 Esc 或点 × 关闭。")
        }

        Section("场景与资料库") {
            HStack {
                Text("按来源自动选翻译场景（文档、技术、学术、邮件与聊天……），并参考你的资料库和术语表。")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("打开…") { Windows.showLibrary() }
            }
        }
    }

    // MARK: 单词

    @ViewBuilder
    private var learningPage: some View {
        Section("帮你记住单词") {
            Picker("附上记忆方法", selection: $memoryAid) {
                ForEach(Settings.MemoryAid.allCases) { Text($0.title).tag($0) }
            }
            note("查外语单词时，在释义下面加一块「帮你记住」：词根拆解、近义词和区别、反义词、常用搭配、易混词，并提示第一次在哪遇到它。只对单词和短语生效；模型要多写一两百字，会稍慢、稍贵。「查到第 3 次时」需要开着查词历史。收藏到生词本时会一起保存。")
        }

        Section("生词复习") {
            Toggle("每天提醒一次有生词该复习了", isOn: $reviewReminder)
                .accessibilityIdentifier("reviewReminder")
            HStack {
                Text("每天从生词本抽 \(VocabularyStore.dailyLimit) 个到期的词：先看原句回想，再翻开看释义。")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("打开…") { Windows.showReview() }
            }
            note("新收藏的词第二天开始出现；记得的词隔 1、3、7、14、30 天再出现，全部记得就标记为已掌握。提醒是屏幕上方的一条短提示，每天第一次翻译时出现，不抢焦点。想认真背，可以在生词本里导出到 Anki。")
        }

        Section("查词历史") {
            Toggle("记录查词历史", isOn: $historyEnabled)
                .accessibilityIdentifier("historyEnabled")
            note("重复查询同一个词时会提示次数，方便发现该收藏的生词。历史只保存在本机。")
        }
    }

    // MARK: 快捷键

    @ViewBuilder
    private var shortcutsPage: some View {
        Section {
            ForEach(HotKeyAction.allCases) { action in
                LabeledContent(action.title) { ShortcutRecorder(action: action) }
            }
        } header: {
            HStack {
                Text("快捷键")
                Spacer()
                Button("恢复默认") { ShortcutCenter.shared.resetToDefaults() }
                    .buttonStyle(.link)
                    .font(Theme.caption)
            }
        } footer: {
            note("点击后按下新的组合键（需包含 ⌘、⌥ 或 ⌃），Esc 取消。")
        }
    }

    // MARK: 通用

    @ViewBuilder
    private var generalPage: some View {
        Section("启动") {
            Toggle("登录时自动启动", isOn: $launchAtLogin)
                .accessibilityIdentifier("launchAtLogin")
                .onChange(of: launchAtLogin) { _, enabled in
                    do {
                        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
        }

        Section("权限") {
            permissionRow("辅助功能（划词取词）", granted: accessibilityGranted,
                          pane: "Privacy_Accessibility")
            permissionRow("屏幕录制（截图翻译）", granted: screenGranted,
                          pane: "Privacy_ScreenCapture")
        }

        Section("剪贴板历史") {
            Toggle("记录最近 \(ClipboardHistory.limit) 条复制的文字", isOn: $clipboardHistory)
                .accessibilityIdentifier("clipboardHistory")
                .onChange(of: clipboardHistory) { _, on in if !on { ClipboardHistory.shared.clear() } }
            note("按「剪贴板历史」（默认 \(HotKeyAction.clipboardHistory.defaultShortcut.display)）弹出列表，可以搜索；点一条（或回车）会把它放回剪贴板第一条，并粘贴到当前输入框。只保存在内存里，退出即清空；密码管理器标记为隐藏的内容不记录。关闭时会清空已有记录。")
        }

        Section("命令行和其它入口") {
            HStack {
                if let cliInstalled {
                    Text("fanyi 命令：\(cliInstalled.path)").font(Theme.caption).textSelection(.enabled)
                } else {
                    Text("fanyi 命令还没安装")
                }
                Spacer()
                Button(cliInstalled == nil ? "安装 fanyi 命令" : "重新安装") {
                    do {
                        let installed = try CommandLineTool.install()
                        cliInstalled = installed.url
                        cliMessage = installed.needsPath
                            ? "装在 ~/.local/bin。终端提示找不到 fanyi 时，运行一次：echo 'export PATH=\"$HOME/.local/bin:$PATH\"' >> ~/.zshrc，再开一个新终端。"
                            : nil
                    } catch {
                        cliMessage = "安装失败：\(error.localizedDescription)"
                    }
                }
                .accessibilityIdentifier("installCLI")
            }
            if let cliMessage { note(cliMessage) }
            note("终端里：fanyi 这个需求下周上线（翻译）、pbpaste | fanyi polish（改写成英文）、fanyi polish --action weekly …（改写动作）、fanyi doc 合同.pdf（整篇文档对照）。Claude Code 和脚本也能这样调用你的术语表和改写规则。")
            note("其它入口：任何 App 里选中文字 → 右键 → 服务 →「用翻译神器翻译」「用翻译神器改写成英文」；访达里选中文件 → 右键 → 服务 →「用翻译神器翻译整篇文档」。「快捷指令」App 里搜「翻译神器」有翻译和改写两个动作。链接：fanyi://translate?text=…&to=en、fanyi://polish?text=…&action=weekly，PopClip、Raycast 的现成配置在 GitHub 仓库的 integrations 文件夹。")
        }

        Section("隐私") {
            Toggle("发送匿名使用统计和闪退报告", isOn: $usageStats)
                .accessibilityIdentifier("usageStats")
                .onChange(of: usageStats) { _, on in if on { Task { await UsageStats.shared.skipExistingCrashes() } } }
            note("帮作者知道每天有多少人在用、哪里出了问题。每天最多一条：日期、版本、macOS 大版本、用的哪种翻译服务、翻译和改写各成功 / 失败几次、近 7 天用了几天；闪退后下次启动多一条：版本、系统版本、异常类型和出错位置（翻译神器自己的函数地址、系统库的函数名）。不含原文、译文、API Key、文件路径和任何设备编号；服务器不保存 IP，只按网络粗略记国家。关掉后两样都不发，关着期间的也不会事后补发。")
        }

        Section("更新") {
            LabeledContent("当前版本", value: Updater.shared.versionDescription)
            if Updater.shared.isAvailable {
                Toggle("自动检查更新（每天一次）", isOn: Binding(
                    get: { Updater.shared.automaticallyChecksForUpdates },
                    set: { Updater.shared.automaticallyChecksForUpdates = $0 }))
                Toggle("自动下载并安装", isOn: Binding(
                    get: { Updater.shared.automaticallyDownloadsUpdates },
                    set: { Updater.shared.automaticallyDownloadsUpdates = $0 }))
                    .disabled(!Updater.shared.automaticallyChecksForUpdates)
                Button("立即检查更新") { Updater.shared.checkForUpdates() }
                    .disabled(!Updater.shared.canCheckForUpdates)
                note("打开「自动下载并安装」时，新版本在后台下载、校验签名，等你 2 分钟没操作时自动替换并重启（不弹窗），退出时也会装好。关掉则改为弹窗显示更新说明，由你点「安装」。设置、生词本、历史、资料库和 API Key 都会保留。")
            } else {
                note("这是本机编译的开发版，不检查更新。")
            }
        }
    }

    private func keyField(prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SecureField("API Key", text: $apiKey, prompt: Text(prompt))
                .onChange(of: apiKey) { _, value in
                    // 切换服务时 apiKey 会被重新载入，只在内容确实变化时写文件。
                    if value != (APIKeyStore.apiKey(for: provider) ?? "") {
                        APIKeyStore.setAPIKey(value, for: provider)
                    }
                }
            if APIKeyStore.needsReentry.contains(provider) && apiKey.isEmpty {
                Text("以前保存在钥匙串里的 Key 没能自动搬过来（系统要求确认），请重新填写一次。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.repeated)
            }
        }
    }

    private func urlField(prompt: String? = nil) -> some View {
        StoredField("API 地址", key: Settings.baseURLKey(for: provider),
                    prompt: prompt ?? Settings.defaultBaseURL(for: provider))
    }

    private func modelField() -> some View {
        StoredField("模型", key: Settings.modelKey(for: provider),
                    prompt: provider == .claudeCLI ? "必填，例如 sonnet" : "必填，服务商提供的模型名")
    }

    private func headersField() -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("额外请求头（每行「名称: 值」，认证头由 API Key 管理）")
                .font(Theme.caption)
                .foregroundStyle(.secondary)
            HeadersEditor(key: Settings.extraHeadersKey(for: provider))
        }
    }

    private func instructionsEditor(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.caption).foregroundStyle(.secondary)
            TextEditor(text: text)
                .font(Theme.body)
                .frame(height: 48)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(Theme.surface))
                .overlay(alignment: .topLeading) {
                    if text.wrappedValue.isEmpty {
                        Text(placeholder).font(Theme.body).foregroundStyle(.tertiary).padding(9).allowsHitTesting(false)
                    }
                }
        }
    }

    private var readCodes: [String] {
        let pair = [Language.find(primaryLanguage), Language.find(secondaryLanguage)].compactMap { $0 }
        return Settings.readLanguages(readLanguages, excluding: pair).map(\.code)
    }

    private var readLanguagesRow: some View {
        LabeledContent("还要读的语言") {
            Menu {
                ForEach(Language.all.filter { $0.code != primaryLanguage && $0.code != secondaryLanguage }) { language in
                    Toggle(language.name, isOn: Binding(
                        get: { readCodes.contains(language.code) },
                        set: { on in
                            var codes = readCodes.filter { $0 != language.code }
                            if on { codes.append(language.code) }
                            readLanguages = codes.joined(separator: ",")
                        }))
                }
                Divider()
                Button("东南亚：印尼语 + 马来语") { readLanguages = LanguagePair.southeastAsia.joined(separator: ",") }
                Button("不读别的语言") { readLanguages = "" }
            } label: {
                let names = readCodes.compactMap { Language.find($0)?.name }
                Text(names.isEmpty ? "无" : names.joined(separator: "、"))
            }
            .fixedSize()
            .accessibilityIdentifier("readLanguages")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Theme.caption)
            .foregroundStyle(.secondary)
    }

    private func permissionRow(_ title: String, granted: Bool, pane: String) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? Theme.success : Theme.repeated)
            Text(title)
            Spacer()
            if !granted {
                Button("去授权") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else {
                Text("已授权").foregroundStyle(.secondary)
            }
        }
    }
}

/// 多行请求头编辑框，直接读写某个 UserDefaults 键。
private struct HeadersEditor: View {
    @AppStorage private var value: String

    init(key: String) { _value = AppStorage(wrappedValue: "", key) }

    var body: some View {
        TextEditor(text: $value)
            .font(.system(size: 12, design: .monospaced))
            .frame(height: 44)
            .scrollContentBackground(.hidden)
            .padding(4)
            .background(RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(Theme.surface))
    }
}

/// 直接读写某个 UserDefaults 键的文本框。
private struct StoredField: View {
    let title: String
    let prompt: String
    @AppStorage private var value: String

    init(_ title: String, key: String, prompt: String) {
        self.title = title
        self.prompt = prompt
        _value = AppStorage(wrappedValue: "", key)
    }

    var body: some View {
        TextField(title, text: $value, prompt: Text(prompt))
    }
}

/// 点击后录制一个新的全局快捷键。
struct ShortcutRecorder: View {
    let action: HotKeyAction

    @State private var recording = false
    @State private var monitor: Any?
    private var center: ShortcutCenter { .shared }

    var body: some View {
        HStack(spacing: 6) {
            if center.failed.contains(action) && !recording {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.repeated)
                    .help("这个快捷键已被其他应用占用，请换一个")
                    .accessibilityLabel("快捷键被占用")
            }
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "请按下快捷键…" : (center.display(for: action) ?? "未设置"))
                    .frame(minWidth: 96)
            }
            if center.display(for: action) != nil && !recording {
                Button {
                    center.set(nil, for: action)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("清除快捷键")
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        center.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc
                stop()
            } else if let shortcut = ShortcutCenter.make(from: event) {
                center.set(shortcut, for: action)
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            center.apply()
        }
    }
}
