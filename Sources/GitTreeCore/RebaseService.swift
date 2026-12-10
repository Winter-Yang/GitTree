import Foundation

public extension GitRepository {
    func rebaseCandidates(base: String?) async throws -> [CommitSummary] {
        var args = ["log", "-z", "--reverse", "--date-order", "--format=\(GitRepository.logFormat)"]
        if let base, !base.isEmpty {
            args.append("\(base)..HEAD")
        } else {
            args.append("HEAD")
        }
        let result = try await run(args)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git log", code: result.exitCode, stderr: result.stderr)
        }
        return GitParser.parseLog(result.stdout, remoteNames: [])
    }

    func isAncestor(_ commit: String, of revision: String = "HEAD") async -> Bool {
        guard let result = try? await run(["merge-base", "--is-ancestor", commit, revision]) else { return false }
        return result.exitCode == 0
    }

    func prepareInteractiveRebase(from commit: String) async throws -> RebasePreparation {
        guard await isAncestor(commit) else {
            throw GitError.message("只能对当前 HEAD 的历史提交进行交互式变基")
        }
        let parentResult = try await run(["rev-parse", "--verify", "\(commit)^"])
        let base: String?
        if parentResult.exitCode == 0 {
            base = parentResult.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            base = nil
        }
        let commits = try await rebaseCandidates(base: base)
        guard commits.contains(where: { $0.hash == commit }) else {
            throw GitError.message("无法定位该提交的变基范围")
        }
        var baseLabel = "根提交"
        if let base, !base.isEmpty {
            if let subjectResult = try? await run(["show", "-s", "--format=%s", base]), subjectResult.exitCode == 0 {
                baseLabel = "\(String(base.prefix(8))) · \(subjectResult.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines))"
            } else {
                baseLabel = String(base.prefix(8))
            }
        }
        return RebasePreparation(base: base, baseLabel: baseLabel, commits: commits)
    }

    func interactiveRebase(
        base: String?,
        items: [RebaseTodoItem],
        autostash: Bool
    ) async throws -> OperationResult {
        guard !items.isEmpty else { throw GitError.message("没有可执行的变基步骤") }
        guard items.contains(where: { $0.action != .drop }) else {
            throw GitError.message("不能删除全部提交")
        }
        var seenKept = false
        for item in items {
            switch item.action {
            case .squash, .fixup:
                guard seenKept else { throw GitError.message("第一个保留的提交不能是 squash 或 fixup") }
            case .pick, .reword:
                seenKept = true
                if item.action == .reword && (item.newMessage ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw GitError.message("修改说明不能为空")
                }
            case .drop:
                break
            }
        }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeRebase-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }

        let planURL = temporary.appendingPathComponent("todo")
        var planLines: [String] = []
        for (index, item) in items.enumerated() {
            let subject = item.subject.replacingOccurrences(of: "\n", with: " ")
            switch item.action {
            case .reword:
                planLines.append("pick \(item.hash) \(subject)")
                let message = (item.newMessage ?? item.subject).trimmingCharacters(in: .whitespacesAndNewlines)
                let messageURL = temporary.appendingPathComponent("reword-\(index).txt")
                try message.write(to: messageURL, atomically: true, encoding: .utf8)
                let quoted = messageURL.path.replacingOccurrences(of: "'", with: "'\\''")
                planLines.append("exec git commit --amend --allow-empty --no-verify -F '\(quoted)'")
            case .pick, .squash, .fixup, .drop:
                planLines.append("\(item.action.command) \(item.hash) \(subject)")
            }
        }
        let plan = planLines.joined(separator: "\n") + "\n"
        try plan.write(to: planURL, atomically: true, encoding: .utf8)

        let editorURL = temporary.appendingPathComponent("sequence-editor.sh")
        let quotedPlan = planURL.path.replacingOccurrences(of: "'", with: "'\\''")
        let script = "#!/bin/sh\ncp '" + quotedPlan + "' \"$1\"\n"
        try script.write(to: editorURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: editorURL.path)

        var args = ["rebase", "-i"]
        if autostash { args.append("--autostash") }
        if let base, !base.isEmpty {
            args.append(base)
        } else {
            args.append("--root")
        }
        let result = try await run(
            args,
            environment: ["GIT_SEQUENCE_EDITOR": editorURL.path, "GIT_EDITOR": "true"],
            timeout: 15 * 60
        )
        let output = result.stdoutText + result.stderr
        if result.exitCode == 0 {
            return OperationResult(ok: true, message: "变基完成", output: output)
        }
        var message = GitError.clean(result.stderr).isEmpty ? output : GitError.clean(result.stderr)
        if output.range(of: "CONFLICT", options: .caseInsensitive) != nil ||
            output.range(of: "could not apply", options: .caseInsensitive) != nil {
            message = "变基因冲突而暂停。解决冲突后继续或中止。"
        }
        return OperationResult(ok: false, message: message, output: output)
    }
}