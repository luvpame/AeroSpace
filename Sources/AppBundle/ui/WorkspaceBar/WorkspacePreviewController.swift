import AppKit
import Common
import ScreenCaptureKit
import SwiftUI

// Shows a live preview of a workspace next to the workspace bar when a segment is hovered.
// The preview mimics the tiling layout: windows are drawn where they actually sit,
// using lastAppliedLayoutVirtualRect, which survives while the workspace is invisible
// because invisible workspaces are never re-laid-out, only parked in a corner.
//
// Requires screen recording permission; without it captures come back blank,
// so the preview simply doesn't appear.
private struct SendableSCWindow: @unchecked Sendable {
    let window: SCWindow
}

@MainActor
final class WorkspacePreviewController {
    static let shared = WorkspacePreviewController()

    private var panel: NSPanel?
    private var hoverTask: Task<Void, Never>?
    private var captureTask: Task<Void, Never>?
    private var shownForWorkspace: String?
    private var imageCache: [CGWindowID: (image: NSImage, at: ContinuousClock.Instant)] = [:]
    private var scWindowsCache: (windows: [CGWindowID: SCWindow], at: ContinuousClock.Instant)?

    struct SegmentAnchor {
        let panelFrame: CGRect // the bar panel frame in AppKit screen coordinates
        let segmentFrame: CGRect // segment frame in SwiftUI bar coordinates (top-left origin)
    }

    private var anchors: [Int: [String: SegmentAnchor]] = [:]

    func reportSegmentAnchors(monitorId: Int, frames: [String: CGRect], panelFrame: CGRect) {
        anchors[monitorId, default: [:]].merge(
            frames.mapValues { SegmentAnchor(panelFrame: panelFrame, segmentFrame: $0) },
        ) { _, new in new }
    }

    func hoverChanged(workspaceName: String?, monitorId: Int) {
        hoverTask?.cancel()
        hoverTask = nil
        captureTask?.cancel()
        captureTask = nil
        guard let workspaceName, let anchor = anchors[monitorId]?[workspaceName] else {
            hide()
            return
        }
        if shownForWorkspace == workspaceName { return }
        // Small delay so that sliding the cursor across the bar doesn't flash previews
        hoverTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            show(workspaceName: workspaceName, anchor: anchor)
        }
    }

    func hide() {
        hoverTask?.cancel()
        hoverTask = nil
        captureTask?.cancel()
        captureTask = nil
        shownForWorkspace = nil
        panel?.orderOut(nil)
    }

    private struct Entry {
        let windowId: CGWindowID
        // Logical layout rect relative to the monitor origin, in aerospace's top-left coordinates.
        // nil when the window was never laid out (e.g. assigned to a workspace it never showed on)
        let layoutRect: CGRect?
        let isFullscreen: Bool
        var image: NSImage?
    }

    private func makeEntries(for workspace: Workspace) -> (entries: [Entry], canvas: Rect)? {
        let windows = workspace.allLeafWindowsRecursive
        guard !windows.isEmpty else { return nil }
        let canvas = workspace.workspaceMonitorInfo.visibleRectPaddedByOuterGaps
        // Invisible workspaces are never re-laid-out, so windows there have no
        // lastAppliedLayout rects until they have been visible once in this session.
        // Simulate the tiling layout from the tree structure for those instead
        var simulated: [OpaqueWindowId: Rect] = [:]
        simulateLayout(
            node: workspace.rootTilingContainer,
            rect: canvas,
            into: &simulated,
        )
        let entries: [Entry] = windows.compactMap { window in
            guard let nativeId = window.macWindowNativeId else { return nil }
            let logical = window.lastAppliedLayoutVirtualRect
                ?? window.lastAppliedLayoutPhysicalRect
                ?? simulated[window.windowId]
            let relative = logical.map {
                CGRect(
                    x: $0.topLeftX - canvas.topLeftX,
                    y: $0.topLeftY - canvas.topLeftY,
                    width: $0.width,
                    height: $0.height,
                )
            }
            return Entry(
                windowId: nativeId,
                layoutRect: relative,
                isFullscreen: window.isFullscreen,
                image: cachedImage(for: nativeId),
            )
        }
        guard !entries.isEmpty else { return nil }
        return (entries, canvas)
    }

    // Simplified re-derivation of layoutRecursive's tiles logic, using proportional weights
    // and ignoring inner gaps. Close enough for a thumbnail-scale preview
    private func simulateLayout(node: TreeNode, rect: Rect, into result: inout [OpaqueWindowId: Rect]) {
        if let window = node as? Window {
            result[window.windowId] = rect
            return
        }
        guard let container = node as? TilingContainer else { return }
        let children = container.inhabitedChildren
        guard !children.isEmpty else { return }
        switch container.layout {
            case .tiles:
                let horizontal = container.orientation == .h
                let totalWeight = children.sumOfDouble { $0.getWeight(container.orientation) }
                guard totalWeight > 0 else { return }
                let span = horizontal ? rect.width : rect.height
                var cursor = horizontal ? rect.topLeftX : rect.topLeftY
                for child in children {
                    let childSpan = span * child.getWeight(container.orientation) / totalWeight
                    let childRect = horizontal
                        ? Rect(topLeftX: cursor, topLeftY: rect.topLeftY, width: childSpan, height: rect.height)
                        : Rect(topLeftX: rect.topLeftX, topLeftY: cursor, width: rect.width, height: childSpan)
                    simulateLayout(node: child, rect: childRect, into: &result)
                    cursor += childSpan
                }
            case .accordion:
                // Accordion windows overlap with small paddings; the overlap is the point
                for child in children {
                    simulateLayout(node: child, rect: rect, into: &result)
                }
            @unknown default:
                break
        }
    }

    private func cachedImage(for windowId: CGWindowID) -> NSImage? {
        guard let cached = imageCache[windowId] else { return nil }
        // Content older than 10 seconds is stale enough to distrust for a "live" preview
        return ContinuousClock.now - cached.at < .seconds(10) ? cached.image : nil
    }

    private func show(workspaceName: String, anchor: SegmentAnchor) {
        let ws = Workspace.get(byName: workspaceName)
        guard let (entries, canvas) = makeEntries(for: ws) else { return }
        render(workspaceName: workspaceName, anchor: anchor, entries: entries, canvas: canvas)
        // Fill in missing captures in parallel, then re-render with the images.
        // Capture at 2x the tile size in the layout preview, so the thumbnails are
        // retina-sharp instead of upscaled blurs
        let maxCanvasWidth: CGFloat = 380
        let maxCanvasHeight: CGFloat = 260
        let scale = min(maxCanvasWidth / max(canvas.width, 1), maxCanvasHeight / max(canvas.height, 1))
        let missing: [(id: CGWindowID, pixels: Int)] = entries.compactMap { entry in
            guard entry.image == nil, let rect = entry.layoutRect else { return nil }
            return (entry.windowId, max(64, Int(rect.width * scale * 2)))
        }
        if !missing.isEmpty {
            captureTask = Task { @MainActor in
                let captured = await captureImages(targets: missing)
                guard !Task.isCancelled, shownForWorkspace == workspaceName,
                      let fresh = makeEntries(for: Workspace.get(byName: workspaceName)) else { return }
                var merged = fresh.entries
                for i in merged.indices {
                    if merged[i].image == nil {
                        merged[i].image = captured[merged[i].windowId]
                    }
                }
                render(workspaceName: workspaceName, anchor: anchor, entries: merged, canvas: fresh.canvas)
            }
        }
    }

    private func render(workspaceName: String, anchor: SegmentAnchor, entries: [Entry], canvas: Rect) {
        let maxCanvasWidth: CGFloat = 380
        let maxCanvasHeight: CGFloat = 260
        let scale = min(maxCanvasWidth / max(canvas.width, 1), maxCanvasHeight / max(canvas.height, 1))
        let scaledEntries: [(frame: CGRect, image: NSImage?, id: CGWindowID)] = entries.compactMap { entry in
            // Windows never laid out get a small placeholder tile in the top-left cascade
            guard let rect = entry.layoutRect else { return nil }
            return (
                CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale),
                entry.image,
                entry.windowId,
            )
        }
        guard !scaledEntries.isEmpty else { return }
        let canvasSize = CGSize(width: canvas.width * scale, height: canvas.height * scale)
        let view = WorkspacePreviewView(entries: scaledEntries, canvasSize: canvasSize)

        let panel = self.panel ?? makePanel()
        self.panel = panel
        // Same Auto Layout trap as the bar: the hosting view must not be the direct
        // contentView. It lives inside a plain container that fills the panel
        let hostingView: NSHostingView<WorkspacePreviewView>
        if let existing = panel.contentView?.subviews.first as? NSHostingView<WorkspacePreviewView> {
            existing.rootView = view
            hostingView = existing
        } else {
            let created = NSHostingView(rootView: view)
            let container = NSView()
            container.addSubview(created)
            panel.contentView = container
            hostingView = created
        }

        let fitting = hostingView.fittingSize
        let size = CGSize(width: ceil(fitting.width), height: ceil(fitting.height))
        hostingView.frame = NSRect(origin: .zero, size: size)
        panel.contentView?.frame = NSRect(origin: .zero, size: size)
        let origin = previewOrigin(anchor: anchor, size: size, barPosition: config.workspaceBar.position)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
        shownForWorkspace = workspaceName
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }

    private func previewOrigin(anchor: SegmentAnchor, size: CGSize, barPosition: WorkspaceBarPosition) -> CGPoint {
        let panel = anchor.panelFrame
        // SwiftUI coordinates are top-left origin; AppKit screen coordinates are bottom-left origin
        let segmentMidYAppKit = panel.maxY - anchor.segmentFrame.midY
        let margin: CGFloat = 10
        let x = switch barPosition {
            case .left: panel.maxX + margin
            case .right: panel.minX - size.width - margin
            case .top, .bottom: panel.minX + anchor.segmentFrame.midX - size.width / 2
        }
        let y = switch barPosition {
            case .left, .right: segmentMidYAppKit - size.height / 2
            case .top: panel.minY - size.height - margin
            case .bottom: panel.maxY + margin
        }
        return CGPoint(x: x, y: y)
    }

    private func captureImages(targets: [(id: CGWindowID, pixels: Int)]) async -> [CGWindowID: NSImage] {
        if #available(macOS 14, *) {
            guard CGPreflightScreenCaptureAccess() else {
                // Triggers the system consent dialog once; captures stay blank until granted
                _ = CGRequestScreenCaptureAccess()
                return [:]
            }
            guard let scWindows = await scWindows() else { return [:] }
            // Capture in parallel: sequential capture is what made the preview feel slow
            return await withTaskGroup(of: (CGWindowID, NSImage?).self) { group in
                for target in targets {
                    guard let scWindow = scWindows[target.id] else { continue }
                    let box = SendableSCWindow(window: scWindow)
                    group.addTask {
                        (target.id, await self.capture(box.window, targetPixels: target.pixels))
                    }
                }
                var result: [CGWindowID: NSImage] = [:]
                for await (id, image) in group {
                    if let image {
                        result[id] = image
                        imageCache[id] = (image, ContinuousClock.now)
                    }
                }
                return result
            }
        } else {
            return [:]
        }
    }

    @available(macOS 14, *)
    private func scWindows() async -> [CGWindowID: SCWindow]? {
        if let cache = scWindowsCache, ContinuousClock.now - cache.at < .seconds(5) {
            return cache.windows
        }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return nil }
        let windows = Dictionary(grouping: content.windows, by: \.windowID).compactMapValues(\.first)
        scWindowsCache = (windows, ContinuousClock.now)
        return windows
    }

    @available(macOS 14, *)
    nonisolated private func capture(_ window: SCWindow, targetPixels: Int) async -> NSImage? {
        // SCStreamConfiguration sizes are in pixels, the window frame in points.
        // On retina the backing store is denser than the frame, so capturing at the
        // tile's physical pixel width needs no further scaling
        let aspect = window.frame.height / max(window.frame.width, 1)
        let config = SCStreamConfiguration()
        config.width = targetPixels
        config.height = max(1, Int(CGFloat(targetPixels) * aspect))
        config.showsCursor = false
        config.captureResolution = .best
        guard let cgImage = try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: window),
            configuration: config,
        ) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: config.width, height: config.height))
    }
}

extension Window {
    var macWindowNativeId: CGWindowID? {
        (self as? MacWindow).flatMap { $0.macApp.nativeWindowId(of: $0.windowId) }
    }
}

struct WorkspacePreviewView: View {
    let entries: [(frame: CGRect, image: NSImage?, id: CGWindowID)]
    let canvasSize: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.black.opacity(0.55))
                .frame(width: canvasSize.width, height: canvasSize.height)
            ForEach(0 ..< entries.count, id: \.self) { index in
                let entry = entries[index]
                Group {
                    if let image = entry.image {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .transition(.opacity)
                    } else {
                        // Skeleton until the capture arrives
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.white.opacity(0.12))
                    }
                }
                .aspectRatio(contentMode: .fill)
                .frame(width: max(entry.frame.width, 4), height: max(entry.frame.height, 4))
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color.white.opacity(0.35), lineWidth: 0.5),
                )
                .offset(x: entry.frame.minX, y: entry.frame.minY)
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.gray.opacity(0.85)),
        )
    }
}
