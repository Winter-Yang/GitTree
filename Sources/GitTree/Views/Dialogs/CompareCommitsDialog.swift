import SwiftUI
import GitTreeCore

struct CompareCommitsDialog: View {
    @EnvironmentObject private var model: AppModel
    let base: String
    let target: String
    @State private var files: [ChangedFile] = []
    @State private var selectedPath: String?
    @State private var diff: FileDiff?
    @State private var loadingFiles = true
    @State private var loadingDiff = false
    @State private var error: String?

    private var baseCommit: CommitSummary? { model.log.first { $0.hash == base } }
    private var targetCommit: CommitSummary? { model.log.first { $0.hash == target } }

    var body: some View {
        DialogWindow(title: "比较提交", subtitle: "查看两个提交之间的文件与差异", width: 920, height: 610) {
            VStack(spacing: 0) {
                header
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
                HStack {
                    Text("变更文件")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.appSecondary)
                    if loadingFiles { ProgressView().controlSize(.mini) }
                    Spacer()
                    if !files.isEmpty {
                        Text("+\(files.reduce(0) { $0 + $1.additions })")
                            .foregroundStyle(Color.appGreen)
                        Text("-\(files.reduce(0) { $0 + $1.deletions })")
                            .foregroundStyle(Color.appRed)
                    }
                    Text("\(files.count)").font(.system(size: 9.5)).foregroundStyle(Color.appTertiary)
                }
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .padding(.horizontal, 14)
                .frame(height: 30)
                fileList
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
                diffPreview
            }
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
        .onAppear(perform: loadFiles)
    }

    private var header: some View {
        HStack(spacing: 10) {
            commitChip(hash: base, label: "起点", commit: baseCommit)
            Image(systemName: "arrow.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.appTertiary)
            commitChip(hash: target, label: "终点", commit: targetCommit)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func commitChip(hash: String, label: String, commit: CommitSummary?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(label)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.appTertiary)
                Text(String(hash.prefix(8)))
                    .font(AppFont.monoSmall)
                    .foregroundStyle(Color.appAccent)
            }
            Text(commit?.subject ?? "未知提交")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.appText)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.7))
    }

    @ViewBuilder
    private var fileList: some View {
        if loadingFiles {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity)
                .frame(height: 130)
        } else if files.isEmpty {
            Text("两个提交之间没有文件变化")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appTertiary)
                .frame(maxWidth: .infinity)
                .frame(height: 100)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(files) { file in
                        Button {
                            selectFile(file.path)
                        } label: {
                            HStack(spacing: 7) {
                                Text(file.status)
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 14, height: 14)
                                    .background(Format.statusColor(file.status), in: RoundedRectangle(cornerRadius: 3))
                                Text(file.path)
                                    .font(AppFont.monoSmall)
                                    .foregroundStyle(Color.appText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                if file.additions > 0 { Text("+\(file.additions)").foregroundStyle(Color.appGreen) }
                                if file.deletions > 0 { Text("-\(file.deletions)").foregroundStyle(Color.appRed) }
                            }
                            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                            .padding(.horizontal, 14)
                            .frame(height: 26)
                            .background(selectedPath == file.path ? Color.appSelection.opacity(0.65) : Color.clear)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 150)
        }
    }

    @ViewBuilder
    private var diffPreview: some View {
        if loadingDiff {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let diff {
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    Text(diff.status)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.white)
                        .frame(width: 14, height: 14)
                        .background(Format.statusColor(diff.status), in: RoundedRectangle(cornerRadius: 3))
                    Text(diff.path)
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                    Text("+\(diff.additions)").foregroundStyle(Color.appGreen)
                    Text("-\(diff.deletions)").foregroundStyle(Color.appRed)
                }
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Color.appToolbar)

                if diff.binary {
                    Text("二进制文件")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if diff.hunks.isEmpty {
                    Text(diff.message ?? "没有可显示的文本差异")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(diff.hunks) { hunk in
                                Text(hunk.header)
                                    .font(AppFont.monoSmall)
                                    .foregroundStyle(Color.diffHunkText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 10)
                                    .frame(height: 22)
                                    .background(Color.diffHunkBackground)
                                ForEach(hunk.lines) { line in
                                    UnifiedCodeRow(line: line, wrapLines: false)
                                }
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
            }
        } else if let error {
            Text(error)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appOrange)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text(selectedPath == nil ? "选择文件查看提交之间的差异" : "无法读取差异")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func loadFiles() {
        loadingFiles = true
        Task {
            let result = await model.loadCompareFiles(base: base, target: target)
            loadingFiles = false
            if let result {
                files = result
                if let first = result.first { selectFile(first.path) }
            } else {
                error = "无法读取提交比较"
            }
        }
    }

    private func selectFile(_ path: String) {
        selectedPath = path
        diff = nil
        error = nil
        loadingDiff = true
        Task {
            let result = await model.loadCompareDiff(base: base, target: target, path: path)
            guard selectedPath == path else { return }
            loadingDiff = false
            if let result { diff = result } else { error = "无法读取此文件的差异" }
        }
    }
}
