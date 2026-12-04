import Foundation

/// Imports a lead.md chart (the band repo's `songs/<slug>/lead.md` format) as a SongDoc.
///
/// A port of `build.py`'s parser, rule for rule, so a chart imports the same in the app
/// as it builds into songs.js (Tests/StoreTests.swift checks that against the real
/// charts when they're there). lead.md is an import format only: once imported, a song
/// lives in the SongStore and is edited in the app.
///
/// The format, briefly:
///
///     # Title
///     154 bpm / F#m                      tempo (and key) line, before the first section
///     ## Verse 1 — bars 5-12             section; the bar range is optional
///     ## Chorus — bars 13-20 _(half-time feel)_   a trailing (note) becomes a section note
///     | F#m //// | A // E // | (2 bars)  a row: bars split on |, / = one beat
///     lyric line                         lines under a row are its lyrics
///     ---                                ends the row; lines after it are section notes
///
/// `empty`, `N.C.`, `-`, `%` and `[no chord]` are a bar with no chord. `(note)` cells
/// are cues, except "(N bars)", which is only a reading aid.
enum LeadSheet {
    struct Imported {
        var doc: SongDoc
        var warnings: [String]
    }

    /// A lead.md on disk. Its slug is the folder name (songs/<slug>/lead.md), or the
    /// file name for any other .md, and a meta.md next to it supplies tempo and key.
    static func read(_ url: URL) throws -> Imported {
        let text = try String(contentsOf: url, encoding: .utf8)
        let folder = url.deletingLastPathComponent()
        let isLead = url.lastPathComponent.lowercased() == "lead.md"
        let slug = isLead ? folder.lastPathComponent : slugify(url.deletingPathExtension().lastPathComponent)
        let metaURL = folder.appendingPathComponent("meta.md")
        let meta = isLead ? try? String(contentsOf: metaURL, encoding: .utf8) : nil
        return parse(text, slug: slug, meta: meta)
    }

    static func parse(_ text: String, slug: String, meta: String? = nil) -> Imported {
        var title = pythonTitle(slug.replacingOccurrences(of: "-", with: " "))
        var tempo: Int?, key: String?
        var sections: [ChartSection] = []
        var inSection = false
        var lastRow: Int?            // index into sections.last!.rows

        for raw in text.components(separatedBy: .newlines) {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.isEmpty { continue }
            if s.hasPrefix("# ") && !s.hasPrefix("## ") {
                title = String(s.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                continue
            }
            if !inSection && !s.hasPrefix("|"), let t = groups(tempoRE, s) {
                tempo = Int(t[1] ?? "").flatMap { $0 == 0 ? nil : $0 }
                key = groups(keyRE, s)?[1].map { $0.replacingOccurrences(of: " ", with: "") }
                continue
            }
            if s.hasPrefix("## ") {
                let m = groups(sectionRE, s)
                let name = m?[1]?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? String(s.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                let note = m?[4]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                sections.append(ChartSection(name: name, from: m?[2].flatMap { Int($0) },
                                             to: m?[3].flatMap { Int($0) }, rows: [],
                                             notes: note.isEmpty ? [] : [note]))
                inSection = true
                lastRow = nil
                continue
            }
            if !inSection { continue }
            let cur = sections.count - 1
            if s.hasPrefix("|") {
                sections[cur].rows.append(parseRow(s))
                lastRow = sections[cur].rows.count - 1
                continue
            }
            if s.allSatisfy({ $0 == "-" }) {   // '---' ends the row
                lastRow = nil
                continue
            }
            if let r = lastRow { sections[cur].rows[r].lyrics.append(s) }
            else { sections[cur].notes.append(s) }
        }

        var metaTempo: Int?, metaKey: String?
        if let mt = meta {
            metaTempo = groups(metaTempoRE, mt)?[1].flatMap { Int($0) }.flatMap { $0 == 0 ? nil : $0 }
            metaKey = groups(metaKeyRE, mt)?[1].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if metaKey?.isEmpty == true { metaKey = nil }
        }
        if key?.isEmpty == true { key = nil }

        let doc = SongDoc(slug: slug, title: title, bpm: tempo ?? metaTempo ?? 120,
                          key: metaKey ?? key ?? "", sections: sections, importedFrom: "lead.md")
        var warnings = validate(sections)
        if let mt = metaTempo, let t = tempo, mt != t {
            warnings.insert("tempo: lead.md says \(t), meta.md says \(mt) (using lead.md)", at: 0)
        }
        return Imported(doc: doc, warnings: warnings)
    }

    /// `build.py`'s chart checks: bar counts against each heading's range, gaps between
    /// sections, and sections with no rows.
    static func validate(_ sections: [ChartSection]) -> [String] {
        var problems: [String] = []
        var expectedNext = 1
        for sec in sections {
            let n = sec.rows.reduce(0) { $0 + $1.bars.count }
            if let a = sec.from, let b = sec.to {
                let want = b - a + 1
                if n != want { problems.append("\(sec.name) (bars \(a)-\(b)): heading says \(want) bars, chart has \(n)") }
                if a != expectedNext { problems.append("\(sec.name): starts at bar \(a), previous section ended at \(expectedNext - 1)") }
                expectedNext = b + 1
            }
            if sec.rows.isEmpty { problems.append("\(sec.name): no chord rows") }
        }
        return problems
    }

    // MARK: rows and bars

    /// `| A // E // | F#m //// | (cue) |` -> bars + a note.
    static func parseRow(_ line: String) -> ChartRow {
        let inner = line.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "|"))
        var bars: [[ChordCell]] = [], notes: [String] = []
        for part in inner.components(separatedBy: "|") {
            let c = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if c.isEmpty { continue }
            if let m = groups(noteCellRE, c) {
                let note = (m[1] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if groups(barCountRE, note) == nil { notes.append(note) }   // "(2 bars)" is a reading aid
            } else {
                bars.append(parseBar(c))
            }
        }
        return ChartRow(bars: bars, lyrics: [], note: notes.joined(separator: "; "))
    }

    /// `A // E //` -> A for 2 beats, E for 2; `F#m ////` -> one 4-beat chord.
    static func parseBar(_ raw: String) -> [ChordCell] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let cell = noChordRE.stringByReplacingMatches(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed),
                                                      withTemplate: "N.C.")
        let empty: [ChordCell] = [ChordCell(c: "", b: 4)]
        if emptyCells.contains(cell.lowercased()) { return empty }
        if Set(words(cell.replacingOccurrences(of: "N.C.", with: ""))).isSubset(of: ["////"]) { return empty }
        var out: [ChordCell] = []
        for tok in words(cell) {
            if tok.allSatisfy({ $0 == "/" }) {
                if !out.isEmpty { out[out.count - 1].b += Double(tok.count) }
            } else {
                out.append(ChordCell(c: tok, b: 0))
            }
        }
        for i in out.indices where out[i].b == 0 { out[i].b = out.count == 1 ? 4 : 1 }
        return out.isEmpty ? empty : out
    }

    // MARK: helpers

    private static let emptyCells: Set<String> = ["empty", "n.c.", "nc", "-", "%"]
    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: o)
    }
    private static let sectionRE = re(#"^##\s+(.+?)\s*(?:[—–-]+\s*bars?\s+(\d+)\s*[-–]\s*(\d+))?\s*(?:[_*]?\(([^()]*)\)[_*]?)?\s*$"#)
    private static let tempoRE = re(#"(\d{2,3})\s*bpm"#, .caseInsensitive)
    private static let keyRE = re(#"bpm\s*/\s*([A-G][#b]?\s*(?:maj|min|m)?)"#, .caseInsensitive)
    private static let noteCellRE = re(#"^[_*]?\((.*)\)[_*]?$"#)
    private static let barCountRE = re(#"^\d+\s*bars?$"#, .caseInsensitive)
    private static let noChordRE = re(#"[\[(]?\bno chord\b[\])]?"#, .caseInsensitive)
    private static let metaTempoRE = re(#"\*\*Tempo\*\*:\s*(\d+)"#)
    private static let metaKeyRE = re(#"\*\*Key\*\*:\s*([^\n]+)"#)

    /// The first match's groups (0 = whole match), or nil for no match.
    private static func groups(_ re: NSRegularExpression, _ s: String) -> [String?]? {
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
    }

    private static func words(_ s: String) -> [String] {
        s.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    /// Python's str.title(), which build.py uses for a chart with no `# Title` line.
    static func pythonTitle(_ s: String) -> String {
        var out = "", prevCased = false
        for ch in s {
            out += prevCased ? ch.lowercased() : ch.uppercased()
            prevCased = ch.isLetter
        }
        return out
    }

    /// "My Song (Live)" -> "my-song-live".
    static func slugify(_ s: String) -> String {
        let parts = s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return parts.isEmpty ? "song" : parts.joined(separator: "-")
    }
}
