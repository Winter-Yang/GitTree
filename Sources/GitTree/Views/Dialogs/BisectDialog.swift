import SwiftUI
import AppKit
import GitTreeCore

struct BisectDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var bad = "HEAD"
    @State private var good = "HEAD~1"
    @State private var loading = true

    var body: some View {
        DialogWindow(title: "Bisect", subtitle: "二分定位引入问题的提交", width: 720, height: 600) {
            Group {
                if loading && model.bisectStatus == nil {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let status = model.bisectStatus, status.active {
                    activeView(status)
                } else {
                    setupView
                }
            }
        } footer: {
            if model.bisectStatus?.active == true {
                Button("重置 Bisect") { Task { await model.resetBisect() } }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
        .task {
            await model.loadBisectStatus()
            loading = false
        }
    }

    private var setupView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.appAccent)
                    .frame(width: 28, height: 28)
                    .background(Color.appAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text("开始二分查找")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("在当前提交构建或测试，标记 good/bad，直到 Git 定位首个坏提交")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appSecondary)
                }
            }
            FormTextField(label: "Bad 提交", text: $bad, placeholder: "已知有问题的提交，默认 HEAD", mono: true)
            FormTextField(label: "Good 提交", text: $good, placeholder: "已知正常的提交，例如 HEAD~20", mono: true)
            HStack(spacing: 8) {
                Button("Bad = 选中提交") {
                    if let hash = model.selectedCommitHash { bad = hash }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button("Good = 选中提交") {
                    if let hash = model.selectedCommitHash { good = hash }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Spacer()
            }
            if let status = model.bisectStatus, !status.clean {
                Text("工作区有未提交更改，请先提交或贮藏。")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appOrange)
            }
            if let error = model.lastError {
                DialogErrorBanner(message: error)
            }
            Button("开始 Bisect") {
                model.lastError = nil
                Task { await model.startBisect(bad: bad, good: good) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(bad.trimmingCharacters(in: .whitespaces).isEmpty || good.trimmingCharacters(in: .whitespaces).isEmpty || model.bisectStatus?.clean == false)
            Text("Bisect 会检出中间提交，工作区必须干净。找到首个坏提交后，用“重置 Bisect”回到原分支。")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.appTertiary)
            Spacer()
        }
        .padding(20)
    }

    private func activeView(_ status: BisectStatus) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.appAccent)
                    .frame(width: 28, height: 28)
                    .background(Color.appAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.firstBad == nil ? "Bisect 进行中" : "已定位首个坏提交")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("\(status.currentHash.map { String($0.prefix(8)) } ?? "—") · \(status.currentSubject ?? "")")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appSecondary)
                        .lineLimit(1)
                }
                Spacer()
                if let steps = model.bisectStepsLeft {
                    Text("约 \(steps) 步")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 54)
            Rectangle().fill(Color.appBorder).frame(height: 0.7)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let firstBad = status.firstBad {
                        HStack(spacing: 7) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Color.appRed)
                            Text("首个坏提交：")
                                .font(.system(size: 11.5))
                            Text(String(firstBad.prefix(12)))
                                .font(AppFont.monoSmall)
                                .textSelection(.enabled)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.appRed.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                    if status.firstBad == nil {
                        Text("在当前检出的提交上运行构建或测试，然后标记结果：")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.appSecondary)
                        HStack(spacing: 8) {
                            Button("这个提交是好的") { Task { await model.markBisect(good: true) } }
                                .buttonStyle(.borderedProminent)
                                .tint(Color.appGreen)
                                .controlSize(.small)
                            Button("这个提交是坏的") { Task { await model.markBisect(good: false) } }
                                .buttonStyle(.borderedProminent)
                                .tint(Color.appRed)
                                .controlSize(.small)
                            Button("跳过") { Task { await model.skipBisect() } }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            Spacer()
                        }
                    }
                    if !status.log.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Bisect 日志")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.appSecondary)
                            Text(status.log)
                                .font(AppFont.monoSmall)
                                .foregroundStyle(Color.appSecondary)
                                .textSelection(.enabled)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 5))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))
                        }
                    }
                    if let error = model.lastError {
                        DialogErrorBanner(message: error)
                    }
                    Text("提示：随时可以构建、运行测试或切换文件检查；Bisect 只负责检出候选提交。完成后务必重置。")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                }
                .padding(14)
            }
        }
    }
}