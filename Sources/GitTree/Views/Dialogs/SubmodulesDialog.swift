import SwiftUI
import AppKit
import GitTreeCore

struct SubmodulesDialog: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        DialogWindow(title: "子模块", subtitle: "管理仓库中的 Git 子模块", width: 720, height: 480) {
            if model.submodules.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(Color.appTertiary)
                    Text("没有子模块")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.appSecondary)
                    Text("仓库中的 .gitmodules 会在这里列出，可初始化、更新或同步。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.submodules) { submodule in
                            HStack(spacing: 9) {
                                Image(systemName: submodule.isInitialized ? "shippingbox.fill" : "shippingbox")
                                    .font(.system(size: 12))
                                    .foregroundStyle(submodule.isInitialized ? Color.appAccent : Color.appTertiary)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(submodule.path)
                                            .font(.system(size: 11.5, weight: .medium))
                                        Text(submodule.displayStatus)
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .foregroundStyle(statusColor(submodule.status))
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(statusColor(submodule.status).opacity(0.1), in: Capsule())
                                    }
                                    Text(submodule.url.isEmpty ? "（未配置 URL）" : submodule.url)
                                        .font(AppFont.monoSmall)
                                        .foregroundStyle(Color.appTertiary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                if let head = submodule.head {
                                    Text(String(head.prefix(8)))
                                        .font(AppFont.monoSmall)
                                        .foregroundStyle(Color.appTertiary)
                                }
                                Button("在 Finder 中显示") {
                                    guard let root = model.worktree else { return }
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: root).appendingPathComponent(submodule.path)])
                                }
                                .buttonStyle(.borderless)
                                .font(.system(size: 10))
                                .foregroundStyle(Color.appSecondary)
                                Menu {
                                    Button("移除子模块…", role: .destructive) {
                                        Task { await model.removeSubmodule(submodule) }
                                    }
                                    Divider()
                                    Button("复制路径") { model.copyToPasteboard(submodule.path) }
                                    Button("复制 URL") { model.copyToPasteboard(submodule.url) }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.appTertiary)
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .fixedSize()
                                .accessibilityLabel("子模块操作")
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 48)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Color.appBorder.opacity(0.5)).frame(height: 0.5).padding(.leading, 44)
                            }
                        }
                    }
                }
            }
        } footer: {
            Button("添加子模块…") { model.openDialog(.addSubmodule) }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button("同步 URL") { Task { await model.syncSubmodules() } }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.submodules.isEmpty)
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
            DialogPrimaryButton(title: "更新全部子模块", disabled: model.submodules.isEmpty) {
                Task { await model.updateSubmodules(initialize: true) }
            }
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "uninitialized": return .appOrange
        case "modified": return .appAccent
        case "conflict": return .statusConflict
        default: return .appGreen
        }
    }
}