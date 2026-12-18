import AppKit
import Foundation
import Observation
import SwiftUI

// 从用户的修改里学：一键改写把结果放进输入框后，在后台每两秒看一眼这个输入框（只在本机读，不上传），
// 直到用户把消息发出去（输入框清空）或过了 5 分钟。拿用户最后的版本和改写结果逐词对比：
// - 同一处替换（例如把 utilise 改成 use）出现两次，就提出一条「用词习惯」建议，用户采纳后以后改写都照着用；
// - 改动不大、没有另外加内容的版本，存成示范（原文 → 用户真正发出的版本），以后改写时给模型看最近 3 条。
// 都保存在 ~/Library/Application Support/Fanyi/polish-learning.json。

/// 一条用词习惯：不要写 avoid，改写成 prefer。
struct WordPreference: Codable, Hashable, Identifiable {
    var avoid: String
    var prefer: String
    var id: String { avoid.lowercased() + "→" + prefer.lowercased() }
}

@MainActor
@Observable
final class PolishLearning {
    static let shared = PolishLearning()
    static let enabledKey = "polish.learn"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    /// 提出建议需要的次数
    static let suggestAfter = 2
    static let maxExamples = 20

    struct Pair: Codable, Identifiable, Equatable {
        enum Status: String, Codable { case pending, accepted, dismissed }
        var avoid: String
        var prefer: String
        var count: Int
        var lastSeen: Date
        var status: Status
        var id: String { avoid.lowercased() + "→" + prefer.lowercased() }
    }

    struct Example: Codable, Equatable {
        var original: String
        var final: String
        var date: Date
    }

    private struct Saved: Codable {
        var pairs: [Pair]
        var examples: [Example]
    }

    private(set) var pairs: [Pair] = []
    private(set) var savedExamples: [Example] = []
    /// 最近一次学到的东西（设置页显示）
    private(set) var lastNote: String?

    @ObservationIgnored private var watchTask: Task<Void, Never>?
    @ObservationIgnored private let fileURL = SelfTest.dataDirectory.appendingPathComponent("polish-learning.json")

    private init() {
        if let data = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            pairs = saved.pairs
            savedExamples = saved.examples
        }
    }

    var accepted: [WordPreference] {
        pairs.filter { $0.status == .accepted }.map { WordPreference(avoid: $0.avoid, prefer: $0.prefer) }
    }

    var suggestions: [Pair] {
        pairs.filter { $0.status == .pending && $0.count >= Self.suggestAfter }
    }

    /// 改写时带上的用词习惯：已采纳的，最多 30 条（最近用到的优先）。
    func preferences(matching text: String) -> [WordPreference] {
        Array(pairs.filter { $0.status == .accepted }
            .sorted { $0.lastSeen > $1.lastSeen }
            .prefix(30)
            .map { WordPreference(avoid: $0.avoid, prefer: $0.prefer) })
    }

    /// 最近的示范（原文, 用户最终发出的版本）。
    func examples(limit: Int) -> [(String, String)] {
        savedExamples.suffix(limit).map { ($0.original, $0.final) }
    }

    // MARK: - 观察输入框

    /// 改写结果放进输入框后开始观察；新的改写、撤回时会取消上一次。
    func watch(target: FocusTarget, original: String, result: String) {
        watchTask?.cancel()
        guard Self.enabled, target.readable else { return }
        watchTask = Task { [weak self] in
            var last = result
            let deadline = Date().addingTimeInterval(300)
            try? await Task.sleep(for: .seconds(2))
            while !Task.isCancelled, Date() < deadline {
                // 读不到了（输入框没了、窗口关了）就用最后看到的版本
                guard let value = target.value() else { break }
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { break } // 发出去了或清空了
                last = value
                try? await Task.sleep(for: .seconds(2))
            }
            guard !Task.isCancelled else { return }
            self?.record(original: original, result: result, final: last)
        }
    }

    func stopWatching() {
        watchTask?.cancel()
        watchTask = nil
    }

    // MARK: - 学习

    func record(original: String, result: String, final: String) {
        let finalText = final.trimmingCharacters(in: .whitespacesAndNewlines)
        let resultText = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalText.isEmpty, finalText != resultText else { return }
        guard let found = Self.replacements(from: resultText, to: finalText) else {
            DiagnosticsLog.shared.add("学习：改动太大，像是重写了，这次不学")
            return
        }
        let now = Date()
        var newlySuggested: [Pair] = []
        for (avoid, prefer) in found {
            let id = avoid.lowercased() + "→" + prefer.lowercased()
            if let index = pairs.firstIndex(where: { $0.id == id }) {
                pairs[index].count += 1
                pairs[index].lastSeen = now
                if pairs[index].status == .pending && pairs[index].count == Self.suggestAfter {
                    newlySuggested.append(pairs[index])
                }
            } else {
                pairs.append(Pair(avoid: avoid, prefer: prefer, count: 1, lastSeen: now, status: .pending))
            }
        }
        // 只留最近的 300 条
        if pairs.count > 300 {
            pairs.sort { $0.lastSeen > $1.lastSeen }
            pairs = Array(pairs.prefix(300))
        }
        if Self.isUsableExample(result: resultText, final: finalText), original.count <= 1500 {
            savedExamples.append(Example(original: original.trimmingCharacters(in: .whitespacesAndNewlines), final: finalText, date: now))
            if savedExamples.count > Self.maxExamples { savedExamples.removeFirst(savedExamples.count - Self.maxExamples) }
        }
        lastNote = "最近一次：发现 \(found.count) 处替换"
        DiagnosticsLog.shared.add("学习：你改了改写结果，记下 \(found.count) 处替换")
        persist()
        if let first = newlySuggested.first {
            Toast.shared.show("发现你两次把「\(first.avoid)」改成「\(first.prefer)」。可以在 设置 → 改写 → 用词习惯 里采纳", seconds: 6)
        }
    }

    /// 改写结果 → 用户最终版本里的「替换」：删掉一小段、紧接着换成另一小段。改动太大（像是整段重写）时返回 nil。
    nonisolated static func replacements(from result: String, to final: String) -> [(String, String)]? {
        guard let pieces = TextDiff.pieces(from: result, to: final) else { return nil }
        guard TextDiff.changeRatio(pieces) <= 0.6 else { return nil }
        var found: [(String, String)] = []
        var index = 0
        while index < pieces.count {
            let piece = pieces[index]
            if piece.kind == .removed, index + 1 < pieces.count, pieces[index + 1].kind == .added {
                let avoid = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let prefer = pieces[index + 1].text.trimmingCharacters(in: .whitespacesAndNewlines)
                if isLearnable(avoid), isLearnable(prefer), avoid.lowercased() != prefer.lowercased(),
                   !found.contains(where: { $0.0 == avoid && $0.1 == prefer }) {
                    found.append((avoid, prefer))
                }
                index += 2
            } else {
                index += 1
            }
        }
        return found
    }

    /// 能当示范：有改动、改动不大，而且没有另外加一大段（加了新内容的版本会教模型扩写）。
    nonisolated static func isUsableExample(result: String, final: String) -> Bool {
        guard final.count <= 1500, let pieces = TextDiff.pieces(from: result, to: final) else { return false }
        let ratio = TextDiff.changeRatio(pieces)
        guard ratio > 0, ratio <= 0.6 else { return false }
        for (index, piece) in pieces.enumerated() where piece.kind == .added {
            let replacing = index > 0 && pieces[index - 1].kind == .removed
            let words = piece.text.split(whereSeparator: \.isWhitespace).count
            if !replacing && words > 3 { return false }
        }
        return true
    }

    nonisolated private static func isLearnable(_ text: String) -> Bool {
        guard !text.isEmpty, text.count <= 40, !text.contains("\n"), !text.contains("⟦") else { return false }
        guard text.contains(where: \.isLetter) else { return false }
        return text.split(whereSeparator: \.isWhitespace).count <= 4
    }

    // MARK: - 用户操作

    func accept(_ id: String) { setStatus(id, .accepted) }
    func dismiss(_ id: String) { setStatus(id, .dismissed) }

    func remove(_ id: String) {
        pairs.removeAll { $0.id == id }
        persist()
    }

    func add(avoid: String, prefer: String) {
        let a = avoid.trimmingCharacters(in: .whitespaces), p = prefer.trimmingCharacters(in: .whitespaces)
        guard !a.isEmpty, !p.isEmpty else { return }
        let id = a.lowercased() + "→" + p.lowercased()
        if let index = pairs.firstIndex(where: { $0.id == id }) {
            pairs[index].status = .accepted
        } else {
            pairs.append(Pair(avoid: a, prefer: p, count: 0, lastSeen: Date(), status: .accepted))
        }
        persist()
    }

    func clearAll() {
        pairs.removeAll()
        savedExamples.removeAll()
        lastNote = nil
        persist()
    }

    private func setStatus(_ id: String, _ status: Pair.Status) {
        guard let index = pairs.firstIndex(where: { $0.id == id }) else { return }
        pairs[index].status = status
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(Saved(pairs: pairs, examples: savedExamples)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: - 设置里的「用词习惯」

struct PolishLearningEditor: View {
    private var learning: PolishLearning { .shared }
    @State private var newAvoid = ""
    @State private var newPrefer = ""

    var body: some View {
        if !learning.suggestions.isEmpty {
            ForEach(learning.suggestions) { pair in
                HStack {
                    Text("「\(pair.avoid)」→「\(pair.prefer)」")
                    Text("改过 \(pair.count) 次").font(Theme.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("采纳") { learning.accept(pair.id) }
                    Button("忽略") { learning.dismiss(pair.id) }
                }
            }
        }
        ForEach(learning.accepted) { preference in
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                Text("不写「\(preference.avoid)」，写「\(preference.prefer)」")
                Spacer()
                Button { learning.remove(preference.id) } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain)
                    .help("删掉这条")
            }
        }
        HStack {
            TextField("不要写", text: $newAvoid)
            Image(systemName: "arrow.right").foregroundStyle(.secondary)
            TextField("改写成", text: $newPrefer)
            Button("添加") {
                learning.add(avoid: newAvoid, prefer: newPrefer)
                newAvoid = ""; newPrefer = ""
            }
            .disabled(newAvoid.trimmingCharacters(in: .whitespaces).isEmpty || newPrefer.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        HStack {
            Text("已记下 \(learning.pairs.count) 处替换、\(learning.savedExamples.count) 条示范\(learning.lastNote.map { "。\($0)" } ?? "")")
                .font(Theme.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("清空学到的内容") { learning.clearAll() }
                .disabled(learning.pairs.isEmpty && learning.savedExamples.isEmpty)
        }
    }
}
