import AppKit

enum Snapshotter {
    static func captureMainWindow(to path: String) {
        for window in NSApp.windows where window.isMiniaturized {
            window.deminiaturize(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        let attachedSheet = NSApp.keyWindow?.attachedSheet
            ?? NSApp.windows.first(where: { $0.isVisible && $0.isSheet })
        guard let window = attachedSheet ?? NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) ?? NSApp.mainWindow else {
            NSLog("GitTree snapshot: no visible window")
            return
        }
        guard let view = window.contentView else {
            NSLog("GitTree snapshot: no content view")
            return
        }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            NSLog("GitTree snapshot: no bitmap rep")
            return
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            NSLog("GitTree snapshot: no PNG data")
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: URL(fileURLWithPath: path).deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: URL(fileURLWithPath: path))
            NSLog("GitTree snapshot written to \(path) (\(data.count) bytes, \(rep.pixelsWide)x\(rep.pixelsHigh))")
            if ProcessInfo.processInfo.arguments.contains("--snapshot-and-exit") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    NSApp.terminate(nil)
                }
            }
        } catch {
            NSLog("GitTree snapshot failed: \(error)")
        }
    }
}