import SwiftUI
import AppKit
import GitTreeCore

struct DiffView: View {
    @EnvironmentObject private var model: AppModel
    let tab: DiffTab
    @State private var mode: DiffMode = .split
    @State private var hoveredHunk: String?
    @State private var wrapLines = false
    @State private var lineSelectMode = false
    @State private var selectedLines: Set<LineSelection> = []

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            content
        }
        .background(Color.appPanel)
        .focusSection()
        .overlay(alignment: .bottom) { selectionBar }
        .onAppear { mode = model.settings.diffMode }
        .onChange(of: model.settings.diffMode) { _, value in mode = value }
        .onChange(of: mode) { _, value in
            if value != .unified {
                lineSelectMode = false
                selectedLines.removeAll()
            }
        }
        .onChange(of: tab.id) { _, _ in
            lineSelectMode = false
            selectedLines.removeAll()
        }
        .onChange(of: diffSignature) { _, _ in selectedLines.removeAll() }
        .onReceive(NotificationCenter.default.publisher(for: .gitTreeLineStageDemo)) { _ in
            selectFirstChangeBlock()
        }
        .onReceive(NotificationCenter.default.publisher(for: .gitTreeLineStageApply)) { _ in
            selectFirstChangeBlock()
            let selected = selectedLines
            Task {
                let ok = await model.applySelectedLines(tab: tab, selected: selected)
                if ok { selectedLines.removeAll() }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let diff = tab.diff {
                Text(diff.status)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white)
                    .frame(width: 16, height: 16)
                    .background(Format.statusColor(diff.status), in: RoundedRectangle(cornerRadius: 3))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(diff.path)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.appText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let old = diff.oldPath, old != diff.path {
                            Text("← \(old)")
                                .font(AppFont.monoSmall)
                                .foregroundStyle(Color.appTertiary)
                                .lineLimit(1)
                        }
                    }
                    Text("\(tab.options.staged ? "暂存区" : (tab.options.commit == nil ? "工作区" : "历史版本")) · \(diff.oldLabel) → \(diff.newLabel)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                }
                HStack(spacing: 4) {
                    Text("+\(diff.additions)").foregroundStyle(Color.appGreen)
                    Text("-\(diff.deletions)").foregroundStyle(Color.appRed)
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
            } else {
                Text(tab.path)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
            }

            Spacer(minLength: 8)

            if supportsLineSelection {
                Button {
                    lineSelectMode.toggle()
                    if lineSelectMode { mode = .unified }
                    selectedLines.removeAll()
                } label: {
                    Image(systemName: "text.insert")
                        .font(.system(size: 11))
                        .foregroundStyle(lineSelectMode ? Color.appAccent : Color.appSecondary)
                        .frame(width: 24, height: 24)
                        .background(lineSelectMode ? Color.appAccent.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .help(lineSelectMode ? "退出按行暂存" : "按行暂存：点击行号选择要暂存/取消暂存的行")
            }

            if tab.options.commit == nil, !tab.options.untracked {
                Button {
                    Task { await model.stageFilePath(tab.path, stage: !tab.options.staged) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tab.options.staged ? "minus.square" : "plus.square")
                        Text(tab.options.staged ? "取消暂存" : "暂存文件")
                    }
                    .font(.system(size: 10.5))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.appSecondary)
            }

            Picker("", selection: $mode) {
                ForEach(DiffMode.allCases, id: \.self) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .labelsHidden()
            .frame(width: 104)
            .onChange(of: mode) { _, value in
                var settings = model.settings
                settings.diffMode = value
                model.saveSettings(settings)
            }

            Menu {
                Button(wrapLines ? "单行显示长行" : "自动换行") { wrapLines.toggle() }
                Divider()
                if let tool = model.settings.externalDiffTool, !tool.isEmpty {
                    Button("用外部 Diff 工具打开") { Task { _ = await model.openExternalDiff(tab: tab) } }
                } else {
                    Button("配置外部 Diff 工具…") { model.openDialog(.appSettings(.diff)) }
                }
                Divider()
                Button("复制相对路径") { model.copyToPasteboard(tab.path) }
                Button("查看 Blame") { Task { await model.openBlame(path: tab.path, revision: tab.options.commit) } }
                Button("查看文件历史") { Task { await model.showFileHistory(path: tab.path) } }
                Divider()
                if let worktree = model.worktree {
                    Button("在 Finder 中显示") {
                        let path = URL(fileURLWithPath: worktree).appendingPathComponent(tab.path).path
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                    Button("用默认应用打开") {
                        let path = URL(fileURLWithPath: worktree).appendingPathComponent(tab.path)
                        NSWorkspace.shared.open(path)
                    }
                }
                Divider()
                Button("重新加载差异") { Task { await model.loadDiff(id: tab.id) } }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.appSecondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.trailing, 8)
        }
        .padding(.leading, 12)
        .frame(height: 48)
    }

    @ViewBuilder
    private var content: some View {
        if tab.loading {
            VStack(spacing: 9) {
                ProgressView().controlSize(.small)
                Text("正在加载差异…").font(.system(size: 11)).foregroundStyle(Color.appTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = tab.error {
            VStack(spacing: 9) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(Color.appOrange)
                Text("无法加载差异").font(.system(size: 12, weight: .medium))
                Text(error).font(.system(size: 10.5)).foregroundStyle(Color.appTertiary).multilineTextAlignment(.center)
                Button("重试") { Task { await model.loadDiff(id: tab.id) } }
                    .buttonStyle(.bordered).controlSize(.small)
            }
            .padding(30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let diff = tab.diff {
            diffBody(diff)
        } else {
            Text("没有差异").foregroundStyle(Color.appTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func diffBody(_ diff: FileDiff) -> some View {
        if diff.binary {
            BinaryDiffView(diff: diff)
        } else if diff.hunks.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: diff.tooLarge ? "doc.badge.ellipsis" : "checkmark.circle")
                    .font(.system(size: 25, weight: .light))
                    .foregroundStyle(diff.tooLarge ? Color.appOrange : Color.appTertiary)
                Text(diff.message ?? "此文件没有可显示的文本差异")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.appSecondary)
                    .multilineTextAlignment(.center)
                if diff.large {
                    Text("文件较大，差异显示可能被限制。").font(.system(size: 10)).foregroundStyle(Color.appTertiary)
                }
            }
            .padding(30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { proxy in
                ScrollView(wrapLines ? .vertical : [.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                    if diff.tooLarge, let message = diff.message {
                        Text(message)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.appOrange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(Color.appOrange.opacity(0.08))
                    }
                    if mode == .split {
                        ForEach(diff.hunks) { hunk in
                            HunkHeaderRow(
                                hunk: hunk,
                                hovered: hoveredHunk == hunk.id,
                                canStage: canStage,
                                staged: tab.options.staged,
                                onHover: { hovering in
                                    if hovering { hoveredHunk = hunk.id }
                                    else if hoveredHunk == hunk.id { hoveredHunk = nil }
                                },
                                onApply: {
                                    Task { await model.applyHunk(tab: tab, hunk: hunk, direction: tab.options.staged ? .unstage : .stage) }
                                }
                            )
                            ForEach(splitRows(hunk)) { row in
                                SplitCodeRow(row: row, wrapLines: wrapLines)
                            }
                        }
                    } else {
                        ForEach(Array(diff.hunks.enumerated()), id: \.element.id) { hunkIndex, hunk in
                            HunkHeaderRow(
                                hunk: hunk,
                                hovered: hoveredHunk == hunk.id,
                                canStage: canStage,
                                staged: tab.options.staged,
                                onHover: { hovering in
                                    if hovering { hoveredHunk = hunk.id }
                                    else if hoveredHunk == hunk.id { hoveredHunk = nil }
                                },
                                onApply: {
                                    Task { await model.applyHunk(tab: tab, hunk: hunk, direction: tab.options.staged ? .unstage : .stage) }
                                }
                            )
                            ForEach(Array(hunk.lines.enumerated()), id: \.element.id) { lineIndex, line in
                                UnifiedCodeRow(
                                    line: line,
                                    wrapLines: wrapLines,
                                    showSelectionGutter: lineSelectionEnabled,
                                    selectable: lineSelectionEnabled && isChanged(line),
                                    selected: selectedLines.contains(LineSelection(hunkIndex: hunkIndex, lineIndex: lineIndex)),
                                    onToggle: { toggleLine(hunkIndex: hunkIndex, lineIndex: lineIndex) }
                                )
                            }
                        }
                    }
                }
                .frame(minWidth: proxy.size.width, alignment: .leading)
                .padding(.bottom, 20)
                }
                .scrollIndicators(.visible)
            }
        }
    }

    private var canStage: Bool {
        tab.options.commit == nil && !tab.options.untracked
    }

    private var supportsLineSelection: Bool {
        canStage && tab.diff?.status == "M" && tab.diff?.binary == false
    }

    private var lineSelectionEnabled: Bool {
        supportsLineSelection && lineSelectMode && mode == .unified
    }

    private var diffSignature: String {
        guard let diff = tab.diff else { return "none" }
        var hasher = Hasher()
        hasher.combine(diff.path)
        hasher.combine(diff.additions)
        hasher.combine(diff.deletions)
        for hunk in diff.hunks {
            hasher.combine(hunk.header)
            for line in hunk.lines {
                hasher.combine(line.type.rawValue)
                hasher.combine(line.content)
            }
        }
        return "\(diff.path)|\(hasher.finalize())"
    }

    private func isChanged(_ line: DiffLine) -> Bool {
        line.type == .add || line.type == .delete
    }

    private func selectFirstChangeBlock() {
        guard let diff = tab.diff else { return }
        lineSelectMode = true
        mode = .unified
        for (hunkIndex, hunk) in diff.hunks.enumerated() {
            for (lineIndex, line) in hunk.lines.enumerated() where isChanged(line) {
                selectedLines.removeAll()
                toggleLine(hunkIndex: hunkIndex, lineIndex: lineIndex)
                return
            }
        }
    }

    private func toggleLine(hunkIndex: Int, lineIndex: Int) {
        guard let diff = tab.diff, hunkIndex >= 0, hunkIndex < diff.hunks.count else { return }
        let hunk = diff.hunks[hunkIndex]
        guard lineIndex >= 0, lineIndex < hunk.lines.count, isChanged(hunk.lines[lineIndex]) else { return }
        var start = lineIndex
        while start > 0 && isChanged(hunk.lines[start - 1]) { start -= 1 }
        var end = lineIndex
        while end < hunk.lines.count - 1 && isChanged(hunk.lines[end + 1]) { end += 1 }
        let block = Set((start...end).map { LineSelection(hunkIndex: hunkIndex, lineIndex: $0) })
        if block.isSubset(of: selectedLines) {
            selectedLines.subtract(block)
        } else {
            selectedLines.formUnion(block)
        }
    }

    @ViewBuilder
    private var selectionBar: some View {
        if !selectedLines.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "text.insert")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.appAccent)
                Text("已选择 \(selectedLines.count) 行")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Button("清除") {
                    selectedLines.removeAll()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 10))
                .foregroundStyle(Color.appSecondary)
                Button {
                    Task {
                        let ok = await model.applySelectedLines(tab: tab, selected: selectedLines)
                        if ok { selectedLines.removeAll() }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tab.options.staged ? "minus.square" : "plus.square")
                        Text(tab.options.staged ? "取消暂存所选行" : "暂存所选行")
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.appAccent, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .fixedSize(horizontal: true, vertical: false)
            .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.appBorderStrong, lineWidth: 0.8))
            .shadow(color: Color.black.opacity(0.16), radius: 10, y: 3)
            .padding(.bottom, 16)
            .transition(.opacity)
        }
    }

    private func splitRows(_ hunk: DiffHunk) -> [SplitDiffRow] {
        var rows: [SplitDiffRow] = []
        var deletes: [DiffLine] = []
        var index = 0
        func flushDeletes() {
            for line in deletes {
                rows.append(SplitDiffRow(id: "l\(line.id)-\(index)", left: line, right: nil))
                index += 1
            }
            deletes.removeAll()
        }
        for line in hunk.lines {
            switch line.type {
            case .delete:
                deletes.append(line)
            case .add:
                if let first = deletes.first {
                    rows.append(SplitDiffRow(id: "both-\(first.id)-\(line.id)-\(index)", left: first, right: line))
                    deletes.removeFirst()
                } else {
                    rows.append(SplitDiffRow(id: "r\(line.id)-\(index)", left: nil, right: line))
                }
                index += 1
            case .context:
                flushDeletes()
                rows.append(SplitDiffRow(id: "c\(line.id)-\(index)", left: line, right: line))
                index += 1
            case .noNewline:
                break
            }
        }
        flushDeletes()
        return rows
    }
}

struct SplitDiffRow: Identifiable {
    var id: String
    var left: DiffLine?
    var right: DiffLine?
}

struct HunkHeaderRow: View {
    let hunk: DiffHunk
    let hovered: Bool
    let canStage: Bool
    let staged: Bool
    let onHover: (Bool) -> Void
    let onApply: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(shortHeader)
                .font(AppFont.monoSmall)
                .foregroundStyle(Color.diffHunkText)
            if let section = hunkSection {
                Text(section)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Color.appTertiary)
            }
            Spacer()
            if canStage && hovered {
                Button(action: onApply) {
                    HStack(spacing: 3) {
                        Image(systemName: staged ? "minus.square" : "plus.square")
                        Text(staged ? "取消暂存此块" : "暂存此块")
                    }
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Color.appAccent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.appAccent.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 8)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Color.diffHunkBackground)
        .overlay(alignment: .top) { Rectangle().fill(Color.appBorder.opacity(0.7)).frame(height: 0.6) }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.appBorder.opacity(0.5)).frame(height: 0.6) }
        .onHover(perform: onHover)
    }

    private var shortHeader: String {
        guard let range = hunk.header.range(of: " @@") else { return hunk.header }
        return String(hunk.header[...range.lowerBound]) + " @@"
    }

    private var hunkSection: String? {
        guard let range = hunk.header.range(of: " @@") else { return nil }
        let after = hunk.header[range.upperBound...].trimmingCharacters(in: .whitespaces)
        return after.isEmpty ? nil : after
    }
}

struct UnifiedCodeRow: View {
    let line: DiffLine
    let wrapLines: Bool
    var showSelectionGutter = false
    var selectable = false
    var selected = false
    var onToggle: () -> Void = {}
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            if showSelectionGutter {
                Group {
                    if selectable {
                        Button(action: onToggle) {
                            Image(systemName: selected ? "checkmark.square.fill" : "square")
                                .font(.system(size: 10))
                                .foregroundStyle(selected ? Color.appAccent : Color.appTertiary)
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help(selected ? "取消选择此更改块" : "选择此更改块")
                    } else {
                        Color.clear.frame(width: 18)
                    }
                }
                .opacity(selectable ? (selected || hovering ? 1 : 0.35) : 1)
            }
            Text(line.oldLine.map(String.init) ?? "")
                .frame(width: 40, alignment: .trailing)
                .padding(.trailing, 6)
                .foregroundStyle(Color.codeGutterText)
            Text(line.newLine.map(String.init) ?? "")
                .frame(width: 40, alignment: .trailing)
                .padding(.trailing, 6)
                .foregroundStyle(Color.codeGutterText)
            Text(sign)
                .frame(width: 16, alignment: .trailing)
                .padding(.trailing, 5)
                .foregroundStyle(signColor)
            Text(line.content.isEmpty ? " " : line.content)
                .font(AppFont.mono)
                .foregroundStyle(Color.appText)
                .textSelection(.enabled)
                .lineLimit(wrapLines ? nil : 1)
                .fixedSize(horizontal: !wrapLines, vertical: false)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 12)
        }
        .font(AppFont.monoSmall)
        .frame(minHeight: 20)
        .background(selected ? Color.appAccent.opacity(0.12) : background)
        .onHover { hovering = $0 }
    }

    private var sign: String {
        switch line.type {
        case .add: return "+"
        case .delete: return "−"
        default: return ""
        }
    }

    private var signColor: Color {
        switch line.type {
        case .add: return .appGreen
        case .delete: return .appRed
        default: return .clear
        }
    }

    private var background: Color {
        switch line.type {
        case .add: return .diffAddBackground
        case .delete: return .diffDeleteBackground
        default: return .clear
        }
    }
}

struct SplitCodeRow: View {
    let row: SplitDiffRow
    let wrapLines: Bool

    var body: some View {
        HStack(spacing: 0) {
            side(line: row.left, useOld: true, fallbackBackground: .diffDeleteBackground)
            Rectangle().fill(Color.appBorder.opacity(0.65)).frame(width: 0.7)
            side(line: row.right, useOld: false, fallbackBackground: .diffAddBackground)
        }
        .frame(minHeight: 20)
    }

    @ViewBuilder
    private func side(line: DiffLine?, useOld: Bool, fallbackBackground: Color) -> some View {
        HStack(spacing: 0) {
            Text(useOld ? (line?.oldLine.map(String.init) ?? "") : (line?.newLine.map(String.init) ?? ""))
                .frame(width: 40, alignment: .trailing)
                .padding(.trailing, 6)
                .foregroundStyle(Color.codeGutterText)
            Text(line.map { $0.type == .add ? "+" : ($0.type == .delete ? "−" : "") } ?? "")
                .frame(width: 15, alignment: .trailing)
                .padding(.trailing, 4)
                .foregroundStyle(line?.type == .add ? Color.appGreen : (line?.type == .delete ? Color.appRed : Color.clear))
            Text(line?.content ?? " ")
                .font(AppFont.mono)
                .foregroundStyle(Color.appText)
                .textSelection(.enabled)
                .lineLimit(wrapLines ? nil : 1)
                .fixedSize(horizontal: !wrapLines, vertical: false)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 10)
        }
        .font(AppFont.monoSmall)
        .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
        .background(line == nil ? Color.appSubtle.opacity(0.35) : (line?.type == .add ? Color.diffAddBackground : (line?.type == .delete ? Color.diffDeleteBackground : Color.clear)))
    }
}

struct BinaryDiffView: View {
    @EnvironmentObject private var model: AppModel
    let diff: FileDiff

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let mime = diff.imageMime, mime.hasPrefix("image/"), diff.oldImage != nil || diff.newImage != nil {
                    HStack(alignment: .top, spacing: 14) {
                        imagePane(title: "更改前", data: diff.oldImage, label: diff.oldLabel)
                        Rectangle().fill(Color.appBorder).frame(width: 0.7)
                        imagePane(title: "更改后", data: diff.newImage, label: diff.newLabel)
                    }
                    .padding(16)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.badge.gearshape")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(Color.appTertiary)
                        Text("二进制文件")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.appSecondary)
                        Text("此文件无法以文本方式比较。")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.appTertiary)
                    }
                    .padding(.top, 80)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func imagePane(title: String, data: Data?, label: String) -> some View {
        VStack(spacing: 7) {
            HStack {
                Text(title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.appSecondary)
                Spacer()
                Text(label).font(AppFont.monoSmall).foregroundStyle(Color.appTertiary)
            }
            ZStack {
                CheckerboardBackground()
                if let data, let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: 360)
                } else {
                    VStack(spacing: 5) {
                        Image(systemName: "photo")
                            .font(.system(size: 22, weight: .light))
                        Text("无此版本").font(.system(size: 10))
                    }
                    .foregroundStyle(Color.appTertiary)
                    .frame(height: 160)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 190)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.8))
        }
        .frame(maxWidth: .infinity)
    }
}

struct CheckerboardBackground: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 8
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = 0
                var column = 0
                while x < size.width {
                    let color = (row + column) % 2 == 0 ? Color(light: 0xFFFFFF, dark: 0x2C2C30) : Color(light: 0xF2F2F4, dark: 0x242428)
                    context.fill(Path(CGRect(x: x, y: y, width: cell, height: cell)), with: .color(color))
                    x += cell
                    column += 1
                }
                y += cell
                row += 1
            }
        }
        .background(Color.appSubtle)
    }
}