import Combine
import Darwin
import Foundation

private struct LauncherConfig: Codable, Equatable {
    var groups: [ServiceGroup] = [.ungrouped]
    var services: [ServiceConfig] = []

    static func read(_ file: URL) throws -> Self {
        guard FileManager.default.fileExists(atPath: file.path) else { return Self() }
        let data = try Data(contentsOf: file)
        let decoder = JSONDecoder()
        // 旧版只存服务数组，沿用原有顺序和 ID，直到下次编辑再升级
        let config: Self
        if let entries = try? decoder.decode([ServiceConfig].self, from: data) {
            config = Self(services: entries)
        } else {
            config = try decoder.decode(Self.self, from: data)
        }
        let keys = Set(config.groups.map(\.id))
        guard keys.count == config.groups.count, config.groups.last?.isUngrouped == true,
              config.groups.allSatisfy({ (1...3600).contains($0.timeout) }),
              Set(config.services.map(\.id)).count == config.services.count,
              config.services.allSatisfy({ keys.contains($0.groupKey) }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return config
    }
}

struct LauncherIssue: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

final class ServiceList: ObservableObject {
    static let dataDirectory = "ProjectLauncher"
    @Published private(set) var services = [Service]()
    @Published private(set) var groups: [ServiceGroup] = [.ungrouped]
    @Published var selection: UUID?
    @Published var editing: ServiceConfig?
    @Published var editingGroup: ServiceGroup?
    @Published var deleting: ServiceConfig?
    @Published var deletingGroup: ServiceGroup?
    @Published var message: String?
    @Published var quitting = false
    private let file: URL
    private var canSave = true
    private var observers = [AnyCancellable]()
    private var runs = [UUID: GroupLaunch]()
    var current: Service? { services.first { $0.id == selection } }
    var active: [Service] { services.filter(\.active) }
    var hasLaunches: Bool { !runs.isEmpty }
    var isEditing: Bool { editing != nil || editingGroup != nil || deleting != nil || deletingGroup != nil }

    init(file: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(ServiceList.dataDirectory, isDirectory: true)
        .appendingPathComponent("services.json")) {
        self.file = file
        do {
            let config = try LauncherConfig.read(file)
            apply(config)
            selection = services.first?.id
        } catch {
            canSave = false
            message = L("无法读取 \(file.path)，已保留原文件。请修复后再打开应用。\n\(error.localizedDescription)",
                        "Failed to read \(file.path). The original file was preserved. Please fix it before reopening.\n\(error.localizedDescription)")
        }
    }

    func members(of id: UUID) -> [Service] { services.filter { $0.config.groupKey == id } }
    func hasLogs(in id: UUID) -> Bool { members(of: id).contains { !$0.log.isEmpty } }
    func clearGroupLogs(_ id: UUID) { members(of: id).forEach { $0.clear() } }
    func launch(in id: UUID) -> GroupLaunch? { runs[id] }
    private var config: LauncherConfig { LauncherConfig(groups: groups, services: services.map(\.config)) }

    private func apply(_ next: LauncherConfig) {
        let existing = Dictionary(uniqueKeysWithValues: services.map { ($0.id, $0) })
        groups = next.groups
        services = next.services.map { entry in
            guard let service = existing[entry.id] else { return Service(entry) }
            if service.config != entry { service.config = entry }
            return service
        }
        observers = services.flatMap { service in
            [
                service.$phase.dropFirst().sink { [weak self] _ in self?.objectWillChange.send() },
                service.$log.map(\.isEmpty).removeDuplicates().dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }
            ]
        }
    }

    private func commit(_ next: LauncherConfig) throws {
        guard canSave else { throw CocoaError(.fileReadCorruptFile) }
        guard next != config else { return }
        if next.services.isEmpty && next.groups == [.ungrouped] {
            try removeConfigurationFile()
            apply(LauncherConfig())
            return
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(next).write(to: file, options: .atomic)
        apply(next)
    }

    func removeConfigurationFile() throws {
        let folder = file.deletingLastPathComponent()
        // 不跟随配置目录的符号链接，也不递归删除同名目录
        let fd = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: folder.path])
        }
        defer { close(fd) }
        if unlinkat(fd, file.lastPathComponent, 0) != 0 && errno != ENOENT {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: file.path])
        }
        if folder.lastPathComponent == Self.dataDirectory { rmdir(folder.path) }
    }

    func perform(_ operation: () throws -> Void) {
        do { try operation() } catch { message = error.localizedDescription }
    }

    private func requireIdle(_ group: UUID) throws {
        if runs[group] != nil {
            throw LauncherIssue(L("请先取消该组的启动任务，再调整分组或顺序。",
                                  "Please cancel the group's active launch task before editing or reordering."))
        }
    }

    func saveGroup(_ group: ServiceGroup) throws {
        var entry = group
        entry.name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if entry.isUngrouped { entry.name = ServiceGroup.ungrouped.name }
        guard !entry.name.isEmpty else { throw LauncherIssue(L("请输入分组名称", "Please enter a group name")) }
        if groups.contains(where: {
            $0.id != entry.id && (
                $0.name.caseInsensitiveCompare(entry.name) == .orderedSame ||
                ($0.isUngrouped && entry.name.caseInsensitiveCompare("Ungrouped") == .orderedSame)
            )
        }) {
            throw LauncherIssue(L("分组名称已存在", "A group with this name already exists"))
        }
        guard (1...3600).contains(entry.timeout) else {
            throw LauncherIssue(L("启动超时范围为 1–3600 秒", "Startup timeout must be between 1 and 3600 seconds"))
        }
        try requireIdle(entry.id)
        var next = config
        if let index = next.groups.firstIndex(where: { $0.id == entry.id }) {
            next.groups[index] = entry
        } else {
            next.groups.insert(entry, at: next.groups.count - 1)
        }
        try commit(next)
        editingGroup = nil
    }

    func toggleFold(_ id: UUID) throws {
        var next = config
        guard let i = next.groups.firstIndex(where: { $0.id == id }) else { return }
        next.groups[i].collapsed.toggle()
        try commit(next)
    }

    func removeGroup(_ id: UUID) throws {
        guard id != ServiceGroup.ungrouped.id else { return }
        try requireIdle(id)
        guard !members(of: id).contains(where: \.active) else {
            throw LauncherIssue(L("请先停止组内运行中的服务", "Please stop running services in this group first"))
        }
        var next = config
        next.groups.removeAll { $0.id == id }
        next.services.removeAll { $0.groupID == id }
        try commit(next)
        if let selection, !services.contains(where: { $0.id == selection }) {
            self.selection = services.first?.id
        }
        editingGroup = nil
        if deletingGroup?.id == id { deletingGroup = nil }
    }

    func moveGroup(_ id: UUID, relativeTo target: UUID, after: Bool) throws {
        var next = config
        guard id != target, let i = next.groups.firstIndex(where: { $0.id == id && !$0.isUngrouped }) else { return }
        let group = next.groups.remove(at: i)
        guard let j = next.groups.firstIndex(where: { $0.id == target }) else { return }
        next.groups.insert(group, at: j + (after && !next.groups[j].isUngrouped ? 1 : 0))
        try commit(next)
    }

    func moveService(_ id: UUID, to group: UUID, relativeTo target: UUID? = nil, after: Bool = false) throws {
        var next = config
        guard id != target, let i = next.services.firstIndex(where: { $0.id == id }),
              let g = next.groups.firstIndex(where: { $0.id == group }) else { return }
        var entry = next.services.remove(at: i)
        try requireIdle(entry.groupKey)
        try requireIdle(group)
        entry.groupID = group == ServiceGroup.ungrouped.id ? nil : group
        if let target {
            guard let j = next.services.firstIndex(where: { $0.id == target && $0.groupKey == group }) else { return }
            next.services.insert(entry, at: j + (after ? 1 : 0))
        } else {
            next.services.append(entry)
        }
        next.groups[g].collapsed = false
        try commit(next)
    }

    func save(_ config: ServiceConfig) throws {
        let entry = config.normalized
        if let issue = entry.issue(among: services.map(\.config)) { throw LauncherIssue(issue) }
        var next = self.config
        guard let g = groups.firstIndex(where: { $0.id == entry.groupKey }) else {
            throw LauncherIssue(L("分组不存在", "Group does not exist"))
        }
        if let index = services.firstIndex(where: { $0.id == entry.id }) {
            let original = services[index]
            guard !original.active else { throw LauncherIssue(L("请先停止服务", "Please stop the service first")) }
            if original.config.groupKey != entry.groupKey {
                try requireIdle(original.config.groupKey)
                try requireIdle(entry.groupKey)
                next.services.remove(at: index)
                next.services.append(entry)
            } else {
                next.services[index] = entry
            }
        } else {
            try requireIdle(entry.groupKey)
            next.services.append(entry)
        }
        next.groups[g].collapsed = false
        try commit(next)
        selection = entry.id
        editing = nil
    }

    func remove(_ id: UUID) throws {
        guard let service = services.first(where: { $0.id == id }), !service.active else { return }
        try requireIdle(service.config.groupKey)
        var next = config
        next.services.removeAll { $0.id == id }
        try commit(next)
        if selection == id { selection = services.first?.id }
        editing = nil
        if deleting?.id == id { deleting = nil }
    }

    func startAll() {
        for group in groups where members(of: group.id).contains(where: { !$0.active }) {
            startGroup(group.id)
        }
    }

    func startGroup(_ id: UUID, restart: Bool = false) {
        guard !quitting, let group = groups.first(where: { $0.id == id }), runs[id] == nil else { return }
        let items = members(of: id)
        guard !items.isEmpty else { return }
        runs[id] = GroupLaunch(group: group, members: items, restart: restart)
        advance(id)
        objectWillChange.send()
    }

    private func advance(_ id: UUID) {
        guard let run = runs[id] else { return }
        let before = (run.index, run.failure, run.restarting)
        run.advance(now: ProcessInfo.processInfo.systemUptime)
        if run.finished {
            runs[id] = nil
        } else if before == (run.index, run.failure, run.restarting) {
            return
        }
        objectWillChange.send()
    }

    func resume(_ id: UUID, skipping: Bool) {
        guard let run = runs[id], run.failure != nil else { return }
        run.resume(skipping: skipping)
        advance(id)
        objectWillChange.send()
    }

    func cancelLaunch(_ id: UUID) {
        runs.removeValue(forKey: id)?.cancel()
        objectWillChange.send()
    }

    func stopGroup(_ id: UUID) {
        cancelLaunch(id)
        members(of: id).forEach { $0.stop() }
    }

    func stopAll() {
        runs.values.forEach { $0.cancel() }
        runs.removeAll()
        services.forEach { $0.stop() }
        objectWillChange.send()
    }

    func toggle(_ service: Service) {
        if service.active {
            service.stop()
        } else if !quitting && runs[service.config.groupKey] == nil {
            service.start()
        }
    }

    func poll() {
        services.forEach { $0.poll() }
        for id in Array(runs.keys) { advance(id) }
    }
}
