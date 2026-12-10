import SwiftUI
import GitTreeCore

struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            welcomeTitlebar
            HStack(spacing: 0) {
                hero
                    .frame(width: 470)
                Rectangle().fill(Color.appBorder).frame(width: 0.7)
                RepositoryBrowserList(isWelcome: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            HStack {
                Text(model.installation.available ? (model.installation.version ?? "Git 已就绪") : "未找到 Git")
                    .font(.system(size: 10.5))
                    .foregroundStyle(model.installation.available ? Color.appTertiary : Color.appRed)
                Spacer()
                Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.11")")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
            }
            .padding(.horizontal, 16)
            .frame(height: 26)
            .background(Color.appTitlebar)
        }
        .background(Color.appWindow)
    }

    private var welcomeTitlebar: some View {
        HStack(spacing: 10) {
            LogoMark(size: 21)
            Text("GitTree")
                .font(.system(size: 13, weight: .semibold))
            Text("仓库浏览器")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.appTertiary)
            Spacer()
            Button("环境检查") { model.openDialog(.environmentCheck) }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.appSecondary)
            Button("打开仓库") { openPanel() }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.appSecondary)
        }
        .padding(.leading, 86)
        .padding(.trailing, 16)
        .frame(height: AppMetrics.titlebarHeight)
        .background(ZStack { Color.appTitlebar; WindowDragView() })
        .overlay(alignment: .bottom) { Rectangle().fill(Color.appBorder).frame(height: 0.7) }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            LogoMark(size: 74)
                .padding(.bottom, 22)
            Text("Git, 更有条理。")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color.appText)
            Text("一个窗口管理项目、工作树与提交历史。\n原生 macOS，克制而完整。")
                .font(.system(size: 13.5))
                .foregroundStyle(Color.appSecondary)
                .lineSpacing(5)
                .padding(.top, 10)
            HStack(spacing: 10) {
                Button {
                    openPanel()
                } label: {
                    Label("打开仓库", systemImage: "folder")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .foregroundStyle(.white)
                        .background(Color.appAccent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                Button {
                    model.openDialog(.clone)
                } label: {
                    Label("克隆仓库", systemImage: "square.on.square")
                        .font(.system(size: 12))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .foregroundStyle(Color.appText)
                        .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.appBorder, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                Button {
                    model.openDialog(.initialize)
                } label: {
                    Label("新建仓库", systemImage: "plus")
                        .font(.system(size: 12))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .foregroundStyle(Color.appText)
                        .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.appBorder, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 24)

            HStack(spacing: 18) {
                FeatureHint(icon: "arrow.triangle.branch", title: "工作树", detail: "同窗切换")
                FeatureHint(icon: "point.3.connected.trianglepath.dotted", title: "提交图", detail: "清晰分支")
                FeatureHint(icon: "rectangle.split.2x1", title: "Diff", detail: "并排比较")
            }
            .padding(.top, 30)
            Spacer()
            Text("参考 Rebased 与 SourceTree 的成熟交互，用 SwiftUI 重新实现。")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appTertiary)
                .padding(.bottom, 22)
        }
        .padding(.horizontal, 42)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color.appPanel, Color.appAccentSoft.opacity(0.45)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private func openPanel() {
        if let path = model.selectDirectory(title: "打开 Git 仓库") {
            Task { _ = await model.openRepository(path: path) }
        }
    }

}

struct FeatureHint: View {
    var icon: String
    var title: String
    var detail: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(Color.appAccent)
                .frame(width: 26, height: 26)
                .background(Color.appAccentSoft, in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.appText)
                Text(detail).font(.system(size: 9.5)).foregroundStyle(Color.appTertiary)
            }
        }
    }
}

struct RepositoryBrowserList: View {
    @EnvironmentObject private var model: AppModel
    var isWelcome = false
    @State private var search = ""
    @State private var selection: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isWelcome ? "打开已有项目" : "项目")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.appText)
                    Text("收藏与最近打开的仓库")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                }
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                    TextField("搜索名称或路径", text: $search)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .frame(width: 150)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.7))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Rectangle().fill(Color.appBorder).frame(height: 0.7)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 8) {
                        Text("项目分组")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.appSecondary)
                        Spacer()
                        Button("新建分组…") { promptNewGroup() }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.appAccent)
                    }
                    if !ungroupedBookmarks.isEmpty {
                        browserSection(title: "收藏", icon: "star") {
                            ForEach(ungroupedBookmarks) { bookmark in
                                BrowserProjectRow(
                                    name: bookmark.name,
                                    path: bookmark.path,
                                    missing: bookmark.missing,
                                    kind: .bookmark(bookmark)
                                )
                            }
                        }
                    }
                    ForEach(model.bookmarkGroups) { group in
                        if search.isEmpty || !bookmarks(in: group).isEmpty {
                            groupSection(group)
                        }
                    }
                    if !filteredRecent.isEmpty {
                        browserSection(title: "最近打开", icon: "clock") {
                            ForEach(filteredRecent) { project in
                                BrowserProjectRow(
                                    name: project.name,
                                    path: project.path,
                                    missing: false,
                                    kind: .recent(project)
                                )
                            }
                        }
                    }
                    if filteredBookmarks.isEmpty && filteredRecent.isEmpty && model.bookmarkGroups.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(Color.appTertiary)
                            Text("还没有打开过仓库")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Color.appSecondary)
                            Text("打开已有仓库、克隆远端，或从空目录新建一个 Git 仓库。")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.appTertiary)
                            HStack(spacing: 8) {
                                Button("打开仓库") { openPanel() }
                                Button("克隆仓库") { model.openDialog(.clone) }
                                Button("新建仓库") { model.openDialog(.initialize) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .padding(.top, 2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 70)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }

            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            HStack(spacing: 8) {
                Button {
                    openPanel()
                } label: {
                    Label("打开…", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button {
                    model.openDialog(.clone)
                } label: {
                    Label("克隆…", systemImage: "square.on.square")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button {
                    model.openDialog(.initialize)
                } label: {
                    Label("新建…", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button {
                    Task { await model.restoreBundle() }
                } label: {
                    Label("从备份恢复…", systemImage: "arrow.down.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Spacer()
                Button("仓库浏览器") { model.openDialog(.browser) }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appSecondary)
            }
            .padding(.horizontal, 18)
            .frame(height: 44)
            .background(Color.appSubtle)
        }
        .background(Color.appPanel)
    }

    private func groupSection(_ group: BookmarkGroup) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "folder")
                    .font(.system(size: 9.5))
                Text(group.name)
                    .font(.system(size: 10.5, weight: .semibold))
                Text("\(bookmarks(in: group).count)")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
                Spacer()
                Menu {
                    Button("重命名分组…") { promptRenameGroup(group) }
                    Button("删除分组…", role: .destructive) { model.removeBookmarkGroup(group) }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("分组操作")
            }
            .foregroundStyle(Color.appSecondary)
            let rows = bookmarks(in: group)
            if rows.isEmpty {
                Text("此分组暂无收藏")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            } else {
                ForEach(rows) { bookmark in
                    BrowserProjectRow(
                        name: bookmark.name,
                        path: bookmark.path,
                        missing: bookmark.missing,
                        kind: .bookmark(bookmark)
                    )
                }
            }
        }
    }

    private func browserSection<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 9.5))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(Color.appSecondary)
            content()
        }
    }

    private var filteredBookmarks: [Bookmark] {
        model.bookmarks.filter { matches($0.name, $0.path) }
    }

    private var ungroupedBookmarks: [Bookmark] {
        filteredBookmarks.filter { bookmark in
            guard let groupID = bookmark.groupID else { return true }
            return !model.bookmarkGroups.contains(where: { $0.id == groupID })
        }
    }

    private func bookmarks(in group: BookmarkGroup) -> [Bookmark] {
        filteredBookmarks.filter { $0.groupID == group.id }
    }

    private var filteredRecent: [RecentProject] {
        model.recent.filter { matches($0.name, $0.path) }
    }

    private func matches(_ name: String, _ path: String) -> Bool {
        search.isEmpty || name.localizedCaseInsensitiveContains(search) || path.localizedCaseInsensitiveContains(search)
    }

    private func openPanel() {
        if let path = model.selectDirectory(title: "打开 Git 仓库") {
            Task { _ = await model.openRepository(path: path) }
        }
    }

    private func promptNewGroup() {
        let alert = NSAlert()
        alert.messageText = "新建收藏分组"
        alert.informativeText = "分组只用于整理收藏，不会移动仓库目录。"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "例如：工作项目"
        alert.accessoryView = field
        alert.addButton(withTitle: "创建")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.addBookmarkGroup(name: field.stringValue)
    }

    private func promptRenameGroup(_ group: BookmarkGroup) {
        let alert = NSAlert()
        alert.messageText = "重命名分组"
        alert.informativeText = "为“\(group.name)”输入新名称"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = group.name
        alert.accessoryView = field
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.renameBookmarkGroup(group, name: field.stringValue)
    }
}

enum BrowserProjectKind {
    case bookmark(Bookmark)
    case recent(RecentProject)
}

struct BrowserProjectRow: View {
    @EnvironmentObject private var model: AppModel
    var name: String
    var path: String
    var missing: Bool
    var kind: BrowserProjectKind
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "shippingbox.fill")
                .font(.system(size: 13))
                .foregroundStyle(missing ? Color.appTertiary : Color.appAccent)
                .frame(width: 28, height: 28)
                .background(Color.appAccentSoft.opacity(missing ? 0.5 : 1), in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(missing ? Color.appTertiary : Color.appText)
                    if missing {
                        Text("路径不可用")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.appOrange)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.appOrange.opacity(0.1), in: Capsule())
                    }
                }
                Text(path)
                    .font(AppFont.monoSmall)
                    .foregroundStyle(Color.appTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if hovering && !missing {
                Button("打开") { open() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5))
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(Color.appTertiary.opacity(0.7))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Color.appHover : Color.clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { open() }
        .contextMenu {
            if case .bookmark(let bookmark) = kind {
                Button("重命名收藏…") {
                    // A lightweight rename prompt.
                    let alert = NSAlert()
                    alert.messageText = "重命名收藏"
                    alert.informativeText = "为 \(bookmark.name) 输入新名称"
                    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
                    field.stringValue = bookmark.name
                    alert.accessoryView = field
                    alert.addButton(withTitle: "保存")
                    alert.addButton(withTitle: "取消")
                    if alert.runModal() == .alertFirstButtonReturn {
                        model.renameBookmark(bookmark, name: field.stringValue)
                    }
                }
                Menu("移动到分组") {
                    Button {
                        model.moveBookmark(bookmark, toGroup: nil)
                    } label: {
                        if bookmark.groupID == nil {
                            Label("未分组", systemImage: "checkmark")
                        } else {
                            Text("未分组")
                        }
                    }
                    if !model.bookmarkGroups.isEmpty {
                        Divider()
                    }
                    ForEach(model.bookmarkGroups) { group in
                        Button {
                            model.moveBookmark(bookmark, toGroup: group.id)
                        } label: {
                            if bookmark.groupID == group.id {
                                Label(group.name, systemImage: "checkmark")
                            } else {
                                Text(group.name)
                            }
                        }
                    }
                }
                Button("从收藏中移除") { model.removeBookmark(bookmark) }
                Divider()
            }
            if case .recent(let project) = kind {
                Button("从最近中移除") { model.forgetRecent(project) }
                Divider()
            }
            Button("在 Finder 中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
            Button("复制路径") { model.copyToPasteboard(path) }
        }
        .opacity(missing ? 0.55 : 1)
    }

    private func open() {
        guard !missing else { return }
        Task { _ = await model.openRepository(path: path) }
    }
}