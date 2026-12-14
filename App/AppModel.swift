import SwiftUI
import Observation
import WidgetKit
import HebrewCore

struct SessionRequest: Identifiable, Hashable {
    let id = UUID()
    var mode: SessionMode
    var title: String
}

/// App-wide state. The library lives on disk (shared with the widgets); every change goes
/// through `mutate`, which reloads, applies, saves, and then refreshes widgets and notifications.
@MainActor
@Observable
final class AppModel {
    enum Tab: Hashable { case today, words, progress, settings }

    private(set) var library: Library {
        didSet { refreshNumbers(); revision &+= 1 }
    }
    /// Goes up with every change to the library, so screens can keep work between changes.
    @ObservationIgnored private(set) var revision = 0
    /// Worked out once per change, not on every redraw.
    private(set) var stats: Stats
    private(set) var mastery: MasteryStats
    var selectedTab: Tab = .today
    var showSort = false
    var activeSession: SessionRequest?
    var wordPath: [String] = []
    var showAddWords = false
    var addWordsPrefill: String = ""
    var banner: String?

    let store = SharedStore.store
    let speech = Speech()
    /// Sync with the web app and your other devices, when you've turned it on.
    let sync = GistSync()

    init() {
        let lib = SharedStore.store.load()
        library = lib
        stats = lib.stats(at: Date(), scheduler: Scheduler(settings: lib.settings))
        mastery = lib.masteryStats()
        sync.model = self
    }

    private func refreshNumbers() {
        stats = library.stats(at: Date(), scheduler: scheduler)
        mastery = library.masteryStats()
    }

    /// Words in each stage over the last 30 days. Replaying the answer history is the costliest
    /// number in the app, so it's worked out once per change and only when Progress asks.
    var stageHistory: [StageDay] {
        if let cached = stageCache, cached.reps == library.logs.count { return cached.days }
        let days = library.stageHistory(days: 30, at: Date(), scheduler: scheduler)
        stageCache = (library.logs.count, days)
        return days
    }
    @ObservationIgnored private var stageCache: (reps: Int, days: [StageDay])?

    /// What each word is searched by. Made when the Words screen first searches, then kept;
    /// after a change only words whose text changed are redone.
    func searchKeys() -> [String: WordSearch.Keys] {
        if let c = searchCache, c.rev == revision { return c.keys }
        let old = searchCache?.keys ?? [:]
        var keys = [String: WordSearch.Keys](minimumCapacity: library.words.count)
        for w in library.words {
            if let k = old[w.id], k.source == WordSearch.source(of: w) { keys[w.id] = k } else { keys[w.id] = WordSearch.keys(for: w) }
        }
        searchCache = (revision, keys)
        return keys
    }
    @ObservationIgnored private var searchCache: (rev: Int, keys: [String: WordSearch.Keys])?

    /// Learning words that have shown 2 or more ways and still need a sentence of your own.
    var wordsNeedingUse: [String] {
        library.words.filter { !$0.suspended && $0.mastery.needsUse && $0.mastery.checkCount >= 2 }.map(\.id)
    }

    var settings: LearnerSettings { library.settings }
    var scheduler: Scheduler { Scheduler(settings: library.settings) }
    var engine: QuizEngine { QuizEngine(settings: library.settings, canSpeak: speech.hasHebrewVoice) }
    var needsOnboarding: Bool { !library.settings.onboarded }

    // MARK: changes

    /// Applies a change at once and saves it in the background, so answering never waits for the
    /// disk. `flush()` runs when the app goes to the background.
    @discardableResult
    func mutate<T>(_ change: (inout Library) -> T) -> T {
        var result: T?
        library = store.update(background: true) { lib in result = change(&lib) }
        didChange()
        return result!
    }

    /// Finishes any background save. Called when the app leaves the screen.
    func flush() {
        store.flush()
    }

    func updateSettings(_ change: (inout LearnerSettings) -> Void) {
        mutate { change(&$0.settings) }
    }

    private func didChange() {
        sync.noteChange()
        WidgetCenter.shared.reloadAllTimelines()
        Notifications.shared.rescheduleSoon(library: library)
    }

    func reload() {
        library = store.load()
        // A new day: make today's missions (saved, so the widget shows the same ones).
        if library.settings.onboarded, library.missionsDay != DayKey.of(Date()) {
            mutate { $0.refreshMissions(at: Date()) }
        }
    }

    func becameActive() {
        reload()
        sync.appOpened()
        if let url = PendingRoute.take() { handle(url: url) }
        Notifications.shared.rescheduleSoon(library: library)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func flash(_ message: String) {
        banner = message
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if banner == message { banner = nil }
        }
    }

    // MARK: sessions

    func startSession(_ mode: SessionMode = .standard) {
        let title: String
        switch mode {
        case .standard: title = "30 seconds"
        case .extra: title = "Extra practice"
        case .situation(let id): title = Situation.find(id)?.title ?? "Situation"
        case .words(let ids): title = ids.count == 1 ? "One word" : "Practice"
        case .sentences: title = "Your sentences"
        case .all: title = "Everything due"
        }
        activeSession = SessionRequest(mode: mode, title: title)
    }

    // MARK: words

    func addWords(_ items: [ImportedWord], tags: [String] = []) -> Library.AddResult {
        mutate { $0.add(items, source: .imported, extraTags: tags) }
    }

    func speak(_ text: String) {
        speech.speak(text, rate: library.settings.speechRate)
    }

    // MARK: deep links

    func handle(url: URL) {
        guard url.scheme == DeepLink.scheme else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        switch url.host() {
        case "session": startSession(.standard)
        case "extra": startSession(.extra)
        case "situation":
            if let id = parts.first, Situation.find(id) != nil { startSession(.situation(id)) }
        case "quiz":
            if let id = parts.first?.removingPercentEncoding, library.word(id) != nil { startSession(.words([id])) }
        case "word":
            if let id = parts.first?.removingPercentEncoding, library.word(id) != nil {
                activeSession = nil
                selectedTab = .words
                wordPath = [id]
            }
        case "add":
            let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "text" }?.value ?? ""
            addWordsPrefill = text
            selectedTab = .words
            showAddWords = true
        default:
            break
        }
    }
}
