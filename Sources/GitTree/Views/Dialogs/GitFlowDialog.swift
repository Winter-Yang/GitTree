import SwiftUI
import AppKit
import GitTreeCore

extension GitFlowKind {
    var title: String {
        switch self {
        case .feature: return "功能"
        case .release: return "发布"
        case .hotfix: return "热修复"
        }
    }

    var icon: String {
        switch self {
        case .feature: return "sparkles"
        case .release: return "shippingbox"
        case .hotfix: return "bandage"
        }
    }

    var tint: Color {
        switch self {
        case .feature: return .appAccent
        case .release: return .appGreen
        case .hotfix: return .appOrange
        }
    }
}

struct GitFlowDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var masterName = ""
    @State private var developName = ""
    @State private var names: [GitFlowKind: String] = [:]

    var body: some View {
        DialogWindow(title: "Git Flow", subtitle: "功能、发布与热修复分支工作流", width: 760, height: 600) {
            Group {
                if let status = model.gitFlowStatus {
                    if status.config.initialized {
                        flowContent(status)
                    } else {
                        setupContent(status)
                    }
                } else {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } footer: {
            if model.gitFlowStatus?.config.initialized == true {
                Button {
                    Task { await model.loadGitFlowStatus() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
        .onAppear {
            Task {
                await model.loadGitFlowStatus()
                if let status = model.gitFlowStatus {
                    masterName = status.config.master
                    developName = status.config.develop
                }
            }
        }
    }

    private func setupContent(_ status: GitFlowStatus) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.appAccent)
                    .frame(width: 28, height: 28)
                    .background(Color.appAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text("初始化 Git Flow")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("创建 develop 分支并写入本地 Git Flow 配置")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appSecondary)
                }
            }
            FormTextField(label: "主分支", text: $masterName, placeholder: "main / master", mono: true)
            FormTextField(label: "开发分支", text: $developName, placeholder: "develop", mono: true)
            if !status.clean {
                Text("工作区有未提交更改，请先提交或贮藏。")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appOrange)
            }
            Button("初始化 Git Flow") {
                Task { await model.initializeGitFlow(master: masterName, develop: developName) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(!status.clean || masterName.isEmpty || developName.isEmpty)
            if let error = model.lastError {
                DialogErrorBanner(message: error)
            }
            Text("配置只写入当前仓库的 .git/config。初始化后会切换到 develop 分支。")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
            Spacer()
        }
        .padding(20)
    }

    private func flowContent(_ status: GitFlowStatus) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.appAccent)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(status.config.master)
                            .font(AppFont.monoSmall)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 8))
                            .foregroundStyle(Color.appTertiary)
                        Text(status.config.develop)
                            .font(AppFont.monoSmall)
                    }
                    Text("当前分支 \(status.currentBranch)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appSecondary)
                }
                Spacer()
                if !status.clean {
                    Text("工作区有未提交更改")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.appOrange)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(Color.appSubtle.opacity(0.35))
            Rectangle().fill(Color.appBorder).frame(height: 0.7)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(GitFlowKind.allCases) { kind in
                        kindSection(kind, status: status)
                    }
                    if let error = model.lastError {
                        DialogErrorBanner(message: error)
                    }
                }
                .padding(14)
            }
        }
    }

    private func kindSection(_ kind: GitFlowKind, status: GitFlowStatus) -> some View {
        let branches = status.branches.filter { $0.kind == kind }
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: kind.icon)
                    .font(.system(size: 10))
                    .foregroundStyle(kind.tint)
                Text(kind.title)
                    .font(.system(size: 11, weight: .semibold))
                Text("\(branches.count)")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
                Spacer()
                TextField("名称", text: bindingFor(kind))
                    .textFieldStyle(.plain)
                    .font(AppFont.monoSmall)
                    .padding(.horizontal, 7)
                    .frame(width: 130, height: 24)
                    .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.appBorder, lineWidth: 0.7))
                Button("开始") {
                    let name = names[kind] ?? ""
                    names[kind] = ""
                    Task { await model.startGitFlow(kind: kind, name: name) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!status.clean || (names[kind] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if branches.isEmpty {
                Text("暂无\(kind.title)分支")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(branches) { branch in
                        branchRow(branch)
                    }
                }
                .background(Color.appSubtle.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder.opacity(0.7), lineWidth: 0.7))
            }
        }
    }

    private func branchRow(_ branch: GitFlowBranch) -> some View {
        HStack(spacing: 7) {
            Image(systemName: branch.isCurrent ? "smallcircle.filled.circle" : "circle")
                .font(.system(size: 8))
                .foregroundStyle(branch.isCurrent ? Color.appGreen : Color.appTertiary)
            Text(branch.shortName)
                .font(AppFont.monoSmall)
                .foregroundStyle(Color.appText)
            if branch.isCurrent {
                Text("当前")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Color.appGreen)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.appGreen.opacity(0.1), in: Capsule())
            }
            Spacer()
            Button("完成…") { finish(branch) }
                .buttonStyle(.borderless)
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appAccent)
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.appBorder.opacity(0.4)).frame(height: 0.5)
        }
    }

    private func bindingFor(_ kind: GitFlowKind) -> Binding<String> {
        Binding(
            get: { names[kind] ?? "" },
            set: { names[kind] = $0 }
        )
    }

    private func finish(_ branch: GitFlowBranch) {
        let alert = NSAlert()
        alert.messageText = "完成 \(branch.branch)？"
        switch branch.kind {
        case .feature:
            alert.informativeText = "将把分支合并回 develop 并删除该分支。"
        case .release, .hotfix:
            alert.informativeText = "将合并到 \(model.gitFlowStatus?.config.master ?? "master")、创建版本标签，再合并回 develop 并删除该分支。"
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: "完成")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task { await model.finishGitFlow(branch) }
    }
}
