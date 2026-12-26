import Combine
import Foundation

struct ServiceConfig: Codable, Identifiable, Equatable {
    static let defaultCommand = "pnpm dev"
    static let commonCommands = [defaultCommand, "npm run dev", "npm start", "yarn dev", "bun run dev"]

    var id = UUID()
    var name = ""
    var directory = ""
    var command = defaultCommand
    var groupID: UUID?
    var readiness: Readiness?
    var groupKey: UUID { groupID ?? ServiceGroup.ungrouped.id }

    var normalized: Self {
        var copy = self
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let path = directory.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.directory = (path as NSString).expandingTildeInPath
        copy.command = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if var check = copy.readiness {
            check.value = check.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if check.kind == .process { check.value = "" }
            copy.readiness = check.kind == .automatic ? nil : check
        }
        return copy
    }

    func issue(among others: [ServiceConfig]) -> String? {
        if name.isEmpty || directory.isEmpty || command.isEmpty { return "请填写服务名称、项目目录和启动命令" }
        var folder: ObjCBool = false
        if !directory.hasPrefix("/") || !FileManager.default.fileExists(atPath: directory, isDirectory: &folder) || !folder.boolValue {
            return "找不到项目目录，请重新选择"
        }
        if let issue = readiness?.issue { return issue }
        for other in others where other.id != id {
            if name.caseInsensitiveCompare(other.name) == .orderedSame { return "服务名称已存在" }
            if URL(fileURLWithPath: directory).standardizedFileURL == URL(fileURLWithPath: other.directory).standardizedFileURL
                && command == other.command { return "相同目录和启动命令已添加" }
        }
        return nil
    }
}

enum Phase: String {
    case stopped = "已停止"
    case running = "运行中"
    case stopping = "停止中"
    case failed = "运行失败"
}

final class Service: ObservableObject, Identifiable {
    @Published var config: ServiceConfig
    @Published private(set) var log = ""
    @Published private(set) var phase: Phase = .stopped
    @Published private(set) var address: URL?
    @Published var follow = true
    var id: UUID { config.id }
    var pid: pid_t? { process?.pid }
    var active: Bool { process != nil }
    @Published private(set) var ready = false
    private(set) var startedAt: TimeInterval = 0
    private(set) var keywordSeen = false
    private var keywordTail = ""
    private var process: Command?
    private var restartRequested = false
    private var partialLine = ""
    private var pendingEscape = ""
    private static let addressPattern = try! NSRegularExpression(
        pattern: #"https?://(?:localhost|127\.0\.0\.1|\[::1\]|0\.0\.0\.0):[0-9]{1,5}(?:/[^\s]*)?"#
    )

    init(_ config: ServiceConfig) { self.config = config }

    func start() {
        guard !active else { return }
        clear()
        keywordSeen = false
        keywordTail = ""
        ready = false
        follow = true
        address = nil
        append("$ " + config.command + "\n")
        do {
            if let error = config.issue(among: []) {
                throw NSError(domain: "Service", code: 1, userInfo: [NSLocalizedDescriptionKey: error])
            }
            process = try Command(directory: config.directory, command: config.command)
            startedAt = ProcessInfo.processInfo.systemUptime
            phase = .running
        } catch {
            phase = .failed
            append("\n启动失败　\(error.localizedDescription)\n请检查项目目录和启动命令。\n")
        }
    }

    func markReady() {
        if phase == .running { ready = true }
    }

    func stop(restart: Bool = false) {
        restartRequested = restart
        guard let process, phase != .stopping else { return }
        ready = false
        phase = .stopping
        process.stop()
    }

    func clear() {
        log = ""
        partialLine = ""
        pendingEscape = ""
    }

    func poll() {
        guard let process else { return }
        let (output, code) = process.poll()
        if !output.isEmpty { receive(output) }
        guard let code else { return }
        let wasStopped = phase == .stopping
        self.process = nil
        ready = false
        address = nil
        phase = wasStopped || code == 0 ? .stopped : .failed
        append(wasStopped ? "\n服务已停止\n" : "\n进程已退出，退出码 \(code)\n")
        if restartRequested {
            restartRequested = false
            start()
        }
    }

    private func receive(_ output: String) {
        var text = pendingEscape + output
        pendingEscape = ""
        if let escape = text.lastIndex(of: "\u{1b}"), text[escape...].count < 64,
           text[escape...].range(of: #"^\x1B(?:\[[0-9;?]*)?$"#, options: .regularExpression) != nil {
            pendingEscape = String(text[escape...])
            text = String(text[..<escape])
        }
        if text.contains("\u{1b}") {
            text = text.replacingOccurrences(of: #"\x1B(?:\[[0-?]*[ -/]*[@-~]|\][^\x07]*\x07)"#,
                                              with: "", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        append(text)

        // 只匹配进程输出，避免把启动命令中出现的关键字当作就绪信号
        if let check = config.readiness, check.kind == .keyword, !keywordSeen {
            let candidate = keywordTail + text
            keywordSeen = candidate.contains(check.value)
            keywordTail = keywordSeen ? "" : String(candidate.suffix(max(0, check.value.count - 1)))
        }

        // 从服务输出中读取实际监听的本地地址
        let lines = (partialLine + text).components(separatedBy: "\n")
        partialLine = String((lines.last ?? "").suffix(2048))
        for line in lines.dropLast() where line.contains("http") && (address == nil || line.contains("Local:")) {
            if let match = Self.addressPattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let range = Range(match.range, in: line),
               let url = URL(string: line[range].replacingOccurrences(of: "0.0.0.0:", with: "localhost:")),
               let port = url.port, (1...65535).contains(port) {
                address = url
            }
        }
    }

    private func append(_ text: String) {
        log += text
        if log.utf8.count > 512 * 1024 {
            let tail = String(decoding: log.utf8.suffix(384 * 1024), as: UTF8.self)
            let cut = tail.firstIndex(of: "\n").flatMap { tail.distance(from: tail.startIndex, to: $0) < 4096 ? tail.index(after: $0) : nil }
            log = "… 较早的输出已省略 …\n" + tail[(cut ?? tail.startIndex)...]
        }
    }
}
