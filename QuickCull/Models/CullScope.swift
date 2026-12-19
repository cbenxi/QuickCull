import Foundation

/// A clean-up scope that can be rebuilt after a cold start.
///
/// `title` is what the bottom bar shows. `albumIdentifier` is only set for `.album` and holds the
/// album's PhotoKit local identifier, so the album can be fetched again on the next launch.
///
/// An album scope does not record whether it is limited to videos: that always matches the page the
/// session belongs to, so `CullSessionKind` decides it on restore.
struct CullScope: Codable, Equatable {
    enum Kind: String, Codable {
        case allPhotos
        case allVideos
        case album
    }

    var kind: Kind
    var title: String
    var albumIdentifier: String?

    static func allPhotos() -> CullScope {
        CullScope(kind: .allPhotos, title: "所有照片")
    }

    static func allVideos() -> CullScope {
        CullScope(kind: .allVideos, title: "所有视频")
    }

    static func album(identifier: String, title: String) -> CullScope {
        CullScope(kind: .album, title: title, albumIdentifier: identifier)
    }

    /// The scope a page falls back to: when nothing was saved, or when a saved album is gone.
    static func `default`(for kind: CullSessionKind) -> CullScope {
        kind == .videos ? .allVideos() : .allPhotos()
    }
}

/// How the clean-up list is ordered.
///
/// The scope sheet will let the user switch this (PRD section 16.2). Switching the order keeps every
/// mark, because marks are keyed by identifier rather than by position; only the current position
/// has to be found again, through `CullSession.positionAnchors(limit:)` and
/// `CullSession.moveToFirstSurviving(of:)`.
enum CullSortOrder: String, Codable, CaseIterable {
    case newestFirst
    case oldestFirst

    static let `default` = CullSortOrder.newestFirst

    var sortDescriptors: [NSSortDescriptor] {
        [NSSortDescriptor(key: "creationDate", ascending: self == .oldestFirst)]
    }
}
