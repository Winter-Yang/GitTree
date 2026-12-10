import SwiftUI
import AppKit

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }

    static let appWindow = Color(light: 0xF5F5F7, dark: 0x1B1B1D)
    static let appSidebar = Color(light: 0xF1F1F3, dark: 0x1E1E21)
    static let appPanel = Color(light: 0xFFFFFF, dark: 0x232326)
    static let appTitlebar = Color(light: 0xEFEFF1, dark: 0x1C1C1F)
    static let appToolbar = Color(light: 0xF7F7F8, dark: 0x202023)
    static let appBorder = Color(light: 0xE2E2E6, dark: 0x35353A)
    static let appBorderStrong = Color(light: 0xD2D2D8, dark: 0x44444B)
    static let appText = Color(light: 0x1D1D1F, dark: 0xF0F0F3)
    static let appSecondary = Color(light: 0x6E6E76, dark: 0xA1A1AB)
    static let appTertiary = Color(light: 0x98989F, dark: 0x777780)
    static let appAccent = Color(light: 0x2F6FD0, dark: 0x4B8BF4)
    static let appAccentSoft = Color(light: 0xE7F0FC, dark: 0x20344F)
    static let appSelection = Color(light: 0xD8E7FB, dark: 0x2A3D5F)
    static let appSelectionStrong = Color(light: 0x2F6FD0, dark: 0x3B76D2)
    static let appHover = Color(light: 0xE8E8EC, dark: 0x2D2D31)
    static let appSubtle = Color(light: 0xF7F7F9, dark: 0x26262A)
    static let appGreen = Color(light: 0x1F8A4C, dark: 0x4CC38A)
    static let appRed = Color(light: 0xC63B3B, dark: 0xFF6B6B)
    static let appOrange = Color(light: 0xA96513, dark: 0xE0A24A)
    static let appPurple = Color(light: 0x7652C8, dark: 0xB193F5)
    static let appBlue = Color(light: 0x2F6FD0, dark: 0x6AA6FF)
    static let appTeal = Color(light: 0x0E7C86, dark: 0x4CC7D1)
    static let appGraphBackground = Color(light: 0xFCFCFD, dark: 0x202023)

    static let statusModified = Color(light: 0xA96513, dark: 0xE0A24A)
    static let statusAdded = Color(light: 0x1F8A4C, dark: 0x4CC38A)
    static let statusDeleted = Color(light: 0xC63B3B, dark: 0xFF6B6B)
    static let statusRenamed = Color(light: 0x7652C8, dark: 0xB193F5)
    static let statusConflict = Color(light: 0xD13438, dark: 0xFF5A5F)
    static let statusTypeChanged = Color(light: 0x0E7C86, dark: 0x4CC7D1)

    static let diffAddBackground = Color(light: 0xE8F5EC, dark: 0x153A28)
    static let diffDeleteBackground = Color(light: 0xFDECEC, dark: 0x3A1C1E)
    static let diffAddGutter = Color(light: 0xCDEBD6, dark: 0x1D4B34)
    static let diffDeleteGutter = Color(light: 0xF6D4D4, dark: 0x4C2528)
    static let diffHunkBackground = Color(light: 0xF1F3F7, dark: 0x28292E)
    static let diffHunkText = Color(light: 0x5C6470, dark: 0x9CA3AF)
    static let codeBackground = Color(light: 0xFFFFFF, dark: 0x232326)
    static let codeGutterText = Color(light: 0xA0A4AC, dark: 0x6B6B75)
}

enum AppFont {
    static let base = Font.system(size: 13)
    static let small = Font.system(size: 11.5)
    static let tiny = Font.system(size: 10.5)
    static let medium = Font.system(size: 13, weight: .medium)
    static let semibold = Font.system(size: 13, weight: .semibold)
    static let heading = Font.system(size: 15, weight: .semibold)
    static let title = Font.system(size: 20, weight: .semibold)
    static let mono = Font.system(size: 11.5, design: .monospaced)
    static let monoSmall = Font.system(size: 10.5, design: .monospaced)
}

enum AppMetrics {
    static let titlebarHeight: CGFloat = 52
    static let toolbarHeight: CGFloat = 44
    static let statusbarHeight: CGFloat = 26
    static let sidebarWidth: CGFloat = 242
    static let commitPanelWidth: CGFloat = 286
    static let detailPanelWidth: CGFloat = 312
    static let rowHeight: CGFloat = 30
    static let cornerRadius: CGFloat = 6
}

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
    }
}

struct WindowDragView: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView {
        DragView()
    }

    func updateNSView(_ nsView: DragView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

struct HoverBackground: ViewModifier {
    @State private var hovering = false
    var color: Color = .appHover
    var cornerRadius: CGFloat = 5

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(hovering ? color : Color.clear)
            )
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverBackground(_ color: Color = .appHover, cornerRadius: CGFloat = 5) -> some View {
        modifier(HoverBackground(color: color, cornerRadius: cornerRadius))
    }
}