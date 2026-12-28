import SwiftUI

struct GroupSection: View {
    let group: ServiceGroup
    @ObservedObject var list: ServiceList
    @EnvironmentObject private var drag: SidebarDrag
    @ViewState private var headerHovered = false
    @ViewState private var addHovered = false
    @ViewState private var clearedRecently = false

    private var members: [Service] { list.members(of: group.id) }
    private var visibleMembers: [Service] { drag.displayMembers(of: group.id, from: list) }
    private var active: Int { members.filter(\.active).count }
    private var hasLogs: Bool { list.hasLogs(in: group.id) }
    private var run: GroupLaunch? { list.launch(in: group.id) }
    private var canDelete: Bool { !group.isUngrouped && run == nil && active == 0 }
    private var isDraggedGroup: Bool { drag.activeItem == .group(group.id) }
    private var isCollapsedDropTarget: Bool { drag.hoveredCollapsedGroup == group.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .trackSidebarFrame(.group(group.id))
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
                        if visibleMembers.isEmpty {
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
                            .pointerCursor()
                            .trackSidebarFrame(.empty(group.id))
                        } else {
                            ForEach(visibleMembers) { service in
                                ServiceRow(service: service, list: list, selected: list.selection == service.id)
                                    .trackSidebarFrame(.service(service.id))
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
        .background(isDraggedGroup ? Color.blueButton.opacity(0.05) : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            if isDraggedGroup {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.blueButton.opacity(0.65), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isCollapsedDropTarget ? Color.blueButton : Color(hex: 0xD8E1EE),
                                  lineWidth: isCollapsedDropTarget ? 2 : 1)
            }
        }
        .shadow(color: isDraggedGroup ? .clear : Color.ink.opacity(0.045), radius: 3, x: 0, y: 1)
        .opacity(isDraggedGroup ? 0.34 : 1)
        .trackSidebarFrame(.section(group.id))
    }

    private var header: some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                HStack(spacing: 4) {
                    if !group.isUngrouped {
                        DragGrip(item: .group(group.id))
                    }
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
                        let visibleActive = visibleMembers.filter(\.active).count
                        Text("\(visibleActive)/\(visibleMembers.count)")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(visibleActive > 0 ? Color.blueButton : Color.muted)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.white.opacity(0.85), in: Capsule())
                    }
                    .frame(height: 28)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !drag.suppressClick else { return }
                        list.perform { try list.toggleFold(group.id) }
                    }
                    .pointerCursor()
                    .accessibilityAddTraits(.isButton)
                    .help("\(group.name) · \(active) 个服务运行中")
                }
                .modifier(GroupDragAreaIfMovable(group: group))

                Button {
                    list.editing = ServiceConfig(groupID: group.isUngrouped ? nil : group.id)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(addHovered && run == nil ? Color.blueButton : Color.muted)
                        .frame(width: 24, height: 24)
                        .background(addHovered && run == nil ? Color.blueButton.opacity(0.12) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .pointerCursor(run == nil)
                .disabled(run != nil)
                .opacity(run != nil ? 0.3 : (headerHovered || addHovered ? 1 : 0.72))
                .onHover { addHovered = $0 }
                .help(run != nil ? "取消启动任务后可添加服务" : "向「\(group.name)」添加服务")
                .accessibilityLabel("向" + group.name + "添加服务")

                Menu {
                    GroupMenuContent(group: group, list: list, onClearLogs: clearLogs)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.muted)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().pointerCursor().help("更多分组操作")
                    .accessibilityLabel("\(group.name)更多分组操作")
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
                }.pointerCursor(run == nil).disabled(run != nil).help("编辑分组")
                Spacer(minLength: 0)
                if isCollapsedDropTarget {
                    Label("松开移入", systemImage: "arrow.down.to.line")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.blueButton)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.blueButton.opacity(0.12), in: Capsule())
                } else {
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
                }
            }.padding(.leading, group.isUngrouped ? 4 : 2)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background(group.isUngrouped ? Color(hex: 0xEEF1F5) : Color(hex: 0xE8EFFA))
        .onHover { headerHovered = $0 }
        .contextMenu {
            GroupMenuContent(group: group, list: list, onClearLogs: clearLogs)
        }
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
        }.pointerCursor(!disabled).disabled(disabled).opacity(disabled ? 0.42 : 1).help(title).accessibilityLabel(title + " " + group.name)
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
                }.buttonStyle(.plain).pointerCursor().help("查看当前服务日志")
                if let reason = run.failure {
                    Text(reason).font(.system(size: 12)).foregroundStyle(Color.danger)
                } else if !run.restarting {
                    Text("等待就绪 · " + (service.config.readiness ?? Readiness()).kind.title)
                        .font(.system(size: 11)).foregroundStyle(Color.muted)
                }
                HStack(spacing: 6) {
                    if run.failure != nil {
                        Button("重试") { list.resume(group.id, skipping: false) }
                            .pointerCursor()
                            .help("进程还在运行时重新检查，否则重新启动当前服务")
                        Button("跳过") { list.resume(group.id, skipping: true) }.pointerCursor()
                    }
                    Button("取消后续启动") { list.cancelLaunch(group.id) }.pointerCursor()
                }.controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(run.failure == nil ? Color(hex: 0xF5F9FF) : Color(hex: 0xFFF5F6))
        }
    }
}

private struct GroupDragAreaIfMovable: ViewModifier {
    let group: ServiceGroup
    func body(content: Content) -> some View {
        if group.isUngrouped {
            content
        } else {
            content.trackDragArea(.group(group.id))
        }
    }
}

struct GroupDragPreviewCard: View {
    let group: ServiceGroup
    let active: Int
    let total: Int

    var body: some View {
        HStack(spacing: 7) {
            VStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 3) {
                        Circle().frame(width: 3, height: 3)
                        Circle().frame(width: 3, height: 3)
                    }
                }
            }
            .foregroundStyle(Color.blueButton)
            .frame(width: 18, height: 24)
            Image(systemName: "folder.fill")
                .font(.system(size: 13))
                .foregroundStyle(Color.blueButton)
            Text(group.name)
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(Color.ink)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Text("\(active)/\(total) 服务")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.blueButton)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Color.blueButton.opacity(0.10), in: Capsule())
        }
        .padding(.horizontal, 10).padding(.vertical, 12)
        .background(Color(hex: 0xEEF4FF), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.blueButton, lineWidth: 1.5))
        .shadow(color: Color.ink.opacity(0.18), radius: 12, x: 0, y: 6)
    }
}

struct GroupMenuContent: View {
    let group: ServiceGroup
    @ObservedObject var list: ServiceList
    var onClearLogs: (() -> Void)?
    var onExpandSidebar: (() -> Void)?

    private var members: [Service] { list.members(of: group.id) }
    private var active: Int { members.filter(\.active).count }
    private var hasLogs: Bool { list.hasLogs(in: group.id) }
    private var run: GroupLaunch? { list.launch(in: group.id) }
    private var canDelete: Bool { !group.isUngrouped && run == nil && active == 0 }

    var body: some View {
        Button("启动本组") { list.startGroup(group.id) }
            .disabled(members.isEmpty || run != nil || active == members.count)
        Button("重启本组") { list.startGroup(group.id, restart: true) }
            .disabled(members.isEmpty || run != nil || active == 0)
        Button("停止本组") { list.stopGroup(group.id) }
            .disabled(active == 0 && run == nil)
        Button("清空本组日志") {
            if let onClearLogs { onClearLogs() } else { list.clearGroupLogs(group.id) }
        }.disabled(!hasLogs)

        Divider()

        Button("添加服务…") {
            list.editing = ServiceConfig(groupID: group.isUngrouped ? nil : group.id)
        }.disabled(run != nil)
        Button("编辑分组…") { list.editingGroup = group }.disabled(run != nil)

        if let index = list.groups.firstIndex(where: { $0.id == group.id }), !group.isUngrouped {
            Divider()
            Button("上移") {
                list.perform { try list.moveGroup(group.id, relativeTo: list.groups[index - 1].id, after: false) }
            }.disabled(index == 0)
            Button("下移") {
                list.perform { try list.moveGroup(group.id, relativeTo: list.groups[index + 1].id, after: true) }
            }.disabled(index + 2 >= list.groups.count)
            Divider()
            Button("删除分组…", role: .destructive) {
                list.deletingGroup = group
            }.disabled(!canDelete)
        }

        if let onExpandSidebar {
            Divider()
            Button("展开侧边栏", action: onExpandSidebar)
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
