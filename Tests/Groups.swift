import Foundation

func testGroups(_ folder: URL) throws {
    let file = folder.appendingPathComponent("groups.json")
    let old = ServiceConfig(name: "旧服务", directory: folder.path, command: "echo legacy; sleep 40")
    let original = try JSONEncoder().encode([old])
    try original.write(to: file)
    let list = ServiceList(file: file)
    defer {
        list.stopAll()
        _ = waitFor(list) { list.active.isEmpty }
    }
    try require(list.services.first?.config == old && list.members(of: ServiceGroup.ungrouped.id).count == 1, "legacy migration")
    let unchanged = try Data(contentsOf: file)
    try require(unchanged == original, "unnecessary migration write")
    var a = ServiceGroup(name: "产品", mode: .sequential, timeout: 3)
    let b = ServiceGroup(name: "开发")
    try list.saveGroup(a)
    try list.saveGroup(b)
    a.name = "商城"
    try list.saveGroup(a)
    try list.moveGroup(b.id, relativeTo: a.id, after: false)
    try list.toggleFold(b.id)
    let one = ServiceConfig(name: "基础", directory: folder.path, command: "printf 'sta'; sleep .25; echo rted; sleep 40",
                            groupID: a.id, readiness: Readiness(kind: .keyword, value: "started"))
    let two = ServiceConfig(name: "业务", directory: folder.path, command: "echo second; sleep 40",
                            groupID: a.id, readiness: Readiness(kind: .keyword, value: "second"))
    try list.save(two)
    try list.save(one)
    try list.moveService(one.id, to: a.id, relativeTo: two.id)
    let loaded = ServiceList(file: file)
    try require(loaded.members(of: a.id).map(\.config) == [one, two] && loaded.groups[0].id == b.id &&
                loaded.groups[0].collapsed && loaded.groups[1] == a, "order/settings not saved")
    try list.moveService(old.id, to: b.id)
    try require(!list.groups[0].collapsed, "move to folded group")
    let other = list.members(of: b.id)[0]
    let first = list.members(of: a.id)[0], second = list.members(of: a.id)[1]
    list.startAll()
    try require(other.active && first.active && !second.active, "groups should progress independently")
    let otherPid = other.pid
    try require(waitFor(list) { first.ready && second.ready && !list.hasLaunches }, "serial split keyword")
    try require(list.hasLogs(in: a.id) && list.hasLogs(in: b.id), "group logs expected")
    list.clearGroupLogs(a.id)
    try require(!list.hasLogs(in: a.id) && first.log.isEmpty && second.log.isEmpty && list.hasLogs(in: b.id), "clear group logs")
    let pid = first.pid
    list.startGroup(a.id)
    try require(pid == first.pid && !list.hasLaunches, "ready service started twice")
    list.startGroup(a.id, restart: true)
    try require(waitFor(list) { first.ready && second.ready && !list.hasLaunches } && first.pid != pid &&
                other.pid == otherPid, "group restart")
    let running = first.pid
    try list.moveService(one.id, to: b.id)
    try require(first.pid == running && list.members(of: b.id).last === first, "move recreated process")
    var blockedRemove = false
    do { try list.removeGroup(b.id) } catch { blockedRemove = true }
    try require(blockedRemove && list.groups.contains(where: { $0.id == b.id }) &&
                other.pid == otherPid && first.pid == running, "remove active group should fail")
    list.stopGroup(a.id)
    try require(waitFor(list) { !second.active } && other.active && first.active, "stop group changed other services")
    list.stopAll()
    try require(waitFor(list) { list.active.isEmpty }, "stop groups")
    try list.moveService(one.id, to: a.id, relativeTo: two.id)
    list.selection = other.id
    try list.removeGroup(b.id)
    try require(!list.groups.contains(where: { $0.id == b.id }) &&
                !list.services.contains(where: { $0.id == other.id }) &&
                list.members(of: ServiceGroup.ungrouped.id).isEmpty &&
                list.selection != other.id, "remove group should delete member services")
    var bad = one
    bad.command = "exit 7"
    try list.save(bad)
    list.startGroup(a.id)
    try require(waitFor(list) { list.launch(in: a.id)?.failure != nil } && !second.active, "failure must pause")
    try list.save(one)
    list.resume(a.id, skipping: false)
    try require(waitFor(list) { second.ready && !list.hasLaunches }, "retry failed service")
    list.stopAll()
    try require(waitFor(list) { list.active.isEmpty }, "retry cleanup")
    bad.command = "echo notyet; sleep 40"
    bad.readiness = Readiness(kind: .keyword, value: "sleep 40")
    try list.save(bad)
    a.timeout = 1
    try list.saveGroup(a)
    list.startGroup(a.id)
    try require(waitFor(list) {
        let reason = list.launch(in: a.id)?.failure ?? ""
        return reason.contains("超时") || reason.contains("timed out")
    } && !second.active && first.active, "timeout or command was matched as output")
    let timedOut = first.pid
    list.resume(a.id, skipping: false)
    try require(first.pid == timedOut && list.launch(in: a.id)?.failure == nil, "retry created duplicate process")
    try require(waitFor(list) { list.launch(in: a.id)?.failure != nil }, "timeout on retry")
    list.resume(a.id, skipping: true)
    try require(waitFor(list) { second.ready && !list.hasLaunches } && first.active, "skip must preserve processes")
    list.startGroup(a.id, restart: true)
    try require(waitFor(list) { first.phase == .starting && !second.active }, "restarting group")
    list.cancelLaunch(a.id)
    try require(!list.hasLaunches && first.active && !second.active, "cancel startup must preserve running service")
    list.startGroup(a.id)
    list.stopGroup(a.id)
    try require(waitFor(list) { list.active.isEmpty && !list.hasLaunches }, "stop while queued")
    a.mode = .concurrent
    try list.saveGroup(a)
    list.startGroup(a.id)
    try require(first.active && second.active && !list.hasLaunches, "async blocked by readiness")
    print("PASS  旧版配置、分组增删改、拖拽顺序、折叠、跨组移动、启停与重启、失败、超时、重试、跳过和取消")
}

func testNetwork(_ folder: URL) throws {
    let list = ServiceList(file: folder.appendingPathComponent("network.json"))
    defer {
        list.stopAll()
        _ = waitFor(list) { list.active.isEmpty }
    }
    let group = ServiceGroup(name: "配套服务", mode: .sequential, timeout: 6)
    try list.saveGroup(group)
    let server = """
    const http=require('node:http')
    const server=http.createServer((req,res)=>{
      const ready=require('node:fs').existsSync('ready.flag')
      res.statusCode=ready && req.url==='/health' ? 200 : 503
      res.end('test')
      console.log('response',res.statusCode)
    })
    server.listen(0,'127.0.0.1',()=>{
      console.log('Local: http://127.0.0.1:'+server.address().port+'/')
    })
    """
    try Data(server.utf8).write(to: folder.appendingPathComponent("demo.cjs"))
    let config = ServiceConfig(name: "HTTP", directory: folder.path, command: "node demo.cjs")
    try list.save(config)
    let host = list.current!
    host.start()
    try require(waitFor(list) { host.address != nil }, "local server: \(host.log)")
    let url = host.address!
    try require(Readiness(kind: .http, value: "https://example.com/").issue != nil &&
                Readiness(kind: .port, value: "65536").issue != nil, "invalid endpoint accepted")
    let rules: [Readiness] = [.init(kind: .http, value: url.appendingPathComponent("health").absoluteString),
                              .init(kind: .port, value: String(url.port!)), .init(kind: .process)]
    for (i, rule) in rules.enumerated() {
        try list.save(ServiceConfig(name: "服务 \(i)", directory: folder.path, command: "echo \(i); sleep 40",
                                    groupID: group.id, readiness: rule))
    }
    list.startGroup(group.id)
    let services = list.members(of: group.id)
    try require(waitFor(list) { host.log.components(separatedBy: "response 503").count >= 3 }
                && !services[1].active, "503 response accepted")
    try Data().write(to: folder.appendingPathComponent("ready.flag"))
    try require(waitFor(list, seconds: 10) { !list.hasLaunches } && services.allSatisfy(\.ready),
                "HTTP / TCP / process did not complete: \(String(describing: list.launch(in: group.id)?.failure))")
    print("PASS  HTTP 等待 503 转为 200、本地 TCP、进程稳定检测、拒绝非本机地址")
}

func testJavaSupport(_ folder: URL) throws {
    let manager = FileManager.default
    let maven = folder.appendingPathComponent("mall-order", isDirectory: true)
    let target = maven.appendingPathComponent("target", isDirectory: true)
    try manager.createDirectory(at: target, withIntermediateDirectories: true)
    try Data("<project/>".utf8).write(to: maven.appendingPathComponent("pom.xml"))
    try Data("#!/bin/sh\n".utf8).write(to: maven.appendingPathComponent("mvnw"))
    let appJar = target.appendingPathComponent("mall-order-1.0.0-SNAPSHOT.jar")
    try Data().write(to: appJar)
    try Data().write(to: target.appendingPathComponent("mall-order-1.0.0-SNAPSHOT-sources.jar"))

    let imported = ProjectDetector.importJar(appJar)
    try require(imported.directory == maven.standardizedFileURL.path &&
                imported.command == "java -jar target/mall-order-1.0.0-SNAPSHOT.jar" &&
                imported.suggestedName == "mall-order", "maven jar import: \(imported)")

    let detectedMaven = ProjectDetector.detectCommands(in: maven.path)
    try require(detectedMaven.first == "java -jar target/mall-order-1.0.0-SNAPSHOT.jar" &&
                detectedMaven.contains("./mvnw spring-boot:run") &&
                !detectedMaven.contains(where: { $0.contains("-sources.jar") }), "maven detect: \(detectedMaven)")

    let standalone = folder.appendingPathComponent("jar space", isDirectory: true)
    try manager.createDirectory(at: standalone, withIntermediateDirectories: true)
    let spacedJar = standalone.appendingPathComponent("my app.jar")
    try Data().write(to: spacedJar)
    let importedSpaced = ProjectDetector.importJar(spacedJar)
    try require(importedSpaced.directory == standalone.standardizedFileURL.path &&
                importedSpaced.command == "java -jar 'my app.jar'" &&
                importedSpaced.suggestedName == "my app", "spaced jar import: \(importedSpaced)")

    let list = ServiceList(file: folder.appendingPathComponent("java.json"))
    defer {
        list.stopAll()
        _ = waitFor(list) { list.active.isEmpty }
    }
    let guessedConfig = ServiceConfig(
        name: "Spring Auto",
        directory: folder.path,
        command: """
        echo "Netty started on port 20880"
        echo "Tomcat started on port(s): 8081 (http) with context path '/mall'"
        echo "Tomcat started on port(s): 18081 (http) with context path ''"
        sleep .2
        echo "Started MallApplication in 1.2 seconds"
        sleep 40
        """
    )
    let manualConfig = ServiceConfig(
        name: "Spring Manual Port",
        directory: folder.path,
        command: """
        echo "Tomcat started on port 8080 (http) with context path ''"
        sleep 40
        """,
        readiness: Readiness(kind: .port, value: "19090")
    )
    let keywordConfig = ServiceConfig(
        name: "Keyword Boot",
        directory: folder.path,
        command: "sleep .25; echo READY_NOW; sleep 40",
        readiness: Readiness(kind: .keyword, value: "READY_NOW")
    )
    try list.save(guessedConfig)
    try list.save(manualConfig)
    try list.save(keywordConfig)
    let guessed = list.services[0], manual = list.services[1], keyword = list.services[2]
    guessed.start()
    manual.start()
    keyword.start()
    try require(guessed.phase == .starting && manual.phase == .starting && keyword.phase == .starting,
                "services should enter starting phase immediately")
    try require(waitFor(list) {
        guessed.phase == .running &&
        manual.log.contains("\nTomcat started on port 8080") &&
        keyword.phase == .running && keyword.ready
    }, "java / starting transition logs: \(guessed.log)")
    try require(guessed.address?.absoluteString == "http://localhost:8081/mall",
                "guessed java address wrong: \(String(describing: guessed.address))")
    try require(manual.address?.port == 19090 && manual.phase == .starting,
                "manual port priority / starting wrong: \(String(describing: manual.address)) \(manual.phase)")
    print("PASS  JAR 直选与目录探测、启动中→运行中状态切换、手动端口优先与首个 HTTP 端口识别")
}

func testLocalization() throws {
    let original = AppLanguage.shared.preference
    defer { AppLanguage.shared.preference = original }

    AppLanguage.shared.preference = .english
    try require(AppLanguage.shared.isEnglish &&
                ServiceGroup.ungrouped.displayName == "Ungrouped" &&
                ServiceGroup.ungrouped.name == "未分组" &&
                Phase.starting.title == "Starting" &&
                LaunchMode.sequential.title == "Sequential" &&
                Readiness.Kind.port.title == "Local TCP Port", "english localization")

    AppLanguage.shared.preference = .chinese
    try require(!AppLanguage.shared.isEnglish &&
                ServiceGroup.ungrouped.displayName == "未分组" &&
                Phase.starting.title == "启动中" &&
                LaunchMode.sequential.title == "顺序启动" &&
                Readiness.Kind.port.title == "本机端口", "chinese localization")

    AppLanguage.shared.reset()
    try require(AppLanguage.shared.preference == .system &&
                UserDefaults.standard.string(forKey: AppLanguage.storageKey) == nil, "localization reset")
    print("PASS  中英文实时切换、未分组显示兼容与跟随系统默认项")
}
