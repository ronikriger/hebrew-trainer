import Foundation
import Observation
import Security
import UIKit
import HebrewCore

/// Keeps this iPhone in step with the web app (on the phone's browser or a computer) through the
/// same private gist on your GitHub that the web app uses. The file is in the web app's format, so
/// both apps read what the other wrote, and each word keeps whichever copy changed last.
///
/// When it syncs: when the app opens, about 20 seconds after you stop answering (at most 90 seconds
/// after the first answer), when the app goes to the background, and when you tap Sync now.
/// Nothing is lost while offline: progress is always saved on the iPhone first.
@MainActor
@Observable
final class GistSync {
    enum Status: Equatable {
        case off, syncing, synced(Date), offline, badToken, noGistScope, unreadable, failed
    }

    private(set) var status: Status = .off
    var isOn: Bool { token != nil }

    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var sync = WebSync()
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var again = false
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var firstChange: Date?
    /// Set while another device's copy is being merged, which isn't a change to send back.
    @ObservationIgnored private var merging = false

    private static let idle: TimeInterval = 20
    private static let maxWait: TimeInterval = 90
    private static let stateURL = SharedStore.directory.appendingPathComponent("sync-state.json")
    /// The gist file as last read or sent, so an unchanged gist needn't be downloaded again.
    private static let remoteURL = SharedStore.directory.appendingPathComponent("sync-remote.json")

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 30
        return URLSession(configuration: c)
    }()

    init() {
        token = Keychain.read()
        if let d = try? Data(contentsOf: Self.stateURL), let s = try? JSONDecoder().decode(SyncState.self, from: d) { sync.state = s }
        if token != nil { status = sync.state.lastSync > 0 ? .synced(Date(timeIntervalSince1970: sync.state.lastSync / 1000)) : .syncing }
    }

    // MARK: when to sync

    /// After a change here: wait until answering pauses, but not too long.
    func noteChange() {
        guard isOn, !merging else { return }
        let now = Date()
        if firstChange == nil { firstChange = now }
        let wait = max(0.3, min(Self.idle, firstChange!.addingTimeInterval(Self.maxWait).timeIntervalSince(now)))
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.debounce = nil
            await self.syncNow()
        }
    }

    /// When the app comes to the front.
    func appOpened() {
        guard isOn, Date().timeIntervalSince1970 * 1000 - sync.state.lastSync > 15_000 else { return }
        Task { await syncNow() }
    }

    /// When the app leaves the screen: iOS gives it a little time to finish sending.
    func appHidden() {
        guard isOn, running != nil || debounce != nil || firstChange != nil || needsSend() else { return }
        let bg = BackgroundTime()
        bg.id = UIApplication.shared.beginBackgroundTask(withName: "Sync progress") {
            MainActor.assumeIsolated { bg.end() }
        }
        Task {
            await syncNow()
            bg.end()
        }
    }

    private func needsSend() -> Bool {
        let lib = SharedStore.store.load()
        var s = sync
        s.stamp(lib)
        return s.remoteLacks(cachedRemote(), library: lib)
    }

    func syncNow() async {
        guard let token, let model else { return }
        if let running {
            again = true
            await running.value
            return
        }
        let task = Task { await self.run(token: token, model: model) }
        running = task
        await task.value
        running = nil
        if again { again = false; noteChange() }
    }

    // MARK: one sync

    private func run(token: String, model: AppModel) async {
        status = .syncing
        debounce?.cancel()
        debounce = nil
        firstChange = nil
        let started = Date()
        do {
            model.flush()
            if sync.state.gist == nil {
                sync.state.gist = try await findGist(token: token)
                sync.state.etag = nil
            }
            var remote: [String: Any]?
            if let gist = sync.state.gist {
                do {
                    switch try await read(gist: gist, token: token) {
                    case .notModified:
                        remote = cachedRemote()
                    case .file(let m, let tag, let raw):
                        remote = m
                        sync.state.etag = tag
                        try? raw.write(to: Self.remoteURL, options: .atomic)
                        if let m {
                            // Note what changed here first, so the newest answers are never replaced.
                            merging = true
                            model.mutate { lib in
                                self.sync.stamp(lib, now: Date())
                                self.sync.merge(m, into: &lib, now: Date())
                            }
                            merging = false
                        }
                    }
                } catch SyncError.gone {
                    sync.state.gist = nil
                    sync.state.etag = nil
                }
            }
            let lib = SharedStore.store.load()
            sync.stamp(lib, now: Date())
            if sync.state.gist == nil || sync.remoteLacks(remote, library: lib) {
                let data = WebFormat.pack(sync.payload(lib, now: Date(), base: remote))
                try await send(data, token: token)
                sync.state.pushed = WebFormat.ms(started)
                try? data.write(to: Self.remoteURL, options: .atomic)
            }
            sync.state.lastSync = WebFormat.ms(Date())
            saveState()
            status = .synced(Date())
        } catch let e as SyncError {
            saveState()
            switch e {
            case .offline: status = .offline
            case .auth: status = .badToken
            case .scope: status = .noGistScope
            case .unreadable: status = .unreadable
            default: status = .failed
            }
        } catch {
            saveState()
            status = .failed
        }
    }

    // MARK: connecting

    /// Turns sync on with a GitHub token or a code copied from another device ("HTSYNC1.…").
    /// Returns a message to show when it didn't work.
    func connect(_ input: String) async -> String? {
        var t = input.trimmingCharacters(in: .whitespacesAndNewlines), gist: String?
        if t.hasPrefix("HTSYNC1.") {
            guard let d = Data(base64Encoded: String(t.dropFirst(8))),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let tok = o["t"] as? String, !tok.isEmpty else { return "That code isn't complete. Copy it again on your other device." }
            t = tok
            if let g = o["g"] as? String, !g.isEmpty { gist = g }
        }
        guard !t.isEmpty else { return "Paste a GitHub token or a sync code." }
        token = t
        sync = WebSync()
        sync.state.gist = gist
        try? FileManager.default.removeItem(at: Self.remoteURL)
        await syncNow()
        switch status {
        case .badToken:
            disconnect()
            return "That token didn't work. Check you copied all of it."
        case .noGistScope:
            disconnect()
            return "That token can't use gists. Make a new one with the “gist” box ticked."
        default:
            Keychain.write(t)
            if status == .offline || status == .failed { return "Connected, but the first sync didn't finish. It will try again." }
            return nil
        }
    }

    func disconnect() {
        token = nil
        Keychain.write(nil)
        debounce?.cancel()
        debounce = nil
        firstChange = nil
        sync = WebSync()
        try? FileManager.default.removeItem(at: Self.stateURL)
        try? FileManager.default.removeItem(at: Self.remoteURL)
        status = .off
    }

    /// A code that turns sync on on another device with the same gist (the web app reads it too).
    var codeForAnotherDevice: String? {
        guard let token else { return nil }
        let o: [String: Any] = ["t": token, "g": sync.state.gist ?? ""]
        guard let d = try? JSONSerialization.data(withJSONObject: o) else { return nil }
        return "HTSYNC1." + d.base64EncodedString()
    }

    var statusText: String {
        switch status {
        case .off: return "Off"
        case .syncing: return "Syncing…"
        case .synced(let d):
            return Date().timeIntervalSince(d) < 60 ? "Synced just now" : "Synced \(d.formatted(.relative(presentation: .named)))"
        case .offline: return "Offline: your progress is saved on this iPhone and syncs when you're back online."
        case .badToken: return "Sync stopped: the GitHub token no longer works. Turn sync off, then on again with a new token."
        case .noGistScope: return "Sync stopped: the token can't use gists. Make a new one with the “gist” box ticked."
        case .unreadable: return "This version can't read the synced file. Update the app; your progress is kept on this iPhone meanwhile."
        case .failed: return "The last sync didn't finish. It will try again."
        }
    }

    // MARK: moving progress without sync

    /// This iPhone's progress in the web app's format, compressed, for Paste progress in the web app.
    func progressText(_ lib: Library) -> String {
        var s = sync
        s.stamp(lib)
        return String(decoding: WebFormat.pack(s.payload(lib, base: nil)), as: UTF8.self)
    }

    /// Progress copied from the web app (or another iPhone). Each word keeps its newer copy.
    /// Returns how many things changed, or nil when the text isn't progress from this app.
    func merge(progress text: String, into model: AppModel) -> Int? {
        guard let m = try? WebFormat.unpack(Data(text.trimmingCharacters(in: .whitespacesAndNewlines).utf8)) else { return nil }
        var n = 0
        model.mutate { lib in
            self.sync.stamp(lib, now: Date())
            n = self.sync.merge(m, into: &lib, now: Date())
        }
        saveState()
        return n
    }

    // MARK: GitHub

    private enum SyncError: Error { case offline, auth, scope, gone, unreadable, http(Int), bad }
    private enum ReadResult { case notModified, file([String: Any]?, String?, Data) }

    private func api(_ path: String, token: String, method: String = "GET", body: Data? = nil, etag: String? = nil) async throws -> (Data, HTTPURLResponse)? {
        var r = URLRequest(url: URL(string: "https://api.github.com" + path)!)
        r.httpMethod = method
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let body {
            r.httpBody = body
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let etag { r.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: r) } catch { throw SyncError.offline }
        guard let h = response as? HTTPURLResponse else { throw SyncError.bad }
        switch h.statusCode {
        case 304: return nil
        case 401: throw SyncError.auth
        case 403: throw SyncError.scope
        case 404: throw path == "/gists" || path.hasPrefix("/gists?") ? SyncError.scope : SyncError.gone
        case 200..<300: return (data, h)
        default: throw SyncError.http(h.statusCode)
        }
    }

    private func findGist(token: String) async throws -> String? {
        for page in 1...10 {
            guard let (d, _) = try await api("/gists?per_page=100&page=\(page)", token: token),
                  let list = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { throw SyncError.bad }
            if let g = list.first(where: { ($0["files"] as? [String: Any])?[WebFormat.fileName] != nil }) { return g["id"] as? String }
            if list.count < 100 { break }
        }
        return nil
    }

    private func read(gist: String, token: String) async throws -> ReadResult {
        // Without a saved copy, an unchanged answer would leave nothing to compare with.
        let tag = FileManager.default.fileExists(atPath: Self.remoteURL.path) ? sync.state.etag : nil
        guard let (d, h) = try await api("/gists/\(gist)", token: token, etag: tag) else { return .notModified }
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw SyncError.bad }
        guard let f = (o["files"] as? [String: Any])?[WebFormat.fileName] as? [String: Any] else {
            return .file(nil, h.value(forHTTPHeaderField: "ETag"), Data())
        }
        var text = (f["content"] as? String) ?? ""
        if (f["truncated"] as? Bool) == true, let raw = f["raw_url"] as? String, let url = URL(string: raw) {
            do { text = String(decoding: try await session.data(from: url).0, as: UTF8.self) } catch { throw SyncError.offline }
        }
        let raw = Data(text.utf8)
        // A file that's there but can't be read (made by a newer version, say) is never overwritten.
        guard let m = try? WebFormat.unpack(raw) else {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .file(nil, h.value(forHTTPHeaderField: "ETag"), raw) }
            throw SyncError.unreadable
        }
        return .file(m, h.value(forHTTPHeaderField: "ETag"), raw)
    }

    private func send(_ data: Data, token: String) async throws {
        let content = String(decoding: data, as: UTF8.self)
        let files: [String: Any] = [WebFormat.fileName: ["content": content]]
        if let gist = sync.state.gist {
            do {
                let body = try JSONSerialization.data(withJSONObject: ["files": files])
                if let (_, h) = try await api("/gists/\(gist)", token: token, method: "PATCH", body: body) {
                    sync.state.etag = h.value(forHTTPHeaderField: "ETag")
                }
                return
            } catch SyncError.gone {
                sync.state.gist = nil // deleted on GitHub: make a new one below
            }
        }
        let body = try JSONSerialization.data(withJSONObject: [
            "description": "Hebrew trainer: your progress, synced by the app", "public": false, "files": files,
        ] as [String: Any])
        guard let (d, h) = try await api("/gists", token: token, method: "POST", body: body),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let id = o["id"] as? String else { throw SyncError.bad }
        sync.state.gist = id
        sync.state.etag = h.value(forHTTPHeaderField: "ETag")
    }

    // MARK: saving this device's notes

    private func cachedRemote() -> [String: Any]? {
        guard let d = try? Data(contentsOf: Self.remoteURL) else { return nil }
        return try? WebFormat.unpack(d)
    }

    private func saveState() {
        guard let d = try? JSONEncoder().encode(sync.state) else { return }
        try? d.write(to: Self.stateURL, options: .atomic)
    }
}

/// The few seconds iOS allows to finish a sync after the app leaves the screen.
@MainActor
private final class BackgroundTime {
    var id: UIBackgroundTaskIdentifier = .invalid
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// The GitHub token, kept in the iPhone's Keychain (never in the app's files or backups).
enum Keychain {
    private static let base: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "HebrewTrainer.sync",
        kSecAttrAccount as String: "github",
    ]

    static func read() -> String? {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func write(_ value: String?) {
        SecItemDelete(base as CFDictionary)
        guard let value else { return }
        var q = base
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}
