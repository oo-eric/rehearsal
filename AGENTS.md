# OO Rehearsal: agent instructions

The starting point for any agent working in this repo. Read it first, then the README
for the directory you're working in: `README.md` (the app, songs, modes, linked
screens) and `native/README.md` (build, install, architecture, gotchas). Those READMEs
are the canonical detail. This file covers how to work here and where the project is
heading.

## What this is

A native SwiftUI app for Mac, iPad and iPhone (macOS 12+ / iOS 15+). It shows a song's
current section, chord bars and lyric line big enough to read across a rehearsal room,
with a tempo timeline, click, chord/bass playback, and nearby devices linked over
MultipeerConnectivity so every screen stays on the same bar. Swift is the only
version: the old browser app (`app/`) was retired on 2026-12-03 and lives only in git
history. Don't revive it or port features back to it.

It was built for the band OWNER/OPERATORS. The repo is a **git submodule** of the band
repo (`../`, at `rehearsal/`), and `build.py` reads charts from `../songs/<slug>/lead.md`.
For band context (who's who, the songs, the voice), see `../AGENTS.md` and
`../songs/README.md`. You rarely need it for app work.

## Direction: a public release

The goal is a version anyone can download. Today a song exists only if someone runs
`build.py` on a `lead.md` in a private repo, which a public user can't do.

**Decided (2026-12-03):**

- **Audience:** bands like OWNER/OPERATORS, on Apple devices only. CloudKit is the sync
  backend (no server of our own, no accounts beyond iCloud). The web version is retired.
- **Minimum OS stays macOS 12 / iOS 15**, so the band's iPad 5th gen keeps working. No
  SwiftData, no `@Observable`, no `CKSyncEngine`, and no iOS 16+ SwiftUI (`NavigationStack`,
  `NavigationSplitView`, `Grid`, the `Layout` protocol). Use `NavigationView`,
  `ObservableObject`, and plain `CKDatabase` operations. Check availability before
  reaching for any API.
- **All creating and editing happens in the app,** by touch on iPad/iPhone and with the
  same views plus a keyboard on Mac. Nobody should need a text file, a terminal or
  `build.py`. The app's own per-song files are the stored format.
- **lead.md stays as an import** (and `songs.js`, which is what the band has today),
  at least for now. It isn't the stored or edited format.

Planned work, roughly in order (not built yet):

1. **Song store + lead.md import. Done** (`SongStore.swift`, `LeadSheet.swift`,
   `Tests/StoreTests.swift`). Once a song is in the app, the app is its source: a
   `songs.js` import never overwrites a song edited or deleted in the app
   (`ImportPolicy.keepEdits`). The Import button in the song list (⌘I on Mac) uses
   `.keepEditsRestoreDeleted`: edits are still kept, deleted songs come back
   (decided 2026-12-04: no import replaces an in-app edit). `.replace` exists but
   nothing calls it. Code: `SongStore.readImports`, `Rehearsal.importFiles`.
2. **Song editor. Done** (`SongEditor.swift` model, `EditorView.swift` screen,
   `Tests/EditorTests.swift`): new/edit/delete from the song list or ⌘N/⌘E, sections
   as cards, tap a bar for the chord pad, split bars, rows with lyric lines and cues,
   repeat/move sections, time signature, undo, bar numbers computed on save. While it's
   open, `Rehearsal.key`/`fire` ignore input and both platforms' key capture passes
   keys through to text fields. Also: Duplicate (an unsaved "(copy)", refused over
   unsaved changes), a Tap button by the tempo (`TapTempo` in `Clock.swift`, shared
   with the stage's `T`), and Import. Not built yet: PDF export for printing.
3. **Sync within a band.** First the in-room path over the existing Multipeer link
   (exchange song revisions on connect), then a CloudKit shared zone per band for
   edits made away from rehearsal. Merge rule: per-song revision, tombstones for
   deletes, newer wins, and concurrent edits keep both copies.
4. **Mac App Store.** Groundwork done 2026-12-04: the Mac app shares the iOS bundle ID
   (one listing, universal purchase), and `macOS/container-migration.plist` and
   `macOS/AppStore.entitlements` are in place (details in `native/README.md` → Mac App Store
   prep). Never run a sandboxed build on the band computer outside a planned switch: the
   migration *moves* its songs into the container. macOS is on the App Store Connect
   record and `./testflight.sh mac` uploads (first build 2026-12-04). Remaining: checking
   MIDI in the sandbox, and the store listing.
5. **Band pairing + encryption.** `PeerLink` currently accepts _any_ nearby device with
   encryption off ("anything nearby is the band"). That has to change before song data
   travels between devices: a band ID/secret (join by QR or code) and
   `encryptionPreference: .required`.

## Git and GitHub: always as `oo-eric`

- Commits are authored `oo-eric <eric@owneroperators.online>` (set in this repo's
  git config). Don't change it or commit as another identity.
- `origin` is `git@github-owneroperators:oo-eric/rehearsal.git`. That SSH host alias
  uses oo-eric's key. Push over it; don't swap in an https or plain `github.com` URL.
- The `gh` CLI on Eric's machine is logged into more than one account, and the active
  one **isn't `oo-eric`**, so plain `gh` calls can act as the wrong account (or fail
  with "Could not resolve to a Repository" on a private repo). Pass oo-eric's
  token per command, and don't switch the global active account:

  ```bash
  GH_TOKEN=$(gh auth token --user oo-eric) gh pr create ...
  ```

- `main` is the default branch. Branch for multi-commit work; small doc fixes can go
  straight to `main` when Eric asks for a push.
- After pushing, the band repo's submodule pointer is stale until someone commits it
  there (`cd .. && git add rehearsal`). That's a separate repo with its own
  instructions. Mention it rather than doing it unasked.

## Private by design: never commit songs

**This repo is public** (since 2026-12-04): anything committed is published, and stays
in the history even after it's deleted. Lyrics and played parts of unreleased songs stay out of git. `charts/songs.js` (generated)
and `midi/` are gitignored. Don't un-ignore them, force-add them, paste chart lyrics
into tests, docs or commit messages, or publish them anywhere. `charts/songs.example.js`
(a demo 12-bar blues) is the only song that belongs in the repo. Test fixtures use
made-up charts.

After rebuilding `songs.js`, Eric also keeps a copy in iCloud at
`OWNER OPERATORS/rehearsal` for the band devices.

## Build and test

From `native/`. Details and install steps are in `native/README.md`.

```bash
./Tests/run.sh      # command-line tests (Command Line Tools only). Run before committing Swift.
./build.sh          # Mac app, universal (Intel slice required: the band computer is an Intel Mac)
./build.sh ios      # iPad compile check
./build-cli.sh      # Mac app without Xcode
./testflight.sh     # iPad/iPhone build to TestFlight, from the last commit (never ships songs.js)
./testflight.sh mac # same for the Mac: sandboxed .pkg (moves the songs on first launch; see native/README.md)
python3 ../build.py --check   # chart warnings only
```

`project.yml` is the source of truth; the `.xcodeproj` is generated (`xcodegen`) and
gitignored. Read the gotchas in `native/README.md` before touching build scripts,
`@State`, the scene lifecycle, or `PeerLink`. Each one cost a real debugging session.

## License

MIT (`LICENSE`, copyright Rack and Pinecone LLC): open source, and the app can be sold
on the App Store. Keep it that way: **don't add GPL/LGPL/AGPL code or dependencies**
(the App Store's terms conflict with them). MIT, BSD, Apache-2.0 and similar are fine.

## Working agreements

- **Update the README for any behavior you change.** Keys, modes, file locations and
  device support are documented for the band, not just for agents.
- **Keep the old link working.** The sync message JSON is shared with older app
  builds (the WKWebView wrapper) that may still be on band devices. Change it deliberately, with a version bump in `PeerLink.protocolVersion`.
- **Test on the oldest target.** macOS 12 and iPadOS 15/16 APIs only, unless the
  minimum OS changes (an open question above). Check availability before using a new API.
- **Prefer editing existing files over adding new ones.** When a file grows long, split
  it into a folder with its own README instead of appending.
- Pre-existing uncommitted changes are Eric's. Leave unrelated edits alone.
