import Foundation

// The song library: the lead.md importer (checked against build.py on the real charts
// when they're there) and the SongStore (saving, tombstones, songs.js imports that
// never clobber an edit). Called from main.swift. Every store test uses a temp folder:
// nothing here touches the real library.
//
// The real charts' lyrics are private: on a mismatch, print slugs and section names,
// never chart content.

/// A made-up chart covering each lead.md rule.
let fixtureLead = """
# Test Song

120 bpm / Em

## Intro — bars 1-2

| Em //// | C // D // |

## Verse 1 — bars 3-6

| Em //// | [no chord] //// | (2 bars)
first line of words

| G //// | empty |
second line
more words
---
a section note

## Outro
| D //// | _(fade out)_ |
"""

func runStoreTests(here: URL) {
    section("lead.md import (LeadSheet)")
    let imp = LeadSheet.parse(fixtureLead, slug: "test-song")
    let d = imp.doc
    check(d.title == "Test Song" && d.bpm == 120 && d.key == "Em" && d.slug == "test-song",
          "title, tempo and key line (\(d.title), \(d.bpm) bpm, \(d.key))")
    check(d.sections.map { $0.name } == ["Intro", "Verse 1", "Outro"], "three sections, names without the bar range")
    check(d.sections[1].from == 3 && d.sections[1].to == 6 && d.sections[2].from == nil, "bar ranges from the headings")
    check(d.sections[0].rows[0].bars == [[ChordCell(c: "Em", b: 4)], [ChordCell(c: "C", b: 2), ChordCell(c: "D", b: 2)]],
          "a split bar keeps its beats (C // D //)")
    let v = d.sections[1].rows
    check(v[0].bars[1] == [ChordCell(c: "", b: 4)] && v[1].bars[1] == [ChordCell(c: "", b: 4)],
          "[no chord] and empty are bars with no chord")
    check(v[0].note == "", "(2 bars) is a reading aid, not a cue")
    check(v[0].lyrics == ["first line of words"] && v[1].lyrics == ["second line", "more words"], "lyrics belong to the row above")
    check(d.sections[1].notes == ["a section note"], "after ---, lines are section notes")
    check(d.sections[2].rows[0].note == "fade out", "_(cue)_ cells become the row's note")
    check(imp.warnings.isEmpty, "a clean chart has no warnings (\(imp.warnings))")
    check(LeadSheet.parseBar("A B C D") == ["A", "B", "C", "D"].map { ChordCell(c: $0, b: 1) }, "bare chords get a beat each")
    check(LeadSheet.parseBar("% ") == [ChordCell(c: "", b: 4)], "% is an empty bar, as in build.py")

    let bad = LeadSheet.parse(fixtureLead.replacingOccurrences(of: "bars 3-6", with: "bars 4-8"), slug: "x",
                              meta: "- **Tempo**: 99bpm\n- **Key**: E minor\n")
    check(bad.warnings.contains("Verse 1 (bars 4-8): heading says 5 bars, chart has 4")
          && bad.warnings.contains("Verse 1: starts at bar 4, previous section ended at 2"),
          "bar-count and gap warnings, worded as build.py words them")
    check(bad.warnings.first == "tempo: lead.md says 120, meta.md says 99 (using lead.md)", "tempo disagreement with meta.md")
    check(bad.doc.key == "E minor" && bad.doc.bpm == 120, "meta.md's key wins, lead.md's tempo wins")
    check(LeadSheet.parse("## A\n| C |", slug: "no-title-here").doc.title == "No Title Here", "no # line: title from the slug")
    check(LeadSheet.slugify("My Song (Live)") == "my-song-live", "file names become slugs")

    // half time: a heading's trailing (note), a section note, or a row cue
    let ht = LeadSheet.parse("""
    ## Verse — bars 1-1
    | C //// |
    ## Chorus — bars 2-3 _(half-time feel)_
    | F //// | G //// |
    ## Half Verse
    | C //// | (halftime) |
    | C //// |
    """, slug: "ht")
    let hs = ht.doc.sections
    check(hs[1].name == "Chorus" && hs[1].from == 2 && hs[1].to == 3 && hs[1].notes == ["half-time feel"],
          "heading (note) after the bar range: name and bars intact, note kept")
    check(ht.warnings.isEmpty, "a heading note doesn't upset the bar-count check (\(ht.warnings))")
    let hsong = Song(ht.doc)
    check(hsong.bars.map(\.half) == [false, true, true, true, false],
          "half time from the section note and a row's (halftime) cue; \"Half Verse\" alone isn't (\(hsong.bars.map(\.half)))")

    // Every real chart: the Swift import must equal what build.py wrote to songs.js.
    let songsDir = here.appendingPathComponent("../../songs")
    if let built = try? SongLibrary.parse(Data(contentsOf: here.appendingPathComponent("../charts/songs.js"))),
       FileManager.default.fileExists(atPath: songsDir.path) {
        var same = 0, diffs: [String] = []
        for s in built {
            let lead = [songsDir.appendingPathComponent("\(s.slug)/lead.md"), songsDir.appendingPathComponent("covers/\(s.slug)/lead.md")]
                .first { FileManager.default.fileExists(atPath: $0.path) }
            guard let url = lead, let got = try? LeadSheet.read(url).doc else { diffs.append("\(s.slug): no lead.md"); continue }
            var why: [String] = []
            if got.title != s.title { why.append("title") }
            if got.bpm != s.bpm { why.append("bpm \(got.bpm) vs \(s.bpm)") }
            if got.key != s.key { why.append("key \(got.key) vs \(s.key)") }
            if got.sections.map({ $0.name }) != s.sections.map({ $0.name }) { why.append("section names") }
            for (a, b) in zip(got.sections, s.sections) where a != b {
                var parts: [String] = []
                if a.from != b.from || a.to != b.to { parts.append("range") }
                if a.rows.map({ $0.bars }) != b.rows.map({ $0.bars }) { parts.append("bars") }
                if a.rows.map({ $0.lyrics }) != b.rows.map({ $0.lyrics }) { parts.append("lyrics") }
                if a.rows.map({ $0.note }) != b.rows.map({ $0.note }) { parts.append("cues") }
                if a.notes != b.notes { parts.append("notes") }
                why.append("\(a.name): \(parts.joined(separator: "+"))")
            }
            if why.isEmpty { same += 1 } else { diffs.append("\(s.slug): \(why.joined(separator: ", "))") }
        }
        check(diffs.isEmpty && same == built.count,
              "all \(built.count) real charts import exactly as build.py built them" + (diffs.isEmpty ? "" : ": " + diffs.joined(separator: "; ")))
    } else {
        print("skip real-chart import check (needs ../../songs and charts/songs.js)")
    }

    section("song library (SongStore)")
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("oo-store-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    func fresh() -> SongStore { let s = SongStore(dir: tmp); s.deviceName = "Test Mac"; s.load(); return s }
    let demoSongs = try! SongLibrary.parse(Data(contentsOf: here.appendingPathComponent("../charts/songs.example.js")))
    let a = SongDoc(demoSongs[0], importedFrom: "songs.js")
    let b = d                                        // the fixture
    var store = fresh()
    check(store.live.isEmpty && store.problems.isEmpty, "a missing folder is an empty library")

    var r = try! store.importSongs([a, b])
    check(r.added.count == 2, "import adds new songs (\(r.summary))")
    store = fresh()
    check(store.live.count == 2 && store.live.allSatisfy { $0.rev == 1 && $0.modifiedBy == "Test Mac" && !$0.editedInApp },
          "saved one file per song, revision 1, and read back")
    check(store.live.first { $0.slug == b.slug }.map { $0.sameChart(as: b) } == true, "a song survives the round trip to disk")
    let songFromDoc = Song(store.live.first { $0.slug == a.slug }!)
    check(songFromDoc.bars.count == demoSongs[0].bars.count && songFromDoc.barStart == demoSongs[0].barStart,
          "a stored song flattens to the same bars as the songs.js one")

    r = try! store.importSongs([a, b])
    check(r.unchanged.count == 2 && store.live.allSatisfy { $0.rev == 1 }, "re-importing the same songs writes nothing")

    var a2 = a; a2.bpm = 101
    r = try! store.importSongs([a2])
    let aNow = store.live.first { $0.slug == a.slug }!
    check(r.updated == [a.title] && aNow.bpm == 101 && aNow.rev == 2, "a changed chart updates an unedited song")

    var bEdit = store.live.first { $0.slug == b.slug }!
    bEdit.title = "Test Song (our arrangement)"
    bEdit = try! store.save(bEdit)
    check(bEdit.editedInApp && bEdit.rev == 2, "saving from the app marks it edited")
    var b2 = b; b2.bpm = 90
    r = try! store.importSongs([b2])
    check(r.keptEdited == [bEdit.title] && store.live.first { $0.slug == b.slug }!.bpm == 120,
          "the launch import never overwrites a song edited in the app")
    r = try! store.importSongs([b2], policy: .keepEditsRestoreDeleted)
    check(r.keptEdited == [bEdit.title] && store.live.first { $0.slug == b.slug }!.bpm == 120,
          "nor does the Import button")
    r = try! store.importSongs([b2], policy: .replace)
    check(r.updated.count == 1 && store.live.first { $0.slug == b.slug }!.bpm == 90, ".replace does replace it")

    try! store.delete(aNow.id)
    store = fresh()
    check(store.live.map { $0.slug } == [b.slug] && store.docs[aNow.id]?.deleted == true, "a delete leaves a tombstone on disk")
    r = try! store.importSongs([a2])
    check(r.keptDeleted.count == 1 && store.live.count == 1, "the launch import doesn't bring a deleted song back")
    r = try! store.importSongs([a2], policy: .keepEditsRestoreDeleted)
    check(r.updated.count == 1 && store.live.count == 2 && store.docs[aNow.id] != nil, "the Import button restores it, same id")

    try! "{ not json".write(to: tmp.appendingPathComponent("broken.json"), atomically: true, encoding: .utf8)
    store = fresh()
    check(store.live.count == 2 && store.problems.count == 1
          && FileManager.default.fileExists(atPath: tmp.appendingPathComponent("broken.json").path),
          "an unreadable file is reported and left alone; the rest load")

    section("app loading (SongLibrary + store)")
    let tmp2 = FileManager.default.temporaryDirectory.appendingPathComponent("oo-lib-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp2) }
    let demoURL = here.appendingPathComponent("../charts/songs.example.js")
    let empty = SongLibrary.load(store: SongStore(dir: tmp2), sources: [], demo: demoURL)
    check(empty.songs.count == 1 && empty.source.hasPrefix("demo song only")
          && !FileManager.default.fileExists(atPath: tmp2.path), "an empty library shows the demo without saving it")
    let missing = here.appendingPathComponent("no-such-songs.js")
    let first = SongLibrary.load(store: SongStore(dir: tmp2), sources: [(missing, "missing"), (demoURL, "test songs.js")], demo: nil)
    check(first.songs.count == 1 && first.songs[0].id != nil && first.source.contains("test songs.js: 1 added")
          && first.source.contains("missing unreadable"), "songs.js imports into the library; a broken source falls through (\(first.source))")
    let roFile = FileManager.default.temporaryDirectory.appendingPathComponent("oo-ro-\(UUID().uuidString)")
    try! Data().write(to: roFile)            // a file where the library folder should be: every save fails
    defer { try? FileManager.default.removeItem(at: roFile) }
    let stuck = SongLibrary.load(store: SongStore(dir: roFile), sources: [(demoURL, "test songs.js")], demo: nil)
    check(stuck.songs.count == 1 && stuck.source.hasPrefix("songs.js, unsaved"),
          "a library that can't be saved still shows songs.js, not the demo")
    let again = SongLibrary.load(store: SongStore(dir: tmp2), sources: [(demoURL, "test songs.js")], demo: nil)
    check(again.songs.first?.id == first.songs.first?.id && again.source.contains("no changes"),
          "the next launch finds the same song, same id, nothing rewritten")
}
