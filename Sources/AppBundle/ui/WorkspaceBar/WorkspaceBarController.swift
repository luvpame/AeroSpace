import AppKit
import Common
import SwiftUI

private let margin: CGFloat = 8

@MainActor
final class WorkspaceBarController {
    static let shared: WorkspaceBarController = WorkspaceBarController()

    private let panel: WorkspaceBarPanel = WorkspaceBarPanel()
    private var iconCache: [String: NSImage] = [:]

    private init() {}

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
        let hostingView = NSHostingView(rootView: WorkspaceBarView(items: items, height: height) { name in
            guard let token: RunSessionGuard = .isServerEnabled else { return }
            Task.startUnstructured {
                try await runLightSession(.workspaceBar, token) {
                    _ = Workspace.get(byName: name).focusWorkspace()
                }
            }
        })
        hostingView.frame = NSRect(origin: .zero, size: hostingView.fittingSize)
        panel.contentView = hostingView
        let size = hostingView.fittingSize
        let monitor = mainMonitorInfo
        let x = (monitor.width - size.width) / 2
        let y = switch bar.position {
            case .top: monitor.height - monitor.visibleRect.minY - margin - size.height
            case .bottom: monitor.height - monitor.visibleRect.maxY + margin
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
                    ForEach(0 ..< item.icons.count, id: \.self) { index in
                        Image(nsImage: item.icons[index])
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: iconSize, height: iconSize)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: height - 8)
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
    }
}
