import Foundation

enum CullDecision: Equatable, Hashable {
    case undecided
    case keep
    case delete
    case favorited
}
