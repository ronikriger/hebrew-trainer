import AppIntents
import WidgetKit
import HebrewCore

// Intents that run inside the widget when you tap its buttons, without opening the app.

struct RevealWordIntent: AppIntent {
    static var title: LocalizedStringResource = "Show the meaning"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Word ID") var wordID: String

    init() {}
    init(wordID: String) { self.wordID = wordID }

    func perform() async throws -> some IntentResult {
        WidgetState.revealedWordID = wordID
        return .result()
    }
}

struct AnswerWordIntent: AppIntent {
    static var title: LocalizedStringResource = "Answer from the widget"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Word ID") var wordID: String
    @Parameter(title: "Knew it") var knew: Bool

    init() {}
    init(wordID: String, knew: Bool) {
        self.wordID = wordID
        self.knew = knew
    }

    func perform() async throws -> some IntentResult {
        record(wordID: wordID, correct: knew)
        return .result()
    }
}

/// The medium widget's two-choice quiz.
struct PickMeaningIntent: AppIntent {
    static var title: LocalizedStringResource = "Pick a meaning"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Word ID") var wordID: String
    @Parameter(title: "Chosen ID") var chosenID: String

    init() {}
    init(wordID: String, chosenID: String) {
        self.wordID = wordID
        self.chosenID = chosenID
    }

    func perform() async throws -> some IntentResult {
        record(wordID: wordID, correct: wordID == chosenID)
        return .result()
    }
}

private func record(wordID: String, correct: Bool) {
    let outcome = SharedStore.quickReview(wordID: wordID, correct: correct, surface: .widget)
    if let word = SharedStore.store.load().word(wordID) {
        WidgetState.lastResult = .init(
            wordID: wordID, correct: correct, hebrew: word.hebrew, meaning: word.meaning,
            nextDue: outcome?.card.due ?? Date(), at: Date()
        )
    }
    WidgetState.revealedWordID = nil
}

// MARK: - Widget configuration

enum SituationOption: String, AppEnum {
    case line, transport, shop, army, work, home, health, social

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Situation"
    static var caseDisplayRepresentations: [SituationOption: DisplayRepresentation] = [
        .line: "Waiting in line",
        .transport: "Getting around",
        .shop: "Shopping",
        .army: "At the base",
        .work: "At work",
        .home: "At home",
        .health: "Clinic & pharmacy",
        .social: "With friends"
    ]

    var situation: Situation? { Situation.find(rawValue) }
}

struct WordWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Hebrew word"
    static var description = IntentDescription("Shows the word you're closest to forgetting. Pick a situation to focus on its words.")

    @Parameter(title: "Focus on")
    var situation: SituationOption?

    init() {}
}
