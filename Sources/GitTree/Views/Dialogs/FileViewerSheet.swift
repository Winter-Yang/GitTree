import SwiftUI
import AppKit

struct FileViewerSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let path: String
    let line: Int

    @State private var content: String?
    @State private var error: String?
    @State private var loading = true

    private let maxLines = 20_000

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "doc.text")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.appAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Format.fileName(path))
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(path)
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Text("L\(line)")
                    .font(AppFont.monoSmall)
                    .foregroundStyle(Color.appTertiary)
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.appSecondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("关闭文件查看器")
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(Color.appTitlebar)
            Rectangle().fill(Color.appBorder).frame(height: 0.7)

            if loading {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                VStack(spacing: 8) {
                    Image(systemName: "doc.questionmark")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(Color.appTertiary)
                    Text(error)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appSecondary)
                    Button("在默认应用中打开") {
                        guard let worktree = model.worktree else { return }
                        NSWorkspace.shared.open(URL(fileURLWithPath: worktree).appendingPathComponent(path))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView([.vertical, .horizontal]) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { index, text in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(index + 1)")
                                        .font(.system(size: 9.5, design: .monospaced).monospacedDigit())
                                        .foregroundStyle(Color.appTertiary)
                                        .frame(width: 42, alignment: .trailing)
                                    Text(text.isEmpty ? " " : text)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(Color.appText)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .textSelection(.enabled)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8)
                                .frame(height: 19)
                                .background(index + 1 == line ? Color.appAccent.opacity(0.14) : Color.clear)
                                .id(index + 1)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .onChange(of: loading) { _, done in
                        guard !done else { return }
                        DispatchQueue.main.async {
                            proxy.scrollTo(min(max(line, 1), lines.count), anchor: .center)
                        }
                    }
                }
                .background(Color.appPanel)
            }

            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            HStack(spacing: 8) {
                Button("在编辑器中打开") {
                    guard let worktree = model.worktree else { return }
                    NSWorkspace.shared.open(URL(fileURLWithPath: worktree).appendingPathComponent(path))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button("在 Finder 中显示") {
                    guard let worktree = model.worktree else { return }
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: worktree).appendingPathComponent(path)])
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Spacer()
                if lines.count >= maxLines {
                    Text("文件较长，已显示前 \(maxLines) 行")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appOrange)
                }
                Button("关闭") { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(Color.appTitlebar)
        }
        .frame(width: 920, height: 660)
        .background(Color.appWindow)
        .task {
            let result = await model.loadFileContent(path: path)
            content = result.content
            error = result.error
            loading = false
        }
    }

    private var lines: [String] {
        guard let content else { return [] }
        let all = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        return Array(all.prefix(maxLines))
    }
}