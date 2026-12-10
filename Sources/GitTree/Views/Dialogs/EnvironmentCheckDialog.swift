import SwiftUI
import GitTreeCore

enum EnvironmentCheckStatus {
    case ok
    case warning
    case error
    case info
}

enum EnvironmentCheckAction {
    case gitSettings
    case generalSettings
    case accountSettings

    var title: String {
        switch self {
        case .gitSettings: return "Git 设置"
        case .generalSettings: return "身份设置"
        case .accountSettings: return "账户设置"
        }
    }
}

struct EnvironmentCheckItem: Identifiable {
    var id: String
    var title: String
    var detail: String
    var status: EnvironmentCheckStatus
    var action: EnvironmentCheckAction?
}

struct EnvironmentCheckDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var items: [EnvironmentCheckItem] = []
    @State private var loading = true

    var body: some View {
        DialogWindow(title: "环境检查", subtitle: "首次使用前确认 Git、身份与凭据配置", width: 660, height: 470) {
            if loading {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: icon(for: item.status))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(color(for: item.status))
                                    .frame(width: 20, height: 20)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(Color.appText)
                                    Text(item.detail)
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.appSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer()
                                if let action = item.action {
                                    Button(action.title) { open(action) }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Color.appBorder.opacity(0.45)).frame(height: 0.5).padding(.leading, 48)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        } footer: {
            Button("重新检测") { Task { await reload() } }
                .buttonStyle(.bordered)
                .controlSize(.small)
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
        .task { await reload() }
    }

    private func reload() async {
        loading = true
        items = await model.environmentChecks()
        loading = false
    }

    private func open(_ action: EnvironmentCheckAction) {
        switch action {
        case .gitSettings: model.openDialog(.appSettings(.git))
        case .generalSettings: model.openDialog(.appSettings(.general))
        case .accountSettings: model.openDialog(.appSettings(.accounts))
        }
    }

    private func icon(for status: EnvironmentCheckStatus) -> String {
        switch status {
        case .ok: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        case .info: return "info.circle.fill"
        }
    }

    private func color(for status: EnvironmentCheckStatus) -> Color {
        switch status {
        case .ok: return .appGreen
        case .warning: return .appOrange
        case .error: return .appRed
        case .info: return .appAccent
        }
    }
}
