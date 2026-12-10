import SwiftUI
import GitTreeCore

struct ResetBranchDialog: View {
    @EnvironmentObject private var model: AppModel
    let commitHash: String
    @State private var mode: ResetMode = .mixed
    @State private var running = false
    @State private var error: String?

    private var commit: CommitSummary? {
        model.log.first { $0.hash == commitHash }
    }

    var body: some View {
        DialogWindow(title: "重置当前分支", subtitle: "将当前分支 HEAD 移动到所选提交", width: 590, height: 490) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.appOrange)
                        Text("将 \(model.info?.branch ?? "HEAD") 重置到")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.appSecondary)
                        Text(String(commitHash.prefix(8)))
                            .font(AppFont.monoSmall)
                            .foregroundStyle(Color.appAccent)
                    }
                    if let commit {
                        Text(commit.subject)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.appText)
                            .lineLimit(2)
                    }
                }

                VStack(spacing: 7) {
                    ForEach(ResetMode.allCases, id: \.self) { item in
                        Button {
                            mode = item
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: mode == item ? "largecircle.fill.circle" : "circle")
                                    .font(.system(size: 12))
                                    .foregroundStyle(mode == item ? Color.appAccent : Color.appTertiary)
                                    .padding(.top, 1)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(Color.appText)
                                    Text(item.detail)
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.appSecondary)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(mode == item ? Color.appAccent.opacity(0.07) : Color.appSubtle.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(mode == item ? Color.appAccent.opacity(0.5) : Color.appBorder, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    if mode == .hard {
                        Label("未提交的已跟踪更改会被丢弃；未跟踪文件不会被删除。", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appRed)
                    } else if mode == .soft {
                        Label("暂存区和工作区内容保持不变，提交历史被重写。", systemImage: "checkmark.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appSecondary)
                    } else {
                        Label("工作区内容保持不变；暂存区会被重置。", systemImage: "checkmark.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appSecondary)
                    }
                    Text("重置只移动当前分支的 HEAD，不会改写其它分支；被移动的提交仍可通过 reflog 找回。")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let operation = model.status?.operation {
                    DialogErrorBanner(message: "当前有\(operation.type.title)操作进行中，请先完成或中止。")
                } else if let error {
                    DialogErrorBanner(message: error)
                } else if let lastError = model.lastError {
                    DialogErrorBanner(message: lastError)
                }
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(
                title: running ? "重置中…" : "重置",
                disabled: running || model.status?.operation != nil,
                destructive: mode == .hard
            ) {
                running = true
                error = nil
                model.lastError = nil
                Task {
                    let ok = await model.resetBranch(to: commitHash, mode: mode)
                    running = false
                    if ok { model.closeDialog() } else { error = model.lastError }
                }
            }
        }
    }
}
