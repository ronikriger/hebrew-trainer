import AppIntents
import WidgetKit
import HebrewCore

// Siri and Shortcuts. Also the way to automate: "When I arrive at the base, practise base words."

struct QuizMeIntent: AppIntent {
    static var title: LocalizedStringResource = "Quiz me in Hebrew"
    static var description = IntentDescription("Starts a 30-second Hebrew session.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        PendingRoute.set(DeepLink.session)
        return .result()
    }
}

struct PracticeSituationIntent: AppIntent {
    static var title: LocalizedStringResource = "Practise words for a situation"
    static var description = IntentDescription("Starts a session with the words for where you are: in line, on the bus, at the base...")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Situation", default: .line)
    var situation: SituationOption

    func perform() async throws -> some IntentResult {
        PendingRoute.set(DeepLink.situation(situation.rawValue))
        return .result()
    }
}

struct AddHebrewWordsIntent: AppIntent {
    static var title: LocalizedStringResource = "Add Hebrew words"
    static var description = IntentDescription("Adds words from text: a table from a Claude practice chat, or lines like “שָׁלוֹם – shalom – hello”.")

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true))
    var text: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let report = Importer.parse(text)
        guard !report.words.isEmpty else {
            return .result(dialog: "I couldn't find any words. Each line needs Hebrew and a meaning.")
        }
        var added = 0
        var duplicates = 0
        SharedStore.store.update { lib in
            let r = lib.add(report.words, source: .imported)
            added = r.added.count
            duplicates = r.duplicates
        }
        WidgetCenter.shared.reloadAllTimelines()
        if added == 0 {
            return .result(dialog: "All \(duplicates) words were already in your list.")
        }
        return .result(dialog: "Added \(added) words. They come first in your next quiz.")
    }
}

struct DueWordsIntent: AppIntent {
    static var title: LocalizedStringResource = "Hebrew words due"
    static var description = IntentDescription("Tells you how many Hebrew words are waiting.")

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Int> {
        let lib = SharedStore.store.load()
        let scheduler = SharedStore.scheduler(for: lib)
        let stats = lib.stats(at: Date(), scheduler: scheduler)
        let next = lib.spotlightWord(at: Date(), scheduler: scheduler)
        let tail = next.map { " Next up: \($0.display(fadeAfterDays: lib.settings.niqqudFadeDays))." } ?? ""
        let dialog: IntentDialog = stats.dueNow == 0
            ? "Nothing is due right now.\(tail)"
            : "\(stats.dueNow) words are due.\(tail)"
        return .result(value: stats.dueNow, dialog: dialog)
    }
}

struct HebrewShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: QuizMeIntent(),
            phrases: ["Quiz me with \(.applicationName)", "Start \(.applicationName)"],
            shortTitle: "Quiz me",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: PracticeSituationIntent(),
            phrases: ["Practise \(\.$situation) words in \(.applicationName)"],
            shortTitle: "Practise a situation",
            systemImageName: "mappin.and.ellipse"
        )
        AppShortcut(
            intent: AddHebrewWordsIntent(),
            phrases: ["Add words to \(.applicationName)"],
            shortTitle: "Add words",
            systemImageName: "text.badge.plus"
        )
        AppShortcut(
            intent: DueWordsIntent(),
            phrases: ["How many words are due in \(.applicationName)"],
            shortTitle: "Words due",
            systemImageName: "number"
        )
    }
}
