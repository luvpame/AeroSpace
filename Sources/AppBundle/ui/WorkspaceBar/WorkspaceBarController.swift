import AppKit
import Common
import SwiftUI

private let margin: CGFloat = 8

@MainActor
final class WorkspaceBarController {
    static let shared: WorkspaceBarController = WorkspaceBarController()

    private let panel: WorkspaceBarPanel = WorkspaceBarPanel()
    private let container: NSView = NSView()
    private var hostingView: NSHostingView<WorkspaceBarView>?
    private var iconCache: [String: NSImage] = [:]

    private init() {
        // The hosting view must not be the window's direct contentView and must not participate
        // in Auto Layout. Resizing it changes its intrinsic size, which re-invalidates window
        // constraints and crashes AppKit with an update-constraints feedback loop.
        panel.contentView = container
    }

    func refresh() {
        let bar = config.workspaceBar
        guard bar.enable, TrayMenuModel.shared.isEnabled else {
            panel.close()
            return
        }
        let focus = globalFocus
        let items: [WorkspaceBarItem] = Workspace.all.map { workspace in
            var bundleIds: [String] = []
            for window in workspace.allLeafWindowsRecursive {
                if let bundleId = window.app.rawAppBundleId, !bundleIds.contains(bundleId) {
                    bundleIds.append(bundleId)
                }
            }
            return WorkspaceBarItem(
                name: workspace.name,
                isFocused: workspace == focus.workspace,
                isEffectivelyEmpty: workspace.isEffectivelyEmpty,
                icons: bar.showAppIcons ? bundleIds.map { iconOrNil(bundleId: $0) ?? fallbackIcon() } : [],
            )
        }
        let height = CGFloat(bar.height)
        let view = WorkspaceBarView(items: items, height: height) { name in
            guard let token: RunSessionGuard = .isServerEnabled else { return }
            Task.startUnstructured {
                try await runLightSession(.workspaceBar, token) {
                    _ = Workspace.get(byName: name).focusWorkspace()
                }
            }
        }
        if let hostingView {
            hostingView.rootView = view
        } else {
            let hostingView = NSHostingView(rootView: view)
            self.hostingView = hostingView
            container.addSubview(hostingView)
        }
        guard let hostingView else { return }
        // Round up fractional sizes. Anything else can oscillate by a fraction of a point
        // between the fitting size and the rendered size
        let fitting = hostingView.fittingSize
        let size = NSSize(width: ceil(fitting.width), height: ceil(fitting.height))
        hostingView.frame = NSRect(origin: .zero, size: size)
        container.frame = NSRect(origin: .zero, size: size)
        // NSScreen frames are in AppKit coordinates (bottom-left origin) already.
        // visibleFrame excludes the menu bar and the dock, which is exactly what we want
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let x = visible.midX - size.width / 2
        let y = switch bar.position {
            case .top: visible.maxY - margin - size.height
            case .bottom: visible.minY + margin
        }
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    private func iconOrNil(bundleId: String) -> NSImage? {
        if let cached = iconCache[bundleId] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        iconCache[bundleId] = icon
        return icon
    }
}

private func fallbackIcon() -> NSImage {
    NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
}

final class WorkspaceBarPanel: NSPanel {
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
        self.ignoresMouseEvents = false
    }
}

struct WorkspaceBarItem {
    let name: String
    let isFocused: Bool
    let isEffectivelyEmpty: Bool
    let icons: [NSImage]
}

struct WorkspaceBarView: View {
    let items: [WorkspaceBarItem]
    let height: CGFloat
    let onSelect: (String) -> Void

    private var iconSize: CGFloat { height - 14 }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.name) { item in
                HStack(spacing: 4) {
                    Text(item.name)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(item.isEffectivelyEmpty ? .secondary : .primary)
                        .fixedSize()
                    ForEach(0 ..< item.icons.count, id: \.self) { index in
                        Image(nsImage: item.icons[index])
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: iconSize, height: iconSize)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: height - 8)
                .fixedSize(horizontal: true, vertical: false)
                .background(
                    Capsule()
                        .fill(item.isFocused ? Color.accentColor.opacity(0.5) : Color.gray.opacity(0.3)),
                )
                .contentShape(Capsule())
                .onTapGesture {
                    onSelect(item.name)
                }
            }
        }
        .padding(4)
        .background(
            Capsule()
                .fill(Color.gray.opacity(0.8)),
        )
        .frame(height: height)
        .fixedSize(horizontal: true, vertical: false)
    }
}
