import AppKit
import Foundation
import Observation
import SwiftUI

// 自定义改写动作：除了「改写成英文」，还可以把输入框里的话改成周报、Jira 工单、给 AI 的指令、中文……
// 每个动作是一段提示词加一个输出语言。按「改写动作」快捷键弹出菜单选一个，或者在菜单栏「改写动作」里点。
// 默认动作合并自 prompt-replace 的预设。

struct PolishAction: Codable, Identifiable, Equatable, Hashable {
    enum Output: String, Codable, CaseIterable, Identifiable {
        case english, chinese, same
        var id: String { rawValue }
        var title: String {
            switch self {
            case .english: return "英文"
            case .chinese: return "简体中文"
            case .same: return "跟原文一样"
            }
        }
        /// 写进提示词
        var promptName: String {
            switch self {
            case .english: return "英文"
            case .chinese: return "简体中文"
            case .same: return "和 <text> 主要使用的语言相同的语言"
            }
        }
    }

    var id: String
    var name: String
    var prompt: String
    var output: Output
    /// 把术语表、资料库和场景要求也带上
    var useKnowledge: Bool = true
    var builtIn: Bool = false
}

extension PolishAction {
    static let defaults: [PolishAction] = [
        PolishAction(
            id: "agent", name: "给 AI 的指令",
            prompt: """
            把这段话整理成给 AI 编程助手（例如 Claude Code）的清晰指令：
            - 第一行用一句话说清目标。
            - 然后用要点列出具体要求、约束和完成标准（怎样算做完）。
            - 文件名、命令、代码、报错原文、链接和专有名词一律原样保留。
            - 去掉口头语、重复和情绪，不加原文没有的要求。
            """,
            output: .english, builtIn: true),
        PolishAction(
            id: "weekly", name: "老板周报",
            prompt: """
            把这些零散的进展整理成给上级看的周报：
            - 按「Done this week / In progress / Risks & asks / Next week」分组，原文没提到的组省略。
            - 每条一行，先说结果和影响，再说细节；数字、日期、人名、项目名原样保留。
            - 语气专业、简洁、自信，不夸大，不加原文没有的成果。
            """,
            output: .english, builtIn: true),
        PolishAction(
            id: "jira", name: "Jira 工单",
            prompt: """
            整理成一张 Jira 工单，格式：
            第一行：标题（不超过 12 个英文单词，以动词开头）
            Background: 一到两句背景
            Scope: 要点列出要做的事
            Acceptance criteria: 要点列出可以验收的标准
            原文没给的信息写 [TBD]，不要编造负责人、日期和数字。
            """,
            output: .english, builtIn: true),
        PolishAction(
            id: "email", name: "正式邮件",
            prompt: """
            改写成一封得体的英文工作邮件正文：开头一句说明来意，中间把事情和请求说清楚，结尾礼貌收尾并署名留空。
            不写主题行；原文没提到收件人名字时用 Hi all 这类通用称呼，不要编造人名。
            """,
            output: .english, builtIn: true),
        PolishAction(
            id: "chinese", name: "译成中文",
            prompt: "把这段话翻译成自然、通顺的简体中文，像中文母语者写的工作消息。产品名、人名、代码和链接保持原样。",
            output: .chinese, useKnowledge: true, builtIn: true),
    ]
}

/// 动作的保存：内置动作可以改提示词，也可以恢复默认；自定义动作可以删除。最多前 9 个出现在菜单里（数字 1–9）。
@MainActor
@Observable
final class PolishActionStore {
    static let shared = PolishActionStore()
    private static let storageKey = "polish.actions.v1"

    private(set) var actions: [PolishAction]

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([PolishAction].self, from: data) {
            var merged = saved
            for action in PolishAction.defaults where !merged.contains(where: { $0.id == action.id }) {
                merged.append(action)
            }
            actions = merged
        } else {
            actions = PolishAction.defaults
        }
    }

    func action(id: String) -> PolishAction? { actions.first { $0.id == id } }

    func update(_ action: PolishAction) {
        guard let index = actions.firstIndex(where: { $0.id == action.id }) else { return }
        actions[index] = action
        persist()
    }

    @discardableResult
    func add() -> PolishAction {
        let action = PolishAction(id: "custom-\(UUID().uuidString.prefix(8))", name: "新动作",
                                  prompt: "", output: .english, useKnowledge: true, builtIn: false)
        actions.append(action)
        persist()
        return action
    }

    func remove(id: String) {
        actions.removeAll { $0.id == id && !$0.builtIn }
        persist()
    }

    func move(id: String, by offset: Int) {
        guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard actions.indices.contains(target) else { return }
        actions.swapAt(index, target)
        persist()
    }

    func resetToDefault(id: String) {
        guard let original = PolishAction.defaults.first(where: { $0.id == id }) else { return }
        update(original)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(actions) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - 选动作的菜单

/// 按快捷键弹出的菜单：按数字键或点一下选动作，对当前输入框执行。菜单不抢输入框的焦点。
@MainActor
enum PolishActionMenu {
    @MainActor
    private final class Target: NSObject {
        let run: @MainActor () -> Void
        init(_ run: @escaping @MainActor () -> Void) { self.run = run }
        @objc func fire(_ sender: Any?) { run() }
    }

    static func show() {
        let actions = Array(PolishActionStore.shared.actions.prefix(9))
        guard !actions.isEmpty else {
            Toast.shared.show("还没有改写动作，可以在 设置 → 改写 里添加", style: .warning)
            return
        }
        let menu = NSMenu(title: "改写动作")
        menu.autoenablesItems = false
        var targets: [Target] = []
        let header = NSMenuItem(title: "对当前输入框执行（按数字键选择）", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for (index, action) in actions.enumerated() {
            let target = Target { PolishCoordinator.shared.runAction(action) }
            targets.append(target)
            let item = NSMenuItem(title: action.name, action: #selector(Target.fire(_:)), keyEquivalent: "\(index + 1)")
            item.keyEquivalentModifierMask = []
            item.target = target
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let settings = Target { Windows.showSettings(tab: .polish) }
        targets.append(settings)
        let edit = NSMenuItem(title: "编辑动作…", action: #selector(Target.fire(_:)), keyEquivalent: "")
        edit.target = settings
        menu.addItem(edit)
        // 菜单开着时这些对象必须活着；popUp 会一直等到菜单关闭
        withExtendedLifetime(targets) {
            let anchor = FocusTarget.current()?.frame()
            let point = anchor.map { NSPoint(x: $0.minX + 8, y: $0.maxY) } ?? NSEvent.mouseLocation
            menu.popUp(positioning: menu.item(at: 1), at: point, in: nil)
        }
    }
}

// MARK: - 设置里的动作编辑

struct PolishActionsEditor: View {
    private var store: PolishActionStore { .shared }
    @State private var expanded: String?

    var body: some View {
        ForEach(Array(store.actions.enumerated()), id: \.element.id) { index, action in
            DisclosureGroup(isExpanded: Binding(get: { expanded == action.id },
                                                set: { expanded = $0 ? action.id : nil })) {
                ActionDetail(action: action)
            } label: {
                HStack(spacing: Theme.gapS) {
                    Text(index < 9 ? "\(index + 1)" : "·")
                        .font(Theme.captionStrong)
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                    Text(action.name)
                    Spacer()
                    Text("→ \(action.output.title)").font(Theme.caption).foregroundStyle(.secondary)
                    Button { store.move(id: action.id, by: -1) } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(.plain).disabled(index == 0).help("上移")
                    Button { store.move(id: action.id, by: 1) } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(.plain).disabled(index == store.actions.count - 1).help("下移")
                }
            }
        }
        Button("添加动作") { expanded = store.add().id }
    }

    private struct ActionDetail: View {
        let action: PolishAction
        @State private var draft: PolishAction?
        private var store: PolishActionStore { .shared }

        var body: some View {
            let binding = Binding<PolishAction>(get: { draft ?? action }, set: { draft = $0; store.update($0) })
            VStack(alignment: .leading, spacing: Theme.gapS) {
                TextField("名称", text: binding.name)
                Picker("输出", selection: binding.output) {
                    ForEach(PolishAction.Output.allCases) { Text($0.title).tag($0) }
                }
                Toggle("带上术语表、资料库和场景要求", isOn: binding.useKnowledge)
                Text("要求（写给模型看，越具体越好）").font(Theme.caption).foregroundStyle(.secondary)
                TextEditor(text: binding.prompt)
                    .font(Theme.body)
                    .frame(minHeight: 90)
                    .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(Color.primary.opacity(0.12)))
                HStack {
                    if action.builtIn {
                        Button("恢复默认") { store.resetToDefault(id: action.id); draft = nil }
                    } else {
                        Button("删除", role: .destructive) { store.remove(id: action.id) }
                    }
                }
            }
            .padding(.vertical, Theme.gapXS)
        }
    }
}
