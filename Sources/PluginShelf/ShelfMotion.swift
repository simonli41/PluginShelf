import SwiftUI

enum ShelfMotion {
    static let spatial = Animation.spring(duration: 0.28, bounce: 0.16)
    static let effects = Animation.easeOut(duration: 0.14)
    static let selection = Animation.smooth(duration: 0.25, extraBounce: 0)
    static let inspector = Animation.smooth(duration: 0.24, extraBounce: 0)
    static let inspectorTransition: AnyTransition = .offset(x: 10, y: 0).combined(with: .opacity)
    static let rowDuration: TimeInterval = 0.14
}

private enum ShelfMotionOverride: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    var shelfMotionOverride: Bool? {
        get { self[ShelfMotionOverride.self] }
        set { self[ShelfMotionOverride.self] = newValue }
    }

    var shelfReduceMotion: Bool { shelfMotionOverride ?? accessibilityReduceMotion }
}

struct ShelfSelectionBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

extension View {
    func shelfArrival(on trigger: some Equatable, distance: CGFloat = 8, duration: TimeInterval = 0.24) -> some View {
        modifier(ShelfArrival(trigger: trigger, distance: distance, duration: duration))
    }
}

/// Transform the active page in place. Keeping the old page out of the animation
/// lets focus, accessibility, and list loading follow the new route immediately.
private struct ShelfArrival<Trigger: Equatable>: ViewModifier {
    @Environment(\.shelfReduceMotion) private var reduceMotion
    let trigger: Trigger
    let distance: CGFloat
    let duration: TimeInterval

    private struct Frame {
        var opacity = 1.0
        var offset: CGFloat = 0

        var atRest: Bool { opacity >= 0.999 && offset <= 0.01 }
    }

    func body(content: Content) -> some View {
        let reduced = reduceMotion
        let travel = distance
        let fadeDuration = duration * 0.8
        return content.keyframeAnimator(initialValue: Frame(), trigger: trigger) { content, frame in
            content
                .opacity(reduced ? 1 : min(1, max(0.74, frame.opacity)))
                .offset(y: reduced ? 0 : max(0, min(travel, frame.offset)))
        } keyframes: { frame in
            KeyframeTrack(\.opacity) {
                if reduced {
                    MoveKeyframe(1)
                } else if frame.atRest {
                    MoveKeyframe(0.74)
                    CubicKeyframe(1, duration: fadeDuration)
                } else {
                    CubicKeyframe(1, duration: fadeDuration)
                }
            }
            KeyframeTrack(\.offset) {
                if reduced {
                    MoveKeyframe(0)
                } else if frame.atRest {
                    MoveKeyframe(travel)
                    CubicKeyframe(0, duration: duration)
                } else {
                    CubicKeyframe(0, duration: duration)
                }
            }
        }
    }
}
