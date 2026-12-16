import Foundation

// MARK: - Sync with the web app
//
// The iPhone app and the web app share one file: `hebrew-trainer-progress.json` in a private gist on your
// GitHub. The file is in the web app's format, so either app can read what the other wrote:
//
//   { app: "hebrew-trainer", v: 2, S: settings, sAt, DAYS: answers per day, W: { wordID: body }, DEL,
//     META: the web app's daily missions, mAt }
//
// `sAt` is when the settings last changed (older files only have `mAt`, which then stands for both).
//
// Each word body carries `at`, the time it last changed (ms). Merging keeps the newer body of each word,
// so practice on any device is never undone by an older copy. The web app records `at` whenever a word
// changes; this app works it out at sync time by comparing each word with what it last synced
// (a fingerprint), dating the change by the word's latest answer when that explains it.
//
// The file may also arrive compressed: { app, v: 3, z: base64 of raw DEFLATE of the JSON above }.

/// What this device remembers between syncs. Saved beside the library, never inside it.
public struct SyncState: Codable, Sendable, Equatable {
    public var gist: String?
    /// The gist's ETag when it was last read, so an unchanged gist isn't downloaded again.
    public var etag: String?
    /// When this device last sent its copy, and last finished a sync (ms since 1970).
    public var pushed: Double = 0
    public var lastSync: Double = 0
    /// Per word: fingerprint of its body when last synced, and when it last changed (ms).
    public var prints: [String: UInt64] = [:]
    public var changed: [String: Double] = [:]
    /// Settings: fingerprint and when they last changed (ms).
    public var metaPrint: UInt64 = 0
    public var metaAt: Double = 0
    /// Your own words deleted on some device (ms), so no other device brings them back.
    public var deleted: [String: Double] = [:]
    /// Your own words when last synced, to notice ones deleted here.
    public var ownIDs: [String] = []

    public init() {}
}

/// Reading numbers from parsed JSON on both Apple platforms and Linux.
enum JSONValue {
    static func num(_ v: Any?) -> Double? {
        switch v {
        case let b as Bool: return b ? 1 : 0
        case let n as NSNumber: return n.doubleValue
        case let d as Double: return d
        case let i as Int: return Double(i)
        default: return nil
        }
    }
    static func int(_ v: Any?) -> Int? {
        guard let d = num(v), d.isFinite, abs(d) < 9e15 else { return nil }
        return Int(d.rounded())
    }
    static func bool(_ v: Any?) -> Bool { (num(v) ?? 0) != 0 }
    static func str(_ v: Any?, max: Int = 300) -> String? { (v as? String).map { String($0.prefix(max)) } }
    static func strings(_ v: Any?, limit: Int, max: Int = 300) -> [String] {
        ((v as? [Any]) ?? []).compactMap { $0 as? String }.prefix(limit).map { String($0.prefix(max)) }
    }
}

public enum WebFormat {
    public static let fileName = "hebrew-trainer-progress.json"

    /// A time as the web app writes it: milliseconds since 1970 (0 for none).
    public static func ms(_ d: Date?) -> Double {
        guard let d, d > Date(timeIntervalSince1970: 0) else { return 0 }
        return (d.timeIntervalSince1970 * 1000).rounded()
    }
    static func date(_ ms: Double?) -> Date? {
        guard let ms, ms > 0 else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }
    static func r4(_ v: Double) -> Double { (v * 10_000).rounded() / 10_000 }

    // MARK: words

    /// A word as the web app saves it. Fields at their default are left out, as the web app does.
    public static func body(of w: Word, at: Double) -> [String: Any] {
        var b: [String: Any] = ["v": 2, "at": at]
        let c = w.card
        if c.phase != .new || c.reps > 0 {
            var o: [String: Any] = ["ph": c.phase.rawValue, "S": r4(c.stability), "D": r4(c.difficulty), "due": ms(c.due), "reps": c.reps]
            if c.step != 0 { o["st"] = c.step }
            if let l = c.lastReview, ms(l) > 0 { o["last"] = ms(l) }
            if c.lapses != 0 { o["lapses"] = c.lapses }
            b["c"] = o
        }
        // Each way's memory and the record of answers (the web app's k, L and LB).
        if !w.ways.started.isEmpty { b["k"] = WayPacking.pack(w.ways) }
        if !w.record.isEmpty { b["L"] = w.record.map { [$0.t, $0.code, $0.g, $0.x] as [Any] } }
        if let lb = w.recordBase {
            var o: [String: Any] = ["t": lb.t, "k": WayPacking.pack(lb.ways)]
            if lb.reset { o["r"] = 1 }
            b["LB"] = o
        }
        if w.suspended { b["hidden"] = true }
        if w.realLifeUses != 0 { b["uses"] = w.realLifeUses }
        if !w.personalSentences.isEmpty { b["mine"] = Array(w.personalSentences.prefix(10)) }
        if !w.memoryHook.isEmpty { b["hook"] = w.memoryHook }
        let m = mastery(w.mastery)
        if !m.isEmpty { b["m"] = m }
        if w.isOwn {
            b["own"] = true
            b["he"] = w.hebrew
            b["plain"] = w.plain ?? ""
            b["tr"] = w.transliteration
            b["en"] = w.meaning
            b["ex"] = w.examples.first?.hebrew ?? ""
            b["exEn"] = w.examples.first?.english ?? ""
            b["notes"] = w.notes
            b["tags"] = Array(w.tags.prefix(8))
            b["added"] = ms(w.addedAt)
        }
        return b
    }

    static func mastery(_ m: Mastery) -> [String: Any] {
        var o: [String: Any] = [:]
        let e: [[Any]] = m.checks.compactMap { c in
            guard c.kind != .sentence, let l = Mastery.letters[c.kind] else { return nil }
            return [c.day, String(l)]
        }
        if !e.isEmpty { o["e"] = Array(e.suffix(Mastery.maxChecks)) }
        if let u = m.usedOn { o["u"] = u }
        if let k = m.knewAt { o["knew"] = ms(k) }
        if let a = m.masteredAt { o["at"] = ms(a) }
        if let l = m.slippedOn { o["lost"] = l }
        if m.sortedUnknown { o["s"] = 1 }
        if let sd = m.sentenceAskedOn { o["sd"] = sd }
        if let q = m.spotCheck { o["q"] = q ? 1 : 0 }
        if !m.confusedWith.isEmpty { o["cf"] = Array(m.confusedWith.prefix(4)) }
        if let x = m.blocked { o["x"] = ["d": x.day, "s": x.sides] }
        return o
    }

    static func mastery(from o: [String: Any]?) -> Mastery {
        var m = Mastery()
        guard let o else { return m }
        m.checks = ((o["e"] as? [Any]) ?? []).compactMap { item -> MasteryCheck? in
            guard let a = item as? [Any], a.count >= 2, let day = JSONValue.int(a[0]),
                  let s = a[1] as? String, let ch = s.first, s.count == 1,
                  let kind = Mastery.kindsByLetter[ch], Mastery.checkKinds.contains(kind) else { return nil }
            return MasteryCheck(day: day, kind: kind)
        }.suffix(Mastery.maxChecks).map { $0 }
        if let u = JSONValue.int(o["u"]), u != 0 { m.usedOn = u }
        m.knewAt = date(JSONValue.num(o["knew"]))
        m.masteredAt = date(JSONValue.num(o["at"]))
        if let l = JSONValue.int(o["lost"]), l != 0 { m.slippedOn = l }
        m.sortedUnknown = JSONValue.bool(o["s"])
        if let sd = JSONValue.int(o["sd"]) { m.sentenceAskedOn = sd }
        if let q = JSONValue.int(o["q"]), q == 0 || q == 1 { m.spotCheck = q == 1 }
        m.confusedWith = JSONValue.strings(o["cf"], limit: 4, max: 80)
        if let x = o["x"] as? [String: Any], let d = JSONValue.int(x["d"]), let s = x["s"] as? String {
            let sides = String(s.filter { "mcr".contains($0) })
            if !sides.isEmpty { m.blocked = BlockedSides(day: d, sides: sides) }
        }
        return m
    }

    /// Puts a body's progress (and, for your own words, its text) onto a word.
    public static func apply(_ b: [String: Any], to w: inout Word) {
        var c = CardState()
        if let o = b["c"] as? [String: Any] {
            c.phase = CardPhase(rawValue: (o["ph"] as? String) ?? "new") ?? .new
            c.step = JSONValue.int(o["st"]) ?? 0
            c.stability = JSONValue.num(o["S"]) ?? 0
            c.difficulty = JSONValue.num(o["D"]) ?? 0
            c.due = date(JSONValue.num(o["due"])) ?? .distantPast
            c.lastReview = date(JSONValue.num(o["last"]))
            c.reps = JSONValue.int(o["reps"]) ?? 0
            c.lapses = JSONValue.int(o["lapses"]) ?? 0
        }
        w.card = c
        w.suspended = JSONValue.bool(b["hidden"])
        w.realLifeUses = JSONValue.int(b["uses"]) ?? 0
        w.personalSentences = JSONValue.strings(b["mine"], limit: 10)
        w.memoryHook = JSONValue.str(b["hook"], max: 200) ?? ""
        w.mastery = mastery(from: b["m"] as? [String: Any])
        // A body from an app version before the ways were separate: derived from its card, as the web app does.
        w.ways = b["k"] is [String: Any] ? WayPacking.unpack(ways: b["k"]) : Ways.from(card: c, shown: w.mastery.shownSides, knew: w.mastery.knew || w.mastery.masteredAt != nil)
        mergeRecord(b, into: &w)
        if JSONValue.bool(b["own"]), !w.isOwn {
            // A list word the other device made yours (you added it there).
            w.source = .imported
            w.pack = nil
            if let a = date(JSONValue.num(b["added"])) { w.addedAt = a }
        }
        if w.isOwn, JSONValue.bool(b["own"]) {
            if let he = JSONValue.str(b["he"]), HebrewText.containsHebrew(he) { w.hebrew = he }
            let plain = JSONValue.str(b["plain"]) ?? ""
            w.plain = plain.isEmpty ? nil : plain
            w.transliteration = JSONValue.str(b["tr"]) ?? w.transliteration
            if let en = JSONValue.str(b["en"]), !en.isEmpty { w.meaning = en }
            w.notes = JSONValue.str(b["notes"]) ?? w.notes
            w.tags = JSONValue.strings(b["tags"], limit: 8, max: 40)
            let ex = JSONValue.str(b["ex"]) ?? "", exEn = JSONValue.str(b["exEn"]) ?? ""
            if !ex.isEmpty {
                if w.examples.first?.hebrew != ex { w.examples.removeAll { $0.hebrew == ex }; w.examples.insert(Example(hebrew: ex, english: exEn), at: 0) }
                else { w.examples[0].english = exEn }
            }
        }
    }

    /// Joins another copy's record of answers with this one's: every answer once. Returns whether it changed.
    @discardableResult
    static func mergeRecord(_ b: [String: Any], into w: inout Word) -> Bool {
        let theirs: [RecordEntry] = ((b["L"] as? [Any]) ?? []).suffix(500).compactMap { any in
            guard let e = any as? [Any], e.count >= 3, let t = JSONValue.num(e[0]), t.isFinite, let code = e[1] as? String, code.count == 1,
                  let g = JSONValue.int(e[2]) else { return nil }
            return RecordEntry(t: Int(t.rounded()), code: code, g: g, x: e.count > 3 ? JSONValue.int(e[3]) ?? 0 : 0)
        }
        var base: RecordBase?
        if let o = b["LB"] as? [String: Any], let t = JSONValue.num(o["t"]), t.isFinite, o["k"] is [String: Any] {
            base = RecordBase(t: Int(t.rounded()), ways: WayPacking.unpack(ways: o["k"]), reset: JSONValue.bool(o["r"]))
        }
        let L = AnswerRecord.merge(w.record, theirs), B = AnswerRecord.merge(w.recordBase, base)
        guard L != w.record || B != w.recordBase else { return false }
        var rec = L, rb = B
        AnswerRecord.cap(&rec, base: &rb, scheduler: Scheduler())
        w.record = rec
        w.recordBase = rb
        return true
    }

    /// One of your own words, made from another device's body.
    static func ownWord(id: String, from b: [String: Any]) -> Word? {
        guard JSONValue.bool(b["own"]), let he = JSONValue.str(b["he"]), HebrewText.containsHebrew(he),
              let en = JSONValue.str(b["en"]), !en.isEmpty else { return nil }
        var w = Word(id: id, hebrew: he, meaning: en, source: .imported, addedAt: date(JSONValue.num(b["added"])) ?? Date())
        apply(b, to: &w)
        return w
    }

    /// A situation-phrase word ("line.7"), made from its pack.
    static func packWord(id: String, now: Date) -> Word? {
        let parts = id.split(separator: ".")
        guard parts.count == 2, let n = Int(parts[1]), let p = StarterPacks.pack(String(parts[0])), p.words.indices.contains(n - 1) else { return nil }
        let item = p.words[n - 1]
        return Word(
            id: id, hebrew: item.hebrew, plain: item.plain, transliteration: item.transliteration,
            meaning: item.meaning, notes: item.notes, examples: item.example.map { [$0] } ?? [],
            tags: Array(Set(item.tags + p.tags)).sorted(), pack: p.id, source: .starter, addedAt: now
        )
    }

    /// Whether a word holds anything worth syncing: progress, your own text, a hook or a sentence.
    static func hasContent(_ w: Word) -> Bool {
        w.isOwn || w.card.phase != .new || w.card.reps > 0 || w.mastery != Mastery() || w.suspended
            || w.realLifeUses != 0 || !w.personalSentences.isEmpty || !w.memoryHook.isEmpty
    }

    // MARK: settings

    /// The settings both apps share. Rest day: web 0 = Sunday, here 1 = Sunday.
    public static func settings(_ s: LearnerSettings) -> [String: Any] {
        var o: [String: Any] = [
            "newPerDay": s.newWordsPerDay, "secs": s.sessionSeconds, "ret": s.desiredRetention,
            "fade": s.niqqudFadeDays, "goal": s.goalKnownWords, "typing": s.allowTyping,
            "listen": s.allowListening, "speak": s.allowSpeaking, "packs": s.enabledPacks,
        ]
        if let r = s.restWeekday { o["rest"] = r - 1 } else { o["rest"] = NSNull() }
        return o
    }

    static func apply(settings o: [String: Any], to lib: inout Library, now: Date) {
        var s = lib.settings
        if let v = JSONValue.int(o["newPerDay"]) { s.newWordsPerDay = max(0, min(40, v)) }
        if let v = JSONValue.int(o["secs"]) { s.sessionSeconds = max(20, min(120, v)) }
        if let v = JSONValue.num(o["ret"]), [0.85, 0.9, 0.95].contains(where: { abs($0 - v) < 0.001 }) { s.desiredRetention = v }
        if let v = JSONValue.num(o["fade"]), v > 0 { s.niqqudFadeDays = v }
        if let v = JSONValue.int(o["goal"]), v > 0 { s.goalKnownWords = v }
        if o["typing"] != nil { s.allowTyping = JSONValue.bool(o["typing"]) }
        if o["listen"] != nil { s.allowListening = JSONValue.bool(o["listen"]) }
        if o["speak"] != nil { s.allowSpeaking = JSONValue.bool(o["speak"]) }
        if o.keys.contains("rest") {
            if let r = JSONValue.int(o["rest"]), (0...6).contains(r) { s.restWeekday = r + 1 } else if o["rest"] is NSNull { s.restWeekday = nil }
        }
        let before = Set(lib.settings.enabledPacks)
        lib.settings = s
        if let arr = o["packs"] as? [Any] {
            let want = arr.compactMap { $0 as? String }.filter { StarterPacks.pack($0) != nil }
            for id in want where !before.contains(id) { if let p = StarterPacks.pack(id) { lib.enablePack(p, at: now) } }
            for id in before where !want.contains(id) { lib.disablePack(id) }
            lib.settings.enabledPacks = want
        }
    }

    // MARK: fingerprints

    static func json(_ o: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data()
    }

    /// FNV-1a over the body's JSON with sorted keys: the same on every launch (unlike Hasher).
    static func fingerprint(_ o: Any) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in json(o) { h = (h ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return h == 0 ? 1 : h
    }

    // MARK: compressed files

    /// Reads the shared file, compressed or not. Nil when it isn't this app's progress in a version
    /// this app understands (a file from a newer version is never taken for an empty one).
    public static func unpack(_ data: Data) throws -> [String: Any]? {
        func readable(_ o: [String: Any]?) -> [String: Any]? {
            guard let o, (o["app"] as? String) == "hebrew-trainer", o["W"] is [String: Any], (JSONValue.int(o["v"]) ?? 2) <= 3 else { return nil }
            return o
        }
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], (o["app"] as? String) == "hebrew-trainer" else { return nil }
        guard JSONValue.int(o["v"]) == 3 else { return readable(o) }
        guard let z = o["z"] as? String, let raw = Data(base64Encoded: z) else { return nil }
        let inflated = try inflate(raw)
        return readable(try? JSONSerialization.jsonObject(with: inflated) as? [String: Any])
    }

    /// The shared file to send: compressed where this platform can, as the web app does.
    public static func pack(_ payload: [String: Any], now: Date = Date()) -> Data {
        let plain = json(payload)
        #if canImport(Darwin)
        if let z = try? (plain as NSData).compressed(using: .zlib) as Data {
            let wrapper: [String: Any] = ["app": "hebrew-trainer", "v": 3, "saved": ISO8601DateFormatter().string(from: now), "z": z.base64EncodedString()]
            return json(wrapper)
        }
        #endif
        return plain
    }

    public struct CantInflate: Error {}

    static func inflate(_ raw: Data) throws -> Data {
        #if canImport(Darwin)
        // Apple's "zlib" algorithm is raw DEFLATE (RFC 1951), the same as the browser's "deflate-raw".
        return try (raw as NSData).decompressed(using: .zlib) as Data
        #else
        throw CantInflate()
        #endif
    }
}

// MARK: - The merge

public struct WebSync {
    public var state: SyncState

    public init(state: SyncState = SyncState()) { self.state = state }

    /// The id the web app uses for a word here (a list word that is also a situation phrase goes by the phrase's id).
    static func webID(_ id: String, in lib: Library) -> String {
        if let p = PackAliases.webID[id], lib.index(of: p) == nil { return p }
        return id
    }
    /// The word here for a web id.
    static func localIndex(_ id: String, in lib: Library) -> Int? {
        if let i = lib.index(of: id) { return i }
        if let t = PackAliases.listID[id] { return lib.index(of: t) }
        return nil
    }
    static func mapIDs(_ m: inout Mastery, _ f: (String) -> String) { m.confusedWith = m.confusedWith.map(f) }

    static func days(of lib: Library) -> [String: Any] {
        var n: [String: Int] = [:], ok: [String: Int] = [:]
        for log in lib.logs {
            let k = DayKey.of(log.date)
            n[k, default: 0] += 1
            if log.correct { ok[k, default: 0] += 1 }
        }
        for (k, v) in lib.syncedDays ?? [:] where v > n[k] ?? 0 { n[k] = v }
        var out: [String: Any] = [:]
        for k in n.keys.sorted().suffix(400) { out[k] = ["n": n[k] ?? 0, "ok": ok[k] ?? 0] }
        return out
    }

    /// Notes what changed here since the last sync: words, deletions of your own words, settings.
    public mutating func stamp(_ lib: Library, now: Date = Date()) {
        let nowMs = WebFormat.ms(now)
        for w in lib.words where state.prints[w.id] != nil || WebFormat.hasContent(w) {
            let fp = WebFormat.fingerprint(WebFormat.body(of: w, at: 0))
            if state.prints[w.id] == fp { continue }
            // Dated by its latest answer when that explains the change, otherwise now.
            let activity = max(WebFormat.ms(w.card.lastReview), WebFormat.ms(w.mastery.knewAt), WebFormat.ms(w.mastery.masteredAt))
            let prev = state.changed[w.id] ?? 0
            if activity > prev {
                state.changed[w.id] = min(activity, nowMs)
            } else if state.lastSync == 0 {
                // Before this device's first sync, a change with no answer behind it (a hidden word,
                // a hook) doesn't outrank practice already synced from your other devices.
                state.changed[w.id] = max(prev, 1)
            } else {
                state.changed[w.id] = max(nowMs, prev + 1)
            }
            state.prints[w.id] = fp
        }
        let own = Set(lib.words.lazy.filter(\.isOwn).map(\.id))
        for id in state.ownIDs where !own.contains(id) {
            state.deleted[id] = nowMs
            state.changed[id] = nil
            state.prints[id] = nil
        }
        state.ownIDs = own.sorted()
        let sp = WebFormat.fingerprint(WebFormat.settings(lib.settings))
        if sp != state.metaPrint {
            // The first time, the other devices' settings win; after that, a change here is dated now.
            if state.metaPrint != 0 { state.metaAt = nowMs }
            state.metaPrint = sp
        }
    }

    /// This device's copy, in the web app's format. Pass the copy just merged as `base`, so words and
    /// notes only other devices know about (the web app's daily missions, say) stay in the shared file.
    public func payload(_ lib: Library, now: Date = Date(), base: [String: Any]? = nil) -> [String: Any] {
        var W: [String: Any] = [:]
        var DEL = state.deleted
        for (id, t) in (base?["DEL"] as? [String: Any]) ?? [:] {
            if let t = JSONValue.num(t), t > DEL[id] ?? 0 { DEL[id] = t }
        }
        for (id, b) in (base?["W"] as? [String: Any]) ?? [:] {
            let at = JSONValue.num((b as? [String: Any])?["at"]) ?? 0
            if let d = DEL[id], d >= at { continue }
            W[id] = b
        }
        for w in lib.words {
            guard let at = state.changed[w.id] else { continue }
            let id = Self.webID(w.id, in: lib)
            if let theirs = JSONValue.num((W[id] as? [String: Any])?["at"]), theirs > at { continue }
            var out = w
            Self.mapIDs(&out.mastery) { Self.webID($0, in: lib) }
            W[id] = WebFormat.body(of: out, at: at)
        }
        var DAYS = (base?["DAYS"] as? [String: Any]) ?? [:]
        for (k, v) in Self.days(of: lib) {
            let mine = JSONValue.int((v as? [String: Any])?["n"]) ?? 0
            if mine > JSONValue.int((DAYS[k] as? [String: Any])?["n"]) ?? 0 { DAYS[k] = v }
        }
        var out: [String: Any] = [
            "app": "hebrew-trainer", "v": 2, "saved": ISO8601DateFormatter().string(from: now),
            "S": WebFormat.settings(lib.settings), "sAt": state.metaAt,
            "mAt": JSONValue.num(base?["mAt"]) ?? 0,
            "DAYS": DAYS, "W": W, "DEL": DEL,
        ]
        if let meta = base?["META"] { out["META"] = meta }
        return out
    }

    /// When a copy's settings last changed.
    static func settingsTime(_ m: [String: Any]) -> Double {
        JSONValue.num(m["sAt"]) ?? JSONValue.num(m["mAt"]) ?? 0
    }

    /// Merges another device's copy into the library: the newer body of each word wins.
    /// Returns how many things changed here.
    @discardableResult
    public mutating func merge(_ m: [String: Any], into lib: inout Library, now: Date = Date()) -> Int {
        guard (m["app"] as? String) == "hebrew-trainer", let W = m["W"] as? [String: Any] else { return 0 }
        var n = 0
        let rAt = Self.settingsTime(m)
        if rAt > state.metaAt, let S = m["S"] as? [String: Any] {
            WebFormat.apply(settings: S, to: &lib, now: now)
            state.metaAt = rAt
            state.metaPrint = WebFormat.fingerprint(WebFormat.settings(lib.settings))
            n += 1
        }
        // Memory weights the web app fitted to your answers.
        if let fit = (m["META"] as? [String: Any])?["fit"] as? [String: Any], let p = FSRSParameters(webFit: fit["P"]), p != lib.memoryFit {
            lib.memoryFit = p
            n += 1
        }
        if let D = m["DAYS"] as? [String: Any] {
            var days = lib.syncedDays ?? [:]
            for (k, v) in D {
                guard k.count == 10, let o = v as? [String: Any], let c = JSONValue.int(o["n"]), c > days[k] ?? 0 else { continue }
                days[k] = c
            }
            if days != (lib.syncedDays ?? [:]) { lib.syncedDays = days; n += 1 }
        }
        if let DEL = m["DEL"] as? [String: Any] {
            for (id, t) in DEL {
                guard let t = JSONValue.num(t) else { continue }
                state.deleted[id] = max(state.deleted[id] ?? 0, t)
                guard let i = lib.index(of: id), (state.changed[id] ?? 0) <= t else { continue }
                if lib.words[i].rank != nil {
                    // Words on the 4,000 list are hidden here rather than removed.
                    if !lib.words[i].suspended {
                        lib.words[i].suspended = true
                        state.changed[id] = t
                        state.prints[id] = WebFormat.fingerprint(WebFormat.body(of: lib.words[i], at: 0))
                        n += 1
                    }
                } else if lib.words[i].isOwn {
                    lib.words.remove(at: i)
                    state.changed[id] = nil
                    state.prints[id] = nil
                    n += 1
                }
            }
        }
        for (id, any) in W {
            guard let b = any as? [String: Any] else { continue }
            let at = JSONValue.num(b["at"]) ?? 0
            if let d = state.deleted[id], d >= at { continue }
            let i: Int
            if let found = Self.localIndex(id, in: lib) {
                // This device's copy is newer: it stays, but answers given only on the other device join its record.
                if (state.changed[lib.words[found].id] ?? 0) >= at {
                    if WebFormat.mergeRecord(b, into: &lib.words[found]) { n += 1 }
                    continue
                }
                WebFormat.apply(b, to: &lib.words[found])
                let cf = lib.words[found].mastery.confusedWith.map { Self.localIndex($0, in: lib).map { lib.words[$0].id } ?? $0 }
                lib.words[found].mastery.confusedWith = cf
                i = found
            } else if let w = WebFormat.ownWord(id: id, from: b) ?? WebFormat.packWord(id: id, now: now) {
                // A phrase whose spelling is already here (as your own word) stays as it is.
                if w.source == .starter, lib.words.contains(where: { $0.key == w.key }) { continue }
                var w = w
                if w.source == .starter { WebFormat.apply(b, to: &w) }
                lib.words.append(w)
                i = lib.words.count - 1
            } else {
                continue // a list word this device replaced with your own word of the same spelling
            }
            let lid = lib.words[i].id
            state.changed[lid] = at
            state.prints[lid] = WebFormat.fingerprint(WebFormat.body(of: lib.words[i], at: 0))
            n += 1
        }
        state.ownIDs = lib.words.filter(\.isOwn).map(\.id).sorted()
        return n
    }

    /// Whether another copy is missing anything this device has, so this device should send its copy.
    public func remoteLacks(_ m: [String: Any]?, library lib: Library) -> Bool {
        guard let m, let W = m["W"] as? [String: Any] else { return true }
        if state.metaAt > Self.settingsTime(m) { return true }
        for (id, at) in state.changed where lib.index(of: id) != nil {
            let r = (W[Self.webID(id, in: lib)] as? [String: Any]).flatMap { JSONValue.num($0["at"]) } ?? -1
            if r < at { return true }
        }
        let rd = (m["DAYS"] as? [String: Any]) ?? [:]
        for (k, v) in Self.days(of: lib) {
            let mine = JSONValue.int((v as? [String: Any])?["n"]) ?? 0
            let theirs = JSONValue.int((rd[k] as? [String: Any])?["n"]) ?? 0
            if mine > theirs { return true }
        }
        let rdel = (m["DEL"] as? [String: Any]) ?? [:]
        for (id, t) in state.deleted where (JSONValue.num(rdel[id]) ?? 0) < t { return true }
        return false
    }
}

public extension Library {
    /// Answers per day including other devices (the larger of the two counts for each day).
    func answersByDay(calendar: Calendar = .current) -> [Int: Int] {
        var counts: [Int: Int] = [:]
        for n in MasteryDay.numbers(of: logs.lazy.map(\.date), calendar: calendar) { counts[n, default: 0] += 1 }
        for (k, v) in syncedDays ?? [:] {
            guard let d = DayKey.date(k, calendar: calendar) else { continue }
            let n = MasteryDay.number(of: d, calendar: calendar)
            if v > counts[n] ?? 0 { counts[n] = v }
        }
        return counts
    }
}

public extension DayKey {
    /// Noon on the day "2026-12-11", in the given calendar.
    static func date(_ key: String, calendar: Calendar = .current) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }
}
