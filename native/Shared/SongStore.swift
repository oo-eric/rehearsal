import Foundation

// MARK: - SongDoc: one song as the app stores it

/// Time signature. Stored now; playback still reads beats from each bar's chord cells.
struct Meter: Codable, Equatable {
    var beats = 4
    var unit = 4
}

/// One song in the library: the chart (the same shape songs.js uses) plus what sync
/// will need: a stable id (slugs collide across bands), a revision, and who last
/// changed it. Saved as `<id>.json` by SongStore.
struct SongDoc: Codable, Equatable {
    static let currentFormat = 1

    var format = SongDoc.currentFormat
    var id = UUID()
    var slug: String
    var title: String
    var bpm: Int
    var key: String = ""
    var meter = Meter()
    var sections: [ChartSection]

    var rev = 0                     // +1 on every save; sync compares these
    var modified = Date()
    var modifiedBy = ""             // device name
    var importedFrom: String?       // "songs.js", "lead.md"; nil = made in the app
    var editedInApp = false         // once true, imports never overwrite it on their own
    var deleted = false             // a tombstone, kept so the delete can sync

    init(slug: String, title: String, bpm: Int, key: String = "", meter: Meter = Meter(),
         sections: [ChartSection], importedFrom: String? = nil) {
        self.slug = slug
        self.title = title
        self.bpm = bpm
        self.key = key
        self.meter = meter
        self.sections = sections
        self.importedFrom = importedFrom
    }

    /// A song read from songs.js.
    init(_ song: Song, importedFrom: String) {
        self.init(slug: song.slug, title: song.title, bpm: song.bpm, key: song.key,
                  sections: song.sections, importedFrom: importedFrom)
    }

    /// Same chart, ignoring id and bookkeeping: what an import compares.
    func sameChart(as o: SongDoc) -> Bool {
        slug == o.slug && title == o.title && bpm == o.bpm && key == o.key && meter == o.meter && sections == o.sections
    }
}

extension SongDoc {
    // Every field but the chart is optional on read, so files from older builds load.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(Int.self, forKey: .format) ?? 1
        id = try c.decode(UUID.self, forKey: .id)
        slug = try c.decode(String.self, forKey: .slug)
        title = try c.decode(String.self, forKey: .title)
        bpm = try c.decodeIfPresent(Int.self, forKey: .bpm) ?? 120
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
        meter = try c.decodeIfPresent(Meter.self, forKey: .meter) ?? Meter()
        sections = try c.decodeIfPresent([ChartSection].self, forKey: .sections) ?? []
        rev = try c.decodeIfPresent(Int.self, forKey: .rev) ?? 0
        modified = try c.decodeIfPresent(Date.self, forKey: .modified) ?? Date(timeIntervalSince1970: 0)
        modifiedBy = try c.decodeIfPresent(String.self, forKey: .modifiedBy) ?? ""
        importedFrom = try c.decodeIfPresent(String.self, forKey: .importedFrom)
        editedInApp = try c.decodeIfPresent(Bool.self, forKey: .editedInApp) ?? false
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
    }
}

// MARK: - SongStore: the library on disk

/// The song library: one JSON file per song in a folder the user doesn't touch.
/// Songs are created and edited in the app; songs.js and lead.md come in through
/// `importSongs`, which never overwrites a song that was edited in the app (or deleted
/// there) unless told to.
///
/// - Mac:  ~/Library/Application Support/OO Rehearsal/Song Library/
/// - iOS:  the app's Library/Application Support/Song Library/ (not shown in Files)
final class SongStore {
    let dir: URL
    private(set) var docs: [UUID: SongDoc] = [:]
    /// Files that couldn't be read. They're left on disk, never overwritten or deleted.
    private(set) var problems: [String] = []
    lazy var deviceName: String = PeerLink.deviceName()

    init(dir: URL = SongStore.defaultDir()) {
        self.dir = dir
    }

    static func defaultDir() -> URL {
        #if os(iOS)
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #else
        let base = SongLibrary.userSongsFolder()
        #endif
        return base.appendingPathComponent("Song Library", isDirectory: true)
    }

    /// Songs that aren't deleted, by title.
    var live: [SongDoc] {
        docs.values.filter { !$0.deleted }.sorted {
            let t = $0.title.localizedStandardCompare($1.title)
            return t == .orderedSame ? $0.slug < $1.slug : t == .orderedAscending
        }
    }

    // MARK: reading

    func load() {
        docs = [:]
        problems = []
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }  // no folder yet: empty library
        let dec = Self.decoder()
        for name in names.sorted() where name.hasSuffix(".json") {
            let url = dir.appendingPathComponent(name)
            do {
                let doc = try dec.decode(SongDoc.self, from: Data(contentsOf: url))
                if doc.format > SongDoc.currentFormat {
                    problems.append("\(name): saved by a newer version of the app; left alone")
                    continue
                }
                docs[doc.id] = doc
            } catch {
                problems.append("\(name): unreadable (\(error.localizedDescription)); left alone")
            }
        }
    }

    // MARK: writing

    /// Save a song edited in the app: bumps its revision and marks it edited, so a later
    /// songs.js import leaves it alone.
    @discardableResult
    func save(_ doc: SongDoc) throws -> SongDoc {
        var d = doc
        d.editedInApp = true
        return try write(d)
    }

    /// Delete a song. It stays on disk as a tombstone so the delete can sync and so
    /// an import doesn't bring it back.
    func delete(_ id: UUID) throws {
        guard var d = docs[id], !d.deleted else { return }
        d.deleted = true
        d.sections = []
        try write(d)
    }

    @discardableResult
    private func write(_ doc: SongDoc) throws -> SongDoc {
        var d = doc
        d.format = SongDoc.currentFormat
        d.rev = (docs[d.id]?.rev ?? d.rev) + 1
        d.modified = Date()
        d.modifiedBy = deviceName
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Self.encoder().encode(d).write(to: dir.appendingPathComponent("\(d.id.uuidString).json"), options: .atomic)
        docs[d.id] = d
        return d
    }

    // MARK: importing

    enum ImportPolicy {
        /// For the automatic songs.js import at launch: add new songs, update songs
        /// that only ever came from an import, leave edited and deleted songs alone.
        case keepEdits
        /// For the Import button: like keepEdits (an edited song is never replaced), but
        /// a song deleted in the app comes back, since the user just picked it.
        case keepEditsRestoreDeleted
        /// Replace matching songs, edited or not, and bring deleted ones back. Not used
        /// by the app today; for a future "replace my edits" choice.
        case replace
    }

    struct ImportReport: Equatable {
        var added: [String] = []
        var updated: [String] = []
        var unchanged: [String] = []
        var keptEdited: [String] = []     // differs from the import, but edited in the app
        var keptDeleted: [String] = []    // deleted in the app

        var summary: String {
            var parts: [String] = []
            if !added.isEmpty { parts.append("\(added.count) added") }
            if !updated.isEmpty { parts.append("\(updated.count) updated") }
            if !keptEdited.isEmpty { parts.append("\(keptEdited.count) kept (edited in the app: \(keptEdited.joined(separator: ", ")))") }
            if !keptDeleted.isEmpty { parts.append("\(keptDeleted.count) skipped (deleted in the app)") }
            if parts.isEmpty { parts.append("no changes") }
            return parts.joined(separator: ", ")
        }
    }

    /// Bring songs in, matched to the library by slug. Only songs whose chart changed
    /// are written, so importing the same songs.js every launch costs nothing.
    @discardableResult
    func importSongs(_ incoming: [SongDoc], policy: ImportPolicy = .keepEdits) throws -> ImportReport {
        var report = ImportReport()
        for new in incoming {
            // Prefer a live match; a tombstone only matters if there's no live one.
            let matches = docs.values.filter { $0.slug == new.slug }
            guard let old = matches.first(where: { !$0.deleted }) ?? matches.first else {
                var d = new
                d.editedInApp = false
                try write(d)
                report.added.append(new.title)
                continue
            }
            if old.deleted && policy == .keepEdits { report.keptDeleted.append(old.title); continue }
            if !old.deleted && old.sameChart(as: new) { report.unchanged.append(old.title); continue }
            if old.editedInApp && !old.deleted && policy != .replace { report.keptEdited.append(old.title); continue }
            var d = old
            d.title = new.title
            d.bpm = new.bpm
            d.key = new.key
            d.meter = new.meter
            d.sections = new.sections
            d.importedFrom = new.importedFrom
            d.editedInApp = false
            d.deleted = false
            try write(d)
            report.updated.append(new.title)
        }
        return report
    }

    // MARK: the Import button

    /// What the Import button picked, read into songs: a lead.md (or any .md chart), a
    /// songs.js, a song's folder (holding lead.md and maybe meta.md), or a folder of song
    /// folders like the band repo's `songs/`. Nothing is written; `importSongs` does that.
    static func readImports(_ urls: [URL]) -> (docs: [SongDoc], notes: [String]) {
        var docs: [SongDoc] = [], notes: [String] = []
        let fm = FileManager.default
        func readChart(_ url: URL) {
            do {
                let imp = try LeadSheet.read(url)
                guard !imp.doc.sections.isEmpty else {
                    notes.append("\(url.lastPathComponent): no sections (## lines) found, skipped")
                    return
                }
                docs.append(imp.doc)
                notes += imp.warnings.map { "\(imp.doc.title): \($0)" }
            } catch {
                notes.append("\(url.lastPathComponent): couldn't read (\(error.localizedDescription))")
            }
        }
        func readSongsJS(_ url: URL) {
            switch SongLibrary.parse(contentsOf: url) {
            case .success(let songs): docs += songs.map { SongDoc($0, importedFrom: url.lastPathComponent) }
            case .failure: notes.append("\(url.lastPathComponent): not a songs.js the app can read, skipped")
            }
        }
        func isDir(_ url: URL) -> Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }

        for url in urls {
            // Files picked on iOS are only readable inside this scope (a no-op on the Mac).
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if isDir(url) {
                let lead = url.appendingPathComponent("lead.md")
                if fm.fileExists(atPath: lead.path) { readChart(lead); continue }
                let kids = ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }
                let leads = kids.filter(isDir).map { $0.appendingPathComponent("lead.md") }
                    .filter { fm.fileExists(atPath: $0.path) }
                leads.forEach(readChart)
                if leads.isEmpty {
                    let js = kids.filter { $0.pathExtension == "js" || $0.pathExtension == "json" }
                    js.forEach(readSongsJS)
                    if js.isEmpty { notes.append("\(url.lastPathComponent): no lead.md or songs.js inside") }
                }
            } else if ["js", "json"].contains(url.pathExtension.lowercased()) {
                readSongsJS(url)
            } else {
                readChart(url)
            }
        }
        return (docs, notes)
    }

    // MARK: coding

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
