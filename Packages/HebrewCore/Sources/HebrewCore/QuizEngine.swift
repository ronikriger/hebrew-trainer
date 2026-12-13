import Foundation

/// The question ladder. Each kind trains a different route to the word.
public enum QuestionKind: String, Codable, CaseIterable, Sendable {
    /// First exposure: see it, hear it, read the example. Not graded.
    case meet
    /// Hebrew → pick the meaning.
    case recognize
    /// Hear it → pick the meaning.
    case listen
    /// "תּוֹר = line?" yes / no.
    case trueFalse
    /// Meaning → pick the Hebrew.
    case pickHebrew
    /// Sentence with a gap → pick the missing word.
    case context
    /// Meaning → tap letter tiles in order.
    case build
    /// Meaning → type it in Hebrew.
    case type
    /// Meaning → say it out loud. Checked by speech recognition, or by you.
    case speak
    /// Write your own sentence with the word, then check it yourself (or ask Claude).
    case sentence

    public var title: String {
        switch self {
        case .meet: return "New word"
        case .recognize: return "What does this mean?"
        case .listen: return "Listen. What does it mean?"
        case .trueFalse: return "True or false?"
        case .pickHebrew: return "Which one is the Hebrew?"
        case .context: return "Which word fills the gap?"
        case .build: return "Build the word"
        case .type: return "Type it in Hebrew"
        case .speak: return "Say it in Hebrew"
        case .sentence: return "Use it in a sentence"
        }
    }

    /// Questions where you produce the Hebrew yourself.
    public var isProduction: Bool { self == .build || self == .type }

    /// Over this many seconds, a right answer is graded Hard.
    public var slowSeconds: Double {
        switch self {
        case .build, .type: return 20
        case .context: return 14
        case .trueFalse: return 6
        // Includes revealing the answer and deciding whether you said it right.
        case .speak: return 15
        case .sentence: return 120
        default: return 8
        }
    }
}

public struct Option: Identifiable, Hashable, Sendable {
    /// The word this option belongs to.
    public var id: String
    public var text: String
    public var isHebrew: Bool
}

public struct Tile: Identifiable, Hashable, Sendable {
    public var id: Int
    public var letter: String
}

public struct Question: Identifiable, Sendable {
    public var id = UUID()
    public var kind: QuestionKind
    public var word: Word
    public var options: [Option] = []
    public var tiles: [Tile] = []
    public var cloze: Cloze?
    /// For true/false: the meaning shown, and whether it's the right one.
    public var statement: (text: String, isTrue: Bool)?
    public var showNiqqud: Bool

    /// The Hebrew shown in the prompt (with or without niqqud).
    public var promptHebrew: String { showNiqqud ? word.hebrew : word.unvocalized }

    /// The letters expected for a build question, in order.
    public var targetLetters: [String] { HebrewText.letters(of: word.unvocalized) }
}

public enum Answer: Sendable {
    case option(String)
    case truth(Bool)
    case text(String)
    case tiles([String])
    /// Widget and notification self-report.
    case selfReport(Bool)
    /// Your own sentence, and whether you judged it right.
    case sentence(String, Bool)
}

public struct QuizEngine: Sendable {
    public var settings: LearnerSettings
    public var canSpeak: Bool
    /// Today's day number (see `MasteryDay`), to steer each word towards the checks it still needs.
    public var today: Int

    public init(settings: LearnerSettings, canSpeak: Bool, today: Int = MasteryDay.number(of: Date())) {
        self.settings = settings
        self.canSpeak = canSpeak
        self.today = today
    }

    // MARK: choosing the kind of question

    /// Weighted kinds that suit this word right now.
    ///
    /// Until a word is mastered, each day brings one kind you haven't got right yet, a step harder
    /// each time (meaning → listening or picking the Hebrew → building, typing or saying it). Once
    /// it's been right on an earlier day, it asks you to use it: a gap in a real sentence, or your own.
    public func candidateKinds(for word: Word) -> [(QuestionKind, Int)] {
        let c = word.card
        if c.phase == .new { return [(.meet, 1)] }
        let hasContext = !contextClozes(word).isEmpty
        let speak = settings.allowSpeaking
        let buildable = (2...14).contains(HebrewText.letters(of: word.unvocalized).count)
        let listen = canSpeak && settings.allowListening
        var k: [(QuestionKind, Int)] = []

        let m = word.mastery
        let n = m.checkCount
        if m.masteredAt == nil, !m.knew, n < 3, !m.checked(on: today) {
            let have = Set(m.checks.map(\.kind))
            let available: [QuestionKind: Bool] = [
                .recognize: true, .trueFalse: true, .pickHebrew: true, .listen: listen,
                .build: buildable, .type: settings.allowTyping, .speak: speak,
            ]
            for kind in Mastery.checkKinds where available[kind] == true && !have.contains(kind) {
                let d = abs(Mastery.tier(kind) - n)
                k.append((kind, d == 0 ? 8 : d == 1 ? 2 : 1))
            }
            if !k.isEmpty { return k }
        }
        if m.needsUse(today: today) {
            if hasContext { return [(.context, 1)] }
            if n >= 2, m.sentenceAskedOn != today { return [(.sentence, 1)] }
        }

        switch c.phase {
        case .new:
            return [(.meet, 1)]
        case .learning, .relearning:
            if c.step <= 1 {
                k = [(.recognize, 6), (.trueFalse, 2)]
                if listen { k.append((.listen, 2)) }
            } else {
                k = [(.recognize, 2), (.pickHebrew, 4), (.trueFalse, 1)]
                if listen { k.append((.listen, 3)) }
                if hasContext { k.append((.context, 3)) }
            }
        case .review:
            let s = c.stability
            if s < 7 {
                k = [(.recognize, 2), (.pickHebrew, 3)]
                if listen { k.append((.listen, 2)) }
                if hasContext { k.append((.context, 3)) }
                if buildable { k.append((.build, 2)) }
                if speak { k.append((.speak, 1)) }
            } else if s < settings.knownThresholdDays {
                k = [(.pickHebrew, 2)]
                if listen { k.append((.listen, 1)) }
                if hasContext { k.append((.context, 3)) }
                if buildable { k.append((.build, 3)) }
                if settings.allowTyping { k.append((.type, 2)) }
                if speak { k.append((.speak, 2)) }
            } else {
                k = [(.pickHebrew, 1)]
                if hasContext { k.append((.context, 3)) }
                if buildable { k.append((.build, 3)) }
                if settings.allowTyping { k.append((.type, 3)) }
                if listen { k.append((.listen, 1)) }
                if speak { k.append((.speak, 2)) }
            }
        }
        return k
    }

    public func chooseKind(for word: Word, avoiding previous: QuestionKind?, using rng: inout some RandomNumberGenerator) -> QuestionKind {
        var kinds = candidateKinds(for: word)
        if kinds.count > 1, let previous { kinds.removeAll { $0.0 == previous } }
        let total = kinds.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return .recognize }
        var roll = Int.random(in: 0..<total, using: &rng)
        for (kind, weight) in kinds {
            if roll < weight { return kind }
            roll -= weight
        }
        return kinds.last?.0 ?? .recognize
    }

    // MARK: building questions

    public func makeQuestion(for word: Word, kind requested: QuestionKind? = nil, pool: [Word], avoiding previous: QuestionKind? = nil, using rng: inout some RandomNumberGenerator) -> Question {
        var kind = requested ?? chooseKind(for: word, avoiding: previous, using: &rng)
        let niqqud = word.showsNiqqud(fadeAfterDays: settings.niqqudFadeDays)
        let hard = word.card.phase == .review && word.card.stability >= 7

        // Fall back when the chosen kind can't be built for this word.
        let clozes = kind == .context ? contextClozes(word) : []
        if kind == .context, clozes.isEmpty { kind = .pickHebrew }
        if kind == .listen, !canSpeak { kind = .recognize }

        var q = Question(kind: kind, word: word, showNiqqud: niqqud)
        switch kind {
        case .meet:
            q.showNiqqud = true
        case .recognize, .listen:
            q.options = meaningOptions(for: word, pool: pool, count: 4, hard: hard, using: &rng)
        case .trueFalse:
            let others = distractors(for: word, pool: pool, count: 1, hard: hard, by: .meaning, using: &rng)
            if Bool.random(using: &rng) || others.isEmpty {
                q.statement = (word.meaning, true)
            } else {
                q.statement = (others[0].meaning, false)
            }
        case .pickHebrew:
            q.options = hebrewOptions(for: word, pool: pool, count: 4, hard: hard, niqqud: niqqud, using: &rng)
        case .context:
            q.cloze = clozes.randomElement(using: &rng)
            q.options = hebrewOptions(for: word, pool: pool, count: 4, hard: hard, niqqud: false, using: &rng)
                // When the sentence uses another form, every option shows its base form, so the right one doesn't stand out.
                .map { Option(id: $0.id, text: $0.id == word.id && q.cloze?.isOtherForm != true ? (q.cloze?.answer ?? $0.text) : $0.text, isHebrew: true) }
        case .build:
            let letters = q.targetLetters
            let decoys = HebrewText.decoyLetters(for: word.unvocalized, count: letters.count <= 4 ? 2 : 3, using: &rng)
            q.tiles = (letters + decoys).shuffled(using: &rng).enumerated().map { Tile(id: $0.offset, letter: $0.element) }
        case .type, .speak, .sentence:
            break
        }
        return q
    }

    /// Gap sentences for this word: your own sentences from missions first, then the examples
    /// (which may use another form of the word, like "הלכתי" for "ללכת").
    func contextClozes(_ word: Word) -> [Cloze] {
        var seen: Set<String> = []
        var out: [Cloze] = []
        for s in word.personalSentences where seen.insert(s).inserted {
            if let c = HebrewText.cloze(sentence: s, word: word.unvocalized) { out.append(c) }
        }
        for ex in word.examples where seen.insert(ex.hebrew).inserted {
            if var c = HebrewText.cloze(sentence: ex.hebrew, word: ex.form ?? word.unvocalized) {
                c.translation = ex.english == "Your sentence" ? "" : ex.english
                c.isOtherForm = ex.form != nil
                out.append(c)
            }
        }
        return out
    }

    func contextCloze(_ word: Word) -> Cloze? { contextClozes(word).first }

    enum Field { case meaning, hebrew }

    /// Distractors: random for young words; for strong words, ones that share a topic, first letter or length.
    func distractors(for word: Word, pool: [Word], count: Int, hard: Bool, by field: Field, using rng: inout some RandomNumberGenerator) -> [Word] {
        let ownKey = field == .meaning ? HebrewText.key(word.meaning) : word.key
        var seen: Set<String> = [ownKey]
        let glossWords = Self.glossWords(word.meaning)
        let pos = word.pos
        // Sample instead of shuffling the whole pool: with 4,000 words, 60 random picks are plenty.
        var candidates: [Word]
        if pool.count > 120 {
            var picked: [Word] = []
            var tries = 0
            while picked.count < 60, tries < 400 {
                tries += 1
                let w = pool[Int.random(in: 0..<pool.count, using: &rng)]
                if w.id != word.id, !w.suspended, !picked.contains(where: { $0.id == w.id }) { picked.append(w) }
            }
            // Same part of speech is a fairer wrong answer: add some on purpose.
            if !pos.isEmpty {
                var same = 0
                tries = 0
                while same < 12, tries < 300 {
                    tries += 1
                    let w = pool[Int.random(in: 0..<pool.count, using: &rng)]
                    if w.pos == pos, w.id != word.id, !w.suspended, !picked.contains(where: { $0.id == w.id }) { picked.append(w); same += 1 }
                }
            }
            candidates = picked.shuffled(using: &rng)
        } else {
            candidates = pool.filter { $0.id != word.id && !$0.suspended }.shuffled(using: &rng)
        }
        if !pos.isEmpty {
            candidates = candidates.enumerated()
                .sorted { ($0.element.pos == pos ? 0 : 1, $0.offset) < ($1.element.pos == pos ? 0 : 1, $1.offset) }
                .map(\.element)
        }
        if hard {
            let first = HebrewText.letters(of: word.unvocalized).first
            let len = HebrewText.letters(of: word.unvocalized).count
            func score(_ w: Word) -> Int {
                var s = 0
                if !Set(w.tags).isDisjoint(with: word.tags) { s += 2 }
                if HebrewText.letters(of: w.unvocalized).first == first { s += 1 }
                if abs(HebrewText.letters(of: w.unvocalized).count - len) <= 1 { s += 1 }
                return s
            }
            // Stable after shuffle: equal scores stay in random order.
            candidates = candidates.enumerated()
                .sorted { (score($0.element), -$0.offset) > (score($1.element), -$1.offset) }
                .map(\.element)
        }
        var out: [Word] = []
        for w in candidates {
            let k = field == .meaning ? HebrewText.key(w.meaning) : w.key
            guard !k.isEmpty, !seen.contains(k) else { continue }
            // Never offer a word that shares a meaning: both answers could be right.
            guard glossWords.isDisjoint(with: Self.glossWords(w.meaning)) else { continue }
            seen.insert(k)
            out.append(w)
            if out.count == count { break }
        }
        return out
    }

    static let glossStopwords: Set<String> = ["the", "and", "for", "with", "from", "someone", "something", "somebody", "one", "your", "his", "her", "their", "its", "into", "about", "out", "that", "this", "not", "very", "more", "less", "used", "make", "get"]

    /// The content words of a meaning ("to go, to walk" → ["go", "walk"]), roughly stemmed.
    static func glossWords(_ meaning: String) -> Set<String> {
        var text = meaning.lowercased()
        while let open = text.firstIndex(of: "("), let close = text[open...].firstIndex(of: ")") {
            text.replaceSubrange(open...close, with: " ")
        }
        var out: Set<String> = []
        var current = ""
        func flush() {
            defer { current = "" }
            guard current.count > 2 else { return }
            var w = current
            for suffix in ["ing", "ed", "es", "s"] where w.hasSuffix(suffix) && w.count - suffix.count > 2 {
                w.removeLast(suffix.count)
                break
            }
            if w.count > 2, !glossStopwords.contains(w), !glossStopwords.contains(current) { out.insert(w) }
        }
        for ch in text {
            if ch.isLetter && ch.isASCII || ((ch == "'" || ch == "-") && !current.isEmpty) { current.append(ch) } else { flush() }
        }
        flush()
        return out
    }

    func meaningOptions(for word: Word, pool: [Word], count: Int, hard: Bool, using rng: inout some RandomNumberGenerator) -> [Option] {
        let others = distractors(for: word, pool: pool, count: count - 1, hard: hard, by: .meaning, using: &rng)
        return ([word] + others).shuffled(using: &rng).map { Option(id: $0.id, text: $0.meaning, isHebrew: false) }
    }

    func hebrewOptions(for word: Word, pool: [Word], count: Int, hard: Bool, niqqud: Bool, using rng: inout some RandomNumberGenerator) -> [Option] {
        let others = distractors(for: word, pool: pool, count: count - 1, hard: hard, by: .hebrew, using: &rng)
        return ([word] + others).shuffled(using: &rng).map {
            Option(id: $0.id, text: niqqud ? $0.hebrew : $0.unvocalized, isHebrew: true)
        }
    }

    // MARK: checking and grading

    public func isCorrect(_ q: Question, _ answer: Answer) -> Bool {
        switch answer {
        case .option(let id):
            return id == q.word.id
        case .truth(let value):
            return q.statement?.isTrue == value
        case .text(let typed):
            return HebrewText.answerMatches(typed, targets: [q.word.unvocalized, HebrewText.stripNiqqud(q.word.hebrew)])
        case .tiles(let letters):
            let target = q.targetLetters
            return letters == target
                || letters.map(HebrewText.normalizeFinals) == target.map(HebrewText.normalizeFinals)
        case .selfReport(let knew):
            return knew
        case .sentence(let text, let right):
            return right && HebrewText.containsHebrew(text)
        }
    }

    /// Grade from behaviour: the learner never rates themselves in a session.
    public func grade(correct: Bool, seconds: Double, hinted: Bool, kind: QuestionKind) -> Grade {
        guard correct else { return .again }
        if hinted || seconds > kind.slowSeconds { return .hard }
        if kind.isProduction, seconds < kind.slowSeconds * 0.4 { return .easy }
        return .good
    }
}
