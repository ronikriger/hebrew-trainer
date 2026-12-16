import Foundation

// MARK: - Grades and card state

/// How well a recall went. Raw values follow FSRS (1...4).
public enum Grade: Int, Codable, CaseIterable, Sendable {
    case again = 1, hard, good, easy
}

public enum CardPhase: String, Codable, Sendable {
    /// Never answered.
    case new
    /// Day-one learning steps (1 min, 10 min, 1 h, 4 h).
    case learning
    /// Spaced out by FSRS.
    case review
    /// Missed during review: short steps before going back to review.
    case relearning
}

/// Where a word stands for the learner, in plain language.
public enum Maturity: String, Codable, Sendable, CaseIterable {
    case new, learning, young, known

    public var label: String {
        switch self {
        case .new: return "New"
        case .learning: return "Learning"
        case .young: return "Getting there"
        case .known: return "Known"
        }
    }
}

public struct CardState: Codable, Hashable, Sendable {
    public var phase: CardPhase = .new
    /// Index into the learning or relearning steps.
    public var step: Int = 0
    /// Days until predicted recall falls to 90%.
    public var stability: Double = 0
    /// 1 (easy) ... 10 (hard).
    public var difficulty: Double = 0
    public var due: Date = .distantPast
    public var lastReview: Date?
    public var reps: Int = 0
    public var lapses: Int = 0

    public init() {}

    public func isDue(at now: Date) -> Bool {
        phase != .new && due <= now
    }
}

// MARK: - Words

public struct Example: Codable, Hashable, Sendable {
    public var hebrew: String
    public var english: String
    /// The word as it appears in this sentence, when it's inflected ("הלכתי" for "ללכת").
    public var form: String?

    public init(hebrew: String, english: String, form: String? = nil) {
        self.hebrew = hebrew
        self.english = english
        self.form = form
    }
}

public enum WordSource: String, Codable, Sendable {
    /// Situation phrases from the starter packs.
    case starter
    /// Your own words, pasted or typed.
    case imported, manual
    /// The 4,000 most common words. Their text comes with the app; only your progress is saved.
    case list
}

public struct Word: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    /// The word as taught, usually with niqqud.
    public var hebrew: String
    /// Everyday spelling without niqqud (ktiv male), when stripping the niqqud would not give it.
    public var plain: String?
    public var transliteration: String
    public var meaning: String
    public var notes: String
    public var examples: [Example]
    public var tags: [String]
    public var pack: String?
    public var source: WordSource
    public var addedAt: Date
    public var suspended: Bool
    public var card: CardState
    public var realLifeUses: Int
    public var personalSentences: [String]
    /// A sound-alike or picture that makes the word stick. Shown on first meeting and after a miss.
    public var memoryHook: String
    /// Place in the 4,000 most common words (1 = most common), nil for words outside the list.
    public var rank: Int?
    /// Part of speech: "verb", "noun", "adj"…; empty when unknown.
    public var pos: String
    /// Progress towards mastery: right answers by kind and day, use in a sentence, "I knew it".
    public var mastery: Mastery
    /// A separate memory for each way of knowing it: its meaning, in a sentence, producing it. `card` sums them up.
    public var ways: Ways
    /// Every answer, for fitting the memory model to you (see `AnswerRecord`), and where the kept part starts.
    public var record: [RecordEntry]
    public var recordBase: RecordBase?
    /// Its root, like "כ־ל־ל" (a ² marks a second root with the same letters); empty when unknown.
    public var root: String

    public init(
        id: String = UUID().uuidString,
        hebrew: String,
        plain: String? = nil,
        transliteration: String = "",
        meaning: String,
        notes: String = "",
        examples: [Example] = [],
        tags: [String] = [],
        pack: String? = nil,
        source: WordSource = .manual,
        addedAt: Date = Date(),
        suspended: Bool = false,
        card: CardState = CardState(),
        realLifeUses: Int = 0,
        personalSentences: [String] = [],
        memoryHook: String = "",
        rank: Int? = nil,
        pos: String = "",
        mastery: Mastery = Mastery(),
        ways: Ways? = nil,
        root: String = ""
    ) {
        self.id = id
        self.hebrew = hebrew
        self.plain = plain
        self.transliteration = transliteration
        self.meaning = meaning
        self.notes = notes
        self.examples = examples
        self.tags = tags
        self.pack = pack
        self.source = source
        self.addedAt = addedAt
        self.suspended = suspended
        self.card = card
        self.realLifeUses = realLifeUses
        self.personalSentences = personalSentences
        self.memoryHook = memoryHook
        self.rank = rank
        self.pos = pos
        self.mastery = mastery
        self.ways = ways ?? Ways.from(card: card, shown: mastery.shownSides, knew: mastery.knew || mastery.masteredAt != nil)
        self.record = []
        self.recordBase = nil
        self.root = root
    }

    enum CodingKeys: String, CodingKey {
        case id, hebrew, plain, transliteration, meaning, notes, examples, tags, pack, source, addedAt, suspended, card, realLifeUses, personalSentences, memoryHook, rank, pos, mastery, ways, record, recordBase, root
    }

    /// Leaves out empty fields: most words have no notes, tags, hook or sentences of their own.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(hebrew, forKey: .hebrew)
        try c.encodeIfPresent(plain, forKey: .plain)
        if !transliteration.isEmpty { try c.encode(transliteration, forKey: .transliteration) }
        try c.encode(meaning, forKey: .meaning)
        if !notes.isEmpty { try c.encode(notes, forKey: .notes) }
        if !examples.isEmpty { try c.encode(examples, forKey: .examples) }
        if !tags.isEmpty { try c.encode(tags, forKey: .tags) }
        try c.encodeIfPresent(pack, forKey: .pack)
        try c.encode(source, forKey: .source)
        if addedAt.timeIntervalSince1970 != 0 { try c.encode(addedAt, forKey: .addedAt) }
        if suspended { try c.encode(true, forKey: .suspended) }
        if card != CardState() { try c.encode(card, forKey: .card) }
        if realLifeUses != 0 { try c.encode(realLifeUses, forKey: .realLifeUses) }
        if !personalSentences.isEmpty { try c.encode(personalSentences, forKey: .personalSentences) }
        if !memoryHook.isEmpty { try c.encode(memoryHook, forKey: .memoryHook) }
        try c.encodeIfPresent(rank, forKey: .rank)
        if !pos.isEmpty { try c.encode(pos, forKey: .pos) }
        if mastery != Mastery() { try c.encode(mastery, forKey: .mastery) }
        if !ways.started.isEmpty { try c.encode(ways, forKey: .ways) }
        if !record.isEmpty { try c.encode(record, forKey: .record) }
        try c.encodeIfPresent(recordBase, forKey: .recordBase)
        if !root.isEmpty { try c.encode(root, forKey: .root) }
    }

    /// Decodes leniently so fields added later never break an older saved file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        hebrew = try c.decode(String.self, forKey: .hebrew)
        plain = try c.decodeIfPresent(String.self, forKey: .plain)
        transliteration = try c.decodeIfPresent(String.self, forKey: .transliteration) ?? ""
        meaning = try c.decode(String.self, forKey: .meaning)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        examples = try c.decodeIfPresent([Example].self, forKey: .examples) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        pack = try c.decodeIfPresent(String.self, forKey: .pack)
        source = try c.decodeIfPresent(WordSource.self, forKey: .source) ?? .manual
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date(timeIntervalSince1970: 0)
        suspended = try c.decodeIfPresent(Bool.self, forKey: .suspended) ?? false
        card = try c.decodeIfPresent(CardState.self, forKey: .card) ?? CardState()
        realLifeUses = try c.decodeIfPresent(Int.self, forKey: .realLifeUses) ?? 0
        personalSentences = try c.decodeIfPresent([String].self, forKey: .personalSentences) ?? []
        memoryHook = try c.decodeIfPresent(String.self, forKey: .memoryHook) ?? ""
        rank = try c.decodeIfPresent(Int.self, forKey: .rank)
        pos = try c.decodeIfPresent(String.self, forKey: .pos) ?? ""
        mastery = (try? c.decodeIfPresent(Mastery.self, forKey: .mastery)) ?? Mastery()
        // Saved before the ways were separate: derived from the word's card, as the web app does.
        ways = (try? c.decodeIfPresent(Ways.self, forKey: .ways)) ?? Ways.from(card: card, shown: mastery.shownSides, knew: mastery.knew || mastery.masteredAt != nil)
        record = (try? c.decodeIfPresent([RecordEntry].self, forKey: .record)) ?? []
        recordBase = try? c.decodeIfPresent(RecordBase.self, forKey: .recordBase)
        root = (try? c.decodeIfPresent(String.self, forKey: .root)) ?? ""
    }

    /// The word as Israelis write it: no niqqud.
    public var unvocalized: String {
        if let plain, !plain.isEmpty { return plain }
        return HebrewText.stripNiqqud(hebrew)
    }

    /// Key used for duplicate checks.
    public var key: String { HebrewText.key(unvocalized) }

    /// Words you added yourself. They're taught before the list.
    public var isOwn: Bool { source == .imported || source == .manual }

    public func maturity(knownThreshold: Double = 21) -> Maturity {
        switch card.phase {
        case .new: return .new
        case .learning, .relearning: return .learning
        case .review: return card.stability >= knownThreshold ? .known : .young
        }
    }

    /// Niqqud stays on while a word is young, then fades.
    public func showsNiqqud(fadeAfterDays: Double) -> Bool {
        card.phase != .review || card.stability < fadeAfterDays
    }

    /// The form to display for this word, given its strength.
    public func display(fadeAfterDays: Double, forceNiqqud: Bool = false) -> String {
        forceNiqqud || showsNiqqud(fadeAfterDays: fadeAfterDays) ? hebrew : unvocalized
    }
}

// MARK: - Logs

public enum Surface: String, Codable, Sendable {
    case session, situation, extra, widget, notification, mission, shortcut
}

public struct ReviewLog: Codable, Hashable, Sendable {
    public var wordID: String
    public var date: Date
    public var grade: Grade
    public var correct: Bool
    public var kind: QuestionKind?
    public var surface: Surface
    public var seconds: Double?
    /// Phase before the review, so retention can exclude first-time answers.
    public var phaseBefore: CardPhase
    /// An answer on a recently learned way (in review, under 21 days strong): this week's accuracy on these sets how
    /// many new words you get.
    public var young = false

    public init(wordID: String, date: Date, grade: Grade, correct: Bool, kind: QuestionKind?, surface: Surface, seconds: Double?, phaseBefore: CardPhase) {
        self.wordID = wordID
        self.date = date
        self.grade = grade
        self.correct = correct
        self.kind = kind
        self.surface = surface
        self.seconds = seconds
        self.phaseBefore = phaseBefore
    }

    /// Short keys keep the answer history small: one answer is about 70 bytes.
    enum Short: String, CodingKey { case w, t, g, c, k, s, d, p, y }
    /// The keys older versions wrote; still read.
    enum Long: String, CodingKey { case wordID, date, grade, correct, kind, surface, seconds, phaseBefore }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Short.self)
        try c.encode(wordID, forKey: .w)
        try c.encode((date.timeIntervalSince1970 * 10).rounded() / 10, forKey: .t)
        try c.encode(grade.rawValue, forKey: .g)
        try c.encode(correct ? 1 : 0, forKey: .c)
        try c.encodeIfPresent(kind, forKey: .k)
        try c.encode(surface, forKey: .s)
        if let seconds { try c.encode((seconds * 10).rounded() / 10, forKey: .d) }
        try c.encode(phaseBefore, forKey: .p)
        if young { try c.encode(1, forKey: .y) }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Short.self)
        if c.contains(.w) {
            wordID = try c.decode(String.self, forKey: .w)
            date = Date(timeIntervalSince1970: try c.decode(Double.self, forKey: .t))
            grade = Grade(rawValue: try c.decode(Int.self, forKey: .g)) ?? .good
            correct = (try c.decode(Int.self, forKey: .c)) != 0
            kind = try? c.decodeIfPresent(QuestionKind.self, forKey: .k)
            surface = (try? c.decode(Surface.self, forKey: .s)) ?? .session
            seconds = try c.decodeIfPresent(Double.self, forKey: .d)
            phaseBefore = (try? c.decode(CardPhase.self, forKey: .p)) ?? .review
            young = ((try? c.decodeIfPresent(Int.self, forKey: .y)) ?? 0) != 0
        } else {
            let l = try decoder.container(keyedBy: Long.self)
            wordID = try l.decode(String.self, forKey: .wordID)
            date = try l.decode(Date.self, forKey: .date)
            grade = try l.decode(Grade.self, forKey: .grade)
            correct = try l.decode(Bool.self, forKey: .correct)
            kind = try? l.decodeIfPresent(QuestionKind.self, forKey: .kind)
            surface = (try? l.decode(Surface.self, forKey: .surface)) ?? .session
            seconds = try l.decodeIfPresent(Double.self, forKey: .seconds)
            phaseBefore = (try? l.decode(CardPhase.self, forKey: .phaseBefore)) ?? .review
        }
    }
}

// MARK: - Settings

public struct LearnerSettings: Codable, Hashable, Sendable {
    public var newWordsPerDay: Int = 10
    public var desiredRetention: Double = 0.9
    public var popQuizzesPerDay: Int = 4
    public var popQuizStartHour: Int = 9
    public var popQuizEndHour: Int = 21
    public var allowTyping: Bool = false
    public var allowListening: Bool = true
    /// "Say it in Hebrew" questions: speech recognition when allowed, otherwise you check yourself.
    public var allowSpeaking: Bool = true
    public var niqqudFadeDays: Double = 7
    public var knownThresholdDays: Double = 21
    public var speechRate: Double = 0.42
    /// Calendar weekday (1 = Sunday ... 7 = Saturday) that never breaks a streak. nil = none.
    public var restWeekday: Int? = 7
    /// The goal: master the 4,000 most common words.
    public var goalKnownWords: Int = 4000
    public var sessionSeconds: Int = 30
    public var enabledPacks: [String] = []
    public var onboarded: Bool = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case newWordsPerDay, desiredRetention, popQuizzesPerDay, popQuizStartHour, popQuizEndHour, allowTyping, allowListening, allowSpeaking, niqqudFadeDays, knownThresholdDays, speechRate, restWeekday, goalKnownWords, sessionSeconds, enabledPacks, onboarded
    }

    /// Decodes leniently so new settings never break an old saved file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LearnerSettings()
        newWordsPerDay = try c.decodeIfPresent(Int.self, forKey: .newWordsPerDay) ?? d.newWordsPerDay
        desiredRetention = try c.decodeIfPresent(Double.self, forKey: .desiredRetention) ?? d.desiredRetention
        popQuizzesPerDay = try c.decodeIfPresent(Int.self, forKey: .popQuizzesPerDay) ?? d.popQuizzesPerDay
        popQuizStartHour = try c.decodeIfPresent(Int.self, forKey: .popQuizStartHour) ?? d.popQuizStartHour
        popQuizEndHour = try c.decodeIfPresent(Int.self, forKey: .popQuizEndHour) ?? d.popQuizEndHour
        allowTyping = try c.decodeIfPresent(Bool.self, forKey: .allowTyping) ?? d.allowTyping
        allowListening = try c.decodeIfPresent(Bool.self, forKey: .allowListening) ?? d.allowListening
        allowSpeaking = try c.decodeIfPresent(Bool.self, forKey: .allowSpeaking) ?? d.allowSpeaking
        niqqudFadeDays = try c.decodeIfPresent(Double.self, forKey: .niqqudFadeDays) ?? d.niqqudFadeDays
        knownThresholdDays = try c.decodeIfPresent(Double.self, forKey: .knownThresholdDays) ?? d.knownThresholdDays
        speechRate = try c.decodeIfPresent(Double.self, forKey: .speechRate) ?? d.speechRate
        restWeekday = try c.decodeIfPresent(Int.self, forKey: .restWeekday) ?? nil
        goalKnownWords = try c.decodeIfPresent(Int.self, forKey: .goalKnownWords) ?? d.goalKnownWords
        sessionSeconds = try c.decodeIfPresent(Int.self, forKey: .sessionSeconds) ?? d.sessionSeconds
        enabledPacks = try c.decodeIfPresent([String].self, forKey: .enabledPacks) ?? d.enabledPacks
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? d.onboarded
    }
}

// MARK: - Library (the whole saved document)

public struct Library: Codable, Sendable {
    public static let currentVersion = 1
    public static let maxLogs = 20_000

    public var version: Int = Library.currentVersion
    public var words: [Word] = []
    public var logs: [ReviewLog] = []
    public var settings = LearnerSettings()
    public var missions: [Mission] = []
    public var missionsDay: String?
    /// Day key ("2026-12-11") -> number of new words introduced that day.
    public var newIntroduced: [String: Int] = [:]
    /// Day key -> answers that day on all your devices, as last synced (see WebSync). Nil before any sync.
    public var syncedDays: [String: Int]?
    /// Memory weights fitted to your own answers (by the web app, arriving through sync), nil for the standard ones.
    public var memoryFit: FSRSParameters?

    public init() {}

    public func word(_ id: String) -> Word? {
        index(of: id).map { words[$0] }
    }

    public func index(of id: String) -> Int? {
        // List words have ids "t<rank>" and usually sit in rank order, so look there first.
        if id.hasPrefix("t"), let r = Int(id.dropFirst()), r > 0 {
            for guess in [r - 1 + listOffsetHint, r - 1] where words.indices.contains(guess) && words[guess].id == id { return guess }
        }
        return words.firstIndex { $0.id == id }
    }

    /// How many non-list words sit before the list words, as last seen. Only speeds up lookups.
    var listOffsetHint: Int {
        guard let first = words.firstIndex(where: { $0.source == .list }) else { return 0 }
        return first - ((words[first].rank ?? 1) - 1)
    }

    public var activeWords: [Word] { words.filter { !$0.suspended } }
}
