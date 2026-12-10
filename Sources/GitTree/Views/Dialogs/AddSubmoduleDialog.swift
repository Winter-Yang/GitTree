import SwiftUI
import GitTreeCore

struct AddSubmoduleDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var url = ""
    @State private var path = ""
    @State private var branch = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "添加子模块", subtitle: "把另一个 Git 仓库嵌入当前仓库", width: 570, height: 360) {
            VStack(alignment: .leading, spacing: 13) {
                FormTextField(label: "仓库地址", text: $url, placeholder: "https://… / git@… / /本地/路径")
                FormTextField(label: "目标路径", text: $path, placeholder: "例如 Vendor/Shared", mono: true)
                FormTextField(label: "分支", text: $branch, placeholder: "可选，默认跟随远端 HEAD", mono: true)
                Text("本地路径会使用 file 协议克隆；添加后需要提交 .gitmodules 与 gitlink。")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
                if let error { DialogErrorBanner(message: error) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                Spacer()
            }
            .padding(18)
            .disabled(busy)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: busy ? "添加中…" : "添加", disabled: busy || url.trimmingCharacters(in: .whitespaces).isEmpty || path.trimmingCharacters(in: .whitespaces).isEmpty) {
                busy = true
                error = nil
                model.lastError = nil
                Task {
                    let ok = await model.addSubmodule(url: url, path: path, branch: branch)
                    busy = false
                    if ok { model.closeDialog() } else { error = model.lastError }
                }
            }
        }
    }
}
