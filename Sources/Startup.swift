import Foundation
import Network

enum LaunchMode: String, Codable, CaseIterable {
    case concurrent, sequential
    var title: String { self == .sequential ? L("顺序启动", "Sequential") : L("异步启动", "Concurrent") }
}

struct ServiceGroup: Identifiable, Codable, Equatable {
    static let ungrouped = ServiceGroup(id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, name: "未分组")

    var id = UUID()
    var name = ""
    var mode: LaunchMode = .concurrent
    var timeout = 60
    var collapsed = false
    var isUngrouped: Bool { id == Self.ungrouped.id }
    var displayName: String { isUngrouped ? L("未分组", "Ungrouped") : name }
}

struct Readiness: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case automatic, http, port, keyword, process

        var title: String {
            switch self {
            case .automatic: return L("自动识别本地地址", "Auto-detect Local URL")
            case .http: return L("HTTP 健康检查", "HTTP Health Check")
            case .port: return L("本机端口", "Local TCP Port")
            case .keyword: return L("日志关键字", "Log Keyword")
            case .process: return L("进程持续运行", "Process Uptime")
            }
        }

        var help: String {
            switch self {
            case .automatic: return L("从输出中识别本地地址，等待首页返回 HTTP 2xx 或 3xx。",
                                      "Detects a local URL from output and waits for HTTP 2xx/3xx at /.")
            case .http: return L("请求本机健康检查地址，等待 HTTP 2xx 或 3xx。",
                                 "Sends a GET request to the local health URL and waits for HTTP 2xx/3xx.")
            case .port: return L("等待本机 TCP 端口接受连接，请确保端口未被其他程序占用。",
                                 "Waits until the local TCP port accepts connections. Make sure nothing else uses it.")
            case .keyword: return L("在本次启动的实际输出中匹配文字，区分大小写。",
                                    "Matches case-sensitive text in the current process output.")
            case .process: return L("进程持续运行 1 秒后继续，适合没有其他就绪信号的服务。",
                                    "Marks ready after the process stays alive for 1 second.")
            }
        }
    }

    var kind: Kind = .automatic
    var value = ""

    static func localURL(_ text: String) -> URL? {
        guard let url = URL(string: text), let host = url.host?.lowercased(),
              ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.user == nil, url.password == nil, (1...65535).contains(url.port ?? 80) else { return nil }
        return url
    }

    var issue: String? {
        switch kind {
        case .http where Self.localURL(value) == nil:
            return L("请填写本机 HTTP 或 HTTPS 地址，如 http://localhost:8080/health",
                     "Enter a local HTTP/HTTPS URL, e.g. http://localhost:8080/health")
        case .port where !(1...65535).contains(Int(value) ?? 0):
            return L("端口范围为 1–65535", "Port must be between 1 and 65535")
        case .keyword where value.isEmpty:
            return L("请填写能表示服务就绪的日志关键字", "Enter a log keyword that indicates readiness")
        default: return nil
        }
    }
}

/// 本地就绪探测器，供单服务状态检测与顺序启动共用，异步结果由主线程读取
final class LocalProbe: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private var session: URLSession?
    private var connection: NWConnection?
    private var lastAttempt: TimeInterval = -.infinity
    private(set) var succeeded = false
    private(set) var responded = false

    func poll(_ check: Readiness, address: URL?, now: TimeInterval) {
        if succeeded || now - lastAttempt < 0.6 { return }
        if let connection {
            if now - lastAttempt < 1.5 { return }
            connection.cancel()
            self.connection = nil
        }
        guard session == nil else { return }
        if check.kind == .port, let number = UInt16(check.value), let port = NWEndpoint.Port(rawValue: number) {
            lastAttempt = now
            let client = NWConnection(host: "localhost", port: port, using: .tcp)
            connection = client
            client.stateUpdateHandler = { [weak self, weak client] state in
                guard let self, let client, self.connection === client else { return }
                switch state {
                case .ready:
                    self.succeeded = true
                    self.responded = true
                case .failed, .waiting, .cancelled: break
                default: return
                }
                self.cancel()
            }
            client.start(queue: .main)
            return
        }
        let url: URL
        if check.kind == .http {
            guard let endpoint = Readiness.localURL(check.value) else { return }
            url = endpoint
        } else {
            guard let address, let root = URL(string: "/", relativeTo: address)?.absoluteURL,
                  let endpoint = Readiness.localURL(root.absoluteString) else { return }
            url = endpoint
        }
        lastAttempt = now
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = nil
        settings.httpCookieStorage = nil
        settings.urlCredentialStorage = nil
        settings.timeoutIntervalForResource = 2
        let client = URLSession(configuration: settings, delegate: self, delegateQueue: .main)
        session = client
        var request = URLRequest(url: url)
        request.httpMethod = check.kind == .http ? "GET" : "HEAD"
        client.dataTask(with: request).resume()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // 不跟随跳转到其他地址
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if session === self.session, let code = (response as? HTTPURLResponse)?.statusCode {
            if (200..<500).contains(code) { responded = true }
            if (200..<400).contains(code) { succeeded = true }
        }
        completionHandler(.cancel)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if session === self.session { cancel() }
    }

    func cancel() {
        session?.invalidateAndCancel()
        session = nil
        connection?.cancel()
        connection = nil
    }
}

/// 一次按组启动使用固定的服务顺序，重启时先等旧进程组全部退出
final class GroupLaunch {
    let group: ServiceGroup
    let members: [Service]
    private(set) var index = 0
    private(set) var failure: String?
    private(set) var restarting: Bool
    private var startedWaiting: TimeInterval?
    var current: Service? { index < members.count ? members[index] : nil }
    var finished: Bool { current == nil }

    init(group: ServiceGroup, members: [Service], restart: Bool) {
        self.group = group
        self.members = members
        restarting = restart
        if restart { members.forEach { $0.stop() } }
    }

    func cancel() {
        members.forEach { $0.sequentialWaiting = false }
    }

    func resume(skipping: Bool) {
        guard failure != nil else { return }
        current?.sequentialWaiting = false
        failure = nil
        startedWaiting = nil
        if skipping { index += 1 }
    }

    private func pause(_ reason: String) {
        current?.sequentialWaiting = false
        failure = reason
    }

    func advance(now: TimeInterval) {
        guard failure == nil else { return }
        if restarting {
            guard !members.contains(where: \.active) else { return }
            restarting = false
        }
        while let service = current {
            if startedWaiting == nil {
                if service.phase == .stopping {
                    if group.mode == .sequential { return }
                    service.stop(restart: true)
                    index += 1
                    continue
                }
                if !service.active { service.start() }
                if group.mode == .concurrent || service.ready {
                    index += 1
                    continue
                }
                service.sequentialWaiting = true
                startedWaiting = now
            }
            guard service.phase == .starting || service.phase == .running else {
                pause(service.phase == .failed ? L("启动失败", "Failed to start") : L("就绪前已退出", "Exited before ready"))
                return
            }
            service.pollReadiness(now: now)
            if service.ready {
                service.sequentialWaiting = false
                index += 1
                startedWaiting = nil
                continue
            }
            if let start = startedWaiting, now - start >= Double(group.timeout) {
                pause(L("等待就绪超时（\(group.timeout) 秒）", "Readiness timed out (\(group.timeout)s)"))
            }
            return
        }
    }
}
