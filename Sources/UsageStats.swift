import Foundation

/// 匿名使用统计和闪退报告（2026-12-10，照 VoiceWriter 的做法）。默认开，设置 → 通用 → 隐私 可以关，关了两样都不发。
///
/// - 每天一条：用过翻译或改写的那天过完以后，发日期、版本、macOS 大版本、翻译服务种类、
///   翻译和改写各成功 / 失败几次、近 7 天用了几天。
/// - 闪退报告：系统给翻译神器留了崩溃报告（~/Library/Logs/DiagnosticReports/Fanyi-*.ips）时，
///   下次启动发版本、系统版本、异常类型、出错线程的调用栈（自己的代码只有地址偏移，系统库带函数名）。
///
/// 都不含原文、译文、API Key、文件路径、设备编号，服务器也不存 IP：同一台 Mac 发的两条对不上。
/// 发到 `fanyi-updates.pages.dev`（和更新检查计数同一个服务，代码在 cloudflare/），发不出去下次再试，不影响使用。
@MainActor
final class UsageStats {
    static let shared = UsageStats()

    static let enabledKey = "usageStatsEnabled"
    static let daysKey = "usageStats.days"
    static let lastSentDayKey = "usageStats.lastSentDay"
    static let sentCrashesKey = "usageStats.sentCrashes"
    /// 第一次开始统计的时间：只发这以后的闪退，升级前的旧报告不发。
    static let sinceKey = "usageStats.since"
    nonisolated static let api = URL(string: "https://fanyi-updates.pages.dev/api/")!
    nonisolated private static let session = URLSession(configuration: .ephemeral)
    /// 本机留几天的计数（够算近 7 天、补发一周）。
    private static let keepDays = 14
    /// 只发最近这么多天的崩溃报告，一次启动最多发几份。
    nonisolated private static let crashMaxAge: TimeInterval = 30 * 86400
    nonisolated static let crashMaxPerRun = 3

    enum Event { case translated, translateFailed, polished, polishFailed }

    /// 发送结果：收下了；被拒（400 / 413 / 422：内容不合格，重发也没用，当作已发）；没发出去（断网、其余错误，下次再试）。
    enum Delivery { case accepted, rejected, retryLater }

    struct DayCount: Codable, Equatable {
        var translated = 0
        var translateFailed = 0
        var polished = 0
        var polishFailed = 0
        /// 那天最后用的服务种类（不是发送时的）
        var service: String?
        var used: Bool { translated + translateFailed + polished + polishFailed > 0 }
    }

    struct Report: Codable, Equatable {
        let v: Int
        let day: String
        let version: String
        let os: Int
        let service: String
        let translated: Int
        let translateFailed: Int
        let polished: Int
        let polishFailed: Int
        let active7: Int
    }

    struct Crash: Codable, Equatable {
        let v: Int
        let version: String
        let build: String
        let os: String
        let type: String
        let signal: String
        let uuid: String
        let frames: [String]
    }

    private let defaults: UserDefaults
    /// 发一条；测试里替换掉。
    var post: (_ path: String, _ body: Data) async -> Delivery = UsageStats.send
    var now: () -> Date = Date.init
    /// 崩溃报告所在目录；测试里换成临时目录。
    var crashDirectory = CrashReports.directory
    /// 评测、自测、演示这些开发用的运行（真实设置域）不记也不发；自测自己建的实例照常。
    private let isDevInstance: Bool
    private var sending = false
    private var timer: Timer?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isDevInstance = defaults === UserDefaults.standard && FanyiApp.hasDevEnvironment
    }

    var isEnabled: Bool { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }

    // MARK: - 计数

    /// 开关关着时不记，所以关着期间的日子打开后也不会补发。
    func note(_ event: Event) {
        guard !isDevInstance, isEnabled else { return }
        var days = loadDays()
        let today = Self.dayString(now())
        var count = days[today] ?? DayCount()
        switch event {
        case .translated: count.translated += 1
        case .translateFailed: count.translateFailed += 1
        case .polished: count.polished += 1
        case .polishFailed: count.polishFailed += 1
        }
        count.service = Settings.provider.rawValue
        days[today] = count
        if days.count > Self.keepDays {
            let keep = Set(days.keys.sorted().suffix(Self.keepDays))
            days = days.filter { keep.contains($0.key) }
        }
        if let data = try? JSONEncoder().encode(days) { defaults.set(data, forKey: Self.daysKey) }
    }

    func loadDays() -> [String: DayCount] {
        guard let data = defaults.data(forKey: Self.daysKey) else { return [:] }
        return (try? JSONDecoder().decode([String: DayCount].self, from: data)) ?? [:]
    }

    // MARK: - 每天一条

    /// 还没发的、已经过完的、用过的日子，从早到晚。开关关着时为空。
    func pendingReports() -> [Report] {
        guard isEnabled else { return [] }
        let days = loadDays()
        let today = Self.dayString(now())
        let lastSent = defaults.string(forKey: Self.lastSentDayKey) ?? ""
        return days.keys.sorted()
            .filter { $0 < today && $0 > lastSent && days[$0]?.used == true }
            .map { day in
                let count = days[day] ?? DayCount()
                return Report(v: 1, day: day, version: Self.appVersion, os: Self.osMajor,
                              service: count.service ?? Settings.provider.rawValue,
                              translated: count.translated, translateFailed: count.translateFailed,
                              polished: count.polished, polishFailed: count.polishFailed,
                              active7: Self.activeDays(endingOn: day, in: days))
            }
    }

    // MARK: - 闪退报告

    /// 还没发过的崩溃报告（开始统计以后、最近 30 天），从早到晚；limit 为 nil 时只列文件名不解析。
    /// 读文件、解析放在后台做；解析不了的返回 nil，照样记为已发，免得每次都重读。
    func pendingCrashes(limit: Int? = crashMaxPerRun) async -> [(name: String, crash: Crash?)] {
        let sent = Set(defaults.stringArray(forKey: Self.sentCrashesKey) ?? [])
        let started = defaults.object(forKey: Self.sinceKey) as? Date ?? now()
        let since = max(started, now().addingTimeInterval(-Self.crashMaxAge))
        let directory = crashDirectory
        return await Task.detached(priority: .utility) {
            let files = CrashReports.find(in: directory, since: since)
                .filter { $0.pathExtension == "ips" && !sent.contains($0.lastPathComponent) }
            guard let limit else { return files.map { ($0.lastPathComponent, nil) } }
            return files.prefix(limit).map { url in
                (url.lastPathComponent, (try? Data(contentsOf: url)).flatMap(Self.parseCrash))
            }
        }.value
    }

    /// 开关从关变开时调用：已有的崩溃报告都是关着期间的，不发。
    func skipExistingCrashes() async {
        for (name, _) in await pendingCrashes(limit: nil) { markCrashSent(name) }
    }

    private func markCrashSent(_ name: String) {
        let sent = (defaults.stringArray(forKey: Self.sentCrashesKey) ?? []) + [name]
        defaults.set(Array(sent.suffix(50)), forKey: Self.sentCrashesKey)
    }

    /// 从系统的崩溃报告（.ips：第一行是 JSON 头，后面是一整段 JSON）里取出要发的几项。
    /// 只取函数地址和系统库函数名，不取文件路径、线程以外的内容。
    nonisolated static func parseCrash(_ data: Data) -> Crash? {
        guard let newline = data.firstIndex(of: UInt8(ascii: "\n")),
              let header = try? JSONSerialization.jsonObject(with: data[..<newline]) as? [String: Any],
              let body = try? JSONSerialization.jsonObject(with: data[data.index(after: newline)...]) as? [String: Any]
        else { return nil }
        let exception = body["exception"] as? [String: Any] ?? [:]
        let images = (body["usedImages"] as? [[String: Any]] ?? []).map { $0["name"] as? String ?? "?" }
        var frames: [String] = []
        if let threads = body["threads"] as? [[String: Any]], let faulting = body["faultingThread"] as? Int,
           threads.indices.contains(faulting) {
            for frame in (threads[faulting]["frames"] as? [[String: Any]] ?? []).prefix(40) {
                let index = frame["imageIndex"] as? Int ?? -1
                let image = images.indices.contains(index) ? images[index] : "?"
                if let symbol = frame["symbol"] as? String, image != "Fanyi" {
                    // 系统库的 C++ 模板名可能很长；服务器每帧最多收 300 字、不收“/”
                    let name = String(symbol.replacingOccurrences(of: "/", with: "|").prefix(240))
                    frames.append("\(image.replacingOccurrences(of: "/", with: "|")) \(name) + \(frame["symbolLocation"] as? Int ?? 0)")
                } else {
                    frames.append("\(image) +0x\(String(frame["imageOffset"] as? Int ?? 0, radix: 16))")
                }
            }
        }
        func text(_ value: Any?, _ limit: Int = 80) -> String { String((value as? String ?? "").prefix(limit)) }
        return Crash(v: 1, version: text(header["app_version"], 16),
                     build: text(header["build_version"], 16), os: text(header["os_version"]),
                     type: text(exception["type"]), signal: text(exception["signal"]),
                     uuid: text(header["slice_uuid"], 40), frames: frames)
    }

    // MARK: - 发送

    /// 发还没发的：先崩溃报告，再每天一条。服务器收下或明确拒收才记为已发，没发出去的下次再试。
    /// 开关关着时什么都不发，并把这期间的崩溃报告记为已发（打开后不补发）。
    func flush() async {
        guard !sending else { return }
        sending = true
        defer { sending = false }
        if defaults.object(forKey: Self.sinceKey) == nil { defaults.set(now(), forKey: Self.sinceKey) }
        guard isEnabled else {
            await skipExistingCrashes()
            return
        }
        let encoder = JSONEncoder()
        for (name, crash) in await pendingCrashes() {
            if let crash, let body = try? encoder.encode(crash), await post("crash", body) == .retryLater { break }
            markCrashSent(name)
        }
        for report in pendingReports() {
            guard let body = try? encoder.encode(report), await post("usage", body) != .retryLater else { return }
            defaults.set(report.day, forKey: Self.lastSentDayKey)
        }
    }

    /// 启动 30 秒后发一次（不和启动抢资源），之后每 6 小时一次。开发用的运行不发。
    func start() {
        guard !isDevInstance, timer == nil else { return }
        Task {
            try? await Task.sleep(for: .seconds(30))
            await flush()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in await UsageStats.shared.flush() }
        }
    }

    // MARK: - 小工具

    static func activeDays(endingOn day: String, in days: [String: DayCount]) -> Int {
        guard let end = dayFormatter.date(from: day) else { return 0 }
        return (0..<7).filter { offset in
            guard let date = Calendar(identifier: .gregorian).date(byAdding: .day, value: -offset, to: end) else { return false }
            return days[dayString(date)]?.used == true
        }.count
    }

    /// 本地日期：“昨天”指用户自己的昨天。
    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayString(_ date: Date) -> String { dayFormatter.string(from: date) }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    }

    static var osMajor: Int { ProcessInfo.processInfo.operatingSystemVersion.majorVersion }

    nonisolated private static func send(_ path: String, _ body: Data) async -> Delivery {
        var request = URLRequest(url: api.appendingPathComponent(path), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        guard let (_, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return .retryLater }
        switch status {
        case 200..<300: return .accepted
        case 400, 413, 422: return .rejected
        default: return .retryLater
        }
    }
}
