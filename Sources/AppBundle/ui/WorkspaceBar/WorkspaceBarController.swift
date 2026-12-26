import AppKit
import Common
import SwiftUI

let workspaceBarMargin: CGFloat = 8

/// One bar panel per monitor
@MainActor
private final class WorkspaceBarPanelBundle {
    let panel: WorkspaceBarPanel = WorkspaceBarPanel()
    let container: NSView = NSView()
    var hostingView: NSHostingView<WorkspaceBarView>?

    init() {
        // The hosting view must not be the window's direct contentView and must not participate
        // in Auto Layout. Resizing it changes its intrinsic size, which re-invalidates window
        // constraints and crashes AppKit with an update-constraints feedback loop.
        panel.contentView = container
    }
}

@MainActor
final class WorkspaceBarController {
    static let shared: WorkspaceBarController = WorkspaceBarController()

    private var bundles: [Int: WorkspaceBarPanelBundle] = [:] // keyed by the index in NSScreen.screens
    private var iconCache: [String: NSImage] = [:]

    private init() {}

    func refresh() {
        let bar = config.workspaceBar
        let screens = NSScreen.screens
        guard bar.enable, TrayMenuModel.shared.isEnabled, !screens.isEmpty else {
            for (_, bundle) in bundles { bundle.panel.close() }
            return
        }
        // Garbage collect panels of disconnected monitors
        for index in bundles.keys where index >= screens.count {
            bundles[index]?.panel.close()
            bundles[index] = nil
        }
        let focus = globalFocus
        // When the focused window is macOS native fullscreen, its space covers the whole monitor.
        // The window stays bound to its workspace's fullscreen container, so the workspace
        // tells us which monitor the fullscreen space belongs to
        let nativeFullscreenWorkspaceName: String? = {
            guard bar.hideInNativeFullscreen, let window = focus.windowOrNil,
                  window.parent is MacosFullscreenWindowsContainer
            else { return nil }
            return window.nodeWorkspace?.name
        }()
        let height = CGFloat(bar.height)
        let vertical = bar.position == .left || bar.position == .right
        for (index, screen) in screens.enumerated() {
            // monitorAppKitNsScreenScreensId is the 1-based index in NSScreen.screens
            let visibleWorkspaceName = globalUnsortedMonitorInfos
                .first { $0.monitorAppKitNsScreenScreensId == index + 1 }?
                .visibleWorkspace.name
            // Group workspaces by the monitor they belong to, in monitor order.
            // Every workspace always belongs to exactly one monitor in AeroSpace's model
            // Primary display (index 1 in NSScreen.screens) first, then the rest in stable
            // screen order. Deliberately not isMain, which follows the keyboard focus
            // and would reshuffle the sections whenever focus crosses monitors
            let sortedMonitors = globalSortedMonitorInfos.sorted { a, b in
                a.monitorAppKitNsScreenScreensId < b.monitorAppKitNsScreenScreensId
            }
            var sections: [[WorkspaceBarItem]] = sortedMonitors.map { _ in [] }
            for workspace in Workspace.all {
                var bundleIds: [String] = []
                for window in workspace.allLeafWindowsRecursive {
                    if let bundleId = window.app.rawAppBundleId, !bundleIds.contains(bundleId) {
                        bundleIds.append(bundleId)
                    }
                }
                let isFocused = workspace == focus.workspace
                let item = WorkspaceBarItem(
                    name: workspace.name,
                    isFocused: isFocused,
                    isVisibleOnThisMonitor: !isFocused && workspace.name == visibleWorkspaceName,
                    isEffectivelyEmpty: workspace.isEffectivelyEmpty,
                    icons: bar.showAppIcons ? bundleIds.map { WorkspaceBarIcon(bundleId: $0, image: iconOrNil(bundleId: $0) ?? fallbackIcon()) } : [],
                )
                let monitorOrigin = workspace.workspaceMonitorInfo.rect.topLeftCorner
                let sectionIndex = sortedMonitors.firstIndex { $0.rect.topLeftCorner == monitorOrigin } ?? 0
                sections[sectionIndex].append(item)
            }
            sections = sections.filter { !$0.isEmpty }
            // Not bundles[index, default:], which doesn't store the default when read
            let bundle = bundles[index] ?? {
                let created = WorkspaceBarPanelBundle()
                bundles[index] = created
                return created
            }()
            let panel = bundle.panel
            let view = WorkspaceBarView(
                sections: sections,
                height: height,
                vertical: vertical,
                onSelect: { name in
                    WorkspacePreviewController.shared.hide()
                    guard let token: RunSessionGuard = .isServerEnabled else { return }
                    Task.startUnstructured {
                        try await runLightSession(.workspaceBar, token) {
                            _ = Workspace.get(byName: name).focusWorkspace()
                        }
                    }
                },
                onSegmentFrames: { frames in
                    WorkspacePreviewController.shared.reportSegmentAnchors(
                        monitorId: index,
                        frames: frames,
                        panelFrame: panel.frame,
                    )
                },
                onHover: { name in
                    WorkspacePreviewController.shared.hoverChanged(workspaceName: name, monitorId: index)
                },
            )
            if let hostingView = bundle.hostingView {
                hostingView.rootView = view
            } else {
                let hostingView = NSHostingView(rootView: view)
                bundle.hostingView = hostingView
                bundle.container.addSubview(hostingView)
            }
            guard let hostingView = bundle.hostingView else { continue }
            // Round up fractional sizes. Anything else can oscillate by a fraction of a point
            // between the fitting size and the rendered size
            let fitting = hostingView.fittingSize
            let size = NSSize(width: ceil(fitting.width), height: ceil(fitting.height))
            hostingView.frame = NSRect(origin: .zero, size: size)
            bundle.container.frame = NSRect(origin: .zero, size: size)
            // NSScreen frames are in AppKit coordinates (bottom-left origin) already.
            // visibleFrame excludes the menu bar and the dock
            let visible = screen.visibleFrame
            let x: CGFloat
            let y: CGFloat
            switch bar.position {
                case .top:
                    // Flush with the screen top edge. The menu bar band lives there,
                    // so the bar always overlaps it no matter how visibleFrame is inset
                    x = visible.midX - size.width / 2
                    y = screen.frame.maxY - size.height
                case .bottom:
                    x = visible.midX - size.width / 2
                    y = visible.minY + workspaceBarMargin
                case .left:
                    x = visible.minX + bar.marginLeft.toDouble()
                    y = visible.midY - size.height / 2
                case .right:
                    x = visible.maxX - bar.marginRight.toDouble() - size.width
                    y = visible.midY - size.height / 2
            }
            if let nativeFullscreenWorkspaceName, visibleWorkspaceName == nativeFullscreenWorkspaceName {
                bundle.panel.close()
                continue
            }
            bundle.panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
            bundle.panel.orderFrontRegardless()
        }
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
        // One above the menu bar. At .floating the part of the bar that overlaps the
        // menu bar band is hidden behind the opaque menu bar
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.isMovableByWindowBackground = false
        self.alphaValue = 1
        self.hasShadow = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.ignoresMouseEvents = false
        // Needed for hover effects. Windows don't receive mouse-moved events by default
        self.acceptsMouseMovedEvents = true
    }
}

struct WorkspaceBarIcon {
    let bundleId: String
    let image: NSImage
}

struct WorkspaceBarItem {
    let name: String
    let isFocused: Bool
    // Visible on the monitor this bar is drawn on, without being focused
    let isVisibleOnThisMonitor: Bool
    let isEffectivelyEmpty: Bool
    let icons: [WorkspaceBarIcon]
}

struct WorkspaceBarView: View {
    let sections: [[WorkspaceBarItem]]
    let height: CGFloat
    let vertical: Bool
    let onSelect: (String) -> Void
    let onSegmentFrames: ([String: CGRect]) -> Void
    let onHover: (String?) -> Void

    static let stripCoordinateSpace = "workspaceBarStrip"

    @Namespace private var focusPillNamespace

    private var iconSize: CGFloat { height - 14 }

    // Changes whenever anything animatable changes: focus, visibility, or the icon lineup
    private var animationSignature: String {
        sections.flatMap { $0 }.lazy.map {
            "\($0.name)\($0.isFocused ? "F" : "")\($0.isVisibleOnThisMonitor ? "V" : "")\($0.icons.map(\.bundleId).joined(separator: ","))"
        }.joined(separator: "|")
    }

    var body: some View {
        if vertical {
            strip(axis: .vertical)
                .frame(width: height)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.spring(duration: 0.35), value: animationSignature)
        } else {
            strip(axis: .horizontal)
                .frame(height: height)
                .fixedSize(horizontal: true, vertical: false)
                .animation(.spring(duration: 0.35), value: animationSignature)
        }
    }

    @ViewBuilder
    private func strip(axis: Axis) -> some View {
        let layout = if axis == .vertical {
            AnyLayout(VStackLayout(spacing: 10))
        } else {
            AnyLayout(HStackLayout(spacing: 10))
        }
        let content = layout {
            segments(axis: axis)
        }
        .coordinateSpace(name: WorkspaceBarView.stripCoordinateSpace)
        .onPreferenceChange(WorkspaceBarSegmentFrameKey.self) { frames in
            onSegmentFrames(frames)
        }
        content
    }

    @ViewBuilder
    private func segments(axis: Axis) -> some View {
        // Each monitor section is clearly separated from the others
        ForEach(0 ..< sections.count, id: \.self) { sectionIndex in
            if axis == .vertical {
                VStack(spacing: 6) {
                    ForEach(sections[sectionIndex], id: \.name) { item in
                        segment(item: item, axis: axis)
                    }
                }
                .padding(4)
                .glassEffectCapsuleOrFill(Color.gray.opacity(0.8))
            } else {
                HStack(spacing: 6) {
                    ForEach(sections[sectionIndex], id: \.name) { item in
                        segment(item: item, axis: axis)
                    }
                }
                .padding(4)
                .glassEffectCapsuleOrFill(Color.gray.opacity(0.8))
            }
        }
    }

    @ViewBuilder
    private func segment(item: WorkspaceBarItem, axis: Axis) -> some View {
        WorkspaceBarSegment(
            item: item,
            axis: axis,
            iconSize: iconSize,
            focusPillNamespace: focusPillNamespace,
            onSelect: onSelect,
            onHover: onHover,
        )
    }
}

struct WorkspaceBarSegmentFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct WorkspaceBarSegment: View {
    let item: WorkspaceBarItem
    let axis: Axis
    let iconSize: CGFloat
    let focusPillNamespace: Namespace.ID
    let onSelect: (String) -> Void
    let onHover: (String?) -> Void

    @State private var isHovering = false

    @ViewBuilder
    private var labeledContent: some View {
        let layout = if axis == .vertical {
            AnyLayout(VStackLayout(spacing: 2))
        } else {
            AnyLayout(HStackLayout(spacing: 4))
        }
        layout {
            Text(item.name)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(item.isEffectivelyEmpty ? .secondary : .primary)
                .fixedSize()
            ForEach(item.icons, id: \.bundleId) { icon in
                Image(nsImage: icon.image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: iconSize, height: iconSize)
                    .transition(.scaleAndFade)
            }
        }
        .padding(axis == .vertical ? .vertical : .horizontal, 8)
        .frame(maxWidth: axis == .vertical ? .infinity : nil)
    }

    var body: some View {
        // The glass lives on the section capsule, not here. Inside it the segments are
        // bare text and icons, with only the state pills drawn over the glass
        labeledContent
            .background {
                if item.isFocused {
                    if #available(macOS 26, *) { // #macos26
                        // The iOS-style focus indicator: a glass lens, not a color fill.
                        // .regular reads as a raised bubble inside the .clear section pill
                        Color.clear
                            .glassEffect(.regular.interactive(), in: Capsule())
                            .matchedGeometryEffect(id: "focusPill", in: focusPillNamespace)
                    } else {
                        Capsule()
                            .fill(Color.accentColor.opacity(isHovering ? 0.7 : 0.5))
                            .matchedGeometryEffect(id: "focusPill", in: focusPillNamespace)
                    }
                } else if item.isVisibleOnThisMonitor {
                    Capsule()
                        .fill(Color.white.opacity(isHovering ? 0.5 : 0.3))
                } else if isHovering {
                    Capsule()
                        .fill(Color.white.opacity(0.2))
                } else {
                    unfocusedFallback
                }
            }
            // scaleEffect is visual only and doesn't disturb the strip layout
            .scaleEffect(isHovering ? 1.08 : 1)
            .animation(.spring(duration: 0.2), value: isHovering)
            .segmentInteraction(item: item, onHover: onHover, onSelect: onSelect) { hovering in
                isHovering = hovering
            }
    }

    /// Below macOS 26 the section backdrop is a flat gray capsule, so unfocused segments
    /// need their own fill for definition. On glass they stay bare to let the glass show
    @ViewBuilder
    private var unfocusedFallback: some View {
        if #available(macOS 26, *) { // #macos26
            EmptyView()
        } else {
            Capsule()
                .fill(Color.gray.opacity(0.3))
        }
    }
}

extension View {
    /// The trailing modifiers every workspace bar segment shares: frame reporting for the
    /// hover preview anchor, the capsule hit shape, hover and tap handling
    @ViewBuilder
    func segmentInteraction(
        item: WorkspaceBarItem,
        onHover: @escaping (String?) -> Void,
        onSelect: @escaping (String) -> Void,
        isHoveringChanged: @escaping (Bool) -> Void,
    ) -> some View {
        self
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: WorkspaceBarSegmentFrameKey.self,
                        value: [item.name: geo.frame(in: .named(WorkspaceBarView.stripCoordinateSpace))],
                    )
                },
            )
            .contentShape(Capsule())
            .onHover { hovering in
                isHoveringChanged(hovering)
                onHover(hovering ? item.name : nil)
            }
            .onTapGesture {
                onSelect(item.name)
            }
    }
}
