import SwiftUI
import AppKit
import GitTreeCore

private struct PaletteCommand: Identifiable {
    let id = UUID()
    var title: String
    var subtitle: String
    var icon: String
    var keywords: String
    var action: () -> Void
}

struct CommandPaletteDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""
    @State private var selectedIndex = 0
    @State private var keyMonitor: Any?
    @FocusState private var searchFocused: Bool

    var body: some View {
        DialogWindow(title: "命令面板", subtitle: "搜索并执行操作", width: 640, height: 540) {
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.appTertiary)
                    TextField("搜索命令、仓库或操作…", text: $search)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($searchFocused)
                        .onSubmit {
                            if let command = currentCommand { execute(command) }
                        }
                        .accessibilityLabel("搜索命令")
                    Text("⌘⇧A")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Color.appTertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                Rectangle().fill(Color.appBorder).frame(height: 0.7)

                if filtered.isEmpty {
                    VStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(Color.appTertiary)
                        Text("没有匹配的命令")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.appSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(filtered.enumerated()), id: \.element.id) { index, command in
                                    Button {
                                        execute(command)
                                    } label: {
                                        HStack(spacing: 9) {
                                            Image(systemName: command.icon)
                                                .font(.system(size: 11))
                                                .foregroundStyle(index == selectedIndex ? Color.appAccent : Color.appSecondary)
                                                .frame(width: 18)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(command.title)
                                                    .font(.system(size: 11.5, weight: index == selectedIndex ? .semibold : .regular))
                                                    .foregroundStyle(Color.appText)
                                                if !command.subtitle.isEmpty {
                                                    Text(command.subtitle)
                                                        .font(.system(size: 9.5))
                                                        .foregroundStyle(Color.appTertiary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            Spacer()
                                            if index == selectedIndex {
                                                Image(systemName: "return")
                                                    .font(.system(size: 8.5))
                                                    .foregroundStyle(Color.appAccent)
                                            }
                                        }
                                        .padding(.horizontal, 11)
                                        .frame(height: 38)
                                        .background(index == selectedIndex ? Color.appSelection : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .id(index)
                                }
                            }
                            .padding(6)
                        }
                        .onChange(of: selectedIndex) { _, value in
                            withAnimation(.easeInOut(duration: 0.1)) {
                                proxy.scrollTo(value, anchor: .center)
                            }
                        }
                    }
                }
            }
        } footer: {
            Text("↑↓ 选择    ↵ 执行    esc 关闭")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
            DialogSecondaryButton(title: "关闭") { close() }
        }
        .onAppear {
            searchFocused = true
            installKeyMonitor()
        }
        .onDisappear {
            removeKeyMonitor()
        }
        .onChange(of: search) { _, _ in
            selectedIndex = 0
        }
    }

    private var filtered: [PaletteCommand] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return commands }
        return commands.filter { command in
            let haystack = (command.title + " " + command.subtitle + " " + command.keywords).lowercased()
            return query.split(separator: " ").allSatisfy { haystack.contains($0) }
        }
    }

    private var currentCommand: PaletteCommand? {
        guard !filtered.isEmpty else { return nil }
        return filtered[min(max(selectedIndex, 0), filtered.count - 1)]
    }

    private var commands: [PaletteCommand] {
        var list: [PaletteCommand] = []
        for repo in model.repos {
            list.append(PaletteCommand(
                title: "切换到 \(repo.name)",
                subtitle: repo.openPath,
                icon: "folder",
                keywords: "repo project 仓库 切换"
            ) {
                Task { await model.selectRepo(id: repo.id) }
            })
        }
        if let worktrees = model.info?.worktrees, worktrees.count > 1 {
            for worktree in worktrees {
                list.append(PaletteCommand(
                    title: "切换到工作树 \(worktree.displayName)",
                    subtitle: worktree.branch ?? worktree.path,
                    icon: "arrow.triangle.branch",
                    keywords: "worktree 工作树 切换"
                ) {
                    Task { await model.switchWorktree(worktree.path) }
                })
            }
        }
        if model.info != nil {
            list += [
                PaletteCommand(title: "提交", subtitle: "提交暂存区更改", icon: "arrow.up.circle", keywords: "commit 提交") {
                    NotificationCenter.default.post(name: .gitTreeCommit, object: nil)
                },
                PaletteCommand(title: "提交并推送…", subtitle: "提交后打开推送", icon: "arrow.up.to.line", keywords: "commit push 提交 推送") {
                    NotificationCenter.default.post(name: .gitTreeCommitAndPush, object: nil)
                },
                PaletteCommand(title: "暂存全部更改", subtitle: "git add -A", icon: "plus.square", keywords: "stage all 暂存 全部") {
                    Task { await model.stageAll() }
                },
                PaletteCommand(title: "取消暂存全部更改", subtitle: "git restore --staged", icon: "minus.square", keywords: "unstage 取消 暂存") {
                    Task { await model.unstageAll() }
                },
                PaletteCommand(title: "抓取…", subtitle: "选择远端后只更新跟踪引用", icon: "arrow.clockwise", keywords: "fetch 抓取") {
                    model.openDialog(.fetch)
                },
                PaletteCommand(title: "拉取…", subtitle: "选择远端与整合策略", icon: "arrow.down.circle", keywords: "pull 拉取") {
                    model.openDialog(.pull)
                },
                PaletteCommand(title: "推送…", subtitle: "选择本地源与远端分支", icon: "arrow.up.to.line", keywords: "push 推送") {
                    model.openDialog(.push(commitCreated: false))
                },
                PaletteCommand(title: "刷新", subtitle: "重新读取状态、历史与远端", icon: "arrow.triangle.2.circlepath", keywords: "refresh reload 刷新") {
                    Task { await model.refreshAll() }
                },
                PaletteCommand(title: "新建分支…", subtitle: "从 HEAD 或选中提交创建", icon: "arrow.triangle.branch", keywords: "branch create 新建 分支") {
                    model.openDialog(.createBranch(startPoint: model.selectedCommitHash ?? "HEAD"))
                },
                PaletteCommand(title: "本地分支…", subtitle: "检出、创建或管理分支", icon: "arrow.triangle.branch", keywords: "branches 分支 管理") {
                    model.openDialog(.branches)
                },
                PaletteCommand(title: "新建标签…", subtitle: "在当前选择上创建标签", icon: "tag", keywords: "tag create 标签") {
                    model.openDialog(.createTag(target: model.selectedCommitHash ?? "HEAD"))
                },
                PaletteCommand(title: "标签…", subtitle: "浏览和管理标签", icon: "tag", keywords: "tags 标签") {
                    model.openDialog(.tags)
                },
                PaletteCommand(title: "合并…", subtitle: "把分支或提交合并到当前分支", icon: "arrow.triangle.merge", keywords: "merge 合并") {
                    model.openDialog(.merge)
                },
                PaletteCommand(title: "应用补丁…", subtitle: "把 .patch / .diff 应用到工作区", icon: "doc.badge.plus", keywords: "patch apply 补丁 应用") {
                    Task { await model.applyPatchFromFile() }
                },
                PaletteCommand(title: "导出工作区补丁…", subtitle: "保存未提交更改的 patch", icon: "doc.badge.arrow.up", keywords: "patch export 补丁 导出 工作区") {
                    Task { await model.exportWorkingTreePatch() }
                },
                PaletteCommand(title: "导出 HEAD ZIP 归档…", subtitle: "把当前提交导出为 zip", icon: "archivebox", keywords: "archive zip export 归档 导出") {
                    Task { await model.exportArchive(commit: "HEAD", format: .zip) }
                },
                PaletteCommand(title: "贮藏更改…", subtitle: "保存当前工作区更改", icon: "archivebox", keywords: "stash 贮藏") {
                    model.openDialog(.stash)
                },
                PaletteCommand(title: "已贮藏…", subtitle: "应用、弹出或删除 stash", icon: "archivebox", keywords: "stashes stash 贮藏") {
                    model.openDialog(.stashes)
                },
                PaletteCommand(title: "工作树…", subtitle: "管理外置工作树", icon: "arrow.triangle.branch", keywords: "worktree 工作树") {
                    model.openDialog(.worktrees)
                },
                PaletteCommand(title: "子模块…", subtitle: "添加、更新或同步子模块", icon: "shippingbox", keywords: "submodule 子模块") {
                    model.openDialog(.submodules)
                },
                PaletteCommand(title: "同步 Git 备注…", subtitle: "推送或抓取 refs/notes/commits", icon: "note.text", keywords: "notes 备注 同步 push fetch") {
                    model.openDialog(.noteSync)
                },
                PaletteCommand(title: "清理未跟踪文件…", subtitle: "预览并删除工作区未跟踪/忽略文件", icon: "trash", keywords: "clean 清理 未跟踪 垃圾") {
                    model.openDialog(.clean)
                },
                PaletteCommand(title: "环境检查…", subtitle: "检查 Git、身份、目录、SSH 与凭据配置", icon: "checkmark.shield", keywords: "health setup 环境 检查 配置") {
                    model.openDialog(.environmentCheck)
                },
                PaletteCommand(title: "创建 Pull Request…", subtitle: "在 GitHub / GitLab / Bitbucket 打开合并请求页面", icon: "arrow.triangle.pull", keywords: "pull request pr merge 合并 请求") {
                    model.openDialog(.pullRequest)
                },
                PaletteCommand(title: "导出完整仓库备份…", subtitle: "用 git bundle 备份全部分支、标签与历史", icon: "externaldrive", keywords: "bundle backup 备份 导出 迁移") {
                    Task { await model.exportBundle() }
                },
                PaletteCommand(title: "验证仓库备份…", subtitle: "检查 bundle 是否完整且可克隆", icon: "checkmark.seal", keywords: "bundle verify 校验 备份") {
                    Task { await model.verifyBundle() }
                },
                PaletteCommand(title: "从备份恢复…", subtitle: "选择 git bundle，恢复为本地仓库", icon: "arrow.down.doc", keywords: "bundle restore 恢复 备份") {
                    Task { await model.restoreBundle() }
                },
                PaletteCommand(title: "在文件中搜索…", subtitle: "搜索当前工作树已跟踪的文本文件", icon: "doc.text.magnifyingglass", keywords: "search grep 搜索 文件 内容") {
                    model.openDialog(.fileSearch)
                },
                PaletteCommand(title: "Bisect…", subtitle: "二分定位引入问题的提交", icon: "arrow.left.and.right", keywords: "bisect 二分 查找 回归") {
                    model.openDialog(.bisect)
                },
                PaletteCommand(title: "Git Flow…", subtitle: "feature / release / hotfix 工作流", icon: "arrow.triangle.branch", keywords: "git flow 工作流") {
                    model.openDialog(.gitFlow)
                },
                PaletteCommand(title: "Git LFS…", subtitle: "追踪模式与 LFS 对象", icon: "arrow.up.arrow.down.square", keywords: "lfs large file 大文件") {
                    model.openDialog(.lfs)
                },
                PaletteCommand(title: "远程仓库…", subtitle: "添加、编辑或移除 remote", icon: "network", keywords: "remote 远端 远程") {
                    model.openDialog(.remotes)
                },
                PaletteCommand(title: "Reflog…", subtitle: "恢复之前的 HEAD 位置", icon: "clock.arrow.circlepath", keywords: "reflog head 恢复") {
                    model.openDialog(.reflog)
                },
                PaletteCommand(title: "操作记录…", subtitle: "查看、取消或重试 Git 操作", icon: "list.bullet.rectangle", keywords: "operations tasks 操作 记录 重试") {
                    model.openDialog(.operations)
                },
                PaletteCommand(title: "聚焦提交说明", subtitle: "跳转到提交面板输入框", icon: "square.and.pencil", keywords: "commit message focus 提交 说明") {
                    model.commitPanelVisible = true
                    NotificationCenter.default.post(name: .gitTreeFocusCommit, object: nil)
                },
                PaletteCommand(title: "在 Finder 中显示", subtitle: "打开工作区目录", icon: "folder", keywords: "finder reveal 显示") {
                    model.revealInFinder()
                },
                PaletteCommand(title: "在终端中打开", subtitle: "打开工作区终端", icon: "terminal", keywords: "terminal 终端") {
                    model.openTerminal()
                }
            ]
        }
        list += [
            PaletteCommand(title: "App 设置…", subtitle: "账户、Diff、Git、更新与高级", icon: "gearshape", keywords: "settings preferences 设置") {
                model.openDialog(.appSettings(.general))
            },
            PaletteCommand(title: "仓库设置…", subtitle: "提交模板、远端、安全与配置", icon: "slider.horizontal.3", keywords: "repo settings 仓库 设置") {
                model.openDialog(.repoSettings(.template))
            },
            PaletteCommand(title: "新建窗口", subtitle: "在独立窗口中打开当前仓库", icon: "macwindow.badge.plus", keywords: "window new 窗口 新建") {
                (NSApp.delegate as? AppDelegate)?.openSecondaryWindow(initialPath: model.worktree)
            },
            PaletteCommand(title: "打开仓库…", subtitle: "从本地目录打开 Git 仓库", icon: "folder.badge.plus", keywords: "open repo 打开 仓库") {
                if let path = model.selectDirectory(title: "打开 Git 仓库") {
                    Task { _ = await model.openRepository(path: path) }
                }
            },
            PaletteCommand(title: "克隆仓库…", subtitle: "从远端克隆", icon: "square.and.arrow.down", keywords: "clone 克隆") {
                model.openDialog(.clone)
            },
            PaletteCommand(title: "新建仓库…", subtitle: "初始化一个新的 Git 仓库", icon: "plus.rectangle.on.folder", keywords: "init new 新建 初始化") {
                model.openDialog(.initialize)
            },
            PaletteCommand(title: "仓库浏览器…", subtitle: "浏览收藏与最近项目", icon: "square.grid.2x2", keywords: "browser 浏览器 项目") {
                model.openDialog(.browser)
            },
            PaletteCommand(title: "快捷键…", subtitle: "查看完整键盘快捷键", icon: "keyboard", keywords: "shortcuts keyboard 快捷键") {
                model.openDialog(.shortcuts)
            },
            PaletteCommand(title: "关于 GitTree", subtitle: "版本与项目信息", icon: "info.circle", keywords: "about version 关于 版本") {
                model.openDialog(.about)
            }
        ]
        return list
    }

    private func execute(_ command: PaletteCommand) {
        removeKeyMonitor()
        model.closeDialog()
        DispatchQueue.main.async {
            command.action()
        }
    }

    private func close() {
        removeKeyMonitor()
        model.closeDialog()
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch event.keyCode {
            case 53:
                close()
                return nil
            case 125:
                move(1)
                return nil
            case 126:
                move(-1)
                return nil
            case 36, 76:
                if let command = currentCommand { execute(command) }
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func move(_ delta: Int) {
        guard !filtered.isEmpty else { return }
        selectedIndex = (selectedIndex + delta + filtered.count) % filtered.count
    }
}