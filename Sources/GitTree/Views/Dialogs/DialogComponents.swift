import SwiftUI
import GitTreeCore

struct DialogWindow<Content: View, Footer: View>: View {
    @EnvironmentObject private var model: AppModel
    var title: String
    var subtitle: String? = nil
    var width: CGFloat = 560
    var height: CGFloat = 430
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(Color(hex: 0xFF5F57)).frame(width: 11, height: 11)
                Circle().fill(Color(hex: 0xFEBC2E)).frame(width: 11, height: 11)
                Circle().fill(Color(hex: 0x28C840)).frame(width: 11, height: 11)
                Spacer()
                VStack(spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.appText)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.appTertiary)
                    }
                }
                Spacer()
                Button {
                    model.closeDialog()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.appSecondary)
                        .frame(width: 20, height: 20)
                        .background(Color.appHover, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("关闭")
            }
            .padding(.horizontal, 14)
            .frame(height: subtitle == nil ? 44 : 50)
            .background(Color.appTitlebar)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
            }

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            HStack(spacing: 8) {
                Spacer()
                footer()
            }
            .padding(.horizontal, 16)
            .frame(height: 54)
            .background(Color.appSubtle)
        }
        .frame(width: width, height: height)
        .background(Color.appPanel)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.appBorderStrong, lineWidth: 0.8))
    }
}

struct DialogPrimaryButton: View {
    var title: String
    var disabled = false
    var destructive = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(disabled ? Color.appTertiary : Color.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(
                    (disabled ? Color.appBorder.opacity(0.6) : (destructive ? Color.appRed : Color.appAccent)),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .keyboardShortcut(.defaultAction)
    }
}

struct DialogSecondaryButton: View {
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(Color.appText)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
    }
}

struct FormLabel: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.appSecondary)
            .frame(width: 84, alignment: .leading)
    }
}

struct FormTextField: View {
    var label: String
    @Binding var text: String
    var placeholder: String = ""
    var mono = false
    var body: some View {
        HStack(spacing: 10) {
            FormLabel(text: label)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(mono ? AppFont.mono : .system(size: 12))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
        }
    }
}

struct FormSecureField: View {
    var label: String
    @Binding var text: String
    var placeholder: String = ""
    var body: some View {
        HStack(spacing: 10) {
            FormLabel(text: label)
            SecureField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
        }
    }
}

struct DialogSectionTitle: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Color.appSecondary)
            .padding(.top, 4)
    }
}

struct DialogHint: View {
    var text: String
    var icon: String = "info.circle"
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(Color.appTertiary)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(Color.appTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct DialogErrorBanner: View {
    var message: String
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appRed)
            Text(message)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appRed)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(8)
        .background(Color.appRed.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appRed.opacity(0.25), lineWidth: 0.8))
    }
}

struct DialogCheckbox: View {
    var title: String
    @Binding var isOn: Bool
    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 12))
                    .foregroundStyle(isOn ? Color.appAccent : Color.appTertiary)
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.appText)
            }
        }
        .buttonStyle(.plain)
    }
}

struct DirectoryChooserRow: View {
    var label: String
    @Binding var path: String
    var placeholder: String = "选择目录…"
    var chooseTitle: String = "选择目录"
    var body: some View {
        HStack(spacing: 10) {
            FormLabel(text: label)
            HStack(spacing: 4) {
                TextField(placeholder, text: $path)
                    .textFieldStyle(.plain)
                    .font(AppFont.monoSmall)
                Button("选择…") {
                    let panel = NSOpenPanel()
                    panel.title = chooseTitle
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.canCreateDirectories = true
                    if !path.isEmpty { panel.directoryURL = URL(fileURLWithPath: path) }
                    if panel.runModal() == .OK, let url = panel.url {
                        path = url.path
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
        }
    }
}

struct BranchRowView: View {
    var branch: BranchInfo
    var currentWorktree: String?
    var onCheckout: () -> Void
    var onDelete: () -> Void
    var onCreateTag: () -> Void
    var onRebase: (() -> Void)? = nil
    var onRename: (() -> Void)? = nil
    var onSetUpstream: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: branch.isRemote ? "cloud" : "arrow.triangle.branch")
                .font(.system(size: 11))
                .foregroundStyle(branch.isCurrent ? Color.appAccent : Color.appSecondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(branch.name)
                        .font(.system(size: 11.5, weight: branch.isCurrent ? .semibold : .regular))
                        .foregroundStyle(Color.appText)
                    if branch.isCurrent {
                        Text("当前")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color.appAccent)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.appAccent.opacity(0.1), in: Capsule())
                    }
                    if let worktree = branch.worktreePath, worktree != currentWorktree {
                        Text("工作树中")
                            .font(.system(size: 8.5))
                            .foregroundStyle(Color.appOrange)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.appOrange.opacity(0.1), in: Capsule())
                    }
                }
                Text(branch.subject)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
                    .lineLimit(1)
            }
            Spacer()
            if branch.ahead > 0 || branch.behind > 0 {
                HStack(spacing: 3) {
                    if branch.ahead > 0 { Text("↑\(branch.ahead)") }
                    if branch.behind > 0 { Text("↓\(branch.behind)") }
                }
                .font(.system(size: 9))
                .foregroundStyle(Color.appTertiary)
            }
            Text(Format.relative(branch.date))
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
                .frame(width: 62, alignment: .trailing)
            Menu {
                Button("检出") { onCheckout() }
                Button("创建标签…") { onCreateTag() }
                if !branch.isRemote {
                    if let onRename { Button("重命名…") { onRename() } }
                    if let onSetUpstream { Button("设置上游…") { onSetUpstream() } }
                }
                if let onRebase, !branch.isCurrent {
                    Divider()
                    Button("将当前分支变基到此分支…") { onRebase() }
                }
                Divider()
                Button("删除", role: .destructive) { onDelete() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
                    .frame(width: 20, height: 20)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("分支操作")
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(Color.clear)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onCheckout)
    }
}