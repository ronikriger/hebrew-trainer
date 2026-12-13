import SwiftUI
import HebrewCore

/// Getting words in: paste from a Claude practice chat (the main way), or type one.
struct AddWordsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .paste
    @State private var text: String
    @State private var situationTag: String? = nil
    @State private var showHelp = false
    @State private var copiedPrompt = false

    // One word
    @State private var hebrew = ""
    @State private var meaning = ""
    @State private var translit = ""
    @State private var example = ""
    @State private var exampleEnglish = ""
    @State private var notes = ""

    enum Mode: String, CaseIterable { case paste = "Paste a list", single = "One word" }

    init(prefill: String = "") {
        _text = State(initialValue: prefill)
    }

    static let claudePrompt = """
    Please give me today's Hebrew words as a table with these columns: \
    Hebrew (with niqqud) | Transliteration | Meaning | Example sentence | Example translation | \
    Memory hook (a short, vivid way to remember it)
    """

    var body: some View {
        NavigationStack {
            Form {
                Picker("How", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                switch mode {
                case .paste: pasteSection
                case .single: singleSection
                }

                Section {
                    Picker("Where you'll use them", selection: $situationTag) {
                        Text("Anywhere").tag(String?.none)
                        ForEach(Situation.all) { s in
                            Label(s.title, systemImage: s.symbol).tag(Optional(s.tags[0]))
                        }
                    }
                } footer: {
                    Text("Tagging words with a place puts them in that place's quick sessions and missions.")
                }
            }
            .navigationTitle("Add words")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(addTitle, action: add)
                        .disabled(itemsToAdd.isEmpty)
                        .fontWeight(.semibold)
                }
            }
        }
    }

    // MARK: paste

    private var report: Importer.Report { Importer.parse(text) }

    @ViewBuilder
    private var pasteSection: some View {
        Section {
            HStack {
                PasteButton(payloadType: String.self) { strings in
                    guard let s = strings.first else { return }
                    Task { @MainActor in text = text.isEmpty ? s : text + "\n" + s }
                }
                .buttonBorderShape(.capsule)
                .labelStyle(.titleAndIcon)
                Spacer()
                if !text.isEmpty {
                    Button("Clear") { text = "" }
                        .font(.subheadline)
                }
            }
            TextEditor(text: $text)
                .frame(minHeight: 140)
                .font(.body)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Paste the table from your Hebrew practice, or lines like\nשָׁלוֹם – shalom – hello")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 4)
                            .allowsHitTesting(false)
                    }
                }
        } header: {
            Text("From your Claude practice")
        } footer: {
            Button(showHelp ? "Hide tips" : "How do I get my words from Claude?") {
                withAnimation { showHelp.toggle() }
            }
            .font(.footnote)
        }

        if showHelp {
            Section("Tips") {
                Text("At the end of a practice chat, ask Claude for the day's words as a table. This request gives the best result:")
                    .font(.subheadline)
                Text(Self.claudePrompt)
                    .font(.callout.monospaced())
                    .padding(10)
                    .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                Button {
                    UIPasteboard.general.string = Self.claudePrompt
                    copiedPrompt = true
                } label: {
                    Label(copiedPrompt ? "Copied" : "Copy this request", systemImage: copiedPrompt ? "checkmark" : "doc.on.doc")
                }
                Text("Then copy Claude's answer and come back here. You can also select text in any app and share it to Hebrew Trainer with the “Add Hebrew words” shortcut.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }

        let r = report
        if !text.isEmpty {
            Section {
                if r.words.isEmpty {
                    Label("No words found yet. Each line needs Hebrew and a meaning.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(r.words.enumerated()), id: \.offset) { _, item in
                    let duplicate = isDuplicate(item)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.meaning).font(.subheadline.weight(.medium))
                            HStack(spacing: 6) {
                                if !item.transliteration.isEmpty { Text(item.transliteration).italic() }
                                if item.example != nil { Image(systemName: "text.quote").accessibilityLabel("Has an example") }
                                if duplicate { Text("already in your list") }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(item.hebrew).font(Theme.hebrew(20, weight: .semibold)).hebrewText()
                    }
                    .opacity(duplicate ? 0.45 : 1)
                }
                ForEach(r.skipped, id: \.self) { line in
                    Label(line, systemImage: "questionmark.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            } header: {
                Text(previewHeader(r))
            } footer: {
                if !r.skipped.isEmpty {
                    Text("Lines marked with ? have Hebrew but no meaning I could read. Add “– meaning” to them.")
                }
            }
        }
    }

    private func previewHeader(_ r: Importer.Report) -> String {
        let fresh = r.words.filter { !isDuplicate($0) }.count
        let dup = r.words.count - fresh
        return "\(fresh) new" + (dup > 0 ? " · \(dup) already in your list" : "")
    }

    private func isDuplicate(_ item: ImportedWord) -> Bool {
        let key = Word(hebrew: item.hebrew, plain: item.plain, meaning: item.meaning).key
        return model.library.words.contains { $0.key == key }
    }

    // MARK: one word

    @ViewBuilder
    private var singleSection: some View {
        Section("The word") {
            TextField("Hebrew, e.g. תּוֹר", text: $hebrew)
                .font(.title3)
                .multilineTextAlignment(.trailing)
                .environment(\.layoutDirection, .rightToLeft)
                .autocorrectionDisabled()
            TextField("Meaning, e.g. a line, a queue", text: $meaning)
            TextField("Transliteration (optional), e.g. tor", text: $translit)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
        Section {
            TextField("Example in Hebrew (optional)", text: $example, axis: .vertical)
                .multilineTextAlignment(.trailing)
                .environment(\.layoutDirection, .rightToLeft)
            TextField("Its translation", text: $exampleEnglish, axis: .vertical)
            TextField("Notes (optional): gender, plural, slang…", text: $notes, axis: .vertical)
        } header: {
            Text("Context")
        } footer: {
            if !hebrew.isEmpty, !HebrewText.containsHebrew(hebrew) {
                Text("The Hebrew field needs Hebrew letters. Add the Hebrew keyboard in iPhone Settings › General › Keyboard.")
                    .foregroundStyle(.orange)
            } else {
                Text("An example sentence unlocks “fill the gap” questions, which train the word in context.")
            }
        }
    }

    // MARK: add

    private var itemsToAdd: [ImportedWord] {
        switch mode {
        case .paste:
            return report.words
        case .single:
            let he = hebrew.trimmingCharacters(in: .whitespaces)
            let en = meaning.trimmingCharacters(in: .whitespaces)
            guard HebrewText.containsHebrew(he), !en.isEmpty else { return [] }
            let ex = example.trimmingCharacters(in: .whitespaces)
            return [ImportedWord(
                hebrew: he,
                transliteration: translit.trimmingCharacters(in: .whitespaces),
                meaning: en,
                notes: notes.trimmingCharacters(in: .whitespaces),
                example: ex.isEmpty ? nil : Example(hebrew: ex, english: exampleEnglish.trimmingCharacters(in: .whitespaces))
            )]
        }
    }

    private var addTitle: String {
        let n = itemsToAdd.filter { !isDuplicate($0) }.count
        return n > 1 ? "Add \(n)" : "Add"
    }

    private func add() {
        let items = itemsToAdd
        let tags = situationTag.map { [$0] } ?? []
        let result = model.mutate { $0.add(items, source: mode == .paste ? .imported : .manual, extraTags: tags) }
        Haptics.right()
        if result.added.isEmpty {
            model.flash(result.duplicates > 0 ? "Those words are already in your list" : "Nothing added")
        } else {
            model.flash("Added \(result.added.count) \(result.added.count == 1 ? "word" : "words"). They come first in your next quiz")
        }
        model.addWordsPrefill = ""
        dismiss()
    }
}

/// Edit a word's text. Progress is kept.
struct EditWordView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let word: Word
    @State private var hebrew: String
    @State private var plain: String
    @State private var meaning: String
    @State private var translit: String
    @State private var notes: String
    @State private var hook: String
    @State private var examples: [Example]
    @State private var tags: Set<String>

    init(word: Word) {
        self.word = word
        _hebrew = State(initialValue: word.hebrew)
        _plain = State(initialValue: word.plain ?? "")
        _meaning = State(initialValue: word.meaning)
        _translit = State(initialValue: word.transliteration)
        _notes = State(initialValue: word.notes)
        _hook = State(initialValue: word.memoryHook)
        _examples = State(initialValue: word.examples)
        _tags = State(initialValue: Set(word.tags))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Hebrew") {
                        TextField("Hebrew", text: $hebrew).multilineTextAlignment(.trailing).font(.title3)
                    }
                    LabeledContent("Without niqqud") {
                        TextField(HebrewText.stripNiqqud(hebrew), text: $plain).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Meaning") {
                        TextField("Meaning", text: $meaning).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Sounds like") {
                        TextField("Transliteration", text: $translit).multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                    }
                    TextField("Notes", text: $notes, axis: .vertical)
                    TextField("Memory hook: a sound-alike or a funny picture", text: $hook, axis: .vertical)
                } footer: {
                    Text("“Without niqqud” is only needed when the everyday spelling adds letters, like חַיָּל → חייל.")
                }
                Section {
                    ForEach(examples.indices, id: \.self) { i in
                        VStack(alignment: .trailing) {
                            TextField("Hebrew sentence", text: $examples[i].hebrew, axis: .vertical)
                                .multilineTextAlignment(.trailing)
                            TextField("Translation", text: $examples[i].english, axis: .vertical)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { examples.remove(atOffsets: $0) }
                    Button("Add an example") { examples.append(Example(hebrew: "", english: "")) }
                } header: {
                    Text("Examples")
                } footer: {
                    Text("A sentence with the word unlocks “fill the gap” questions.")
                }
                Section("Places") {
                    ForEach(Situation.all) { s in
                        let tag = s.tags[0]
                        Toggle(isOn: Binding(
                            get: { tags.contains(tag) },
                            set: { on in if on { tags.insert(tag) } else { tags.remove(tag) } }
                        )) {
                            Label(s.title, systemImage: s.symbol)
                        }
                    }
                }
            }
            .navigationTitle("Edit word")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!HebrewText.containsHebrew(hebrew) || meaning.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        let id = word.id
        let cleanExamples = examples.filter { HebrewText.containsHebrew($0.hebrew) }
        let p = plain.trimmingCharacters(in: .whitespaces)
        model.mutate { lib in
            guard let i = lib.index(of: id) else { return }
            lib.words[i].hebrew = hebrew.trimmingCharacters(in: .whitespaces)
            lib.words[i].plain = p.isEmpty || p == HebrewText.stripNiqqud(lib.words[i].hebrew) ? nil : p
            lib.words[i].meaning = meaning.trimmingCharacters(in: .whitespaces)
            lib.words[i].transliteration = translit.trimmingCharacters(in: .whitespaces)
            lib.words[i].notes = notes.trimmingCharacters(in: .whitespaces)
            lib.words[i].memoryHook = String(hook.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
            lib.words[i].examples = cleanExamples
            // Keep pack tags that aren't place tags, replace place tags with the chosen ones.
            let placeTags = Set(Situation.all.map { $0.tags[0] })
            lib.words[i].tags = Array(Set(lib.words[i].tags.filter { !placeTags.contains($0) }).union(tags)).sorted()
        }
        dismiss()
    }
}
