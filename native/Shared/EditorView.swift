import SwiftUI

/// The song editor, full screen in place of the stage. Everything is a tap (iPad,
/// iPhone) or a click and typing (Mac). The model is SongEditor; this only draws it.
///
/// Built from iOS 15 SwiftUI only (no Grid, NavigationStack or Layout), and no @State
/// (build-cli.sh can't compile the macro): state lives in SongEditor.
///
///   [Cancel]                          [↶] [↷] [Delete] [Save]
///   Title / Key / Tempo / Time
///   ┌ Verse 1 ─────────── bars 5–12 ┐   tap a bar: the chord pad opens below
///   │ [Dm] [Dm] [Bb] [G] [+]         │
///   │ lyric line                     │
///   └────────────────────────────────┘
///   [chord pad: this song's chords, C D E F G A B ♯ ♭ /, qualities, typed chord]
struct EditorView: View {
    @ObservedObject var model: Rehearsal
    @ObservedObject var ed: SongEditor

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Rectangle().fill(Theme.line).frame(height: 1)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    SongFields(ed: ed)
                    ForEach(Array(ed.doc.sections.indices), id: \.self) { s in
                        SectionCard(ed: ed, s: s)
                    }
                    addSection
                }
                .padding(16)
                .frame(maxWidth: 920)
                .frame(maxWidth: .infinity)
            }
            if ed.sel != nil {
                ChordPad(ed: ed)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .foregroundColor(Theme.ink)
    }

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Pill(ed.confirming == .discard ? "Discard changes?" : "Cancel",
                     tint: ed.confirming == .discard ? Theme.accent : nil) {
                    if ed.requestCancel() { model.closeEditor() }
                }
                Spacer(minLength: 4)
                IconPill("arrow.uturn.backward", enabled: ed.canUndo) { ed.undo() }
                IconPill("arrow.uturn.forward", enabled: ed.canRedo) { ed.redo() }
                if !ed.isNew {
                    Pill("Duplicate") { model.duplicateInEditor() }
                    Pill(ed.confirming == .delete ? "Delete song?" : "Delete", tint: Theme.accent) {
                        if ed.requestDelete() { model.closeEditor(deleted: true) }
                    }
                }
                Pill("Save", on: true) {
                    if let r = ed.save() { model.closeEditor(saved: r.slug, row: r.row) }
                }
            }
            if let e = ed.error {
                Text(e).font(.system(size: 14)).foregroundColor(Theme.accent)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.panel.ignoresSafeArea(edges: .top))
    }

    private var addSection: some View {
        Menu {
            ForEach(SongEditor.sectionNames, id: \.self) { name in
                Button(ed.nextName(name)) { ed.addSection(name) }
            }
        } label: {
            PillLabel(text: "+ Section", on: false, tint: nil, minWidth: 120)
        }
        .menuStyle(BorderlessButtonMenuStyle())
        .fixedSize()
    }
}

// MARK: - song fields

private struct SongFields: View {
    @ObservedObject var ed: SongEditor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ed.isNew ? "NEW SONG" : "EDIT SONG").font(.system(size: 13, weight: .bold)).foregroundColor(Theme.accent)
            Field("Song title", text: Binding(get: { ed.doc.title }, set: { ed.setTitle($0) }), size: 26, weight: .bold)
            HStack(alignment: .top, spacing: 12) {
                Labeled("Key") {
                    Field("F#m", text: Binding(get: { ed.doc.key }, set: { ed.setKey($0) }), plain: true).frame(width: 84)
                }
                Labeled("Tempo") {
                    HStack(spacing: 4) {
                        Pill("−") { ed.setBpm(ed.doc.bpm - 1) }
                        Field("bpm", text: Binding(get: { "\(ed.doc.bpm)" },
                                                   set: { if let v = Int($0.filter(\.isNumber)) { ed.setBpm(v) } }),
                              plain: true)
                            .frame(width: 58)
                        Pill("+") { ed.setBpm(ed.doc.bpm + 1) }
                        Pill(ed.tapCount > 0 && ed.tapCount < 3 ? "Tap \(ed.tapCount)…" : "Tap") { ed.tapTempo() }
                    }
                }
                Labeled("Time") {
                    Menu {
                        ForEach(SongEditor.meters, id: \.beats) { m in
                            Button("\(m.beats)/\(m.unit)") { ed.setMeter(m) }
                        }
                    } label: {
                        PillLabel(text: "\(ed.doc.meter.beats)/\(ed.doc.meter.unit)", on: false, tint: nil, minWidth: 64)
                    }
                    .menuStyle(BorderlessButtonMenuStyle())
                    .fixedSize()
                }
            }
        }
    }
}

// MARK: - a section

private struct SectionCard: View {
    @ObservedObject var ed: SongEditor
    let s: Int

    var body: some View {
        if ed.doc.sections.indices.contains(s) {
            let sec = ed.doc.sections[s]
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Field("Section name", text: Binding(get: { ed.doc.sections.indices.contains(s) ? ed.doc.sections[s].name : "" },
                                                        set: { ed.setSectionName(s, $0) }),
                          size: 20, weight: .bold, color: Theme.accent)
                    if let r = ed.barRange(s) {
                        Text(r.from == r.to ? "bar \(r.from)" : "bars \(r.from)–\(r.to)")
                            .font(.system(size: 13)).foregroundColor(Theme.dim).fixedSize()
                    }
                    Menu {
                        Button("Repeat: same chords, new lyrics") { ed.repeatSection(s) }
                        Button("Move up") { ed.moveSection(s, by: -1) }.disabled(s == 0)
                        Button("Move down") { ed.moveSection(s, by: 1) }.disabled(s == ed.doc.sections.count - 1)
                        Divider()
                        Button("Delete section", role: .destructive) { ed.deleteSection(s) }.disabled(!ed.canDeleteSection)
                    } label: {
                        PillLabel(text: "•••", on: false, tint: nil, minWidth: 44)
                    }
                    .menuStyle(BorderlessButtonMenuStyle())
                    .fixedSize()
                }
                ForEach(Array(sec.rows.indices), id: \.self) { r in
                    RowEditor(ed: ed, s: s, r: r)
                }
                HStack(spacing: 8) {
                    Pill("+ Row") { ed.addRow(after: s, sec.rows.count - 1) }
                    Text("copies the last row's chords").font(.system(size: 13)).foregroundColor(Theme.dim)
                }
                Lines(count: sec.notes.count, placeholder: "Section note (optional)", more: "+ note", dim: true,
                      get: { ed.sectionNote(s, $0) }, set: { ed.setSectionNote(s, $0, $1) })
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
        }
    }
}

// MARK: - a row: bars, lyrics, cue

private struct RowEditor: View {
    @ObservedObject var ed: SongEditor
    let s: Int, r: Int

    var body: some View {
        if ed.doc.sections.indices.contains(s), ed.doc.sections[s].rows.indices.contains(r) {
            let row = ed.doc.sections[s].rows[r]
            VStack(alignment: .leading, spacing: 6) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(Array(row.bars.indices), id: \.self) { b in
                        BarChip(ed: ed, s: s, r: r, b: b, cells: row.bars[b])
                    }
                    Button { ed.appendBar(s, r) } label: {
                        Text("+").font(.system(size: 20, weight: .bold)).foregroundColor(Theme.dim)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4])))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                Lines(count: row.lyrics.count, placeholder: "Lyrics (optional)", more: "+ line", dim: false,
                      get: { ed.lyric(s, r, $0) }, set: { ed.setLyric(s, r, $0, $1) })
                HStack(spacing: 8) {
                    Field("Cue, e.g. drums out (optional)",
                          text: Binding(get: { ed.doc.sections.indices.contains(s) && ed.doc.sections[s].rows.indices.contains(r)
                                                ? ed.doc.sections[s].rows[r].note : "" },
                                        set: { ed.setRowNote(s, r, $0) }),
                          size: 14, color: Theme.dim)
                    Menu {
                        Button("Add a row below (same chords)") { ed.addRow(after: s, r) }
                        Button("Delete this row", role: .destructive) { ed.deleteRow(s, r) }.disabled(!ed.canDeleteRow(s))
                    } label: {
                        PillLabel(text: "•••", on: false, tint: nil, minWidth: 44)
                    }
                    .menuStyle(BorderlessButtonMenuStyle())
                    .fixedSize()
                }
            }
            .padding(.bottom, 6)
        }
    }
}

private struct BarChip: View {
    @ObservedObject var ed: SongEditor
    let s: Int, r: Int, b: Int
    let cells: [ChordCell]

    private var selected: Bool { ed.sel.map { $0.sec == s && $0.row == r && $0.bar == b } ?? false }
    private var unknown: Bool { cells.contains { !$0.c.isEmpty && ChordTheory.parse($0.c) == nil } }

    var body: some View {
        Button { ed.select(s, r, b) } label: {
            HStack(spacing: 6) {
                ForEach(Array(cells.indices), id: \.self) { i in
                    // Text's own underline (macOS 10.15+), before anything turns it into a View.
                    Text(cells[i].c.isEmpty ? "–" : cells[i].c)
                        .underline(selected && cells.count > 1 && ed.sel?.cell == i)
                        .foregroundColor(selected ? Theme.hotInk : cells[i].c.isEmpty ? Theme.dim : Theme.ink)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .font(.system(size: 18, weight: .bold))
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.hot : Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(unknown ? Theme.accent : Theme.line, lineWidth: unknown ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - the chord pad

private struct ChordPad: View {
    @ObservedObject var ed: SongEditor

    var body: some View {
        let parts = SongEditor.split(ed.current)
        let bar = ed.selectedBar ?? []
        VStack(alignment: .leading, spacing: 8) {
            // The bar: its chords (tap one when split), beats, and what to do with it.
            // The bar: its chords when split (tap one to work on it), Split/Join, the
            // rarer bar actions in a menu, and moving along. Fits a phone held upright.
            HStack(spacing: 6) {
                Text(barLabel).font(.system(size: 13, weight: .bold)).foregroundColor(Theme.dim).fixedSize()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if bar.count > 1 {
                            ForEach(Array(bar.indices), id: \.self) { i in
                                Pill("\(bar[i].c.isEmpty ? "–" : bar[i].c) · \(beats(bar[i].b))", on: ed.sel?.cell == i) { ed.sel?.cell = i }
                            }
                        }
                        Pill(bar.count > 1 ? "Join" : "Split") { ed.splitOrJoin() }
                        Menu {
                            Button("Add a copy after this bar") { ed.insertBar() }
                            Button("Half a beat longer") { ed.nudgeBeats(0.5) }
                            Button("Half a beat shorter") { ed.nudgeBeats(-0.5) }
                            Divider()
                            Button("Delete bar", role: .destructive) { ed.deleteBar() }.disabled(!ed.canDeleteBar)
                        } label: {
                            PillLabel(text: "\(beats(cellBeats(bar))) beats", on: false, tint: nil, minWidth: 40)
                        }
                        .menuStyle(BorderlessButtonMenuStyle())
                        .fixedSize()
                    }
                }
                Pill("◀") { ed.step(-1) }
                Pill("▶") { ed.step(1) }
                Pill("Done", on: true) { ed.sel = nil }
            }
            // This song's chords: one tap sets the bar and moves on to the next.
            if !ed.chordsInSong.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(ed.chordsInSong, id: \.self) { c in
                            Pill(c, on: c == ed.current) { ed.setChord(c, advance: true) }
                        }
                    }
                }
            }
            // Build a chord: root, ♯/♭, slash bass, no chord.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(["C", "D", "E", "F", "G", "A", "B"], id: \.self) { l in
                        Pill(l, on: ed.slash ? parts.bass.hasPrefix(l) : parts.root.hasPrefix(l), minWidth: 36) { ed.tapRoot(l) }
                    }
                    Pill("♯", minWidth: 36) { ed.accidental("#") }
                    Pill("♭", minWidth: 36) { ed.accidental("b") }
                    Pill(parts.bass.isEmpty ? "/" : "/" + parts.bass, on: ed.slash, minWidth: 36) { ed.toggleSlash() }
                    Pill("N.C.") { ed.noChord() }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(SongEditor.qualities, id: \.self) { q in
                        Pill(q.isEmpty ? "maj" : q, on: !parts.root.isEmpty && parts.quality == q, enabled: !parts.root.isEmpty) {
                            ed.setQuality(q)
                        }
                    }
                }
            }
            // Or type any chord ("F#m7(9,11)").
            HStack(spacing: 8) {
                Field("Type a chord", text: Binding(get: { ed.current }, set: { ed.setChord($0) }), plain: true)
                    .frame(maxWidth: 220)
                if ed.slash {
                    Text("Tap the bass note").font(.system(size: 13)).foregroundColor(Theme.hot)
                } else if !ed.current.isEmpty && ChordTheory.parse(ed.current) == nil {
                    Text("Not a chord the app can play; it shows as typed")
                        .font(.system(size: 13)).foregroundColor(Theme.accent).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .background(Theme.panel.ignoresSafeArea(edges: .bottom))
        .overlay(Rectangle().fill(Theme.line).frame(height: 1), alignment: .top)
    }

    private var barLabel: String {
        guard let p = ed.sel, let range = ed.barRange(p.sec) else { return "" }
        let before = ed.doc.sections[p.sec].rows.prefix(p.row).reduce(0) { $0 + $1.bars.count }
        return "BAR \(range.from + before + p.bar)"
    }

    private func cellBeats(_ bar: [ChordCell]) -> Double {
        let i = ed.sel?.cell ?? 0
        return bar.indices.contains(i) ? bar[i].b : 0
    }

    private func beats(_ b: Double) -> String {
        b == b.rounded() ? "\(Int(b))" : String(format: "%.1f", b)
    }
}

// MARK: - small pieces

/// A row of text fields, one per line plus an empty one that adds a line when typed in.
private struct Lines: View {
    let count: Int
    let placeholder: String, more: String
    let dim: Bool
    let get: (Int) -> String
    let set: (Int, String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(0...count, id: \.self) { k in
                Field(k < count ? "" : (count == 0 ? placeholder : more),
                      text: Binding(get: { get(k) }, set: { set(k, $0) }),
                      size: dim ? 14 : 16, color: dim ? Theme.dim : Theme.lyric)
            }
        }
    }
}

private struct Labeled<Content: View>: View {
    let label: String
    let content: Content
    init(_ label: String, @ViewBuilder _ content: () -> Content) { self.label = label; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.system(size: 11, weight: .bold)).foregroundColor(Theme.dim)
            content
        }
    }
}

/// A text field that reads on the dark editor. `plain`: no autocorrect or
/// auto-capitals (chords, keys, numbers).
private struct Field: View {
    let placeholder: String
    let text: Binding<String>
    var size: CGFloat = 17
    var weight: Font.Weight = .regular
    var color: Color = Theme.ink
    var plain = false

    init(_ placeholder: String, text: Binding<String>, size: CGFloat = 17, weight: Font.Weight = .regular,
         color: Color = Theme.ink, plain: Bool = false) {
        self.placeholder = placeholder; self.text = text; self.size = size
        self.weight = weight; self.color = color; self.plain = plain
    }

    var body: some View {
        TextField(placeholder, text: text)
            .textFieldStyle(PlainTextFieldStyle())
            .font(.system(size: size, weight: weight))
            .foregroundColor(color)
            .disableAutocorrection(plain)
            .modifier(NoAutoCaps(on: plain))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line))
    }
}

private struct NoAutoCaps: ViewModifier {
    let on: Bool
    #if os(iOS)
    func body(content: Content) -> some View { content.autocapitalization(on ? .none : .sentences) }
    #else
    func body(content: Content) -> some View { content }
    #endif
}

/// The editor's button: a rounded tile, hot when on.
struct Pill: View {
    let label: String
    var on = false
    var enabled = true
    var tint: Color?
    var minWidth: CGFloat = 40
    let action: () -> Void

    init(_ label: String, on: Bool = false, enabled: Bool = true, tint: Color? = nil, minWidth: CGFloat = 40,
         action: @escaping () -> Void) {
        self.label = label; self.on = on; self.enabled = enabled; self.tint = tint
        self.minWidth = minWidth; self.action = action
    }

    var body: some View {
        Button(action: action) { PillLabel(text: label, on: on, tint: tint, minWidth: minWidth) }
            .buttonStyle(PlainButtonStyle())
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.35)
    }
}

/// A Pill with an SF Symbol instead of text (undo / redo).
struct IconPill: View {
    let symbol: String
    var enabled = true
    let action: () -> Void
    init(_ symbol: String, enabled: Bool = true, action: @escaping () -> Void) {
        self.symbol = symbol; self.enabled = enabled; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.ink)
                .frame(minWidth: 44, minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line))
                .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }
}

struct PillLabel: View {
    let text: String
    let on: Bool
    let tint: Color?
    let minWidth: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: 16, weight: .semibold))
            .lineLimit(1)
            .foregroundColor(on ? Theme.hotInk : (tint ?? Theme.ink))
            .padding(.horizontal, 10)
            .frame(minWidth: minWidth, minHeight: 40)
            .background(RoundedRectangle(cornerRadius: 8).fill(on ? Theme.hot : Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? Theme.hot : Theme.line))
            .contentShape(Rectangle())
    }
}
