import SwiftUI
import UIKit

/// Catches the first tap anywhere in the window while the gesture hint is up (PRD AC2).
///
/// The hint has to go away on a tap anywhere — the photo, the progress bar, the bottom bar, the
/// toolbar, the blank space around the photo — and the swipe that teaches the gesture still has
/// to reach the card underneath and count (PRD AC3). A hit-testable SwiftUI layer cannot do both:
/// it would be the hit view for the drag as well. A tap recogniser on the window can. A finger
/// that stays put is recognised at touch-up and its touch is cancelled, so a control under the
/// finger does not act on the tap that dismisses the hint; a finger that travels fails the tap
/// recogniser, and the card's drag gesture receives the swipe untouched.
///
/// Touches that start inside `ignoring` are left alone entirely. On the photo page that is the
/// card, which already owns tap and swipe handling for the first interaction (single tap only
/// dismisses the hint, double tap only dismisses it, a swipe dismisses it and counts). Skipping
/// that region keeps the card's rules exactly as they were and keeps the first swipe out of this
/// recogniser's hands.
///
/// The recogniser only helps where nothing deeper claims the touch. App-owned controls still stay
/// out of the way while the hint is showing — toolbar actions go through `unlessHintShowing`, and
/// the bottom bar sits under a tap-catching overlay — because SwiftUI's gesture recognisers sit
/// lower in the hierarchy and may win the tap.
extension View {
    /// Installs the window tap catcher while `isActive`.
    ///
    /// - Parameter ignoredRegion: Window-coordinate rectangle whose touches belong to another
    ///   gesture owner (the photo or video surface). Pass `.null` to catch every tap.
    ///
    /// Apply it to a view that stays in the hierarchy for as long as the page does, so the
    /// recogniser follows `isActive` through `updateUIView` rather than waiting for the modified
    /// view to come and go.
    func catchingFirstTap(
        isActive: Bool,
        ignoring ignoredRegion: CGRect = .null,
        onTap: @escaping () -> Void
    ) -> some View {
        background {
            FirstTapCatcher(isActive: isActive, ignoredRegion: ignoredRegion, onTap: onTap)
        }
    }
}

private struct FirstTapCatcher: UIViewRepresentable {
    let isActive: Bool
    let ignoredRegion: CGRect
    let onTap: () -> Void

    func makeUIView(context: Context) -> FirstTapCatcherView {
        let view = FirstTapCatcherView()
        view.onTap = onTap
        view.ignoredRegion = ignoredRegion
        view.isActive = isActive
        return view
    }

    func updateUIView(_ uiView: FirstTapCatcherView, context: Context) {
        uiView.onTap = onTap
        uiView.ignoredRegion = ignoredRegion
        uiView.isActive = isActive
    }
}

/// Never becomes the hit view. It exists only to reach the window and hang the recogniser there,
/// so touches keep reaching the controls and the photo card underneath.
private final class FirstTapCatcherView: UIView, UIGestureRecognizerDelegate {
    var onTap: (() -> Void)?

    /// Window-coordinate area that belongs to the card instead; see `catchingFirstTap`.
    var ignoredRegion: CGRect = .null

    var isActive = false {
        didSet { updateRecognizer() }
    }

    private weak var attachedWindow: UIWindow?
    private var tapRecognizer: UITapGestureRecognizer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateRecognizer()
    }

    private func updateRecognizer() {
        guard isActive, let window else {
            detachRecognizer()
            return
        }
        guard tapRecognizer == nil || attachedWindow !== window else { return }
        detachRecognizer()
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        // Cancel the touches on the hit view when the tap lands, so a control under the finger
        // does not fire on the very tap that dismisses the hint.
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = self
        window.addGestureRecognizer(recognizer)
        tapRecognizer = recognizer
        attachedWindow = window
    }

    private func detachRecognizer() {
        if let tapRecognizer {
            attachedWindow?.removeGestureRecognizer(tapRecognizer)
            self.tapRecognizer = nil
        }
        attachedWindow = nil
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        // One tap only: disarm before SwiftUI removes the recogniser, so a quick second tap is
        // not swallowed while the flag change is on its way to the view.
        recognizer.isEnabled = false
        onTap?()
    }

    // MARK: - UIGestureRecognizerDelegate

    /// Leaves touches that start on the photo/video surface to the card's own gestures.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        guard let attachedWindow else { return true }
        return !ignoredRegion.contains(touch.location(in: attachedWindow))
    }
}
