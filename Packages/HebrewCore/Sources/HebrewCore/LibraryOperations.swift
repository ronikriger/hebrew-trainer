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
    /// True when this answer made the word mastered (or mastered again after a slip).
    public var becameMastered: Bool = false
    /// Set when a mastered or "knew it" word was missed.
    public var slipped: Slip? = nil
    /// The way of knowing this answer showed for the first time.
    public var gained: Side? = nil
    /// The way a miss wiped.
    public var wiped: Side? = nil
}

public extension Library {

    // MARK: reviewing

    /// Applies a graded review to a word, logs it, counts new-word introductions, and moves the
    /// word towards mastery.
    ///
    /// A right answer without a hint counts as a check for its kind on that day, unless its way is
    /// blocked that day (missed today, or the day you met the word). A miss wipes that way's checks.
    /// Your own sentence (`.sentence`) or `use` (a real-life mission) counts as using it.
    /// Self-reports (`kind: nil`) only reschedule.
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
        hinted: Bool = false,
        use: Bool = false,
        calendar: Calendar = .current
    ) -> ReviewOutcome? {
        guard let i = index(of: id) else { return nil }
        let before = words[i].card
        let wasKnown = words[i].maturity(knownThreshold: settings.knownThresholdDays) == .known
        let wasMastered = words[i].isMastered
        // The answer changes the memory of the way it tested (a self-report from a widget or notification: the
        // meaning). Your own sentence and real-life use go into the record but don't move the schedule.
        let way: Side? = kind == .sentence || use ? nil : kind.map { Mastery.side(of: $0) } ?? .meaning
        let code = RecordEntry.code(for: kind, widget: kind == nil, use: use)
        let waysBefore = words[i].ways
        let entry = RecordEntry(t: Int(now.timeIntervalSince1970.rounded()), code: code, g: grade.rawValue, x: min(6000, Int(((seconds ?? 0) * 10).rounded())))
        var rec = words[i].record, base = words[i].recordBase
        AnswerRecord.log(entry, to: &rec, base: &base, before: waysBefore, scheduler: scheduler)
        words[i].record = rec
        words[i].recordBase = base
        if let way {
            let seed = (id + way.rawValue).stableSeed &+ UInt64(waysBefore[way].reps)
            words[i].ways = scheduler.answer(waysBefore, way: way, grade: grade, at: now, seed: seed)
            words[i].card = scheduler.summary(words[i].ways, startOfDay: calendar.startOfDay(for: now))
            if waysBefore.m.phase == .new {
                newIntroduced[DayKey.of(now, calendar: calendar), default: 0] += 1
            }
        }
        var entryLog = ReviewLog(wordID: id, date: now, grade: grade, correct: correct, kind: kind, surface: surface, seconds: seconds, phaseBefore: before.phase)
        if let way { entryLog.young = waysBefore[way].phase == .review && waysBefore[way].stability < 21 }
        logs.append(entryLog)
        // Trim in chunks, so the history file is rewritten once in a while, not on every answer.
        if logs.count > Library.maxLogs { logs.removeFirst(logs.count - Library.maxLogs + 2_000) }

        // Mastery.
        let day = MasteryDay.number(of: now, calendar: calendar)
        var m = words[i].mastery
        var slipped: Slip?
        var wiped: Side?
        let side = kind.flatMap(Mastery.side(of:))
        let sidesBefore = m.sides
        let learning = m.masteredAt == nil && !m.knew
        // The day you meet a word, you've just seen the answer: that day's answers don't count yet.
        if before.phase == .new && learning { m.block("mcr", on: day) }
        if correct && !hinted {
            if let kind, let side, !m.isBlocked(side, on: day), !m.checks.contains(where: { $0.day == day && $0.kind == kind }) {
                m.checks.append(MasteryCheck(day: day, kind: kind))
                if m.checks.count > Mastery.maxChecks { m.checks.removeFirst(m.checks.count - Mastery.maxChecks) }
            }
            if kind == .sentence || use, m.usedOn == nil { m.usedOn = day }
            if let s = m.slippedOn, day > s { m.slippedOn = nil }
        } else if !correct {
            // A miss shows this way isn't solid yet: its earlier right answers stop counting, and so do more today.
            if let side, learning {
                if m.checks.contains(where: { Mastery.side(of: $0.kind) == side }) {
                    m.checks.removeAll { Mastery.side(of: $0.kind) == side }
                    wiped = side
                }
                m.block(side.rawValue, on: day)
            }
            if before.phase == .review {
                if m.knew {
                    m.knewAt = nil
                    m.masteredAt = nil
                    slipped = .knew
                } else if m.masteredAt != nil && m.slippedOn == nil {
                    m.slippedOn = day
                    slipped = .mastered
                }
            }
        }
        let gained = side.flatMap { !sidesBefore.contains($0) && m.sides.contains($0) ? $0 : nil }
        m.sortedUnknown = m.sortedUnknown && words[i].card.phase == .new
        m.update(at: now)
        words[i].mastery = m

        let isKnown = words[i].maturity(knownThreshold: settings.knownThresholdDays) == .known
        return ReviewOutcome(wordID: id, grade: grade, correct: correct, phaseBefore: before.phase, card: words[i].card,
                             becameKnown: isKnown && !wasKnown, becameMastered: !wasMastered && words[i].isMastered, slipped: slipped,
                             gained: gained, wiped: wiped)
    }

    /// Roots of words you know: said you knew, mastered, or whose meaning is in long-term review.
    func knownRoots() -> Set<String> {
        var s = Set<String>()
        for w in words where !w.root.isEmpty && (w.mastery.knew || w.isMastered || w.ways.m.phase == .review) { s.insert(w.root) }
        return s
    }

    /// Other words with the same root.
    public func family(of word: Word) -> [Word] {
        guard !word.root.isEmpty else { return [] }
        return words.filter { $0.root == word.root && $0.id != word.id }
    }

    /// Normalized spellings of the words you might type by mistake → their id (the first word with each spelling).
    func otherSpellings(than id: String) -> [String: String] {
        var m: [String: String] = [:]
        for w in words where !w.suspended {
            let k = Judge.key(w.unvocalized)
            if !k.isEmpty, m[k] == nil { m[k] = w.id }
        }
        return m
    }

    // MARK: queues

    func dueWords(at now: Date, scheduler: Scheduler) -> [Word] {
        words
            .filter { !$0.suspended && $0.card.isDue(at: now) }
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
        newWordPlan(at: now, calendar: calendar).count
    }

    /// Today's new words: your setting at most, fewer while reviews pile up beyond what you usually answer in a day,
    /// or while recently learned words keep slipping (see `NewWordPlan`).
    public func newWordPlan(at now: Date, calendar: Calendar = .current) -> NewWordPlan {
        let today = calendar.startOfDay(for: now)
        var perDay = [Int](repeating: 0, count: 15)
        var young = (n: 0, ok: 0)
        for l in logs.reversed() {
            let d = calendar.dateComponents([.day], from: calendar.startOfDay(for: l.date), to: today).day ?? 99
            if d > 14 { break }
            if d < 0 { continue }
            perDay[14 - d] += 1
            if d <= 7, l.young { young.n += 1; if l.correct { young.ok += 1 } }
        }
        let due = words.reduce(0) { $0 + (!$1.suspended && $1.card.phase != .new && $1.card.due <= now ? 1 : 0) }
        return NewWordPlan.make(setting: settings.newWordsPerDay, introduced: newWordsIntroduced(on: now, calendar: calendar), due: due,
                                answeredToday: perDay[14], capacity: NewWordPlan.capacity(Array(perDay[0..<14])), young: young)
    }

    /// New words in teaching order: your own words first (newest first), then the 4,000 by
    /// frequency, with one situation phrase after every four. Words you said you knew never appear.
    func newWordsInOrder() -> [Word] {
        let fresh = words.filter { !$0.suspended && $0.card.phase == .new && !$0.mastery.knew }
        let own = fresh.filter(\.isOwn).sorted { $0.addedAt > $1.addedAt }
        var ranked = fresh.filter { !$0.isOwn && $0.rank != nil }.sorted { ($0.rank ?? .max) < ($1.rank ?? .max) }
        let packOrder = settings.enabledPacks
        let phrases = fresh.filter { !$0.isOwn && $0.rank == nil }.enumerated().sorted { a, b in
            let ia = packOrder.firstIndex(of: a.element.pack ?? "") ?? Int.max
            let ib = packOrder.firstIndex(of: b.element.pack ?? "") ?? Int.max
            return ia != ib ? ia < ib : a.offset < b.offset
        }.map(\.element)
        // Of the next 30, words whose family you already know come first: the root you know makes them easier.
        let head = Array(ranked.prefix(30))
        let known = knownRoots()
        let fam = head.filter { !$0.root.isEmpty && known.contains($0.root) }
        if !fam.isEmpty { ranked.replaceSubrange(0..<head.count, with: fam + head.filter { $0.root.isEmpty || !known.contains($0.root) }) }
        var out = own
        out.reserveCapacity(fresh.count)
        var p = 0
        for (n, w) in ranked.enumerated() {
            out.append(w)
            if n % 4 == 3, p < phrases.count { out.append(phrases[p]); p += 1 }
        }
        out.append(contentsOf: phrases[p...])
        return out
    }

    /// Seen words with the lowest predicted recall: safe extra practice.
    func weakestWords(at now: Date, scheduler: Scheduler, excludingReviewedWithin seconds: TimeInterval = 600) -> [Word] {
        words
            .filter { !$0.suspended && $0.card.phase != .new }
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
        // When spellings repeat, your own word wins, then the most common list word.
        func preferred(_ a: Word, over b: Word) -> Bool {
            if a.isOwn != b.isOwn { return a.isOwn }
            return (a.rank ?? .max) < (b.rank ?? .max)
        }
        for (i, w) in words.enumerated() {
            if let j = existing[w.key], !preferred(w, over: words[j]) { continue }
            existing[w.key] = i
        }
        var result = AddResult(added: [], duplicates: 0, restored: 0)
        for (n, item) in items.enumerated() {
            let probe = Word(hebrew: item.hebrew, plain: item.plain, meaning: item.meaning)
            if let i = existing[probe.key], source != .starter, !words[i].isOwn, words[i].rank != nil, words[i].card.phase == .new {
                // On the 4,000 list but not started: it becomes your word, so it's taught first.
                words[i].source = source
                words[i].suspended = false
                words[i].addedAt = now.addingTimeInterval(-Double(n) / 1000)
                if !item.meaning.isEmpty { words[i].meaning = item.meaning }
                if !item.transliteration.isEmpty { words[i].transliteration = item.transliteration }
                if !item.notes.isEmpty { words[i].notes = item.notes }
                if !item.memoryHook.isEmpty { words[i].memoryHook = item.memoryHook }
                if let ex = item.example, !words[i].examples.contains(ex) { words[i].examples.insert(ex, at: 0) }
                words[i].tags = Array(Set(words[i].tags + item.tags + extraTags)).sorted()
                words[i].mastery.sortedUnknown = false
                result.added.append(words[i].id)
                continue
            }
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

    /// Deletes a word. Words on the 4,000 list are hidden instead, so they don't come back.
    mutating func delete(_ id: String) {
        if let i = index(of: id), words[i].rank != nil {
            words[i].suspended = true
        } else {
            words.removeAll { $0.id == id }
        }
        missions.removeAll { $0.wordID == id }
    }

    mutating func resetProgress() {
        for i in words.indices {
            words[i].card = CardState()
            words[i].mastery = Mastery()
            words[i].ways = Ways()
            words[i].record = []
            words[i].recordBase = RecordBase(t: Int(Date().timeIntervalSince1970), ways: Ways(), reset: true)
        }
        logs.removeAll()
        newIntroduced.removeAll()
        missions.removeAll()
        missionsDay = nil
    }
}
