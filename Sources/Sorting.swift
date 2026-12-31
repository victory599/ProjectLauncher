import SwiftUI

enum SidebarMetrics {
    static let groupSpacing: CGFloat = 12
    static let serviceSpacing: CGFloat = 4
    static let serviceHeight: CGFloat = 50
    static let emptyHeight: CGFloat = 38
}

enum SidebarItem: Hashable {
    case group(UUID), section(UUID), service(UUID), empty(UUID)
}

/// 侧边栏拖拽状态：拖动时实时计算并动画预览新顺序，松手后一次性提交
final class SidebarDrag: ObservableObject {
    private var frameEntries: [SidebarItem: (token: UUID, rect: CGRect)] = [:]
    private var dragAreaEntries: [SidebarItem: (token: UUID, rect: CGRect)] = [:]

    func setFrame(_ rect: CGRect, for item: SidebarItem, token: UUID) {
        frameEntries[item] = (token, rect)
    }

    func removeFrame(for item: SidebarItem, token: UUID) {
        if frameEntries[item]?.token == token { frameEntries[item] = nil }
    }

    func setDragArea(_ rect: CGRect, for item: SidebarItem, token: UUID) {
        dragAreaEntries[item] = (token, rect)
    }

    func removeDragArea(for item: SidebarItem, token: UUID) {
        if dragAreaEntries[item]?.token == token { dragAreaEntries[item] = nil }
    }

    private func frame(for item: SidebarItem) -> CGRect? {
        frameEntries[item]?.rect
    }

    @Published private(set) var activeItem: SidebarItem?
    @Published private(set) var floatingX: CGFloat = 0
    @Published private(set) var floatingY: CGFloat = 0
    @Published private(set) var floatingWidth: CGFloat = 0
    @Published private(set) var previewGroupOrder: [UUID]?
    @Published private(set) var previewGroupMembers: [UUID: [UUID]]?
    @Published private(set) var hoveredCollapsedGroup: UUID?

    private var ignoredGesture = false
    private var lastEndedAt: TimeInterval = 0
    private var listTopY: CGFloat = 0
    private var pointerOffsetY: CGFloat = 0
    private var collapsedGroups: Set<UUID> = []
    private var groupCardHeights: [UUID: CGFloat] = [:]
    private var groupChromeHeights: [UUID: CGFloat] = [:]
    private var groupBodyTopOffsets: [UUID: CGFloat] = [:]

    var isDragging: Bool { activeItem != nil }
    var suppressClick: Bool {
        activeItem != nil || (ProcessInfo.processInfo.systemUptime - lastEndedAt) < 0.18
    }

    func displayGroups(from list: ServiceList) -> [ServiceGroup] {
        let visible = list.groups.filter { !$0.isUngrouped || list.groups.count > 1 || !list.services.isEmpty }
        guard let order = previewGroupOrder else { return visible }
        let byID = Dictionary(uniqueKeysWithValues: visible.map { ($0.id, $0) })
        return order.compactMap { byID[$0] }
    }

    func displayMembers(of groupID: UUID, from list: ServiceList) -> [Service] {
        guard let map = previewGroupMembers, let ids = map[groupID] else {
            return list.members(of: groupID)
        }
        let byID = Dictionary(uniqueKeysWithValues: list.services.map { ($0.id, $0) })
        return ids.compactMap { byID[$0] }
    }

    func handleChanged(startLocation: CGPoint, location: CGPoint, list: ServiceList) {
        if ignoredGesture { return }
        if activeItem == nil {
            guard let hit = hitDraggableItem(at: startLocation) else {
                ignoredGesture = true
                return
            }
            begin(hit, startLocation: startLocation, list: list)
        }
        update(location: location)
    }

    func handleEnded(location: CGPoint, list: ServiceList) {
        defer { ignoredGesture = false }
        guard let item = activeItem else { return }
        update(location: location)
        let order = previewGroupOrder
        let membersMap = previewGroupMembers
        let collapsedTarget = hoveredCollapsedGroup
        lastEndedAt = ProcessInfo.processInfo.systemUptime

        list.perform {
            switch item {
            case .group(let id):
                guard let order, let idx = order.firstIndex(of: id) else { return }
                let currentVisible = list.groups
                    .filter { !$0.isUngrouped || list.groups.count > 1 || !list.services.isEmpty }
                    .map(\.id)
                guard currentVisible != order else { return }
                if idx > 0 {
                    try list.moveGroup(id, relativeTo: order[idx - 1], after: true)
                } else if order.count > 1 {
                    try list.moveGroup(id, relativeTo: order[1], after: false)
                }
            case .service(let id):
                if let collapsedTarget {
                    try list.moveService(id, to: collapsedTarget)
                } else if let order, let membersMap,
                          let targetGroupID = order.first(where: { membersMap[$0]?.contains(id) == true }),
                          let destMembers = membersMap[targetGroupID],
                          let idx = destMembers.firstIndex(of: id) {
                    let currentGroupID = list.services.first(where: { $0.id == id })?.config.groupKey
                    let currentMembers = list.members(of: targetGroupID).map(\.id)
                    guard currentGroupID != targetGroupID || currentMembers != destMembers else { return }
                    if idx + 1 < destMembers.count {
                        try list.moveService(id, to: targetGroupID, relativeTo: destMembers[idx + 1], after: false)
                    } else if idx > 0 {
                        try list.moveService(id, to: targetGroupID, relativeTo: destMembers[idx - 1], after: true)
                    } else {
                        try list.moveService(id, to: targetGroupID)
                    }
                }
            default:
                break
            }
        }
        clearState()
    }

    func cancel() {
        ignoredGesture = false
        guard activeItem != nil else { return }
        lastEndedAt = ProcessInfo.processInfo.systemUptime
        clearState()
    }

    private func clearState() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
            activeItem = nil
            previewGroupOrder = nil
            previewGroupMembers = nil
            hoveredCollapsedGroup = nil
        }
    }

    private func hitDraggableItem(at point: CGPoint) -> SidebarItem? {
        for (item, entry) in dragAreaEntries {
            if case .service = item, entry.rect.insetBy(dx: -2, dy: -2).contains(point) {
                return item
            }
        }
        for (item, entry) in dragAreaEntries {
            if case .group(let id) = item, id != ServiceGroup.ungrouped.id,
               entry.rect.insetBy(dx: -2, dy: -2).contains(point) {
                return item
            }
        }
        return nil
    }

    private func begin(_ item: SidebarItem, startLocation: CGPoint, list: ServiceList) {
        let visible = list.groups.filter { !$0.isUngrouped || list.groups.count > 1 || !list.services.isEmpty }
        let order = visible.map(\.id)
        var membersMap: [UUID: [UUID]] = [:]
        var collapsed: Set<UUID> = []
        var cardHeights: [UUID: CGFloat] = [:]
        var chromeHeights: [UUID: CGFloat] = [:]
        var bodyTopOffsets: [UUID: CGFloat] = [:]

        for group in visible {
            let members = list.members(of: group.id)
            membersMap[group.id] = members.map(\.id)
            if group.collapsed { collapsed.insert(group.id) }
            let secRect = frame(for: .section(group.id)) ?? CGRect(x: 12, y: 0, width: 292, height: 80)
            cardHeights[group.id] = secRect.height
            if !group.collapsed {
                let count = members.count
                let contentH: CGFloat = count > 0
                    ? CGFloat(count) * SidebarMetrics.serviceHeight + CGFloat(max(0, count - 1)) * SidebarMetrics.serviceSpacing
                    : SidebarMetrics.emptyHeight
                chromeHeights[group.id] = max(0, secRect.height - contentH)
                if let first = members.first, let firstRect = frame(for: .service(first.id)) {
                    bodyTopOffsets[group.id] = max(0, firstRect.minY - secRect.minY)
                } else if let emptyRect = frame(for: .empty(group.id)) {
                    bodyTopOffsets[group.id] = max(0, emptyRect.minY - secRect.minY)
                } else if let headerRect = frame(for: .group(group.id)) {
                    bodyTopOffsets[group.id] = headerRect.height + 8
                } else {
                    bodyTopOffsets[group.id] = 74
                }
            }
        }

        listTopY = order.first.flatMap { frame(for: .section($0))?.minY } ?? 0
        collapsedGroups = collapsed
        groupCardHeights = cardHeights
        groupChromeHeights = chromeHeights
        groupBodyTopOffsets = bodyTopOffsets
        previewGroupOrder = order
        previewGroupMembers = membersMap
        hoveredCollapsedGroup = nil

        let targetFrame: CGRect
        switch item {
        case .group(let id):
            targetFrame = frame(for: .group(id)) ?? frame(for: .section(id)) ?? CGRect(x: 12, y: startLocation.y - 24, width: 292, height: 64)
        case .service(let id):
            targetFrame = frame(for: .service(id)) ?? CGRect(x: 28, y: startLocation.y - 25, width: 266, height: SidebarMetrics.serviceHeight)
        default:
            targetFrame = CGRect(x: 12, y: startLocation.y - 25, width: 266, height: SidebarMetrics.serviceHeight)
        }
        pointerOffsetY = max(0, min(targetFrame.height, startLocation.y - targetFrame.minY))
        floatingX = targetFrame.minX
        floatingY = targetFrame.minY
        floatingWidth = targetFrame.width
        activeItem = item
    }

    private func update(location: CGPoint) {
        floatingY = location.y - pointerOffsetY
        switch activeItem {
        case .group(let draggedID):
            updateGroupOrder(draggedID: draggedID, probeY: location.y)
        case .service(let draggedID):
            updateServiceOrder(draggedID: draggedID, probeY: location.y)
        default:
            break
        }
    }

    private func updateGroupOrder(draggedID: UUID, probeY: CGFloat) {
        guard var order = previewGroupOrder else { return }

        func groupRanges(for ids: [UUID]) -> [(id: UUID, minY: CGFloat, maxY: CGFloat)] {
            var y = listTopY
            return ids.map { id in
                let h = groupCardHeights[id] ?? 80
                let r = (id: id, minY: y, maxY: y + h)
                y += h + SidebarMetrics.groupSpacing
                return r
            }
        }

        var movedUp = false
        while let idx = order.firstIndex(of: draggedID), idx > 0 {
            let prev = groupRanges(for: order)[idx - 1]
            if probeY < (prev.minY + prev.maxY) / 2 {
                order.swapAt(idx, idx - 1)
                movedUp = true
            } else { break }
        }

        var movedDown = false
        if !movedUp {
            let lastMovable = order.last == ServiceGroup.ungrouped.id ? order.count - 2 : order.count - 1
            while let idx = order.firstIndex(of: draggedID), idx < lastMovable {
                let next = groupRanges(for: order)[idx + 1]
                if probeY > (next.minY + next.maxY) / 2 {
                    order.swapAt(idx, idx + 1)
                    movedDown = true
                } else { break }
            }
        }

        if movedUp || movedDown {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                previewGroupOrder = order
            }
        }
    }

    private func updateServiceOrder(draggedID: UUID, probeY: CGFloat) {
        guard let order = previewGroupOrder, var membersMap = previewGroupMembers else { return }

        struct GroupLayout {
            let id: UUID
            let minY: CGFloat
            let maxY: CGFloat
            let collapsed: Bool
            let rows: [(id: UUID, minY: CGFloat, maxY: CGFloat)]
        }

        func computeLayout(_ map: [UUID: [UUID]]) -> [GroupLayout] {
            var y = listTopY
            return order.map { gid in
                if collapsedGroups.contains(gid) {
                    let h = groupCardHeights[gid] ?? 68
                    let layout = GroupLayout(id: gid, minY: y, maxY: y + h, collapsed: true, rows: [])
                    y += h + SidebarMetrics.groupSpacing
                    return layout
                }
                let ids = map[gid] ?? []
                let count = ids.count
                let contentH: CGFloat = count > 0
                    ? CGFloat(count) * SidebarMetrics.serviceHeight + CGFloat(max(0, count - 1)) * SidebarMetrics.serviceSpacing
                    : SidebarMetrics.emptyHeight
                let totalH = (groupChromeHeights[gid] ?? 74) + contentH
                let topOff = groupBodyTopOffsets[gid] ?? 70
                var rowY = y + topOff
                let rows: [(id: UUID, minY: CGFloat, maxY: CGFloat)] = ids.map { sid in
                    let r = (id: sid, minY: rowY, maxY: rowY + SidebarMetrics.serviceHeight)
                    rowY += SidebarMetrics.serviceHeight + SidebarMetrics.serviceSpacing
                    return r
                }
                let layout = GroupLayout(id: gid, minY: y, maxY: y + totalH, collapsed: false, rows: rows)
                y += totalH + SidebarMetrics.groupSpacing
                return layout
            }
        }

        let layouts = computeLayout(membersMap)
        guard !layouts.isEmpty else { return }

        let targetLayout: GroupLayout
        if probeY <= layouts.first!.maxY {
            targetLayout = layouts.first!
        } else if probeY >= layouts.last!.minY {
            targetLayout = layouts.last!
        } else if let hit = layouts.first(where: {
            probeY >= $0.minY - SidebarMetrics.groupSpacing / 2 && probeY <= $0.maxY + SidebarMetrics.groupSpacing / 2
        }) {
            targetLayout = hit
        } else {
            targetLayout = layouts.min(by: {
                abs(($0.minY + $0.maxY) / 2 - probeY) < abs(($1.minY + $1.maxY) / 2 - probeY)
            })!
        }

        if targetLayout.collapsed {
            if hoveredCollapsedGroup != targetLayout.id {
                withAnimation(.easeOut(duration: 0.15)) { hoveredCollapsedGroup = targetLayout.id }
            }
            return
        }

        if hoveredCollapsedGroup != nil {
            withAnimation(.easeOut(duration: 0.15)) { hoveredCollapsedGroup = nil }
        }

        guard let currentGroupID = order.first(where: { membersMap[$0]?.contains(draggedID) == true }) else { return }

        if currentGroupID != targetLayout.id {
            membersMap[currentGroupID]?.removeAll { $0 == draggedID }
            var dest = membersMap[targetLayout.id] ?? []
            let insertIdx = targetLayout.rows.filter { ($0.minY + $0.maxY) / 2 < probeY }.count
            dest.insert(draggedID, at: min(insertIdx, dest.count))
            membersMap[targetLayout.id] = dest
            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                previewGroupMembers = membersMap
            }
        } else {
            var groupMembers = membersMap[currentGroupID] ?? []
            var movedUp = false
            while let idx = groupMembers.firstIndex(of: draggedID), idx > 0 {
                let rows = computeLayout(membersMap).first(where: { $0.id == currentGroupID })?.rows ?? []
                guard idx - 1 < rows.count else { break }
                let prev = rows[idx - 1]
                if probeY < (prev.minY + prev.maxY) / 2 {
                    groupMembers.swapAt(idx, idx - 1)
                    membersMap[currentGroupID] = groupMembers
                    movedUp = true
                } else { break }
            }
            var movedDown = false
            if !movedUp {
                while let idx = groupMembers.firstIndex(of: draggedID), idx + 1 < groupMembers.count {
                    let rows = computeLayout(membersMap).first(where: { $0.id == currentGroupID })?.rows ?? []
                    guard idx + 1 < rows.count else { break }
                    let next = rows[idx + 1]
                    if probeY > (next.minY + next.maxY) / 2 {
                        groupMembers.swapAt(idx, idx + 1)
                        membersMap[currentGroupID] = groupMembers
                        movedDown = true
                    } else { break }
                }
            }
            if movedUp || movedDown {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                    previewGroupMembers = membersMap
                }
            }
        }
    }
}

struct DragGrip: View {
    let item: SidebarItem
    var compact = false
    @EnvironmentObject private var drag: SidebarDrag
    @ViewState private var hovered = false

    private var active: Bool { drag.activeItem == item }

    var body: some View {
        VStack(spacing: compact ? 2.5 : 3) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: compact ? 2.5 : 3) {
                    Circle().frame(width: compact ? 2.5 : 3, height: compact ? 2.5 : 3)
                    Circle().frame(width: compact ? 2.5 : 3, height: compact ? 2.5 : 3)
                }
            }
        }
        .frame(width: compact ? 16 : 18, height: compact ? 28 : 30)
        .foregroundStyle(active || hovered ? Color.blueButton : Color(hex: 0x99A7BA))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .pointerCursor()
        .help(L("按住拖动调整顺序", "Drag to reorder"))
    }
}

struct SidebarFrameTracker: ViewModifier {
    let item: SidebarItem
    @EnvironmentObject private var drag: SidebarDrag
    @ViewState private var token = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("serviceList")) } action: { rect in
                drag.setFrame(rect, for: item, token: token)
            }
            .onDisappear {
                drag.removeFrame(for: item, token: token)
            }
    }
}

struct SidebarDragAreaTracker: ViewModifier {
    let item: SidebarItem
    @EnvironmentObject private var drag: SidebarDrag
    @ViewState private var token = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("serviceList")) } action: { rect in
                drag.setDragArea(rect, for: item, token: token)
            }
            .onDisappear {
                drag.removeDragArea(for: item, token: token)
            }
    }
}

extension View {
    func trackSidebarFrame(_ item: SidebarItem) -> some View {
        modifier(SidebarFrameTracker(item: item))
    }

    func trackDragArea(_ item: SidebarItem) -> some View {
        modifier(SidebarDragAreaTracker(item: item))
    }
}
