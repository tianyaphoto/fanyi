import SwiftUI
import AppKit

/// 第一次启动的三步引导：给权限 → 选模型 → 试一次改写。
/// 只对全新安装自动弹出（见 `Onboarding.prepare`）；老用户从菜单「更多 → 使用引导…」打开。
enum Onboarding {
    static let pendingKey = "onboarding.pending"

    /// 全新安装：没存过任何设置，数据目录里也没有历史、生词本、密钥。
    /// 必须在 `registerDefaults` 写入任何设置之前调用。
    @MainActor
    static func prepare() {
        guard !FanyiApp.isDevRun, let domain = Bundle.main.bundleIdentifier else { return }
        let stored = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        guard stored.isEmpty else { return }
        let dir = SelfTest.dataDirectory
        let hasData = ["history.json", "vocabulary.json", "knowledge.json", "credentials.json"]
            .contains { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }
        guard !hasData else { return }
        // 新用户先只看到改写和翻译：剪贴板历史、复习提醒默认关，设置里随时能开。老用户不受影响。
        UserDefaults.standard.set(false, forKey: ClipboardHistory.enabledKey)
        UserDefaults.standard.set(false, forKey: ReviewReminder.enabledKey)
        UserDefaults.standard.set(true, forKey: pendingKey)
    }

    /// 启动后调用：该弹引导就弹，返回是否弹了。只自动弹一次。
    @MainActor
    static func showIfPending() -> Bool {
        guard UserDefaults.standard.bool(forKey: pendingKey) else { return false }
        UserDefaults.standard.set(false, forKey: pendingKey)
        Windows.showOnboarding()
        return true
    }
}

struct OnboardingView: View {
    enum Engine: String, CaseIterable, Identifiable {
        case deepseek, claudeCode, system
        var id: String { rawValue }
    }

    static let sample = "hi team, i want ask can someone help check this doc before tomorrow meeting? i am not sure the number in page 3 is right. thanks very much"

    @State var step: Int
    let close: () -> Void

    @State private var accessibilityGranted = AXIsProcessTrusted()
    @State private var engine: Engine = .deepseek
    @State private var deepSeekKey = ""
    @State private var cliModel = ""
    @State private var cliPath: String?
    @State private var cliChecked = false
    @State private var text = OnboardingView.sample
    @State private var running = false
    @State private var result: String?
    @State private var failure: String?

    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()
    private var polishShortcut: String { ShortcutCenter.shared.display(for: .polishField) ?? "未设置" }
    private var translateShortcut: String { ShortcutCenter.shared.display(for: .selection) ?? "未设置" }

    init(step: Int = 1, close: @escaping () -> Void) {
        _step = State(initialValue: step)
        self.close = close
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gapL) {
            HStack(spacing: Theme.gapS) {
                ForEach(1...3, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? Theme.accent : Theme.skeleton)
                        .frame(height: 4)
                }
            }
            Group {
                switch step {
                case 1: permissionStep
                case 2: engineStep
                default: tryStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack {
                if step > 1 {
                    Button("上一步") { step -= 1 }
                }
                Spacer()
                Button(step == 3 ? "完成" : "跳过引导") { close() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .opacity(step == 3 ? 0 : 1)
                    .disabled(step == 3)
                if step < 3 {
                    Button("下一步") { next() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(step == 2 && !engineReady)
                } else {
                    Button("开始使用") { close() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 520, height: 470)
        .onReceive(timer) { _ in accessibilityGranted = AXIsProcessTrusted() }
        .task {
            deepSeekKey = APIKeyStore.apiKey(for: .deepseek) ?? ""
            cliModel = Settings.model(for: .claudeCLI)
            let found = await Task.detached { ClaudeCLI.locate() }.value
            cliPath = found
            cliChecked = true
        }
    }

    // MARK: 第一步：权限

    private var permissionStep: some View {
        VStack(alignment: .leading, spacing: Theme.gapM) {
            Text("选中，按一下，原地变成地道英文").font(Theme.title)
            Text("在聊天框、邮件、文档里写完一段话（中文、英文、中英混着都行），按 \(polishShortcut)，翻译神器把它原地换成自然的英文。改了哪里看得见，不满意一键撤回。读英文时划词就出译文。")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.gapM) {
                Image(systemName: accessibilityGranted ? "checkmark.circle.fill" : "hand.raised.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(accessibilityGranted ? Theme.success : Theme.repeated)
                VStack(alignment: .leading, spacing: Theme.gapXS) {
                    Text(accessibilityGranted ? "「辅助功能」权限已打开" : "先打开「辅助功能」权限").font(Theme.bodyStrong)
                    Text("读取你选中的文字、把改好的结果粘贴回去，都靠这个权限。翻译神器不记录键盘输入。")
                        .font(Theme.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if !accessibilityGranted {
                    Button("去授权") {
                        // 让系统把翻译神器加进列表，再打开对应的设置页
                        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                        _ = AXIsProcessTrustedWithOptions(options)
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
            .surface()
            if !accessibilityGranted {
                Text("在系统设置的列表里把「翻译神器」的开关打开，这里会自动变成已打开。")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 第二步：选模型

    private var engineReady: Bool {
        switch engine {
        case .deepseek: return !deepSeekKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .claudeCode: return cliPath != nil && !cliModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .system: return SystemTranslator.isSupported
        }
    }

    private var engineStep: some View {
        VStack(alignment: .leading, spacing: Theme.gapM) {
            Text("用哪个模型来改写").font(Theme.title)
            Text("文字只发给你在这里选的服务，不经过别的服务器。以后在设置里随时能换，还有 Claude、OpenAI、通义千问、本机 Ollama 等可选。")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            engineRow(.deepseek, title: "DeepSeek（推荐，便宜，一两秒出结果）") {
                VStack(alignment: .leading, spacing: Theme.gapS) {
                    Text("1. 打开 DeepSeek 开放平台，登录　2. 充值几块钱　3. 新建一个 API Key，粘贴到下面")
                        .font(Theme.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        SecureField("sk-…", text: $deepSeekKey)
                            .textFieldStyle(.roundedBorder)
                        Button("打开申请页") {
                            if let url = URL(string: "https://platform.deepseek.com/api_keys") { NSWorkspace.shared.open(url) }
                        }
                    }
                }
            }
            engineRow(.claudeCode, title: "Claude Code（已经装了就不用 Key，慢一些）") {
                VStack(alignment: .leading, spacing: Theme.gapS) {
                    if !cliChecked {
                        Text("正在找本机的 claude 命令…").font(Theme.caption).foregroundStyle(.secondary)
                    } else if let cliPath {
                        Text("找到了：\(cliPath)。用你的 Claude 账号额度，改写一段话通常 10–25 秒。")
                            .font(Theme.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("模型名，例如 haiku、sonnet", text: $cliModel)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        Text("这台 Mac 上没找到 claude 命令。装好 Claude Code 并登录后再选这一项。")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.repeated)
                    }
                }
            }
            engineRow(.system, title: "先只用系统翻译（不用配置）") {
                Text(SystemTranslator.isSupported
                     ? "在本机完成，文字不发到网上。只能翻译，**不能改写**，也没有语境释义和术语表。"
                     : "系统翻译要 macOS 15 或更新，这台 Mac 用不了。")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func engineRow<Detail: View>(_ value: Engine, title: String, @ViewBuilder detail: () -> Detail) -> some View {
        VStack(alignment: .leading, spacing: Theme.gapS) {
            Button {
                engine = value
            } label: {
                HStack(spacing: Theme.gapS) {
                    Image(systemName: engine == value ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(engine == value ? Theme.accent : .secondary)
                    Text(title).font(Theme.bodyStrong)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if engine == value {
                detail().padding(.leading, 22)
            }
        }
        .surface()
    }

    private func next() {
        if step == 2 { saveEngine() }
        step += 1
    }

    private func saveEngine() {
        let provider: Provider
        switch engine {
        case .deepseek:
            APIKeyStore.setAPIKey(deepSeekKey, for: .deepseek)
            provider = .deepseek
        case .claudeCode:
            UserDefaults.standard.set(cliModel.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Settings.modelKey(for: .claudeCLI))
            provider = .claudeCLI
        case .system:
            provider = .apple
        }
        UserDefaults.standard.set(provider.rawValue, forKey: Settings.providerKey)
        result = nil
        failure = nil
    }

    // MARK: 第三步：试一次

    private var tryStep: some View {
        VStack(alignment: .leading, spacing: Theme.gapM) {
            if Settings.provider.isLLM {
                Text("试一次改写").font(Theme.title)
                Text("下面是一段不太地道的英文，也可以换成你自己的话（中文也行）。点按钮看它变成什么样。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextEditor(text: $text)
                    .font(Theme.body)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 76)
                    .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
                HStack {
                    Button(running ? "改写中…" : "改写这段") { run() }
                        .disabled(running || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if running { ProgressView().controlSize(.small) }
                    Spacer()
                }
                if let result {
                    Text(result)
                        .font(Theme.reading)
                        .textSelection(.enabled)
                        .lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .surface()
                    Text("以后在任何输入框里按 \(polishShortcut) 就是这个效果，原地替换，不会替你按发送。划词后按 \(translateShortcut) 翻译。")
                        .font(Theme.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let failure {
                    Text(failure)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.danger)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("回到上一步检查 Key 或模型名，或者先点「开始使用」，以后在设置 → 一键改写里点「测试连接」。")
                        .font(Theme.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("可以开始翻译了").font(Theme.title)
                Text("在任意 App 里选中一段文字，点鼠标旁边的小图标，或者按 \(translateShortcut)。第一次翻某种语言时，浮窗里会让你下载系统的语言包。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("一键改写需要大模型。想用的时候，回到上一步选 DeepSeek 或 Claude Code，或者在设置 → 翻译服务里换。")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .surface()
            }
        }
    }

    private func run() {
        running = true
        result = nil
        failure = nil
        let input = text
        Task {
            do {
                result = try await PolishService.process(input)
            } catch {
                failure = "没成功：\(error.localizedDescription)"
            }
            running = false
        }
    }
}
