import SwiftUI
import HebrewCore

// Small reusable pieces used across screens.

/// A Hebrew word in large type, right to left, with an optional speaker button.
struct HebrewWordView: View {
    @Environment(AppModel.self) private var model
    var word: Word
    var size: CGFloat = 44
    var forceNiqqud = false
    var showsTransliteration = true
    var speaks = true
    var color: Color = .primary

    var body: some View {
        VStack(spacing: 6) {
            Text(word.display(fadeAfterDays: model.settings.niqqudFadeDays, forceNiqqud: forceNiqqud))
                .font(Theme.hebrew(size))
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
                .lineLimit(2)
                .hebrewText()
                .accessibilityLabel(word.hebrew)
            if showsTransliteration, !word.transliteration.isEmpty {
                Text(word.transliteration)
                    .font(.callout.italic())
                    .foregroundStyle(color.opacity(0.7))
            }
        }
        .overlay(alignment: .topTrailing) {
            if speaks, model.speech.hasHebrewVoice {
                SpeakButton(text: word.unvocalized)
                    .offset(x: 36, y: -6)
            }
        }
    }
}

struct SpeakButton: View {
    @Environment(AppModel.self) private var model
    var text: String
    var size: Font = .title3

    var body: some View {
        Button {
            model.speak(text)
            Haptics.tap()
        } label: {
            Image(systemName: "speaker.wave.2.fill")
                .font(size)
                .padding(8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel("Say it")
    }
}

/// A tag-like capsule.
struct Pill: View {
    var text: String
    var symbol: String?
    var tint: Color = Theme.sea

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.12), in: Capsule())
        .foregroundStyle(tint)
    }
}

/// How well a word is known, as a small coloured badge.
struct MaturityBadge: View {
    var maturity: Maturity

    var body: some View {
        Pill(text: maturity.label, symbol: symbol, tint: color)
    }

    private var symbol: String {
        switch maturity {
        case .new: return "sparkle"
        case .learning: return "leaf"
        case .young: return "tree"
        case .known: return "checkmark.seal.fill"
        }
    }

    var color: Color { Self.color(maturity) }

    static func color(_ m: Maturity) -> Color {
        switch m {
        case .new: return .gray
        case .learning: return Theme.stageLearning
        case .young: return Theme.stageYoung
        case .known: return Theme.stageKnown
        }
    }
}

/// A big primary button.
struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.sea

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(tint.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(.white)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A quieter button, for the second choice next to a primary one.
struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.sea

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(tint.opacity(configuration.isPressed ? 0.2 : 0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(tint)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Where a word stands towards mastery: three dots for the three ways, one ring for your own sentence.
struct MasteryDots: View {
    var word: Word

    var body: some View {
        let done = word.isMastered || word.mastery.knew
        let n = done ? 3 : word.mastery.checkCount
        let used = done || word.mastery.usedOn != nil
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(i < n ? Theme.stageKnown : Color.secondary.opacity(0.22))
                    .frame(width: 7, height: 7)
            }
            Circle()
                .strokeBorder(used ? Theme.sun : Color.secondary.opacity(0.35), lineWidth: 2)
                .background(Circle().fill(used ? Theme.sun : .clear))
                .frame(width: 8, height: 8)
                .padding(.leading, 2)
        }
        .accessibilityElement()
        .accessibilityLabel("Right in \(n) of 3 ways, own sentence \(used ? "done" : "not yet")")
    }
}

/// "Right in 2 of 3 ways · next: producing it · no sentence yet", with the dots.
struct MasteryLine: View {
    var word: Word

    var body: some View {
        HStack(spacing: 8) {
            MasteryDots(word: word)
            Text(word.masteryLine)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

extension MasteryState {
    var color: Color {
        switch self {
        case .new: return .gray
        case .learning: return Theme.stageLearning
        case .mastered: return Theme.stageKnown
        case .knew: return Theme.stageYoung
        }
    }
}

/// A card container.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct SectionTitle: View {
    var text: String
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.title3.bold())
            Spacer()
            if let trailing { Text(trailing).font(.subheadline).foregroundStyle(.secondary) }
        }
    }
}

/// Banner for short confirmations ("Added 12 words").
struct BannerView: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.thinMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func right() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func wrong() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    static func select() { UISelectionFeedbackGenerator().selectionChanged() }
}

extension Date {
    var shortDay: String { formatted(.dateTime.weekday(.abbreviated)) }
}

/// "Good evening" etc., with the Hebrew alongside (learning by osmosis).
enum Greeting {
    static func now(_ date: Date = Date()) -> (hebrew: String, english: String) {
        let h = Calendar.current.component(.hour, from: date)
        switch h {
        case 5..<12: return ("בוקר טוב", "Good morning")
        case 12..<17: return ("צהריים טובים", "Good afternoon")
        case 17..<22: return ("ערב טוב", "Good evening")
        default: return ("לילה טוב", "Good night")
        }
    }
}
