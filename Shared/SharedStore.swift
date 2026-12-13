import Foundation
import HebrewCore

/// Storage shared by the app, the widgets and notification actions (App Group container).
enum SharedStore {
    /// Set in Info.plist (AppGroupID) from the APP_GROUP_ID build setting in project.yml.
    static let groupID: String = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String
        ?? "group.com.example.hebrewtrainer"

    static let directory: URL = {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
            return url
        }
        // Without the entitlement (e.g. a misconfigured build) fall back to the app's own folder.
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HebrewTrainer", isDirectory: true)
    }()

    static let store = LibraryStore(directory: directory)

    static var defaults: UserDefaults { UserDefaults(suiteName: groupID) ?? .standard }

    static func scheduler(for library: Library) -> Scheduler {
        Scheduler(settings: library.settings)
    }

    /// A one-tap review from a widget or a notification: knew it = good, didn't = again.
    @discardableResult
    static func quickReview(wordID: String, correct: Bool, surface: Surface, at now: Date = Date()) -> ReviewOutcome? {
        var outcome: ReviewOutcome?
        store.update { lib in
            outcome = lib.review(
                wordID,
                grade: correct ? .good : .again,
                correct: correct,
                // A self-report ("I knew it") reschedules the word but isn't a mastery check.
                kind: nil,
                surface: surface,
                seconds: nil,
                at: now,
                scheduler: scheduler(for: lib)
            )
        }
        return outcome
    }
}

/// Small bits of widget state that live outside the library file.
enum WidgetState {
    private static let revealedKey = "widget.revealed"
    private static let resultKey = "widget.lastResult"

    /// The word whose meaning the widget is currently showing.
    static var revealedWordID: String? {
        get { SharedStore.defaults.string(forKey: revealedKey) }
        set { SharedStore.defaults.set(newValue, forKey: revealedKey) }
    }

    struct LastResult: Codable {
        var wordID: String
        var correct: Bool
        var hebrew: String
        var meaning: String
        var nextDue: Date
        var at: Date
    }

    /// Feedback shown on the widget for a short while after an answer.
    static var lastResult: LastResult? {
        get {
            guard let data = SharedStore.defaults.data(forKey: resultKey) else { return nil }
            return try? JSONDecoder().decode(LastResult.self, from: data)
        }
        set {
            SharedStore.defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: resultKey)
        }
    }
}

/// Where the app should go next time it comes to the foreground (set by Shortcuts and notifications).
enum PendingRoute {
    private static let key = "app.pendingRoute"

    static func set(_ url: URL) { SharedStore.defaults.set(url.absoluteString, forKey: key) }

    static func take() -> URL? {
        guard let s = SharedStore.defaults.string(forKey: key) else { return nil }
        SharedStore.defaults.removeObject(forKey: key)
        return URL(string: s)
    }
}

/// Deep links: hebrewtrainer://session, //extra, //situation/army, //word/<id>, //add?text=...
enum DeepLink {
    static let scheme = "hebrewtrainer"

    static var session: URL { URL(string: "\(scheme)://session")! }
    static var extra: URL { URL(string: "\(scheme)://extra")! }
    static func situation(_ id: String) -> URL { URL(string: "\(scheme)://situation/\(id)")! }
    static func word(_ id: String) -> URL {
        URL(string: "\(scheme)://word/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)")!
    }
}

extension Date {
    /// "now", "in 10 min", "in 3 h", "tomorrow", "in 4 days".
    func relativeComeback(from now: Date = Date()) -> String {
        let d = timeIntervalSince(now)
        if d <= 30 { return "now" }
        let m = Int((d / 60).rounded())
        if m < 60 { return "in \(m) min" }
        let h = Int((d / 3600).rounded())
        if h < 20 { return "in \(h) h" }
        let days = Int((d / 86_400).rounded())
        if days <= 1 { return "tomorrow" }
        if days < 60 { return "in \(days) days" }
        let months = Int((Double(days) / 30).rounded())
        return "in \(months) months"
    }
}
