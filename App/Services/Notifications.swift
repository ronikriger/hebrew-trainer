import Foundation
import UserNotifications
import WidgetKit
import HebrewCore

/// Pop quizzes: notifications you can answer by pressing and holding, without opening the app.
///
/// Each quiz gets its own category so its three answer buttons can carry the actual meanings.
/// The whole plan is rebuilt whenever the library changes, so a word reviewed in the app
/// isn't asked again an hour later.
final class Notifications: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = Notifications()

    @MainActor weak var model: AppModel?

    private let center = UNUserNotificationCenter.current()
    private var pending: Task<Void, Never>?
    private let lock = NSLock()

    static let quizPrefix = "pop-"
    static let streakID = "streak-saver"

    // MARK: permission

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func isAuthorized() async -> Bool {
        let s = await center.notificationSettings()
        return s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    // MARK: planning

    /// Debounced: many quick changes (a session) cause one reschedule.
    func rescheduleSoon(library: Library) {
        lock.lock()
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await self?.reschedule(library: library)
        }
        lock.unlock()
    }

    func reschedule(library: Library) async {
        guard await isAuthorized() else { return }
        let old = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(Self.quizPrefix) || $0 == Self.streakID }
        center.removePendingNotificationRequests(withIdentifiers: old)

        let now = Date()
        let scheduler = Scheduler(settings: library.settings)
        let plan = NotificationPlanner(days: 2).plan(library, at: now, scheduler: scheduler)
        var categories: Set<UNNotificationCategory> = []

        for quiz in plan {
            let category = "quiz.\(quiz.id)"
            let actions = quiz.choices.enumerated().map { i, text in
                UNNotificationAction(identifier: "answer-\(i)", title: text, options: [])
            }
            categories.insert(UNNotificationCategory(identifier: category, actions: actions, intentIdentifiers: [], options: []))

            let content = UNMutableNotificationContent()
            content.title = "Pop quiz"
            content.body = "What does \(quiz.hebrew) mean? Press and hold to answer."
            content.categoryIdentifier = category
            content.threadIdentifier = "pop-quiz"
            content.interruptionLevel = .active
            content.relevanceScore = 0.6
            content.userInfo = [
                "wordID": quiz.wordID,
                "hebrew": quiz.hebrew,
                "choices": quiz.choices,
                "correctIndex": quiz.correctIndex
            ]
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: quiz.fireDate)
            let request = UNNotificationRequest(identifier: quiz.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            try? await center.add(request)
        }

        // Streak saver: one evening nudge, only if nothing was reviewed today and words are waiting.
        let stats = library.stats(at: now, scheduler: scheduler)
        if !stats.reviewedToday, stats.dueNow + stats.newLeftToday > 0 {
            let hour = max(library.settings.popQuizEndHour - 1, library.settings.popQuizStartHour)
            if let fire = Calendar.current.date(bySettingHour: hour, minute: 30, second: 0, of: now), fire > now {
                let content = UNMutableNotificationContent()
                content.title = stats.streak > 0 ? "Keep your \(stats.streak)-day streak" : "30 seconds of Hebrew?"
                content.body = "\(stats.dueNow + stats.newLeftToday) words are waiting. One quick round is enough."
                content.userInfo = ["route": DeepLink.session.absoluteString]
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                try? await center.add(UNNotificationRequest(identifier: Self.streakID, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }

        center.setNotificationCategories(categories)
    }

    // MARK: delegate

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let action = response.actionIdentifier

        if let route = info["route"] as? String, let url = URL(string: route) {
            PendingRoute.set(url)
            await MainActor.run { [weak self] in self?.model?.becameActive() }
            return
        }
        guard let wordID = info["wordID"] as? String else { return }

        if action.hasPrefix("answer-"), let index = Int(action.dropFirst("answer-".count)) {
            let correctIndex = info["correctIndex"] as? Int ?? -1
            let choices = info["choices"] as? [String] ?? []
            let correct = index == correctIndex
            let outcome = SharedStore.quickReview(wordID: wordID, correct: correct, surface: .notification)
            await sendFeedback(
                hebrew: info["hebrew"] as? String ?? "",
                meaning: choices.indices.contains(correctIndex) ? choices[correctIndex] : "",
                correct: correct,
                nextDue: outcome?.card.due
            )
            WidgetCenter.shared.reloadAllTimelines()
            await MainActor.run { [weak self] in self?.model?.reload() }
        } else if action == UNNotificationDefaultActionIdentifier {
            // Tapped: open a one-word quiz instead.
            PendingRoute.set(URL(string: "\(DeepLink.scheme)://quiz/\(wordID)")!)
            await MainActor.run { [weak self] in self?.model?.becameActive() }
        }
    }

    private func sendFeedback(hebrew: String, meaning: String, correct: Bool, nextDue: Date?) async {
        let content = UNMutableNotificationContent()
        if correct {
            content.title = "Right: \(hebrew) = \(meaning)"
            content.body = "It comes back \(nextDue?.relativeComeback() ?? "later"), just before you'd forget it."
        } else {
            content.title = "\(hebrew) means “\(meaning)”"
            content.body = "You'll see it again \(nextDue?.relativeComeback() ?? "soon")."
        }
        content.threadIdentifier = "pop-quiz"
        content.interruptionLevel = .passive
        try? await center.add(UNNotificationRequest(identifier: "feedback-\(UUID().uuidString)", content: content, trigger: nil))
    }
}
