import Foundation
import SwiftUI
import GitTreeCore

enum CommitPanelTab: Equatable {
    case commit
    case shelf
}

enum WorkspaceSection: String, CaseIterable {
    case changes
    case history
    case search
}

enum MainViewKind: Equatable {
    case workingCopy
    case log
    case search
    case diff(UUID)
    case blame(UUID)
}

// No Equatable conformance here: SwiftUI otherwise skips re-rendering the
// diff child when only the loaded content changes.
struct DiffTab: Identifiable {
    var id = UUID()
    var path: String
    var options: RepoDiffOptions
    var diff: FileDiff?
    var loading = true
    var error: String?

    var key: String {
        "\(path)|\(options.staged)|\(options.commit ?? "worktree")"
    }
}

// Same as DiffTab: do not conform to Equatable, or blame content updates can
// be suppressed by SwiftUI.
struct BlameTab: Identifiable {
    var id = UUID()
    var path: String
    var revision: String
    var lines: [BlameLine] = []
    var loading = true
    var error: String?

    var key: String { "\(path)|\(revision)" }

}

struct LogFilters: Equatable {
    var scope: String = "head"
    var search = ""
    var author = ""
    var date: DateFilter = .all
    var path = ""

    enum DateFilter: String, CaseIterable {
        case all
        case week
        case month
        case quarter
        case year

        var title: String {
            switch self {
            case .all: return "全部日期"
            case .week: return "最近 7 天"
            case .month: return "最近 30 天"
            case .quarter: return "最近 90 天"
            case .year: return "最近一年"
            }
        }

        var since: Date? {
            let now = Date()
            switch self {
            case .all: return nil
            case .week: return Calendar.current.date(byAdding: .day, value: -7, to: now)
            case .month: return Calendar.current.date(byAdding: .day, value: -30, to: now)
            case .quarter: return Calendar.current.date(byAdding: .day, value: -90, to: now)
            case .year: return Calendar.current.date(byAdding: .year, value: -1, to: now)
            }
        }
    }
}

struct ToastMessage: Identifiable, Equatable {
    enum Level { case info, success, error }
    var id = UUID()
    var level: Level
    var message: String
}

enum SettingsPage: String, CaseIterable {
    case general
    case accounts
    case commit
    case diff
    case git
    case actions
    case updates
    case advanced

    var title: String {
        switch self {
        case .general: return "通用"
        case .accounts: return "账户"
        case .commit: return "提交"
        case .diff: return "Diff"
        case .git: return "Git"
        case .actions: return "自定义操作"
        case .updates: return "更新"
        case .advanced: return "高级"
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .accounts: return "person.crop.circle"
        case .commit: return "square.and.pencil"
        case .diff: return "rectangle.split.2x1"
        case .git: return "arrow.triangle.branch"
        case .actions: return "terminal"
        case .updates: return "arrow.triangle.2.circlepath"
        case .advanced: return "slider.horizontal.3"
        }
    }
}

enum RepoSettingsPage: String, CaseIterable {
    case template
    case remotes
    case security
    case advanced
    case hooks
    case config

    var title: String {
        switch self {
        case .template: return "提交模板"
        case .remotes: return "远程仓库"
        case .security: return "安全"
        case .advanced: return "高级"
        case .hooks: return "Hooks"
        case .config: return "配置文件"
        }
    }
}

enum DialogState: Identifiable, Equatable {
    case browser
    case clone
    case initialize
    case push(commitCreated: Bool)
    case pull
    case fetch
    case createBranch(startPoint: String)
    case createTag(target: String)
    case merge
    case stash
    case branches
    case tags
    case remotes
    case stashes
    case worktrees
    case addWorktree
    case submodules
    case addSubmodule
    case shelfCreate
    case shelfDetail(ShelfRecord)
    case compareCommits(base: String, target: String)
    case resetBranch(commitHash: String)
    case reflog
    case lfs
    case gitFlow
    case commandPalette
    case bisect
    case fileSearch
    case pullRequest
    case environmentCheck
    case clean
    case noteSync
    case help
    case interactiveRebase(commitHash: String)
    case operations
    case conflict(RepoOperation)
    case appSettings(SettingsPage)
    case repoSettings(RepoSettingsPage)
    case shortcuts
    case about

    var id: String {
        switch self {
        case .browser: return "browser"
        case .clone: return "clone"
        case .initialize: return "initialize"
        case .push(let created): return "push-\(created)"
        case .pull: return "pull"
        case .fetch: return "fetch"
        case .createBranch: return "branch"
        case .createTag: return "tag"
        case .merge: return "merge"
        case .stash: return "stash"
        case .branches: return "branches"
        case .tags: return "tags"
        case .remotes: return "remotes"
        case .stashes: return "stashes"
        case .worktrees: return "worktrees"
        case .addWorktree: return "add-worktree"
        case .submodules: return "submodules"
        case .addSubmodule: return "add-submodule"
        case .shelfCreate: return "shelf-create"
        case .shelfDetail(let shelf): return "shelf-detail-\(shelf.id)"
        case .compareCommits(let base, let target): return "compare-\(base)-\(target)"
        case .resetBranch(let hash): return "reset-\(hash)"
        case .reflog: return "reflog"
        case .lfs: return "lfs"
        case .gitFlow: return "git-flow"
        case .commandPalette: return "command-palette"
        case .bisect: return "bisect"
        case .fileSearch: return "file-search"
        case .pullRequest: return "pull-request"
        case .environmentCheck: return "environment-check"
        case .clean: return "clean"
        case .noteSync: return "note-sync"
        case .help: return "help"
        case .interactiveRebase(let hash): return "interactive-rebase-\(hash)"
        case .operations: return "operations"
        case .conflict: return "conflict"
        case .appSettings: return "app-settings"
        case .repoSettings: return "repo-settings"
        case .shortcuts: return "shortcuts"
        case .about: return "about"
        }
    }
}

extension Int {
    var gitDate: Date { Date(timeIntervalSince1970: TimeInterval(self)) }
}

enum Format {
    static func relative(_ seconds: Int) -> String {
        guard seconds > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(seconds))
        let now = Date()
        let interval = max(0, now.timeIntervalSince(date))
        if interval < 60 { return "刚刚" }
        if interval < 3600 { return "\(Int(interval / 60)) 分钟前" }
        if interval < 86400 { return "\(Int(interval / 3600)) 小时前" }
        if interval < 172800 { return "昨天" }
        if interval < 604800 { return "\(Int(interval / 86400)) 天前" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: now) ? "M/d" : "yyyy/M/d"
        return formatter.string(from: date)
    }

    static func dateTime(_ seconds: Int) -> String {
        guard seconds > 0 else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M/d HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    static func fullDate(_ seconds: Int) -> String {
        guard seconds > 0 else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy/M/d HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    static func date(_ seconds: Int) -> String {
        guard seconds > 0 else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M/d HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    static func shortHash(_ hash: String, length: Int = 8) -> String {
        String(hash.prefix(length))
    }

    static func fileName(_ path: String) -> String {
        (path as NSString).lastPathComponent
    }

    static func parentDirectory(_ path: String) -> String {
        (path as NSString).deletingLastPathComponent
    }

    static func statusColor(_ code: String) -> Color {
        switch code {
        case "M": return .statusModified
        case "A", "?": return .statusAdded
        case "D": return .statusDeleted
        case "R", "C": return .statusRenamed
        case "U": return .statusConflict
        case "T": return .statusTypeChanged
        default: return .appTertiary
        }
    }
}

enum CommitSignaturePresentation {
    static func title(_ status: String) -> String {
        switch status {
        case "G": return "签名有效"
        case "U": return "签名有效（未知信任）"
        case "B": return "签名无效"
        case "R": return "签名密钥已吊销"
        case "X": return "签名已过期"
        case "Y": return "签名密钥已过期"
        case "E": return "无法验证签名"
        default: return "已签名"
        }
    }

    static func icon(_ status: String) -> String {
        switch status {
        case "G": return "checkmark.seal.fill"
        case "U": return "checkmark.seal"
        case "B", "R": return "xmark.seal.fill"
        case "X", "Y": return "exclamationmark.seal.fill"
        case "E": return "questionmark.circle"
        default: return "seal"
        }
    }

    static func color(_ status: String, selected: Bool = false) -> Color {
        if selected { return .white.opacity(0.85) }
        switch status {
        case "G", "U": return .appGreen
        case "B", "R": return .appRed
        case "X", "Y": return .appOrange
        case "E": return .appTertiary
        default: return .appSecondary
        }
    }
}

enum CommitSigningMode: String, CaseIterable, Identifiable {
    case config
    case sign
    case noSign

    var id: String { rawValue }

    var title: String {
        switch self {
        case .config: return "签名：跟随 Git 配置"
        case .sign: return "签名：强制签名提交"
        case .noSign: return "签名：不签名提交"
        }
    }

    var option: Bool? {
        switch self {
        case .config: return nil
        case .sign: return true
        case .noSign: return false
        }
    }
}