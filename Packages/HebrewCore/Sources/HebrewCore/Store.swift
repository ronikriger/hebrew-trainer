import Foundation

/// Saves the whole library as one JSON file. The app, the widgets and the notification actions
/// all use the same file in the App Group container, so every write reloads first.
public final class LibraryStore: @unchecked Sendable {
    public let url: URL
    private let lock = NSLock()

    public static let fileName = "library.json"

    public init(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent(Self.fileName)
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    public func load() -> Library {
        lock.lock(); defer { lock.unlock() }
        return loadUnlocked()
    }

    private func loadUnlocked() -> Library {
        guard let data = try? Data(contentsOf: url) else { return Library() }
        return (try? Self.decoder.decode(Library.self, from: data)) ?? Library()
    }

    public func save(_ library: Library) throws {
        lock.lock(); defer { lock.unlock() }
        try saveUnlocked(library)
    }

    private func saveUnlocked(_ library: Library) throws {
        let data = try Self.encoder.encode(library)
        try data.write(to: url, options: [.atomic])
    }

    /// Load, change, save, as one step.
    @discardableResult
    public func update(_ change: (inout Library) -> Void) -> Library {
        lock.lock(); defer { lock.unlock() }
        var lib = loadUnlocked()
        change(&lib)
        try? saveUnlocked(lib)
        return lib
    }

    public var lastModified: Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    // MARK: backups

    public static func backupData(_ library: Library) throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(library)
    }

    public static func restore(from data: Data) throws -> Library {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        if let lib = try? d.decode(Library.self, from: data) { return lib }
        return try decoder.decode(Library.self, from: data)
    }
}
