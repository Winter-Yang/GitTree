import SwiftUI
import AppKit
import GitTreeCore

struct ConflictVersionsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let path: String

    @State private var versions: ConflictVersions?
    @State private var working: Data?
    @State private var stage: Stage = .working
    @State private var loading = true

    enum Stage: String, CaseIterable, Identifiable {
        case working
        case base
        case ours
        case theirs

        var id: String { rawValue }
        var title: String {
            switch self {
            case .working: return "工作区"
            case .base: return "Base"
            case .ours: return "我的"
            case .theirs: return "对方"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.appOrange)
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
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.appSecondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭冲突版本")
            }
            .padding(.horizontal, 14)
            .frame(height: 54)
            .background(Color.appTitlebar)

            Rectangle().fill(Color.appBorder).frame(height: 0.7)

            HStack(spacing: 10) {
                Picker("", selection: $stage) {
                    ForEach(Stage.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 360)
                Spacer()
                if !loading {
                    Text("\(lineCount) 行")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                    if let data = currentData {
                        Text("\(data.count) 字节")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.appTertiary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 42)

            Rectangle().fill(Color.appBorder).frame(height: 0.7)

            if loading {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView([.vertical, .horizontal]) {
                    Text(displayText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color.appText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .background(Color.appPanel)
            }

            Rectangle().fill(Color.appBorder).frame(height: 0.7)

            HStack(spacing: 8) {
                Button("打开工作区文件") {
                    guard let worktree = model.worktree else { return }
                    NSWorkspace.shared.open(URL(fileURLWithPath: worktree).appendingPathComponent(path))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Spacer()
                Button("使用我的") { resolve(.ours) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("使用对方") { resolve(.theirs) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("标记已解决") { resolve(.mark) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button("关闭") { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(Color.appTitlebar)
        }
        .frame(width: 900, height: 650)
        .background(Color.appWindow)
        .task {
            if let loaded = await model.loadConflictVersions(path: path) {
                versions = loaded.versions
                working = loaded.working
            }
            loading = false
        }
    }

    private var currentData: Data? {
        switch stage {
        case .working: return working
        case .base: return versions?.base
        case .ours: return versions?.ours
        case .theirs: return versions?.theirs
        }
    }

    private var displayText: String {
        guard let data = currentData else { return "（此阶段没有内容，例如文件新增或删除）" }
        guard !data.isEmpty else { return "（空文件）" }
        guard let text = String(data: data, encoding: .utf8) else {
            return "（二进制内容，\(data.count) 字节）"
        }
        let limit = 500_000
        if text.count > limit {
            return String(text.prefix(limit)) + "\n\n…（内容过长，已截断）"
        }
        return text
    }

    private var lineCount: Int {
        max(1, displayText.split(separator: "\n", omittingEmptySubsequences: false).count)
    }

    private func resolve(_ resolution: ConflictResolution) {
        Task {
            await model.resolveConflict(paths: [path], resolution: resolution)
            dismiss()
        }
    }
}
