import SwiftUI
import AppKit
import GitTreeCore

struct WindowConfigurator: NSViewRepresentable {
    var onActive: (() -> Void)? = nil
    var savesFrame: Bool = true

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            context.coordinator.configure(window, onActive: onActive, savesFrame: savesFrame)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = nsView.window else { return }
            context.coordinator.configure(window, onActive: onActive, savesFrame: savesFrame)
        }
    }

    final class Coordinator {
        private weak var window: NSWindow?
        private var observers: [NSObjectProtocol] = []
        private var saveTask: Task<Void, Never>?
        private var configured = false
        private var savesFrame = true

        deinit {
            observers.forEach { NotificationCenter.default.removeObserver($0) }
        }

        func configure(_ window: NSWindow, onActive: (() -> Void)?, savesFrame: Bool) {
            guard !configured || self.window !== window else { return }
            configured = true
            self.window = window
            self.savesFrame = savesFrame
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = false
            window.minSize = NSSize(width: 1100, height: 680)
            window.backgroundColor = NSColor(hex: 0x1B1B1D)
            DispatchQueue.main.async { [weak window] in
                guard let window else { return }
                if window.isMiniaturized { window.deminiaturize(nil) }
                window.makeKeyAndOrderFront(nil)
            }

            let state = StateStore.shared.state
            if savesFrame, state.settings.restoreWindow, let frame = state.windowFrame {
                let proposed = NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
                if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(proposed) }) {
                    window.setFrame(proposed, display: true)
                }
            } else {
                window.center()
            }

            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers = [
                NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { _ in
                    onActive?()
                },
                NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self] _ in self?.scheduleSave() },
                NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in self?.scheduleSave() },
                NotificationCenter.default.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in self?.save() },
                NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in self?.scheduleSave() }
            ]
        }

        private func scheduleSave() {
            saveTask?.cancel()
            saveTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { return }
                self?.save()
            }
        }

        private func save() {
            guard savesFrame, let window else { return }
            let frame = window.frame
            StateStore.shared.mutate { state in
                state.windowFrame = WindowFrame(
                    x: frame.origin.x,
                    y: frame.origin.y,
                    width: frame.width,
                    height: frame.height,
                    maximized: window.isZoomed
                )
            }
        }
    }
}