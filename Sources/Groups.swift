import SwiftUI

struct GroupSection: View {
    let group: ServiceGroup
    @ObservedObject var list: ServiceList
    @ViewState private var clearedRecently = false

    private var members: [Service] { list.members(of: group.id) }
    private var active: Int { members.filter(\.active).count }
    private var hasLogs: Bool { list.hasLogs(in: group.id) }
    private var run: GroupLaunch? { list.launch(in: group.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.modifier(DropMarker(item: .group(group.id)))
            if let run {
                Rectangle().fill(Color(hex: 0xE2E9F3)).frame(height: 1)
                progress(run)
            }
            if !group.collapsed {
                Rectangle().fill(Color(hex: 0xE2E9F3)).frame(height: 1)
                HStack(alignment: .top, spacing: 6) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(group.isUngrouped ? Color(hex: 0xDCE1E8) : Color(hex: 0xC8D8F0))
                        .frame(width: 2.5)
                        .padding(.vertical, 6)
                    VStack(spacing: SidebarMetrics.serviceSpacing) {
                        if members.isEmpty {
                            Button {
                                list.editing = ServiceConfig(groupID: group.isUngrouped ? nil : group.id)
                            } label: {
                                Label("添加服务或拖入此组", systemImage: "plus")
                                    .font(.system(size: 12)).foregroundStyle(Color.muted)
                                    .frame(maxWidth: .infinity).frame(height: SidebarMetrics.emptyHeight)
                                    .background(Color(hex: 0xF7F9FC), in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(Color(hex: 0xCDD7E7), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            }
                            .buttonStyle(.plain)
                            .modifier(DropMarker(item: .empty(group.id)))
                        } else {
                            ForEach(members) { service in
                                ServiceRow(service: service, list: list, selected: list.selection == service.id)
                                    .modifier(DropMarker(item: .service(service.id)))
                                    .id(service.id)
                            }
                        }
                    }
                }
                .padding(.leading, 10)
                .padding(.trailing, 7)
                .padding(.vertical, 7)
            }
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color(hex: 0xD8E1EE), lineWidth: 1))
        .shadow(color: Color.ink.opacity(0.045), radius: 3, x: 0, y: 1)
        .modifier(DropMarker(item: .section(group.id)))
    }

    private var header: some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                if !group.isUngrouped { DragGrip(item: .group(group.id)) }
                Button { list.perform { try list.toggleFold(group.id) } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: group.collapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.muted)
                            .frame(width: 11)
                        Image(systemName: group.isUngrouped ? "tray.fill" : "folder.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(group.isUngrouped ? Color.muted : Color.blueButton)
                        Text(group.name)
                            .lineLimit(1).truncationMode(.middle)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(group.isUngrouped ? Color.ink.opacity(0.72) : Color.ink)
                        if group.isUngrouped {
                            Text("默认")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Color.muted)
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(Color(hex: 0xE1E6EE), in: Capsule())
                        }
                        Spacer(minLength: 4)
                        Text("\(active)/\(members.count)")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(active > 0 ? Color.blueButton : Color.muted)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.white.opacity(0.85), in: Capsule())
                    }
                    .frame(height: 28).contentShape(Rectangle())
                }.help("\(group.name) · \(active) 个服务运行中")
                Menu {
                    Button("添加服务…") {
                        list.editing = ServiceConfig(groupID: group.isUngrouped ? nil : group.id)
                    }.disabled(run != nil)
                    Button("分组设置…") { list.editingGroup = group }.disabled(run != nil)
                    Button("清空本组日志") { clearLogs() }.disabled(!hasLogs)
                    if let index = list.groups.firstIndex(where: { $0.id == group.id }), !group.isUngrouped {
                        Divider()
                        Button("分组上移") {
                            list.perform { try list.moveGroup(group.id, relativeTo: list.groups[index - 1].id, after: false) }
                        }.disabled(index == 0)
                        Button("分组下移") {
                            list.perform { try list.moveGroup(group.id, relativeTo: list.groups[index + 1].id, after: true) }
                        }.disabled(index + 2 >= list.groups.count)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.muted)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("分组操作")
                    .accessibilityLabel("\(group.name)分组操作")
            }
            HStack(spacing: 5) {
                Button { list.editingGroup = group } label: {
                    HStack(spacing: 4) {
                        Image(systemName: group.mode == .sequential ? "list.number" : "bolt.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(group.mode.title)
                        if group.mode == .sequential { Text(String(group.timeout) + "s") }
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.muted)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color.white.opacity(0.72), in: Capsule())
                }.disabled(run != nil).help("分组设置")
                Spacer(minLength: 0)
                action("启动本组", "play.fill", .blueButton, members.isEmpty || run != nil || active == members.count) {
                    list.startGroup(group.id)
                }
                action("重启本组", "arrow.clockwise", .ink, members.isEmpty || run != nil || active == 0) {
                    list.startGroup(group.id, restart: true)
                }
                action("停止本组", "stop.fill", .danger, active == 0 && run == nil) {
                    list.stopGroup(group.id)
                }
                action(clearedRecently ? "已清空本组日志" : "清空本组日志",
                       clearedRecently ? "checkmark" : "eraser",
                       clearedRecently ? Color(hex: 0x087C5B) : .muted,
                       !hasLogs && !clearedRecently) {
                    clearLogs()
                }
            }.padding(.leading, group.isUngrouped ? 4 : 2)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background(group.isUngrouped ? Color(hex: 0xEEF1F5) : Color(hex: 0xE8EFFA))
    }

    private func clearLogs() {
        list.clearGroupLogs(group.id)
        clearedRecently = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            clearedRecently = false
        }
    }

    private func action(_ title: String, _ symbol: String, _ color: Color, _ disabled: Bool,
                        _ handler: @escaping () -> Void) -> some View {
        Button(action: handler) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color).frame(width: 26, height: 24)
                .background(Color.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(hex: 0xDCE3EE)))
        }.disabled(disabled).opacity(disabled ? 0.42 : 1).help(title).accessibilityLabel(title + " " + group.name)
    }

    @ViewBuilder
    private func progress(_ run: GroupLaunch) -> some View {
        if let service = run.current {
            VStack(alignment: .leading, spacing: 7) {
                Button { list.selection = service.id } label: {
                    HStack(spacing: 6) {
                        Image(systemName: run.failure == nil ? "hourglass" : "exclamationmark.triangle.fill")
                        Text(run.restarting ? "正在停止旧进程" : "\(run.index + 1)/\(run.members.count)  \(service.config.name)")
                            .lineLimit(1).truncationMode(.middle)
                    }.font(.system(size: 12, weight: .medium))
                        .foregroundStyle(run.failure == nil ? Color.blueButton : Color.danger)
                }.buttonStyle(.plain).help("查看当前服务日志")
                if let reason = run.failure {
                    Text(reason).font(.system(size: 12)).foregroundStyle(Color.danger)
                } else if !run.restarting {
                    Text("等待就绪 · " + (service.config.readiness ?? Readiness()).kind.title)
                        .font(.system(size: 11)).foregroundStyle(Color.muted)
                }
                HStack(spacing: 6) {
                    if run.failure != nil {
                        Button("重试") { list.resume(group.id, skipping: false) }
                            .help("进程还在运行时重新检查，否则重新启动当前服务")
                        Button("跳过") { list.resume(group.id, skipping: true) }
                    }
                    Button("取消后续启动") { list.cancelLaunch(group.id) }
                }.controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(run.failure == nil ? Color(hex: 0xF5F9FF) : Color(hex: 0xFFF5F6))
        }
    }
}

struct ServiceMoveMenu: View {
    let service: Service
    let list: ServiceList
    var body: some View {
        let id = service.config.groupKey
        let members = list.members(of: id)
        if let index = members.firstIndex(where: { $0.id == service.id }) {
            Button("上移") {
                list.perform { try list.moveService(service.id, to: id, relativeTo: members[index - 1].id) }
            }.disabled(index == 0)
            Button("下移") {
                list.perform { try list.moveService(service.id, to: id, relativeTo: members[index + 1].id, after: true) }
            }.disabled(index + 1 == members.count)
        }
        if list.groups.count > 1 {
            Menu("移到分组") {
                ForEach(list.groups.filter { $0.id != id }) { group in
                    Button(group.name) { list.perform { try list.moveService(service.id, to: group.id) } }
                }
            }
        }
    }
}
