import SwiftUI
import GitTreeCore

struct NoteSyncDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var remoteName = ""
    @State private var working = false
    @State private var error: String?
    @State private var initialized = false

    var body: some View {
        DialogWindow(title: "同步 Git 备注", subtitle: "备注保存在 refs/notes/commits，不随普通 push 自动同步", width: 580, height: 300) {
            VStack(alignment: .leading, spacing: 14) {
                if model.remotes.isEmpty {
                    Text("当前仓库没有配置远端，无法同步备注。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appOrange)
                } else {
                    HStack(spacing: 10) {
                        FormLabel(text: "远端")
                        Picker("", selection: $remoteName) {
                            ForEach(model.remotes) { remote in
                                Text(remote.name).tag(remote.name)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .disabled(working)
                    }
                }
                DialogHint(text: "推送会把本地 refs/notes/commits 推到远端；抓取会用远端 notes 更新本地同名 ref。若本地备注与远端分叉，Git 会拒绝非快进更新，需要先手动合并。", icon: "info.circle")
                if let error { DialogErrorBanner(message: error) }
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
            Button("抓取备注") { run(fetch: true) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.remotes.isEmpty || working)
            DialogPrimaryButton(title: working ? "同步中…" : "推送备注", disabled: model.remotes.isEmpty || working) {
                run(fetch: false)
            }
        }
        .onAppear(perform: configure)
    }

    private func configure() {
        guard !initialized else { return }
        initialized = true
        remoteName = (model.remotes.first(where: { $0.name == "origin" }) ?? model.remotes.first)?.name ?? ""
    }

    private func run(fetch: Bool) {
        guard !remoteName.isEmpty else { return }
        working = true
        error = nil
        Task {
            let ok = fetch ? await model.fetchNotes(remote: remoteName) : await model.pushNotes(remote: remoteName)
            working = false
            if !ok { error = model.lastError }
        }
    }
}
