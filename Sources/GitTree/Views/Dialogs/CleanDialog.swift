import SwiftUI
import AppKit
import GitTreeCore

struct CleanDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var includeIgnored = false
    @State private var paths: [String] = []
    @State private var loading = true
    @State private var cleaning = false
    @State private var error: String?
    @State private var previewID = UUID()

    var body: some View {
        DialogWindow(title: "清理未跟踪文件", subtitle: "删除工作区中未被 Git 跟踪的文件，不会影响已跟踪内容", width: 680, height: 560) {
            VStack(alignment: .leading, spacing: 12) {
                DialogHint(text: "此操作不可撤销。预览仅列出将被删除的路径；已暂存、已跟踪、stash 与 Git 历史都不会被修改。", icon: "exclamationmark.triangle")
                Toggle("同时清理 .gitignore 忽略的文件（-x）", isOn: $includeIgnored)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .onChange(of: includeIgnored) { _, _ in
                        Task { await reload() }
                    }
                if let error {
                    DialogErrorBanner(message: error)
                }
                if loading {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if paths.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(Color.appGreen)
                        Text("没有需要清理的未跟踪文件")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.appSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("将删除 \(paths.count) 项")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Color.appSecondary)
                            if paths.count > 500 {
                                Text("（仅显示前 500 项）")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.appTertiary)
                            }
                        }
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(paths.prefix(500)), id: \.self) { path in
                                    HStack(spacing: 7) {
                                        Image(systemName: "doc")
                                            .font(.system(size: 10))
                                            .foregroundStyle(Color.appOrange)
                                        Text(path)
                                            .font(AppFont.monoSmall)
                                            .foregroundStyle(Color.appText)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 10)
                                    .frame(height: 26)
                                    .overlay(alignment: .bottom) {
                                        Rectangle().fill(Color.appBorder.opacity(0.4)).frame(height: 0.5)
                                    }
                                }
                            }
                        }
                        .background(Color.appSubtle.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.7))
                    }
                }
            }
            .padding(16)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: cleaning ? "清理中…" : "清理 \(paths.count) 项", disabled: paths.isEmpty || loading || cleaning) {
                confirmAndClean()
            }
        }
        .task { await reload() }
    }

    private func reload() async {
        let id = UUID()
        previewID = id
        loading = true
        error = nil
        let result = await model.cleanPreview(includeIgnored: includeIgnored)
        guard id == previewID else { return }
        paths = result.paths
        error = result.error
        loading = false
    }

    private func confirmAndClean() {
        let alert = NSAlert()
        alert.messageText = "确认删除 \(paths.count) 个未跟踪项？"
        alert.informativeText = includeIgnored
            ? "包括被 .gitignore 忽略的文件。删除后无法通过 Git 恢复。"
            : "只删除未被跟踪的文件与目录，不会删除 Git 历史。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        cleaning = true
        error = nil
        Task {
            let ok = await model.cleanUntracked(includeIgnored: includeIgnored)
            cleaning = false
            if ok {
                model.closeDialog()
            } else {
                error = model.lastError
            }
        }
    }
}
