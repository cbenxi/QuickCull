import Foundation

enum CullDecision: Equatable, Hashable {
    case undecided
    case keep
    case delete
    case favorited
}

extension CullDecision {
    /// How this decision is written to the progress file. `undecided` is not stored at all.
    ///
    /// Decoding ignores values it does not recognise, so dropping a case from this enum — the
    /// planned move of favorites to `PHAsset.isFavorite` — leaves older files readable instead of
    /// failing the whole restore. No file version bump or migration is needed for that change.
    var storageValue: String? {
        switch self {
        case .undecided: return nil
        case .keep: return "keep"
        case .delete: return "delete"
        case .favorited: return "favorited"
        }
    }

    init?(storageValue: String) {
        switch storageValue {
        case "keep": self = .keep
        case "delete": self = .delete
        case "favorited": self = .favorited
        default: return nil
        }
    }
}
