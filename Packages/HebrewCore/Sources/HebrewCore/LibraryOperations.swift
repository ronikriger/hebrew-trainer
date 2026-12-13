import Foundation

public enum DayKey {
    /// "2026-12-11" in the given calendar's time zone.
    public static func of(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

public struct ReviewOutcome: Sendable {
    public var wordID: String
    public var grade: Grade
    public var correct: Bool
    public var phaseBefore: CardPhase
    public var card: CardState
    /// True the first time a word crosses into "known".
    public var becameKnown: Bool
}

public extension Library {

    // MARK: reviewing

    /// Applies a graded review to a word, logs it, and counts new-word introductions.
    @discardableResult
    mutating func review(
        _ id: String,
        grade: Grade,
        correct: Bool,
        kind: QuestionKind?,
        surface: Surface,
        seconds: Double?,
        at now: Date,
        scheduler: Scheduler,
        calendar: Calendar = .current
    ) -> ReviewOutcome? {
        guard let i = index(of: id) else { return nil }
        let before = words[i].card
        let wasKnown = words[i].maturity(knownThreshold: settings.knownThresholdDays) == .known
        let seed = id.stableSeed &+ UInt64(before.reps)
        words[i].card = scheduler.review(before, grade: grade, at: now, seed: seed)
        if before.phase == .new {
            newIntroduced[DayKey.of(now, calendar: calendar), default: 0] += 1
        }
        logs.append(ReviewLog(wordID: id, date: now, grade: grade, correct: correct, kind: kind, surface: surface, seconds: seconds, phaseBefore: before.phase))
        if logs.count > Library.maxLogs { logs.removeFirst(logs.count - Library.maxLogs) }
        let isKnown = words[i].maturity(knownThreshold: settings.knownThresholdDays) == .known
        return ReviewOutcome(wordID: id, grade: grade, correct: correct, phaseBefore: before.phase, card: words[i].card, becameKnown: isKnown && !wasKnown)
    }

    // MARK: queues

    func dueWords(at now: Date, scheduler: Scheduler) -> [Word] {
        activeWords
            .filter { $0.card.isDue(at: now) }
            .sorted { a, b in
                // Day-one steps first, then the words closest to being forgotten.
                let aStep = a.card.phase == .learning || a.card.phase == .relearning
                let bStep = b.card.phase == .learning || b.card.phase == .relearning
                if aStep != bStep { return aStep }
                if aStep { return a.card.due < b.card.due }
                return scheduler.retrievability(a.card, at: now) < scheduler.retrievability(b.card, at: now)
            }
    }

    func newWordsIntroduced(on now: Date, calendar: Calendar = .current) -> Int {
        newIntroduced[DayKey.of(now, calendar: calendar)] ?? 0
    }

    func newWordsLeftToday(at now: Date, calendar: Calendar = .current) -> Int {
        max(0, settings.newWordsPerDay - newWordsIntroduced(on: now, calendar: calendar))
    }

    /// New words in teaching order: your own words first (newest first), then starter packs in order.
    func newWordsInOrder() -> [Word] {
        let fresh = activeWords.filter { $0.card.phase == .new }
        let own = fresh.filter(\.isOwn).sorted { $0.addedAt > $1.addedAt }
        let packOrder = settings.enabledPacks
        let starter = fresh.filter { !$0.isOwn }.enumerated().sorted { a, b in
            let ia = packOrder.firstIndex(of: a.element.pack ?? "") ?? Int.max
            let ib = packOrder.firstIndex(of: b.element.pack ?? "") ?? Int.max
            return ia != ib ? ia < ib : a.offset < b.offset
        }.map(\.element)
        return own + starter
    }

    /// Seen words with the lowest predicted recall: safe extra practice.
    func weakestWords(at now: Date, scheduler: Scheduler, excludingReviewedWithin seconds: TimeInterval = 600) -> [Word] {
        activeWords
            .filter { $0.card.phase != .new }
            .filter { w in w.card.lastReview.map { now.timeIntervalSince($0) > seconds } ?? true }
            .sorted { scheduler.retrievability($0.card, at: now) < scheduler.retrievability($1.card, at: now) }
    }

    /// The single most useful word to show on a widget or notification right now.
    func spotlightWord(at now: Date, scheduler: Scheduler, tag: String? = nil) -> Word? {
        let match: (Word) -> Bool = { tag == nil || $0.tags.contains(tag!) }
        if let w = dueWords(at: now, scheduler: scheduler).first(where: match) { return w }
        if newWordsLeftToday(at: now) > 0, let w = newWordsInOrder().first(where: match) { return w }
        return weakestWords(at: now, scheduler: scheduler, excludingReviewedWithin: 0).first(where: match)
            ?? activeWords.first(where: match)
    }

    // MARK: words

    struct AddResult: Sendable {
        public var added: [String]
        public var duplicates: Int
        public var restored: Int
    }

    /// Adds imported words, skipping ones already in the library (by unvocalized spelling).
    @discardableResult
    mutating func add(_ items: [ImportedWord], source: WordSource, pack: String? = nil, extraTags: [String] = [], at now: Date = Date()) -> AddResult {
        var existing: [String: Int] = [:]
        for (i, w) in words.enumerated() { existing[w.key] = i }
        var result = AddResult(added: [], duplicates: 0, restored: 0)
        for (n, item) in items.enumerated() {
            let probe = Word(hebrew: item.hebrew, plain: item.plain, meaning: item.meaning)
            if let i = existing[probe.key] {
                if words[i].suspended {
                    words[i].suspended = false
                    result.restored += 1
                } else {
                    // Merge anything new the import brings, without touching progress.
                    if words[i].transliteration.isEmpty { words[i].transliteration = item.transliteration }
                    if words[i].notes.isEmpty { words[i].notes = item.notes }
                    if words[i].memoryHook.isEmpty { words[i].memoryHook = item.memoryHook }
                    if let ex = item.example, !words[i].examples.contains(ex) { words[i].examples.append(ex) }
                    result.duplicates += 1
                }
                continue
            }
            var w = Word(
                hebrew: item.hebrew,
                plain: item.plain,
                transliteration: item.transliteration,
                meaning: item.meaning,
                notes: item.notes,
                examples: item.example.map { [$0] } ?? [],
                tags: Array(Set(item.tags + extraTags)).sorted(),
                pack: pack,
                source: source,
                // Newest first: keep the pasted order by spacing timestamps a millisecond apart.
                addedAt: now.addingTimeInterval(-Double(n) / 1000),
                memoryHook: item.memoryHook
            )
            if source == .starter, let pack { w.id = "\(pack).\(n + 1)" }
            words.append(w)
            existing[w.key] = words.count - 1
            result.added.append(w.id)
        }
        return result
    }

    mutating func enablePack(_ pack: StarterPack, at now: Date = Date()) {
        if !settings.enabledPacks.contains(pack.id) { settings.enabledPacks.append(pack.id) }
        // Re-enabling a pack restores its suspended words.
        for i in words.indices where words[i].pack == pack.id { words[i].suspended = false }
        let missing = pack.words.enumerated().filter { item in !words.contains { $0.id == "\(pack.id).\(item.offset + 1)" } }
        for (offset, item) in missing {
            var w = Word(
                id: "\(pack.id).\(offset + 1)",
                hebrew: item.hebrew, plain: item.plain, transliteration: item.transliteration,
                meaning: item.meaning, notes: item.notes,
                examples: item.example.map { [$0] } ?? [],
                tags: Array(Set(item.tags + pack.tags)).sorted(),
                pack: pack.id, source: .starter, addedAt: now
            )
            if words.contains(where: { $0.key == w.key }) { continue }
            w.addedAt = now
            words.append(w)
        }
    }

    /// Turns a pack off: its untouched words are removed, studied ones are suspended (progress kept).
    mutating func disablePack(_ packID: String) {
        settings.enabledPacks.removeAll { $0 == packID }
        words.removeAll { $0.pack == packID && $0.card.phase == .new && $0.source == .starter }
        for i in words.indices where words[i].pack == packID { words[i].suspended = true }
    }

    mutating func delete(_ id: String) {
        words.removeAll { $0.id == id }
        missions.removeAll { $0.wordID == id }
    }

    mutating func resetProgress() {
        for i in words.indices { words[i].card = CardState() }
        logs.removeAll()
        newIntroduced.removeAll()
        missions.removeAll()
        missionsDay = nil
    }
}
