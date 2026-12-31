import SwiftUI
import AppKit

/// NSTextView 支持选中、复制和增量追加输出
struct TerminalText: NSViewRepresentable {
    let text: String
    let follow: Bool

    final class Coordinator {
        var previous = ""
        var followed = true
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerKnobStyle = .light
        let view = scroll.documentView as! NSTextView
        view.drawsBackground = false
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.textContainerInset = NSSize(width: 14, height: 15)
        view.textContainer?.widthTracksTextView = true
        view.isHorizontallyResizable = false
        view.usesFindBar = true
        view.setAccessibilityLabel(L("终端输出", "Console Output"))
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, let storage = view.textStorage else { return }
        let state = context.coordinator
        let changed = text != state.previous
        if changed {
            let added: Substring
            if text.utf8.starts(with: state.previous.utf8) {
                let offset = text.utf8.index(text.startIndex, offsetBy: state.previous.utf8.count)
                added = text[offset...]
            } else {
                storage.setAttributedString(NSAttributedString())
                added = text[...]
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 4
            paragraph.lineBreakMode = .byCharWrapping
            let snippet = NSMutableAttributedString(string: String(added), attributes: [
                .foregroundColor: NSColor(white: 0.87, alpha: 1),
                .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                .paragraphStyle: paragraph
            ])
            let str = snippet.string as NSString
            var pos = 0
            while pos < str.length {
                let range = str.lineRange(for: NSRange(location: pos, length: 0))
                let line = str.substring(with: range)
                let color: NSColor?
                if line.hasPrefix("$ ") || line.contains("Local:") || line.contains("started on port") {
                    color = .init(red: 0.45, green: 0.78, blue: 1, alpha: 1)
                } else if line.contains("ready in") || (line.contains("Started ") && line.contains(" seconds")) {
                    color = .init(red: 0.37, green: 0.87, blue: 0.67, alpha: 1)
                }
                else if line.localizedCaseInsensitiveContains("error") || line.contains("失败") || line.contains("Failed") || line.contains("ERR_") {
                    color = .init(red: 1, green: 0.53, blue: 0.54, alpha: 1)
                } else if line.localizedCaseInsensitiveContains("warn") { color = .systemYellow }
                else { color = nil }
                if let color { snippet.addAttribute(.foregroundColor, value: color, range: range) }
                pos = NSMaxRange(range)
            }
            storage.append(snippet)
            state.previous = text
        }
        if follow && (changed || !state.followed) {
            view.scrollRangeToVisible(NSRange(location: storage.length, length: 0))
        }
        state.followed = follow
    }
}

struct Console: View {
    @ObservedObject var service: Service
    @ObservedObject private var lang = AppLanguage.shared
    @ViewState private var copied = false

    var body: some View {
        let _ = lang.isEnglish
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "terminal").font(.system(size: 15))
                Text(L("终端输出", "Console Output")).font(.system(size: 13, weight: .medium))
                if let pid = service.pid {
                    Text("PID \(String(pid))").font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(hex: 0x94A3B8))
                }
                Spacer()
                let hasLog = !service.log.isEmpty
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(service.log, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Label(copied ? L("已复制", "Copied") : L("复制", "Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                }.pointerCursor(hasLog).disabled(!hasLog).opacity(hasLog || copied ? 1 : 0.42).help(L("复制全部输出", "Copy all output"))
                Rectangle().fill(.white.opacity(0.15)).frame(width: 1, height: 13)
                Button { service.clear() } label: {
                    Label(L("清空日志", "Clear"), systemImage: "eraser")
                }.pointerCursor(hasLog).disabled(!hasLog).opacity(hasLog ? 1 : 0.42).help(L("清空当前服务的输出", "Clear output for this service"))
            }
            .buttonStyle(.plain).font(.system(size: 12))
            .foregroundStyle(Color(hex: 0xD4DFEC))
            .padding(.horizontal, 19).frame(height: 46)
            .background(Color(hex: 0x202C40))
            ZStack {
                Color(hex: 0x131D2D)
                TerminalText(text: service.log, follow: service.follow)
                if service.log.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 31, weight: .medium)).foregroundStyle(Color(hex: 0x7394B8))
                        Text(service.active ? L("等待新的输出", "Waiting for output") : L("等待启动", "Ready to start"))
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(Color(hex: 0xDEEBF9))
                        Text(service.active ? L("新的日志会显示在这里", "New logs will appear here") : L("点击「启动服务」或按 ⌘R", "Click Start or press ⌘R"))
                            .font(.system(size: 13)).foregroundStyle(Color(hex: 0x94A9C2))
                    }.allowsHitTesting(false)
                }
            }
            Rectangle().fill(Color(hex: 0x2B394D)).frame(height: 1)
            HStack(spacing: 8) {
                Text("$").foregroundStyle(Color(hex: 0x65D9B0))
                Text(service.config.command).lineLimit(1).truncationMode(.middle).help(service.config.command)
                Spacer()
                Toggle(L("自动滚动", "Auto-scroll"), isOn: $service.follow).toggleStyle(.switch).controlSize(.mini)
                    .font(.system(size: 12)).fixedSize().pointerCursor()
            }
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Color(hex: 0xB8CBE3))
            .padding(.horizontal, 19).frame(height: 41)
            .background(Color(hex: 0x192436))
        }
        .environment(\.colorScheme, .dark)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
