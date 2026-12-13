import SwiftUI
import HebrewCore

/// Four short pages: what it is, which words, how often to be quizzed, and the widget.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var page = 0
    @State private var packs: Set<String> = ["line", "everyday", "shop"]
    @State private var newPerDay = 10
    @State private var popQuizzes = 4
    @State private var notificationsAllowed: Bool? = nil

    var body: some View {
        ZStack {
            Theme.skyGradient.ignoresSafeArea()
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    welcome.tag(0)
                    choosePacks.tag(1)
                    popQuizPage.tag(2)
                    widgetPage.tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                Button(page == 3 ? "Start learning" : "Next") {
                    if page < 3 {
                        withAnimation { page += 1 }
                    } else {
                        finish()
                    }
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.seaDeep))
                .disabled(page == 1 && packs.isEmpty && !hasOwnWords)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
        }
        .foregroundStyle(.white)
    }

    private var hasOwnWords: Bool { model.library.words.contains { $0.isOwn } }

    // MARK: pages

    private var welcome: some View {
        VStack(spacing: 24) {
            Spacer()
            LockScreenIllustration()
            VStack(spacing: 10) {
                Text("Your own Hebrew trainer")
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                Text("Seeing a word once doesn't make it stick. Meeting it again and again, just before you'd forget it, does.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .opacity(0.9)
            }
            VStack(alignment: .leading, spacing: 12) {
                Feature(symbol: "lock.iphone", text: "A word on your lock screen, every time you look")
                Feature(symbol: "timer", text: "30-second quizzes while you wait in line")
                Feature(symbol: "bubble.left.and.text.bubble.right", text: "Daily missions to use the words for real")
            }
            Spacer()
        }
        .padding(.horizontal, 28)
    }

    private var choosePacks: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Which words first?")
                    .font(.largeTitle.bold())
                    .padding(.top, 40)
                Text("Start with a few packs. You can add your own words from your Claude practice any time, and they always come first.")
                    .opacity(0.9)
                ForEach(StarterPacks.all) { pack in
                    let on = packs.contains(pack.id)
                    Button {
                        Haptics.select()
                        if on { packs.remove(pack.id) } else { packs.insert(pack.id) }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.title2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pack.title).font(.headline)
                                Text("\(pack.words.count) words · \(pack.words.prefix(3).map { HebrewText.stripNiqqud($0.hebrew) }.joined(separator: " · "))")
                                    .font(.subheadline)
                                    .opacity(0.8)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(pack.hebrewTitle).font(Theme.hebrew(17, weight: .semibold)).opacity(0.85)
                        }
                        .padding(14)
                        .background(.white.opacity(on ? 0.22 : 0.08), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                VStack(alignment: .leading, spacing: 6) {
                    Stepper(value: $newPerDay, in: 3...30) {
                        Text("New words a day: **\(newPerDay)**")
                    }
                    Text(newPerDay <= 10
                         ? "About \(newPerDay * 5) quick reviews a day once things settle. Easy to keep up."
                         : "Heavier: about \(newPerDay * 5) reviews a day. Lower it if you fall behind.")
                        .font(.footnote).opacity(0.8)
                }
                .padding(14)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    private var popQuizPage: some View {
        VStack(spacing: 22) {
            Spacer()
            NotificationIllustration()
            Text("Pop quizzes")
                .font(.largeTitle.bold())
            Text("A few times a day, a notification asks you one word, timed for when you're about to forget it. Press and hold to answer without opening the app.")
                .multilineTextAlignment(.center)
                .opacity(0.9)
            Stepper(value: $popQuizzes, in: 0...12) {
                Text(popQuizzes == 0 ? "Pop quizzes: **off**" : "Pop quizzes a day: **\(popQuizzes)**")
            }
            .padding(14)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
            if popQuizzes > 0 {
                Button {
                    Task { notificationsAllowed = await Notifications.shared.requestPermission() }
                } label: {
                    Label(notificationsAllowed == true ? "Notifications on" : "Allow notifications",
                          systemImage: notificationsAllowed == true ? "checkmark" : "bell.badge")
                }
                .buttonStyle(.borderedProminent)
                .tint(.white.opacity(0.25))
                .disabled(notificationsAllowed == true)
                if notificationsAllowed == false {
                    Text("Notifications are off. You can turn them on later in Settings.")
                        .font(.footnote).opacity(0.85)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 28)
    }

    private var widgetPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Put it on your lock screen")
                    .font(.largeTitle.bold())
                    .padding(.top, 40)
                Text("This is the heart of it: every time you check the time, you see a word. Tap it to check yourself.")
                    .opacity(0.9)
                Step(n: 1, text: "Lock your iPhone, then touch and hold the lock screen.")
                Step(n: 2, text: "Tap **Customize**, then **Lock Screen**.")
                Step(n: 3, text: "Tap the box under the clock and choose **Hebrew Trainer**.")
                Step(n: 4, text: "Pick the wide widget. It shows a word; tap the eye to reveal it, then ✓ or ✗.")
                Text("Tip: also add the **Missions** widget to your home screen, so you see today's real-life tasks.")
                    .font(.footnote)
                    .padding(12)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal, 24)
        }
    }

    // MARK: finish

    private func finish() {
        let chosen = StarterPacks.all.filter { packs.contains($0.id) }
        model.mutate { lib in
            for pack in chosen { lib.enablePack(pack) }
            lib.settings.newWordsPerDay = newPerDay
            lib.settings.popQuizzesPerDay = popQuizzes
            lib.settings.onboarded = true
            lib.refreshMissions(at: Date())
        }
        Haptics.right()
        model.startSession(.standard)
    }
}

private struct Feature: View {
    var symbol: String
    var text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).frame(width: 30)
            Text(text).font(.callout)
        }
    }
}

private struct Step: View {
    var n: Int
    var text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(.headline)
                .frame(width: 30, height: 30)
                .background(.white.opacity(0.2), in: Circle())
            Text(text).font(.callout)
            Spacer(minLength: 0)
        }
    }
}

/// A drawn lock screen with the word widget under the clock.
struct LockScreenIllustration: View {
    var body: some View {
        VStack(spacing: 6) {
            Text(Date.now, format: .dateTime.weekday(.wide).day().month())
                .font(.subheadline.weight(.semibold))
                .opacity(0.85)
            Text("8:41")
                .font(.system(size: 64, weight: .bold, design: .rounded))
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("תּוֹר").font(Theme.hebrew(24)).hebrewText()
                    Text("tor · tap to check").font(.caption2).opacity(0.8)
                }
                Spacer()
                Image(systemName: "eye.fill")
                    .padding(8)
                    .background(.white.opacity(0.25), in: Circle())
            }
            .padding(12)
            .frame(width: 210)
            .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: 16))
        }
        .padding(.vertical, 22)
        .frame(width: 250)
        .background(Theme.seaDeep.opacity(0.35), in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 36, style: .continuous).stroke(.white.opacity(0.3), lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A lock screen showing the Hebrew word tor under the clock")
    }
}

private struct NotificationIllustration: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "a.book.closed.fill")
                Text("HEBREW TRAINER").font(.caption2.weight(.semibold)).opacity(0.7)
                Spacer()
                Text("now").font(.caption2).opacity(0.7)
            }
            Text("Pop quiz").font(.subheadline.bold())
            Text("What does חשבון mean?").font(.subheadline)
            HStack(spacing: 6) {
                ForEach(["the bill", "change", "receipt"], id: \.self) { t in
                    Text(t).font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.white.opacity(0.2), in: Capsule())
                }
            }
        }
        .padding(14)
        .frame(maxWidth: 300)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A notification asking what a Hebrew word means, with three answers")
    }
}
