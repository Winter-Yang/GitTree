import SwiftUI
import AppKit
import GitTreeCore

struct LogView: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var searchFocused: Bool
    @State private var search = ""
    @State private var author = ""
    @State private var path = ""
    @State private var hoveredHash: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            filterBar
            if model.selectedCommitHashes.count > 1 {
                selectionBar
            }
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            tableHeader
            Rectangle().fill(Color.appBorder.opacity(0.8)).frame(height: 0.7)
            content
        }
        .background(Color.appPanel)
        .focusSection()
        .onAppear {
            search = model.logFilters.search
            author = model.logFilters.author
            path = model.logFilters.path
        }
        .onChange(of: model.worktree) { _, _ in
            search = model.logFilters.search
            author = model.logFilters.author
            path = model.logFilters.path
        }
        .onReceive(NotificationCenter.default.publisher(for: .gitTreeFocusSearch)) { _ in
            focusSearchField()
        }
        .onChange(of: model.focusSearchToken) { _, _ in
            focusSearchField()
        }
        .onAppear {
            if model.focusSearchToken > 0 {
                model.focusSearchToken = 0
                focusSearchField()
            }
        }
    }

    private func focusSearchField() {
        DispatchQueue.main.async {
            searchFocused = true
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.appAccent)
            if model.logFilters.path.isEmpty {
                Text(model.logFilters.scope == "all" ? "Log: 全部分支" : "Log: HEAD")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.appText)
                if let branch = model.info?.branch {
                    Text(branch)
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appTertiary)
                        .lineLimit(1)
                }
            } else {
                HStack(spacing: 5) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 10))
                    Text("文件历史")
                        .font(.system(size: 11, weight: .semibold))
                    Text(Format.fileName(model.logFilters.path))
                        .font(AppFont.monoSmall)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("跟随重命名")
                        .font(.system(size: 8.5))
                        .foregroundStyle(Color.appSecondary)
                    Button {
                        Task { await model.clearFileHistoryFilter() }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Color.appTertiary)
                            .frame(width: 14, height: 14)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除文件历史过滤")
                }
                .foregroundStyle(Color.appAccent)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.appAccentSoft, in: Capsule())
                .help(model.logFilters.path)
            }
            Spacer()
            if model.logLoading {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
            }
            Button {
                Task { await model.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.appSecondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("刷新")
            .accessibilityLabel("刷新日志")
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }

    private var selectionBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appAccent)
            Text("已选择 \(model.selectedCommitHashes.count) 个提交")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.appText)
            Spacer()
            if model.selectedCommitHashes.count == 2 {
                Button("比较这两个提交…") { model.openCompareSelectedCommits() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appAccent)
            }
            Button("批量拣选") { Task { await model.cherryPickSelected() } }
                .buttonStyle(.borderless)
                .font(.system(size: 10))
                .foregroundStyle(Color.appAccent)
            Button("清除") {
                Task { await model.selectCommit(model.log.first?.hash) }
            }
            .buttonStyle(.borderless)
            .font(.system(size: 10))
            .foregroundStyle(Color.appSecondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background(Color.appAccent.opacity(0.06))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.appBorder.opacity(0.6)).frame(height: 0.5)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
                TextField("文本或哈希", text: $search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .focused($searchFocused)
                    .onSubmit { apply { $0.search = search } }
                if !search.isEmpty {
                    Button {
                        search = ""
                        apply { $0.search = "" }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.appTertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))
            .frame(width: 170)

            Menu {
                Button("HEAD") { apply { $0.scope = "head" } }
                Button("全部分支") { apply { $0.scope = "all" } }
            } label: {
                FilterChip(title: model.logFilters.scope == "all" ? "全部分支" : "HEAD", icon: "arrow.triangle.branch")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            HStack(spacing: 4) {
                Image(systemName: "person")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
                TextField("作者", text: $author)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .onSubmit { apply { $0.author = author } }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(width: 84)
            .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))

            Menu {
                ForEach(LogFilters.DateFilter.allCases, id: \.self) { filter in
                    Button(filter.title) { apply { $0.date = filter } }
                }
            } label: {
                FilterChip(title: model.logFilters.date == .all ? "日期" : model.logFilters.date.title, icon: "calendar")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            HStack(spacing: 4) {
                Image(systemName: "folder")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
                TextField("路径", text: $path)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .onSubmit { apply { $0.path = path } }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(width: 100)
            .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))

            if hasFilters {
                Button {
                    search = ""
                    author = ""
                    path = ""
                    apply {
                        $0.search = ""
                        $0.author = ""
                        $0.path = ""
                        $0.date = .all
                        $0.scope = "head"
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appAccent)
                }
                .buttonStyle(.plain)
                .help("清除筛选")
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 9)
        .frame(height: 42)
    }

    private var tableHeader: some View {
        HStack(spacing: 0) {
            Text("提交信息")
                .padding(.leading, 90)
            Spacer()
            Text("作者").frame(width: 110, alignment: .leading)
            Text("日期").frame(width: 82, alignment: .leading)
            Color.clear.frame(width: 14)
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(Color.appTertiary)
        .frame(height: 26)
        .background(Color.appToolbar)
    }

    @ViewBuilder
    private var content: some View {
        if model.logLoading && model.log.isEmpty {
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("正在加载提交历史…")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.appTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.log.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.log.enumerated()), id: \.element.id) { index, commit in
                        Button {
                            let flags = NSEvent.modifierFlags
                            Task {
                                await model.selectCommit(
                                    commit.hash,
                                    command: flags.contains(.command),
                                    shift: flags.contains(.shift)
                                )
                            }
                        } label: {
                            LogRow(
                                commit: commit,
                                row: index < model.graph.rows.count ? model.graph.rows[index] : nil,
                                laneCount: model.graph.laneCount,
                                selected: model.selectedCommitHashes.contains(commit.hash),
                                hovered: hoveredHash == commit.hash
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(commit.subject)，\(commit.author.name)，\(Format.date(commit.author.date))")
                        .accessibilityHint("选择此提交")
                        .onHover { hovering in
                            if hovering { hoveredHash = commit.hash }
                            else if hoveredHash == commit.hash { hoveredHash = nil }
                        }
                        .contextMenu {
                            if model.selectedCommitHashes.count > 1, model.selectedCommitHashes.contains(commit.hash) {
                                Button("拣选选中的 \(model.selectedCommitHashes.count) 个提交") {
                                    Task { await model.cherryPickSelected() }
                                }
                                if model.selectedCommitHashes.count == 2 {
                                    Button("比较选中的提交…") { model.openCompareSelectedCommits() }
                                }
                                Divider()
                            }
                            Button("查看提交详情") { Task { await model.selectCommit(commit.hash) } }
                            Button("在此提交新建分支…") {
                                Task { await model.selectCommit(commit.hash) }
                                model.openDialog(.createBranch(startPoint: commit.hash))
                            }
                            Button("创建标签…") {
                                model.openDialog(.createTag(target: commit.hash))
                            }
                            Divider()
                            Button("从此提交开始交互式变基…") {
                                model.openDialog(.interactiveRebase(commitHash: commit.hash))
                            }
                            Button("拣选此提交") {
                                Task { await model.cherryPick(commit.hash) }
                            }
                            Button("重置当前分支到此提交…") {
                                model.openDialog(.resetBranch(commitHash: commit.hash))
                            }
                            Button("还原此提交…") {
                                let alert = NSAlert()
                                alert.messageText = "还原提交“\(commit.subject)”？"
                                alert.informativeText = "将创建一个反向提交。若发生冲突，可在冲突窗口中继续、中止或跳过。"
                                alert.alertStyle = .warning
                                alert.addButton(withTitle: "还原")
                                alert.addButton(withTitle: "取消")
                                if alert.runModal() == .alertFirstButtonReturn {
                                    Task { await model.revertCommit(commit.hash) }
                                }
                            }
                            Divider()
                            Button("导出补丁…") {
                                Task { await model.exportCommitPatch(commit.hash) }
                            }
                            Button("导出 ZIP 归档…") {
                                Task { await model.exportArchive(commit: commit.hash, format: .zip) }
                            }
                            Button("导出 tar.gz 归档…") {
                                Task { await model.exportArchive(commit: commit.hash, format: .tarGz) }
                            }
                            Button("复制完整哈希") { model.copyToPasteboard(commit.hash) }
                            Button("复制短哈希") { model.copyToPasteboard(commit.shortHash) }
                            Button("复制提交说明") { model.copyToPasteboard(commit.subject) }
                        }
                    }

                    if model.logHasMore {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.mini).scaleEffect(0.75)
                            Text("正在加载更多…")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.appTertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .onAppear {
                            Task { await model.loadMoreLog() }
                        }
                    } else if !model.log.isEmpty {
                        Text("已加载全部 \(model.log.count) 条提交")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appTertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Color.appTertiary)
            Text("没有匹配的提交")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.appSecondary)
            if hasFilters {
                Text("调整搜索或筛选条件，或清除全部筛选。")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.appTertiary)
            } else if model.status?.unborn == true {
                Text("仓库还没有提交。在左侧提交面板创建第一个提交。")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.appTertiary)
            } else {
                Text("当前分支没有可显示的历史。")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.appTertiary)
            }
            if hasFilters {
                Button("清除筛选") {
                    search = ""
                    author = ""
                    path = ""
                    apply {
                        $0.search = ""
                        $0.author = ""
                        $0.path = ""
                        $0.date = .all
                        $0.scope = "head"
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var hasFilters: Bool {
        !model.logFilters.search.isEmpty || !model.logFilters.author.isEmpty ||
        !model.logFilters.path.isEmpty || model.logFilters.date != .all || model.logFilters.scope != "head"
    }

    private func apply(_ update: @escaping (inout LogFilters) -> Void) {
        Task {
            await model.setLogFilters(update)
        }
    }
}

struct FilterChip: View {
    var title: String
    var icon: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9))
                .foregroundStyle(Color.appTertiary)
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appSecondary)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(Color.appTertiary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))
    }
}

struct LogRow: View {
    let commit: CommitSummary
    let row: GraphRow?
    let laneCount: Int
    let selected: Bool
    let hovered: Bool

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if let row {
                    GraphCell(row: row, laneCount: laneCount, selected: selected)
                } else {
                    Color.clear
                }
            }
            .frame(width: 90, height: AppMetrics.rowHeight)

            HStack(spacing: 5) {
                ForEach(commit.refs.prefix(3)) { ref in
                    RefPill(ref: ref, selected: selected)
                }
                Text(commit.subject.isEmpty ? "(无提交说明)" : commit.subject)
                    .font(.system(size: 11.5, weight: commit.isMerge ? .medium : .regular))
                    .foregroundStyle(selected ? Color.white : Color.appText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if commit.refs.count > 3 {
                    Text("+\(commit.refs.count - 3)")
                        .font(.system(size: 9))
                        .foregroundStyle(selected ? Color.white.opacity(0.7) : Color.appTertiary)
                }
                if let signature = commit.signatureStatus {
                    Image(systemName: CommitSignaturePresentation.icon(signature))
                        .font(.system(size: 9.5))
                        .foregroundStyle(CommitSignaturePresentation.color(signature, selected: selected))
                        .help(CommitSignaturePresentation.title(signature) + (commit.signatureSigner.map { " · \($0)" } ?? ""))
                        .accessibilityLabel(CommitSignaturePresentation.title(signature))
                }
            }
            .padding(.leading, 2)
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(commit.author.name)
                .font(.system(size: 10.5))
                .foregroundStyle(selected ? Color.white.opacity(0.9) : Color.appSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 110, alignment: .leading)

            Text(Format.date(commit.author.date))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(selected ? Color.white.opacity(0.8) : Color.appTertiary)
                .frame(width: 82, alignment: .leading)

            Color.clear.frame(width: 14)
        }
        .frame(height: AppMetrics.rowHeight)
        .background(
            selected
                ? Color.appSelectionStrong
                : (hovered ? Color.appHover.opacity(0.7) : Color.clear)
        )
        .contentShape(Rectangle())
    }
}

struct RefPill: View {
    let ref: RefLabel
    let selected: Bool

    var body: some View {
        Text(displayName)
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundStyle(selected ? Color.white : foreground)
            .lineLimit(1)
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 3)
                    .fill(selected ? Color.white.opacity(0.2) : background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .stroke(selected ? Color.white.opacity(0.35) : border.opacity(0.55), lineWidth: 0.6)
            )
    }

    private var displayName: String {
        switch ref.kind {
        case .head: return "HEAD"
        case .tag: return ref.name
        case .remote: return ref.name
        default: return ref.name
        }
    }

    private var foreground: Color {
        switch ref.kind {
        case .tag: return .appOrange
        case .head: return .appAccent
        case .remote: return .appSecondary
        default: return .appAccent
        }
    }

    private var background: Color {
        switch ref.kind {
        case .tag: return Color.appOrange.opacity(0.10)
        case .remote: return Color.appSecondary.opacity(0.10)
        default: return Color.appAccent.opacity(0.10)
        }
    }

    private var border: Color {
        foreground
    }
}

struct GraphCell: View {
    let row: GraphRow
    let laneCount: Int
    let selected: Bool

    private let laneStep: CGFloat = 13
    private let left: CGFloat = 11
    private let height: CGFloat = AppMetrics.rowHeight

    var body: some View {
        Canvas { context, size in
            let mid = height / 2
            let nodeX = x(row.lane)
            let lineWidth: CGFloat = 1.5

            func laneStroke(_ lane: Int) -> Color {
                selected ? Color.white.opacity(0.9) : Color(hex: laneColor(lane))
            }

            for index in row.lanesBefore.indices where row.lanesBefore[index] != nil {
                if row.isNewLane && index == row.lane { continue }
                let color = laneStroke(index)
                var path = Path()
                if index == row.lane {
                    path.move(to: CGPoint(x: nodeX, y: 0))
                    path.addLine(to: CGPoint(x: nodeX, y: mid))
                } else if row.mergeLanes.contains(index) {
                    path.move(to: CGPoint(x: x(index), y: 0))
                    path.addCurve(
                        to: CGPoint(x: nodeX, y: mid),
                        control1: CGPoint(x: x(index), y: mid - 9),
                        control2: CGPoint(x: nodeX, y: mid - 9)
                    )
                } else {
                    path.move(to: CGPoint(x: x(index), y: 0))
                    path.addLine(to: CGPoint(x: x(index), y: height))
                }
                context.stroke(path, with: .color(color), lineWidth: lineWidth)
            }

            for link in row.parentLinks {
                let color = laneStroke(link.lane)
                var path = Path()
                if link.lane == row.lane {
                    path.move(to: CGPoint(x: nodeX, y: mid))
                    path.addLine(to: CGPoint(x: nodeX, y: height))
                } else {
                    path.move(to: CGPoint(x: nodeX, y: mid))
                    path.addCurve(
                        to: CGPoint(x: x(link.lane), y: height),
                        control1: CGPoint(x: nodeX, y: mid + 9),
                        control2: CGPoint(x: x(link.lane), y: mid + 9)
                    )
                }
                context.stroke(path, with: .color(color), lineWidth: lineWidth)
            }

            let nodeRect = CGRect(x: nodeX - 3.6, y: mid - 3.6, width: 7.2, height: 7.2)
            if row.parentLinks.count > 1 {
                context.fill(Path(ellipseIn: nodeRect.insetBy(dx: 1.6, dy: 1.6)), with: .color(laneStroke(row.lane)))
                context.stroke(Path(ellipseIn: nodeRect), with: .color(laneStroke(row.lane)), lineWidth: 1.5)
            } else {
                context.fill(Path(ellipseIn: nodeRect), with: .color(selected ? Color.white : Color.appPanel))
                context.stroke(Path(ellipseIn: nodeRect), with: .color(laneStroke(row.lane)), lineWidth: 1.7)
            }
        }
        .frame(width: 90, height: height)
        .clipped()
    }

    private func x(_ lane: Int) -> CGFloat {
        left + CGFloat(lane) * laneStep
    }
}