import SwiftUI
import AppKit
import GitTreeCore

struct BlameView: View {
    @EnvironmentObject private var model: AppModel
    let tab: BlameTab

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            if tab.loading {
                VStack(spacing: 9) {
                    ProgressView().controlSize(.small)
                    Text("正在计算 Blame…").font(.system(size: 11)).foregroundStyle(Color.appTertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = tab.error {
                VStack(spacing: 9) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(Color.appOrange)
                    Text("无法计算 Blame").font(.system(size: 12, weight: .medium))
                    Text(error).font(.system(size: 10.5)).foregroundStyle(Color.appTertiary).multilineTextAlignment(.center)
                    Button("重试") { Task { await model.loadBlame(id: tab.id) } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .padding(30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if tab.lines.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(Color.appTertiary)
                    Text("空文件").font(.system(size: 11.5)).foregroundStyle(Color.appSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                table
            }
        }
        .background(Color.appPanel)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "person.text.rectangle")
                .font(.system(size: 12))
                .foregroundStyle(Color.appAccent)
            Text(tab.path)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.appText)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(tab.revision == "HEAD" ? "HEAD" : String(tab.revision.prefix(8)))
                .font(AppFont.monoSmall)
                .foregroundStyle(Color.appSecondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Color.appSubtle, in: Capsule())
            if !tab.loading {
                Text("\(tab.lines.count) 行")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
                Text("· \(uniqueCommits.count) 个提交")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
            }
            Spacer()
            if tab.revision == "HEAD" {
                Text("未提交修改不会显示")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
            }
            Button("查看文件历史") {
                Task { await model.showFileHistory(path: tab.path) }
            }
            .buttonStyle(.borderless)
            .font(.system(size: 10.5))
            .foregroundStyle(Color.appSecondary)
            Button {
                Task { await model.loadBlame(id: tab.id) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appSecondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("刷新 Blame")
            .accessibilityLabel("刷新 Blame")
            Button {
                model.closeBlame(tab.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.appTertiary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("关闭 Blame")
            .accessibilityLabel("关闭 Blame")
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
    }

    private var table: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("提交").frame(width: 76, alignment: .leading)
                Text("作者").frame(width: 148, alignment: .leading)
                Text("行").frame(width: 40, alignment: .trailing)
                Text("代码").frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 14)
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Color.appTertiary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Color.appToolbar)
            Rectangle().fill(Color.appBorder.opacity(0.8)).frame(height: 0.7)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        BlameRow(
                            line: row.line,
                            isFirst: row.isFirst,
                            groupIndex: row.groupIndex,
                            path: tab.path,
                            selected: model.selectedCommitHash == row.line.commit
                        ) {
                            Task { await model.selectCommit(row.line.commit) }
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
    }

    private var rows: [BlameDisplayRow] {
        var result: [BlameDisplayRow] = []
        var previous = ""
        var group = 0
        for line in tab.lines {
            let isFirst = line.commit != previous
            if isFirst { group += 1 }
            previous = line.commit
            result.append(BlameDisplayRow(line: line, isFirst: isFirst, groupIndex: group))
        }
        return result
    }

    private var uniqueCommits: Set<String> {
        Set(tab.lines.map { $0.commit })
    }
}

struct BlameDisplayRow: Identifiable {
    var id: Int { line.finalLine }
    var line: BlameLine
    var isFirst: Bool
    var groupIndex: Int
}

struct BlameRow: View {
    @EnvironmentObject private var model: AppModel
    var line: BlameLine
    var isFirst: Bool
    var groupIndex: Int
    var path: String
    var selected: Bool
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                if isFirst {
                    Text(String(line.commit.prefix(8)))
                        .font(AppFont.monoSmall)
                        .foregroundStyle(selected ? Color.appAccent : Color.appBlue)
                        .lineLimit(1)
                }
            }
            .frame(width: 76, alignment: .leading)

            HStack(spacing: 5) {
                if isFirst {
                    Text(line.author)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.appSecondary)
                        .lineLimit(1)
                    Text(Format.relative(line.authorTime))
                        .font(.system(size: 9))
                        .foregroundStyle(Color.appTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(width: 148, alignment: .leading)

            Text(String(line.finalLine))
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(Color.appTertiary)
                .frame(width: 40, alignment: .trailing)
                .padding(.trailing, 6)

            Text(line.content.replacingOccurrences(of: "\t", with: "    "))
                .font(AppFont.mono)
                .foregroundStyle(Color.appText)
                .textSelection(.enabled)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 14)
        }
        .padding(.horizontal, 10)
        .frame(height: 21)
        .background(rowBackground)
        .overlay(alignment: .leading) {
            if isFirst {
                Rectangle()
                    .fill(selected ? Color.appAccent : Color.appBorder)
                    .frame(width: 1.5)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("查看提交详情") { action() }
            Button("查看文件历史") { Task { await model.showFileHistory(path: path) } }
            Divider()
            Button("复制提交哈希") { model.copyToPasteboard(line.commit) }
            Button("复制此行代码") { model.copyToPasteboard(line.content) }
            Button("复制作者邮箱") { model.copyToPasteboard(line.authorEmail) }
        }
        .help("\(line.author) · \(Format.fullDate(line.authorTime)) · \(line.summary)")
    }

    private var rowBackground: Color {
        if selected { return Color.appSelection.opacity(0.55) }
        if hovering { return Color.appHover.opacity(0.5) }
        return groupIndex % 2 == 0 ? Color.clear : Color.appSubtle.opacity(0.22)
    }
}