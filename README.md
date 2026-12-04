# OO Rehearsal

**Chords, lyrics, and where-are-we-in-the-song, big enough to read from behind the drums.**

OO Rehearsal is a Mac, iPad and iPhone app for bands that rehearse. Put it on a TV and
it shows the section you're in, the bars and chords for the current line, and the lyrics
under them, sized to read across the room. Nobody squints at a music stand, and nobody
has to ask "wait, is this the second chorus?" (It is. Probably.)

It was built by and for the band OWNER/OPERATORS, and it's free and open source.

- **Follows the band.** Step through a song a line at a time with a key, a tap, a
  presentation clicker or a foot pedal.
- **Or keeps time for you.** Press `P` for a count-in, then the chart walks itself bar by
  bar at the song's tempo, with a click, chords and bass to play along with.
- **Practice tools.** Slow it down, loop a section or a single line, and let the speed
  trainer creep back up to full tempo.
- **Linked screens.** Every copy nearby follows along: same song, same line, same beat.
  No router or internet needed.
- **Write songs right in the app.** Tap a bar, tap a chord. No files, no formats, no
  homework.

Runs on **macOS 12+** (Intel or Apple silicon) and **iOS / iPadOS 15+**, so the 2015
iMac and the iPad 5th gen in the closet are both invited.

## Getting it running

There's no App Store build yet, so for now you build it yourself:

```bash
git clone https://github.com/oo-eric/rehearsal.git
cd rehearsal/native
./build-cli.sh      # the Mac app, with nothing but Command Line Tools -> ../dist/OO-Rehearsal-mac.zip
./Tests/run.sh      # the test suite, if you enjoy watching "ok" scroll by
```

With full Xcode and `xcodegen` installed, `./build.sh` builds the Mac app and
`./build.sh ios` builds for iPad and iPhone. Getting it onto an iPad (old ones
included) is covered in [`native/README.md`](native/README.md#install).

A fresh build opens on a demo song, a 12-bar blues, so there's something on screen.
Then make your own.

## Making a song

Open the song list (tap the song name at the top, or press `S`) and tap
**+ New song**, or **Edit** next to any song. On a Mac it's ⌘N and ⌘E.

1. Give it a **title, key, tempo and time signature**. Not sure of the tempo? Hit
   **Tap** along with the band, three times or more.
2. **Tap a bar** and the chord pad opens. Build a chord from a root, ♯ or ♭, a quality
   (m, 7, maj7, sus4...) and `/` for a bass note, or just type it. `F#m7(9,11)` is fine.
3. Every chord you've used shows up as a **one-tap pick** that also hops to the next
   bar. Most songs live on four or five chords, so a row of four bars is four taps.
4. **Type the lyrics** under each row. **+ Row** copies the last row's chords, since rows
   usually repeat. A section's `•••` menu has **Repeat**: same chords, blank lyrics, next
   number. Verse 1 becomes Verse 2 in one tap.
5. **Save.** The stage opens right where you were editing.

☞ Bar numbers are counted for you. Undo and redo cover every change, and Cancel and
Delete both ask twice, so go ahead and poke around.

☞ Trying a new arrangement? **Duplicate** makes a copy to mess with, and the
original stays put.

☞ A chord the app can't play gets a red outline. It still shows exactly as you typed
it; it just won't make a sound.

Each song is saved as its own file on the device.

## At rehearsal

### Keys

| Key                          | Does                                                         |
| ---------------------------- | ------------------------------------------------------------ |
| `→` `↓` Space Enter PageDown | next line                                                    |
| `←` `↑` Backspace PageUp     | back a line                                                  |
| `]` `[` (or Shift + arrow)   | next / previous section                                      |
| Home or `R`                  | back to bar 1                                                |
| `S` or Esc                   | song list                                                    |
| `P`                          | play / stop at the song's tempo                              |
| `C` · `H` · `N`              | click · chords · bass, on or off                             |
| `E`                          | click quarters or eighths                                    |
| `J`                          | chord sound: pad, keys, organ, pluck                         |
| `+` `-` · `.` `,` · `0`      | tempo ±1 · ±5 bpm · back to the chart's tempo                |
| `T`                          | tap tempo                                                    |
| `O`                          | loop this section                                            |
| `B`                          | tempo & practice panel                                       |
| `G`                          | page mode                                                    |
| `L`                          | go solo / rejoin linked screens                              |
| `K`                          | pedal setup: shows what any key, pedal or MIDI message sends |
| `F`                          | full screen (Mac)                                            |

On a touch screen, tap the right two-thirds of the stage for the next line and the
left third to go back, and swipe for a whole page. The buttons along the top do the
rest.

### Pedals and clickers

Most Bluetooth page-turner pedals (AirTurn, PageFlip, iRig BlueTurn and the generic
ones) pretend to be a keyboard and send arrow keys or PageUp/PageDown, which already
work. Pair it and step on it. Presentation clickers work the same way.

Got one that sends something stranger? Press `K`, step on it, and the panel shows what
it sent. Add that to `native/Shared/Config.swift`. MIDI footswitches work too, over USB,
Bluetooth MIDI or the network, with their rules in the same file. (They're untested,
because we don't own one yet. Same goes for the pedal. It's on the list.)

### Playing along

`P` counts in one bar, then walks the chart bar by bar. The click is placed on an exact
audio sample, not a timer, so it doesn't drift. `B` opens the practice panel:

- ±1 or ±5 bpm, 50–100% speed, and tap tempo
- loop a section or a single line
- a **speed trainer** that adds a few bpm every time the loop comes around, until
  you're back at full tempo

Tempo changes made mid-song wait for the next downbeat, so the groove doesn't stumble.
Each device remembers its own tempo for each song.

For sound, `C` is the click. `E` (or **Eighths** in the practice panel) adds a softer,
higher tick on every "and". In half-time sections the eighths follow the feel and click
quarters instead: 1 and 3 as beats, 2 and 4 as the soft tick. Mark a whole section with
`_(half-time feel)_` at the end of its heading, or just some rows with a `(half-time)`
cue at the end of the row. (Any section name, section note or row cue saying "half
time", "half-time" or "halftime" counts, so charts edited in the app work too.) The
setting is remembered on each device.

`H` plays the chart's chords in one of four patches: Pad, Keys, Organ, or Pluck, which
strums every beat. `N` adds a bass note on each chord's root, alone or under the chords.
It's a guide to play over, not a backing track.

### Page mode (`G`)

One pedal press turns a whole screenful instead of one line, and the lines light up on
their own in between. The tempo comes from how long you took over the last page, so it
follows what the band is actually playing, not what the chart says.

The page never turns by itself: if the band drags, the highlight waits on the last
line. Back goes to the top of the current page first, then to the page before, so a
fumbled press costs you one tap instead of your place.

### Linked screens

Every copy of the app nearby links up on its own, over Wi-Fi, peer-to-peer Wi-Fi or
Bluetooth, and follows whoever touched something last: song, line, play/stop, jumps and
tempo. Sounds stay per device. The header shows **Linked · 3**, and `L` takes one screen
solo (press it again to rejoin and lead). Say yes when it asks for Local Network
permission.

Clocks are synced between devices so everyone's click lands together: within ±3 ms in
the simulated test. Real-room numbers are still to come.

**Heads up:** right now _any_ copy of the app nearby joins, and the link isn't
encrypted. It only carries positions (which song, which line, the tempo), never the
lyrics or chords. That's fine in your rehearsal space, but at a venue where another
band runs it too, their screens would follow yours. Band pairing and encryption are
next on the roadmap.

## Bringing in charts you already have

If you already keep charts as text, the app can import them. Here's the format:

```text
# Night Drive
128 bpm / Dm

## Verse 1 — bars 1-8
| Dm //// | Dm //// | Bb //// | G7 //// |
Headlights on the overpass
| Dm //// | Bb // C // | Gm //// | A7 //// |
second line of the verse
```

`##` starts a section (the bar range is optional). A note in brackets at the end of the
heading, like `## Chorus — bars 9-16 _(half-time feel)_`, becomes a section note. A row
runs between `|` bars, with one `/` per beat, and the lines under it are its lyrics.
`empty` or `N.C.` means no chord, and a `(cue)` cell adds a note. A `meta.md` next to
the chart can supply the tempo and key.

Open the song list and tap **Import** (⌘I on a Mac). Pick a chart, a song's folder,
or a whole folder of song folders (`<song>/lead.md`, each with an optional
`meta.md`). A `songs.js` works too. Songs are matched by name: new ones are added and
older imports updated, but **a song you've edited in the app is never replaced.** (One
you deleted comes back, since you just picked it.) The song list says what was added,
updated and kept, and `K` shows any chart warnings.

☞ On iPad, pick the song's folder rather than the `lead.md` inside it. The file
picker only lets the app read what you picked, so a `meta.md` sitting next to it
would go unread.

Got a whole repo of charts? `build.py` turns a folder of `<song>/lead.md` charts into
one `charts/songs.js`, and checks them while it's at it:

```bash
python3 build.py --songs ~/my-charts   # writes charts/songs.js and prints chart warnings
python3 build.py --check               # just the warnings
```

The app reads `songs.js` at every launch, either the copy built into the app or one
you drop into its songs folder (Mac: View > Show Songs Folder, then ⌘R; iPad: the Files
app > On My iPad > OO Rehearsal, then relaunch). It follows the same rules, except a
song you deleted in the app stays deleted.

☞ Got a recorded bass part? Save it as `midi/<song>-bass.mid` and the bass plays that
instead of root notes. See [`native/README.md`](native/README.md#played-parts-midi).

Your charts never live in this repo: `charts/songs.js` and `midi/` are gitignored, so
your unreleased lyrics stay yours. (OWNER/OPERATORS keeps its charts in a separate band
repo that includes this one as a submodule, so `build.py` with no arguments reads
`../songs`.)

## Under the hood

SwiftUI draws the screen, AVAudioEngine makes the sound, CoreMIDI listens for pedals,
and MultipeerConnectivity links the screens. It's one codebase for Mac, iPad and
iPhone.

```text
build.py         lead.md charts -> charts/songs.js
charts/          songs.js (generated, gitignored) and the demo song
native/
  Shared/        the app: Rehearsal (the brain), StageView (the screen), Synth,
                 Sync + PeerLink (linked screens), SongStore + SongEditor (songs)
  Tests/         command-line tests, no Xcode needed: ./Tests/run.sh
  iOS/ macOS/    the platform shells
```

More detail lives in [`native/README.md`](native/README.md) (building, installing, how
the pieces fit, and the gotchas that each cost an evening) and in
[`AGENTS.md`](AGENTS.md) (for AI coding agents, and the curious).

## Roadmap

- Band pairing and encryption for linked screens
- Songs that sync across a band's devices: in the room first, then over iCloud
- PDF export for printing
- Setlists
- Per-instrument views (bass notes, drum cues)
- Following along with a recording

## Privacy

OO Rehearsal collects nothing: no accounts, analytics or servers. Details, including exactly
what linked screens share with nearby devices, are in [`PRIVACY.md`](PRIVACY.md).

## License

MIT, copyright Rack and Pinecone LLC. Use it, change it, even sell it; just keep the
notice. The license covers the code. Your songs are yours.
