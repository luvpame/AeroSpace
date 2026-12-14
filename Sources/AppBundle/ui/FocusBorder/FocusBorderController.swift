import AppKit
import Common

@MainActor
final class FocusBorderController {
    static let shared: FocusBorderController = FocusBorderController()

    private let panel: FocusBorderPanel = FocusBorderPanel()
    private let borderView: FocusBorderView = FocusBorderView()

    private init() {
        panel.contentView = borderView
    }

    func refresh() async {
        let border = config.border
        guard border.enable, TrayMenuModel.shared.isEnabled,
              let window = globalFocus.windowOrNil as? MacWindow,
              !window.isFullscreen,
              window.windowParentCases?.kind != .macosFullscreenWindowsContainer
        else {
            panel.close()
            return
        }
        guard let rect = try? await window.getAxRect(.nonCancellable) else {
            panel.close()
            return
        }
        guard let color = parseHexColorOrNil(border.color) else {
            panel.close()
            return
        }
        let width = CGFloat(border.width)
        borderView.borderColor = color
        borderView.borderWidth = width
        borderView.cornerRadius = CGFloat(border.cornerRadius)
        borderView.needsDisplay = true
        // AX coordinates are top-left origin. Expand the rect outwards, so the stroke wraps the window
        let height = rect.height + width * 2
        let panelFrame = NSRect(
            x: rect.topLeftX - width,
            y: mainMonitorInfo.height - (rect.topLeftY - width) - height,
            width: rect.width + width * 2,
            height: height,
        )
        panel.setFrame(panelFrame, display: true)
        panel.orderFrontRegardless()
    }
}

final class FocusBorderPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false,
        )
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.isMovableByWindowBackground = false
        self.alphaValue = 1
        self.hasShadow = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.ignoresMouseEvents = true
    }
}

final class FocusBorderView: NSView {
    var borderColor: NSColor = .clear
    var borderWidth: CGFloat = 0
    var cornerRadius: CGFloat = 0

    override func draw(_: NSRect) {
        let inset = borderWidth / 2
        let rect = bounds.insetBy(dx: inset, dy: inset)
        // Concentric rounding. The panel frame is expanded outwards by borderWidth, and the
        // stroke centerline sits borderWidth/2 further inward, exactly on the window edge.
        // cornerRadius is meant as the window's own radius, so the centerline that hugs it
        // needs cornerRadius + half the stroke width for the inner edge to follow the window corner
        let radius = cornerRadius + borderWidth / 2
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        path.lineWidth = borderWidth
        borderColor.setStroke()
        path.stroke()
    }
}

/// Parses hex colors. Accepts optional 0x or # prefix, AARRGGBB (8 digits) or RRGGBB (6 digits, opaque)
private func parseHexColorOrNil(_ string: String) -> NSColor? {
    var hex = string
    if hex.hasPrefix("0x") { hex = String(hex.dropFirst(2)) }
    if hex.hasPrefix("#") { hex = String(hex.dropFirst()) }
    guard let value = UInt32(hex, radix: 16) else { return nil }
    switch hex.count {
        case 8: // AARRGGBB
            return NSColor(
                srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: CGFloat((value >> 24) & 0xFF) / 255,
            )
        case 6: // RRGGBB, opaque
            return NSColor(
                srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1,
            )
        default: return nil
    }
}
