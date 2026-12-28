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

/// 仅在列表内拖动。记录分组与行的实际位置，折叠和显示错误提示时无需计算固定行高
final class SidebarDrag: ObservableObject {
    struct Target: Equatable {
        var item: SidebarItem
        var after: Bool
    }
    var frames: [SidebarItem: CGRect] = [:]
    @Published private(set) var target: Target?
    @Published private(set) var source: SidebarItem?

    func update(_ item: SidebarItem, location: CGPoint) {
        if source != item { source = item }
        let nearest = frames.filter { key, rect in
            guard location.x >= rect.minX - 12, location.x <= rect.maxX + 12,
                  location.y >= rect.minY - 6, location.y <= rect.maxY + 6 else { return false }
            switch (item, key) {
            case (.group, .section), (.service, .group), (.service, .service), (.service, .empty): return true
            default: return false
            }
        }.min { abs($0.value.midY - location.y) < abs($1.value.midY - location.y) }
        var next: Target?
        if let (key, rect) = nearest, item != key {
            var after = location.y > rect.midY
            if case .section(let id) = key {
                if item == .group(id) { resetTarget(); return }
                after = id != ServiceGroup.ungrouped.id && rect.midY > (frames[item]?.midY ?? 0)
            }
            next = Target(item: key, after: after)
        }
        if target != next { target = next }
    }

    private func resetTarget() {
        if target != nil { target = nil }
    }

    func cancel() {
        source = nil
        resetTarget()
    }

    func drop(_ item: SidebarItem, location: CGPoint, list: ServiceList) {
        update(item, location: location)
        defer { cancel() }
        guard let target else { return }
        list.perform {
            switch (item, target.item) {
            case let (.group(id), .section(group)):
                try list.moveGroup(id, relativeTo: group, after: target.after)
            case let (.service(id), .group(group)), let (.service(id), .empty(group)):
                try list.moveService(id, to: group)
            case let (.service(id), .service(other)):
                if let destination = list.services.first(where: { $0.id == other }) {
                    try list.moveService(id, to: destination.config.groupKey, relativeTo: other, after: target.after)
                }
            default: break
            }
        }
    }
}

struct DragGrip: View {
    let item: SidebarItem
    var compact = false
    @EnvironmentObject private var drag: SidebarDrag
    @EnvironmentObject private var list: ServiceList
    @GestureState private var dragging = false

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
        .foregroundStyle(dragging ? Color.blueButton : Color(hex: 0x909EB1))
        .contentShape(Rectangle())
        .highPriorityGesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("serviceList"))
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { drag.update(item, location: $0.location) }
            .onEnded { drag.drop(item, location: $0.location, list: list) })
        .onChange(of: dragging) { _, active in
            if !active && drag.source == item { drag.cancel() }
        }
        .help("拖动调整顺序或分组")
    }
}

struct DropMarker: ViewModifier {
    let item: SidebarItem
    @EnvironmentObject private var drag: SidebarDrag

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("serviceList")) } action: { drag.frames[item] = $0 }
            .onDisappear { drag.frames[item] = nil }
            .opacity(drag.source == item ? 0.55 : 1)
            .overlay(alignment: drag.target?.after == true ? .bottom : .top) {
                if drag.target?.item == item {
                    switch item {
                    case .section, .service:
                        Capsule().fill(Color.blueButton).frame(height: 3).allowsHitTesting(false)
                    case .group, .empty:
                        RoundedRectangle(cornerRadius: 9).strokeBorder(Color.blueButton, lineWidth: 2).allowsHitTesting(false)
                    }
                }
            }
    }
}
