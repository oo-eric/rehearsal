import Foundation

// MARK: - Chart data (the shape build.py writes)

/// One chord cell: `c` is the symbol ("" = N.C.), `b` how many beats it lasts.
struct ChordCell: Codable, Hashable {
    var c: String
    var b: Double
}

struct ChartRow: Codable, Equatable {
    var bars: [[ChordCell]]      // each bar = one or more chord cells
    var lyrics: [String] = []
    var note: String = ""
}

extension ChartRow {
    // In an extension so the memberwise init above survives.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        bars = try c.decode([[ChordCell]].self, forKey: .bars)
        lyrics = try c.decodeIfPresent([String].self, forKey: .lyrics) ?? []
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }
}

struct ChartSection: Codable, Equatable {
    var name: String
    var from: Int?               // bar numbers from a lead.md heading; nil = count on
    var to: Int?
    var rows: [ChartRow]
    var notes: [String] = []

    /// "half-time feel", "(halftime)", "Half time": the click's eighths follow it.
    /// Not "Half Verse", which is a short verse.
    static func saysHalfTime(_ s: String) -> Bool {
        s.range(of: #"half[\s-]?time"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// The whole section is half time: its name or one of its notes says so.
    var halfTime: Bool { Self.saysHalfTime(name) || notes.contains(where: Self.saysHalfTime) }
}

extension ChartSection {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        from = try c.decodeIfPresent(Int.self, forKey: .from)
        to = try c.decodeIfPresent(Int.self, forKey: .to)
        rows = try c.decode([ChartRow].self, forKey: .rows)
        notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
    }
}

// MARK: - Song, flattened for navigation

/// A row of the chart with where it sits: section, index in the section, its bars.
struct FlatRow {
    let sec: Int
    let inSec: Int
    let firstBar: Int
    let lastBar: Int
}

struct FlatBar {
    let row: Int                 // flat row index
    let chords: [ChordCell]
    let beats: Double
    let num: Int                 // bar number as printed on the chart
    var half = false             // half-time feel: its section, or its row's cue, says so
}

/// A song plus its flattened rows and bars (sections -> rows -> bars), which is what
/// navigation and the beat timeline walk.
final class Song: Decodable {
    let id: UUID?                // the SongStore id; nil for a song read straight from songs.js
    let slug: String
    let title: String
    let bpm: Int
    let key: String
    let sections: [ChartSection]

    private(set) var rows: [FlatRow] = []
    private(set) var bars: [FlatBar] = []
    private(set) var firstRowOfSection: [Int] = []
    private(set) var barStart: [Double] = []     // chart beat each bar starts on
    var bassPart: MidiPart?                       // midi/<slug>-bass.mid, if there is one

    enum CodingKeys: String, CodingKey { case slug, title, bpm, key, sections }
    init(id: UUID? = nil, slug: String, title: String, bpm: Int, key: String, sections: [ChartSection]) {
        self.id = id
        self.slug = slug
        self.title = title
        self.bpm = bpm
        self.key = key
        self.sections = sections
        flatten()
    }

    convenience init(_ doc: SongDoc) {
        self.init(id: doc.id, slug: doc.slug, title: doc.title, bpm: doc.bpm, key: doc.key, sections: doc.sections)
    }

    convenience init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(slug: try c.decode(String.self, forKey: .slug),
                  title: try c.decode(String.self, forKey: .title),
                  bpm: Int((try? c.decode(Double.self, forKey: .bpm)) ?? 120),
                  key: try c.decodeIfPresent(String.self, forKey: .key) ?? "",
                  sections: try c.decode([ChartSection].self, forKey: .sections))
    }

    private func flatten() {
        var running = 1
        for (si, sec) in sections.enumerated() {
            var barNum = sec.from ?? running
            firstRowOfSection.append(rows.count)
            let secHalf = sec.halfTime
            for (ri, row) in sec.rows.enumerated() {
                let first = bars.count
                let half = secHalf || ChartSection.saysHalfTime(row.note)
                for chords in row.bars {
                    let sum = chords.reduce(0) { $0 + $1.b }
                    barStart.append((barStart.last ?? 0) + (bars.last?.beats ?? 0))
                    bars.append(FlatBar(row: rows.count, chords: chords, beats: sum > 0 ? sum : 4, num: barNum, half: half))
                    barNum += 1
                }
                rows.append(FlatRow(sec: si, inSec: ri, firstBar: first, lastBar: bars.count - 1))
            }
            running = barNum
        }
    }
}

// MARK: - Loading the library

/// Where the app's songs come from: the SongStore (one file per song, created and
/// edited in the app). songs.js, the file build.py writes and the band passes around,
/// is imported into it at every launch and reload:
///
/// - a `songs.js` dropped into the user songs folder, or else the one built into the app
///   (iPad / iPhone: Files app > On My iPad > OO Rehearsal; Mac: View > Show Songs Folder)
/// - matched by slug: new songs are added, songs that changed in songs.js are updated,
///   and songs edited or deleted in the app are left alone (SongStore.importSongs)
///
/// With nothing in the library, the bundled demo (`songs.example.js`) shows, unsaved.
enum SongLibrary {
    /// A songs.js to import, and where it came from (for the setup panel).
    typealias Source = (url: URL, label: String)

    static func load(store: SongStore = SongStore(), sources: [Source]? = nil, demo: URL? = nil) -> (songs: [Song], source: String) {
        let lib = loadCharts(store: store, sources: sources ?? defaultSources(),
                             demo: demo ?? Bundle.main.url(forResource: "songs.example", withExtension: "js"))
        attachParts(lib.songs)
        return lib
    }

    /// The user songs folder's songs.js wins over the bundled one, as before: only one is
    /// imported, so a stale bundled copy never fights a newer dropped-in one.
    static func defaultSources() -> [Source] {
        var out: [Source] = []
        let user = userSongsFolder().appendingPathComponent("songs.js")
        if FileManager.default.fileExists(atPath: user.path) { out.append((user, "songs.js in the songs folder")) }
        if let b = Bundle.main.url(forResource: "songs", withExtension: "js") { out.append((b, "songs.js built into the app")) }
        return out
    }

    /// MIDI parts: `midi/<slug>-bass.mid` in the user songs folder first, then the ones
    /// built into the app (the repo's midi/ folder).
    static func attachParts(_ songs: [Song], dirs: [URL]? = nil) {
        let search = dirs ?? [userSongsFolder().appendingPathComponent("midi", isDirectory: true),
                              Bundle.main.resourceURL?.appendingPathComponent("midi", isDirectory: true)].compactMap { $0 }
        for song in songs {
            song.bassPart = nil
            for dir in search {
                let url = dir.appendingPathComponent("\(song.slug)-bass.mid")
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                if let part = try? MidiPart.load(url, for: song), !part.notes.isEmpty { song.bassPart = part; break }
            }
        }
    }

    private static func loadCharts(store: SongStore, sources: [Source], demo: URL?) -> (songs: [Song], source: String) {
        store.load()
        var notes: [String] = store.problems
        var unsaved: [Song] = []     // songs.js songs the library couldn't save
        // The first source that reads cleanly is imported; a broken one falls through.
        for src in sources {
            switch parse(contentsOf: src.url) {
            case .success(let s) where !s.isEmpty:
                do {
                    let report = try store.importSongs(s.map { SongDoc($0, importedFrom: "songs.js") })
                    notes.append("\(src.label): \(report.summary)")
                } catch {
                    notes.append("\(src.label): couldn't save to the library (\(error.localizedDescription)), showing it as is")
                    unsaved = s
                }
            case .success: notes.append("\(src.label) has no songs"); continue
            case .failure(let e): notes.append("\(src.label) unreadable: \(e.localizedDescription)"); continue
            }
            break
        }
        let note = notes.isEmpty ? "" : " (\(notes.joined(separator: "; ")))"
        // A library that can't be written must never hide the band's songs behind the demo.
        if !unsaved.isEmpty { return (unsaved, "songs.js, unsaved" + note) }
        let live = store.live
        if !live.isEmpty {
            return (live.map(Song.init), "song library, \(live.count) song\(live.count == 1 ? "" : "s")" + note)
        }
        if let url = demo, case .success(let s) = parse(contentsOf: url) {
            return (s, "demo song only (the library is empty)" + note)
        }
        return ([], "no songs found" + note)
    }

    static func parse(contentsOf url: URL) -> Result<[Song], Error> {
        do {
            return .success(try parse(try Data(contentsOf: url)))
        } catch {
            return .failure(error)
        }
    }

    /// `window.SONGS = [ ... ];` -> [Song]. Also accepts a bare JSON array (songs.json).
    static func parse(_ data: Data) throws -> [Song] {
        guard let open = data.firstIndex(of: UInt8(ascii: "[")),
              let close = data.lastIndex(of: UInt8(ascii: "]")), close > open else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try JSONDecoder().decode([Song].self, from: data[open...close])
    }

    static func userSongsFolder() -> URL {
        let fm = FileManager.default
        #if os(iOS)
        // Exposed in the Files app via UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace.
        return fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        #else
        // Application Support, not ~/Documents: no privacy prompt on newer macOS.
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OO Rehearsal", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
        #endif
    }
}
