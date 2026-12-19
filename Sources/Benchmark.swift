import Foundation

/// 本地性能基准（不开窗口、不联网，必须给 FANYI_DATA_DIR）。
/// `FANYI_SELFTEST=bench-seed` 先在临时目录里造一份「用了半年」的数据：2000 条查词历史、2000 条生词、
/// 60 份资料（300 段）和 1000 条术语；再用同一个目录跑 `FANYI_SELFTEST=bench`，量每条本地路径的耗时（取几轮的中位数）。
/// 分两次跑：App 一启动就会读历史和生词本，数据要在启动前就在。网络和模型的时间不在里面：那部分代码改不快。
@MainActor
enum Benchmark {
    static var dataDirectory: URL? { ProcessInfo.processInfo.environment["FANYI_DATA_DIR"].map { URL(fileURLWithPath: $0) } }

    static func seed() -> Bool {
        guard let dir = dataDirectory else { print("必须给 FANYI_DATA_DIR"); return false }
        seed(in: dir)
        print("数据造好了")
        return true
    }

    static func run() async -> Bool {
        guard dataDirectory != nil else { print("必须给 FANYI_DATA_DIR"); return false }
        var ok = true
        func check(_ condition: Bool, _ what: String) {
            print("\(condition ? "✓" : "✗") \(what)")
            if !condition { ok = false }
        }

        // 1. 第一次用到资料库（读文件、建检索索引）：启动后的第一次翻译要等它
        report("launch.knowledge", ms(KnowledgeStore.shared.documents.count))
        check(HistoryStore.shared.entries.count == 2000 && VocabularyStore.shared.entries.count == 2000
              && KnowledgeStore.shared.documents.count == 60, "造好的数据都读进来了")

        // 2. 一次翻译在本地做的事（不联网）：选场景、查术语和资料、判断语言、记历史、查生词本、查系统词典……
        //    没配 API Key，请求在发出前就失败，量到的就是发请求之前的全部本地工作，外加译文回来后记进历史。
        let inputs = Self.inputs()
        let model = TranslationModel()
        let perTranslation = await median(rounds: 3) {
            let start = DispatchTime.now()
            for text in inputs {
                model.translate(Capture(text: text, context: "We saw \(text) in the quarterly report."))
                while model.isLoading { await Task.yield() }
                HistoryStore.shared.updateTranslation(text, translation: "译文：" + text)
            }
            return elapsed(since: start) / Double(inputs.count)
        }
        report("translate.local", perTranslation, unit: "ms/次")
        check(model.errorMessage?.contains("API Key") == true, "请求在发出前失败（没有联网）：\(model.errorMessage ?? "")")
        check(HistoryStore.shared.entries.first?.text == inputs.last, "最后一次查询排在历史最前面")

        // 3. 查词历史、生词本窗口：每一行都要问一次「在不在生词本里」
        let texts = HistoryStore.shared.entries.map(\.text)
        report("vocabulary.contains", await median(rounds: 3) {
            let start = DispatchTime.now()
            var hits = 0
            for text in texts where VocabularyStore.shared.contains(text) { hits += 1 }
            _ = hits
            return elapsed(since: start)
        }, unit: "ms/2000 行")

        // 4. 资料库检索（翻译、改写、文档翻译每一段都要做）
        report("knowledge.retrieve", await median(rounds: 3) {
            let start = DispatchTime.now()
            for text in inputs { _ = KnowledgeStore.shared.retrieve(text: text, context: nil, sceneID: "general") }
            return elapsed(since: start) / Double(inputs.count)
        }, unit: "ms/次")

        // 5. 流式输出：一段 2400 字的译文分 600 次到达（约 3 秒），每到一段都要整理一次再交给界面
        let source = String(repeating: "The insurer shall settle the claim within seven days. ", count: 55)
        let output = String(repeating: "保险公司应当在七日内赔付。", count: 185)
        let chunks = stride(from: 0, to: output.count, by: 4).map { start -> String in
            let lower = output.index(output.startIndex, offsetBy: start)
            let upper = output.index(lower, offsetBy: 4, limitedBy: output.endIndex) ?? output.endIndex
            return String(output[lower..<upper])
        }
        var streamed = ""
        report("stream.clean", await median(rounds: 3) {
            let start = DispatchTime.now()
            streamed = streamWorkload(chunks: chunks, source: source)
            return elapsed(since: start)
        }, unit: "ms/段译文")
        check(streamed == TranslationCheck.clean(output, source: source), "流式整理的最终结果和一次整理全文相同")
        report("stream.clean.once", await median(rounds: 3) {
            let start = DispatchTime.now()
            for _ in 0..<100 { _ = cleanOnce(output, source: source) }
            return elapsed(since: start) / 100
        }, unit: "ms/次")

        // 6. 改写浮窗、用词习惯学习用的逐词对比
        let before = String(repeating: "Kindly review the attached document and share your feedback by Friday. ", count: 8)
        let after = before.replacingOccurrences(of: "Kindly", with: "Please").replacingOccurrences(of: "share", with: "send")
        report("diff.pieces", await median(rounds: 3) {
            let start = DispatchTime.now()
            for _ in 0..<50 { _ = TextDiff.pieces(from: before, to: after) }
            return elapsed(since: start) / 50
        }, unit: "ms/次")

        // 7. 判断语言、单词还是句子（每次翻译、朗读都要做）
        report("plan.detect", await median(rounds: 3) {
            let start = DispatchTime.now()
            for text in inputs { _ = TranslationPlan(text) }
            return elapsed(since: start) / Double(inputs.count)
        }, unit: "ms/次")

        // 8. 同一段话再翻一次：命中缓存直接给结果；没命中（或「重新翻译」）要走到发请求那一步
        let repeatText = "The insurer shall settle the claim within seven days of receiving the documents."
        let repeatPlan = TranslationPlan(repeatText, pair: Settings.languagePair, target: nil)
        let repeatKey = Translator.cacheKey(text: repeatText, context: nil, scene: nil, retrieval: .empty, plan: repeatPlan, memory: false)
        TranslationCache.shared.store(Translator.Result(text: "保险公司应在收到材料后七日内赔付。", attempts: 1, problems: []), for: repeatKey)
        var hit: Translator.Result?
        report("translate.repeat", await median(rounds: 3) {
            let start = DispatchTime.now()
            for _ in 0..<200 { hit = try? await Translator.translate(text: repeatText) }
            return elapsed(since: start) / 200
        }, unit: "ms/次")
        check(hit?.text == "保险公司应在收到材料后七日内赔付。", "同一段话再翻直接用缓存的结果")
        var freshError = ""
        do { _ = try await Translator.translate(text: repeatText, cached: false) } catch { freshError = error.localizedDescription }
        check(freshError.contains("API Key"), "「重新翻译」不用缓存，照常发请求")

        print(ok ? "全部通过" : "有失败")
        return ok
    }

    /// 2400 字的译文按到达顺序交给界面的那段本地工作（和 Translator.translate 里一样：每 5 毫秒到一段）。
    static func streamWorkload(chunks: [String], source: String) -> String {
        let cleaner = TranslationCheck.Cleaner(source: source)
        var throttle = StreamThrottle()
        var raw = ""
        var shown = ""
        for (index, chunk) in chunks.enumerated() {
            raw += chunk
            if throttle.ready(at: Double(index) * 0.005) { shown = cleaner.clean(raw) }
        }
        _ = shown
        return cleaner.clean(raw)
    }

    /// 整理一次完整的 2400 字译文（流式时原文那一侧只看一次，这里也一样）。
    static func cleanOnce(_ output: String, source: String) -> String {
        cleanOnceCleaner.clean(output)
    }
    private static let cleanOnceCleaner = TranslationCheck.Cleaner(
        source: String(repeating: "The insurer shall settle the claim within seven days. ", count: 55))

    // MARK: - 计时

    private static func elapsed(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
    }

    private static func ms(_ work: @autoclosure () -> Int) -> Double {
        let start = DispatchTime.now()
        _ = work()
        return elapsed(since: start)
    }

    private static func median(rounds: Int, _ work: () async -> Double) async -> Double {
        var times: [Double] = []
        for _ in 0..<rounds { times.append(await work()) }
        return times.sorted()[times.count / 2]
    }

    private static func report(_ name: String, _ value: Double, unit: String = "ms") {
        print(String(format: "bench %@ %.3f %@", name, value, unit))
    }

    // MARK: - 造数据

    /// 固定种子的伪随机数，每次造出的数据一样。
    private struct Seeded {
        var state: UInt64
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(bound))
        }
    }

    private static let words = """
    claim policy insurer premium deductible coverage underwriting actuarial reinsurance liability exclusion endorsement \
    beneficiary settlement adjuster subrogation indemnity rider annuity broker renewal lapse surrender rollout deploy \
    rollback incident latency throughput regression migration tenant compliance audit regulator mandate disclosure \
    quarterly forecast revenue margin budget headcount roadmap milestone stakeholder escalation mitigation dependency \
    redundant mitigate leverage streamline consolidate reconcile deprecate provision allocate benchmark threshold
    """.split(separator: " ").map(String.init)

    private static func phrase(_ rng: inout Seeded, _ count: Int) -> String {
        (0..<count).map { _ in words[rng.next(words.count)] }.joined(separator: " ")
    }

    /// 200 次翻译：一半单词（多数查过）、三成句子、两成整段。
    static func inputs() -> [String] {
        var rng = Seeded(state: 42)
        return (0..<200).map { index in
            switch index % 10 {
            case 0..<5: return index % 3 == 0 ? "term\(rng.next(2000))" : words[rng.next(words.count)]
            case 5..<8: return phrase(&rng, 14).capitalized + "."
            default: return (0..<6).map { _ in phrase(&rng, 18).capitalized + "." }.joined(separator: " ")
            }
        }
    }

    private struct SavedKnowledge: Codable {
        var documents: [KnowledgeDocument]
        var chunks: [KnowledgeChunk]
        var glossary: String
    }

    private static func seed(in dir: URL) {
        var rng = Seeded(state: 7)
        let encoder = JSONEncoder()
        let now = Date()
        let history = (0..<2000).map { index in
            HistoryEntry(text: "term\(index)", translation: "释义 \(index)：" + phrase(&rng, 20), count: 1 + rng.next(4),
                         firstAt: now.addingTimeInterval(-Double(index) * 3600), lastAt: now.addingTimeInterval(-Double(index) * 600),
                         context: phrase(&rng, 16), origin: "Safari：Quarterly report")
        }
        try? encoder.encode(history).write(to: dir.appendingPathComponent("history.json"))
        let vocabulary = (0..<2000).map { index in
            VocabEntry(text: index % 2 == 0 ? "term\(index)" : "word\(index)", translation: phrase(&rng, 12), context: phrase(&rng, 16))
        }
        try? encoder.encode(vocabulary).write(to: dir.appendingPathComponent("vocabulary.json"))
        var documents: [KnowledgeDocument] = []
        var chunks: [KnowledgeChunk] = []
        for index in 0..<60 {
            let doc = KnowledgeDocument(name: "资料 \(index).pdf", charCount: 3500, chunkCount: 5)
            documents.append(doc)
            for _ in 0..<5 {
                let text = (0..<8).map { _ in phrase(&rng, 14).capitalized + "." }.joined(separator: " ")
                chunks.append(KnowledgeChunk(docID: doc.id, text: text + " 理赔需要在三十天内提交材料。"))
            }
        }
        let glossary = (0..<1000).map { "term\($0 * 2) = 术语\($0)" }.joined(separator: "\n")
        try? encoder.encode(SavedKnowledge(documents: documents, chunks: chunks, glossary: glossary))
            .write(to: dir.appendingPathComponent("knowledge.json"))
    }
}
