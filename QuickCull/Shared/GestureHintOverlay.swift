import SwiftUI

/// Shown once, over the first photo, to teach the two swipe directions (PRD section 16.1).
///
/// Replaces the line of hint text that used to sit in the bottom bar. That text went unread on the
/// first photo — attention is on the picture — and then occupied space forever once the gestures
/// were learned.
///
/// **Purely presentational: it takes no touches at all.** The quickest way out of this overlay is
/// to do the thing it describes, and that swipe has to land on the card underneath and count
/// (PRD AC3). A hit-testable backdrop would absorb the drag even if it only recognised taps, so
/// the overlay stays out of hit testing and the ways out live at the call site, which already
/// owns the page: the card's gestures handle a swipe or a tap on the photo, the cleanup page adds
/// a window tap catcher (`catchingFirstTap`) for a tap anywhere else, and its toolbar and bottom
/// bar only dismiss the hint while it is up. `markGestureHintSeen()` is idempotent, so it does
/// not matter which arrives first.
struct GestureHintOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            VStack(spacing: 28) {
                direction(icon: "arrow.up", text: "上滑保留")

                HStack(spacing: 40) {
                    direction(icon: "arrow.left", text: "左滑删除")
                    direction(icon: "arrow.right", text: "右滑删除")
                }

                direction(icon: "arrow.down", text: "下滑保留")

                Text("轻点任意处开始")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 8)
            }
            .padding(32)
        }
        .allowsHitTesting(false)
        // One element with one label: a screen reader should hear the instruction once, not four
        // fragments. The identifier rides along here because nothing inside is interactive.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("左右滑删除，上下滑保留。轻点任意处开始。")
        .accessibilityIdentifier("gestureHint")
        .transition(.opacity)
    }

    private func direction(icon: String, text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .semibold))
            Text(text)
                .font(.subheadline)
        }
        .foregroundStyle(.white)
    }
}
