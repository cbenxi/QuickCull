import Foundation

/// A pure value with no actor state.
///
/// Marked `nonisolated` so the project's default `MainActor` isolation does not make its
/// synthesized `Equatable`/`Hashable` conformances main-actor isolated: swift-testing's `#expect`
/// compares values in a nonisolated context, which otherwise warns for every decision assertion
/// (an error under the Swift 6 language mode).
nonisolated enum CullDecision: Equatable, Hashable {
    case undecided
    case keep
    case delete
}

extension CullDecision {
    /// How this decision is written to the progress file. `undecided` is not stored at all.
    ///
    /// Decoding ignores values it does not recognise, so values saved by earlier builds — such as
    /// `"favorited"`, from when favorites were a clean-up decision — are skipped instead of
    /// failing the whole restore. Favorites now live in the system photo library (PRD 5.5), and no
    /// file version bump or migration is needed for that change.
    var storageValue: String? {
        switch self {
        case .undecided: return nil
        case .keep: return "keep"
        case .delete: return "delete"
        }
    }

    init?(storageValue: String) {
        switch storageValue {
        case "keep": self = .keep
        case "delete": self = .delete
        default: return nil
        }
    }
}
