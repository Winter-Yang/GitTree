import SwiftUI
import GitTreeCore

struct CommitPanelView: View {
    @EnvironmentObject private var model: AppModel
    @State private var message: String = ""
    @FocusState private var messageFocused: Bool
    @State private var amend = false
    @State private var signoff = false
    @State private var signingMode: CommitSigningMode = .config
    @State private var committing = false
    @State private var expandedSections: Set<String> = ["conflicts", "staged", "unstaged", "untracked"]
    @State private var hoveredEntry: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            if model.commitPanelTab == .commit {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                        if sections.isEmpty {
                            emptyState
                        } else {
                            ForEach(sections) { section in
                                changeSection(section)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: .infinity)
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
                messageArea
            } else {
                shelfPanel
            }
        }
        .background(Color.appPanel)
        .focusSection()
        .onAppear { message = model.currentDraft }
        .onChange(of: model.worktree) { _, _ in
            message = model.currentDraft
            amend = false
            signoff = false
        }
        .onChange(of: model.drafts) { _, drafts in
            let value = model.worktree.flatMap { drafts[$0] } ?? ""
            if value != message { message = value }
        }
        .onReceive(NotificationCenter.default.publisher(for: .gitTreeCommit)) { _ in
            commit(push: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: .gitTreeCommitAndPush)) { _ in
            commit(push: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .gitTreeFocusCommit)) { _ in
            model.commitPanelTab = .commit
            messageFocused = true
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                commitTab(selected: model.commitPanelTab == .commit, title: "提交", count: nil) {
                    model.commitPanelTab = .commit
                }
                commitTab(selected: model.commitPanelTab == .shelf, title: "Shelf", count: model.shelves.count) {
                    model.commitPanelTab = .shelf
                }
                Spacer()
                if model.commitPanelTab == .commit {
                    Button {
                        Task { await model.stageAll() }
                    } label: {
                        Image(systemName: "plus.square.on.square")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.appSecondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("暂存全部更改")
                    .disabled(model.allFilesCount == 0)
                    Menu {
                        Button("全部暂存") { Task { await model.stageAll() } }
                        Button("全部取消暂存") { Task { await model.unstageAll() } }
                        Divider()
                        Button("刷新") { Task { await model.refreshStatus() } }
                        Button("贮藏全部更改…") { model.openDialog(.stash) }
                        Button("搁置全部更改…") { model.openDialog(.shelfCreate) }
                        Button("丢弃全部未暂存更改…") {
                            let paths = model.status?.files.filter { !$0.conflicted && !$0.untracked && $0.unstaged }.map { $0.path } ?? []
                            Task { await model.discard(paths: paths, scope: .worktree) }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.appSecondary)
                            .frame(width: 24, height: 24)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .padding(.trailing, 8)
                } else {
                    Button {
                        model.openDialog(.shelfCreate)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.appSecondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("搁置当前更改")
                    .disabled(model.allFilesCount == 0)
                    .padding(.trailing, 8)
                }
            }
            .frame(height: 38)
            .padding(.leading, 12)

            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.appSecondary)
                Text(model.info?.branch ?? (model.info?.detached == true ? "detached HEAD" : "空仓库"))
                    .font(AppFont.monoSmall)
                    .foregroundStyle(Color.appSecondary)
                    .lineLimit(1)
                if let status = model.status, !status.isClean {
                    Circle()
                        .fill(Color.appOrange)
                        .frame(width: 5, height: 5)
                }
                Spacer()
                if model.commitPanelTab == .commit {
                    Text("\(model.status?.stagedCount ?? 0) 已暂存")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                } else {
                    Text("\(model.shelves.count) 个搁置")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color.appSubtle.opacity(0.7))
        }
    }

    private func commitTab(selected: Bool, title: String, count: Int?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.appText : Color.appSecondary)
                    if let count, count > 0 {
                        Text("\(count)")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(Color.appTertiary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 0.5)
                            .background(Color.appBorder.opacity(0.6), in: Capsule())
                    }
                }
                .padding(.horizontal, 13)
                .frame(height: 38)
                Rectangle()
                    .fill(selected ? Color.appAccent : Color.clear)
                    .frame(height: 1.5)
            }
        }
        .buttonStyle(.plain)
    }

    private var shelfPanel: some View {
        VStack(spacing: 0) {
            if model.shelves.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "tray")
                        .font(.system(size: 25, weight: .light))
                        .foregroundStyle(Color.appTertiary)
                    Text("还没有搁置")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.appSecondary)
                    Text("把未提交更改暂时收起来，稍后再恢复。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.shelves) { shelf in
                            ShelfRow(shelf: shelf)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            HStack(spacing: 8) {
                Button {
                    model.openDialog(.shelfCreate)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "tray.and.arrow.down")
                            .font(.system(size: 10.5))
                        Text("搁置当前更改…")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(model.allFilesCount > 0 ? Color.appText : Color.appTertiary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .disabled(model.allFilesCount == 0)
                Spacer()
                Text("Shelf 独立于 Git stash")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
            }
            .padding(.horizontal, 12)
            .frame(height: 50)
        }
    }

    private var sections: [ChangeSection] {
        guard let status = model.status else { return [] }
        var result: [ChangeSection] = []
        if !status.conflictedFiles.isEmpty {
            result.append(ChangeSection(id: "conflicts", title: "冲突", files: status.conflictedFiles, staged: false, conflicted: true))
        }
        if !status.stagedFiles.isEmpty {
            result.append(ChangeSection(id: "staged", title: "已暂存", files: status.stagedFiles, staged: true))
        }
        if !status.unstagedFiles.isEmpty {
            result.append(ChangeSection(id: "unstaged", title: "未暂存", files: status.unstagedFiles, staged: false))
        }
        if !status.untrackedFiles.isEmpty {
            result.append(ChangeSection(id: "untracked", title: "未跟踪", files: status.untrackedFiles, staged: false, untracked: true))
        }
        return result
    }

    private var emptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Color.appTertiary)
            Text("没有未提交的更改")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.appSecondary)
            Text("工作区是干净的")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 64)
    }

    @ViewBuilder
    private func changeSection(_ section: ChangeSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Button {
                    if expandedSections.contains(section.id) { expandedSections.remove(section.id) }
                    else { expandedSections.insert(section.id) }
                } label: {
                    Image(systemName: expandedSections.contains(section.id) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.appTertiary)
                        .frame(width: 12)
                }
                .buttonStyle(.plain)
                Text(section.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.appSecondary)
                Text("\(section.files.count) 个文件")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
                Spacer()
                if section.id == "staged" {
                    smallAction("minus.circle", help: "全部取消暂存") {
                        Task { await model.unstageAll() }
                    }
                } else if section.id == "unstaged" || section.id == "untracked" {
                    smallAction("plus.circle", help: "全部暂存") {
                        Task { await model.stageAll() }
                    }
                }
                if section.id == "unstaged" {
                    smallAction("trash", help: "丢弃全部未暂存更改") {
                        Task { await model.discard(paths: section.files.map { $0.path }, scope: .worktree) }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 9)
            .padding(.bottom, 3)

            if expandedSections.contains(section.id) {
                ForEach(section.files) { file in
                    ChangeRow(
                        file: file,
                        section: section,
                        hovered: hoveredEntry == "\(section.id):\(file.path)",
                        onHover: { hoveredEntry = $0 ? "\(section.id):\(file.path)" : (hoveredEntry == "\(section.id):\(file.path)" ? nil : hoveredEntry) }
                    )
                }
            }
        }
    }

    private func smallAction(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appTertiary)
                .frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var messageArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("提交信息")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.appSecondary)
                Spacer()
                if !model.recentCommitMessages.isEmpty {
                    Menu {
                        ForEach(model.recentCommitMessages, id: \.self) { recent in
                            Button(firstLine(recent)) {
                                message = recent
                                model.setDraft(recent)
                            }
                        }
                        Divider()
                        Button("清空提交历史") { model.clearCommitMessageHistory() }
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.appTertiary)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("最近的提交说明")
                    .accessibilityLabel("最近的提交说明")
                }
                Text("\(model.status?.stagedCount ?? 0) 个文件已暂存")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
            }
            .padding(.horizontal, 12)

            ZStack(alignment: .topLeading) {
                TextEditor(text: messageBinding)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .padding(7)
                    .background(Color.appSubtle)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(messageFocused ? Color.appAccent.opacity(0.7) : Color.appBorder, lineWidth: messageFocused ? 1.2 : 0.8)
                    )
                    .cornerRadius(6)
                    .frame(minHeight: 92, maxHeight: 150)
                    .focused($messageFocused)
                if message.isEmpty {
                    Text("描述本次更改…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.appTertiary)
                        .padding(.leading, 12)
                        .padding(.top, 15)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 12)

            HStack(spacing: 5) {
                Image(systemName: identityConfigured ? "person.crop.circle" : "exclamationmark.triangle")
                    .font(.system(size: 9.5))
                    .foregroundStyle(identityConfigured ? Color.appTertiary : Color.appOrange)
                Text(authorLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(identityConfigured ? Color.appTertiary : Color.appOrange)
                    .lineLimit(1)
                Spacer()
                Text("\(message.count)")
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(Color.appTertiary)
            }
            .padding(.horizontal, 12)

            HStack(spacing: 8) {
                Button {
                    commit(push: false)
                } label: {
                    Text(committing ? "提交中…" : (amend ? "修正提交" : "提交"))
                        .font(.system(size: 12, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .foregroundStyle(canCommit ? Color.white : Color.appTertiary)
                        .background(canCommit ? Color.appAccent : Color.appBorder.opacity(0.6), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canCommit || committing)

                Button {
                    commit(push: true)
                } label: {
                    Text("提交并推送…")
                        .font(.system(size: 12))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .foregroundStyle(canCommit ? Color.appText : Color.appTertiary)
                        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .disabled(!canCommit || committing)
            }
            .padding(.horizontal, 12)

            HStack(spacing: 10) {
                Toggle("修正上次提交", isOn: $amend)
                    .toggleStyle(CommitCheckboxStyle())
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appSecondary)
                Toggle("签收", isOn: $signoff)
                    .toggleStyle(CommitCheckboxStyle())
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appSecondary)
                Menu {
                    ForEach(CommitSigningMode.allCases) { mode in
                        Button {
                            signingMode = mode
                        } label: {
                            if signingMode == mode {
                                Label(mode.title, systemImage: "checkmark")
                            } else {
                                Text(mode.title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "signature")
                            .font(.system(size: 10))
                        Text("签名")
                            .font(.system(size: 9.5))
                    }
                    .foregroundStyle(signingMode == .config ? Color.appTertiary : Color.appAccent)
                    .frame(height: 18)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(signingMode.title)
                .accessibilityLabel(signingMode.title)
                Spacer()
                if amend {
                    Text("将替换 HEAD").font(.system(size: 9.5)).foregroundStyle(Color.appOrange)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .padding(.top, 9)
        .background(Color.appPanel)
    }

    private func firstLine(_ text: String) -> String {
        let line = text.split(separator: "\n").first.map(String.init) ?? text
        return line.count > 58 ? String(line.prefix(57)) + "…" : line
    }

    private var messageBinding: Binding<String> {
        Binding(
            get: { message },
            set: { value in
                message = value
                model.setDraft(value)
            }
        )
    }

    private var effectiveMessage: String {
        message.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: "\n")
    }

    private var canCommit: Bool {
        !effectiveMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (model.status?.conflictCount ?? 0) == 0 &&
        ((model.status?.stagedCount ?? 0) > 0 || amend)
    }

    private var identityConfigured: Bool {
        if model.settings.useAppIdentity, !model.settings.userName.isEmpty, !model.settings.userEmail.isEmpty {
            return true
        }
        return !(model.info?.identity.name ?? "").isEmpty && !(model.info?.identity.email ?? "").isEmpty
    }

    private var authorLabel: String {
        if model.settings.useAppIdentity, !model.settings.userName.isEmpty {
            return "\(model.settings.userName) <\(model.settings.userEmail)>"
        }
        let name = model.info?.identity.name ?? "未配置作者"
        let email = model.info?.identity.email.map { " <\($0)>" } ?? ""
        return name + email
    }

    private func commit(push: Bool) {
        guard !committing else { return }
        let effective = effectiveMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !effective.isEmpty else {
            model.showToast(.error, "请填写提交说明")
            messageFocused = true
            return
        }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (model.status?.conflictCount ?? 0) == 0 else {
            model.showToast(.error, "请先解决冲突")
            return
        }
        guard (model.status?.stagedCount ?? 0) > 0 || amend else {
            model.showToast(.error, "暂存区没有可提交的更改")
            return
        }
        committing = true
        Task {
            let ok = await model.commit(message: trimmed, options: CommitOptions(amend: amend, signoff: signoff, sign: signingMode.option))
            committing = false
            if ok {
                message = ""
                amend = false
                if push {
                    model.openDialog(.push(commitCreated: true))
                }
            }
        }
    }
}

struct ChangeSection: Identifiable {
    var id: String
    var title: String
    var files: [StatusFile]
    var staged: Bool
    var conflicted = false
    var untracked = false
}

struct ChangeRow: View {
    @EnvironmentObject private var model: AppModel
    let file: StatusFile
    let section: ChangeSection
    var hovered: Bool
    var onHover: (Bool) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if section.conflicted {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.statusConflict)
                    .frame(width: 14)
            } else {
                Button {
                    Task {
                        await model.toggleStage(file, staged: section.staged)
                    }
                } label: {
                    Image(systemName: section.staged ? "checkmark.square.fill" : "square")
                        .font(.system(size: 12.5))
                        .foregroundStyle(section.staged ? Color.appAccent : Color.appTertiary)
                }
                .buttonStyle(.plain)
            }

            Text(file.displayStatus)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.white)
                .frame(width: 14, height: 14)
                .background(Format.statusColor(file.displayStatus), in: RoundedRectangle(cornerRadius: 3))

            VStack(alignment: .leading, spacing: 0) {
                Text(Format.fileName(file.path))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !Format.parentDirectory(file.path).isEmpty {
                    Text(Format.parentDirectory(file.path))
                        .font(.system(size: 9))
                        .foregroundStyle(Color.appTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 4)

            if file.binary {
                Text("BIN")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(Color.appTertiary)
            } else if file.additions > 0 || file.deletions > 0 {
                HStack(spacing: 4) {
                    if file.additions > 0 {
                        Text("+\(file.additions)").foregroundStyle(Color.appGreen)
                    }
                    if file.deletions > 0 {
                        Text("-\(file.deletions)").foregroundStyle(Color.appRed)
                    }
                }
                .font(.system(size: 9, weight: .medium).monospacedDigit())
            }

            if hovered {
                Menu {
                    if section.conflicted {
                        Button("标记为已解决") {
                            Task { await model.resolveConflict(paths: [file.path], resolution: .mark) }
                        }
                        Button("使用我的版本") {
                            Task { await model.resolveConflict(paths: [file.path], resolution: .ours) }
                        }
                        Button("使用对方版本") {
                            Task { await model.resolveConflict(paths: [file.path], resolution: .theirs) }
                        }
                    } else {
                        if section.staged {
                            Button("取消暂存") { Task { await model.toggleStage(file, staged: true) } }
                        } else {
                            Button("暂存") { Task { await model.toggleStage(file, staged: false) } }
                        }
                        Button("丢弃更改…") {
                            Task { await model.discard(paths: [file.path], scope: section.untracked ? .worktree : (section.staged ? .both : .worktree)) }
                        }
                    }
                    Divider()
                    Button("在 Finder 中显示") {
                        let path = URL(fileURLWithPath: model.worktree ?? "").appendingPathComponent(file.path).path
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                    Button("复制相对路径") { model.copyToPasteboard(file.path) }
                    if !section.untracked && !section.conflicted {
                        Divider()
                        Button("查看 Blame（HEAD）") { Task { await model.openBlame(path: file.path) } }
                        Button("查看文件历史") { Task { await model.showFileHistory(path: file.path) } }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.appTertiary)
                        .frame(width: 18, height: 18)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 3.5)
        .frame(minHeight: 26)
        .background(hovered ? Color.appHover.opacity(0.8) : Color.clear)
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .onTapGesture(count: 2) {
            openDiff()
        }
        .onTapGesture {
            openDiff()
        }
        .contextMenu {
            Button("查看差异") { openDiff() }
            if section.conflicted {
                Button("使用我的版本") { Task { await model.resolveConflict(paths: [file.path], resolution: .ours) } }
                Button("使用对方版本") { Task { await model.resolveConflict(paths: [file.path], resolution: .theirs) } }
                Button("标记为已解决") { Task { await model.resolveConflict(paths: [file.path], resolution: .mark) } }
            } else if section.staged {
                Button("取消暂存") { Task { await model.toggleStage(file, staged: true) } }
            } else {
                Button("暂存") { Task { await model.toggleStage(file, staged: false) } }
            }
            Divider()
            Button("复制相对路径") { model.copyToPasteboard(file.path) }
            if !section.untracked && !section.conflicted {
                Divider()
                Button("查看 Blame（HEAD）") { Task { await model.openBlame(path: file.path) } }
                Button("查看文件历史") { Task { await model.showFileHistory(path: file.path) } }
            }
        }
    }

    private func openDiff() {
        Task {
            await model.openDiff(
                path: file.path,
                staged: section.staged,
                untracked: section.untracked
            )
        }
    }
}

struct CommitCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 10.5))
                    .foregroundStyle(configuration.isOn ? Color.appAccent : Color.appTertiary)
                configuration.label
            }
        }
        .buttonStyle(.plain)
    }
}

struct ShelfRow: View {
    @EnvironmentObject private var model: AppModel
    let shelf: ShelfRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "tray.full")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appPurple)
                Text(shelf.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                Spacer()
                Text("\(shelf.fileCount) 个文件")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
            }
            if !shelf.message.isEmpty {
                Text(shelf.message)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appSecondary)
                    .lineLimit(2)
            }
            HStack(spacing: 6) {
                if let branch = shelf.branch {
                    Label(branch, systemImage: "arrow.triangle.branch")
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appTertiary)
                        .lineLimit(1)
                }
                Text(Format.dateRelative(shelf.createdAt))
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
                Spacer()
                Button("查看") { model.openDialog(.shelfDetail(shelf)) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appSecondary)
                Button("应用") { Task { await model.applyShelf(shelf, pop: false) } }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                Button("弹出") { Task { await model.applyShelf(shelf, pop: true) } }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                Menu {
                    Button("删除搁置", role: .destructive) { Task { await model.deleteShelf(shelf) } }
                    Divider()
                    Button("复制提交哈希") { model.copyToPasteboard(shelf.oid) }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(Color.appSubtle.opacity(0.32), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder.opacity(0.7), lineWidth: 0.7))
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
    }
}