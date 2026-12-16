import Foundation

/// The 4,000 most common words of spoken Israeli Hebrew, ranked by how often they appear in
/// Hebrew subtitles (FrequencyWords / OpenSubtitles 2018, CC BY-SA 4.0), reduced to base forms with
/// the Universal Dependencies Hebrew treebanks, with meanings from Wiktionary (CC BY-SA 4.0) and
/// example sentences from Tatoeba (CC BY 2.0 FR).
///
/// The words ship with the app. The library only saves the ones you've started, sorted or changed;
/// the rest are added back, untouched, every time the library is loaded.
public enum WordList {
    /// Index `rank - 1`.
    public static let words: [Word] = load()

    /// Spelling keys of the list words, worked out once (index `rank - 1`).
    static let keys: [String] = words.map(\.key)

    public static var count: Int { words.count }

    public static func id(rank: Int) -> String { "t\(rank)" }

    /// The word as it ships, for a rank.
    public static func pristine(rank: Int) -> Word? {
        words.indices.contains(rank - 1) ? words[rank - 1] : nil
    }

    static let shippedAt = Date(timeIntervalSince1970: 0)

    /// Rows: [hebrew, plain spelling or "", transliteration, meaning, notes, part of speech, [[sentence, translation, form?]]]
    static func load() -> [Word] {
        guard let url = Bundle.module.url(forResource: "top4000", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[Any]] else { return [] }
        var out: [Word] = []
        out.reserveCapacity(rows.count)
        for (i, row) in rows.enumerated() {
            func str(_ j: Int) -> String { j < row.count ? (row[j] as? String ?? "") : "" }
            let he = str(0), plain = str(1)
            guard !he.isEmpty else { continue }
            let examples: [Example] = (row.count > 6 ? row[6] as? [[Any]] : nil)?.compactMap { x in
                guard x.count >= 2, let s = x[0] as? String, let en = x[1] as? String else { return nil }
                let form = x.count > 2 ? x[2] as? String : nil
                return Example(hebrew: s, english: en, form: form?.isEmpty == false ? form : nil)
            } ?? []
            out.append(Word(
                id: id(rank: i + 1),
                hebrew: he,
                plain: plain.isEmpty ? nil : plain,
                transliteration: str(2),
                meaning: str(3),
                notes: str(4),
                examples: examples,
                source: .list,
                addedAt: shippedAt,
                rank: i + 1,
                pos: str(5),
                root: str(7)
            ))
        }
        return out
    }
}

public extension Library {

    /// Adds the list words the library doesn't have yet. A word of yours (or a situation phrase)
    /// with the same spelling takes the list word's place and rank instead, so nothing is taught twice.
    mutating func mergeWordList(_ list: [Word] = WordList.words) {
        guard !list.isEmpty else { return }
        fillListWordsFromList()
        let ids = Set(words.map(\.id))
        var ranksTaken = Set(words.compactMap(\.rank))
        var unranked: [String: Int] = [:]
        for (i, w) in words.enumerated() where w.rank == nil && w.source != .list {
            if unranked[w.key] == nil { unranked[w.key] = i }
        }
        var added: [Word] = []
        added.reserveCapacity(list.count)
        let keys = list.count == WordList.count ? WordList.keys : list.map(\.key)
        for (n, lw) in list.enumerated() {
            guard let rank = lw.rank, !ids.contains(lw.id), !ranksTaken.contains(rank) else { continue }
            if !unranked.isEmpty, let i = unranked.removeValue(forKey: keys[n]) {
                words[i].rank = rank
                if words[i].pos.isEmpty { words[i].pos = lw.pos }
                if words[i].transliteration.isEmpty { words[i].transliteration = lw.transliteration }
                for ex in lw.examples where !words[i].examples.contains(where: { $0.hebrew == ex.hebrew }) {
                    words[i].examples.append(ex)
                }
                ranksTaken.insert(rank)
                continue
            }
            added.append(lw)
            ranksTaken.insert(rank)
        }
        words.append(contentsOf: added)
    }

    /// The library as it's saved: list words that are exactly as they ship are left out, and list
    /// words you've started keep only what changed (their text and examples come back from the list).
    func compactedForSaving() -> Library {
        var lib = self
        var kept: [Word] = []
        kept.reserveCapacity(words.count)
        for var w in words {
            guard w.source == .list, let rank = w.rank, let p = WordList.pristine(rank: rank) else { kept.append(w); continue }
            // Most list words are untouched: check the cheap fields before comparing everything.
            if w.card.reps == 0, w.card.phase == .new, !w.suspended, w.mastery == p.mastery, w == p { continue }
            if w.examples == p.examples { w.examples = [] }
            if w.notes == p.notes { w.notes = "" }
            if w.pos == p.pos { w.pos = "" }
            if w.transliteration == p.transliteration { w.transliteration = "" }
            if w.plain == p.plain { w.plain = nil }
            if w.root == p.root { w.root = "" }
            kept.append(w)
        }
        lib.words = kept
        return lib
    }

    /// Puts back what `compactedForSaving` left out of saved list words.
    mutating func fillListWordsFromList() {
        for i in words.indices where words[i].source == .list {
            guard let rank = words[i].rank, let p = WordList.pristine(rank: rank) else { continue }
            if words[i].examples.isEmpty { words[i].examples = p.examples }
            if words[i].notes.isEmpty { words[i].notes = p.notes }
            if words[i].pos.isEmpty { words[i].pos = p.pos }
            if words[i].transliteration.isEmpty { words[i].transliteration = p.transliteration }
            if words[i].plain == nil { words[i].plain = p.plain }
            if words[i].root.isEmpty { words[i].root = p.root }
        }
    }
}
