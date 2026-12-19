import AppKit

/// `fanyi` 命令行：同一个 App 程序带 `--cli` 启动时不开菜单栏图标、不注册快捷键，翻完打印结果就退出。
/// 设置 → 通用 →「安装 fanyi 命令」会在 PATH 里放一个小脚本，转给这个程序。
///
///     fanyi 这个需求下周上线                 翻译（按语言对自动决定方向）
///     fanyi translate --to id "Hello"       指定译成哪种语言
///     pbpaste | fanyi polish                改写成地道英文
///     fanyi polish --action weekly 本周上线了理赔改版
///     fanyi doc 合同.pdf                    整篇文档双语对照，写到同目录的 合同.zh-Hans.md
///     fanyi doc report.docx --to zh-Hans -o 报告.docx --only-translation
///     fanyi actions                         列出改写动作
enum CommandLineTool {
    static let marker = "--cli"

    static var isActive: Bool { CommandLine.arguments.dropFirst().first == marker }

    enum Command: Equatable {
        case translate
        case polish
        case document
        case actions
        case help
        case version
    }

    struct Invocation: Equatable {
        var command: Command = .translate
        var text = ""
        var target: Language?
        var action: String?
        var output: String?
        var translationOnly = false
        var unifyTerms = true
    }

    struct UsageError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// 解析 `--cli` 之后的参数（自测也用）。
    static func parse(_ args: [String]) throws -> Invocation {
        var invocation = Invocation()
        var rest = args[...]
        if let first = rest.first {
            switch first {
            case "translate", "t": invocation.command = .translate; rest = rest.dropFirst()
            case "polish", "p", "rewrite": invocation.command = .polish; rest = rest.dropFirst()
            case "doc", "document", "d": invocation.command = .document; rest = rest.dropFirst()
            case "actions": invocation.command = .actions; rest = rest.dropFirst()
            case "help", "-h", "--help": invocation.command = .help; rest = rest.dropFirst()
            case "version", "-v", "--version": invocation.command = .version; rest = rest.dropFirst()
            default: break
            }
        }
        var words: [String] = []
        var literal = false
        while let arg = rest.first {
            rest = rest.dropFirst()
            if literal { words.append(arg); continue }
            func value() throws -> String {
                guard let next = rest.first else { throw UsageError(message: "\(arg) 后面要跟一个值") }
                rest = rest.dropFirst()
                return next
            }
            switch arg {
            case "--":
                literal = true
            case "--to", "-t":
                let code = try value()
                guard let language = Language.find(code) else {
                    throw UsageError(message: "认不出语言「\(code)」。可以用：\(Language.all.map(\.code).joined(separator: " "))")
                }
                invocation.target = language
            case "--action", "-a":
                invocation.action = try value()
            case "--output", "-o":
                invocation.output = try value()
            case "--only-translation", "--translation-only":
                invocation.translationOnly = true
            case "--no-terms":
                invocation.unifyTerms = false
            case "-h", "--help":
                invocation.command = .help
            default:
                if arg.hasPrefix("--") && arg.count > 2 && words.isEmpty {
                    throw UsageError(message: "不认识的选项 \(arg)（要翻译以 -- 开头的文字，先单独写一个 --）")
                }
                words.append(arg)
            }
        }
        invocation.text = words.joined(separator: " ")
        return invocation
    }

    static let usage = """
    翻译神器命令行

    用法：
      fanyi [translate] [--to 语言] [文字]      翻译；不给文字时读标准输入
      fanyi polish [--action 动作] [文字]       改写成地道英文，或执行改写动作（weekly、jira……）
      fanyi doc <文件> [--to 语言] [-o 输出] [--only-translation] [--no-terms]
                                                 整篇文档翻译：PDF、Word、Markdown、纯文本、HTML、RTF
                                                 默认写成中英对照的 Markdown，放在原文件旁边；-o 以 .docx 结尾时写成 Word
      fanyi actions                              列出改写动作
      fanyi help | version

    例子：
      fanyi 这个需求下周上线
      pbpaste | fanyi polish | pbcopy
      fanyi translate --to id "Please submit the claim form by Friday."
      fanyi doc ~/Downloads/POJK.pdf

    用的是设置里的翻译服务、语言对、术语表和资料库（要配置一个大模型服务）。
    """

    /// 在 applicationDidFinishLaunching 里调用；跑完直接退出进程。
    @MainActor
    static func run() {
        setvbuf(stdout, nil, _IOLBF, 0)
        NSApp.setActivationPolicy(.prohibited)
        let args = Array(CommandLine.arguments.dropFirst(2))
        Task { @MainActor in
            exit(await execute(args))
        }
    }

    @MainActor
    static func execute(_ args: [String]) async -> Int32 {
        let invocation: Invocation
        do {
            invocation = try parse(args)
        } catch {
            printError(error.localizedDescription + "\n\n" + usage)
            return 2
        }
        switch invocation.command {
        case .help:
            print(usage)
            return 0
        case .version:
            let info = Bundle.main.infoDictionary ?? [:]
            print("翻译神器 \(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))")
            return 0
        case .actions:
            for action in PolishActionStore.shared.actions {
                print("\(action.id)\t\(action.name)\t→ \(action.output.title)")
            }
            return 0
        case .translate, .polish:
            var text = invocation.text
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text = readStandardInput() }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                printError("没有要处理的文字。\n\n" + usage)
                return 2
            }
            do {
                let output = invocation.command == .translate
                    ? try await Automation.translate(text, to: invocation.target)
                    : try await Automation.polish(text, action: invocation.action)
                print(output)
                return 0
            } catch {
                printError(error.localizedDescription)
                return 1
            }
        case .document:
            return await translateDocument(invocation)
        }
    }

    @MainActor
    private static func translateDocument(_ invocation: Invocation) async -> Int32 {
        let path = (invocation.text as NSString).expandingTildeInPath
        guard !path.isEmpty else {
            printError("要给一个文件，例如：fanyi doc 合同.pdf")
            return 2
        }
        let input = URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        do { try Automation.requireLLM() } catch {
            printError(error.localizedDescription)
            return 1
        }
        let job = DocumentTranslator()
        job.target = invocation.target
        job.unifyTerms = invocation.unifyTerms
        job.layout = invocation.translationOnly ? .translationOnly : .bilingual
        job.open(input.standardizedFileURL)
        if let error = job.errorMessage {
            printError(error)
            return 1
        }
        printError("\(job.fileName)：\(job.segments.count) 段，约 \(job.characterCount) 字")
        job.onProgress = { done, total, status in printError("[\(done)/\(total)] \(status)") }
        await job.translateAll()
        if let error = job.errorMessage, job.completedCount == 0 {
            printError(error)
            return 1
        }
        let target = job.resolvedTarget ?? .chinese
        let outputURL: URL
        if let output = invocation.output {
            outputURL = URL(fileURLWithPath: (output as NSString).expandingTildeInPath,
                            relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
        } else {
            outputURL = input.standardizedFileURL.deletingPathExtension().appendingPathExtension("\(target.code).md")
        }
        do {
            if outputURL.pathExtension.lowercased() == "docx" {
                try job.wordData().write(to: outputURL, options: .atomic)
            } else {
                try job.markdown().write(to: outputURL, atomically: true, encoding: .utf8)
            }
        } catch {
            printError("写文件失败：\(error.localizedDescription)")
            return 1
        }
        let failed = job.failedCount
        printError(failed == 0 ? "完成" : "完成，有 \(failed) 段没翻好（保留了原文）")
        print(outputURL.path)
        return failed == 0 ? 0 : 3
    }

    private static func readStandardInput() -> String {
        guard isatty(FileHandle.standardInput.fileDescriptor) == 0 else { return "" }
        let data = FileHandle.standardInput.readDataToEndOfFile()
        return String(decoding: data, as: UTF8.self)
    }

    static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    // MARK: - 安装 fanyi 命令

    /// 依次试这几个目录，第一个能写的就放进去。~/.local/bin 不在 PATH 里时，设置页会提示怎么加。
    static var installCandidates: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin"),
                home.appendingPathComponent(".local/bin")]
    }

    static func script(executable: String) -> String {
        """
        #!/bin/sh
        # 翻译神器命令行（由 App 的 设置 → 通用 → 安装 fanyi 命令 生成）
        exec "\(executable)" \(marker) "$@"

        """
    }

    struct Installed {
        var url: URL
        /// 放在 ~/.local/bin：终端找不到时要把它加进 PATH
        var needsPath: Bool
    }

    static func install() throws -> Installed {
        guard let executable = Bundle.main.executablePath else { throw UsageError(message: "找不到 App 的程序文件") }
        let fm = FileManager.default
        for dir in installCandidates {
            let isHomeDir = dir.path.hasPrefix(fm.homeDirectoryForCurrentUser.path)
            if isHomeDir { try? fm.createDirectory(at: dir, withIntermediateDirectories: true) }
            guard fm.isWritableFile(atPath: dir.path) else { continue }
            let file = dir.appendingPathComponent("fanyi")
            // 已经有别的 fanyi（不是我们生成的）就不覆盖
            if let existing = try? String(contentsOf: file, encoding: .utf8), !existing.contains("翻译神器命令行") { continue }
            try script(executable: executable).write(to: file, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            return Installed(url: file, needsPath: isHomeDir)
        }
        throw UsageError(message: "没有可以写入的目录（试过 \(installCandidates.map(\.path).joined(separator: "、"))）")
    }

    /// 已经装好的位置（设置页显示用）
    static var installedURL: URL? {
        installCandidates.map { $0.appendingPathComponent("fanyi") }.first {
            (try? String(contentsOf: $0, encoding: .utf8))?.contains("翻译神器命令行") == true
        }
    }
}
