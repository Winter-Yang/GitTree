import SwiftUI
import GitTreeCore

struct AccountsSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var defaultAccounts: [String: String]
    @State private var host = ""
    @State private var username = ""
    @State private var password = ""
    @State private var revealPassword = false
    @State private var error: String?
    @State private var editingAccount: CredentialAccount?
    @State private var testURL = ""
    @State private var testing = false
    @State private var testMessage: String?
    @State private var testOK: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSection(title: "已保存账户") {
                if model.accounts.isEmpty {
                    Text("还没有保存 HTTPS 凭据。SSH 仓库继续使用 ~/.ssh 与 ssh-agent。")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.appSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 0) {
                        ForEach(model.accounts) { account in
                            HStack(spacing: 8) {
                                Image(systemName: "key.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color.appAccent)
                                    .frame(width: 16)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(account.host)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(Color.appText)
                                    Text(account.username)
                                        .font(AppFont.monoSmall)
                                        .foregroundStyle(Color.appTertiary)
                                }
                                Spacer()
                                Button("编辑") { beginEdit(account) }
                                    .buttonStyle(.borderless)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.appSecondary)
                                if defaultAccounts[account.host] == account.username {
                                    Text("默认")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(Color.appGreen)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.appGreen.opacity(0.1), in: Capsule())
                                } else {
                                    Button("设为默认") {
                                        defaultAccounts[account.host] = account.username
                                    }
                                    .buttonStyle(.borderless)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.appAccent)
                                }
                                Text("钥匙串")
                                    .font(.system(size: 8.5, weight: .medium))
                                    .foregroundStyle(Color.appTertiary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.appSubtle, in: Capsule())
                                Button("移除") {
                                    if defaultAccounts[account.host] == account.username {
                                        defaultAccounts.removeValue(forKey: account.host)
                                    }
                                    if editingAccount?.id == account.id { resetForm() }
                                    model.removeAccount(account)
                                }
                                .buttonStyle(.borderless)
                                .font(.system(size: 10))
                                .foregroundStyle(Color.appRed)
                            }
                            .padding(.vertical, 7)
                            if account.id != model.accounts.last?.id {
                                Rectangle().fill(Color.appBorder.opacity(0.45)).frame(height: 0.5)
                            }
                        }
                    }
                }
            }

            SettingsSection(title: editingAccount == nil ? "添加 HTTPS 账户" : "编辑 HTTPS 账户") {
                HStack(spacing: 10) {
                    SettingsField(label: "主机", text: $host, placeholder: "github.com 或 127.0.0.1:8080")
                    SettingsField(label: "用户名", text: $username, placeholder: "git 或 x-access-token")
                }
                SettingsField(label: "测试仓库 URL", text: $testURL, placeholder: "https://github.com/owner/private-repo.git（可选）")
                VStack(alignment: .leading, spacing: 5) {
                    Text("密码或访问令牌")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color.appTertiary)
                    HStack(spacing: 7) {
                        Group {
                            if revealPassword {
                                TextField("token", text: $password)
                            } else {
                                SecureField("token", text: $password)
                            }
                        }
                        .textFieldStyle(.plain)
                        .font(AppFont.monoSmall)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
                        Button {
                            revealPassword.toggle()
                        } label: {
                            Image(systemName: revealPassword ? "eye.slash" : "eye")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.appTertiary)
                        }
                        .buttonStyle(.plain)
                        .help(revealPassword ? "隐藏" : "显示")
                    }
                }
                HStack(spacing: 8) {
                    Button(editingAccount == nil ? "保存到钥匙串" : "更新账户") {
                        save()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(host.trimmingCharacters(in: .whitespaces).isEmpty ||
                              username.trimmingCharacters(in: .whitespaces).isEmpty ||
                              password.isEmpty)
                    Button(testing ? "测试中…" : "测试账户") {
                        Task { await test() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(host.trimmingCharacters(in: .whitespaces).isEmpty ||
                              username.trimmingCharacters(in: .whitespaces).isEmpty ||
                              password.isEmpty ||
                              testURL.trimmingCharacters(in: .whitespaces).isEmpty ||
                              testing)
                    if editingAccount != nil {
                        Button("取消编辑") { resetForm() }
                            .buttonStyle(.borderless)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.appSecondary)
                    }
                    Spacer()
                }
                if let error {
                    Text(error)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appOrange)
                        .lineLimit(2)
                } else if let lastError = model.lastError {
                    Text(lastError)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appOrange)
                        .lineLimit(2)
                }
                if let testMessage {
                    Text(testMessage)
                        .font(.system(size: 9.5))
                        .foregroundStyle(testOK == true ? Color.appGreen : Color.appOrange)
                        .lineLimit(2)
                }
                DialogHint(text: "凭据保存在 macOS 钥匙串，不写入 Git 配置、仓库文件、操作日志或界面。测试会用表单中的主机/用户名/密码访问输入的仓库 URL，要求 URL 与主机匹配。")
            }

            SettingsSection(title: "SSH") {
                Text("SSH 地址继续使用系统 ssh-agent 与 ~/.ssh 中的密钥；GitTree 不读取或导出私钥。")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.appSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func save() {
        error = nil
        model.lastError = nil
        if let editingAccount {
            let ok = model.updateAccount(editingAccount, host: host, username: username, password: password)
            if ok {
                if defaultAccounts[editingAccount.host] == editingAccount.username {
                    defaultAccounts.removeValue(forKey: editingAccount.host)
                    defaultAccounts[AppModel.normalizeCredentialHost(host)] = username.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                resetForm()
            } else {
                error = model.lastError
            }
            return
        }
        let ok = model.addAccount(host: host, username: username, password: password)
        if ok {
            resetForm()
        } else {
            error = model.lastError
        }
    }

    private func beginEdit(_ account: CredentialAccount) {
        editingAccount = account
        host = account.host
        username = account.username
        password = KeychainStore.password(host: account.host, username: account.username) ?? ""
        revealPassword = false
        testURL = ""
        testMessage = nil
        testOK = nil
        error = nil
    }

    private func resetForm() {
        editingAccount = nil
        host = ""
        username = ""
        password = ""
        revealPassword = false
        testURL = ""
        testMessage = nil
        testOK = nil
        error = nil
        model.lastError = nil
    }

    private func test() async {
        testing = true
        testMessage = nil
        testOK = nil
        let result = await model.testCredential(host: host, username: username, password: password, url: testURL)
        testOK = result.ok
        testMessage = result.message
        testing = false
    }
}