import SwiftUI
import GitTreeCore

struct ShelfCreateDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var title = ""
    @State private var message = ""
    @State private var includeUntracked = true
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "搁置当前更改", subtitle: "把未提交更改保存到 Shelf，稍后再恢复", width: 570, height: 360) {
            VStack(alignment: .leading, spacing: 14) {
                FormTextField(label: "名称", text: $title, placeholder: "可选，默认使用分支和时间")
                HStack(alignment: .top, spacing: 10) {
                    FormLabel(text: "说明")
                    TextEditor(text: $message)
                        .font(.system(size: 12))
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .frame(height: 88)
                        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
                }
                DialogCheckbox(title: "包含未跟踪文件", isOn: $includeUntracked)
                HStack(spacing: 5) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 10)).foregroundStyle(Color.appTertiary)
                    Text("将搁置 \(model.allFilesCount) 个文件的更改，工作区会恢复干净。")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                }
                if let error { DialogErrorBanner(message: error) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                Spacer()
            }
            .padding(18)
            .disabled(busy)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: busy ? "搁置中…" : "搁置", disabled: busy || model.allFilesCount == 0) {
                busy = true
                error = nil
                model.lastError = nil
                Task {
                    let ok = await model.shelveChanges(title: title, message: message, includeUntracked: includeUntracked)
                    busy = false
                    if ok { model.closeDialog() } else { error = model.lastError }
                }
            }
        }
    }
}
