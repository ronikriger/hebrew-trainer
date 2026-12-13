import Foundation

// MARK: - Situations

/// A place or moment in the day. Sessions, widgets and missions can focus on one.
public struct Situation: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var hebrewTitle: String
    /// SF Symbol name.
    public var symbol: String
    /// Word tags that belong here.
    public var tags: [String]
    /// What the mission says for this place, "{w}" is the word.
    public var sayTemplate: String

    public static let all: [Situation] = [
        Situation(id: "line", title: "Waiting in line", hebrewTitle: "בַּתּוֹר", symbol: "clock", tags: ["line", "office"],
                  sayTemplate: "Use “{w}” while you wait in a line today."),
        Situation(id: "transport", title: "Getting around", hebrewTitle: "בַּדֶּרֶךְ", symbol: "bus", tags: ["transport"],
                  sayTemplate: "Use “{w}” on the bus, the train or in a taxi."),
        Situation(id: "shop", title: "Shopping", hebrewTitle: "בַּקְּנִיּוֹת", symbol: "cart", tags: ["shop"],
                  sayTemplate: "Use “{w}” at the makolet or the supermarket."),
        Situation(id: "army", title: "At the base", hebrewTitle: "בַּבָּסִיס", symbol: "shield", tags: ["army"],
                  sayTemplate: "Use “{w}” at the base today."),
        Situation(id: "work", title: "At work", hebrewTitle: "בָּעֲבוֹדָה", symbol: "briefcase", tags: ["work"],
                  sayTemplate: "Use “{w}” at work today."),
        Situation(id: "home", title: "At home", hebrewTitle: "בַּבַּיִת", symbol: "house", tags: ["home"],
                  sayTemplate: "Use “{w}” at home or with your roommates."),
        Situation(id: "health", title: "Clinic & pharmacy", hebrewTitle: "בְּרִיאוּת", symbol: "cross.case", tags: ["health"],
                  sayTemplate: "Use “{w}” at the clinic or the pharmacy, or tell someone about it."),
        Situation(id: "social", title: "With friends", hebrewTitle: "עִם חֲבֵרִים", symbol: "person.2", tags: ["social", "everyday"],
                  sayTemplate: "Drop “{w}” into a conversation with a friend.")
    ]

    public static func find(_ id: String) -> Situation? { all.first { $0.id == id } }

    public func matches(_ word: Word) -> Bool { !Set(word.tags).isDisjoint(with: tags) }
}

// MARK: - Missions

public enum MissionKind: String, Codable, CaseIterable, Sendable {
    case say, write, spot, sentence, teach

    public var title: String {
        switch self {
        case .say: return "Say it"
        case .write: return "Write it"
        case .spot: return "Spot it"
        case .sentence: return "Make a sentence"
        case .teach: return "Teach it"
        }
    }

    public var symbol: String {
        switch self {
        case .say: return "mouth"
        case .write: return "message"
        case .spot: return "eye"
        case .sentence: return "pencil.line"
        case .teach: return "person.2.wave.2"
        }
    }
}

public struct Mission: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var day: String
    public var wordID: String
    public var kind: MissionKind
    public var situationID: String?
    public var done: Bool = false
    public var doneAt: Date?

    /// The instruction, with the word filled in.
    public func text(for word: Word, fadeAfterDays: Double) -> String {
        let w = word.display(fadeAfterDays: fadeAfterDays)
        switch kind {
        case .say:
            if let s = situationID.flatMap(Situation.find) { return s.sayTemplate.replacingOccurrences(of: "{w}", with: w) }
            return "Say “\(w)” out loud in a real sentence today."
        case .write: return "Use “\(w)” in a WhatsApp message today."
        case .spot: return "Spot “\(w)” today: on a sign, in a song, in the news or in a chat."
        case .sentence: return "Write your own sentence with “\(w)”."
        case .teach: return "Teach “\(w)” to someone and explain what it means."
        }
    }
}

public struct MissionGenerator: Sendable {
    public var count: Int

    public init(count: Int = 3) { self.count = count }

    /// Today's missions: words met in the last two weeks, least-used in real life first, a mix of kinds.
    public func missions(for library: Library, at now: Date, calendar: Calendar = .current) -> [Mission] {
        let day = DayKey.of(now, calendar: calendar)
        var rng = SplitMix64(seed: day.stableSeed)
        let twoWeeksAgo = now.addingTimeInterval(-14 * Scheduler.day)
        let firstSeen = Dictionary(library.logs.map { ($0.wordID, $0.date) }, uniquingKeysWith: min)

        var candidates = library.activeWords.filter { w in
            guard w.card.phase != .new else { return false }
            return (firstSeen[w.id] ?? w.addedAt) >= twoWeeksAgo || w.card.stability < 21
        }
        if candidates.isEmpty { candidates = library.activeWords.filter { $0.card.phase != .new } }
        guard !candidates.isEmpty else { return [] }

        candidates = candidates.shuffled(using: &rng).sorted { a, b in
            if a.realLifeUses != b.realLifeUses { return a.realLifeUses < b.realLifeUses }
            return a.card.stability < b.card.stability
        }

        let kindPlan: [MissionKind] = [.say, [.write, .sentence].randomElement(using: &rng)!, [.spot, .teach].randomElement(using: &rng)!]
        var out: [Mission] = []
        var used: Set<String> = []
        for (i, kind) in kindPlan.prefix(count).enumerated() {
            // "Say it" prefers a word that belongs to a place, so the mission can name the place.
            let pick: Word? = kind == .say
                ? candidates.first { w in !used.contains(w.id) && Situation.all.contains { $0.matches(w) && $0.id != "social" } }
                    ?? candidates.first { !used.contains($0.id) }
                : candidates.first { !used.contains($0.id) }
            guard let w = pick else { break }
            used.insert(w.id)
            let situation = kind == .say ? Situation.all.first { $0.matches(w) }?.id : nil
            out.append(Mission(id: "\(day)-\(i)", day: day, wordID: w.id, kind: kind, situationID: situation))
        }
        return out
    }
}

public extension Library {
    /// Makes sure today's missions exist. Returns true if they were (re)generated.
    @discardableResult
    mutating func refreshMissions(at now: Date, calendar: Calendar = .current) -> Bool {
        let day = DayKey.of(now, calendar: calendar)
        if missionsDay == day, !missions.isEmpty { return false }
        missions = MissionGenerator().missions(for: self, at: now, calendar: calendar)
        missionsDay = missions.isEmpty ? nil : day
        return true
    }

    /// Marks a mission done. Using a word in real life counts as a good review.
    @discardableResult
    mutating func completeMission(_ id: String, sentence: String? = nil, at now: Date, scheduler: Scheduler, calendar: Calendar = .current) -> Bool {
        guard let mi = missions.firstIndex(where: { $0.id == id }), !missions[mi].done else { return false }
        missions[mi].done = true
        missions[mi].doneAt = now
        let wordID = missions[mi].wordID
        guard let wi = index(of: wordID) else { return true }
        words[wi].realLifeUses += 1
        if let s = sentence?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            words[wi].personalSentences.append(s)
            if !words[wi].examples.contains(where: { $0.hebrew == s }) {
                words[wi].examples.insert(Example(hebrew: s, english: "Your sentence"), at: 0)
            }
        }
        // Using a word for real counts as using it in context.
        if words[wi].card.phase != .new {
            review(wordID, grade: .good, correct: true, kind: nil, surface: .mission, seconds: nil, at: now, scheduler: scheduler, use: true, calendar: calendar)
        } else {
            markUsed(wordID, at: now, calendar: calendar)
        }
        return true
    }

    mutating func undoMission(_ id: String) {
        guard let mi = missions.firstIndex(where: { $0.id == id }), missions[mi].done else { return }
        missions[mi].done = false
        missions[mi].doneAt = nil
        if let wi = index(of: missions[mi].wordID) { words[wi].realLifeUses = max(0, words[wi].realLifeUses - 1) }
    }

    /// Swaps one mission for another word.
    mutating func swapMission(_ id: String, at now: Date) {
        guard let mi = missions.firstIndex(where: { $0.id == id }) else { return }
        let used = Set(missions.map(\.wordID))
        var rng = SplitMix64(seed: (id + "\(now.timeIntervalSince1970)").stableSeed)
        let pool = activeWords.filter { $0.card.phase != .new && !used.contains($0.id) }
        guard let w = pool.randomElement(using: &rng) else { return }
        missions[mi].wordID = w.id
        missions[mi].situationID = missions[mi].kind == .say ? Situation.all.first { $0.matches(w) }?.id : nil
    }
}

// MARK: - Starter packs

public struct StarterPack: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var hebrewTitle: String
    public var tags: [String]
    public var words: [ImportedWord]
}

public enum StarterPacks {
    struct File: Decodable {
        struct Pack: Decodable {
            var id: String, title: String, hebrewTitle: String, tags: [String], words: [Entry]
        }
        struct Entry: Decodable {
            var he: String, plain: String?, tr: String, en: String, ex: String?, exEn: String?, notes: String?
        }
        var packs: [Pack]
    }

    public static let all: [StarterPack] = load()

    public static func pack(_ id: String) -> StarterPack? { all.first { $0.id == id } }

    static func load() -> [StarterPack] {
        guard let url = Bundle.module.url(forResource: "starter", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.packs.map { p in
            StarterPack(id: p.id, title: p.title, hebrewTitle: p.hebrewTitle, tags: p.tags, words: p.words.map { e in
                ImportedWord(
                    hebrew: e.he, plain: e.plain, transliteration: e.tr, meaning: e.en, notes: e.notes ?? "",
                    example: e.ex.map { Example(hebrew: $0, english: e.exEn ?? "") }, tags: p.tags
                )
            })
        }
    }
}
