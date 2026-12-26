import Darwin
import Foundation

/// 每个服务拥有独立的进程组，停止时同时通知启动命令和它创建的子进程
final class Command {
    let pid: pid_t
    private let pipe = Pipe()
    private var pending = Data()
    private var exitStatus: Int32?
    private var deadline: TimeInterval?
    private(set) var stopping = false

    init(directory: String, command: String) throws {
        let input = pipe.fileHandleForReading.fileDescriptor
        let output = pipe.fileHandleForWriting.fileDescriptor
        guard fcntl(input, F_SETFL, O_NONBLOCK) != -1 else { throw Self.failure(errno) }

        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        try Self.check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        try Self.check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        try Self.check(posix_spawn_file_actions_addchdir_np(&actions, directory))
        try Self.check(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0))
        try Self.check(posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO))
        try Self.check(posix_spawn_file_actions_adddup2(&actions, output, STDERR_FILENO))
        try Self.check(posix_spawnattr_setpgroup(&attributes, 0))
        let flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF
        try Self.check(posix_spawnattr_setflags(&attributes, Int16(flags)))
        var empty = sigset_t()
        try Self.check(posix_spawnattr_setsigmask(&attributes, &empty))
        var defaults = sigset_t()
        for sig in [SIGINT, SIGTERM, SIGPIPE, SIGQUIT, SIGHUP] { sigaddset(&defaults, sig) }
        try Self.check(posix_spawnattr_setsigdefault(&attributes, &defaults))

        // 从 Finder 打开时没有交互式终端的 PATH
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var env = ProcessInfo.processInfo.environment
        let pnpmHome = env["PNPM_HOME"] ?? "\(home)/Library/pnpm"
        let binDirs = ["\(pnpmHome)/bin", pnpmHome, env["NVM_BIN"] ?? "\(home)/.nvm/current/bin",
                       "\(home)/.volta/bin", "\(home)/.bun/bin", "\(home)/.local/bin",
                       "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]
        env["PATH"] = binDirs.joined(separator: ":")
        env["PNPM_HOME"] = pnpmHome
        env["PWD"] = directory
        // 只运行已安装的依赖，禁止 pnpm 在无终端时自动重装 node_modules
        if command == "pnpm dev" || command.hasPrefix("pnpm dev ") {
            env["pnpm_config_verify_deps_before_run"] = "warn"
        }
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        var args = ["zsh", "-c", command].map { strdup($0) } + [nil]
        var vars = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (args + vars).forEach { free($0) } }
        var child: pid_t = 0
        try Self.check(posix_spawn(&child, "/bin/zsh", &actions, &attributes, &args, &vars))
        pid = child
        pipe.fileHandleForWriting.closeFile()
    }

    private static func failure(_ code: Int32) -> Error {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code),
                userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(code))])
    }

    private static func check(_ code: Int32) throws {
        if code != 0 { throw failure(code) }
    }

    func stop() {
        guard !stopping else { return }
        stopping = true
        kill(-pid, SIGTERM)
        deadline = ProcessInfo.processInfo.systemUptime + 2.5
    }

    /// 定时在主线程非阻塞读取，避免大量日志堆满事件队列
    func poll() -> (output: String, exitCode: Int32?) {
        if exitStatus == nil {
            var status: Int32 = 0
            let result = waitpid(pid, &status, WNOHANG)
            if result == pid || (result == -1 && errno == ECHILD) {
                let signal = status & 0x7f
                exitStatus = signal == 0 ? (status >> 8) & 0xff : 128 + signal
                if !stopping && kill(-pid, 0) == 0 { stop() }
            }
        }
        if let deadline, ProcessInfo.processInfo.systemUptime >= deadline {
            kill(-pid, SIGKILL)
            self.deadline = nil
        }
        let finished = exitStatus != nil && kill(-pid, 0) == -1 && errno == ESRCH
        var buffer = [UInt8](repeating: 0, count: 16384)
        let fd = pipe.fileHandleForReading.fileDescriptor
        while pending.count < 262144 {
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { break }
            pending.append(contentsOf: buffer.prefix(n))
        }
        let finalChunk = finished && pending.count < 262144
        var count = pending.count
        // 字符可能跨越两次读取，保留末尾不完整的 UTF-8 字节
        if !finalChunk, let i = pending.lastIndex(where: { $0 & 0xc0 != 0x80 }) {
            let byte = pending[i]
            let width = byte >= 240 ? 4 : byte >= 224 ? 3 : byte >= 192 ? 2 : 1
            if pending.endIndex - i < width { count = i - pending.startIndex }
        }
        let text = String(decoding: pending.prefix(count), as: UTF8.self)
        pending.removeFirst(count)
        return (text, finalChunk ? exitStatus : nil)
    }
}
