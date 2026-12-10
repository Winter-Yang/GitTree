import SwiftUI
import AppKit
import GitTreeCore

struct PullRequestDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var remoteName = ""
    @State private var base = "main"
    @State private var head = ""
    @State private var initialized = false

    var body: some View {
        DialogWindow(title: "创建 Pull Request", subtitle: "在托管服务的浏览器页面中发起合并请求", width: 620, height: 430) {
            VStack(alignment: .leading, spacing: 14) {
                if model.remotes.isEmpty {
                    Text("当前仓库没有配置远端。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appOrange)
                    Button("打开仓库设置…") { model.openDialog(.repoSettings(.remotes)) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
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
                    }
                    FormTextField(label: "目标分支", text: $base, placeholder: "main / develop", mono: true)
                    FormTextField(label: "来源分支", text: $head, placeholder: "当前分支", mono: true)

                    if let repo {
                        HStack(spacing: 7) {
                            Image(systemName: "network")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.appAccent)
                            Text("\(repo.provider.title) · \(repo.fullPath)")
                                .font(AppFont.monoSmall)
                                .foregroundStyle(Color.appSecondary)
                                .lineLimit(1)
                        }
                    }

                    if let url = pullRequestURL {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("将打开")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Color.appTertiary)
                            Text(url.absoluteString)
                                .font(AppFont.monoSmall)
                                .foregroundStyle(Color.appSecondary)
                                .lineLimit(2)
                                .textSelection(.enabled)
                                .padding(7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                        }
                    } else {
                        DialogHint(text: "当前远端不是 GitHub / GitLab / Bitbucket，或来源/目标分支无效；仍可打开仓库主页。", icon: "info.circle")
                    }
                    if let error = model.lastError {
                        DialogErrorBanner(message: error)
                    }
                }
                Spacer()
            }
            .padding(18)
        } footer: {
            Button("打开仓库主页") {
                if let url = repositoryURL { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(repositoryURL == nil)
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
            DialogPrimaryButton(title: model.remotes.isEmpty ? "无远端" : "创建 Pull Request", disabled: pullRequestURL == nil) {
                if let url = pullRequestURL { NSWorkspace.shared.open(url) }
            }
        }
        .onAppear(perform: configure)
        .onChange(of: remoteName) { _, _ in
            configureBase()
        }
    }

    private var remote: RemoteInfo? {
        model.remotes.first { $0.name == remoteName } ?? model.remotes.first
    }

    private var repo: HostingRepository? {
        guard let remote else { return nil }
        return HostingIntegration.parse(remote.pushUrl ?? remote.url)
    }

    private var repositoryURL: URL? {
        HostingIntegration.repositoryURL(remote?.pushUrl ?? remote?.url ?? "")
    }

    private var pullRequestURL: URL? {
        guard let remote else { return nil }
        return HostingIntegration.pullRequestURL(remoteURL: remote.pushUrl ?? remote.url, base: base, head: head)
    }

    private func configure() {
        guard !initialized else { return }
        initialized = true
        let origin = model.remotes.first(where: { $0.name == "origin" }) ?? model.remotes.first
        remoteName = origin?.name ?? ""
        head = model.info?.branch ?? ""
        configureBase()
    }

    private func configureBase() {
        let candidates = model.branches
            .filter { $0.isRemote && (remoteName.isEmpty || $0.name.hasPrefix(remoteName + "/")) }
            .map { branch -> String in
                if let remoteName = branch.remoteName, branch.name.hasPrefix(remoteName + "/") {
                    return String(branch.name.dropFirst(remoteName.count + 1))
                }
                return branch.name
            }
            .filter { $0 != head }
        if let preferred = candidates.first(where: { ["main", "master", "develop"].contains($0.lowercased()) }) {
            base = preferred
        } else if let first = candidates.first {
            base = first
        } else if base.isEmpty {
            base = "main"
        }
    }
}
