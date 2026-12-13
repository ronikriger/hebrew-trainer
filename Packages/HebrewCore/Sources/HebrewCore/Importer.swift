import Foundation

/// A word parsed from pasted text, not yet in the library.
public struct ImportedWord: Codable, Hashable, Sendable {
    public var hebrew: String
    public var plain: String?
    public var transliteration: String
    public var meaning: String
    public var notes: String
    public var example: Example?
    public var tags: [String]
    public var memoryHook: String

    public init(hebrew: String, plain: String? = nil, transliteration: String = "", meaning: String, notes: String = "", example: Example? = nil, tags: [String] = [], memoryHook: String = "") {
        self.hebrew = hebrew
        self.plain = plain
        self.transliteration = transliteration
        self.meaning = meaning
        self.notes = notes
        self.example = example
        self.tags = tags
        self.memoryHook = memoryHook
    }
}

/// Reads word lists in the shapes people actually paste:
///
/// - Markdown tables from a Hebrew practice chat (`| Word | Transliteration | Meaning | Root | Example |`)
/// - Lines: `שָׁלוֹם – shalom – hello`, `שָׁלוֹם (shalom): hello`, `1. שלום - hello`
/// - Tab-separated rows copied from a spreadsheet
public enum Importer {

    public struct Report: Sendable {
        public var words: [ImportedWord]
        /// Lines with Hebrew that couldn't be read (usually: no meaning).
        public var skipped: [String]
    }

    enum Column: CaseIterable { case hebrew, plain, translit, meaning, example, root, gender, notes, hook }

    static func column(for header: String) -> Column? {
        let h = header.lowercased()
        if h.contains("hook") || h.contains("mnemonic") || h.contains("memory") || h.contains("remember") { return .hook }
        if h.contains("without") || h.contains("plain") || h.contains("unvocal") { return .plain }
        if h.hasPrefix("hebrew") || h.hasPrefix("word") || h.hasPrefix("term") || h.contains("עברית") || h.contains("מילה") { return .hebrew }
        if h.contains("translit") || h.contains("pronunc") || h.contains("reading") || h.contains("sound") { return .translit }
        if h.contains("meaning") || h.contains("english") || h.contains("translation") || h.contains("definition") || h.contains("gloss") { return .meaning }
        if h.contains("example") || h.contains("sentence") { return .example }
        if h.contains("root") || h.contains("binyan") || h.contains("shoresh") { return .root }
        if h.contains("gender") || h.contains("plural") { return .gender }
        if h.contains("note") || h.contains("register") || h.contains("usage") { return .notes }
        return nil
    }

    public static func parse(_ text: String) -> Report {
        var words: [ImportedWord] = []
        var skipped: [String] = []
        var seen: Set<String> = []
        var header: [Column: Int]?

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let cells = splitCells(line)
            guard !cells.isEmpty else { continue }
            // Markdown separator row: |---|:---:|
            if cells.allSatisfy({ $0.isEmpty || $0.allSatisfy { "-:".contains($0) } }) { continue }

            if !cells.contains(where: HebrewText.containsHebrew) {
                var map: [Column: Int] = [:]
                for (i, c) in cells.enumerated() {
                    if let col = column(for: c), map[col] == nil { map[col] = i }
                }
                if map[.hebrew] != nil || map[.meaning] != nil { header = map }
                continue
            }

            var item: ImportedWord?
            if let map = header, let hi = map[.hebrew], hi < cells.count, HebrewText.containsHebrew(cells[hi]) {
                item = fromColumns(cells, map: map)
            } else {
                item = fromLooseCells(cells)
            }
            guard var w = item, HebrewText.containsHebrew(w.hebrew), !w.meaning.isEmpty, w.hebrew.count <= 60 else {
                skipped.append(line)
                continue
            }
            w.meaning = String(w.meaning.prefix(120))
            w.transliteration = String(w.transliteration.prefix(120))
            let key = HebrewText.key(w.plain ?? HebrewText.stripNiqqud(w.hebrew))
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            words.append(w)
        }
        return Report(words: words, skipped: skipped)
    }

    // MARK: cells

    static func cleanMarkdown(_ s: String) -> String {
        s.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    static func splitCells(_ line: String) -> [String] {
        var l = cleanMarkdown(line)
        if l.contains("|") {
            if l.hasPrefix("|") { l.removeFirst() }
            if l.hasSuffix("|") { l.removeLast() }
            return l.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        if l.contains("\t") {
            return l.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        // Drop list markers: "1. ", "- ", "• "
        if let r = l.range(of: #"^(\d+[.)]|[-•*·])\s+"#, options: .regularExpression) { l.removeSubrange(r) }
        let pattern = #"\s+[-–—=]\s+|:\s+|\s*[–—]\s*"#
        return split(l, pattern: pattern).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func split(_ s: String, pattern: String) -> [String] {
        var parts: [String] = []
        var rest = s[...]
        while let r = rest.range(of: pattern, options: .regularExpression) {
            parts.append(String(rest[rest.startIndex..<r.lowerBound]))
            rest = rest[r.upperBound...]
        }
        parts.append(String(rest))
        return parts
    }

    /// Splits "שָׁלוֹם (shalom)" or "אני מחכה (I'm waiting)" into its Hebrew and Latin parts.
    static func splitLatin(_ s: String) -> (hebrew: String, latin: String) {
        guard let i = s.firstIndex(where: { $0.isASCII && $0.isLetter }) else { return (s.trimmingCharacters(in: .whitespaces), "") }
        let head = String(s[..<i])
        guard HebrewText.containsHebrew(head) else { return (s.trimmingCharacters(in: .whitespaces), "") }
        let hebrew = head.trimmingCharacters(in: CharacterSet(charactersIn: " ([-–—/:,\t"))
        var latin = String(s[i...]).trimmingCharacters(in: .whitespaces)
        while let last = latin.last, ")]".contains(last) { latin.removeLast() }
        return (hebrew, latin.trimmingCharacters(in: .whitespaces))
    }

    static func cell(_ cells: [String], _ i: Int?) -> String {
        guard let i, i < cells.count else { return "" }
        let c = cells[i]
        return ["—", "-", "–", "n/a", "N/A"].contains(c) ? "" : c
    }

    static func fromColumns(_ cells: [String], map: [Column: Int]) -> ImportedWord {
        let (he, extra) = splitLatin(cell(cells, map[.hebrew]))
        var translit = cell(cells, map[.translit])
        if translit.isEmpty { translit = extra }
        let notes = [cell(cells, map[.root]), cell(cells, map[.gender]), cell(cells, map[.notes])]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        let ex = cell(cells, map[.example])
        let plain = cell(cells, map[.plain])
        return ImportedWord(
            hebrew: he,
            plain: plain.isEmpty ? nil : plain,
            transliteration: translit,
            meaning: cell(cells, map[.meaning]),
            notes: notes,
            example: example(from: ex),
            memoryHook: String(cell(cells, map[.hook]).prefix(200))
        )
    }

    static func fromLooseCells(_ cells: [String]) -> ImportedWord? {
        guard let hi = cells.firstIndex(where: HebrewText.containsHebrew) else { return nil }
        let after = cells.enumerated().filter { $0.offset > hi && !HebrewText.containsHebrew($0.element) }.map(\.element)
        let before = cells.enumerated().filter { $0.offset < hi && !HebrewText.containsHebrew($0.element) }.map(\.element)
        let latin = after.isEmpty ? before : after
        var (he, extra) = splitLatin(cells[hi])
        var translit = latin.count > 1 ? latin[0] : ""
        var meaning = latin.count > 1 ? latin[1] : (latin.first ?? "")
        if !extra.isEmpty {
            if translit.isEmpty, !meaning.isEmpty { translit = extra.trimmingCharacters(in: CharacterSet(charactersIn: "([")) }
            else if meaning.isEmpty { meaning = extra; extra = "" }
        }
        he = he.trimmingCharacters(in: .whitespaces)
        meaning = meaning.trimmingCharacters(in: CharacterSet(charactersIn: " —–-"))
        let exCell = cells.enumerated().first { $0.offset > hi && HebrewText.containsHebrew($0.element) }?.element
        return ImportedWord(hebrew: he, transliteration: translit, meaning: meaning, example: exCell.flatMap(example(from:)))
    }

    static func example(from cell: String) -> Example? {
        guard HebrewText.containsHebrew(cell) else { return nil }
        let (he, en) = splitLatin(cell)
        return Example(hebrew: he, english: en)
    }
}
