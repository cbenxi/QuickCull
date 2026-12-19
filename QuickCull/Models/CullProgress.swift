import Foundation

/// Which page a saved progress record belongs to. The photo page and the video page keep separate
/// progress, stored as separate records in one file.
enum CullSessionKind: String, Codable, CaseIterable {
    case photos
    case videos
}

/// One page's saved clean-up progress.
struct CullProgressRecord: Codable, Equatable {
    var scope: CullScope
    /// Optional so a file written without this field still restores, at the default order.
    var sortOrder: CullSortOrder?
    /// The current photo first, then the photos after it, then the ones before it — the order a
    /// restore tries them in. See `CullSession.positionAnchors(limit:)`.
    var positionAnchors: [String]
    /// One decision per PhotoKit local identifier. Values are `CullDecision.storageValue`, kept as
    /// strings so an unknown value can be skipped without failing the record.
    var marks: [String: String]
}

/// The whole progress file.
///
/// Undo history is deliberately absent (PRD R3): undoing an action from a previous launch is
/// confusing, and a saved `CullAction` holds an index that the library order may no longer match.
struct CullProgressFile: Codable, Equatable {
    static let currentVersion = 1

    var version: Int = CullProgressFile.currentVersion
    var records: [String: CullProgressRecord] = [:]

    subscript(kind: CullSessionKind) -> CullProgressRecord? {
        get { records[kind.rawValue] }
        set { records[kind.rawValue] = newValue }
    }
}
