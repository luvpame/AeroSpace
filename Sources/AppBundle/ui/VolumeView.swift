import AppKit
import Common
import SwiftUI

public final class VolumePanel: NSPanelHud {
    @MainActor public static var shared: VolumePanel = VolumePanel()
    private var timer: Timer?
    private let panelSize = CGSize(width: 50, height: 206)

    override private init() {
        super.init()
    }

    public func update(with volume: Float) {
        timer?.invalidate()
        self.contentView?.subviews.removeAll()
        let hostingView = NSHostingView(rootView: VolumeView(volume: volume))
        hostingView.frame = NSRect(origin: .zero, size: panelSize)
        self.contentView?.addSubview(hostingView)
        let panelFrame = NSRect(x: mainMonitorInfo.width - panelSize.width - 20, y: (mainMonitorInfo.height - panelSize.height) / 2, width: panelSize.width, height: panelSize.height)
        self.setFrame(panelFrame, display: true)
        self.orderFrontRegardless()
        startTimer()
    }

    func startTimer() {
        timer = .scheduledTimer(withTimeInterval: 2 /* seconds */, repeats: false) { [weak self] _ in
            Task.startUnstructured { @MainActor in
                self?.close()
            }
        }
    }
}

struct VolumeView: View {
    @State var volume: Float

    @Environment(\.colorScheme) var colorScheme: ColorScheme
    private var barColor: Color {
        colorScheme == .dark ? Color.white : Color.black
    }
    private var fontColor: Color {
        colorScheme == .dark ? Color.black : Color.white
    }
    private var speakerImage: String {
        switch volume {
            case 0.00 ..< 0.01: return "speaker.slash.fill"
            case 0.01 ..< 0.25: return "speaker.fill"
            case 0.25 ..< 0.50: return "speaker.1.fill"
            case 0.50 ..< 0.75: return "speaker.2.fill"
            default: return "speaker.3.fill"
        }
    }
    private let bar = CGSize(width: 44, height: 200)

    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle()
                .fill(Color.gray.opacity(0.8))
            Rectangle()
                .fill(barColor)
                .frame(height: CGFloat(volume) * bar.height)
            VStack {
                Text("\(Int(volume * 100))%")
                    .font(.system(size: 12, weight: .bold))
                Image(systemName: speakerImage)
                    .frame(width: 30, height: 30, alignment: .center)
                    .padding(.bottom, 10)
            }
            .foregroundStyle(fontColor)
        }
        .frame(width: bar.width, height: bar.height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
