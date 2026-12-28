import SwiftUI

struct GroupEditor: View {
    @ObservedObject var list: ServiceList
    @ViewState var draft: ServiceGroup
    @ViewState private var error: String?
    @ViewState private var confirm = false
    @ViewState private var seconds = ""
    private var existing: Bool { list.groups.contains { $0.id == draft.id } }
    private var groupMembers: [Service] { list.members(of: draft.id) }
    private var hasRunningMembers: Bool { groupMembers.contains(where: \.active) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(existing ? "分组设置" : "新建分组").font(.system(size: 21, weight: .semibold))
            VStack(alignment: .leading, spacing: 7) {
                Text("分组名称")
                    .foregroundStyle(draft.isUngrouped ? .secondary : .primary)
                if draft.isUngrouped {
                    HStack(spacing: 8) {
                        Text(draft.name)
                            .foregroundStyle(Color.muted)
                        Spacer()
                        Label("不可修改", systemImage: "lock.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.muted.opacity(0.8))
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 32)
                    .background(Color(hex: 0xECEFF4), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: 0xD5DCE6)))
                } else {
                    TextField("例如：商城项目", text: $draft.name)
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                Text("启动模式")
                Picker("启动模式", selection: $draft.mode) {
                    ForEach(LaunchMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
                }.labelsHidden().pickerStyle(.segmented).pointerCursor()
                Text(draft.mode == .sequential
                     ? "按列表从上到下启动，等当前服务就绪后再继续。可在服务设置中选择就绪条件。"
                     : "按列表顺序发出启动命令，不等待其他服务就绪。")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if draft.mode == .sequential {
                HStack {
                    Text("每个服务的启动超时")
                    Spacer()
                    TextField("60", text: $seconds).frame(width: 80).multilineTextAlignment(.trailing)
                    Text("秒")
                }
            }
            if let error { Text(error).foregroundStyle(Color.danger).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if existing && !draft.isUngrouped {
                    Button("删除分组", role: .destructive) { confirm = true }
                        .foregroundStyle(Color.danger)
                        .pointerCursor(!hasRunningMembers)
                        .disabled(hasRunningMembers)
                        .help(hasRunningMembers ? "停止组内服务后可删除分组" : "删除分组及组内服务")
                }
                Spacer()
                Button("取消") { list.editingGroup = nil }.keyboardShortcut(.cancelAction).pointerCursor()
                Button(existing ? "保存" : "创建") {
                    if draft.mode == .sequential {
                        guard let timeout = Int(seconds), (1...3600).contains(timeout) else {
                            error = "启动超时范围为 1–3600 秒"
                            return
                        }
                        draft.timeout = timeout
                    }
                    do { try list.saveGroup(draft) } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).pointerCursor()
            }
        }
        .onAppear { seconds = String(draft.timeout) }
        .textFieldStyle(.roundedBorder).controlSize(.large)
        .padding(26).frame(width: 450)
        .alert("删除「\(draft.name)」分组？", isPresented: $confirm) {
            Button("删除分组", role: .destructive) {
                do { try list.removeGroup(draft.id) } catch { self.error = error.localizedDescription }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(groupMembers.isEmpty
                 ? "将删除该分组，项目文件会保留。"
                 : "将同时从启动器中移除该分组下的 \(groupMembers.count) 个服务，项目文件会保留。")
        }
    }
}

struct ReadinessEditor: View {
    @Binding var draft: ServiceConfig

    private var kind: Readiness.Kind { draft.readiness?.kind ?? .automatic }
    private var placeholder: String {
        switch kind {
        case .http: return "http://localhost:8080/health"
        case .port: return "8080"
        case .keyword: return "例如：Started Application"
        default: return ""
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("顺序启动时的就绪条件", selection: Binding(get: { kind }, set: { next in
                if kind != next { draft.readiness = Readiness(kind: next) }
            })) {
                ForEach(Readiness.Kind.allCases, id: \.self) { option in Text(option.title).tag(option) }
            }.pointerCursor()
            if !placeholder.isEmpty {
                TextField(placeholder, text: Binding(get: { draft.readiness?.value ?? "" },
                                                   set: { draft.readiness = Readiness(kind: kind, value: $0) }))
            }
            Text(kind.help).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
