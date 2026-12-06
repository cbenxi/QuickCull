import SwiftUI

enum SwipeDirection {
    case left, right, up, down
}

struct SwipeGestureModifier: ViewModifier {
    let onSwipe: (SwipeDirection) -> Void
    let threshold: CGFloat = 60

    @State private var offset: CGSize = .zero
    @State private var isDragging = false

    func body(content: Content) -> some View {
        content
            .offset(offset)
            .opacity(isDragging ? max(0.3, 1 - abs(offset.width + offset.height) / 400) : 1)
            .rotationEffect(.degrees(Double(offset.width / 20)))
            .gesture(
                DragGesture()
                    .onChanged { value in
                        isDragging = true
                        offset = value.translation
                    }
                    .onEnded { value in
                        let horizontal = value.translation.width
                        let vertical = value.translation.height

                        if abs(horizontal) > abs(vertical) && abs(horizontal) > threshold {
                            let direction: SwipeDirection = horizontal > 0 ? .right : .left
                            withAnimation(.easeOut(duration: 0.3)) {
                                offset = CGSize(
                                    width: horizontal > 0 ? 500 : -500,
                                    height: vertical
                                )
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                onSwipe(direction)
                                offset = .zero
                                isDragging = false
                            }
                        } else if abs(vertical) > threshold {
                            let direction: SwipeDirection = vertical > 0 ? .down : .up
                            withAnimation(.easeOut(duration: 0.3)) {
                                offset = CGSize(
                                    width: horizontal,
                                    height: vertical > 0 ? 500 : -500
                                )
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                onSwipe(direction)
                                offset = .zero
                                isDragging = false
                            }
                        } else {
                            withAnimation(.spring(response: 0.3)) {
                                offset = .zero
                                isDragging = false
                            }
                        }
                    }
            )
    }

    var swipeIndicatorColor: Color {
        let horizontal = abs(offset.width)
        let vertical = abs(offset.height)

        if horizontal > vertical && horizontal > threshold {
            return .red // delete
        } else if vertical > threshold {
            return .green // keep
        }
        return .clear
    }
}

extension View {
    func onSwipeGesture(action: @escaping (SwipeDirection) -> Void) -> some View {
        modifier(SwipeGestureModifier(onSwipe: action))
    }
}
