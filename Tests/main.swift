import Foundation
import Darwin

func require(_ value: Bool, _ message: String) throws {
    if !value { throw NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
func waitFor(_ list: ServiceList, seconds: Double = 6, _ test: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    repeat {
        list.poll()
        if test() { return true }
        RunLoop.current.run(until: Date().addingTimeInterval(0.025))
    } while Date() < deadline
    return false
}

func http(_ url: URL) -> Bool {
    let request = Process()
    request.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
    request.arguments = ["-sf", "--noproxy", "*", "--max-time", "2", "-o", "/dev/null", url.absoluteString]
    do { try request.run(); request.waitUntilExit(); return request.terminationStatus == 0 }
    catch { return false }
}

func checkConfiguration(in project: URL) throws {
    let manager = FileManager.default
    let folder = project.appendingPathComponent(ServiceList.dataDirectory, isDirectory: true)
    let file = folder.appendingPathComponent("services.json")
    let list = ServiceList(file: file)
    try require(list.services.isEmpty && list.current == nil && !manager.fileExists(atPath: folder.path), "fresh launch")
    let site = ServiceConfig(name: "网站", directory: project.path)
    try require(site.command == "pnpm dev", "default command")
    try list.save(site)
    try require(ServiceList(file: file).current?.config == site, "first service not persisted")
    var preview = ServiceConfig(name: "本地预览", directory: project.path, command: "npm run preview -- --port 4000")
    try list.save(preview)
    let duplicate = ServiceConfig(name: "副本", directory: project.path, command: preview.command)
    try require(duplicate.issue(among: list.services.map(\.config)) != nil, "duplicate not rejected")
    preview.command = "yarn dev --port 4001"
    try list.save(preview)
    let restored = ServiceList(file: file)
    try require(restored.services.map(\.config) == [site, preview] && restored.active.isEmpty, "custom commands lost on reload")
    try list.remove(site.id)
    try require(ServiceList(file: file).services.map(\.config) == [preview], "unrelated service removed")
    try list.remove(preview.id)
    try require(list.current == nil && !manager.fileExists(atPath: folder.path), "empty list left configuration behind")

    let extra = ServiceConfig(name: "临时服务", directory: project.path)
    try list.save(extra)
    let sibling = folder.appendingPathComponent("keep.txt")
    try Data("keep".utf8).write(to: sibling)
    try list.removeConfigurationFile()
    try list.removeConfigurationFile()
    let kept = try Data(contentsOf: sibling)
    try require(kept == Data("keep".utf8) && !manager.fileExists(atPath: file.path), "cleanup scope")
    try require(ServiceList(file: file).services.isEmpty, "reset left saved services")

    try Data("broken".utf8).write(to: file)
    let broken = ServiceList(file: file)
    try require(broken.message != nil && manager.fileExists(atPath: file.path), "damaged config was silently removed")
    try broken.removeConfigurationFile()
    try require(!manager.fileExists(atPath: file.path), "explicit reset of damaged config")

    try manager.createDirectory(at: file, withIntermediateDirectories: false)
    var rejected = false
    do { try list.removeConfigurationFile() } catch { rejected = true }
    try require(rejected && manager.fileExists(atPath: file.path), "removed a directory named services.json")

    let linked = project.appendingPathComponent("linked", isDirectory: true)
    try manager.createSymbolicLink(at: linked, withDestinationURL: folder)
    try manager.removeItem(at: file)
    try Data("keep".utf8).write(to: file)
    let linkedList = ServiceList(file: linked.appendingPathComponent("services.json"))
    rejected = false
    do { try linkedList.removeConfigurationFile() } catch { rejected = true }
    try require(rejected && manager.fileExists(atPath: file.path), "followed a symlink to a different directory")
    print("PASS  空列表、同目录多命令、编辑与重载、移除、定向清除、异常配置和符号链接保护")
}

func check() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("服务 测试 ' " + UUID().uuidString)
    let file = folder.appendingPathComponent("services.json")
    let list = ServiceList(file: file)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
        list.stopAll()
        _ = waitFor(list) { list.active.isEmpty }
        try? FileManager.default.removeItem(at: folder)
    }
    try checkConfiguration(in: folder)
    try testGroups(folder)
    try testJavaSupport(folder)
    try testLocalization()
    try require(list.services.isEmpty, "unexpected built-in services")
    let testService = ServiceConfig(name: "Test", directory: folder.path, command: """
        printf '\\033[32m终端就绪\\033[0m\\n'; echo stderr >&2
        pwd
        printf '\\xe4'; sleep .1; printf '\\xb8\\xad\\n'
        echo ' Local: http://localhost:34567/'; sleep 100 & wait
        """)
    try list.save(testService)
    let item = list.current!
    try require(ServiceList(file: file).current != nil && ServiceList(file: file).services.last?.config == testService, "save")
    item.start()
    let pid = item.pid
    item.start()
    try require(item.pid == pid && pid != nil && pid != getpgrp(), "double start / process group")
    try require(waitFor(list) { item.address != nil }, "stdout: \(item.log)")
    try require(item.log.contains("终端就绪\nstderr") && item.log.contains("中\n") && !item.log.contains("\u{1b}") &&
                item.log.contains(folder.lastPathComponent) && item.address?.port == 34567, "output: \(item.log)")
    item.stop(restart: true)
    try require(waitFor(list) { item.pid != pid && item.address != nil }, "restart: \(item.log)")
    try require(kill(-pid!, 0) == -1 && errno == ESRCH, "child left after restart")
    list.stopAll()
    try require(waitFor(list) { list.active.isEmpty }, "stop")
    var edited = testService
    edited.command = "echo boom >&2; exit 9"
    try list.save(edited)
    item.start()
    try require(waitFor(list) { item.phase == .failed } && item.log.contains("boom") && item.log.contains("9"), "exit")
    item.clear()
    try require(item.log.isEmpty, "clear")
    edited.command = "trap '' TERM; echo ready; sleep 60"
    try list.save(edited)
    item.start()
    try require(waitFor(list) { item.log.contains("\nready\n") }, "trapping subprocess")
    item.stop()
    try require(waitFor(list) { !item.active }, "force stop")
    try list.remove(edited.id)
    try require(ServiceList(file: file).services.isEmpty && !FileManager.default.fileExists(atPath: file.path), "remove")
    print("PASS  服务配置、带空格的路径、混合输出、跨块 UTF-8、重复启动、重启、失败、强制停止、移除")

    let useVite = CommandLine.arguments.contains("--vite")
    if useVite {
        setenv("BROWSER", "none", 1)
        try testNetwork(folder)
        try list.saveGroup(ServiceGroup(id: ServiceGroup.ungrouped.id, name: "未分组", mode: .sequential, timeout: 15))
    }
    let commands = useVite ? ["pnpm dev", "npm run dev"] : ["pwd; echo first; sleep 60", "pwd; echo second; sleep 60"]
    for (index, command) in commands.enumerated() {
        let name = "Project \(index + 1)"
        let directory = folder.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        if useVite {
            let manifest = #"{"private":true,"scripts":{"dev":"vite --host 127.0.0.1 --port 0"}}"#
            try Data(manifest.utf8).write(to: directory.appendingPathComponent("package.json"))
            try Data("<h1>Demo</h1>".utf8).write(to: directory.appendingPathComponent("index.html"))
        }
        try list.save(ServiceConfig(name: name, directory: directory.path, command: command))
    }
    let first = list.services[0], second = list.services[1]
    list.startAll()
    if useVite {
        try require(first.active && !second.active, "second launched before HTTP")
        let ok = waitFor(list, seconds: 32) { !list.hasLaunches || list.launch(in: ServiceGroup.ungrouped.id)?.failure != nil }
        for service in list.services { print(service.log.prefix(1800)) }
        try require(ok && list.services.allSatisfy { $0.address != nil && $0.ready }, "vite startup")
        guard let a = first.address, let b = second.address else { return }
        try require(a != b && http(a) && http(b), "both reachable")
        first.stop()
        try require(waitFor(list) { !first.active } && !http(a) && http(b), "isolated stop")
        second.stop()
        try require(waitFor(list) { list.active.isEmpty } && !http(b), "second port released")
        print("PASS  两个临时 Vite 项目使用独立命令顺序启动、响应 HTTP、单独停止、释放端口")
    } else {
        try require(waitFor(list) { first.log.contains("Project 1\nfirst") && second.log.contains("Project 2\nsecond") }, "wrong working directory or command")
        list.selection = first.id
        try require(list.current === first && !first.log.contains("second") && !second.log.contains("first"), "mixed logs")
        first.stop()
        try require(waitFor(list) { !first.active } && second.active, "isolated stop")
        list.stopAll()
        try require(waitFor(list) { list.active.isEmpty }, "stop all")
        print("PASS  多项目并行启动、切换、日志隔离、独立停止和全部停止")
    }
}

do { try check() }
catch { print("FAIL  \(error.localizedDescription)"); exit(1) }
