import Foundation

/// 客户端日志：写到 `~/Library/Logs/Fanyi/fanyi.log`，重启后还在，出问题时用来查原因。
/// 只留在本机，不上传。只记状态（做了哪一步、字数、App 名、耗时、报错），不记原文、译文和密钥。
/// 单个文件超过 1 MB 就改名成 fanyi.1.log 重新开始，所以最多占 2 MB。
///
/// 评测、自测、演示这些开发用的运行不写（免得弄脏真实日志），除非用 `FANYI_LOG_DIR` 指到别的目录。
enum FileLog {
    static let maxBytes: UInt64 = 1_000_000

    static let directory: URL? = {
        let env = ProcessInfo.processInfo.environment
        if let custom = env["FANYI_LOG_DIR"] { return URL(fileURLWithPath: custom) }
        guard !FanyiApp.hasDevEnvironment else { return nil }
        return FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Logs/Fanyi")
    }()

    private static let queue = DispatchQueue(label: "com.local.fanyi.filelog", qos: .utility)
    private static var handle: FileHandle?
    private static var size: UInt64 = 0
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// 可以在任何线程调用；写盘在后台串行队列上做。
    static func write(_ message: String, category: DiagnosticsLog.Category, level: DiagnosticsLog.Level = .info) {
        guard directory != nil else { return }
        let now = Date()
        queue.async {
            let line = "\(formatter.string(from: now)) [\(category.rawValue)] \(level.tag)\(message.replacingOccurrences(of: "\n", with: " ⏎ "))\n"
            append(Data(line.utf8))
        }
    }

    /// 等排队的日志都写完（退出前调用）。
    static func flush() {
        queue.sync { try? handle?.synchronize() }
    }

    private static func append(_ data: Data) {
        guard let directory else { return }
        let fm = FileManager.default
        let fileURL = directory.appendingPathComponent("fanyi.log")
        if handle != nil, size + UInt64(data.count) > maxBytes {
            try? handle?.close()
            handle = nil
            let old = directory.appendingPathComponent("fanyi.1.log")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: fileURL, to: old)
        }
        if handle == nil {
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: fileURL.path) { fm.createFile(atPath: fileURL.path, contents: nil) }
            handle = try? FileHandle(forWritingTo: fileURL)
            size = (try? handle?.seekToEnd()) ?? 0
        }
        guard let handle else { return }
        do {
            try handle.write(contentsOf: data)
            size += UInt64(data.count)
        } catch {
            // 文件被删、磁盘满：丢掉这一条，下次重新打开
            try? handle.close()
            self.handle = nil
        }
    }
}

/// 记录每次启动和退出；上次没正常退出（闪退、被强制结束、断电）时在日志里写明，并指出系统生成的崩溃报告。
enum SessionLog {
    private static var markerURL: URL? { FileLog.directory?.appendingPathComponent("running") }

    @MainActor
    static func begin() {
        guard let markerURL else { return }
        let fm = FileManager.default
        FileLog.write("──────── 启动：翻译神器 \(Updater.shared.versionDescription)，macOS \(ProcessInfo.processInfo.operatingSystemVersionString)，进程 \(ProcessInfo.processInfo.processIdentifier)",
                      category: .app)
        if let started = (try? fm.attributesOfItem(atPath: markerURL.path))?[.modificationDate] as? Date {
            let reports = CrashReports.find(since: started).map(\.lastPathComponent)
            let detail = reports.isEmpty
                ? "没找到对应的崩溃报告，可能是被强制结束、关机或断电"
                : "崩溃报告：" + reports.map { "~/Library/Logs/DiagnosticReports/\($0)" }.joined(separator: "、")
            FileLog.write("上次（\(started.formatted(date: .numeric, time: .standard)) 启动的那次）没有正常退出。\(detail)",
                          category: .app, level: .error)
        }
        try? fm.createDirectory(at: markerURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data().write(to: markerURL)
    }

    static func end() {
        guard let markerURL else { return }
        try? FileManager.default.removeItem(at: markerURL)
        FileLog.write("正常退出", category: .app)
        FileLog.flush()
    }
}

/// 系统给翻译神器留的崩溃报告（~/Library/Logs/DiagnosticReports/Fanyi-*）。本机日志和闪退报告共用。
enum CrashReports {
    static let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")

    /// 某个时间以后生成的，按文件名（即时间）从早到晚。
    nonisolated static func find(in directory: URL = directory, since date: Date) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { url in
            guard url.lastPathComponent.hasPrefix("Fanyi"),
                  let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { return false }
            return modified > date
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

/// 主线程卡住检测：后台每 5 秒让主线程应一声，下一次还没应（卡了 5 秒以上）就记一条（恢复后记卡了多久）。
/// 用来区分「闪退」和「卡死」：快捷键没反应、小图标不出来时，看日志里有没有这一条。
final class MainThreadWatchdog {
    static let shared = MainThreadWatchdog()
    private let queue = DispatchQueue(label: "com.local.fanyi.watchdog", qos: .utility)
    private var timer: DispatchSourceTimer?
    /// 问主线程的时刻（开机后的秒数，不含睡眠，免得合盖一夜被算成卡住）
    private var pending: TimeInterval?
    private var reported = false

    func start() {
        guard timer == nil, FileLog.directory != nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        // 间隔放宽、允许系统把唤醒合并：常驻后台的 App，不值得为这个多耗电
        timer.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
    }

    private func tick() {
        if let pending {
            if !reported, ProcessInfo.processInfo.systemUptime - pending > 4 {
                reported = true
                FileLog.write("主线程卡住超过 5 秒（界面和快捷键此时没反应）", category: .app, level: .warning)
            }
            return
        }
        let asked = ProcessInfo.processInfo.systemUptime
        pending = asked
        DispatchQueue.main.async { [weak self] in
            self?.queue.async {
                guard let self else { return }
                if self.reported {
                    FileLog.write(String(format: "主线程恢复，这次卡了约 %.0f 秒", ProcessInfo.processInfo.systemUptime - asked), category: .app, level: .warning)
                }
                self.pending = nil
                self.reported = false
            }
        }
    }
}
