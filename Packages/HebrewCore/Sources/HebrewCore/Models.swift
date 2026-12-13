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

    public init(hebrew: String, english: String) {
        self.hebrew = hebrew
        self.english = english
    }
}

public enum WordSource: String, Codable, Sendable {
    case starter, imported, manual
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
        memoryHook: String = ""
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
    }

    enum CodingKeys: String, CodingKey {
        case id, hebrew, plain, transliteration, meaning, notes, examples, tags, pack, source, addedAt, suspended, card, realLifeUses, personalSentences, memoryHook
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
    }

    /// The word as Israelis write it: no niqqud.
    public var unvocalized: String {
        if let plain, !plain.isEmpty { return plain }
        return HebrewText.stripNiqqud(hebrew)
    }

    /// Key used for duplicate checks.
    public var key: String { HebrewText.key(unvocalized) }

    public var isOwn: Bool { source != .starter }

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

    public init() {}

    public func word(_ id: String) -> Word? {
        words.first { $0.id == id }
    }

    public func index(of id: String) -> Int? {
        words.firstIndex { $0.id == id }
    }

    public var activeWords: [Word] { words.filter { !$0.suspended } }
}
