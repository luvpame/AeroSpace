import SwiftUI

private struct OpacityTransitionModifier: ViewModifier {
    let opacity: Double

    func body(content: Content) -> some View {
        content.opacity(opacity)
    }
}

extension AnyTransition {
    static var fade: AnyTransition {
        .modifier(
            active: OpacityTransitionModifier(opacity: 0),
            identity: OpacityTransitionModifier(opacity: 1),
        )
    }

    static var scaleAndFade: AnyTransition {
        .scale(scale: 0.5).combined(with: .fade)
    }
}
