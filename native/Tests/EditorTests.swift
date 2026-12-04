import Foundation

// The song editor, driven headless: a song built from nothing, the chord pad, undo,
// the guards that keep a chart from going empty, and save (tidying, bar numbers,
// slugs). Then the app round trip: open the editor, save, and land on the song.
// Temp folders only.

func runEditorTests(here: URL) {
    section("song editor: a song from scratch")
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("oo-edit-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    func store() -> SongStore { let s = SongStore(dir: tmp); s.deviceName = "Test iPad"; return s }

    let ed = SongEditor(song: nil, store: store())
    check(ed.isNew && !ed.dirty && ed.doc.sections.count == 1 && ed.doc.sections[0].rows[0].bars.count == 4,
          "a new song starts as Verse 1: one row of four empty bars")
    ed.setTitle("Night Drive")
    ed.setKey("Dm")
    ed.setBpm(128)
    check(ed.dirty && ed.doc.title == "Night Drive" && ed.doc.bpm == 128, "title, key and tempo")

    // Fill the first row with the pad: root + quality, then quick picks from the song.
    ed.select(0, 0, 0)
    ed.tapRoot("D"); ed.setQuality("m")
    check(ed.current == "Dm", "root then quality builds Dm")
    ed.step(1)
    ed.setChord("Dm", advance: true)
    ed.tapRoot("B"); ed.accidental("b")
    check(ed.current == "Bb", "♭ on the root (B -> Bb)")
    ed.step(1)
    ed.tapRoot("G"); ed.setQuality("7"); ed.toggleSlash(); ed.tapRoot("B")
    check(ed.current == "G7/B" && !ed.slash, "slash, then a root, sets the bass (G7/B)")
    ed.accidental("b")
    check(ed.current == "G7/Bb", "♭ goes on the bass when there is one")
    ed.toggleSlash()
    check(ed.current == "G7", "slash again takes the bass off")
    check(ed.chordsInSong == ["Dm", "Bb", "G7"], "the song's chords, in order, for quick picks (\(ed.chordsInSong))")
    check(ed.doc.sections[0].rows[0].bars.map { $0.map(\.c) } == [["Dm"], ["Dm"], ["Bb"], ["G7"]], "first row: Dm Dm Bb G7")

    ed.setLyric(0, 0, 0, "Headlights on the overpass")
    ed.setLyric(0, 0, 1, "second line")
    check(ed.doc.sections[0].rows[0].lyrics == ["Headlights on the overpass", "second line"], "typing in the empty field adds a line")

    ed.addRow(after: 0, 0)
    check(ed.doc.sections[0].rows[1].bars == ed.doc.sections[0].rows[0].bars && ed.doc.sections[0].rows[1].lyrics.isEmpty
          && ed.sel == SongEditor.Sel(sec: 0, row: 1, bar: 0), "a new row copies the chords, not the words, and is selected")

    // Bars: split, beats, insert, delete.
    ed.select(0, 1, 3)
    ed.splitOrJoin()
    check(ed.selectedBar == [ChordCell(c: "G7", b: 2), ChordCell(c: "G7", b: 2)] && ed.sel?.cell == 1,
          "split makes two halves and selects the second")
    ed.setChord("A7")
    ed.nudgeBeats(1)
    check(ed.selectedBar?.map(\.b) == [2, 3], "beats per chord change in half-beat steps")
    ed.splitOrJoin()
    check(ed.selectedBar == [ChordCell(c: "G7", b: 5)], "join keeps the first chord and the total")
    ed.nudgeBeats(-1)
    ed.insertBar()
    check(ed.doc.sections[0].rows[1].bars.count == 5 && ed.sel?.bar == 4, "+ Bar copies the bar after it")
    ed.deleteBar()
    check(ed.doc.sections[0].rows[1].bars.count == 4, "delete bar")
    ed.appendBar(0, 1)
    check(ed.doc.sections[0].rows[1].bars.count == 5, "+ at the end of a row")

    // Sections.
    ed.addSection("Chorus")
    ed.addSection("Chorus")
    ed.addSection("Bridge")
    check(ed.doc.sections.map(\.name) == ["Verse 1", "Chorus 1", "Chorus 2", "Bridge"], "new sections are numbered (\(ed.doc.sections.map(\.name)))")
    ed.repeatSection(0)
    check(ed.doc.sections.last?.name == "Verse 2" && ed.doc.sections.last?.rows.map(\.bars) == ed.doc.sections[0].rows.map(\.bars)
          && ed.doc.sections.last?.rows.allSatisfy { $0.lyrics.isEmpty } == true, "repeat: Verse 2, same chords, no lyrics")
    ed.moveSection(4, by: -1)
    check(ed.doc.sections.map(\.name) == ["Verse 1", "Chorus 1", "Chorus 2", "Verse 2", "Bridge"], "move a section up")
    ed.deleteSection(2)
    check(ed.doc.sections.count == 4, "delete a section")

    // Guards: the last bar / row / section can't go.
    let lone = SongEditor(song: nil, store: store())
    lone.select(0, 0, 0)
    lone.deleteBar(); lone.deleteBar(); lone.deleteBar()
    check(lone.doc.sections[0].rows[0].bars.count == 1 && !lone.canDeleteBar, "a row keeps its last bar")
    lone.deleteRow(0, 0)
    lone.deleteSection(0)
    check(lone.doc.sections.count == 1 && lone.doc.sections[0].rows.count == 1, "and a song its last row and section")

    // Undo / redo, and typing coalesces into one step.
    let u = SongEditor(song: nil, store: store())
    u.setTitle("N"); u.setTitle("Ni"); u.setTitle("Nig")
    u.addSection("Chorus")
    check(u.canUndo && u.doc.sections.count == 2, "edits are undoable")
    u.undo()
    check(u.doc.sections.count == 1 && u.doc.title == "Nig", "undo the last edit")
    u.undo()
    check(u.doc.title == "" && !u.canUndo, "a burst of typing is one undo step")
    u.redo(); u.redo()
    check(u.doc.title == "Nig" && u.doc.sections.count == 2 && !u.canRedo, "redo")

    // Meter: full bars rescale.
    let w = SongEditor(song: nil, store: store())
    w.setMeter(Meter(beats: 3, unit: 4))
    check(w.doc.sections[0].rows[0].bars.allSatisfy { $0 == [ChordCell(c: "", b: 3)] }, "3/4 turns full 4/4 bars into 3-beat bars")

    // Cancel and delete confirm with a second tap.
    check(!ed.requestCancel() && ed.confirming == .discard && ed.requestCancel(), "cancel with changes asks once more")
    check(SongEditor(song: nil, store: store()).requestCancel(), "cancel with no changes just closes")

    // Save.
    ed.setSectionName(1, "  ")
    ed.setLyric(0, 1, 0, "   ")
    ed.select(0, 1, 0)
    guard let saved = ed.save() else { check(false, "save failed: \(ed.error ?? "")"); return }
    let lib = store(); lib.load()
    let doc = lib.live.first { $0.slug == saved.slug }
    check(saved.slug == "night-drive" && doc?.title == "Night Drive" && doc?.editedInApp == true && doc?.rev == 1,
          "saved to its own file, slug from the title, marked edited")
    check(saved.row == 1, "the stage opens at the selected row (\(saved.row))")
    check(doc?.sections[1].name == "Section 2" && doc?.sections[0].rows[1].lyrics == [], "blank names filled in, blank lines dropped")
    let ranges = doc?.sections.map { "\($0.from ?? 0)-\($0.to ?? 0)" } ?? []
    check(ranges == ["1-9", "10-13", "14-22", "23-26"], "bar numbers counted, no gaps (\(ranges))")

    let twin = SongEditor(song: nil, store: store())
    twin.setTitle("Night Drive")
    check(twin.save()?.slug == "night-drive-2", "a second song with the same title gets its own slug")

    // Editing a saved song, then deleting it.
    lib.load()
    let reopened = SongEditor(song: Song(lib.live.first { $0.slug == "night-drive" }!), store: store())
    check(!reopened.isNew && !reopened.dirty, "a saved song reopens as itself")
    reopened.setBpm(132)
    _ = reopened.save()
    lib.load()
    check(lib.live.first { $0.slug == "night-drive" }?.bpm == 132 && lib.live.first { $0.slug == "night-drive" }?.rev == 2,
          "re-saving bumps the revision")
    let del = SongEditor(song: Song(lib.live.first { $0.slug == "night-drive-2" }!), store: store())
    check(!del.requestDelete() && del.confirming == .delete && del.requestDelete(), "delete asks once more, then deletes")
    lib.load()
    check(!lib.live.contains { $0.slug == "night-drive-2" }, "deleted songs leave the library")

    // Chord symbols split into parts the pad can work on.
    check(SongEditor.split("F#m7/C#") == SongEditor.Parts(root: "F#", quality: "m7", bass: "C#")
          && SongEditor.split("Bbmaj7") == SongEditor.Parts(root: "Bb", quality: "maj7", bass: "")
          && SongEditor.split("F#m7(9,11)").quality == "m7(9,11)", "chord symbols split into root / quality / bass")

    section("song editor: duplicate and tap tempo")
    lib.load()
    let orig = SongEditor(song: Song(lib.live.first { $0.slug == "night-drive" }!), store: store())
    orig.setBpm(140)
    check(orig.duplicate() == nil && orig.error != nil, "no duplicating over unsaved changes")
    orig.undo()
    guard let dup = orig.duplicate() else { check(false, "duplicate failed"); return }
    check(dup.isNew && dup.dirty && dup.doc.title == "Night Drive (copy)" && dup.doc.id != orig.doc.id
          && dup.doc.sections == orig.doc.sections && dup.doc.bpm == 132, "a copy: new song, same chart, (copy) title")
    let dupSaved = dup.save()
    lib.load()
    check(dupSaved?.slug == "night-drive-copy" && lib.live.first { $0.slug == "night-drive" }?.title == "Night Drive"
          && lib.live.first { $0.slug == "night-drive-copy" }?.rev == 1, "the copy saves on its own; the original is untouched")
    check(SongEditor.copyTitle("A (copy)") == "A (copy 2)" && SongEditor.copyTitle("A (copy 2)") == "A (copy 3)"
          && SongEditor.copyTitle("") == "Untitled (copy)", "copy titles count up")

    let tt = SongEditor(song: nil, store: store())
    tt.setBpm(100)
    tt.tapTempo(at: 1000); tt.tapTempo(at: 1500)
    check(tt.doc.bpm == 100 && tt.tapCount == 2, "two taps don't set the tempo yet")
    tt.tapTempo(at: 2000); tt.tapTempo(at: 2500)
    check(tt.doc.bpm == 120, "taps at 500 ms are 120 bpm")
    tt.tapTempo(at: 9000); tt.tapTempo(at: 9400); tt.tapTempo(at: 9800)
    check(tt.doc.bpm == 150 && tt.tapCount == 3, "a pause starts over: 400 ms taps are 150 bpm (\(tt.doc.bpm))")
    tt.undo()
    check(tt.doc.bpm == 120, "each tap tempo is one undo step")

    section("import button")
    let imp = FileManager.default.temporaryDirectory.appendingPathComponent("oo-imp-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: imp) }
    let fm = FileManager.default
    func write(_ rel: String, _ text: String) {
        let u = imp.appendingPathComponent(rel)
        try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: u, atomically: true, encoding: .utf8)
    }
    let chart = "# Night Drive\n128 bpm / Dm\n\n## Verse 1 — bars 1-2\n| Dm //// | Bb //// |\nHeadlights\n"
    write("songs/night-drive/lead.md", chart)
    write("songs/night-drive/meta.md", "**Tempo**: 128\n")
    write("songs/glass-hour/lead.md", "## Intro\n| E //// |\n")
    write("songs/glass-hour/meta.md", "**Tempo**: 96\n**Key**: E\n")
    write("songs/notes-only/README.md", "nothing")
    write("loose/Paper Moon.md", "## Verse\n| G //// | C //// |\n")
    write("loose/todo.md", "just a list\n- milk\n")
    write("loose/songs.js", "window.SONGS = [{\"slug\":\"js-song\",\"title\":\"JS Song\",\"bpm\":100,\"key\":\"\",\"sections\":[{\"name\":\"A\",\"rows\":[{\"bars\":[[{\"c\":\"A\",\"b\":4}]],\"lyrics\":[]}]}]}];")

    let all = SongStore.readImports([imp.appendingPathComponent("songs")])
    check(all.docs.map(\.slug) == ["glass-hour", "night-drive"], "a folder of song folders imports each lead.md (\(all.docs.map(\.slug)))")
    check(all.docs.first?.bpm == 96 && all.docs.first?.key == "E", "meta.md beside a lead.md supplies tempo and key")
    let one = SongStore.readImports([imp.appendingPathComponent("songs/night-drive")])
    check(one.docs.map(\.title) == ["Night Drive"], "a song's folder imports its lead.md")
    let loose = SongStore.readImports(["loose/Paper Moon.md", "loose/todo.md", "loose/songs.js", "nope.md"]
                                        .map { imp.appendingPathComponent($0) })
    check(loose.docs.map(\.slug) == ["paper-moon", "js-song"] && loose.docs[0].title == "Paper Moon",
          "loose .md charts and songs.js import; slug and title from the file name (\(loose.docs.map(\.slug)))")
    check(loose.notes.contains { $0.contains("todo.md") } && loose.notes.contains { $0.contains("nope.md") },
          "a .md with no chart, and a missing file, are reported, not imported")

    section("import button in the app")
    let tmp3 = FileManager.default.temporaryDirectory.appendingPathComponent("oo-app3-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp3) }
    let app3 = Rehearsal(synth: nil, sync: nil)
    app3.makeStore = { SongStore(dir: tmp3) }
    app3.loadLibrary = { SongLibrary.load(store: SongStore(dir: tmp3), sources: [], demo: here.appendingPathComponent("../charts/songs.example.js")) }
    app3.boot()
    app3.startImport()
    check(app3.importing, "Import opens the file picker")
    app3.importing = false
    app3.importFiles([imp.appendingPathComponent("songs")])
    check(app3.songs.map(\.slug) == ["glass-hour", "night-drive"] && app3.song?.slug == "glass-hour" && app3.pickerOpen,
          "imported songs replace the demo, and the song list opens on the first")
    check(app3.importNote == "Imported: 2 added", "the song list says what happened (\(app3.importNote ?? "nil"))")
    // Importing again never replaces an in-app edit, but does bring back a deleted song.
    app3.editSong(app3.songs.first { $0.slug == "night-drive" })
    app3.editor!.setBpm(90)
    let r3 = app3.editor!.save()!
    app3.closeEditor(saved: r3.slug, row: r3.row)
    app3.importFiles([imp.appendingPathComponent("songs")])
    check(app3.songs.first { $0.slug == "night-drive" }?.bpm == 90
          && app3.importNote == "Imported: 1 kept (edited in the app: Night Drive)",
          "importing again keeps the in-app edit and says so (\(app3.importNote ?? "nil"))")
    app3.editSong(app3.songs.first { $0.slug == "glass-hour" })
    _ = app3.editor!.requestDelete(); _ = app3.editor!.requestDelete()
    app3.closeEditor(deleted: true)
    app3.importFiles([imp.appendingPathComponent("songs/glass-hour")])
    check(app3.songs.contains { $0.slug == "glass-hour" } && app3.importNote == "Imported: 1 updated",
          "importing a deleted song brings it back (\(app3.importNote ?? "nil"))")
    app3.importFiles([imp.appendingPathComponent("loose/todo.md")])
    check(app3.songs.count == 2 && app3.importNote?.hasPrefix("Nothing to import") == true, "a file with no chart changes nothing")

    section("song editor in the app")
    let tmp2 = FileManager.default.temporaryDirectory.appendingPathComponent("oo-app-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp2) }
    let demoURL = here.appendingPathComponent("../charts/songs.example.js")
    let app = Rehearsal(synth: nil, sync: nil)
    app.makeStore = { SongStore(dir: tmp2) }
    app.loadLibrary = { SongLibrary.load(store: SongStore(dir: tmp2), sources: [], demo: demoURL) }
    app.boot()
    check(app.songs.count == 1 && app.song != nil, "an empty library boots on the demo")
    app.editSong(nil)
    check(app.editor != nil && !app.key("p", detail: "test"), "while editing, keys go to the fields, not the stage")
    app.fire(.play)
    check(!app.tempo, "and pedals don't start the song behind the editor")
    app.editor!.setTitle("Brand New")
    app.editor!.select(0, 0, 2)
    let r = app.editor!.save()!
    app.closeEditor(saved: r.slug, row: r.row)
    check(app.editor == nil && app.song?.title == "Brand New" && app.songs.count == 1,
          "save closes the editor and opens the new song (the demo steps aside)")
    app.editSong(app.song)
    check(app.editor?.isNew == false, "the saved song opens for editing as itself")
    _ = app.editor!.requestDelete(); _ = app.editor!.requestDelete()
    app.closeEditor(deleted: true)
    check(app.editor == nil && app.song?.slug == "demo-12-bar-blues", "deleting the only song brings the demo back")
}
