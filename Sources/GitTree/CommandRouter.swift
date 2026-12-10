import SwiftUI
import Combine

@MainActor
final class CommandRouter: ObservableObject {
    static let shared = CommandRouter()

    @Published private(set) var model: AppModel
    private var cancellable: AnyCancellable?

    private init() {
        model = AppModel()
        observe()
    }

    func activate(_ model: AppModel) {
        guard model !== self.model else {
            model.refreshSharedState()
            return
        }
        self.model = model
        observe()
        model.refreshSharedState()
    }

    private func observe() {
        cancellable = model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
    }
}