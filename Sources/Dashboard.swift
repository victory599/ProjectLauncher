import SwiftUI
import AppKit
import UniformTypeIdentifiers
// 使用属性包装器，兼容没有 SwiftUIMacros 的命令行工具链
typealias ViewState<Value> = SwiftUI.State<Value>


extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let ink = Color(hex: 0x182536)
    static let muted = Color(hex: 0x67768A)
    static let blueButton = Color(hex: 0x2262DC)
    static let danger = Color(hex: 0xCC394A)
}

private extension Phase {
    var tint: Color {
        switch self {
        case .starting: return .blueButton
        case .running: return Color(hex: 0x087C5B)
        case .stopped: return .muted
        case .stopping: return Color(hex: 0xAC650A)
        case .failed: return .danger
        }
    }
    var dot: Color {
        switch self {
        case .starting: return .blueButton
        case .running: return Color(hex: 0x0DB684)
        case .stopped: return Color(hex: 0x94A2B3)
        default: return tint
        }
    }
}

private struct StatusDot: View {
    let color: Color
    var size: CGFloat = 7
    var pulsing = false
    @ViewState private var expanded = false

    var body: some View {
        ZStack {
            if pulsing {
                Circle()
                    .fill(color.opacity(expanded ? 0.14 : 0.42))
                    .frame(width: size * (expanded ? 2.1 : 1.15), height: size * (expanded ? 2.1 : 1.15))
                    .animation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true), value: expanded)
                    .onAppear { expanded = true }
                    .onDisappear { expanded = false }
            }
            Circle().fill(color).frame(width: size, height: size)
        }
        .frame(width: size, height: size)
    }
}

struct ActionStyle: ButtonStyle {
    var fill: Color?
    var tint: Color?
    var small = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 12 : 13, weight: .medium))
            .foregroundStyle(tint ?? (fill == nil ? Color.ink : .white))
            .padding(.horizontal, small ? 10 : 15)
            .frame(height: small ? 32 : 36)
            .background(fill ?? .white, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(fill == nil ? Color(hex: 0xD9E0EA) : Color.clear))
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.42 : configuration.isPressed ? 0.70 : 1)
            .pointerCursor(enabled)
    }
}

struct Dashboard: View {
    private static let defaultSidebarWidth: CGFloat = 356
    private static let minSidebarWidth: CGFloat = 290
    private static let maxSidebarWidth: CGFloat = 540
    private static let collapsedSidebarWidth: CGFloat = 74
    private static let minDetailWidth: CGFloat = 480

    @ObservedObject var list: ServiceList
    @ObservedObject private var lang = AppLanguage.shared
    @StateObject private var drag = SidebarDrag()
    @GestureState private var gestureActive = false
    @AppStorage("sidebarWidth") private var sidebarWidth: Double = Double(defaultSidebarWidth)
    @AppStorage("sidebarCollapsed") private var sidebarCollapsed = false
    @ViewState private var dragStartWidth: CGFloat?

    private func toggleSidebar() {
        drag.cancel()
        dragStartWidth = nil
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            sidebarCollapsed.toggle()
        }
    }

    var body: some View {
        let _ = lang.isEnglish
        GeometryReader { geometry in
            let maxAllowed = max(Self.minSidebarWidth, min(Self.maxSidebarWidth, geometry.size.width - Self.minDetailWidth))
            let clampedWidth = min(max(CGFloat(sidebarWidth), Self.minSidebarWidth), maxAllowed)
            HStack(spacing: 0) {
                if sidebarCollapsed {
                    CollapsedSidebarRail(list: list, expand: toggleSidebar)
                        .frame(width: Self.collapsedSidebarWidth)
                        .background(Color(hex: 0xEEF2F7))
                    Rectangle().fill(Color(hex: 0xDCE3EE)).frame(width: 1)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 10) {
                            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 39, height: 39)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L(launcherName, productName)).font(.system(size: 18, weight: .semibold)).lineLimit(1)
                                Text(L(productName, "Local Service Manager")).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.muted).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Button { toggleSidebar() } label: {
                                Image(systemName: "sidebar.left")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Color.muted)
                                    .frame(width: 28, height: 26)
                                    .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 7))
                                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(hex: 0xD7E0EC)))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .pointerCursor()
                            .keyboardShortcut("\\", modifiers: .command)
                            .help(L("收起侧边栏 (⌘\\)", "Collapse Sidebar (⌘\\)"))
                            .accessibilityLabel(L("收起侧边栏", "Collapse Sidebar"))
                        }
                        .padding(.horizontal, 17).padding(.top, 44)
                        HStack(spacing: 7) {
                            Text(L("服务列表", "Services")).font(.system(size: 13, weight: .medium))
                            Text("\(list.services.count)").font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Color(hex: 0xDFE6F0), in: Capsule())
                            Spacer()
                            Button { list.editingGroup = ServiceGroup() } label: {
                                Image(systemName: "folder.badge.plus").font(.system(size: 16, weight: .medium))
                                    .frame(width: 30, height: 26).contentShape(Rectangle())
                            }.buttonStyle(.plain).pointerCursor()
                                .help(L("新建分组 (⇧⌘N)", "New Group (⇧⌘N)")).accessibilityLabel(L("新建分组", "New Group"))
                            Button { list.editing = ServiceConfig() } label: {
                                Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                                    .frame(width: 26, height: 26).background(.white, in: RoundedRectangle(cornerRadius: 7))
                                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(hex: 0xD7E0EC)))
                            }.buttonStyle(.plain).pointerCursor()
                                .help(L("添加服务 (⌘N)", "Add Service (⌘N)")).accessibilityLabel(L("添加服务", "Add Service")).keyboardShortcut("n")
                        }
                        .foregroundStyle(Color.muted).padding(.horizontal, 21).padding(.top, 24).padding(.bottom, 10)
                        ScrollViewReader { proxy in
                            ScrollView {
                                VStack(spacing: SidebarMetrics.groupSpacing) {
                                    ForEach(drag.displayGroups(from: list)) { group in
                                        GroupSection(group: group, list: list)
                                    }
                                }
                                .padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 10)
                                .background(ThinScrollbarEnabler())
                                .coordinateSpace(name: "serviceList")
                                .overlay(alignment: .topLeading) {
                                    DragFloatingPreview(list: list)
                                }
                                .simultaneousGesture(
                                    DragGesture(minimumDistance: 4, coordinateSpace: .named("serviceList"))
                                        .updating($gestureActive) { _, state, _ in state = true }
                                        .onChanged { value in
                                            drag.handleChanged(startLocation: value.startLocation, location: value.location, list: list)
                                        }
                                        .onEnded { value in
                                            drag.handleEnded(location: value.location, list: list)
                                        }
                                )
                                .onChange(of: gestureActive) { _, active in
                                    if !active {
                                        DispatchQueue.main.async {
                                            if !gestureActive && drag.isDragging { drag.cancel() }
                                        }
                                    }
                                }
                                .environmentObject(drag).environmentObject(list)
                            }
                            .onChange(of: list.selection) { _, id in
                                if let id { proxy.scrollTo(id) }
                            }
                        }
                        VStack(alignment: .leading, spacing: 16) {
                            Divider()
                            HStack {
                                let startingCount = list.services.filter { $0.phase == .starting }.count
                                let runningCount = list.services.filter { $0.phase == .running }.count
                                StatusDot(
                                    color: list.active.isEmpty ? Phase.stopped.dot : (runningCount > 0 ? Phase.running.dot : Phase.starting.dot),
                                    size: 7,
                                    pulsing: startingCount > 0
                                )
                                Text(startingCount > 0
                                     ? L("\(runningCount) 运行中 · \(startingCount) 启动中", "\(runningCount) running · \(startingCount) starting")
                                     : L("\(list.active.count) / \(list.services.count) 运行中", "\(list.active.count) / \(list.services.count) running"))
                                    .font(.system(size: 12)).foregroundStyle(Color.muted)
                            }
                            HStack(spacing: 8) {
                                Button { list.startAll() } label: {
                                    HStack(spacing: 5) { Image(systemName: "play.fill"); Text(L("全部启动", "Start All")) }.frame(maxWidth: .infinity)
                                }.disabled(list.active.count == list.services.count)
                                Button { list.stopAll() } label: {
                                    HStack(spacing: 5) { Image(systemName: "stop.fill"); Text(L("全部停止", "Stop All")) }.frame(maxWidth: .infinity)
                                }.disabled(list.active.isEmpty && !list.hasLaunches)
                            }.buttonStyle(ActionStyle(small: true))
                        }.padding(.horizontal, 18).padding(.bottom, 22)
                    }
                    .frame(width: clampedWidth)
                    .background(Color(hex: 0xEEF2F7))
                    SplitDivider(
                        active: dragStartWidth != nil,
                        onDragChanged: { translationX in
                            if dragStartWidth == nil { dragStartWidth = clampedWidth }
                            let next = (dragStartWidth ?? clampedWidth) + translationX
                            sidebarWidth = Double(min(max(next, Self.minSidebarWidth), maxAllowed))
                        },
                        onDragEnded: { dragStartWidth = nil },
                        onReset: {
                            withAnimation(.easeOut(duration: 0.18)) {
                                sidebarWidth = Double(Self.defaultSidebarWidth)
                            }
                        }
                    )
                }
                if let service = list.current {
                    ServiceDetail(service: service, list: list).id(service.id)
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "folder.badge.plus").font(.system(size: 34, weight: .medium))
                            .foregroundStyle(Color.blueButton).frame(width: 80, height: 80)
                            .background(Color(hex: 0xEBF2FF), in: RoundedRectangle(cornerRadius: 22))
                        Text(L("添加第一个服务", "Add Your First Service")).font(.system(size: 22, weight: .semibold)).padding(.top, 6)
                        Text(L("选择项目目录，填写启动命令。不同项目的服务可以同时运行。",
                               "Pick a project directory or JAR file and set a startup command. Multiple services can run at once."))
                            .font(.system(size: 14)).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                        Button { list.editing = ServiceConfig() } label: {
                            Label(L("添加服务", "Add Service"), systemImage: "plus")
                        }.buttonStyle(ActionStyle(fill: .blueButton)).padding(.top, 8)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .coordinateSpace(name: "dashboardRoot")
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(minWidth: 940, minHeight: 560)
        .background(.white)
        .foregroundStyle(Color.ink)
        .ignoresSafeArea()
        .disabled(list.quitting)
        .sheet(item: $list.editing) { config in ServiceEditor(list: list, draft: config) }
        .sheet(item: $list.editingGroup) { group in GroupEditor(list: list, draft: group) }
        .alert(L("操作未完成", "Action Not Completed"), isPresented: Binding(get: { list.message != nil }, set: { if !$0 { list.message = nil } })) {
            Button(L("知道了", "OK")) { list.message = nil }
        } message: { Text(list.message ?? "") }
        .alert(L("移除「\(list.deleting?.name ?? "")」？", "Remove \"\(list.deleting?.name ?? "")\"?"),
               isPresented: Binding(get: { list.deleting != nil }, set: { if !$0 { list.deleting = nil } })) {
            Button(L("移除", "Remove"), role: .destructive) {
                if let id = list.deleting?.id { list.perform { try list.remove(id) } }
            }
            Button(L("取消", "Cancel"), role: .cancel) { list.deleting = nil }
        } message: { Text(L("只从启动器中移除，项目文件会保留。", "Only removed from the launcher. Project files stay intact.")) }
        .alert(L("删除「\(list.deletingGroup?.displayName ?? "")」分组？", "Delete group \"\(list.deletingGroup?.displayName ?? "")\"?"),
               isPresented: Binding(get: { list.deletingGroup != nil }, set: { if !$0 { list.deletingGroup = nil } })) {
            Button(L("删除分组", "Delete Group"), role: .destructive) {
                if let id = list.deletingGroup?.id { list.perform { try list.removeGroup(id) } }
            }
            Button(L("取消", "Cancel"), role: .cancel) { list.deletingGroup = nil }
        } message: {
            let count = list.deletingGroup.map { list.members(of: $0.id).count } ?? 0
            Text(count == 0
                 ? L("将删除该分组，项目文件会保留。", "This group will be removed. Project files stay intact.")
                 : L("将同时从启动器中移除该分组下的 \(count) 个服务，项目文件会保留。",
                     "This will also remove \(count) service(s) in this group from the launcher. Project files stay intact."))
        }
    }
}

private struct DragFloatingPreview: View {
    @ObservedObject var list: ServiceList
    @EnvironmentObject private var drag: SidebarDrag

    var body: some View {
        if let active = drag.activeItem {
            Group {
                switch active {
                case .group(let id):
                    if let group = list.groups.first(where: { $0.id == id }) {
                        let members = list.members(of: id)
                        GroupDragPreviewCard(group: group, active: members.filter(\.active).count, total: members.count)
                    }
                case .service(let id):
                    if let service = list.services.first(where: { $0.id == id }) {
                        ServiceDragPreviewRow(service: service, list: list)
                    }
                default:
                    EmptyView()
                }
            }
            .frame(width: max(drag.floatingWidth, 160))
            .scaleEffect(1.015)
            .offset(x: drag.floatingX, y: drag.floatingY)
            .allowsHitTesting(false)
            .zIndex(100)
        }
    }
}

private struct ServiceDragPreviewRow: View {
    @ObservedObject var service: Service
    @ObservedObject var list: ServiceList
    @ObservedObject private var lang = AppLanguage.shared
    private var run: GroupLaunch? { list.launch(in: service.config.groupKey) }
    private var waiting: Bool { run?.current?.id == service.id && run?.restarting == false }
    private var status: String {
        if waiting && run?.failure != nil {
            return service.active ? L("未就绪 · 进程仍在运行", "Not ready · still running") : service.phase.title
        }
        if waiting { return service.phase == .starting ? L("启动中", "Starting") : L("等待就绪", "Waiting") }
        if !service.active, let run, run.members.dropFirst(run.index).contains(where: { $0.id == service.id }) {
            return L("排队中", "Queued")
        }
        return service.phase.title
    }
    private var dotColor: Color {
        if waiting && run?.failure != nil { return .danger }
        if waiting { return .blueButton }
        return service.phase.dot
    }
    private var textColor: Color {
        if waiting && run?.failure != nil { return .danger }
        if waiting { return .blueButton }
        return service.phase.tint
    }
    private var isPulsing: Bool {
        (waiting && run?.failure == nil) || service.phase == .starting
    }

    var body: some View {
        HStack(spacing: 6) {
            VStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 2.5) {
                        Circle().frame(width: 2.5, height: 2.5)
                        Circle().frame(width: 2.5, height: 2.5)
                    }
                }
            }
            .foregroundStyle(Color.blueButton)
            .frame(width: 16, height: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(service.config.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1).truncationMode(.middle)
                HStack(spacing: 5) {
                    StatusDot(color: dotColor, size: 6.5, pulsing: isPulsing)
                    Text(status).font(.system(size: 11))
                        .foregroundStyle(textColor)
                    if let port = service.address?.port {
                        Text("· " + String(port)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.muted)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(height: SidebarMetrics.serviceHeight)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.blueButton, lineWidth: 1.5))
        .shadow(color: Color.ink.opacity(0.16), radius: 10, x: 0, y: 5)
    }
}

struct ServiceRow: View {
    @ObservedObject var service: Service
    @ObservedObject var list: ServiceList
    let selected: Bool
    @ObservedObject private var lang = AppLanguage.shared
    @EnvironmentObject private var drag: SidebarDrag
    @ViewState private var hovered = false
    @ViewState private var deleteHovered = false
    private var run: GroupLaunch? { list.launch(in: service.config.groupKey) }
    private var waiting: Bool { run?.current?.id == service.id && run?.restarting == false }
    private var canToggle: Bool { service.phase != .stopping && (service.active || run == nil) }
    private var canDelete: Bool { !service.active && run == nil }
    private var canRestart: Bool { (service.phase == .starting || service.phase == .running) && run == nil }
    private var isBeingDragged: Bool { drag.activeItem == .service(service.id) }
    private var status: String {
        if waiting && run?.failure != nil {
            return service.active ? L("未就绪 · 进程仍在运行", "Not ready · still running") : service.phase.title
        }
        if waiting { return service.phase == .starting ? L("启动中", "Starting") : L("等待就绪", "Waiting") }
        if !service.active, let run, run.members.dropFirst(run.index).contains(where: { $0.id == service.id }) {
            return L("排队中", "Queued")
        }
        return service.phase.title
    }
    private var dotColor: Color {
        if waiting && run?.failure != nil { return .danger }
        if waiting { return .blueButton }
        return service.phase.dot
    }
    private var textColor: Color {
        if waiting && run?.failure != nil { return .danger }
        if waiting { return .blueButton }
        return service.phase.tint
    }
    private var isPulsing: Bool {
        (waiting && run?.failure == nil) || service.phase == .starting
    }

    var body: some View {
        if isBeingDragged {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.blueButton.opacity(0.07))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.blueButton.opacity(0.65), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])))
                .frame(height: SidebarMetrics.serviceHeight)
        } else {
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(selected ? Color.blueButton : .clear)
                    .frame(width: 3, height: 22)
                    .padding(.leading, 3)
                HStack(spacing: 2) {
                    DragGrip(item: .service(service.id), compact: true)
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(service.config.name).font(.system(size: 13, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Color(hex: 0x1647A8) : .ink)
                                .lineLimit(1).truncationMode(.middle)
                            HStack(spacing: 5) {
                                StatusDot(color: dotColor, size: 6.5, pulsing: isPulsing)
                                Text(status).font(.system(size: 11))
                                    .foregroundStyle(textColor)
                                if let port = service.address?.port {
                                    Text("· " + String(port)).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Color.muted)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 2).frame(height: SidebarMetrics.serviceHeight).contentShape(Rectangle())
                    .onTapGesture {
                        guard !drag.suppressClick else { return }
                        list.selection = service.id
                    }
                    .pointerCursor()
                    .accessibilityAddTraits(.isButton)
                    .help("\(service.config.name)\n\(service.config.directory)\n\(service.config.command)")
                }
                .trackDragArea(.service(service.id))
                Button {
                    list.selection = service.id
                    list.toggle(service)
                } label: {
                    Image(systemName: service.active ? "stop.fill" : "play.fill")
                        .font(.system(size: 10.5)).foregroundStyle(service.active ? .danger : Color.blueButton)
                        .frame(width: 25, height: 25)
                        .background(selected || hovered ? Color.white : Color(hex: 0xF3F6FA), in: Circle())
                        .overlay(Circle().strokeBorder(Color(hex: 0xE1E7F0)))
                }
                .padding(.trailing, 4)
                .pointerCursor(canToggle)
                .disabled(!canToggle)
                .help((service.active ? L("停止 ", "Stop ") : L("启动 ", "Start ")) + service.config.name)
                .accessibilityLabel((service.active ? L("停止 ", "Stop ") : L("启动 ", "Start ")) + service.config.name)
                Button {
                    list.selection = service.id
                    service.stop(restart: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.ink)
                        .frame(width: 25, height: 25)
                        .background(selected || hovered ? Color.white : Color(hex: 0xF3F6FA), in: Circle())
                        .overlay(Circle().strokeBorder(Color(hex: 0xE1E7F0)))
                }
                .padding(.trailing, 5)
                .pointerCursor(canRestart)
                .disabled(!canRestart)
                .opacity(canRestart ? 1 : (hovered || selected ? 0.35 : 0.22))
                .help(canRestart
                      ? L("重启 ", "Restart ") + service.config.name
                      : (run != nil ? L("启动任务进行中，暂不可重启", "Cannot restart while group launch is active")
                         : L("启动中或运行中可重启", "Available while starting or running")))
                .accessibilityLabel(L("重启 ", "Restart ") + service.config.name)
                Button {
                    list.deleting = service.config
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(deleteHovered && canDelete ? Color.danger : Color.muted)
                        .frame(width: 22, height: 22)
                        .background(deleteHovered && canDelete ? Color.danger.opacity(0.12) : .clear, in: Circle())
                        .contentShape(Rectangle())
                }
                .pointerCursor(canDelete)
                .disabled(!canDelete)
                .opacity(canDelete ? (hovered || selected || deleteHovered ? 0.92 : 0.36) : (hovered || selected ? 0.25 : 0.12))
                .onHover { deleteHovered = $0 }
                .padding(.trailing, 6)
                .help(service.active
                      ? L("停止后可移除", "Stop service before removing")
                      : (run != nil ? L("取消启动任务后可移除", "Cancel active launch before removing")
                         : L("移除 ", "Remove ") + service.config.name))
                .accessibilityLabel(L("移除 ", "Remove ") + service.config.name)
            }
            .buttonStyle(.plain)
            .frame(height: SidebarMetrics.serviceHeight)
            .background(selected ? Color(hex: 0xE6F0FF) : hovered ? Color(hex: 0xF3F6FB) : .clear,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(selected ? Color(hex: 0xBDD5FA) : .clear, lineWidth: 1))
            .onHover { hovered = $0 }
            .contextMenu {
                Button(service.active ? L("停止服务", "Stop Service") : L("启动服务", "Start Service")) {
                    list.selection = service.id
                    list.toggle(service)
                }.disabled(!canToggle)
                Button(L("重启服务", "Restart Service")) {
                    list.selection = service.id
                    service.stop(restart: true)
                }.disabled(!canRestart)
                Button(L("清空日志", "Clear Logs")) { service.clear() }.disabled(service.log.isEmpty)
                Divider()
                Button(L("编辑服务…", "Edit Service…")) { list.editing = service.config }.disabled(service.active)
                Button(L("在访达中打开", "Reveal in Finder")) { NSWorkspace.shared.open(URL(fileURLWithPath: service.config.directory, isDirectory: true)) }
                Divider()
                ServiceMoveMenu(service: service, list: list)
                Divider()
                Button(L("移除服务…", "Remove Service…"), role: .destructive) { list.deleting = service.config }.disabled(!canDelete)
            }
        }
    }
}

private struct ServiceDetail: View {
    @ObservedObject var service: Service
    @ObservedObject var list: ServiceList
    @ObservedObject private var lang = AppLanguage.shared
    private var group: ServiceGroup? { list.groups.first { $0.id == service.config.groupKey } }
    private var canDelete: Bool { !service.active && list.launch(in: service.config.groupKey) == nil }
    var body: some View {
        let _ = lang.isEnglish
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(service.config.name).font(.system(size: 24, weight: .semibold)).lineLimit(1)
                    .truncationMode(.middle).help(service.config.name)
                HStack(spacing: 6) {
                    StatusDot(color: service.phase.dot, size: 7, pulsing: service.phase == .starting)
                    Text(service.phase.title).font(.system(size: 12, weight: .medium))
                }.foregroundStyle(service.phase.tint).padding(.vertical, 5).padding(.horizontal, 10)
                    .background(service.phase.tint.opacity(0.10), in: Capsule()).fixedSize()
                Spacer(minLength: 4)
                let canRestart = (service.phase == .starting || service.phase == .running) && list.launch(in: service.config.groupKey) == nil
                Button {
                    list.toggle(service)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: service.active ? "stop.fill" : "play.fill").font(.system(size: 12))
                        Text(service.active ? L("停止服务", "Stop") : L("启动服务", "Start"))
                    }
                }
                .fixedSize().buttonStyle(ActionStyle(fill: service.active ? .danger : .blueButton))
                .disabled(service.phase == .stopping || (!service.active && list.launch(in: service.config.groupKey) != nil)).keyboardShortcut("r")
                .help(L("启动或停止当前服务 (⌘R)", "Start or stop current service (⌘R)"))
                Button { service.stop(restart: true) } label: {
                    HStack(spacing: 6) { Image(systemName: "arrow.clockwise"); Text(L("重启", "Restart")) }
                }.buttonStyle(ActionStyle()).disabled(!canRestart).fixedSize()
                    .help(canRestart ? L("重启当前服务", "Restart current service") : L("启动中或运行中可重启", "Available while starting or running"))
                Rectangle().fill(Color(hex: 0xDCE3EE)).frame(width: 1, height: 20).padding(.horizontal, 2)
                Button { list.editing = service.config } label: {
                    Image(systemName: "pencil").font(.system(size: 15))
                }.buttonStyle(ActionStyle()).disabled(service.active)
                    .help(service.active ? L("停止后可编辑", "Stop service before editing") : L("编辑服务", "Edit service"))
                    .accessibilityLabel(L("编辑服务", "Edit service"))
                Button { list.deleting = service.config } label: {
                    Image(systemName: "trash").font(.system(size: 14))
                }.buttonStyle(ActionStyle(tint: .danger)).disabled(!canDelete)
                    .help(service.active ? L("停止后可移除", "Stop service before removing") : L("移除服务", "Remove service"))
                    .accessibilityLabel(L("移除服务", "Remove service"))
            }
            HStack(spacing: 14) {
                if let group {
                    HStack(spacing: 5) {
                        Image(systemName: group.isUngrouped ? "tray.fill" : "folder.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(group.isUngrouped ? Color.muted : Color.blueButton)
                        Text(group.displayName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.ink.opacity(0.8))
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color(hex: 0xEFF3F9), in: Capsule())
                    .fixedSize()
                }
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: service.config.directory, isDirectory: true))
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "folder")
                        Text((service.config.directory as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                .foregroundStyle(Color.muted).pointerCursor()
                .help(L("在访达中打开 \(service.config.directory)", "Reveal \(service.config.directory) in Finder"))
                Spacer(minLength: 0)
                if let url = service.address {
                    Button { NSWorkspace.shared.open(url) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.up.right.square")
                            Text(url.absoluteString).lineLimit(1).truncationMode(.tail)
                        }
                    }.foregroundStyle(Color.blueButton).pointerCursor()
                        .help(L("在浏览器中打开 \(url.absoluteString)", "Open \(url.absoluteString) in browser"))
                }
            }.buttonStyle(.plain).font(.system(size: 13)).padding(.top, 12)
            Console(service: service).padding(.top, 23)
        }.padding(.top, 45).padding(.bottom, 24).padding(.horizontal, 26)
    }
}

private struct ServiceEditor: View {
    @ObservedObject var list: ServiceList
    @ObservedObject private var lang = AppLanguage.shared
    @ViewState var draft: ServiceConfig
    @ViewState private var error: String?
    @ViewState private var confirm = false
    @ViewState private var detectedCommands = [String]()
    @ViewState private var lastAutoCommand: String?
    private var existing: Bool { list.services.contains { $0.id == draft.id } }

    var body: some View {
        let _ = lang.isEnglish
        VStack(alignment: .leading, spacing: 14) {
            Text(existing ? L("编辑服务", "Edit Service") : L("添加服务", "Add Service"))
                .font(.system(size: 21, weight: .semibold))
            VStack(alignment: .leading, spacing: 7) {
                Text(L("服务名称", "Service Name"))
                TextField(L("例如：商城后台", "e.g. Admin Dashboard"), text: $draft.name)
            }
            Picker(L("所属分组", "Group"), selection: $draft.groupID) {
                ForEach(list.groups) { group in
                    Text(group.displayName).tag(group.isUngrouped ? nil as UUID? : Optional(group.id))
                }
            }.pointerCursor()
            VStack(alignment: .leading, spacing: 7) {
                Text(L("项目目录 / JAR", "Project Directory / JAR"))
                HStack {
                    TextField(L("选择项目文件夹，或点击右侧选 JAR", "Pick a project folder or JAR file"), text: $draft.directory)
                    Button(L("选择目录…", "Folder…")) { pickDirectory() }.pointerCursor()
                    Button(L("选 JAR…", "JAR…")) { pickJar() }.pointerCursor()
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                Text(L("启动命令", "Startup Command"))
                HStack {
                    TextField(L("输入启动命令", "Enter startup command"), text: $draft.command)
                        .font(.system(size: 14, design: .monospaced))
                    Menu(L("常用命令", "Presets")) {
                        if !detectedCommands.isEmpty {
                            Section(L("当前目录识别", "Detected in Folder")) {
                                ForEach(detectedCommands, id: \.self) { command in
                                    Button(command) {
                                        draft.command = command
                                        lastAutoCommand = nil
                                    }
                                }
                            }
                        }
                        Section("Java / Spring Boot") {
                            Button(L("选择 .jar 文件…", "Pick .jar File…")) { pickJar() }
                            ForEach(ServiceConfig.javaCommands, id: \.self) { command in
                                Button(command) {
                                    draft.command = command
                                    lastAutoCommand = nil
                                }
                            }
                        }
                        Section(L("前端 / Node.js", "Frontend / Node.js")) {
                            ForEach(ServiceConfig.commonCommands, id: \.self) { command in
                                Button(command) {
                                    draft.command = command
                                    lastAutoCommand = nil
                                }
                            }
                        }
                    }.fixedSize().pointerCursor()
                }
                Text(L("支持直接选择 .jar 文件自动填入 java -jar 命令，或自行输入前台启动命令。",
                       "Pick a .jar file to auto-fill java -jar, or enter any trusted foreground command."))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ReadinessEditor(draft: $draft)
            if let error { Text(error).foregroundStyle(Color.danger).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if existing {
                    Button(L("移除服务", "Remove Service"), role: .destructive) { confirm = true }
                        .foregroundStyle(Color.danger).pointerCursor()
                }
                Spacer()
                Button(L("取消", "Cancel")) { list.editing = nil }.keyboardShortcut(.cancelAction).pointerCursor()
                Button(existing ? L("保存", "Save") : L("添加", "Add")) {
                    do { try list.save(draft) } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).pointerCursor()
            }
        }
        .onAppear { refreshDetectedCommands(autoFill: false) }
        .onChange(of: draft.directory) { _, _ in refreshDetectedCommands(autoFill: !existing) }
        .textFieldStyle(.roundedBorder).controlSize(.large)
        .padding(24).frame(width: 520)
        .alert(L("移除这个服务？", "Remove this service?"), isPresented: $confirm) {
            Button(L("移除", "Remove"), role: .destructive) {
                do { try list.remove(draft.id) } catch { self.error = error.localizedDescription }
            }
            Button(L("取消", "Cancel"), role: .cancel) {}
        } message: { Text(L("只从启动器中移除，项目文件会保留。", "Only removed from the launcher. Project files stay intact.")) }
    }

    private func pickDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("选择目录", "Choose Folder")
        if !draft.directory.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: draft.directory)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        draft.directory = url.path
        if draft.name.isEmpty { draft.name = url.lastPathComponent }
        refreshDetectedCommands(autoFill: !existing)
    }

    private func pickJar() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = L("选择 JAR", "Choose JAR")
        if let jarType = UTType(filenameExtension: "jar") {
            panel.allowedContentTypes = [jarType]
        }
        if !draft.directory.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: draft.directory)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let imported = ProjectDetector.importJar(url)
        draft.directory = imported.directory
        draft.command = imported.command
        lastAutoCommand = imported.command
        if draft.name.isEmpty { draft.name = imported.suggestedName }
        refreshDetectedCommands(autoFill: false)
    }

    private func refreshDetectedCommands(autoFill: Bool) {
        let found = ProjectDetector.detectCommands(in: draft.directory)
        detectedCommands = found
        guard autoFill, let top = found.first else { return }
        let current = draft.command.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty || current == ServiceConfig.defaultCommand || current == lastAutoCommand {
            draft.command = top
            lastAutoCommand = top
        }
    }
}

@MainActor
final class CursorManager {
    static let shared = CursorManager()
    private var resizeTokens = Set<UUID>()
    private var handTokens = Set<UUID>()

    func setResize(_ active: Bool, token: UUID) {
        let changed = active ? resizeTokens.insert(token).inserted : (resizeTokens.remove(token) != nil)
        if changed { apply() }
    }

    func setHand(_ active: Bool, token: UUID) {
        let changed = active ? handTokens.insert(token).inserted : (handTokens.remove(token) != nil)
        if changed { apply() }
    }

    private func apply() {
        let desired: NSCursor = !resizeTokens.isEmpty ? .resizeLeftRight : (!handTokens.isEmpty ? .pointingHand : .arrow)
        desired.set()
    }
}

struct PointerCursorModifier: ViewModifier {
    var enabled: Bool
    @Environment(\.isEnabled) private var envEnabled
    @ViewState private var hovered = false
    @ViewState private var token = UUID()

    private var active: Bool { hovered && enabled && envEnabled }

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                hovered = inside
                CursorManager.shared.setHand(active, token: token)
            }
            .onChange(of: active) { _, next in
                CursorManager.shared.setHand(next, token: token)
            }
            .onDisappear {
                hovered = false
                CursorManager.shared.setHand(false, token: token)
            }
    }
}

extension View {
    func pointerCursor(_ enabled: Bool = true) -> some View {
        modifier(PointerCursorModifier(enabled: enabled))
    }
}

private struct SplitDivider: View {
    let active: Bool
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: () -> Void
    let onReset: () -> Void
    @ViewState private var hovered = false
    @ViewState private var token = UUID()

    var body: some View {
        Rectangle()
            .fill(active ? Color.blueButton : hovered ? Color.blueButton.opacity(0.55) : Color(hex: 0xDCE3EE))
            .frame(width: active || hovered ? 2 : 1)
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        hovered = inside
                        CursorManager.shared.setResize(hovered || active, token: token)
                    }
                    .onTapGesture(count: 2) { onReset() }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .named("dashboardRoot"))
                            .onChanged { value in onDragChanged(value.translation.width) }
                            .onEnded { _ in onDragEnded() }
                    )
                    .help(L("拖动调整侧边栏宽度，双击恢复默认", "Drag to resize sidebar, double-click to reset"))
            }
            .zIndex(10)
            .onChange(of: active) { _, next in
                CursorManager.shared.setResize(hovered || next, token: token)
            }
            .onDisappear {
                hovered = false
                CursorManager.shared.setResize(false, token: token)
            }
    }
}

private final class ThinScroller: NSScroller {
    private var isHovered = false
    private var tracking: NSTrackingArea?

    override class var isCompatibleWithOverlayScrollers: Bool { true }
    override var isOpaque: Bool { false }

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        8
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        needsDisplay = true
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func draw(_ dirtyRect: NSRect) {
        drawKnob()
    }

    override func drawKnob() {
        let knob = rect(for: .knob)
        guard knobProportion < 0.999, knob.width > 0, knob.height > 0 else { return }
        let pillWidth: CGFloat = isHovered ? 5 : 3.5
        let insetY: CGFloat = 2
        let availableHeight = max(0, bounds.height - insetY * 2)
        guard availableHeight > 0 else { return }
        let pillHeight = min(max(20, knob.height - insetY * 2), availableHeight)
        let x = bounds.maxX - pillWidth - 2
        let y = min(max(knob.minY + insetY, insetY), bounds.maxY - pillHeight - insetY)
        let pill = NSRect(x: x, y: y, width: pillWidth, height: pillHeight)
        let path = NSBezierPath(roundedRect: pill, xRadius: pillWidth / 2, yRadius: pillWidth / 2)
        NSColor(red: 0.42, green: 0.49, blue: 0.59, alpha: isHovered ? 0.62 : 0.38).setFill()
        path.fill()
    }
}

private struct ThinScrollbarEnabler: NSViewRepresentable {
    final class ObserverView: NSView {
        private var styleToken: NSObjectProtocol?

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            apply()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
            if window != nil && styleToken == nil {
                styleToken = NotificationCenter.default.addObserver(
                    forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                    object: nil, queue: .main
                ) { [weak self] _ in self?.apply() }
            }
        }

        deinit {
            if let styleToken { NotificationCenter.default.removeObserver(styleToken) }
        }

        func apply() {
            guard let scrollView = findScrollView() else { return }
            scrollView.scrollerStyle = .overlay
            scrollView.autohidesScrollers = true
            scrollView.hasHorizontalScroller = false
            if !(scrollView.verticalScroller is ThinScroller) {
                let scroller = ThinScroller()
                scroller.controlSize = .small
                scrollView.verticalScroller = scroller
                scrollView.tile()
            }
        }

        private func findScrollView() -> NSScrollView? {
            if let scroll = enclosingScrollView { return scroll }
            var current = superview
            while let view = current {
                if let scroll = view as? NSScrollView { return scroll }
                current = view.superview
            }
            return nil
        }
    }

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        DispatchQueue.main.async { view.apply() }
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        DispatchQueue.main.async { nsView.apply() }
    }
}

private struct CollapsedSidebarRail: View {
    @ObservedObject var list: ServiceList
    @ObservedObject private var lang = AppLanguage.shared
    let expand: () -> Void

    private var visibleGroups: [ServiceGroup] {
        list.groups.filter { !$0.isUngrouped || list.groups.count > 1 || !list.services.isEmpty }
    }

    var body: some View {
        let _ = lang.isEnglish
        VStack(spacing: 0) {
            Button(action: expand) {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.ink)
                    .frame(width: 38, height: 32)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: 0xD7E0EC)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .keyboardShortcut("\\", modifiers: .command)
            .help(L("展开侧边栏 (⌘\\)", "Expand Sidebar (⌘\\)"))
            .accessibilityLabel(L("展开侧边栏", "Expand Sidebar"))
            .padding(.top, 44)
            .padding(.bottom, 14)

            Divider().padding(.horizontal, 12)

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(visibleGroups) { group in
                        CollapsedGroupTile(group: group, list: list, onExpandSidebar: expand)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(ThinScrollbarEnabler())
            }

            VStack(spacing: 10) {
                Divider().padding(.horizontal, 4)
                let startingCount = list.services.filter { $0.phase == .starting }.count
                let runningCount = list.services.filter { $0.phase == .running }.count
                HStack(spacing: 4) {
                    StatusDot(
                        color: list.active.isEmpty ? Phase.stopped.dot : (runningCount > 0 ? Phase.running.dot : Phase.starting.dot),
                        size: 6,
                        pulsing: startingCount > 0
                    )
                    Text("\(list.active.count)/\(list.services.count)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.muted)
                }
                .help(startingCount > 0
                      ? L("\(runningCount) 运行中 · \(startingCount) 启动中", "\(runningCount) running · \(startingCount) starting")
                      : L("\(list.active.count) / \(list.services.count) 运行中", "\(list.active.count) / \(list.services.count) running"))

                HStack(spacing: 6) {
                    let canStartAll = list.active.count < list.services.count
                    Button { list.startAll() } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.blueButton)
                            .frame(width: 26, height: 26)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(hex: 0xD7E0EC)))
                    }
                    .buttonStyle(.plain)
                    .pointerCursor(canStartAll)
                    .disabled(!canStartAll)
                    .opacity(canStartAll ? 1 : 0.42)
                    .help(L("全部启动", "Start All"))
                    .accessibilityLabel(L("全部启动", "Start All"))

                    let canStopAll = !list.active.isEmpty || list.hasLaunches
                    Button { list.stopAll() } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.danger)
                            .frame(width: 26, height: 26)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(hex: 0xD7E0EC)))
                    }
                    .buttonStyle(.plain)
                    .pointerCursor(canStopAll)
                    .disabled(!canStopAll)
                    .opacity(canStopAll ? 1 : 0.42)
                    .help(L("全部停止", "Stop All"))
                    .accessibilityLabel(L("全部停止", "Stop All"))
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 20)
        }
    }
}

private struct CollapsedGroupTile: View {
    let group: ServiceGroup
    @ObservedObject var list: ServiceList
    @ObservedObject private var lang = AppLanguage.shared
    let onExpandSidebar: () -> Void
    @ViewState private var hovered = false

    private var members: [Service] { list.members(of: group.id) }
    private var active: Int { members.filter(\.active).count }
    private var run: GroupLaunch? { list.launch(in: group.id) }
    private var isRunningOrLaunching: Bool { active > 0 || run != nil }
    private var containsSelection: Bool { members.contains { $0.id == list.selection } }
    private var initial: String {
        group.displayName.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "?"
    }
    private var hasStarting: Bool { members.contains(where: { $0.phase == .starting }) || (run != nil && run?.failure == nil) }
    private var dotColor: Color {
        if run?.failure != nil || members.contains(where: { $0.phase == .failed }) { return .danger }
        if hasStarting { return .blueButton }
        if active > 0 { return Color(hex: 0x0DB684) }
        return Color(hex: 0x94A2B3)
    }
    private var canToggle: Bool { !members.isEmpty || isRunningOrLaunching }

    var body: some View {
        let _ = lang.isEnglish
        VStack(spacing: 0) {
            Button {
                selectGroupService()
            } label: {
                ZStack(alignment: .topTrailing) {
                    Text(initial)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(group.isUngrouped
                                         ? (containsSelection ? Color.ink : Color.muted)
                                         : (containsSelection ? .white : Color.blueButton))
                        .frame(width: 36, height: 36)
                        .background(group.isUngrouped
                                    ? (containsSelection ? Color(hex: 0xDCE3EE) : Color(hex: 0xEDF0F5))
                                    : (containsSelection ? Color.blueButton : Color(hex: 0xE6EFFD)),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    StatusDot(color: dotColor, size: 8, pulsing: hasStarting)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                        .offset(x: 2, y: -2)
                }
                .padding(.top, 7)
                .padding(.bottom, 6)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerCursor(!members.isEmpty)
            .disabled(members.isEmpty)
            .help(members.isEmpty
                  ? L("\(group.displayName)（暂无服务）", "\(group.displayName) (No services)")
                  : L("\(group.displayName)（\(active)/\(members.count) 运行中）\n点击切换查看组内服务",
                      "\(group.displayName) (\(active)/\(members.count) active)\nClick to cycle services in group"))
            .accessibilityLabel(L("\(group.displayName)，\(active)/\(members.count) 运行中",
                                  "\(group.displayName), \(active)/\(members.count) active"))

            Rectangle().fill(Color(hex: 0xE7EDF6)).frame(height: 1).padding(.horizontal, 6)

            Button {
                if isRunningOrLaunching {
                    list.stopGroup(group.id)
                } else {
                    list.startGroup(group.id)
                }
            } label: {
                Image(systemName: isRunningOrLaunching ? "stop.fill" : "play.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isRunningOrLaunching ? Color.danger : Color.blueButton)
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerCursor(canToggle)
            .disabled(!canToggle)
            .opacity(canToggle ? 1 : 0.35)
            .help(isRunningOrLaunching
                  ? L("停止「\(group.displayName)」", "Stop \"\(group.displayName)\"")
                  : L("启动「\(group.displayName)」", "Start \"\(group.displayName)\""))
            .accessibilityLabel((isRunningOrLaunching ? L("停止 ", "Stop ") : L("启动 ", "Start ")) + group.displayName)
        }
        .frame(width: 54)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
            .strokeBorder(containsSelection ? Color.blueButton.opacity(0.65) : (hovered ? Color(hex: 0xBDCBDF) : Color(hex: 0xD8E1EE)),
                          lineWidth: containsSelection ? 1.5 : 1))
        .shadow(color: Color.ink.opacity(0.045), radius: 2.5, x: 0, y: 1)
        .onHover { hovered = $0 }
        .contextMenu {
            GroupMenuContent(group: group, list: list, onExpandSidebar: onExpandSidebar)
        }
    }

    private func selectGroupService() {
        guard !members.isEmpty else { return }
        if let currentIndex = members.firstIndex(where: { $0.id == list.selection }) {
            list.selection = members[(currentIndex + 1) % members.count].id
        } else {
            list.selection = members.first?.id
        }
    }
}
