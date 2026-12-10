import SwiftUI
import AppKit
import GitTreeCore

struct ConflictHunkResolverSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let path: String

    @State private var document: ConflictFileDocument?
    @State private var choices: [Int: ConflictChoice] = [:]
    @State private var loading = true
    @State private var applying = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.appOrange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("逐块解决冲突")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(path)
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if let document, !document.hunks.isEmpty {
                    Text("\(choices.count)/\(document.hunks.count) 已选择")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.appSecondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("关闭逐块解决")
            }
            .padding(.horizontal, 14)
            .frame(height: 54)
            .background(Color.appTitlebar)
            Rectangle().fill(Color.appBorder).frame(height: 0.7)

            if loading {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error, document == nil {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(Color.appOrange)
                    Text(error)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let document, document.hunks.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(Color.appGreen)
                    Text("没有可逐块解决的冲突标记")
                        .font(.system(size: 12))
                    Text("文件可能已被外部工具修改，或冲突不是文本标记形式。")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                    Button("关闭") { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let document {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(document.hunks) { hunk in
                            hunkView(hunk)
                        }
                        if let error {
                            DialogErrorBanner(message: error)
                        }
                    }
                    .padding(16)
                }
            }

            if document != nil {
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
                HStack(spacing: 8) {
                    Text("选择每一块的解决方式，应用后会写入文件并暂存。")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                    Spacer()
                    Button("取消") { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(applying ? "应用中…" : "应用并标记已解决") { apply() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(applying || choices.count != document?.hunks.count || (document?.hunks.isEmpty ?? true))
                }
                .padding(.horizontal, 14)
                .frame(height: 52)
                .background(Color.appTitlebar)
            }
        }
        .frame(width: 980, height: 720)
        .background(Color.appWindow)
        .task {
            let result = await model.loadConflictDocument(path: path)
            document = result.document
            error = result.error
            loading = false
        }
    }

    private func hunkView(_ hunk: ConflictHunk) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Text("冲突 \(hunk.id + 1)")
                    .font(.system(size: 11, weight: .semibold))
                Text("从第 \(hunk.markerLine) 行")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
                if hunk.hasBase {
                    Text("diff3")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Color.appSecondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.appSubtle, in: Capsule())
                }
                Spacer()
            }
            HStack(alignment: .top, spacing: 10) {
                hunkSide(title: "我的", lines: hunk.ours, tint: Color.appGreen)
                hunkSide(title: "对方", lines: hunk.theirs, tint: Color.appBlue)
            }
            if hunk.hasBase {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Base")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.appTertiary)
                    Text(hunk.base.isEmpty ? "（空）" : hunk.base.joined(separator: "\n"))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color.appSecondary)
                        .textSelection(.enabled)
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.appSubtle.opacity(0.35), in: RoundedRectangle(cornerRadius: 5))
                }
            }
            HStack(spacing: 6) {
                ForEach(ConflictChoice.allCases, id: \.self) { choice in
                    if choice != .base || hunk.hasBase {
                        choiceButton(choice, hunk: hunk)
                    }
                }
                Spacer()
            }
        }
        .padding(12)
        .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.appBorder, lineWidth: 0.7))
    }

    private func hunkSide(title: String, lines: [String], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Circle().fill(tint).frame(width: 5, height: 5)
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.appSecondary)
            }
            Text(lines.isEmpty ? "（空）" : lines.joined(separator: "\n"))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Color.appText)
                .textSelection(.enabled)
                .padding(7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.appSubtle.opacity(0.3), in: RoundedRectangle(cornerRadius: 5))
        }
    }

    private func choiceButton(_ choice: ConflictChoice, hunk: ConflictHunk) -> some View {
        let selected = choices[hunk.id] == choice
        return Button {
            choices[hunk.id] = choice
        } label: {
            Text(title(for: choice))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(selected ? Color.white : Color.appSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(selected ? Color.appAccent : Color.appSubtle, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? Color.clear : Color.appBorder, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }

    private func title(for choice: ConflictChoice) -> String {
        switch choice {
        case .ours: return "使用我的"
        case .theirs: return "使用对方"
        case .both: return "两者"
        case .base: return "使用 Base"
        }
    }

    private func apply() {
        guard document != nil else { return }
        applying = true
        error = nil
        Task {
            let ok = await model.resolveConflictHunks(path: path, choices: choices)
            applying = false
            if ok {
                dismiss()
            } else {
                error = model.lastError
            }
        }
    }
}