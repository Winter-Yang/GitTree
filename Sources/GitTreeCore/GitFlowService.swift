import Foundation

public enum GitFlowKind: String, CaseIterable, Identifiable, Sendable {
    case feature
    case release
    case hotfix

    public var id: String { rawValue }
}

public struct GitFlowConfig: Sendable, Equatable {
    public var master: String
    public var develop: String
    public var featurePrefix: String
    public var releasePrefix: String
    public var hotfixPrefix: String
    public var versionTagPrefix: String
    public var initialized: Bool
    public init(master: String, develop: String, featurePrefix: String = "feature/", releasePrefix: String = "release/", hotfixPrefix: String = "hotfix/", versionTagPrefix: String = "v", initialized: Bool = false) {
        self.master = master
        self.develop = develop
        self.featurePrefix = featurePrefix
        self.releasePrefix = releasePrefix
        self.hotfixPrefix = hotfixPrefix
        self.versionTagPrefix = versionTagPrefix
        self.initialized = initialized
    }

    public func prefix(for kind: GitFlowKind) -> String {
        switch kind {
        case .feature: return featurePrefix
        case .release: return releasePrefix
        case .hotfix: return hotfixPrefix
        }
    }
}

public struct GitFlowBranch: Identifiable, Hashable, Sendable {
    public var id: String { branch }
    public var branch: String
    public var shortName: String
    public var kind: GitFlowKind
    public var isCurrent: Bool
    public init(branch: String, shortName: String, kind: GitFlowKind, isCurrent: Bool) {
        self.branch = branch
        self.shortName = shortName
        self.kind = kind
        self.isCurrent = isCurrent
    }
}

public struct GitFlowStatus: Sendable {
    public var config: GitFlowConfig
    public var branches: [GitFlowBranch]
    public var currentBranch: String
    public var clean: Bool
    public init(config: GitFlowConfig, branches: [GitFlowBranch], currentBranch: String, clean: Bool) {
        self.config = config
        self.branches = branches
        self.currentBranch = currentBranch
        self.clean = clean
    }
}

public extension GitRepository {
    func gitFlowStatus() async -> GitFlowStatus {
        let masterConfig = await getConfigValue("gitflow.branch.master")
        let developConfig = await getConfigValue("gitflow.branch.develop")
        let featurePrefix = await getConfigValue("gitflow.prefix.feature") ?? "feature/"
        let releasePrefix = await getConfigValue("gitflow.prefix.release") ?? "release/"
        let hotfixPrefix = await getConfigValue("gitflow.prefix.hotfix") ?? "hotfix/"
        let versionTagPrefix = await getConfigValue("gitflow.prefix.versiontag") ?? "v"

        let branchResult = try? await run(["for-each-ref", "--format=%(refname:short)", "refs/heads"], timeout: 30)
        let branches = (branchResult?.stdoutText ?? "")
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let current = (try? await runText(["branch", "--show-current"]))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var master = masterConfig ?? ""
        if master.isEmpty {
            master = branches.contains("main") ? "main" : (branches.contains("master") ? "master" : "main")
        }
        let develop = developConfig ?? "develop"
        let initialized = developConfig != nil && branches.contains(develop)
        let status = try? await status()
        let clean = status?.files.isEmpty ?? false

        var flowBranches: [GitFlowBranch] = []
        for kind in GitFlowKind.allCases {
            let prefix: String
            switch kind {
            case .feature: prefix = featurePrefix
            case .release: prefix = releasePrefix
            case .hotfix: prefix = hotfixPrefix
            }
            for branch in branches where branch.hasPrefix(prefix) {
                let short = String(branch.dropFirst(prefix.count))
                guard !short.isEmpty else { continue }
                flowBranches.append(GitFlowBranch(branch: branch, shortName: short, kind: kind, isCurrent: branch == current))
            }
        }
        flowBranches.sort { lhs, rhs in
            if lhs.kind != rhs.kind { return GitFlowKind.allCases.firstIndex(of: lhs.kind)! < GitFlowKind.allCases.firstIndex(of: rhs.kind)! }
            return lhs.shortName.localizedStandardCompare(rhs.shortName) == .orderedAscending
        }
        return GitFlowStatus(
            config: GitFlowConfig(master: master, develop: develop, featurePrefix: featurePrefix, releasePrefix: releasePrefix, hotfixPrefix: hotfixPrefix, versionTagPrefix: versionTagPrefix, initialized: initialized),
            branches: flowBranches,
            currentBranch: current,
            clean: clean
        )
    }

    func gitFlowInitialize(master: String, develop: String) async throws {
        let master = master.trimmingCharacters(in: .whitespacesAndNewlines)
        let develop = develop.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !master.isEmpty, !develop.isEmpty, master != develop else {
            throw GitError.message("master 与 develop 分支名不能为空且不能相同")
        }
        try await validateRefName(master)
        try await validateRefName(develop)
        let masterCheck = try await run(["rev-parse", "--verify", "refs/heads/\(master)"], timeout: 20)
        guard masterCheck.exitCode == 0 else { throw GitError.message("分支 \(master) 不存在") }
        let status = try await status()
        guard status.files.isEmpty else { throw GitError.message("工作区有未提交更改，无法初始化 Git Flow") }

        let developCheck = try await run(["rev-parse", "--verify", "refs/heads/\(develop)"], timeout: 20)
        if developCheck.exitCode != 0 {
            let create = try await run(["branch", develop, master], timeout: 30)
            guard create.exitCode == 0 else { throw GitError.commandFailed(command: "git branch", code: create.exitCode, stderr: create.stderr) }
        }
        let configs = [
            ("gitflow.branch.master", master),
            ("gitflow.branch.develop", develop),
            ("gitflow.prefix.feature", "feature/"),
            ("gitflow.prefix.release", "release/"),
            ("gitflow.prefix.hotfix", "hotfix/"),
            ("gitflow.prefix.support", "support/"),
            ("gitflow.prefix.versiontag", "v")
        ]
        for (key, value) in configs {
            _ = try await run(["config", "--local", key, value], timeout: 20)
        }
        let switchResult = try await run(["switch", develop], timeout: 60)
        guard switchResult.exitCode == 0 else { throw GitError.commandFailed(command: "git switch", code: switchResult.exitCode, stderr: switchResult.stderr) }
    }

    func gitFlowStart(kind: GitFlowKind, name: String) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw GitError.message("名称不能为空") }
        guard !name.contains(" ") else { throw GitError.message("名称不能包含空格") }
        let status = await gitFlowStatus()
        guard status.config.initialized else { throw GitError.message("请先初始化 Git Flow") }
        guard status.clean else { throw GitError.message("工作区有未提交更改，无法开始新的 Git Flow 分支") }
        let branch = status.config.prefix(for: kind) + name
        try await validateRefName(branch)
        guard !status.branches.contains(where: { $0.branch == branch }) else {
            throw GitError.message("分支 \(branch) 已存在")
        }
        let base: String
        switch kind {
        case .feature, .release: base = status.config.develop
        case .hotfix: base = status.config.master
        }
        let result = try await run(["switch", "-c", branch, base], timeout: 60)
        guard result.exitCode == 0 else { throw GitError.commandFailed(command: "git switch", code: result.exitCode, stderr: result.stderr) }
    }

    func gitFlowFinish(kind: GitFlowKind, name: String) async throws -> OperationResult {
        let status = await gitFlowStatus()
        guard status.config.initialized else { throw GitError.message("请先初始化 Git Flow") }
        guard status.clean else { return OperationResult(ok: false, message: "工作区有未提交更改，无法完成 Git Flow 分支") }
        let branch = status.config.prefix(for: kind) + name
        guard status.branches.contains(where: { $0.branch == branch }) else {
            return OperationResult(ok: false, message: "分支 \(branch) 不存在")
        }
        var output = ""
        switch kind {
        case .feature:
            let switchResult = try await run(["switch", status.config.develop], timeout: 60)
            guard switchResult.exitCode == 0 else { return OperationResult(ok: false, message: GitError.clean(switchResult.stderr), output: switchResult.stdoutText) }
            let merge = try await mergeFlowBranch(branch)
            output += merge.output
            guard merge.ok else { return merge }
            let delete = try await run(["branch", "-d", branch], timeout: 30)
            output += delete.stdoutText
            if delete.exitCode != 0 { return OperationResult(ok: false, message: GitError.clean(delete.stderr), output: output) }
        case .release, .hotfix:
            let tag = status.config.versionTagPrefix + name
            let tagCheck = try await run(["tag", "-l", tag], timeout: 20)
            if !tagCheck.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return OperationResult(ok: false, message: "标签 \(tag) 已存在")
            }
            let masterSwitch = try await run(["switch", status.config.master], timeout: 60)
            guard masterSwitch.exitCode == 0 else { return OperationResult(ok: false, message: GitError.clean(masterSwitch.stderr), output: masterSwitch.stdoutText) }
            let masterMerge = try await mergeFlowBranch(branch)
            output += masterMerge.output
            guard masterMerge.ok else { return masterMerge }
            let tagResult = try await run(["tag", "-a", tag, "-m", "Release \(name)"], timeout: 30)
            output += tagResult.stdoutText
            if tagResult.exitCode != 0 { return OperationResult(ok: false, message: GitError.clean(tagResult.stderr), output: output) }
            let developSwitch = try await run(["switch", status.config.develop], timeout: 60)
            guard developSwitch.exitCode == 0 else { return OperationResult(ok: false, message: GitError.clean(developSwitch.stderr), output: output) }
            let developMerge = try await mergeFlowBranch(branch)
            output += developMerge.output
            guard developMerge.ok else { return developMerge }
            let delete = try await run(["branch", "-d", branch], timeout: 30)
            output += delete.stdoutText
            if delete.exitCode != 0 { return OperationResult(ok: false, message: GitError.clean(delete.stderr), output: output) }
        }
        return OperationResult(ok: true, message: "Git Flow 分支已完成", output: output)
    }

    private func mergeFlowBranch(_ branch: String) async throws -> OperationResult {
        let merge = try await run(["merge", "--no-ff", branch, "-m", "Merge branch '\(branch)'"], timeout: 300)
        let output = merge.stdoutText + merge.stderr
        if merge.exitCode == 0 {
            return OperationResult(ok: true, message: "合并完成", output: output)
        }
        if output.range(of: "CONFLICT", options: .caseInsensitive) != nil || output.contains("冲突") {
            return OperationResult(ok: false, message: "合并 \(branch) 时发生冲突，请解决冲突后继续。", output: output)
        }
        return OperationResult(ok: false, message: GitError.clean(merge.stderr), output: output)
    }
}
