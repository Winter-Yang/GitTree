import SwiftUI

struct WorkspaceView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            TitleBarView()
            ToolbarView()
            WorkspacePanels()
            StatusBarView()
        }
        .background(Color.appWindow)
        .overlay {
            if model.repoLoading {
                ZStack {
                    Color.appWindow.opacity(0.45)
                    ProgressView()
                        .controlSize(.small)
                        .padding(14)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                }
                .ignoresSafeArea()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refreshStatus(quiet: true) }
        }
    }
}

struct PanelDivider: View {
    @Binding var value: CGFloat
    var range: ClosedRange<CGFloat>
    var inverted = false
    var onEnded: (() -> Void)? = nil
    @State private var hovering = false
    @State private var startValue: CGFloat?
    @State private var dragTranslation: CGFloat = 0
    @State private var isDragging = false

    var body: some View {
        Rectangle()
            .fill(hovering ? Color.appAccent.opacity(0.55) : Color.appBorder)
            .frame(width: 1)
            .overlay(alignment: .leading) {
                if isDragging {
                    Rectangle()
                        .fill(Color.appAccent)
                        .frame(width: 1.5)
                        .offset(x: dragTranslation)
                        .allowsHitTesting(false)
                        .shadow(color: Color.appAccent.opacity(0.35), radius: 2)
                }
            }
            .overlay {
                Color.clear
                    .frame(width: 7)
                    .contentShape(Rectangle())
                    .onHover { hovering = $0
                        if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { gesture in
                                if startValue == nil {
                                    startValue = value
                                    isDragging = true
                                }
                                let base = startValue ?? value
                                let widthDelta = inverted ? -gesture.translation.width : gesture.translation.width
                                let clamped = min(
                                    max(widthDelta, range.lowerBound - base),
                                    range.upperBound - base
                                )
                                dragTranslation = inverted ? -clamped : clamped
                            }
                            .onEnded { _ in
                                let base = startValue ?? value
                                let widthDelta = inverted ? -dragTranslation : dragTranslation
                                value = min(max(base + widthDelta, range.lowerBound), range.upperBound)
                                dragTranslation = 0
                                isDragging = false
                                startValue = nil
                                onEnded?()
                            }
                    )
            }
            .zIndex(100)
    }
}

struct MainAreaView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            MainTabBar()
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            switch model.mainView {
            case .workingCopy:
                WorkingCopyView()
            case .log:
                LogView()
            case .search:
                CommitSearchView()
            case .diff(let id):
                if let tab = model.diffTabs.first(where: { $0.id == id }) {
                    DiffView(tab: tab)
                } else {
                    LogView()
                }
            case .blame(let id):
                if let tab = model.blameTabs.first(where: { $0.id == id }) {
                    BlameView(tab: tab)
                } else {
                    LogView()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appPanel)
    }
}

struct MainTabBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            TabItem(
                title: "文件状态",
                icon: "doc.text",
                selected: model.mainView == .workingCopy
            ) {
                model.workspaceSection = .changes
                model.mainView = .workingCopy
            }
            TabItem(
                title: model.logFilters.scope == "all" ? "Log: 全部" : "Log: HEAD",
                icon: "arrow.triangle.branch",
                selected: {
                    if case .log = model.mainView { return true }
                    return false
                }()
            ) {
                model.workspaceSection = .history
                model.showLog()
            }
            TabItem(
                title: "搜索",
                icon: "magnifyingglass",
                selected: model.mainView == .search
            ) {
                model.workspaceSection = .search
                model.mainView = .search
                model.focusSearchToken += 1
            }

            ForEach(model.diffTabs) { tab in
                TabItem(
                    title: tab.path,
                    icon: "doc.text",
                    selected: {
                        if case .diff(let id) = model.mainView { return id == tab.id }
                        return false
                    }(),
                    close: { model.closeDiff(tab.id) }
                ) {
                    model.mainView = .diff(tab.id)
                }
            }

            ForEach(model.blameTabs) { tab in
                TabItem(
                    title: "Blame: " + Format.fileName(tab.path),
                    icon: "person.text.rectangle",
                    selected: {
                        if case .blame(let id) = model.mainView { return id == tab.id }
                        return false
                    }(),
                    close: { model.closeBlame(tab.id) }
                ) {
                    model.mainView = .blame(tab.id)
                }
            }

            Spacer()

            Button {
                Task { await model.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.appSecondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("刷新")
            .accessibilityLabel("刷新工作区")
            .padding(.trailing, 8)
        }
        .frame(height: 36)
        .background(Color.appToolbar)
    }
}

struct TabItem: View {
    var title: String
    var icon: String
    var selected: Bool
    var close: (() -> Void)? = nil
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(selected ? Color.appAccent : Color.appSecondary)
            Text(title)
                .font(.system(size: 11.5, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? Color.appText : Color.appSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 190)
            if let close {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.appTertiary)
                        .frame(width: 14, height: 14)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭 \(title) 标签")
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 36)
        .background(
            selected
                ? Color.appPanel
                : (hovering ? Color.appHover.opacity(0.6) : Color.clear)
        )
        .overlay(alignment: .bottom) {
            if selected { Rectangle().fill(Color.appAccent).frame(height: 1.5) }
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.appBorder.opacity(0.6)).frame(width: 0.6, height: 16)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(named: "选择") { action() }
    }
}

struct StatusBarView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "shippingbox")
                .font(.system(size: 9.5))
            Text(model.info?.name ?? "")
                .lineLimit(1)
            if let info = model.info, let worktree = model.worktree {
                Text("›").foregroundStyle(Color.appTertiary)
                Text(info.worktrees.first(where: { $0.path == worktree })?.displayName ?? worktree)
                    .lineLimit(1)
            }
            Text("›").foregroundStyle(Color.appTertiary)
            Text(viewLabel)
                .lineLimit(1)
            Spacer(minLength: 12)

            if let operation = model.status?.operation {
                Button {
                    model.openDialog(.conflict(operation))
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9.5))
                        Text("\(operation.type.title)进行中")
                        Text("·").foregroundStyle(Color.appTertiary)
                        Text("继续")
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.appOrange)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.appOrange.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if let status = model.status, (status.ahead > 0 || status.behind > 0) {
                HStack(spacing: 3) {
                    if status.ahead > 0 {
                        Image(systemName: "arrow.up").font(.system(size: 8, weight: .bold))
                        Text("\(status.ahead)")
                    }
                    if status.behind > 0 {
                        Image(systemName: "arrow.down").font(.system(size: 8, weight: .bold))
                        Text("\(status.behind)")
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(Color.appSecondary)
            }

            if model.backgroundFetchInFlight {
                HStack(spacing: 4) {
                    ProgressView().controlSize(.mini).scaleEffect(0.6)
                    Text("后台抓取中")
                }
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appSecondary)
            } else if let lastFetch = model.lastFetchAt {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 8.5))
                    Text("抓取 " + Format.dateRelative(lastFetch))
                }
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appSecondary)
                .help("上次后台/打开仓库时抓取的时间")
            }

            if let error = model.backgroundFetchStatus {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appOrange)
                    .help(error)
            }

            if let running = model.tasks.first(where: { $0.state == .running }) {
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.7)
                    Text(running.title)
                        .lineLimit(1)
                }
                .foregroundStyle(Color.appSecondary)
                .frame(maxWidth: 180, alignment: .trailing)
            }

            Button {
                model.openDialog(.operations)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 9.5))
                    Text("操作记录")
                    if !model.tasks.isEmpty {
                        Text("\(model.tasks.count)")
                            .foregroundStyle(Color.appTertiary)
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appSecondary)
            }
            .buttonStyle(.plain)

            Text("·").foregroundStyle(Color.appTertiary)
            Text("\(model.info?.worktrees.count ?? 0) 个工作树")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appTertiary)
        }
        .padding(.horizontal, 12)
        .frame(height: AppMetrics.statusbarHeight)
        .background(Color.appTitlebar)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
        }
        .foregroundStyle(Color.appSecondary)
        .font(.system(size: 10.5))
    }

    private var viewLabel: String {
        switch model.mainView {
        case .workingCopy:
            return "文件状态"
        case .search:
            return "搜索提交"
        case .log:
            if model.logFilters.scope == "all" { return "Log: 全部分支" }
            return model.info?.branch.map { "Log: \($0)" } ?? "Log: HEAD"
        case .diff(let id):
            if let tab = model.diffTabs.first(where: { $0.id == id }) {
                return tab.path
            }
            return "Log"
        case .blame(let id):
            if let tab = model.blameTabs.first(where: { $0.id == id }) {
                return "Blame: " + tab.path
            }
            return "Blame"
        }
    }
}

struct WorkspacePanels: View {
    @EnvironmentObject private var model: AppModel
    @State private var sidebarWidth = AppMetrics.sidebarWidth
    @State private var commitPanelWidth = AppMetrics.commitPanelWidth
    @State private var detailPanelWidth = AppMetrics.detailPanelWidth

    var body: some View {
        HStack(spacing: 0) {
            if model.sidebarVisible {
                SidebarView()
                    .frame(width: sidebarWidth)
                PanelDivider(value: $sidebarWidth, range: 230...400) {
                    model.sidebarWidth = sidebarWidth
                }
            }
            if model.commitPanelVisible {
                CommitPanelView()
                    .frame(width: commitPanelWidth)
                PanelDivider(value: $commitPanelWidth, range: 240...400) {
                    model.commitPanelWidth = commitPanelWidth
                }
            }
            MainAreaView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if model.detailPanelVisible {
                PanelDivider(value: $detailPanelWidth, range: 240...430, inverted: true) {
                    model.detailPanelWidth = detailPanelWidth
                }
                DetailPanelView()
                    .frame(width: detailPanelWidth)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transaction { transaction in
            transaction.disablesAnimations = true
        }
    }
}