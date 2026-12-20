import Foundation

/// A clean-up scope that can be rebuilt after a cold start.
///
/// `title` is what the bottom bar shows. `albumIdentifier` is only set for `.album` and holds the
/// album's PhotoKit local identifier, so the album can be fetched again on the next launch.
/// `year` is only set for `.year` and holds the calendar year the scope covers.
///
/// Neither an album nor a year scope records whether it is limited to videos: that always matches
/// the page the session belongs to, so `CullSessionKind` decides it on restore.
///
/// `title` never carries a count. A count goes stale as soon as the photo library changes, and this
/// value is both written to the progress file and shown in the bottom bar.
struct CullScope: Codable, Equatable {
    enum Kind: String, Codable {
        case allPhotos
        case allVideos
        case album
        case year
    }

    var kind: Kind
    var title: String
    var albumIdentifier: String?
    /// Only set for `.year`.
    ///
    /// Progress files written before year scopes existed have no `year` key, which decodes to nil.
    /// Their `kind` can never be `.year`, so no migration is needed to read them.
    var year: Int?

    static func allPhotos() -> CullScope {
        CullScope(kind: .allPhotos, title: "所有照片")
    }

    static func allVideos() -> CullScope {
        CullScope(kind: .allVideos, title: "所有视频")
    }

    static func album(identifier: String, title: String) -> CullScope {
        CullScope(kind: .album, title: title, albumIdentifier: identifier)
    }

    static func year(_ year: Int) -> CullScope {
        CullScope(kind: .year, title: "\(year) 年", year: year)
    }

    /// The scope a page falls back to: when nothing was saved, or when a saved album is gone.
    static func `default`(for kind: CullSessionKind) -> CullScope {
        kind == .videos ? .allVideos() : .allPhotos()
    }
}

/// How the clean-up list is ordered.
///
/// Switching the order keeps every mark, because marks are keyed by identifier rather than by
/// position; only the current position has to be found again, through
/// `CullSession.positionAnchors(limit:)` and `CullSession.moveToFirstSurviving(of:)`.
enum CullSortOrder: String, Codable, CaseIterable {
    case newestFirst
    case oldestFirst

    static let `default` = CullSortOrder.newestFirst

    var title: String {
        switch self {
        case .newestFirst: return "最新优先"
        case .oldestFirst: return "最旧优先"
        }
    }

    var sortDescriptors: [NSSortDescriptor] {
        [NSSortDescriptor(key: "creationDate", ascending: self == .oldestFirst)]
    }
}
