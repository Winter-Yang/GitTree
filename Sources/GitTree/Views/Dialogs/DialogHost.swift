import SwiftUI
import GitTreeCore

struct DialogHostView: View {
    let dialog: DialogState
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            switch dialog {
            case .browser:
                DialogWindow(title: "仓库浏览器", subtitle: "打开、克隆或新建仓库", width: 880, height: 580) {
                    RepositoryBrowserList(isWelcome: false)
                } footer: {
                    DialogSecondaryButton(title: "关闭") { model.closeDialog() }
                }
            case .clone:
                CloneDialog()
            case .initialize:
                InitRepositoryDialog()
            case .push(let created):
                PushDialog(commitCreated: created)
            case .pull:
                PullDialog()
            case .fetch:
                FetchDialog()
            case .createBranch(let startPoint):
                CreateBranchDialog(startPoint: startPoint)
            case .createTag(let target):
                CreateTagDialog(target: target)
            case .merge:
                MergeDialog()
            case .stash:
                StashDialog()
            case .branches:
                BranchesDialog()
            case .tags:
                TagsDialog()
            case .remotes:
                RemotesDialog()
            case .stashes:
                StashesDialog()
            case .worktrees:
                WorktreesDialog()
            case .addWorktree:
                AddWorktreeDialog()
            case .submodules:
                SubmodulesDialog()
            case .addSubmodule:
                AddSubmoduleDialog()
            case .shelfCreate:
                ShelfCreateDialog()
            case .shelfDetail(let shelf):
                ShelfDetailDialog(shelf: shelf)
            case .compareCommits(let base, let target):
                CompareCommitsDialog(base: base, target: target)
            case .resetBranch(let commitHash):
                ResetBranchDialog(commitHash: commitHash)
            case .reflog:
                ReflogDialog()
            case .lfs:
                LFSDialog()
            case .gitFlow:
                GitFlowDialog()
            case .commandPalette:
                CommandPaletteDialog()
            case .bisect:
                BisectDialog()
            case .fileSearch:
                FileSearchDialog()
            case .pullRequest:
                PullRequestDialog()
            case .environmentCheck:
                EnvironmentCheckDialog()
            case .clean:
                CleanDialog()
            case .noteSync:
                NoteSyncDialog()
            case .help:
                HelpDialog()
            case .interactiveRebase(let commitHash):
                InteractiveRebaseDialog(commitHash: commitHash)
            case .operations:
                OperationsDialog()
            case .conflict(let operation):
                ConflictDialog(operation: operation)
            case .appSettings(let page):
                AppSettingsDialog(initialPage: page)
            case .repoSettings(let page):
                RepoSettingsDialog(initialPage: page)
            case .shortcuts:
                ShortcutsDialog()
            case .about:
                AboutDialog()
            }
        }
    }
}

struct ToastOverlay: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            ForEach(model.toasts) { toast in
                HStack(spacing: 8) {
                    Image(systemName: icon(for: toast.level))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(color(for: toast.level))
                    Text(toast.message)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button {
                        model.toasts.removeAll { $0.id == toast.id }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Color.appTertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭通知")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: 460, alignment: .leading)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appBorder, lineWidth: 0.8))
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 38)
        .animation(.easeOut(duration: 0.18), value: model.toasts)
    }

    private func icon(for level: ToastMessage.Level) -> String {
        switch level {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private func color(for level: ToastMessage.Level) -> Color {
        switch level {
        case .info: return .appAccent
        case .success: return .appGreen
        case .error: return .appRed
        }
    }
}