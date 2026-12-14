import SwiftUI
import UniformTypeIdentifiers
import WidgetKit
import HebrewCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var notificationsAllowed = true
    @State private var exporting = false
    @State private var importing = false
    @State private var confirmReset = false
    @State private var backup: BackupDocument? = nil
    @State private var importError: String? = nil
    @State private var speechRate = 0.42
    @State private var syncInput = ""
    @State private var syncMessage: String? = nil
    @State private var connecting = false
    @State private var pasting = false
    @State private var pasteText = ""

    var body: some View {
        NavigationStack {
            Form {
                learningSection
                quizzesSection
                packsSection
                displaySection
                widgetSection
                syncSection
                dataSection
                aboutSection
            }
            .navigationTitle("Settings")
            .task {
                speechRate = model.settings.speechRate
                notificationsAllowed = await Notifications.shared.isAuthorized()
            }
            .fileExporter(isPresented: $exporting, document: backup, contentType: .json, defaultFilename: "hebrew-trainer-backup") { _ in }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                restore(result)
            }
            .alert("Couldn't restore", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "")
            }
            .alert("Paste progress", isPresented: $pasting) {
                TextField("Paste the copied progress here", text: $pasteText)
                Button("Restore") { if !pasteProgress(pasteText) { importError = "That isn't progress copied from this app." } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Copy it in the web app (Settings › Copy progress), then paste it here. Each word keeps its newer copy.")
            }
            .confirmationDialog("Start all words over?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset all progress", role: .destructive) {
                    model.mutate { $0.resetProgress() }
                    model.flash("Progress reset")
                }
            } message: {
                Text("Your words stay. Their review history and schedule are cleared. Consider a backup first.")
            }
        }
    }

    // MARK: sections

    private var learningSection: some View {
        Section {
            Stepper(value: binding(\.newWordsPerDay), in: 0...40) {
                LabeledContent("New words a day", value: "\(model.settings.newWordsPerDay)")
            }
            Stepper(value: binding(\.sessionSeconds), in: 20...120, step: 10) {
                LabeledContent("Quick session", value: "\(model.settings.sessionSeconds) seconds")
            }
            Picker("Remember target", selection: binding(\.desiredRetention)) {
                Text("85%: fewer reviews").tag(0.85)
                Text("90%: balanced").tag(0.9)
                Text("95%: more reviews").tag(0.95)
            }
            LabeledContent("Goal", value: "Master the 4,000 most common words")
            Button("Sort the 4,000: mark words you already know") { model.showSort = true }
            Picker("Rest day (keeps your streak)", selection: binding(\.restWeekday)) {
                Text("None").tag(Int?.none)
                ForEach(1...7, id: \.self) { d in
                    Text(Calendar.current.weekdaySymbols[d - 1]).tag(Optional(d))
                }
            }
        } header: {
            Text("Learning")
        } footer: {
            Text("Each new word adds about 5 short reviews over the next weeks. The remember target is how sure you want to be of each word when it comes back.")
        }
    }

    private var quizzesSection: some View {
        Section {
            Stepper(value: binding(\.popQuizzesPerDay), in: 0...12) {
                LabeledContent("Pop quizzes a day", value: model.settings.popQuizzesPerDay == 0 ? "Off" : "\(model.settings.popQuizzesPerDay)")
            }
            if model.settings.popQuizzesPerDay > 0 {
                Picker("From", selection: binding(\.popQuizStartHour)) {
                    ForEach(5..<model.settings.popQuizEndHour, id: \.self) { Text(Self.hour($0)).tag($0) }
                }
                Picker("Until", selection: binding(\.popQuizEndHour)) {
                    ForEach((model.settings.popQuizStartHour + 1)...23, id: \.self) { Text(Self.hour($0)).tag($0) }
                }
                if !notificationsAllowed {
                    Button("Turn on notifications") {
                        Task {
                            notificationsAllowed = await Notifications.shared.requestPermission()
                            if !notificationsAllowed, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                await UIApplication.shared.open(url)
                            }
                            Notifications.shared.rescheduleSoon(library: model.library)
                        }
                    }
                }
            }
        } header: {
            Text("Pop quizzes")
        } footer: {
            Text("Each one asks the word you're closest to forgetting. Press and hold the notification to answer it right there. You also get one evening reminder if you haven't practised.")
        }
    }

    private var packsSection: some View {
        Section {
            ForEach(StarterPacks.all) { pack in
                Toggle(isOn: Binding(
                    get: { model.settings.enabledPacks.contains(pack.id) },
                    set: { on in
                        model.mutate { lib in
                            if on { lib.enablePack(pack) } else { lib.disablePack(pack.id) }
                        }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pack.title)
                        Text("\(pack.words.count) words · \(pack.hebrewTitle)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Starter packs")
        } footer: {
            Text("Your own words always come before pack words. Turning a pack off pauses the words you've started and removes the rest.")
        }
    }

    private var displaySection: some View {
        Section {
            Picker("Niqqud fades after", selection: binding(\.niqqudFadeDays)) {
                Text("Never").tag(100_000.0)
                Text("3 days of memory").tag(3.0)
                Text("1 week of memory").tag(7.0)
                Text("3 weeks of memory").tag(21.0)
            }
            Toggle("Listening questions", isOn: binding(\.allowListening))
                .disabled(!model.speech.hasHebrewVoice)
            Toggle("Typing questions", isOn: binding(\.allowTyping))
            Toggle("Speaking questions", isOn: binding(\.allowSpeaking))
            VStack(alignment: .leading) {
                LabeledContent("Speaking speed", value: speechRate < 0.38 ? "Slow" : speechRate > 0.48 ? "Natural" : "Clear")
                Slider(value: $speechRate, in: 0.3...0.55) {
                    Text("Speaking speed")
                } onEditingChanged: { editing in
                    // Save once the finger lifts, then let them hear it.
                    guard !editing else { return }
                    let rate = speechRate
                    model.updateSettings { $0.speechRate = rate }
                    model.speak("שלום, מה שלומך?")
                }
            }
        } header: {
            Text("Questions")
        } footer: {
            if !model.speech.hasHebrewVoice {
                Text("No Hebrew voice on this iPhone. Add one in Settings › Accessibility › Spoken Content › Voices › Hebrew.")
            } else {
                Text("Israelis write without niqqud. It shows while a word is new, then fades so you learn to read the real thing. Typing uses an on-screen Hebrew keyboard.")
            }
        }
    }

    private var widgetSection: some View {
        Section {
            DisclosureGroup("Add the lock-screen widget") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. Lock your iPhone, then touch and hold the lock screen.")
                    Text("2. Tap Customize › Lock Screen.")
                    Text("3. Tap the box under the clock and choose Hebrew Trainer.")
                    Text("4. Choose a place in the widget's settings to see only those words.")
                }
                .font(.subheadline)
                .padding(.vertical, 4)
            }
            DisclosureGroup("Use it with Siri and Shortcuts") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Say “Quiz me with Hebrew Trainer”.")
                    Text("Automate it: in the Shortcuts app, create an automation like “When I arrive at work” › Practise a situation › At work.")
                    Text("“Add Hebrew words” takes any text, so you can share a Claude answer straight in.")
                }
                .font(.subheadline)
                .padding(.vertical, 4)
            }
        } header: {
            Text("Everywhere you look")
        }
    }

    private var syncSection: some View {
        Section {
            if model.sync.isOn {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: syncIcon).foregroundStyle(syncOK ? Theme.sea : .orange)
                    Text(model.sync.statusText)
                }
                Button {
                    Task { await model.sync.syncNow() }
                } label: {
                    Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(model.sync.status == .syncing)
                Button {
                    UIPasteboard.general.string = model.sync.codeForAnotherDevice
                    model.flash("Code copied. Paste it in Settings on your other device.")
                } label: {
                    Label("Copy code for another device", systemImage: "key")
                }
                Button(role: .destructive) {
                    model.sync.disconnect()
                    model.flash("Sync is off on this iPhone. Your progress stays here.")
                } label: {
                    Label("Turn off sync on this iPhone", systemImage: "icloud.slash")
                }
            } else {
                Link(destination: URL(string: "https://github.com/settings/tokens/new?scopes=gist&description=Hebrew%20trainer%20sync")!) {
                    Label("Make a GitHub token", systemImage: "arrow.up.forward.square")
                }
                SecureField("Paste the token, or a code from another device", text: $syncInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    connecting = true
                    syncMessage = nil
                    Task {
                        syncMessage = await model.sync.connect(syncInput)
                        if model.sync.isOn { syncInput = "" }
                        connecting = false
                    }
                } label: {
                    HStack {
                        Text("Turn on sync")
                        if connecting { Spacer(); ProgressView() }
                    }
                }
                .disabled(syncInput.trimmingCharacters(in: .whitespaces).isEmpty || connecting)
                if let syncMessage {
                    Text(syncMessage).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Sync with your phone's browser and computer")
        } footer: {
            if model.sync.isOn {
                Text("Your progress goes to a private file on your GitHub that only you can see. The web app on your phone and computer uses the same file, so practice anywhere counts everywhere.")
            } else {
                Text("On GitHub's page only “gist” is ticked. Set Expiration to No expiration, tap Generate token, copy it and paste it here. If sync is already on in the web app, paste the code from its Copy code for another device instead.")
            }
        }
    }

    private var syncOK: Bool {
        switch model.sync.status {
        case .synced, .syncing: return true
        default: return false
        }
    }

    private var syncIcon: String {
        switch model.sync.status {
        case .synced: return "checkmark.icloud"
        case .syncing: return "arrow.triangle.2.circlepath.icloud"
        case .offline: return "icloud.slash"
        default: return "exclamationmark.icloud"
        }
    }

    private var dataSection: some View {
        Section {
            Button {
                backup = (try? LibraryStore.backupData(model.library)).map { BackupDocument(data: $0) }
                exporting = backup != nil
            } label: {
                Label("Back up words and progress", systemImage: "square.and.arrow.up")
            }
            Button {
                importing = true
            } label: {
                Label("Restore from a backup", systemImage: "square.and.arrow.down")
            }
            Button {
                UIPasteboard.general.string = model.sync.progressText(model.library)
                model.flash("Copied. In the web app, open Settings › Paste progress.")
            } label: {
                Label("Copy progress", systemImage: "doc.on.doc")
            }
            Button {
                if let text = UIPasteboard.general.string, pasteProgress(text) { return }
                pasteText = ""
                pasting = true
            } label: {
                Label("Paste progress", systemImage: "doc.on.clipboard")
            }
            Button(role: .destructive) {
                confirmReset = true
            } label: {
                Label("Reset all progress", systemImage: "arrow.counterclockwise")
            }
        } header: {
            Text("Your data")
        } footer: {
            Text(model.sync.isOn
                 ? "Saved on this iPhone as you go, and synced to your GitHub. \(model.library.words.count) words, \(model.library.logs.count) answers here."
                 : "Saved on this iPhone as you go; nothing is sent anywhere. Copy progress and Paste progress move it to and from the web app without sync. \(model.library.words.count) words, \(model.library.logs.count) answers saved.")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Scheduling", value: "FSRS")
            LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
        } footer: {
            Text("Words come back on a schedule fitted to how memory fades (FSRS), so each review happens just before you'd forget.")
        }
    }

    // MARK: helpers

    private func binding<T>(_ keyPath: WritableKeyPath<LearnerSettings, T>) -> Binding<T> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { value in model.updateSettings { $0[keyPath: keyPath] = value } }
        )
    }

    private static func hour(_ h: Int) -> String {
        var c = DateComponents()
        c.hour = h
        return Calendar.current.date(from: c)!.formatted(date: .omitted, time: .shortened)
    }

    /// Progress copied from the web app or another iPhone: merged, each word keeping its newer copy.
    private func pasteProgress(_ text: String) -> Bool {
        guard let n = model.sync.merge(progress: text, into: model) else { return false }
        model.flash(n == 0 ? "Nothing new: this iPhone already has it all." : "Progress added: \(n) changes.")
        return true
    }

    private func restore(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            if let lib = try? LibraryStore.restore(from: data) {
                model.mutate { $0 = lib }
                model.flash("Restored \(lib.words.count) words")
            } else if pasteProgress(String(decoding: data, as: UTF8.self)) {
                // A backup saved by the web app.
            } else {
                importError = "That file isn't a Hebrew Trainer backup."
            }
        } catch {
            importError = "That file couldn't be opened."
        }
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
