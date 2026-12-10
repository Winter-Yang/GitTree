import SwiftUI
import AppKit
import GitTreeCore

struct NoteEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let commitHash: String
    let hasExistingNote: Bool
    @State private var text: String
    @State private var saving = false
    @State private var error: String?

    init(commitHash: String, initial: String?) {
        self.commitHash = commitHash
        self.hasExistingNote = initial != nil
        _text = State(initialValue: initial ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "note.text")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.appAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hasExistingNote ? "编辑提交备注" : "添加提交备注")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(String(commitHash.prefix(8)))
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appTertiary)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.appSecondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("关闭备注编辑器")
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(Color.appTitlebar)
            Rectangle().fill(Color.appBorder).frame(height: 0.7)

            TextEditor(text: $text)
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(Color.appPanel)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.8).padding(10))
                .padding(4)

            if let error {
                DialogErrorBanner(message: error).padding(.horizontal, 14)
            }
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            HStack(spacing: 8) {
                if hasExistingNote {
                    Button("删除备注", role: .destructive) { deleteNote() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(saving)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(saving ? "保存中…" : "保存") { save() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(saving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(Color.appTitlebar)
        }
        .frame(width: 580, height: 430)
        .background(Color.appWindow)
    }

    private func save() {
        saving = true
        error = nil
        Task {
            let ok = await model.saveCommitNote(commit: commitHash, note: text)
            saving = false
            if ok {
                dismiss()
            } else {
                error = model.lastError
            }
        }
    }

    private func deleteNote() {
        if model.settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "删除该提交的备注？"
            alert.informativeText = "只删除 Git notes 中的这条备注，不修改提交内容。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "删除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        saving = true
        error = nil
        Task {
            let ok = await model.removeCommitNote(commit: commitHash)
            saving = false
            if ok {
                dismiss()
            } else {
                error = model.lastError
            }
        }
    }
}