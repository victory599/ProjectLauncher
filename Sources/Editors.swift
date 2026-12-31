import SwiftUI

struct GroupEditor: View {
    @ObservedObject var list: ServiceList
    @ObservedObject private var lang = AppLanguage.shared
    @ViewState var draft: ServiceGroup
    @ViewState private var error: String?
    @ViewState private var confirm = false
    @ViewState private var seconds = ""
    private var existing: Bool { list.groups.contains { $0.id == draft.id } }
    private var groupMembers: [Service] { list.members(of: draft.id) }
    private var hasRunningMembers: Bool { groupMembers.contains(where: \.active) }

    var body: some View {
        let _ = lang.isEnglish
        VStack(alignment: .leading, spacing: 18) {
            Text(existing ? L("编辑分组", "Edit Group") : L("新建分组", "New Group"))
                .font(.system(size: 21, weight: .semibold))
            VStack(alignment: .leading, spacing: 7) {
                Text(L("分组名称", "Group Name"))
                    .foregroundStyle(draft.isUngrouped ? .secondary : .primary)
                if draft.isUngrouped {
                    HStack(spacing: 8) {
                        Text(draft.displayName)
                            .foregroundStyle(Color.muted)
                        Spacer()
                        Label(L("不可修改", "Locked"), systemImage: "lock.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.muted.opacity(0.8))
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 32)
                    .background(Color(hex: 0xECEFF4), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: 0xD5DCE6)))
                } else {
                    TextField(L("例如：商城项目", "e.g. Shop Project"), text: $draft.name)
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                Text(L("启动模式", "Launch Mode"))
                Picker(L("启动模式", "Launch Mode"), selection: $draft.mode) {
                    ForEach(LaunchMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
                }.labelsHidden().pickerStyle(.segmented).pointerCursor()
                Text(draft.mode == .sequential
                     ? L("按列表从上到下启动，等当前服务就绪后再继续。可在服务设置中选择就绪条件。",
                         "Starts services top-to-bottom, waiting for each to become ready before continuing.")
                     : L("按列表顺序发出启动命令，不等待其他服务就绪。",
                         "Launches all services in order without waiting for readiness."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if draft.mode == .sequential {
                HStack {
                    Text(L("每个服务的启动超时", "Startup timeout per service"))
                    Spacer()
                    TextField("60", text: $seconds).frame(width: 80).multilineTextAlignment(.trailing)
                    Text(L("秒", "s"))
                }
            }
            if let error { Text(error).foregroundStyle(Color.danger).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if existing && !draft.isUngrouped {
                    Button(L("删除分组", "Delete Group"), role: .destructive) { confirm = true }
                        .foregroundStyle(Color.danger)
                        .pointerCursor(!hasRunningMembers)
                        .disabled(hasRunningMembers)
                        .help(hasRunningMembers
                              ? L("停止组内服务后可删除分组", "Stop services in this group before deleting")
                              : L("删除分组及组内服务", "Delete group and its services"))
                }
                Spacer()
                Button(L("取消", "Cancel")) { list.editingGroup = nil }.keyboardShortcut(.cancelAction).pointerCursor()
                Button(existing ? L("保存", "Save") : L("创建", "Create")) {
                    if draft.mode == .sequential {
                        guard let timeout = Int(seconds), (1...3600).contains(timeout) else {
                            error = L("启动超时范围为 1–3600 秒", "Startup timeout must be between 1 and 3600 seconds")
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
        .padding(26).frame(width: 460)
        .alert(L("删除「\(draft.displayName)」分组？", "Delete group \"\(draft.displayName)\"?"), isPresented: $confirm) {
            Button(L("删除分组", "Delete Group"), role: .destructive) {
                do { try list.removeGroup(draft.id) } catch { self.error = error.localizedDescription }
            }
            Button(L("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(groupMembers.isEmpty
                 ? L("将删除该分组，项目文件会保留。", "This group will be removed. Project files stay intact.")
                 : L("将同时从启动器中移除该分组下的 \(groupMembers.count) 个服务，项目文件会保留。",
                     "This will also remove \(groupMembers.count) service(s) in this group from the launcher. Project files stay intact."))
        }
    }
}

struct ReadinessEditor: View {
    @Binding var draft: ServiceConfig
    @ObservedObject private var lang = AppLanguage.shared

    private var kind: Readiness.Kind { draft.readiness?.kind ?? .automatic }
    private var placeholder: String {
        switch kind {
        case .http: return "http://localhost:8080/health"
        case .port: return "8080"
        case .keyword: return L("例如：Started Application", "e.g. Started Application")
        default: return ""
        }
    }

    var body: some View {
        let _ = lang.isEnglish
        VStack(alignment: .leading, spacing: 6) {
            Picker(L("就绪判断方式", "Readiness Check"), selection: Binding(get: { kind }, set: { next in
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
