import SwiftUI
import GitTreeCore

struct ShelfDetailDialog: View {
    @EnvironmentObject private var model: AppModel
    let shelf: ShelfRecord
    @State private var files: [ChangedFile] = []
    @State private var selectedPath: String?
    @State private var diff: FileDiff?
    @State private var loadingFiles = true
    @State private var loadingDiff = false
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "Shelf 详情", subtitle: "预览搁置中的文件与差异", width: 900, height: 600) {
            VStack(spacing: 0) {
                header
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
                HStack {
                    Text("文件")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.appSecondary)
                    if loadingFiles { ProgressView().controlSize(.mini) }
                    Spacer()
                    Text("\(files.count)").font(.system(size: 9.5)).foregroundStyle(Color.appTertiary)
                }
                .padding(.horizontal, 14)
                .frame(height: 30)
                fileList
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
                diffPreview
            }
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
            DialogPrimaryButton(title: "应用搁置", disabled: false) {
                Task {
                    await model.applyShelf(shelf, pop: false)
                    model.closeDialog()
                }
            }
        }
        .onAppear(perform: load)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "tray.full")
                .font(.system(size: 16))
                .foregroundStyle(Color.appPurple)
                .frame(width: 26, height: 26)
                .background(Color.appPurple.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(shelf.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.appText)
                if !shelf.message.isEmpty {
                    Text(shelf.message)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appSecondary)
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    if let branch = shelf.branch {
                        Label(branch, systemImage: "arrow.triangle.branch")
                            .font(AppFont.monoSmall)
                            .foregroundStyle(Color.appTertiary)
                    }
                    Text("·").foregroundStyle(Color.appTertiary)
                    Text(Format.dateRelative(shelf.createdAt))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                    Text("·").foregroundStyle(Color.appTertiary)
                    Text("\(shelf.fileCount) 个文件")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                }
            }
            Spacer()
            Button("弹出") {
                Task {
                    await model.applyShelf(shelf, pop: true)
                    model.closeDialog()
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button("删除") {
                Task {
                    await model.deleteShelf(shelf)
                    if !model.shelves.contains(where: { $0.id == shelf.id }) {
                        model.closeDialog()
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .foregroundStyle(Color.appRed)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    @ViewBuilder
    private var fileList: some View {
        if loadingFiles {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity)
                .frame(height: 130)
        } else if files.isEmpty {
            Text("搁置中没有文件")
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
            Text(selectedPath == nil ? "选择文件查看 Shelf 中的差异" : "无法读取差异")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func load() {
        loadingFiles = true
        Task {
            let result = await model.loadShelfFiles(shelf)
            loadingFiles = false
            if let result {
                files = result
                if let first = result.first { selectFile(first.path) }
            } else {
                error = "无法读取搁置中的文件"
            }
        }
    }

    private func selectFile(_ path: String) {
        selectedPath = path
        diff = nil
        error = nil
        loadingDiff = true
        Task {
            let result = await model.loadShelfDiff(shelf, path: path)
            guard selectedPath == path else { return }
            loadingDiff = false
            if let result { diff = result } else { error = "无法读取此文件的差异" }
        }
    }
}
