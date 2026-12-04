import Foundation

/// Creating and editing a song in the app: a draft SongDoc, the selected bar, undo,
/// and the save rules. EditorView draws it; Tests/EditorTests.swift drives it headless.
///
/// A song always keeps at least one section, each section at least one row, and each
/// row at least one bar, so the stage never has to cope with an empty chart: the
/// delete operations refuse the last one (the views grey those buttons out).
final class SongEditor: ObservableObject {
    struct Sel: Equatable {
        var sec: Int, row: Int, bar: Int
        var cell = 0
    }
    enum Confirm { case discard, delete }

    @Published private(set) var doc: SongDoc
    @Published var sel: Sel? { didSet { if sel != oldValue { slash = false } } }
    /// Slash mode on the chord pad: the next root sets the bass (C/E).
    @Published var slash = false
    /// A second tap is waiting to confirm Cancel (unsaved changes) or Delete.
    @Published private(set) var confirming: Confirm?
    @Published private(set) var error: String?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    /// Not in the library yet: a new song, or the demo / an unsaved songs.js song.
    let isNew: Bool
    private let original: SongDoc
    private let store: SongStore
    private var undoStack: [SongDoc] = [], redoStack: [SongDoc] = []
    private var lastKey: String?, lastAt = Date.distantPast

    static let sectionNames = ["Intro", "Verse", "Pre-Chorus", "Chorus", "Bridge", "Solo", "Interlude", "Outro"]
    static let qualities = ["", "m", "7", "maj7", "m7", "sus4", "sus2", "dim", "aug", "6", "m6", "9", "add9", "m7b5", "7sus4", "5"]
    static let meters = [Meter(beats: 4, unit: 4), Meter(beats: 3, unit: 4), Meter(beats: 2, unit: 4),
                         Meter(beats: 5, unit: 4), Meter(beats: 6, unit: 8), Meter(beats: 7, unit: 8),
                         Meter(beats: 12, unit: 8)]

    /// `song` nil = a new song from scratch.
    convenience init(song: Song?, store: SongStore) {
        store.load()
        if let s = song, let id = s.id, let saved = store.docs[id], !saved.deleted {
            self.init(doc: saved, original: saved, isNew: false, store: store)
        } else if let s = song {
            let d = SongDoc(s, importedFrom: "songs.js")   // the demo, or songs.js shown unsaved
            self.init(doc: d, original: d, isNew: true, store: store)
        } else {
            self.init(doc: Self.blank(), original: Self.blank(), isNew: true, store: store)
        }
    }

    private init(doc: SongDoc, original: SongDoc, isNew: Bool, store: SongStore) {
        self.store = store
        self.doc = doc
        self.original = original
        self.isNew = isNew
    }

    /// Duplicate: a new, unsaved song with this one's chart, titled "… (copy)". Nil while
    /// there are unsaved changes (they'd go into the copy and vanish from the original),
    /// with `error` saying so.
    func duplicate() -> SongEditor? {
        if dirty && !isNew {
            error = "Save or cancel your changes first, then duplicate."
            return nil
        }
        var copy = SongDoc(slug: "", title: Self.copyTitle(doc.title), bpm: doc.bpm, key: doc.key,
                           meter: doc.meter, sections: doc.sections)
        copy.modifiedBy = ""
        let ed = SongEditor(doc: copy, original: doc, isNew: true, store: store)
        ed.sel = sel
        return ed
    }

    /// "Night Drive" -> "Night Drive (copy)"; "Night Drive (copy)" -> "Night Drive (copy 2)".
    static func copyTitle(_ t: String) -> String {
        let base = t.trimmingCharacters(in: .whitespaces)
        if base.isEmpty { return "Untitled (copy)" }
        if base.hasSuffix(" (copy)") { return String(base.dropLast(7)) + " (copy 2)" }
        if let r = base.range(of: #" \(copy (\d+)\)$"#, options: .regularExpression),
           let n = Int(base[r].filter(\.isNumber)) {
            return String(base[..<r.lowerBound]) + " (copy \(n + 1))"
        }
        return base + " (copy)"
    }

    static func blank() -> SongDoc {
        SongDoc(slug: "", title: "", bpm: 120, sections: [ChartSection(name: "Verse 1", rows: [emptyRow(4, beats: 4)])])
    }

    static func emptyRow(_ bars: Int, beats: Int) -> ChartRow {
        ChartRow(bars: Array(repeating: [ChordCell(c: "", b: Double(beats))], count: bars))
    }

    /// Changed since the editor opened (a new song: since the blank one).
    var dirty: Bool { !doc.sameChart(as: original) }

    // MARK: the edit primitive (every change goes through here, for undo)

    /// `coalesce`: typing into one field is one undo step, not one per keystroke.
    private func edit(_ coalesce: String? = nil, _ change: (inout SongDoc) -> Void) {
        var next = doc
        change(&next)
        guard next != doc else { return }
        let now = Date()
        if coalesce == nil || coalesce != lastKey || now.timeIntervalSince(lastAt) > 2 {
            undoStack.append(doc)
            if undoStack.count > 200 { undoStack.removeFirst() }
        }
        lastKey = coalesce
        lastAt = now
        redoStack = []
        doc = next
        confirming = nil
        error = nil
        refreshUndo()
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(doc)
        doc = prev
        lastKey = nil
        clampSel()
        refreshUndo()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(doc)
        doc = next
        lastKey = nil
        clampSel()
        refreshUndo()
    }

    private func refreshUndo() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    // MARK: song fields

    func setTitle(_ v: String) { edit("title") { $0.title = v } }
    func setKey(_ v: String) { edit("key") { $0.key = v } }
    func setBpm(_ v: Int) { edit("bpm") { $0.bpm = max(20, min(400, v)) } }

    /// The Tap button by the tempo: from the third tap on, sets the tempo.
    private var taps = TapTempo()
    var tapCount: Int { taps.taps.count }
    func tapTempo(at now: Double = HostClock.now()) {
        if let bpm = taps.tap(at: now) { setBpm(Int(bpm.rounded())) } else { objectWillChange.send() }
    }

    /// Changing the time signature rescales every bar that was a full bar of the old one,
    /// so a fresh 4/4 chart becomes a 3/4 chart, not a 4/4 chart with a 3/4 label.
    func setMeter(_ m: Meter) {
        edit {
            let old = Double($0.meter.beats), new = Double(m.beats)
            $0.meter = m
            guard old != new else { return }
            for s in $0.sections.indices {
                for r in $0.sections[s].rows.indices {
                    for b in $0.sections[s].rows[r].bars.indices {
                        let bar = $0.sections[s].rows[r].bars[b]
                        guard bar.reduce(0, { $0 + $1.b }) == old else { continue }
                        $0.sections[s].rows[r].bars[b] = bar.map { ChordCell(c: $0.c, b: $0.b * new / old) }
                    }
                }
            }
        }
    }

    // MARK: sections

    func setSectionName(_ s: Int, _ v: String) {
        guard doc.sections.indices.contains(s) else { return }
        edit("name\(s)") { $0.sections[s].name = v }
    }

    /// A new section at the end: one row of four empty bars, numbered if it repeats
    /// ("Verse 2").
    func addSection(_ base: String) {
        let name = nextName(base)
        edit { $0.sections.append(ChartSection(name: name, rows: [Self.emptyRow(4, beats: $0.meter.beats)])) }
        sel = Sel(sec: doc.sections.count - 1, row: 0, bar: 0)
    }

    /// The same chords with blank lyrics, at the end, numbered: Verse 1 -> Verse 2.
    func repeatSection(_ s: Int) {
        guard doc.sections.indices.contains(s) else { return }
        let src = doc.sections[s]
        let copy = ChartSection(name: nextName(Self.baseName(src.name)),
                                rows: src.rows.map { ChartRow(bars: $0.bars) })
        edit { $0.sections.append(copy) }
    }

    func moveSection(_ s: Int, by d: Int) {
        let t = s + d
        guard doc.sections.indices.contains(s), doc.sections.indices.contains(t) else { return }
        edit { $0.sections.swapAt(s, t) }
        if sel?.sec == s { sel?.sec = t } else if sel?.sec == t { sel?.sec = s }
    }

    var canDeleteSection: Bool { doc.sections.count > 1 }

    func deleteSection(_ s: Int) {
        guard canDeleteSection, doc.sections.indices.contains(s) else { return }
        edit { $0.sections.remove(at: s) }
        sel = nil
    }

    /// "Verse 2" -> "Verse"; "Chorus" -> "Chorus".
    static func baseName(_ name: String) -> String {
        let parts = name.split(separator: " ")
        if parts.count > 1, Int(parts.last!) != nil { return parts.dropLast().joined(separator: " ") }
        return name
    }

    /// The first name of this kind is plain ("Intro") unless it's a Verse or Chorus,
    /// which are always numbered; later ones count on from the highest number used.
    func nextName(_ base: String) -> String {
        let same = doc.sections.map(\.name).filter { Self.baseName($0) == base }
        let numbered = base == "Verse" || base == "Chorus"
        if same.isEmpty { return numbered ? "\(base) 1" : base }
        let top = same.map { Int($0.split(separator: " ").last.map(String.init) ?? "") ?? 1 }.max() ?? 1
        return "\(base) \(top + 1)"
    }

    // MARK: rows

    /// A new row below this one with the same chords (rows usually repeat) and no lyrics.
    func addRow(after s: Int, _ r: Int) {
        guard let row = rowAt(s, r) else { return }
        edit { $0.sections[s].rows.insert(ChartRow(bars: row.bars), at: r + 1) }
        sel = Sel(sec: s, row: r + 1, bar: 0)
    }

    func canDeleteRow(_ s: Int) -> Bool { doc.sections.indices.contains(s) && doc.sections[s].rows.count > 1 }

    func deleteRow(_ s: Int, _ r: Int) {
        guard canDeleteRow(s), rowAt(s, r) != nil else { return }
        edit { $0.sections[s].rows.remove(at: r) }
        if sel?.sec == s { sel = nil }
    }

    func setRowNote(_ s: Int, _ r: Int, _ v: String) {
        guard rowAt(s, r) != nil else { return }
        edit("note\(s).\(r)") { $0.sections[s].rows[r].note = v }
    }

    // MARK: lines (a row's lyrics, a section's notes)
    // The views show one field per line plus an empty one at the end; typing into the
    // empty one adds a line. Blank lines are dropped on save.

    func lyric(_ s: Int, _ r: Int, _ k: Int) -> String {
        guard let row = rowAt(s, r), row.lyrics.indices.contains(k) else { return "" }
        return row.lyrics[k]
    }

    func setLyric(_ s: Int, _ r: Int, _ k: Int, _ v: String) {
        guard let row = rowAt(s, r), k <= row.lyrics.count else { return }
        edit("lyric\(s).\(r).\(k)") {
            if k == row.lyrics.count { if !v.isEmpty { $0.sections[s].rows[r].lyrics.append(v) } }
            else { $0.sections[s].rows[r].lyrics[k] = v }
        }
    }

    func sectionNote(_ s: Int, _ k: Int) -> String {
        guard doc.sections.indices.contains(s), doc.sections[s].notes.indices.contains(k) else { return "" }
        return doc.sections[s].notes[k]
    }

    func setSectionNote(_ s: Int, _ k: Int, _ v: String) {
        guard doc.sections.indices.contains(s), k <= doc.sections[s].notes.count else { return }
        edit("snote\(s).\(k)") {
            if k == $0.sections[s].notes.count { if !v.isEmpty { $0.sections[s].notes.append(v) } }
            else { $0.sections[s].notes[k] = v }
        }
    }

    // MARK: bars

    func select(_ s: Int, _ r: Int, _ b: Int) { sel = Sel(sec: s, row: r, bar: b) }

    var selectedBar: [ChordCell]? {
        guard let p = sel, let row = rowAt(p.sec, p.row), row.bars.indices.contains(p.bar) else { return nil }
        return row.bars[p.bar]
    }

    /// The chord symbol in the selected cell ("" = no chord).
    var current: String {
        guard let bar = selectedBar, let p = sel, bar.indices.contains(p.cell) else { return "" }
        return bar[p.cell].c
    }

    /// Every chord in the song, in order of first appearance: the quick picks on the pad.
    var chordsInSong: [String] {
        var seen = Set<String>(), out: [String] = []
        for sec in doc.sections { for row in sec.rows { for bar in row.bars { for c in bar where !c.c.isEmpty {
            if seen.insert(c.c).inserted { out.append(c.c) }
        } } } }
        return out
    }

    /// Set the selected cell's chord. `advance`: then move to the next cell or bar, so
    /// picking Dm, Dm, Bb, G from the song's chords fills four bars in four taps.
    func setChord(_ c: String, advance: Bool = false) {
        guard let p = sel, selectedBar?.indices.contains(p.cell) == true else { return }
        edit(advance ? nil : "chord\(p.sec).\(p.row).\(p.bar).\(p.cell)") { $0.sections[p.sec].rows[p.row].bars[p.bar][p.cell].c = c }
        if advance { step(1) }
    }

    func noChord() { setChord("", advance: true) }

    /// Next/previous cell, then bar, across rows and sections.
    func step(_ d: Int) {
        guard let p = sel, let bar = selectedBar else { return }
        if d > 0 && p.cell + 1 < bar.count { sel?.cell += 1; return }
        if d < 0 && p.cell > 0 { sel?.cell -= 1; return }
        var all: [Sel] = []
        for (s, sec) in doc.sections.enumerated() { for (r, row) in sec.rows.enumerated() { for b in row.bars.indices {
            all.append(Sel(sec: s, row: r, bar: b))
        } } }
        guard let i = all.firstIndex(where: { $0.sec == p.sec && $0.row == p.row && $0.bar == p.bar }) else { return }
        let j = i + d
        guard all.indices.contains(j) else { return }
        var n = all[j]
        if d < 0, let row = rowAt(n.sec, n.row) { n.cell = row.bars[n.bar].count - 1 }
        sel = n
    }

    // The chord builder. A symbol is root + quality + optional /bass: "F#m7/C#".

    struct Parts: Equatable {
        var root = "", quality = "", bass = ""
        var symbol: String { root.isEmpty ? "" : root + quality + (bass.isEmpty ? "" : "/" + bass) }
    }

    static func split(_ symbol: String) -> Parts {
        var s = Substring(symbol), p = Parts()
        func note(_ s: inout Substring) -> String {
            guard let f = s.first, "ABCDEFG".contains(f) else { return "" }
            var n = String(f); s = s.dropFirst()
            if let a = s.first, a == "#" || a == "b" { n.append(a); s = s.dropFirst() }
            return n
        }
        p.root = note(&s)
        if let slashAt = s.lastIndex(of: "/") {
            var tail = s[s.index(after: slashAt)...]
            let b = note(&tail)
            if !b.isEmpty && tail.isEmpty { p.bass = b; s = s[..<slashAt] }
        }
        p.quality = String(s)
        return p
    }

    func tapRoot(_ letter: String) {
        var p = Self.split(current)
        if slash && !p.root.isEmpty { p.bass = letter; slash = false }
        else { p.root = letter }
        setChord(p.symbol)
    }

    /// ♯ / ♭: on the bass if there is one, else the root. Again to take it off.
    func accidental(_ a: Character) {
        var p = Self.split(current)
        func flip(_ n: String) -> String {
            guard let l = n.first else { return n }
            let has = n.dropFirst().first
            return has == a ? String(l) : String(l) + String(a)
        }
        if !p.bass.isEmpty { p.bass = flip(p.bass) } else if !p.root.isEmpty { p.root = flip(p.root) } else { return }
        setChord(p.symbol)
    }

    func setQuality(_ q: String) {
        var p = Self.split(current)
        guard !p.root.isEmpty else { return }
        p.quality = q
        setChord(p.symbol)
    }

    /// Slash: arm it for the next root, or take the bass off if there is one.
    func toggleSlash() {
        var p = Self.split(current)
        guard !p.root.isEmpty else { return }
        if !p.bass.isEmpty { p.bass = ""; slash = false; setChord(p.symbol) } else { slash.toggle() }
    }

    /// One chord -> two halves (the second starts as the same chord); several -> one.
    func splitOrJoin() {
        guard let p = sel, let bar = selectedBar else { return }
        let total = bar.reduce(0) { $0 + $1.b }
        let next: [ChordCell] = bar.count == 1
            ? [ChordCell(c: bar[0].c, b: total / 2), ChordCell(c: bar[0].c, b: total / 2)]
            : [ChordCell(c: bar[0].c, b: total)]
        edit { $0.sections[p.sec].rows[p.row].bars[p.bar] = next }
        sel?.cell = next.count > 1 ? 1 : 0
    }

    /// Beats in the selected cell, in half-beat steps, never under half a beat.
    func nudgeBeats(_ d: Double) {
        guard let p = sel, let bar = selectedBar, bar.indices.contains(p.cell) else { return }
        let b = max(0.5, bar[p.cell].b + d)
        edit { $0.sections[p.sec].rows[p.row].bars[p.bar][p.cell].b = b }
    }

    /// A copy of the selected bar right after it (the same chord again is the usual next bar).
    func insertBar() {
        guard let p = sel, let bar = selectedBar else { return }
        edit { $0.sections[p.sec].rows[p.row].bars.insert(bar, at: p.bar + 1) }
        sel = Sel(sec: p.sec, row: p.row, bar: p.bar + 1)
    }

    /// The "+" at the end of a row: a bar like the row's last one, selected.
    func appendBar(_ s: Int, _ r: Int) {
        guard let row = rowAt(s, r) else { return }
        let last = row.bars.last ?? [ChordCell(c: "", b: Double(doc.meter.beats))]
        edit { $0.sections[s].rows[r].bars.append(last) }
        sel = Sel(sec: s, row: r, bar: row.bars.count)
    }

    var canDeleteBar: Bool {
        guard let p = sel, let row = rowAt(p.sec, p.row) else { return false }
        return row.bars.count > 1
    }

    func deleteBar() {
        guard canDeleteBar, let p = sel else { return }
        edit { $0.sections[p.sec].rows[p.row].bars.remove(at: p.bar) }
        sel = Sel(sec: p.sec, row: p.row, bar: max(0, p.bar - 1))
    }

    /// Bar numbers as the stage will print them after save: counted from 1, no gaps.
    func barRange(_ s: Int) -> (from: Int, to: Int)? {
        var running = 1
        for (i, sec) in doc.sections.enumerated() {
            let n = sec.rows.reduce(0) { $0 + $1.bars.count }
            if i == s { return n > 0 ? (running, running + n - 1) : nil }
            running += n
        }
        return nil
    }

    // MARK: closing

    /// Cancel: closes at once if nothing changed; with changes, the first call arms a
    /// confirmation and returns false, the second returns true.
    func requestCancel() -> Bool {
        if !dirty || confirming == .discard { return true }
        confirming = .discard
        return false
    }

    /// Delete: the first call arms the confirmation, the second deletes. Returns true
    /// once deleted.
    func requestDelete() -> Bool {
        guard !isNew else { return false }
        guard confirming == .delete else { confirming = .delete; return false }
        do {
            try store.delete(doc.id)
            return true
        } catch {
            self.error = "Couldn't delete: \(error.localizedDescription)"
            return false
        }
    }

    /// Tidy up and write the song. Returns its slug and the flat row to open the stage
    /// at (the selected bar's row), or nil if the save failed (see `error`).
    func save() -> (slug: String, row: Int)? {
        var d = doc
        d.title = d.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if d.title.isEmpty { d.title = "Untitled" }
        d.key = d.key.trimmingCharacters(in: .whitespacesAndNewlines)
        var running = 1
        for s in d.sections.indices {
            d.sections[s].name = d.sections[s].name.trimmingCharacters(in: .whitespacesAndNewlines)
            if d.sections[s].name.isEmpty { d.sections[s].name = "Section \(s + 1)" }
            d.sections[s].notes = Self.tidy(d.sections[s].notes)
            for r in d.sections[s].rows.indices {
                d.sections[s].rows[r].lyrics = Self.tidy(d.sections[s].rows[r].lyrics)
                d.sections[s].rows[r].note = d.sections[s].rows[r].note.trimmingCharacters(in: .whitespacesAndNewlines)
                for b in d.sections[s].rows[r].bars.indices {
                    for c in d.sections[s].rows[r].bars[b].indices {
                        d.sections[s].rows[r].bars[b][c].c = d.sections[s].rows[r].bars[b][c].c
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
            }
            // Bar numbers are counted, never typed, so an edited chart can't disagree
            // with its own headings.
            let n = d.sections[s].rows.reduce(0) { $0 + $1.bars.count }
            d.sections[s].from = n > 0 ? running : nil
            d.sections[s].to = n > 0 ? running + n - 1 : nil
            running += n
        }
        if d.slug.isEmpty || isNew && store.docs.values.contains(where: { $0.slug == d.slug && $0.id != d.id }) {
            d.slug = uniqueSlug(LeadSheet.slugify(d.title))
        }
        do {
            let savedDoc = try store.save(d)
            var flat = 0
            if let p = sel {
                flat = savedDoc.sections.prefix(p.sec).reduce(0) { $0 + $1.rows.count } + p.row
            }
            return (savedDoc.slug, flat)
        } catch {
            self.error = "Couldn't save: \(error.localizedDescription)"
            return nil
        }
    }

    private func uniqueSlug(_ base: String) -> String {
        let taken = Set(store.docs.values.filter { $0.id != doc.id }.map(\.slug))
        if !taken.contains(base) { return base }
        var n = 2
        while taken.contains("\(base)-\(n)") { n += 1 }
        return "\(base)-\(n)"
    }

    private static func tidy(_ lines: [String]) -> [String] {
        lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    // MARK: helpers

    private func rowAt(_ s: Int, _ r: Int) -> ChartRow? {
        guard doc.sections.indices.contains(s), doc.sections[s].rows.indices.contains(r) else { return nil }
        return doc.sections[s].rows[r]
    }

    /// After undo/redo the selected bar may be gone.
    private func clampSel() {
        guard let p = sel else { return }
        if selectedBar == nil { sel = nil; return }
        if let bar = selectedBar, p.cell >= bar.count { sel?.cell = bar.count - 1 }
    }
}
