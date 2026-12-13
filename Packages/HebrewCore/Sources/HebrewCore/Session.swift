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
        case .words(let list):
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

    public init(library: Library, mode: SessionMode, at now: Date, scheduler: Scheduler, planner: SessionPlanner = SessionPlanner(), calendar: Calendar = .current) {
        self.mode = mode
        switch mode {
        case .situation: surface = .situation
        case .extra: surface = .extra
        default: surface = .session
        }
        queue = planner.plan(library, mode: mode, at: now, scheduler: scheduler, calendar: calendar)
    }

    public var isEmpty: Bool { queue.isEmpty && comeback.isEmpty && current == nil }
    public var remaining: Int { queue.count + comeback.count }
    public var correctCount: Int { results.filter(\.correct).count }

    /// The next question, or nil when the session has nothing left.
    public mutating func next(library: Library, engine: QuizEngine, using rng: inout some RandomNumberGenerator) -> Question? {
        let pool = library.activeWords
        // A missed word comes back once enough other questions have passed.
        if let i = comeback.firstIndex(where: { $0.after <= asked }) {
            let id = comeback.remove(at: i).id
            if let w = library.word(id) {
                return ask(engine.makeQuestion(for: w, kind: w.card.phase == .new ? .recognize : nil, pool: pool, avoiding: lastKind[id], using: &rng))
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
            return ask(engine.makeQuestion(for: w, pool: pool, avoiding: lastKind[id], using: &rng))
        }
        if let first = comeback.first {
            comeback.removeFirst()
            if let w = library.word(first.id) {
                return ask(engine.makeQuestion(for: w, kind: w.card.phase == .new ? .recognize : nil, pool: pool, avoiding: lastKind[first.id], using: &rng))
            }
        }
        current = nil
        return nil
    }

    private mutating func ask(_ q: Question) -> Question {
        current = q
        if q.kind != .meet { asked += 1 }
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
        let correct = engine.isCorrect(q, answer)
        let grade = engine.grade(correct: correct, seconds: seconds, hinted: hinted, kind: q.kind)
        let wasNew = library.word(q.word.id)?.card.phase == .new
        guard let outcome = library.review(q.word.id, grade: grade, correct: correct, kind: q.kind, surface: surface, seconds: seconds, at: now, scheduler: scheduler, calendar: calendar) else { return nil }
        if !correct, !comeback.contains(where: { $0.id == q.word.id }) {
            comeback.append((q.word.id, asked + 2))
        }
        let r = AnswerResult(question: q, correct: correct, grade: grade, seconds: seconds, nextDue: outcome.card.due, becameKnown: outcome.becameKnown, wasNew: wasNew)
        results.append(r)
        current = nil
        return r
    }

    /// "I already know this" on a meet card: the word skips day-one steps.
    public mutating func markCurrentAsKnown(library: inout Library, scheduler: Scheduler, at now: Date, calendar: Calendar = .current) {
        guard let q = current else { return }
        library.review(q.word.id, grade: .easy, correct: true, kind: q.kind, surface: surface, seconds: nil, at: now, scheduler: scheduler, calendar: calendar)
        queue.removeAll { $0 == q.word.id }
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
