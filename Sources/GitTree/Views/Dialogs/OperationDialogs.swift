import SwiftUI
import AppKit
import GitTreeCore

struct OperationsDialog: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        DialogWindow(title: "操作记录", subtitle: "所有 Git 操作及其结果", width: 760, height: 540) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    OperationCount(icon: "clock", title: "排队", count: model.tasks.filter { $0.state == .queued }.count)
                    OperationCount(icon: "arrow.triangle.2.circlepath", title: "运行", count: model.tasks.filter { $0.state == .running }.count)
                    OperationCount(icon: "checkmark.circle", title: "成功", count: model.tasks.filter { $0.state == .success }.count)
                    OperationCount(icon: "xmark.circle", title: "失败", count: model.tasks.filter { $0.state == .failure }.count)
                    Spacer()
                    Button("清空") { model.clearTasks() }
                        .buttonStyle(.borderless)
                        .font(.system(size: 10.5))
                        .disabled(model.tasks.isEmpty)
                }
                .padding(.horizontal, 14)
                .frame(height: 40)

                Rectangle().fill(Color.appBorder).frame(height: 0.7)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.tasks) { task in
                            OperationRow(task: task)
                                .padding(.horizontal, 12)
                        }
                        if model.tasks.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "list.bullet.rectangle")
                                    .font(.system(size: 26, weight: .light))
                                    .foregroundStyle(Color.appTertiary)
                                Text("还没有 Git 操作")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Color.appSecondary)
                                Text("提交、推送、合并等操作会记录在这里。")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color.appTertiary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 80)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
    }
}

struct OperationCount: View {
    var icon: String
    var title: String
    var count: Int

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9.5))
            Text(title).font(.system(size: 10))
            Text("\(count)").font(.system(size: 10, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(Color.appSecondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.appSubtle, in: Capsule())
    }
}

struct OperationRow: View {
    @EnvironmentObject private var model: AppModel
    let task: OperationTask
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                statusIcon
                    .frame(width: 18)
                Text(task.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.appText)
                Text(task.kind)
                    .font(.system(size: 8.5))
                    .foregroundStyle(Color.appTertiary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.appBorder.opacity(0.5), in: Capsule())
                Spacer()
                if let worktree = task.worktree {
                    Text((worktree as NSString).lastPathComponent)
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appTertiary)
                        .lineLimit(1)
                }
                Text(Format.dateRelative(task.startedAt))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
                if task.state == .running || task.state == .queued {
                    Button("取消") { model.cancelTask(task) }
                        .buttonStyle(.borderless)
                        .font(.system(size: 9.5))
                }
                if task.state == .failure && model.canRetry(task) {
                    Button("重试") { model.retryTask(task) }
                        .buttonStyle(.borderless)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color.appAccent)
                }
                if task.error != nil {
                    Button(expanded ? "收起" : "详情") { expanded.toggle() }
                        .buttonStyle(.borderless)
                        .font(.system(size: 9.5))
                }
            }
            if expanded, let error = task.error {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appRed)
                    .textSelection(.enabled)
                    .padding(.leading, 26)
                    .padding(.vertical, 4)
            } else if task.state == .running, let detail = task.detail {
                Text(detail)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
                    .padding(.leading, 26)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.appBorder.opacity(0.45)).frame(height: 0.5).padding(.leading, 26)
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch task.state {
        case .queued:
            Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(Color.appTertiary)
        case .running:
            ProgressView().controlSize(.mini).scaleEffect(0.65)
        case .success:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(Color.appGreen)
        case .failure:
            Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(Color.appRed)
        case .cancelled:
            Image(systemName: "minus.circle").font(.system(size: 11)).foregroundStyle(Color.appTertiary)
        }
    }
}

extension Format {
    static func dateRelative(_ date: Date?) -> String {
        guard let date else { return "" }
        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "刚刚" }
        if interval < 3600 { return "\(Int(interval / 60)) 分钟前" }
        if interval < 86400 { return "\(Int(interval / 3600)) 小时前" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M/d HH:mm"
        return formatter.string(from: date)
    }
}

struct ConflictDialog: View {
    @EnvironmentObject private var model: AppModel
    let operation: RepoOperation
    @State private var error: String?

    private var activeOperation: RepoOperation {
        model.status?.operation ?? operation
    }

    var body: some View {
        DialogWindow(
            title: "\(activeOperation.type.title)进行中",
            subtitle: activeOperation.detail ?? "解决冲突后继续",
            width: 700,
            height: 520
        ) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: activeOperation.conflicts > 0 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(activeOperation.conflicts > 0 ? Color.appOrange : Color.appGreen)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(activeOperation.conflicts > 0 ? "\(activeOperation.conflicts) 个文件仍有冲突" : "所有冲突已解决，可以继续")
                            .font(.system(size: 12, weight: .semibold))
                        Text("解决方式会写入暂存区。点击“继续”完成\(activeOperation.type.title)。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.appTertiary)
                    }
                    Spacer()
                }
                .padding(14)

                Rectangle().fill(Color.appBorder).frame(height: 0.7)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(conflictFiles) { file in
                            ConflictFileRow(file: file)
                        }
                        if conflictFiles.isEmpty {
                            Text("没有冲突文件")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.appTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                        }
                    }
                }

                if let error { DialogErrorBanner(message: error).padding(.horizontal, 14) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError).padding(.horizontal, 14) }
            }
        } footer: {
            Button("在编辑器中打开") {
                if let path = conflictFiles.first?.path, let worktree = model.worktree {
                    NSWorkspace.shared.open(URL(fileURLWithPath: worktree).appendingPathComponent(path))
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(conflictFiles.isEmpty)
            if activeOperation.type == .rebase || activeOperation.type == .cherryPick || activeOperation.type == .revert {
                Button("跳过") { Task { await model.skipOperation(activeOperation) } }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(activeOperation.conflicts > 0)
            }
            DialogSecondaryButton(title: "中止") { Task { await model.abortOperation(activeOperation) } }
            DialogPrimaryButton(title: "继续", disabled: activeOperation.conflicts > 0) {
                Task { await model.continueOperation(activeOperation) }
            }
        }
    }

    private var conflictFiles: [StatusFile] {
        model.status?.conflictedFiles ?? []
    }
}

struct ConflictFileRow: View {
    @EnvironmentObject private var model: AppModel
    let file: StatusFile
    @State private var sheet: ConflictSheet?

    var body: some View {
        HStack(spacing: 8) {
            Text("U")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.white)
                .frame(width: 14, height: 14)
                .background(Color.statusConflict, in: RoundedRectangle(cornerRadius: 3))
            VStack(alignment: .leading, spacing: 1) {
                Text(Format.fileName(file.path))
                    .font(.system(size: 11.5, weight: .medium))
                Text(Format.parentDirectory(file.path).isEmpty ? "仓库根目录" : Format.parentDirectory(file.path))
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
            }
            Spacer()
            Button("使用我的") { Task { await model.resolveConflict(paths: [file.path], resolution: .ours) } }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button("使用对方") { Task { await model.resolveConflict(paths: [file.path], resolution: .theirs) } }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button("标记已解决") { Task { await model.resolveConflict(paths: [file.path], resolution: .mark) } }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Menu {
                Button("查看冲突版本…") { sheet = .preview(file.path) }
                Button("逐块解决冲突…") { sheet = .resolver(file.path) }
                Divider()
                if let tool = model.settings.mergeTool, !tool.isEmpty {
                    Button("用外部合并工具打开") { Task { _ = await model.openExternalMerge(path: file.path) } }
                } else {
                    Button("配置外部合并工具…") { model.openDialog(.appSettings(.diff)) }
                }
                Button("在编辑器中打开") {
                    if let worktree = model.worktree {
                        NSWorkspace.shared.open(URL(fileURLWithPath: worktree).appendingPathComponent(file.path))
                    }
                }
                Divider()
                Button("复制路径") { model.copyToPasteboard(file.path) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.appBorder.opacity(0.45)).frame(height: 0.5).padding(.leading, 26)
        }
        .sheet(item: $sheet) { item in
            Group {
                switch item {
                case .preview(let path):
                    ConflictVersionsSheet(path: path)
                case .resolver(let path):
                    ConflictHunkResolverSheet(path: path)
                }
            }
            .environmentObject(model)
        }
    }
}

private enum ConflictSheet: Identifiable {
    case preview(String)
    case resolver(String)

    var id: String {
        switch self {
        case .preview(let path): return "preview:\(path)"
        case .resolver(let path): return "resolver:\(path)"
        }
    }
}


struct ShortcutsDialog: View {
    @EnvironmentObject private var model: AppModel
    private let shortcuts: [(String, String)] = [
        ("新建窗口", "⌘ N"),
        ("命令面板", "⇧ ⌘ A"),
        ("打开仓库", "⌘ O"),
        ("克隆仓库", "⇧ ⌘ O"),
        ("新建仓库", "⇧ ⌘ N"),
        ("设置", "⌘ ,"),
        ("仓库设置", "⌥ ⌘ ,"),
        ("刷新", "⌘ R"),
        ("暂存全部", "⌥ ⌘ S"),
        ("取消暂存全部", "⌥ ⌘ U"),
        ("提交", "⌘ ↩"),
        ("提交并推送", "⇧ ⌘ ↩"),
        ("抓取", "⇧ ⌘ F"),
        ("拉取", "⇧ ⌘ L"),
        ("推送", "⇧ ⌘ P"),
        ("新建分支", "⌘ B"),
        ("贮藏", "⇧ ⌘ S"),
        ("聚焦提交说明", "⌃ ⌘ M"),
        ("搜索提交", "⌘ F"),
        ("切换侧边栏", "⌃ ⌘ S"),
        ("切换提交面板", "⌃ ⌘ C"),
        ("切换详情面板", "⌃ ⌘ D"),
        ("下一个标签页", "⇧ ⌘ ]"),
        ("上一个标签页", "⇧ ⌘ ["),
        ("关闭当前标签页", "⇧ ⌘ W"),
        ("关闭窗口", "⌘ W")
    ]

    var body: some View {
        DialogWindow(title: "键盘快捷键", subtitle: "常用操作", width: 520, height: 590) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(shortcuts, id: \.0) { item in
                        HStack {
                            Text(item.0).font(.system(size: 11.5))
                            Spacer()
                            Text(item.1)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.appSecondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 4))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.appBorder, lineWidth: 0.7))
                        }
                        .padding(.horizontal, 18)
                        .frame(height: 30)
                    }
                }
                .padding(.vertical, 8)
            }
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
    }
}

struct AboutDialog: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        DialogWindow(title: "关于 GitTree", width: 480, height: 420) {
            VStack(spacing: 12) {
                Spacer()
                LogoMark(size: 72)
                Text("GitTree")
                    .font(.system(size: 24, weight: .bold))
                Text("原生 macOS Git 客户端")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.appSecondary)
                Text("版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.10")")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
                Spacer()
                VStack(spacing: 5) {
                    Text("一个窗口管理项目、工作树与提交历史。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                    Text("使用 SwiftUI 与系统 Git 构建。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                    Text("Copyright © 2026 Winter Yang")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                        .padding(.top, 6)
                }
                Button("项目主页") { model.openURL("https://github.com/Winter-Yang/GitTree") }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
    }
}