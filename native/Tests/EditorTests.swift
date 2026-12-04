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
