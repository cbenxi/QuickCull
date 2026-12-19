import Foundation

/// Reads and writes the clean-up progress file.
///
/// Sessions depend on this protocol rather than the file system, so tests can run against an
/// in-memory store, the same way `TagStore` accepts a nil `UserDefaults`.
protocol CullProgressStoring: AnyObject {
    /// The saved progress, or nil when there is nothing usable to restore.
    func load() -> CullProgressFile?
    /// Best effort. A failed write is ignored: the app keeps working without persistence (PRD R10).
    func save(_ file: CullProgressFile)
}

/// Keeps progress in memory only. Used by unit tests and by UI test runs.
final class InMemoryCullProgressStore: CullProgressStoring {
    private var file: CullProgressFile?

    init(file: CullProgressFile? = nil) {
        self.file = file
    }

    func load() -> CullProgressFile? { file }

    func save(_ file: CullProgressFile) { self.file = file }
}

/// Stores progress as a JSON file in Application Support.
///
/// Application Support rather than Documents: this is the app's own state, not something the user
/// should find in the Files app.
///
/// The file is excluded from iCloud and iTunes backups (PRD R7): restoring a backup onto a new
/// phone renumbers every photo, so saved marks would all point at identifiers that no longer exist.
final class FileCullProgressStore: CullProgressStoring {
    private let fileURL: URL

    /// Returns nil when Application Support is unreachable. Callers fall back to an in-memory store,
    /// so the app still runs — it just does not persist progress.
    init?(fileName: String = "cull-progress.json") {
        guard let support = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }

        let directory = support.appendingPathComponent("QuickCull", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent(fileName)
    }

    /// Test seam: lets tests point a real file store at a temporary directory.
    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func load() -> CullProgressFile? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return CullProgressDecoding.decode(data)
    }

    func save(_ file: CullProgressFile) {
        guard let data = try? JSONEncoder().encode(file) else { return }
        do {
            // Atomic: a process killed mid-write leaves the previous file, never half a JSON.
            try data.write(to: fileURL, options: .atomic)
            excludeFromBackup()
        } catch {
            // Disk full or sandbox unwritable. This run simply does not persist (PRD R10).
        }
    }

    /// Must run after a successful write: the flag cannot be set on a file that does not exist yet.
    private func excludeFromBackup() {
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

/// Decoding that never throws: a damaged or unknown file means "nothing to restore" (PRD R17).
enum CullProgressDecoding {
    static func decode(_ data: Data) -> CullProgressFile? {
        let decoder = JSONDecoder()

        // Check the version before anything else. An unknown version means a newer build wrote
        // this file, and guessing at its shape is worse than starting fresh.
        guard let probe = try? decoder.decode(VersionProbe.self, from: data),
              probe.version == CullProgressFile.currentVersion else { return nil }
        guard let raw = try? decoder.decode(RawFile.self, from: data) else { return nil }

        var file = CullProgressFile()
        for (key, value) in raw.records {
            // One damaged page must not cost the other page its progress.
            guard CullSessionKind(rawValue: key) != nil,
                  let encoded = try? JSONEncoder().encode(value),
                  let record = try? decoder.decode(CullProgressRecord.self, from: encoded)
            else { continue }
            file.records[key] = record
        }

        return file.records.isEmpty ? nil : file
    }

    private struct VersionProbe: Decodable {
        let version: Int
    }

    private struct RawFile: Decodable {
        let records: [String: AnyCodableValue]
    }
}

/// A minimal JSON value, used only to hold one record's raw shape so it can be decoded on its own.
/// Decoding a record separately is what keeps a damaged page from failing the whole file.
///
/// Numbers round-trip through `Double`. The record schema has no numeric fields, so nothing loses
/// precision today; revisit if one is ever added.
private enum AnyCodableValue: Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([AnyCodableValue])
    case object([String: AnyCodableValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([AnyCodableValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: AnyCodableValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}
