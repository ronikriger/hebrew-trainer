import Foundation

/// Saves the library on the device. The app, the widgets and the notification actions all use the
/// same files in the App Group container.
///
/// Two files:
/// - `library.json`: your words, settings and missions. Words from the 4,000 list are saved as
///   progress only (their text ships with the app), and untouched ones aren't saved at all.
/// - `logs.jsonl`: every answer, one line each. A new answer is appended, never rewritten.
///
/// Every change is written straight away. Files are replaced atomically (the new file takes the
/// old one's place in one step), so turning the phone off mid-save never leaves half a file, and a
/// file that can't be read is kept aside instead of overwritten.
///
/// The library stays in memory between changes; the files are read again only when another
/// process (a widget, a notification action) has changed them.
public final class LibraryStore: @unchecked Sendable {
    public let url: URL
    public let logsURL: URL
    private let lock = NSLock()
    private let writer = DispatchQueue(label: "HebrewTrainer.LibraryStore.writer", qos: .userInitiated)

    public static let fileName = "library.json"
    public static let logsFileName = "logs.jsonl"

    /// The library as last loaded or saved by this process.
    private var cached: Library?
    /// File stamps when `cached` was in step with the disk.
    private var cachedStamp: Stamp?
    /// Writes queued but not finished: the cache is newer than the disk.
    private var pendingWrites = 0
    /// What the logs file holds: how many entries, and the first and last dates.
    private var logsOnDisk = LogsMark()

    struct Stamp: Equatable {
        var main: Date?
        var mainSize: Int
        var logs: Date?
        var logsSize: Int
    }

    struct LogsMark: Equatable {
        var count = 0
        var first: Date?
        var last: Date?
    }

    public init(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent(Self.fileName)
        logsURL = directory.appendingPathComponent(Self.logsFileName)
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

    // MARK: reading

    public func load() -> Library {
        lock.lock(); defer { lock.unlock() }
        return loadUnlocked()
    }

    private func stamp() -> Stamp {
        let fm = FileManager.default
        let a = try? fm.attributesOfItem(atPath: url.path)
        let b = try? fm.attributesOfItem(atPath: logsURL.path)
        return Stamp(main: a?[.modificationDate] as? Date, mainSize: (a?[.size] as? NSNumber)?.intValue ?? -1,
                     logs: b?[.modificationDate] as? Date, logsSize: (b?[.size] as? NSNumber)?.intValue ?? -1)
    }

    private func loadUnlocked() -> Library {
        if let cached, pendingWrites > 0 || cachedStamp == stamp() { return cached }
        var lib: Library
        var hadEmbeddedLogs = false
        if let data = try? Data(contentsOf: url) {
            if let decoded = try? Self.decoder.decode(Library.self, from: data) {
                lib = decoded
                hadEmbeddedLogs = !lib.logs.isEmpty
            } else {
                // Never overwrite a file we can't read: keep a copy next to it first.
                keepUnreadableCopy(data)
                lib = Library()
            }
        } else {
            lib = Library()
        }
        if hadEmbeddedLogs {
            // Saved by an older version, with the answers inside: they move to logs.jsonl on the next save.
            logsOnDisk = LogsMark()
        } else {
            lib.logs = readLogs()
            logsOnDisk = LogsMark(count: lib.logs.count, first: lib.logs.first?.date, last: lib.logs.last?.date)
        }
        lib.mergeWordList()
        cached = lib
        cachedStamp = stamp()
        return lib
    }

    private func readLogs() -> [ReviewLog] {
        guard var data = try? Data(contentsOf: logsURL), !data.isEmpty else { return [] }
        // One JSON object per line: join them into one array and decode in one go.
        while data.last == 0x0A { data.removeLast() }
        var joined = Data([0x5B])
        joined.reserveCapacity(data.count + 2)
        joined.append(contentsOf: data.map { $0 == 0x0A ? 0x2C : $0 })
        joined.append(0x5D)
        if let logs = try? Self.decoder.decode([ReviewLog].self, from: joined) { return logs }
        // A line was cut short (the phone died mid-write): keep every line that reads.
        return data.split(separator: 0x0A).compactMap { try? Self.decoder.decode(ReviewLog.self, from: Data($0)) }
    }

    /// Copies of save files that couldn't be read, newest first.
    public var unreadableCopies: [URL] {
        let dir = url.deletingLastPathComponent()
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("library-unreadable-") }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private func keepUnreadableCopy(_ data: Data) {
        let stamp = Int(Date().timeIntervalSince1970)
        let copy = url.deletingLastPathComponent().appendingPathComponent("library-unreadable-\(stamp).json")
        if !FileManager.default.fileExists(atPath: copy.path) { try? data.write(to: copy, options: [.atomic]) }
    }

    // MARK: writing

    public func save(_ library: Library) throws {
        lock.lock(); defer { lock.unlock() }
        var lib = library
        lib.mergeWordList()
        cached = lib
        try write(lib)
    }

    /// Load, change, save, as one step. With `background: true` the change is in memory at once and
    /// written on a background queue a moment later (the app uses this, so answering never waits for
    /// the disk); call `flush()` before the app is suspended. Widgets and notification actions write
    /// straight away, because their process can end right after.
    @discardableResult
    public func update(background: Bool = false, _ change: (inout Library) -> Void) -> Library {
        lock.lock(); defer { lock.unlock() }
        var lib = loadUnlocked()
        change(&lib)
        cached = lib
        if background {
            pendingWrites += 1
            writer.async { [self] in
                lock.lock(); defer { lock.unlock() }
                pendingWrites -= 1
                // Later changes are already in `cached`: write the newest once.
                if pendingWrites == 0, let latest = cached { try? write(latest) }
            }
        } else {
            try? write(lib)
        }
        return lib
    }

    /// Waits for background writes to finish.
    public func flush() {
        writer.sync {}
    }

    private func write(_ library: Library) throws {
        // Answers first, so the words file never refers to answers that aren't on disk.
        try writeLogs(library.logs)
        var main = library.compactedForSaving()
        main.logs = []
        let data = try Self.encoder.encode(main)
        try data.write(to: url, options: [.atomic])
        cachedStamp = stamp()
    }

    private func writeLogs(_ logs: [ReviewLog]) throws {
        let mark = logsOnDisk
        let canAppend = mark.count > 0 && mark.count <= logs.count
            && logs.first?.date == mark.first && logs[mark.count - 1].date == mark.last
        if canAppend && mark.count == logs.count { return }
        var data = Data()
        for log in canAppend ? logs[mark.count...] : logs[...] {
            data.append(try Self.encoder.encode(log))
            data.append(0x0A)
        }
        if canAppend, let handle = try? FileHandle(forWritingTo: logsURL) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        } else {
            try data.write(to: logsURL, options: [.atomic])
        }
        logsOnDisk = LogsMark(count: logs.count, first: logs.first?.date, last: logs.last?.date)
    }

    public var lastModified: Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    // MARK: backups

    public static func backupData(_ library: Library) throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return try e.encode(library.compactedForSaving())
    }

    public static func restore(from data: Data) throws -> Library {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        var lib: Library
        if let decoded = try? d.decode(Library.self, from: data) {
            lib = decoded
        } else {
            lib = try decoder.decode(Library.self, from: data)
        }
        lib.mergeWordList()
        return lib
    }
}
