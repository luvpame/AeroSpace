import SwiftUI

extension View {
    /// Liquid Glass on macOS 26+, a translucent capsule fill below that.
    /// Uses .clear glass: .regular's heavy frosting hides anything drawn inside the capsule.
    /// Full strength: fading glass with .opacity kills the edge refraction along with the
    /// frosting, so opacity is not a usable lever for thinning the blur
    @ViewBuilder
    func glassEffectCapsuleOrFill(_ fallback: Color) -> some View {
        if #available(macOS 26, *) { // #macos26
            self.glassEffect(.clear, in: Capsule())
        } else {
            self.background(Capsule().fill(fallback))
        }
    }

    /// Liquid Glass on macOS 26+, a translucent rounded-rect fill below that
    @ViewBuilder
    func glassEffectRoundedRectOrFill(cornerRadius: CGFloat, fallback: Color) -> some View {
        if #available(macOS 26, *) { // #macos26
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            self.background(RoundedRectangle(cornerRadius: cornerRadius).fill(fallback))
        }
    }

    @inlinable nonisolated public func onChangeCompat<V>(of value: V, perform action: @escaping (_ newValue: V) -> Void) -> some View where V: Equatable {
        if #available(macOS 14, *) { // #macos14
            return onChange(of: value) { _, new in action(new) }
        } else {
            return onChange(of: value, perform: action)
        }
    }
}

extension Scene {
    @inlinable nonisolated public func onChangeCompat<V>(of value: V, perform action: @escaping (_ newValue: V) -> Void) -> some Scene where V: Equatable {
        if #available(macOS 14, *) { // #macos14
            return onChange(of: value) { _, new in action(new) }
        } else {
            return onChange(of: value, perform: action)
        }
    }
}
