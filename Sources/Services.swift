import Combine
import Foundation

struct ServiceConfig: Codable, Identifiable, Equatable {
    static let defaultCommand = "pnpm dev"
    static let commonCommands = [defaultCommand, "npm run dev", "npm start", "yarn dev", "bun run dev"]
    static let javaCommands = [
        "java -jar app.jar",
        "java -Xms256m -Xmx512m -jar app.jar",
        "java -jar app.jar --spring.profiles.active=dev",
        "./mvnw spring-boot:run",
        "mvn spring-boot:run",
        "./gradlew bootRun",
        "gradle bootRun"
    ]

    var id = UUID()
    var name = ""
    var directory = ""
    var command = defaultCommand
    var groupID: UUID?
    var readiness: Readiness?
    var groupKey: UUID { groupID ?? ServiceGroup.ungrouped.id }

    /// 用户在就绪条件中显式确认的本地端口/地址，优先级高于日志猜测
    var explicitAddress: URL? {
        guard let check = readiness else { return nil }
        switch check.kind {
        case .http:
            return Readiness.localURL(check.value)
        case .port:
            guard let port = Int(check.value), (1...65535).contains(port) else { return nil }
            return URL(string: "http://localhost:\(port)/")
        default:
            return nil
        }
    }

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
        if name.isEmpty || directory.isEmpty || command.isEmpty {
            return L("请填写服务名称、项目目录和启动命令", "Please fill in the service name, directory, and command")
        }
        var folder: ObjCBool = false
        if !directory.hasPrefix("/") || !FileManager.default.fileExists(atPath: directory, isDirectory: &folder) || !folder.boolValue {
            return L("找不到项目目录，请重新选择", "Project directory not found. Please select again.")
        }
        if let issue = readiness?.issue { return issue }
        for other in others where other.id != id {
            if name.caseInsensitiveCompare(other.name) == .orderedSame {
                return L("服务名称已存在", "A service with this name already exists")
            }
            if URL(fileURLWithPath: directory).standardizedFileURL == URL(fileURLWithPath: other.directory).standardizedFileURL
                && command == other.command {
                return L("相同目录和启动命令已添加", "A service with the same directory and command already exists")
            }
        }
        return nil
    }
}

enum ProjectDetector {
    struct JarSelection: Equatable {
        let directory: String
        let command: String
        let suggestedName: String
    }

    static func importJar(_ fileURL: URL) -> JarSelection {
        let file = fileURL.standardizedFileURL
        let parent = file.deletingLastPathComponent()
        let manager = FileManager.default
        let directoryURL: URL
        let relativeJar: String

        if parent.lastPathComponent == "target",
           manager.fileExists(atPath: parent.deletingLastPathComponent().appendingPathComponent("pom.xml").path) {
            directoryURL = parent.deletingLastPathComponent()
            relativeJar = "target/" + file.lastPathComponent
        } else if parent.lastPathComponent == "libs",
                  parent.deletingLastPathComponent().lastPathComponent == "build",
                  (manager.fileExists(atPath: parent.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build.gradle").path)
                   || manager.fileExists(atPath: parent.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build.gradle.kts").path)) {
            directoryURL = parent.deletingLastPathComponent().deletingLastPathComponent()
            relativeJar = "build/libs/" + file.lastPathComponent
        } else {
            directoryURL = parent
            relativeJar = file.lastPathComponent
        }

        let stem = file.deletingPathExtension().lastPathComponent
        let cleaned = stem.replacingOccurrences(of: #"-\d+(?:\.\d+)*(?:[-._][A-Za-z0-9]+)*$"#, with: "", options: .regularExpression)
        let suggestedName = cleaned.isEmpty ? stem : cleaned
        return JarSelection(
            directory: directoryURL.path,
            command: "java -jar " + shellArgument(relativeJar),
            suggestedName: suggestedName
        )
    }

    static func detectCommands(in directory: String) -> [String] {
        let trimmed = directory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let root = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath, isDirectory: true)
        let manager = FileManager.default
        var isDir: ObjCBool = false
        guard manager.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else { return [] }

        var commands = [String]()
        func add(_ command: String) {
            if !commands.contains(command) { commands.append(command) }
        }

        // 1. 扫描可直接运行的 JAR（根目录、Maven target/、Gradle build/libs/）
        let jarLocations: [(folder: URL, prefix: String)] = [
            (root, ""),
            (root.appendingPathComponent("target", isDirectory: true), "target/"),
            (root.appendingPathComponent("build/libs", isDirectory: true), "build/libs/")
        ]
        for location in jarLocations {
            for name in runnableJars(in: location.folder) {
                add("java -jar " + shellArgument(location.prefix + name))
            }
        }

        // 2. Maven / Gradle 项目
        if manager.fileExists(atPath: root.appendingPathComponent("pom.xml").path) {
            if manager.fileExists(atPath: root.appendingPathComponent("mvnw").path) {
                add("./mvnw spring-boot:run")
            }
            add("mvn spring-boot:run")
        }
        if manager.fileExists(atPath: root.appendingPathComponent("build.gradle").path)
            || manager.fileExists(atPath: root.appendingPathComponent("build.gradle.kts").path) {
            if manager.fileExists(atPath: root.appendingPathComponent("gradlew").path) {
                add("./gradlew bootRun")
            }
            add("gradle bootRun")
        }

        // 3. 前端 / Node.js 项目
        if manager.fileExists(atPath: root.appendingPathComponent("package.json").path) {
            if manager.fileExists(atPath: root.appendingPathComponent("pnpm-lock.yaml").path) {
                add("pnpm dev")
            } else if manager.fileExists(atPath: root.appendingPathComponent("yarn.lock").path) {
                add("yarn dev")
            } else if manager.fileExists(atPath: root.appendingPathComponent("bun.lock").path)
                        || manager.fileExists(atPath: root.appendingPathComponent("bun.lockb").path) {
                add("bun run dev")
            } else if manager.fileExists(atPath: root.appendingPathComponent("package-lock.json").path) {
                add("npm run dev")
            } else {
                add("pnpm dev")
                add("npm run dev")
            }
        }

        return commands
    }

    private static func runnableJars(in folder: URL) -> [String] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        let ignoredSuffixes = ["-sources.jar", "-javadoc.jar", "-tests.jar", "-plain.jar"]
        let candidates = items.filter { url in
            let name = url.lastPathComponent.lowercased()
            guard name.hasSuffix(".jar") else { return false }
            if ignoredSuffixes.contains(where: { name.hasSuffix($0) }) { return false }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            return values?.isRegularFile == true
        }
        return candidates
            .sorted { lhs, rhs in
                let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if lDate != rDate { return lDate > rDate }
                return lhs.lastPathComponent < rhs.lastPathComponent
            }
            .prefix(5)
            .map(\.lastPathComponent)
    }

    static func shellArgument(_ value: String) -> String {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._/-:")
        if !value.isEmpty && value.unicodeScalars.allSatisfy({ safe.contains($0) }) {
            return value
        }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

enum Phase: String {
    case stopped = "已停止"
    case starting = "启动中"
    case running = "运行中"
    case stopping = "停止中"
    case failed = "运行失败"

    var title: String {
        switch self {
        case .stopped: return L("已停止", "Stopped")
        case .starting: return L("启动中", "Starting")
        case .running: return L("运行中", "Running")
        case .stopping: return L("停止中", "Stopping")
        case .failed: return L("运行失败", "Failed")
        }
    }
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
    var sequentialWaiting = false
    private(set) var startedAt: TimeInterval = 0
    private(set) var keywordSeen = false
    private var keywordTail = ""
    private var startupCompletedLog = false
    private var lastOutputAt: TimeInterval = 0
    private var probe: LocalProbe?
    private var process: Command?
    private var restartRequested = false
    private var partialLine = ""
    private var pendingEscape = ""
    private static let addressPattern = try! NSRegularExpression(
        pattern: #"https?://(?:localhost|127\.0\.0\.1|\[::1\]|0\.0\.0\.0):[0-9]{1,5}(?:/[^\s]*)?"#
    )
    private static let javaServerPattern = try! NSRegularExpression(
        pattern: #"(?:Tomcat|Undertow|Jetty) started on port(?:\(s\))?:?\s+([0-9]{1,5})\s+\((https?)(?:/[0-9.]+)?\)(?:.*?with context path '([^']*)')?"#
    )

    init(_ config: ServiceConfig) { self.config = config }

    func start() {
        guard !active else { return }
        clear()
        probe?.cancel()
        probe = nil
        keywordSeen = false
        keywordTail = ""
        startupCompletedLog = false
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
            lastOutputAt = startedAt
            phase = .starting
            address = config.explicitAddress
        } catch {
            phase = .failed
            append(L("\n启动失败　\(error.localizedDescription)\n请检查项目目录和启动命令。\n",
                     "\nFailed to start: \(error.localizedDescription)\nPlease check the project directory and command.\n"))
        }
    }

    func markReady() {
        guard phase == .starting || phase == .running else { return }
        ready = true
        phase = .running
        probe?.cancel()
        probe = nil
    }

    func stop(restart: Bool = false) {
        restartRequested = restart
        guard let process, phase != .stopping else { return }
        probe?.cancel()
        probe = nil
        sequentialWaiting = false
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
        if let code {
            let wasStopped = phase == .stopping
            probe?.cancel()
            probe = nil
            sequentialWaiting = false
            self.process = nil
            ready = false
            address = nil
            phase = wasStopped || code == 0 ? .stopped : .failed
            append(wasStopped
                   ? L("\n服务已停止\n", "\nService stopped\n")
                   : L("\n进程已退出，退出码 \(code)\n", "\nProcess exited with code \(code)\n"))
            if restartRequested {
                restartRequested = false
                start()
            }
            return
        }
        if phase == .starting {
            pollReadiness(now: ProcessInfo.processInfo.systemUptime)
        }
    }

    func pollReadiness(now: TimeInterval) {
        guard active, phase == .starting || (sequentialWaiting && !ready) else { return }
        let check = config.readiness ?? Readiness()
        switch check.kind {
        case .keyword:
            if keywordSeen { markReady() }
        case .process:
            if now - startedAt >= 1 { markReady() }
        case .http, .port:
            if probe == nil { probe = LocalProbe() }
            probe?.poll(check, address: address, now: now)
            if probe?.succeeded == true { markReady() }
        case .automatic:
            if address != nil {
                if probe == nil { probe = LocalProbe() }
                probe?.poll(check, address: address, now: now)
                if probe?.succeeded == true {
                    markReady()
                } else if !sequentialWaiting && (probe?.responded == true || startupCompletedLog) {
                    // 非顺序等待时，若 HTTP 服务已响应（如 API 根路径返回 401/404）或已输出启动完成日志，转为运行中
                    phase = .running
                    probe?.cancel()
                    probe = nil
                }
            } else if !sequentialWaiting && (startupCompletedLog || (now - startedAt >= 2 && now - lastOutputAt >= 4)) {
                // 非 HTTP 类命令行服务无本地地址，输出稳定后转为运行中，避免长期停留在启动中
                phase = .running
            }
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
        lastOutputAt = ProcessInfo.processInfo.systemUptime
        append(text)

        // 只匹配进程输出，避免把启动命令中出现的关键字当作就绪信号
        if let check = config.readiness, check.kind == .keyword, !keywordSeen {
            let candidate = keywordTail + text
            keywordSeen = candidate.contains(check.value)
            keywordTail = keywordSeen ? "" : String(candidate.suffix(max(0, check.value.count - 1)))
        }

        // 从服务输出中读取实际监听的本地地址（若用户已手动指定端口或 HTTP 地址，则以用户配置为最高优先级）
        let lines = (partialLine + text).components(separatedBy: "\n")
        partialLine = String((lines.last ?? "").suffix(2048))
        for line in lines.dropLast() {
            if !startupCompletedLog,
               line.contains("ready in") || (line.contains("Started ") && line.contains(" seconds")) {
                startupCompletedLog = true
            }
            guard config.explicitAddress == nil else { continue }
            if line.contains("http") && (address == nil || line.contains("Local:")) {
                if let match = Self.addressPattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let range = Range(match.range, in: line),
                   let url = URL(string: line[range].replacingOccurrences(of: "0.0.0.0:", with: "localhost:")),
                   let port = url.port, (1...65535).contains(port) {
                    address = url
                    continue
                }
            }
            if address == nil, line.contains("started on port"),
               let match = Self.javaServerPattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let portRange = Range(match.range(at: 1), in: line),
               let schemeRange = Range(match.range(at: 2), in: line),
               let port = Int(line[portRange]), (1...65535).contains(port) {
                let rawPath: String
                if match.range(at: 3).location != NSNotFound, let pathRange = Range(match.range(at: 3), in: line) {
                    rawPath = String(line[pathRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    rawPath = ""
                }
                let path = rawPath.isEmpty ? "/" : (rawPath.hasPrefix("/") ? rawPath : "/" + rawPath)
                if let url = URL(string: "\(line[schemeRange])://localhost:\(port)\(path)") {
                    address = url
                }
            }
        }
    }

    private func append(_ text: String) {
        log += text
        if log.utf8.count > 512 * 1024 {
            let tail = String(decoding: log.utf8.suffix(384 * 1024), as: UTF8.self)
            let cut = tail.firstIndex(of: "\n").flatMap { tail.distance(from: tail.startIndex, to: $0) < 4096 ? tail.index(after: $0) : nil }
            log = L("… 较早的输出已省略 …\n", "… Earlier output omitted …\n") + tail[(cut ?? tail.startIndex)...]
        }
    }
}
