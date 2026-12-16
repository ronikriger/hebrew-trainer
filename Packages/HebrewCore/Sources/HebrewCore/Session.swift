import Foundation

public enum SessionMode: Hashable, Sendable {
    /// Due words, then today's new words, then extra practice.
    case standard
    /// Words for one situation ("waiting in line", "at the base"...).
    case situation(String)
    /// Only seen words, weakest first. Never introduces new words.
    case extra
    /// A fixed list (for example "practise today's missed words").
    case words([String])
    /// Write a sentence of your own with each of these words. Untimed.
    case sentences([String])
    /// Everything due and all of today's new words, untimed.
    case all
}

/// What to study in a session, in order.
public struct SessionPlanner: Sendable {
    public var maxQuestions: Int

    public init(maxQuestions: Int = 24) {
        self.maxQuestions = maxQuestions
    }

    public func plan(_ library: Library, mode: SessionMode, at now: Date, scheduler: Scheduler, calendar: Calendar = .current) -> [String] {
        var ids: [String] = []
        func push(_ words: [Word]) {
            for w in words where !ids.contains(w.id) && ids.count < maxQuestions { ids.append(w.id) }
        }
        switch mode {
        case .all:
            push(library.dueWords(at: now, scheduler: scheduler))
            push(Array(library.newWordsInOrder().prefix(library.newWordsLeftToday(at: now, calendar: calendar))))
        case .standard:
            push(library.dueWords(at: now, scheduler: scheduler))
            let room = min(library.newWordsLeftToday(at: now, calendar: calendar), max(3, maxQuestions / 3))
            push(Array(library.newWordsInOrder().prefix(room)))
            if ids.count < 6 { push(library.weakestWords(at: now, scheduler: scheduler)) }
        case .situation(let tag):
            // A situation id ("social") covers all its tags ("social", "everyday").
            let situation = Situation.find(tag)
            let inTag: (Word) -> Bool = { w in situation?.matches(w) ?? w.tags.contains(tag) }
            push(library.dueWords(at: now, scheduler: scheduler).filter(inTag))
            let room = min(library.newWordsLeftToday(at: now, calendar: calendar), 4)
            push(Array(library.newWordsInOrder().filter(inTag).prefix(room)))
            push(library.weakestWords(at: now, scheduler: scheduler).filter(inTag))
            // Too few words for this place: top up with the general queue.
            if ids.count < 6 {
                push(library.dueWords(at: now, scheduler: scheduler))
                push(library.weakestWords(at: now, scheduler: scheduler))
            }
        case .extra:
            push(library.weakestWords(at: now, scheduler: scheduler))
        case .words(let list), .sentences(let list):
            push(list.compactMap { library.word($0) }.filter { !$0.suspended })
        }
        return ids
    }
}

/// Result of one answer, for feedback and the summary screen.
public struct AnswerResult: Sendable {
    public var question: Question
    public var correct: Bool
    public var grade: Grade
    public var seconds: Double
    public var nextDue: Date
    public var becameKnown: Bool
    public var wasNew: Bool
    /// This answer met the mastery rule.
    public var becameMastered: Bool = false
    /// A mastered or "knew it" word was missed.
    public var slipped: Slip? = nil
    /// The way of knowing this answer showed for the first time.
    public var gained: Side? = nil
    /// The way a miss wiped.
    public var wiped: Side? = nil
    /// The word you picked instead, when you mixed it up.
    public var mixedUpWith: String? = nil
    /// Typed or built one letter off: counted right but shaky (Hard), and it comes back this round.
    public var slip: Bool = false
    /// Typed in the other common spelling (with more or fewer ו and י): right.
    public var spellingVariant: Bool = false
    /// What you typed or built, to show next to the word after a slip.
    public var typedAnswer: Answer? = nil
}

/// Runs one session: hands out questions, takes answers, schedules missed words to come back.
///
/// UI-agnostic. The app and the tests drive it the same way.
public struct SessionRunner: Sendable {
    public let mode: SessionMode
    public let surface: Surface
    public private(set) var queue: [String]
    public private(set) var results: [AnswerResult] = []
    public private(set) var current: Question?
    /// Words answered wrong come back after a couple of other questions.
    private var comeback: [(id: String, after: Int)] = []
    private var met: Set<String> = []
    private var lastKind: [String: QuestionKind] = [:]
    private var asked = 0
    /// Words already given a "use it in a sentence" follow-up this session.
    private var followedUp: Set<String> = []
    /// Sentence tasks asked this session. An ordinary round asks at most two; the rest wait for a sentence round.
    private var sentencesAsked = 0
    static let sentencesPerRound = 2
    private var allowSentence: Bool {
        if case .sentences = mode { return true }
        return sentencesAsked < Self.sentencesPerRound
    }

    public init(library: Library, mode: SessionMode, at now: Date, scheduler: Scheduler, planner: SessionPlanner = SessionPlanner(), calendar: Calendar = .current) {
        self.mode = mode
        switch mode {
        case .situation: surface = .situation
        case .extra: surface = .extra
        default: surface = .session
        }
        let p = mode == .all ? SessionPlanner(maxQuestions: 400) : planner
        queue = p.plan(library, mode: mode, at: now, scheduler: scheduler, calendar: calendar)
    }

    public var isEmpty: Bool { queue.isEmpty && comeback.isEmpty && current == nil }
    public var remaining: Int { queue.count + comeback.count }
    public var correctCount: Int { results.filter(\.correct).count }

    /// The next question, or nil when the session has nothing left.
    public mutating func next(library: Library, engine: QuizEngine, using rng: inout some RandomNumberGenerator) -> Question? {
        // All words; suspended ones are skipped when wrong options are picked. Copying 4,000 words per question would cost more than the question.
        let pool = library.words
        // A missed word comes back once enough other questions have passed.
        if let i = comeback.firstIndex(where: { $0.after <= asked }) {
            let id = comeback.remove(at: i).id
            if let w = library.word(id) {
                return ask(engine.makeQuestion(for: w, kind: w.card.phase == .new ? .recognize : nil, pool: pool, avoiding: lastKind[id], allowSentence: allowSentence, using: &rng))
            }
        }
        while !queue.isEmpty {
            let id = queue.removeFirst()
            guard let w = library.word(id), !w.suspended else { continue }
            if w.card.phase == .new {
                if met.contains(id) {
                    return ask(engine.makeQuestion(for: w, kind: .recognize, pool: pool, using: &rng))
                }
                // Meet first; the same word is asked right after.
                met.insert(id)
                queue.insert(id, at: 0)
                return ask(engine.makeQuestion(for: w, kind: .meet, pool: pool, using: &rng))
            }
            if case .sentences = mode, w.mastery.needsUse {
                return ask(engine.makeQuestion(for: w, kind: .sentence, pool: pool, using: &rng))
            }
            return ask(engine.makeQuestion(for: w, pool: pool, avoiding: lastKind[id], allowSentence: allowSentence, using: &rng))
        }
        if let first = comeback.first {
            comeback.removeFirst()
            if let w = library.word(first.id) {
                return ask(engine.makeQuestion(for: w, kind: w.card.phase == .new ? .recognize : nil, pool: pool, avoiding: lastKind[first.id], allowSentence: allowSentence, using: &rng))
            }
        }
        current = nil
        return nil
    }

    private mutating func ask(_ q: Question) -> Question {
        current = q
        if q.kind != .meet { asked += 1 }
        if q.kind == .sentence { sentencesAsked += 1 }
        lastKind[q.word.id] = q.kind
        return q
    }

    /// Records an answer: grades it from behaviour, updates the word's schedule and the log.
    @discardableResult
    public mutating func answer(
        _ answer: Answer,
        seconds: Double,
        hinted: Bool = false,
        library: inout Library,
        engine: QuizEngine,
        scheduler: Scheduler,
        at now: Date,
        calendar: Calendar = .current
    ) -> AnswerResult? {
        guard let q = current, q.kind != .meet else { return nil }
        var others: [String: String] = [:]
        if case .text = answer { others = library.otherSpellings(than: q.word.id) }
        let judged = engine.judge(q, answer, others: others)
        let correct = judged.ok
        let grade = judged.slip ? .hard : engine.grade(correct: correct, seconds: seconds, hinted: hinted, kind: q.kind)
        let wasNew = library.word(q.word.id)?.card.phase == .new
        let day = MasteryDay.number(of: now, calendar: calendar)
        if q.kind == .sentence, let i = library.index(of: q.word.id) {
            library.words[i].mastery.sentenceAskedOn = day
            // Your sentence becomes a gap-fill question for this word.
            if case .sentence(let text, _) = answer {
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty, correct, !library.words[i].personalSentences.contains(t) { library.words[i].personalSentences.append(t) }
            }
        }
        // A wrong pick is a mix-up: both words remember it.
        var mixedUp: String?
        if !correct {
            switch answer {
            case _ where judged.other != nil: mixedUp = judged.other
            case .option(let id) where id != q.word.id: mixedUp = id
            case .truth(true): mixedUp = q.statementWordID
            default: break
            }
            if let other = mixedUp, other != q.word.id { library.noteConfusion(q.word.id, with: other) } else { mixedUp = nil }
        }
        guard let outcome = library.review(q.word.id, grade: grade, correct: correct, kind: q.kind, surface: surface, seconds: seconds, at: now, scheduler: scheduler, hinted: hinted, calendar: calendar) else { return nil }
        if !correct || judged.slip, !comeback.contains(where: { $0.id == q.word.id }) {
            comeback.append((q.word.id, asked + 2))
        }
        // Right today and ready for a sentence of your own: ask for one a couple of questions later.
        if correct, allowSentence, Mastery.side(of: q.kind) != nil, !followedUp.contains(q.word.id),
           let w = library.word(q.word.id), w.mastery.wantsSentence(today: day, hasContext: !engine.contextClozes(w).isEmpty),
           !comeback.contains(where: { $0.id == q.word.id }) {
            followedUp.insert(q.word.id)
            comeback.append((q.word.id, asked + 2))
        }
        var r = AnswerResult(question: q, correct: correct, grade: grade, seconds: seconds, nextDue: outcome.card.due, becameKnown: outcome.becameKnown, wasNew: wasNew)
        r.becameMastered = outcome.becameMastered
        r.slipped = outcome.slipped
        r.gained = outcome.gained
        r.wiped = outcome.wiped
        r.mixedUpWith = mixedUp
        r.slip = judged.slip
        r.spellingVariant = judged.variant != nil
        switch answer {
        case .text: r.typedAnswer = answer
        case .tiles(let letters): r.typedAnswer = .text(letters.joined())
        default: break
        }
        results.append(r)
        current = nil
        return r
    }

    /// "I already know this" on a meet card: it counts as mastered and comes back months later for a check.
    public mutating func markCurrentAsKnown(library: inout Library, scheduler: Scheduler, at now: Date, calendar: Calendar = .current) {
        guard let q = current else { return }
        library.markKnew(q.word.id, at: now)
        queue.removeAll { $0 == q.word.id }
        current = nil
    }

    /// "Skip for now" / "Not sure" on a sentence task: not graded, and not asked again today.
    public mutating func skipSentence(library: inout Library, at now: Date, calendar: Calendar = .current) {
        guard let q = current, q.kind == .sentence, let i = library.index(of: q.word.id) else { return }
        library.words[i].mastery.sentenceAskedOn = MasteryDay.number(of: now, calendar: calendar)
        current = nil
    }

    /// Adds more words to a running session ("keep going").
    public mutating func topUp(library: Library, at now: Date, scheduler: Scheduler, planner: SessionPlanner = SessionPlanner(), calendar: Calendar = .current) {
        let more = planner.plan(library, mode: mode == .extra ? .extra : .standard, at: now, scheduler: scheduler, calendar: calendar)
        let recent = Set(results.suffix(6).map(\.question.word.id))
        for id in more where !queue.contains(id) && !recent.contains(id) { queue.append(id) }
        if queue.isEmpty {
            for id in planner.plan(library, mode: .extra, at: now, scheduler: scheduler, calendar: calendar) where !recent.contains(id) { queue.append(id) }
        }
    }

    /// Words that were wrong at least once this session.
    public var missedWordIDs: [String] {
        var seen: [String] = []
        for r in results where !r.correct && !seen.contains(r.question.word.id) { seen.append(r.question.word.id) }
        return seen
    }

    public var newWordsLearned: Int { results.filter { $0.wasNew }.count }
}
