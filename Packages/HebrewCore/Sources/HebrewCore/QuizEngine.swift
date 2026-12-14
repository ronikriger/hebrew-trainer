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
    /// A real sentence with the word marked → pick what it means there.
    case read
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
        case .read: return "What does the marked word mean here?"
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
        case .context, .read: return 14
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
    /// For true/false: the word the meaning shown belongs to.
    public var statementWordID: String?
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

    /// How useful each kind is as proof when a word still needs a way. True or false can be
    /// guessed half the time, so it isn't used for that.
    static let proofWeight: [QuestionKind: Int] = [.recognize: 3, .pickHebrew: 3, .listen: 2, .trueFalse: 0, .context: 3, .read: 3, .build: 3, .type: 2, .speak: 2]

    /// Weighted kinds that suit this word right now.
    ///
    /// Until a word is mastered, each day asks for a way it hasn't shown yet: its meaning first,
    /// then understanding it in a sentence, then producing it yourself. Once all three are shown, it
    /// asks again on a later day until a week has passed. Once it has shown two ways, it asks for a
    /// sentence of your own, once a day until you write one.
    /// `allowSentence: false` once a round has asked for enough sentences.
    public func candidateKinds(for word: Word, allowSentence: Bool = true) -> [(QuestionKind, Int)] {
        let c = word.card
        if c.phase == .new { return [(.meet, 1)] }
        let hasContext = !contextClozes(word).isEmpty
        let speak = settings.allowSpeaking
        let buildable = (2...14).contains(HebrewText.letters(of: word.unvocalized).count)
        let listen = canSpeak && settings.allowListening
        var k: [(QuestionKind, Int)] = []

        let m = word.mastery
        if m.masteredAt == nil, !m.knew {
            if !m.checked(on: today) {
                let have = Set(m.checks.map(\.kind))
                let available: [QuestionKind: Bool] = [
                    .recognize: true, .trueFalse: true, .pickHebrew: true, .listen: listen,
                    .context: hasContext, .read: hasContext,
                    .build: buildable, .type: settings.allowTyping, .speak: speak,
                ]
                func pick(_ side: Side) -> [(QuestionKind, Int)] {
                    Mastery.checkKinds.compactMap { kind in
                        guard Mastery.side(of: kind) == side, available[kind] == true, let w = Self.proofWeight[kind], w > 0 else { return nil }
                        return (kind, w * (have.contains(kind) ? 1 : 2))
                    }
                }
                let sides = m.sides
                for side in Side.allCases where !sides.contains(side) {
                    let ks = pick(side)
                    // Producing it can always be typed.
                    if side == .produce && ks.isEmpty { return [(.type, 1)] }
                    if !ks.isEmpty { return ks }
                }
                // All three shown: it still needs to be right a week or more after the first time.
                if !m.spansWeek {
                    let ks = pick(.context) + pick(.produce) + pick(.meaning).map { ($0.0, 1) }
                    if !ks.isEmpty { return ks }
                }
            }
            if allowSentence, m.wantsSentence(today: today, hasContext: hasContext) { return [(.sentence, 1)] }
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
                if hasContext { k.append((.context, 3)); k.append((.read, 2)) }
            }
        case .review:
            let s = c.stability
            if s < 7 {
                k = [(.recognize, 2), (.pickHebrew, 3)]
                if listen { k.append((.listen, 2)) }
                if hasContext { k.append((.context, 3)); k.append((.read, 2)) }
                if buildable { k.append((.build, 2)) }
                if speak { k.append((.speak, 1)) }
            } else if s < settings.knownThresholdDays {
                k = [(.pickHebrew, 2)]
                if listen { k.append((.listen, 1)) }
                if hasContext { k.append((.context, 3)); k.append((.read, 2)) }
                if buildable { k.append((.build, 3)) }
                if settings.allowTyping { k.append((.type, 2)) }
                if speak { k.append((.speak, 2)) }
            } else {
                k = [(.pickHebrew, 1)]
                if hasContext { k.append((.context, 3)); k.append((.read, 1)) }
                if buildable { k.append((.build, 3)) }
                if settings.allowTyping { k.append((.type, 3)) }
                if listen { k.append((.listen, 1)) }
                if speak { k.append((.speak, 2)) }
            }
        }
        return k
    }

    public func chooseKind(for word: Word, avoiding previous: QuestionKind?, allowSentence: Bool = true, using rng: inout some RandomNumberGenerator) -> QuestionKind {
        var kinds = candidateKinds(for: word, allowSentence: allowSentence)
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

    public func makeQuestion(for word: Word, kind requested: QuestionKind? = nil, pool: [Word], avoiding previous: QuestionKind? = nil, allowSentence: Bool = true, using rng: inout some RandomNumberGenerator) -> Question {
        var kind = requested ?? chooseKind(for: word, avoiding: previous, allowSentence: allowSentence, using: &rng)
        let niqqud = word.showsNiqqud(fadeAfterDays: settings.niqqudFadeDays)
        let hard = word.card.phase == .review && word.card.stability >= 7

        // Fall back when the chosen kind can't be built for this word.
        let clozes = kind == .context || kind == .read ? contextClozes(word) : []
        if kind == .context, clozes.isEmpty { kind = .pickHebrew }
        if kind == .read, clozes.isEmpty { kind = .recognize }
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
                q.statementWordID = word.id
            } else {
                q.statement = (others[0].meaning, false)
                q.statementWordID = others[0].id
            }
        case .pickHebrew:
            q.options = hebrewOptions(for: word, pool: pool, count: 4, hard: hard, niqqud: niqqud, using: &rng)
        case .context:
            q.cloze = clozes.randomElement(using: &rng)
            q.options = hebrewOptions(for: word, pool: pool, count: 4, hard: hard, niqqud: false, using: &rng)
                // When the sentence uses another form, every option shows its base form, so the right one doesn't stand out.
                .map { Option(id: $0.id, text: $0.id == word.id && q.cloze?.isOtherForm != true ? (q.cloze?.answer ?? $0.text) : $0.text, isHebrew: true) }
        case .read:
            q.cloze = clozes.randomElement(using: &rng)
            q.options = meaningOptions(for: word, pool: pool, count: 4, hard: hard, using: &rng)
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

    /// Distractors: words you've mixed this one up with first, then the same part of speech. For strong
    /// words, ones that share a topic, first letter or length, and look-alikes (nearly the same letters).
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
        // Words you mixed it up with come first, whatever the sample picked.
        let confused = word.mastery.confusedWith.compactMap { id in pool.first { $0.id == id } }.filter { $0.id != word.id && !$0.suspended }
        let confusedIDs = Set(confused.map(\.id))
        candidates = confused + candidates.filter { !confusedIDs.contains($0.id) }
        let letters = HebrewText.letters(of: word.unvocalized)
        let first = letters.first, len = letters.count
        let ownLetters = letters.map(HebrewText.normalizeFinals).joined()
        func score(_ w: Word) -> Int {
            if confusedIDs.contains(w.id) { return 100 }
            var s = !pos.isEmpty && w.pos == pos ? 3 : 0
            if hard {
                let wl = HebrewText.letters(of: w.unvocalized)
                if !Set(w.tags).isDisjoint(with: word.tags) { s += 2 }
                if wl.first == first { s += 1 }
                if abs(wl.count - len) <= 1 { s += 1 }
                if abs(wl.count - len) <= 2, HebrewText.editDistance(wl.map(HebrewText.normalizeFinals).joined(), ownLetters) <= 2 { s += 3 }
            }
            return s
        }
        // Stable after shuffle: equal scores stay in random order.
        candidates = candidates.enumerated()
            .map { (w: $0.element, s: score($0.element), i: $0.offset) }
            .sorted { ($0.s, -$0.i) > ($1.s, -$1.i) }
            .map(\.w)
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
