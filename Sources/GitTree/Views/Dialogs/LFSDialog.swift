import SwiftUI
import AppKit
import GitTreeCore

struct LFSDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var pattern = ""
    @State private var lockPath = ""
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "Git LFS", subtitle: "大文件对象、追踪规则与本地缓存", width: 820, height: 620) {
            Group {
                if let status = model.lfsStatus {
                    if status.installed {
                        installedContent(status)
                    } else {
                        missingContent
                    }
                } else if model.lfsLoading {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    missingContent
                }
            }
        } footer: {
            if let status = model.lfsStatus, status.installed, status.initialized {
                Button("抓取对象") { Task { await model.fetchLFSObjects() } }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("清理缓存…") { Task { await model.pruneLFSObjects() } }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .foregroundStyle(Color.appRed)
            }
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
            if let status = model.lfsStatus, status.installed, status.initialized {
                DialogPrimaryButton(title: model.lfsLoading ? "处理中…" : "拉取对象", disabled: model.lfsLoading) {
                    Task { await model.pullLFSObjects() }
                }
            }
        }
        .onAppear {
            Task { await model.loadLFSStatus() }
        }
    }

    private var missingContent: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.up.arrow.down.square")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Color.appTertiary)
            Text("未检测到 Git LFS")
                .font(.system(size: 13, weight: .semibold))
            Text("需要安装 git-lfs 可执行文件。Homebrew 安装方式：")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appSecondary)
            Text("brew install git-lfs")
                .font(AppFont.monoSmall)
                .foregroundStyle(Color.appText)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                .textSelection(.enabled)
            HStack(spacing: 8) {
                Button("重新检测") { Task { await model.loadLFSStatus() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button("打开 Git LFS 官网") { model.openURL("https://git-lfs.com") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Text("GitTree 会优先查找 /opt/homebrew/bin 与 /usr/local/bin。")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(30)
    }

    private func installedContent(_ status: LFSStatus) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "arrow.up.arrow.down.square")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.appAccent)
                    .frame(width: 26, height: 26)
                    .background(Color.appAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Git LFS")
                        .font(.system(size: 12.5, weight: .semibold))
                    HStack(spacing: 6) {
                        Text(status.version ?? "未知版本")
                            .font(AppFont.monoSmall)
                            .foregroundStyle(Color.appSecondary)
                        Text("·").foregroundStyle(Color.appTertiary)
                        if status.initialized {
                            Text("已初始化")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(Color.appGreen)
                        } else {
                            Text("未初始化")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(Color.appOrange)
                        }
                    }
                }
                Spacer()
                if !status.initialized {
                    Button("初始化 Git LFS") { Task { await model.installLFS() } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                Button {
                    Task { await model.loadLFSStatus() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appSecondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("刷新")
                .accessibilityLabel("刷新 Git LFS")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Rectangle().fill(Color.appBorder).frame(height: 0.7)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    patternSection(status)
                    fileSection(status)
                    lockSection(status)
                    if let operation = model.status?.operation {
                        DialogErrorBanner(message: "当前有 \(operation.type.title) 操作进行中。")
                    } else if let error {
                        DialogErrorBanner(message: error)
                    } else if let lastError = model.lastError {
                        DialogErrorBanner(message: lastError)
                    }
                }
                .padding(16)
            }
        }
    }

    private func patternSection(_ status: LFSStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("追踪模式")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.appText)
                Text("\(status.patterns.count)")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
                Spacer()
            }
            HStack(spacing: 6) {
                TextField("例如 *.psd 或 Assets/**", text: $pattern)
                    .textFieldStyle(.plain)
                    .font(AppFont.monoSmall)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
                Button("追踪") {
                    let value = pattern
                    pattern = ""
                    Task { await model.trackLFSPattern(value) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!status.initialized || pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !status.initialized {
                Text("先初始化 Git LFS 后才能追踪新文件。")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appOrange)
            }
            if status.patterns.isEmpty && status.excludedPatterns.isEmpty {
                Text("还没有追踪模式。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(status.patterns) { item in
                        patternRow(item, excluded: false)
                    }
                    ForEach(status.excludedPatterns) { item in
                        patternRow(item, excluded: true)
                    }
                }
                .background(Color.appSubtle.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder.opacity(0.7), lineWidth: 0.7))
            }
            Text("规则写入 .gitattributes；需要提交该文件后团队成员才会共享。")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
        }
    }

    private func patternRow(_ item: LFSPattern, excluded: Bool) -> some View {
        HStack(spacing: 7) {
            Image(systemName: excluded ? "minus.circle" : "checkmark.circle")
                .font(.system(size: 9.5))
                .foregroundStyle(excluded ? Color.appOrange : Color.appGreen)
            Text(item.pattern)
                .font(AppFont.monoSmall)
                .foregroundStyle(Color.appText)
            Text(item.source)
                .font(.system(size: 9))
                .foregroundStyle(Color.appTertiary)
            Spacer()
            Button("取消追踪") {
                Task { await model.untrackLFSPattern(item.pattern) }
            }
            .buttonStyle(.borderless)
            .font(.system(size: 9.5))
            .foregroundStyle(Color.appSecondary)
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.appBorder.opacity(0.4)).frame(height: 0.5)
        }
    }

    private func lockSection(_ status: LFSStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "lock")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appSecondary)
                Text("锁定")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.appText)
                Text("\(model.lfsLocks.count)")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
                Spacer()
            }
            HStack(spacing: 6) {
                TextField("要锁定的文件路径，例如 design.psd", text: $lockPath)
                    .textFieldStyle(.plain)
                    .font(AppFont.monoSmall)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
                Button("锁定") {
                    let value = lockPath
                    lockPath = ""
                    Task { await model.lockLFS(path: value) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!status.initialized || lockPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let lockError = model.lfsLockError {
                Text(lockError)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appOrange)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.lfsLocks.isEmpty {
                Text("没有锁定的文件。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
                    .padding(.vertical, 3)
            } else {
                VStack(spacing: 0) {
                    ForEach(model.lfsLocks) { lock in
                        HStack(spacing: 7) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 8.5))
                                .foregroundStyle(Color.appOrange)
                            Text(lock.path)
                                .font(AppFont.monoSmall)
                                .foregroundStyle(Color.appText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if !lock.owner.isEmpty {
                                Text(lock.owner)
                                    .font(.system(size: 9))
                                    .foregroundStyle(Color.appTertiary)
                            }
                            Spacer()
                            Button("解锁") { unlock(lock, force: false) }
                                .buttonStyle(.borderless)
                                .font(.system(size: 9.5))
                                .foregroundStyle(Color.appSecondary)
                            Menu {
                                Button("解锁") { unlock(lock, force: false) }
                                Button("强制解锁…", role: .destructive) { unlock(lock, force: true) }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Color.appTertiary)
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .accessibilityLabel("锁定操作")
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 30)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Color.appBorder.opacity(0.4)).frame(height: 0.5)
                        }
                    }
                }
                .background(Color.appSubtle.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder.opacity(0.7), lineWidth: 0.7))
            }
            Text("锁定需要远端 Git LFS 支持；强制解锁可移除他人的锁定。")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
        }
    }

    private func unlock(_ lock: LFSLock, force: Bool) {
        if force {
            let alert = NSAlert()
            alert.messageText = "强制解锁 \(lock.path)？"
            alert.informativeText = "会移除该文件的 LFS 锁定，可能影响其他协作者。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "强制解锁")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        Task { await model.unlockLFS(lock, force: force) }
    }

    private func fileSection(_ status: LFSStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("LFS 文件")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.appText)
                Text("\(status.files.count)")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.appTertiary)
                Spacer()
            }
            if !status.initialized {
                Text("初始化后这里会显示仓库中的 LFS 文件。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
                    .padding(.vertical, 6)
            } else if status.files.isEmpty {
                Text("没有 LFS 文件。已追踪的文件在提交后会出现在这里。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
                    .padding(.vertical, 6)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(status.files) { file in
                            HStack(spacing: 7) {
                                Image(systemName: "doc.badge.gearshape")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.appPurple)
                                    .frame(width: 14)
                                Text(file.path)
                                    .font(AppFont.monoSmall)
                                    .foregroundStyle(Color.appText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(file.size)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.appTertiary)
                                Text(file.oid.prefix(8))
                                    .font(AppFont.monoSmall)
                                    .foregroundStyle(Color.appTertiary)
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Color.appBorder.opacity(0.4)).frame(height: 0.5)
                            }
                        }
                    }
                }
                .frame(maxHeight: 210)
                .background(Color.appSubtle.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder.opacity(0.7), lineWidth: 0.7))
            }
        }
    }
}