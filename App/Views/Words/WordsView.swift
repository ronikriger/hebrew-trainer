import SwiftUI
import HebrewCore

/// All your words: search, filter, practise a group, add more.
struct WordsView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var filter: Filter = .all
    @State private var sort: Sort = .due
    @State private var pendingDelete: Word? = nil

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", due = "Due", own = "Yours", learning = "Learning", almost = "Almost", mastered = "Mastered", knew = "Knew it", new = "Not started", hard = "Tricky", paused = "Hidden"
        var id: String { rawValue }
    }

    enum Sort: String, CaseIterable, Identifiable {
        case due = "Due first", common = "Most common", weakest = "Weakest first", newest = "Newest first", alphabet = "א–ת"
        var id: String { rawValue }
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.wordPath) {
            let words = filtered
            let counts = allCounts
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Filter.allCases) { f in
                                let count = counts[f] ?? 0
                                Button {
                                    Haptics.select()
                                    filter = f
                                } label: {
                                    Text(count > 0 && f != .all ? "\(f.rawValue) \(count)" : f.rawValue)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(filter == f ? Theme.sea : Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                                        .foregroundStyle(filter == f ? Color.white : Color.primary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(filter == f ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                if words.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label(query.isEmpty ? "No words here" : "No matches", systemImage: query.isEmpty ? "tray" : "magnifyingglass")
                        } description: {
                            Text(query.isEmpty ? emptyText : "Try the word without niqqud, or its meaning.")
                        } actions: {
                            if query.isEmpty, filter == .all || filter == .own {
                                Button("Add words") { model.showAddWords = true }
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(words) { word in
                            NavigationLink(value: word.id) {
                                WordRow(word: word)
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    model.startSession(.words([word.id]))
                                } label: {
                                    Label("Practise", systemImage: "play.fill")
                                }
                                .tint(Theme.sea)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    pendingDelete = word
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    model.mutate { lib in
                                        if let i = lib.index(of: word.id) { lib.words[i].suspended.toggle() }
                                    }
                                } label: {
                                    Label(word.suspended ? "Resume" : "Pause", systemImage: word.suspended ? "play" : "pause")
                                }
                                .tint(.orange)
                            }
                        }
                    } header: {
                        Text("\(words.count) \(words.count == 1 ? "word" : "words")")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, prompt: "Hebrew, meaning or sound")
            .navigationTitle("Words")
            .navigationDestination(for: String.self) { id in
                WordDetailView(wordID: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(Sort.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !words.isEmpty, filter != .paused {
                        Button {
                            model.startSession(.words(Array(words.filter { !$0.suspended }.prefix(20).map(\.id))))
                        } label: {
                            Image(systemName: "play.circle")
                        }
                        .accessibilityLabel("Practise these words")
                    }
                    Button {
                        model.addWordsPrefill = ""
                        model.showAddWords = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add words")
                }
            }
            .sheet(isPresented: $model.showAddWords) {
                AddWordsView(prefill: model.addWordsPrefill)
            }
            .confirmationDialog(
                "Delete \(pendingDelete.map { HebrewText.stripNiqqud($0.hebrew) } ?? "")?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete word and its history", role: .destructive) {
                    if let w = pendingDelete { model.mutate { $0.delete(w.id) } }
                    pendingDelete = nil
                }
            } message: {
                Text("To stop seeing it without losing progress, pause it instead.")
            }
        }
    }

    private var emptyText: String {
        switch filter {
        case .due: return "Nothing is due. Words come back just before you'd forget them."
        case .own: return "Paste the words from your Claude practice and they'll show up here, first in line."
        case .mastered: return "A word is mastered when it's right in 3 kinds of question on 3 different days and you've used it in a sentence."
        case .almost: return "Words right on 2 of the 3 days show up here."
        case .knew: return "Words you marked as already known while sorting or learning."
        case .learning: return "Words you've started and not mastered yet."
        case .hard: return "No tricky words yet: these are the ones you miss more than once."
        case .paused: return "Swipe left on a word to hide it from your lessons."
        default: return "Add words or turn on a starter pack in Settings."
        }
    }

    // MARK: filtering

    private func matches(_ w: Word, _ f: Filter, now: Date) -> Bool {
        if f == .paused { return w.suspended }
        guard !w.suspended else { return false }
        switch f {
        case .all: return true
        case .due: return w.card.phase != .new && w.card.isDue(at: now)
        case .own: return w.isOwn
        case .new: return w.masteryState == .new
        case .learning: return w.masteryState == .learning
        case .almost: return w.masteryState == .learning && w.mastery.checkCount >= 2
        case .mastered: return w.masteryState == .mastered
        case .knew: return w.masteryState == .knew
        case .hard: return w.card.lapses >= 2 || (w.card.phase != .new && w.card.difficulty > 7)
        case .paused: return w.suspended
        }
    }

    /// Every filter's count in one pass over the words.
    private var allCounts: [Filter: Int] {
        let now = Date()
        var out: [Filter: Int] = [:]
        for w in model.library.words {
            for f in Filter.allCases where matches(w, f, now: now) { out[f, default: 0] += 1 }
        }
        return out
    }

    private var filtered: [Word] {
        let now = Date()
        let scheduler = model.scheduler
        var list = model.library.words.filter { matches($0, filter, now: now) }
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            let key = HebrewText.key(q)
            let lower = q.lowercased()
            list = list.filter { w in
                (!key.isEmpty && w.key.contains(key))
                    || w.meaning.lowercased().contains(lower)
                    || w.transliteration.lowercased().contains(lower)
                    || w.tags.contains { $0.lowercased() == lower }
            }
        }
        switch sort {
        case .due:
            list.sort { a, b in
                if (a.card.phase == .new) != (b.card.phase == .new) { return b.card.phase == .new }
                return a.card.due < b.card.due
            }
        case .weakest:
            list.sort { scheduler.retrievability($0.card, at: now) < scheduler.retrievability($1.card, at: now) }
        case .common:
            list.sort { ($0.rank ?? .max, $0.addedAt) < ($1.rank ?? .max, $1.addedAt) }
        case .newest:
            list.sort { $0.addedAt > $1.addedAt }
        case .alphabet:
            list.sort { $0.unvocalized.compare($1.unvocalized, locale: Locale(identifier: "he")) == .orderedAscending }
        }
        return list
    }
}

struct WordRow: View {
    @Environment(AppModel.self) private var model
    var word: Word

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 4) {
                MasteryDots(word: word)
                if let rank = word.rank {
                    Text("#\(rank)").font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                }
            }
            .frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(word.meaning)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if !word.transliteration.isEmpty {
                        Text(word.transliteration).italic()
                    }
                    if word.card.phase != .new {
                        Text("· \(word.card.isDue(at: .now) ? "due now" : "back " + word.card.due.relativeComeback())")
                    }
                    if word.realLifeUses > 0 {
                        Image(systemName: "bubble.left.fill").foregroundStyle(Theme.sun)
                            .accessibilityLabel("Used in real life")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer()
            Text(word.display(fadeAfterDays: model.settings.niqqudFadeDays))
                .font(Theme.hebrew(22, weight: .semibold))
                .hebrewText()
        }
        .opacity(word.suspended ? 0.5 : 1)
        .padding(.vertical, 2)
    }
}
