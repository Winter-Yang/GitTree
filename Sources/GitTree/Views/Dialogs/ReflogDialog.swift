import SwiftUI
import GitTreeCore

struct ReflogDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var selectedID: String?

    private var entries: [ReflogEntry] {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty else { return model.reflogEntries }
        return model.reflogEntries.filter {
            $0.action.lowercased().contains(value) ||
            $0.hash.lowercased().contains(value) ||
            $0.author.lowercased().contains(value)
        }
    }

    var body: some View {
        DialogWindow(title: "Reflog", subtitle: "恢复误重置、变基或切换分支前的提交", width: 920, height: 620) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.appTertiary)
                        TextField("搜索操作、作者或哈希", text: $query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5))
                        if !query.isEmpty {
                            Button {
                                query = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Color.appTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))
                    .frame(width: 250)
                    if model.reflogLoading { ProgressView().controlSize(.mini) }
                    Spacer()
                    Text("\(entries.count) 条记录")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                    Button {
                        Task { await model.loadReflog() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.appSecondary)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help("刷新")
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(Color.appToolbar)
                Rectangle().fill(Color.appBorder).frame(height: 0.7)

                Text("Reflog 记录本地 HEAD 的每次移动。被重置、变基或删除分支移走的提交仍可能在这里找回。")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.appSubtle.opacity(0.35))

                if model.reflogLoading && model.reflogEntries.isEmpty {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if entries.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(Color.appTertiary)
                        Text(model.reflogEntries.isEmpty ? "没有 reflog 记录" : "没有匹配的记录")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.appSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(entries) { entry in
                                row(entry)
                            }
                        }
                    }
                }
            }
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
        .onAppear {
            Task { await model.loadReflog() }
        }
    }

    private func row(_ entry: ReflogEntry) -> some View {
        HStack(spacing: 9) {
            Text("HEAD@{\(entry.index)}")
                .font(AppFont.monoSmall)
                .foregroundStyle(Color.appTertiary)
                .frame(width: 78, alignment: .leading)
            Image(systemName: icon(for: entry.action))
                .font(.system(size: 10))
                .foregroundStyle(color(for: entry.action))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.action)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(entry.shortHash)
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appBlue)
                    Text(entry.author)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                    Text("·").foregroundStyle(Color.appTertiary)
                    Text(Format.dateRelative(Date(timeIntervalSince1970: TimeInterval(entry.date))))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                }
            }
            Spacer()
            Button("查看") {
                Task { await model.selectCommit(entry.hash) }
                model.closeDialog()
            }
            .buttonStyle(.borderless)
            .font(.system(size: 10))
            .foregroundStyle(Color.appAccent)
            Button("重置…") {
                model.openDialog(.resetBranch(commitHash: entry.hash))
            }
            .buttonStyle(.borderless)
            .font(.system(size: 10))
            .foregroundStyle(Color.appOrange)
            Menu {
                Button("查看提交") {
                    Task { await model.selectCommit(entry.hash) }
                    model.closeDialog()
                }
                Button("重置当前分支到此…") { model.openDialog(.resetBranch(commitHash: entry.hash)) }
                Button("在此创建分支…") { model.openDialog(.createBranch(startPoint: entry.hash)) }
                Divider()
                Button("复制哈希") { model.copyToPasteboard(entry.hash) }
                Button("复制 selector") { model.copyToPasteboard(entry.selector) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(selectedID == entry.id ? Color.appSelection.opacity(0.65) : Color.clear)
        .overlay(alignment: .leading) {
            if selectedID == entry.id {
                Rectangle().fill(Color.appAccent).frame(width: 2)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.appBorder.opacity(0.45)).frame(height: 0.5).padding(.leading, 100)
        }
        .contentShape(Rectangle())
        .onTapGesture { selectedID = entry.id }
        .contextMenu {
            Button("查看提交") {
                Task { await model.selectCommit(entry.hash) }
                model.closeDialog()
            }
            Button("重置当前分支到此…") { model.openDialog(.resetBranch(commitHash: entry.hash)) }
            Button("在此创建分支…") { model.openDialog(.createBranch(startPoint: entry.hash)) }
            Divider()
            Button("复制哈希") { model.copyToPasteboard(entry.hash) }
        }
    }

    private func icon(for action: String) -> String {
        let lower = action.lowercased()
        if lower.hasPrefix("commit") { return "arrow.up.circle" }
        if lower.hasPrefix("reset") { return "arrow.uturn.backward.circle" }
        if lower.hasPrefix("checkout") { return "arrow.left.arrow.right.circle" }
        if lower.hasPrefix("rebase") { return "arrow.triangle.2.circlepath" }
        if lower.hasPrefix("merge") { return "arrow.triangle.merge" }
        if lower.hasPrefix("cherry-pick") { return "hand.point.up.left" }
        return "clock.arrow.circlepath"
    }

    private func color(for action: String) -> Color {
        let lower = action.lowercased()
        if lower.hasPrefix("reset") { return .appOrange }
        if lower.hasPrefix("checkout") { return .appBlue }
        if lower.hasPrefix("commit") { return .appGreen }
        return .appAccent
    }
}
