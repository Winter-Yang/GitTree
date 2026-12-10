import SwiftUI
import GitTreeCore

struct DetailPanelView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showNoteEditor = false

    var body: some View {
        VStack(spacing: 0) {
            filesHeader
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            fileList
                .frame(height: 300)
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            detailHeader
            detailContent
        }
        .background(Color.appPanel)
        .focusSection()
        .sheet(isPresented: $showNoteEditor) {
            if let commit = model.selectedCommit {
                NoteEditorSheet(commitHash: commit.hash, initial: model.selectedCommitNote)
                    .environmentObject(model)
            }
        }
    }

    private var filesHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appSecondary)
            Text(filesTitle)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.appText)
            Text("\(files.count) 个文件")
                .font(.system(size: 10))
                .foregroundStyle(Color.appTertiary)
            Spacer()
            if let commit = model.selectedCommit, commit.totalAdditions + commit.totalDeletions > 0 {
                HStack(spacing: 4) {
                    Text("+\(commit.totalAdditions)").foregroundStyle(Color.appGreen)
                    Text("-\(commit.totalDeletions)").foregroundStyle(Color.appRed)
                }
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
            }
            Button {
                model.detailPanelVisible = false
            } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .help("隐藏详情面板")
            .accessibilityLabel("隐藏详情面板")
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
    }

    private var filesTitle: String {
        model.selectedCommit == nil ? "工作区更改" : "变更文件"
    }

    private var files: [ChangedFile] {
        if let commit = model.selectedCommit {
            return commit.files
        }
        guard let status = model.status else { return [] }
        return status.files.filter { $0.kind != .ignored }.map { file in
            ChangedFile(
                path: file.path,
                origPath: file.origPath,
                status: file.displayStatus,
                additions: file.additions,
                deletions: file.deletions,
                binary: file.binary
            )
        }
    }

    @ViewBuilder
    private var fileList: some View {
        if files.isEmpty {
            VStack(spacing: 7) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 21, weight: .light))
                    .foregroundStyle(Color.appTertiary)
                Text(model.selectedCommit == nil ? "没有更改" : "此提交没有变更文件")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.appTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(buildTree(files)) { entry in
                        FileTreeRow(
                            entry: entry,
                            selected: model.selectedPath == entry.path,
                            revision: model.selectedCommit?.hash,
                            onClick: { open(entry) }
                        )
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func buildTree(_ files: [ChangedFile]) -> [FileTreeEntry] {
        var rows: [FileTreeEntry] = []
        var directories = Set<String>()
        for file in files.sorted(by: { $0.path.localizedStandardCompare($1.path) == .orderedAscending }) {
            let components = file.path.components(separatedBy: "/")
            guard !components.isEmpty else { continue }
            for depth in 0..<(components.count - 1) {
                let dirPath = components[0...depth].joined(separator: "/")
                if directories.insert(dirPath).inserted {
                    rows.append(FileTreeEntry(id: "dir:\(dirPath)", path: dirPath, name: components[depth], depth: depth, isDirectory: true, file: nil))
                }
            }
            rows.append(FileTreeEntry(
                id: "file:\(file.path)",
                path: file.path,
                name: components.last ?? file.path,
                depth: components.count - 1,
                isDirectory: false,
                file: file
            ))
        }
        return rows
    }

    private func open(_ entry: FileTreeEntry) {
        guard !entry.isDirectory else { return }
        model.selectedPath = entry.path
        if let commit = model.selectedCommit {
            Task {
                await model.openDiff(
                    path: entry.path,
                    staged: false,
                    commit: commit.hash,
                    parent: commit.parents.first
                )
            }
            return
        }
        guard let file = model.status?.files.first(where: { $0.path == entry.path }) else { return }
        Task {
            if file.untracked {
                await model.openDiff(path: file.path, staged: false, untracked: true)
            } else if file.staged && !file.unstaged {
                await model.openDiff(path: file.path, staged: true)
            } else {
                await model.openDiff(path: file.path, staged: false)
            }
        }
    }

    private var detailHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appSecondary)
            Text("提交详情")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.appText)
            Spacer()
            if let commit = model.selectedCommit {
                Text(commit.shortHash)
                    .font(AppFont.monoSmall)
                    .foregroundStyle(Color.appTertiary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Color.appSubtle.opacity(0.55))
    }

    @ViewBuilder
    private var detailContent: some View {
        if model.detailLoading {
            VStack {
                ProgressView().controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let commit = model.selectedCommit {
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    Text(commit.subject)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.appText)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 7) {
                        ZStack {
                            Circle().fill(authorColor(commit.author.name).opacity(0.16))
                            Text(String(commit.author.name.prefix(1)).uppercased())
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(authorColor(commit.author.name))
                        }
                        .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(commit.author.name)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.appText)
                            Text(Format.fullDate(commit.author.date))
                                .font(.system(size: 9.5))
                                .foregroundStyle(Color.appTertiary)
                        }
                        Spacer()
                    }

                    HStack(spacing: 6) {
                        ForEach(commit.refs) { ref in
                            RefPill(ref: ref, selected: false)
                        }
                        if commit.refs.isEmpty {
                            Text("无引用")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Color.appTertiary)
                        }
                    }

                    if !commit.body.isEmpty && commit.body != commit.subject {
                        Text(commit.body)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.appSecondary)
                            .textSelection(.enabled)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        DetailLine(label: "提交", value: commit.hash, mono: true, copy: true) {
                            model.copyToPasteboard(commit.hash)
                        }
                        DetailLine(label: "作者", value: "\(commit.author.name) <\(commit.author.email)>")
                        if commit.committer.name != commit.author.name {
                            DetailLine(label: "提交者", value: "\(commit.committer.name) <\(commit.committer.email)>")
                        }
                        if let signature = commit.signatureStatus {
                            DetailLine(label: "签名", value: CommitSignaturePresentation.title(signature))
                            if let signer = commit.signatureSigner, !signer.isEmpty {
                                DetailLine(label: "签名者", value: signer)
                            }
                        }
                        if commit.parents.count > 1 {
                            HStack(spacing: 4) {
                                Text("父提交")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.appTertiary)
                                    .frame(width: 42, alignment: .leading)
                                ForEach(commit.parents, id: \.self) { parent in
                                    Button(String(parent.prefix(8))) {
                                        Task { await model.selectCommit(parent) }
                                    }
                                    .buttonStyle(.plain)
                                    .font(AppFont.monoSmall)
                                    .foregroundStyle(Color.appAccent)
                                }
                            }
                        }
                    }
                    .padding(.top, 2)

                    Divider()

                    HStack(spacing: 5) {
                        Image(systemName: "note.text")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.appTertiary)
                        Text("备注")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.appTertiary)
                        Spacer()
                        Button(model.selectedCommitNote == nil ? "添加备注…" : "编辑") {
                            showNoteEditor = true
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appAccent)
                    }
                    if let note = model.selectedCommitNote {
                        Text(note)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.appSecondary)
                            .textSelection(.enabled)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("无备注")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appTertiary)
                    }
                }
                .padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("选择一个提交")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.appSecondary)
                Text("点击提交历史中的任意一条记录，这里会显示提交说明、作者、引用与变更文件。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                if let info = model.info {
                    Divider()
                    DetailLine(label: "仓库", value: info.name)
                    DetailLine(label: "分支", value: info.branch ?? "detached HEAD")
                    DetailLine(label: "工作树", value: info.worktrees.first(where: { $0.path == model.worktree })?.displayName ?? "")
                }
                Spacer()
            }
            .padding(14)
        }
    }

    private func authorColor(_ name: String) -> Color {
        let palette: [Color] = [.appAccent, .appGreen, .appOrange, .appPurple, .appTeal]
        var hash = 0
        for scalar in name.unicodeScalars { hash = (hash &* 31 + Int(scalar.value)) & 0x7fffffff }
        return palette[hash % palette.count]
    }
}

struct FileTreeEntry: Identifiable {
    var id: String
    var path: String
    var name: String
    var depth: Int
    var isDirectory: Bool
    var file: ChangedFile?
}

struct FileTreeRow: View {
    @EnvironmentObject private var model: AppModel
    let entry: FileTreeEntry
    let selected: Bool
    var revision: String?
    let onClick: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 5) {
            if entry.isDirectory {
                Image(systemName: "folder")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appSecondary)
                    .frame(width: 14)
                Text(entry.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.appSecondary)
                    .lineLimit(1)
            } else if let file = entry.file {
                Text(file.status)
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white)
                    .frame(width: 13, height: 13)
                    .background(Format.statusColor(file.status), in: RoundedRectangle(cornerRadius: 2.5))
                Text(entry.name)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                Spacer(minLength: 3)
                if file.additions > 0 || file.deletions > 0 {
                    HStack(spacing: 3) {
                        if file.additions > 0 { Text("+\(file.additions)").foregroundStyle(Color.appGreen) }
                        if file.deletions > 0 { Text("-\(file.deletions)").foregroundStyle(Color.appRed) }
                    }
                    .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                }
            }
        }
        .padding(.leading, CGFloat(entry.depth) * 13 + 10)
        .padding(.trailing, 10)
        .frame(height: 23)
        .background(selected ? Color.appSelection : (hovering ? Color.appHover.opacity(0.65) : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: onClick)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.name)，\(entry.isDirectory ? "目录" : "文件")")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onClick() }
        .contextMenu {
            if let entryFile = entry.file, !entry.isDirectory {
                Button("查看差异") { onClick() }
                Divider()
                Button("查看 Blame") {
                    Task { await model.openBlame(path: entryFile.path, revision: revision) }
                }
                Button("查看文件历史") {
                    Task { await model.showFileHistory(path: entryFile.path) }
                }
                Divider()
                Button("复制路径") { model.copyToPasteboard(entryFile.path) }
            }
        }
    }
}

struct DetailLine: View {
    var label: String
    var value: String
    var mono = false
    var copy = false
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
                .frame(width: 42, alignment: .leading)
            Text(value)
                .font(mono ? AppFont.monoSmall : .system(size: 10))
                .foregroundStyle(Color.appSecondary)
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if copy, let action {
                Button(action: action) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 8.5))
                        .foregroundStyle(Color.appTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("复制 \(label)")
            }
        }
    }
}