import SwiftUI
import AppKit
import UniformTypeIdentifiers
import GitTreeCore

struct RebasePlanEntry: Identifiable {
    var id: String { commit.hash }
    var commit: CommitSummary
    var action: RebaseAction
    var message: String
}

struct InteractiveRebaseDialog: View {
    @EnvironmentObject private var model: AppModel
    let commitHash: String
    @State private var preparation: RebasePreparation?
    @State private var entries: [RebasePlanEntry] = []
    @State private var autostash = false
    @State private var loading = true
    @State private var running = false
    @State private var error: String?
    @State private var draggingID: String?
    @State private var dropTargetIndex: Int?

    var body: some View {
        DialogWindow(
            title: "交互式变基",
            subtitle: "重排、合并或删除当前分支上的提交",
            width: 780,
            height: 640
        ) {
            VStack(spacing: 0) {
                if loading {
                    VStack(spacing: 9) {
                        ProgressView().controlSize(.small)
                        Text("正在读取可编辑提交…").font(.system(size: 11)).foregroundStyle(Color.appTertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error, preparation == nil {
                    VStack(spacing: 9) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(Color.appOrange)
                        Text("无法开始交互式变基").font(.system(size: 12, weight: .medium))
                        Text(error).font(.system(size: 10.5)).foregroundStyle(Color.appTertiary).multilineTextAlignment(.center)
                    }
                    .padding(30)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let preparation {
                    header(preparation)
                    Rectangle().fill(Color.appBorder).frame(height: 0.7)
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                row(index: index, entry: entry)
                                Rectangle().fill(Color.appBorder.opacity(0.45)).frame(height: 0.5).padding(.leading, 30)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    if let error { DialogErrorBanner(message: error).padding(12) }
                    else if let lastError = model.lastError { DialogErrorBanner(message: lastError).padding(12) }
                }
            }
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: running ? "变基中…" : "开始变基", disabled: running || !isValid) {
                start()
            }
        }
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .gitTreeRebaseRewordDemo)) { _ in
            guard entries.count > 1 else { return }
            entries[1].action = .reword
            entries[1].message = entries[1].commit.subject + "（修改说明演示）"
        }
        .onReceive(NotificationCenter.default.publisher(for: .gitTreeRebaseApplyDemo)) { _ in
            guard entries.contains(where: { $0.action == .reword }) else { return }
            start()
        }
    }

    private func header(_ preparation: RebasePreparation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appAccent)
                Text("基于 \(preparation.baseLabel)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appSecondary)
                    .lineLimit(1)
                Spacer()
                Text("\(entries.count) 个提交")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
                Text("旧 → 新")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
            }
            Text("拖动左侧手柄可重排提交。“删除”会丢弃对应提交；“修改说明”会重写该提交的说明；“合并”保留合并后的说明，“修正合并”只保留前一个提交的说明。变基会重写历史，请确认这些提交尚未被他人依赖。")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if entries.contains(where: { $0.commit.isMerge }) {
                Text("范围包含合并提交，Git 交互式变基会展开合并历史。")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appOrange)
            }
            if model.allFilesCount > 0 && !autostash {
                Text("工作区有未提交更改。请勾选自动贮藏，或先提交/贮藏这些更改。")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appOrange)
            }
            HStack(spacing: 12) {
                DialogCheckbox(title: "自动贮藏工作区更改", isOn: $autostash)
                if !isValid && !entries.isEmpty {
                    Text(validationMessage)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appOrange)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.appSubtle.opacity(0.45))
    }

    private func row(index: Int, entry: RebasePlanEntry) -> some View {
        VStack(spacing: 0) {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.appTertiary)
                .frame(width: 14, height: 22)
                .contentShape(Rectangle())
                .onDrag {
                    draggingID = entry.id
                    return NSItemProvider(object: entry.id as NSString)
                }
                .help("拖动重排")
                .accessibilityLabel("拖动重排第 \(index + 1) 个提交")
            Text(String(index + 1))
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.appTertiary)
                .frame(width: 20, alignment: .trailing)
            Menu {
                ForEach(RebaseAction.allCases, id: \.self) { action in
                    Button(action.title) {
                        entries[index].action = action
                    }
                    .disabled(index == 0 && (action == .squash || action == .fixup))
                }
            } label: {
                HStack(spacing: 3) {
                    Text(entry.action.title)
                        .font(.system(size: 9.5, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                }
                .foregroundStyle(entry.action == .drop ? Color.appRed : Color.appSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .frame(width: 102, alignment: .leading)
                .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.appBorder, lineWidth: 0.7))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            Text(entry.commit.subject.isEmpty ? "（无提交说明）" : entry.commit.subject)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(entry.action == .drop ? Color.appTertiary : Color.appText)
                .strikethrough(entry.action == .drop)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(entry.commit.shortHash)
                .font(AppFont.monoSmall)
                .foregroundStyle(Color.appTertiary)
            Text(entry.commit.author.name)
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
                .lineLimit(1)
                .frame(width: 72, alignment: .trailing)
            HStack(spacing: 2) {
                Button {
                    guard index > 0 else { return }
                    entries.swapAt(index, index - 1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 8, weight: .bold))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .opacity(index == 0 ? 0.28 : 1)
                .help("上移")
                .accessibilityLabel("上移第 \(index + 1) 个提交")
                Button {
                    guard index < entries.count - 1 else { return }
                    entries.swapAt(index, index + 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .disabled(index == entries.count - 1)
                .opacity(index == entries.count - 1 ? 0.28 : 1)
                .help("下移")
                .accessibilityLabel("下移第 \(index + 1) 个提交")
            }
            .foregroundStyle(Color.appSecondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        if entry.action == .reword {
            HStack(spacing: 6) {
                Image(systemName: "text.cursor")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appAccent)
                TextField("新的提交说明", text: $entries[index].message)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10.5))
                    .padding(.horizontal, 7)
                    .frame(height: 26)
                    .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.appBorder, lineWidth: 0.7))
            }
            .padding(.leading, 44)
            .padding(.trailing, 14)
            .padding(.bottom, 7)
        }
        }
        .background(entry.action == .drop ? Color.appRed.opacity(0.035) : Color.clear)
        .overlay(alignment: .top) {
            if dropTargetIndex == index {
                Rectangle().fill(Color.appAccent).frame(height: 2)
            }
        }
        .onDrop(of: [UTType.text], delegate: RebaseRowDropDelegate(
            targetIndex: index,
            entries: $entries,
            draggingID: $draggingID,
            dropTargetIndex: $dropTargetIndex
        ))
    }

    private var isValid: Bool {
        guard !entries.isEmpty else { return false }
        guard entries.contains(where: { $0.action != .drop }) else { return false }
        var seenKept = false
        for entry in entries {
            switch entry.action {
            case .squash, .fixup:
                if !seenKept { return false }
            case .pick, .reword:
                if entry.action == .reword && entry.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return false
                }
                seenKept = true
            case .drop:
                break
            }
        }
        return seenKept
    }

    private var validationMessage: String {
        if entries.isEmpty { return "没有可编辑提交" }
        if !entries.contains(where: { $0.action != .drop }) { return "不能删除全部提交" }
        if entries.contains(where: { $0.action == .reword && $0.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return "修改说明不能为空"
        }
        return "第一个保留的提交不能是 squash/fixup"
    }

    private func load() async {
        let result = await model.prepareInteractiveRebase(commitHash: commitHash)
        preparation = result.0
        error = result.1
        if let preparation {
            entries = preparation.commits.map { RebasePlanEntry(commit: $0, action: .pick, message: $0.subject) }
        }
        loading = false
    }

    private func start() {
        guard let preparation, isValid else { return }
        running = true
        error = nil
        model.lastError = nil
        Task {
            let items = entries.map {
                RebaseTodoItem(action: $0.action, hash: $0.commit.hash, subject: $0.commit.subject, newMessage: $0.action == .reword ? $0.message : nil)
            }
            let ok = await model.performInteractiveRebase(base: preparation.base, items: items, autostash: autostash)
            running = false
            if ok {
                model.closeDialog()
            } else if model.status?.operation == nil {
                error = model.lastError
            }
        }
    }
}

private struct RebaseRowDropDelegate: DropDelegate {
    let targetIndex: Int
    @Binding var entries: [RebasePlanEntry]
    @Binding var draggingID: String?
    @Binding var dropTargetIndex: Int?

    func dropEntered(info: DropInfo) {
        dropTargetIndex = targetIndex
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTargetIndex == targetIndex { dropTargetIndex = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            draggingID = nil
            dropTargetIndex = nil
        }
        guard let draggingID,
              let from = entries.firstIndex(where: { $0.id == draggingID }),
              from != targetIndex else { return false }
        var to = targetIndex
        if to > from { to += 1 }
        withAnimation(.easeInOut(duration: 0.12)) {
            entries.move(fromOffsets: IndexSet(integer: from), toOffset: to)
        }
        return true
    }
}
