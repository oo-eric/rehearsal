# native/: the Mac + iPad + iPhone app

The rehearsal display, in Swift: SwiftUI for the screen, AVAudioEngine for the click,
chords and bass, CoreMIDI for pedals, MultipeerConnectivity for linked screens. One
codebase (`Shared/`) builds for macOS 12+ and iOS 15+.

## Which devices

Set by what current Xcode (27) can still target:

- **Mac: macOS 12 Monterey or newer**, Intel or Apple silicon (universal binary).
  Monterey runs on Intel Macs from about 2015 on: MacBook Pro / Air early 2015+,
  iMac late 2015+, Mac mini late 2014+, Mac Pro late 2013+.
- **iPad: iPadOS 15 or newer**: iPad Air 2+, iPad mini 4+, iPad 5th gen+, any iPad Pro.
  iPhone works too.

Older than that needs an older Xcode.
**Tested** (Swift build) on macOS 27 (Apple silicon) and the iOS 27 iPhone and iPad
simulators, and run on an iPhone 17 Pro (iOS 27) and the band's iPad 5th gen (iPadOS
16.7, the oldest iPad it supports). Not yet run on the band computer.

## Build

```bash
python3 ../build.py     # songs.js from the charts (gets bundled into the app)
./build.sh              # Mac app -> ../dist/OO-Rehearsal-mac.zip
./build.sh ios          # iPad compile check
./build-cli.sh          # Mac app with Command Line Tools only (no Xcode)
./Tests/run.sh          # command-line tests: chords, synth, timeline, linked screens
```

Needs Xcode and `xcodegen` (`brew install xcodegen`), except `build-cli.sh` and the
tests, which need only Command Line Tools. `project.yml` is the source;
the `.xcodeproj` is generated and gitignored. To work in Xcode: `xcodegen`, then
open `OORehearsal.xcodeproj`.

## Install

**Mac (band computer):** copy `OO-Rehearsal-mac.zip` over, unzip, drag
**OO Rehearsal** to Applications. It's ad-hoc signed, not notarized, so the first launch
is right-click > **Open** > Open. (On newer macOS: try to open it once, then System
Settings > Privacy & Security > **Open Anyway**.) After that it opens normally.

**iPad:** plug it into the Mac, open the project in Xcode, choose the
`OORehearsal-iOS` scheme and the iPad, press Run. With the paid developer team in
`project.yml` the install lasts a year. For bandmates' iPads, use TestFlight (below):
no cable, and updates arrive on their own.

**TestFlight:** `./testflight.sh` archives and uploads the iPad/iPhone app;
`./testflight.sh mac` does the Mac app. Processing takes 5-15 minutes, then the build shows
up in App Store Connect > TestFlight. Mac builds install through the TestFlight app on the Mac.

- It builds from `git archive HEAD`, not the working tree, so **commit first**. That
  also means `charts/songs.js` and `midi/` (gitignored) never ship: anyone with the
  build gets the demo song only. The band brings its songs in with **Import** (the
  iCloud copy of `songs.js` works).
- Signing is manual, using the local **Apple Distribution** cert and the "OO Rehearsal
  AppStore" profile named in `ExportOptions-AppStore.plist`. The upload goes through
  the App Store Connect API key in `~/.appstoreconnect/` (`config.json` plus
  `private_keys/`). The key's role is App Manager, which can't use Xcode's cloud
  signing. The cert and profile both **expire 2027-08-23**. After that, make new ones
  and update the profile UUID in the plist.
- App record: "OO Rehearsal", Apple ID 6843009491, SKU `oo-rehearsal-ios`, bundle ID
  `online.owneroperators.rehearsal`. The build number is a
  timestamp, and the version is `MARKETING_VERSION` in `project.yml`.
- `ITSAppUsesNonExemptEncryption` is `false`: the only encryption is Apple's own
  (Multipeer), which is exempt, so TestFlight skips the export-compliance question.
- **Mac:** the archive is signed with `macOS/AppStore.entitlements` (sandboxed), and the
  script refuses to upload one that isn't sandboxed or lacks `container-migration.plist`.
  Export uses `ExportOptions-MacAppStore.plist`: the "OO Rehearsal Mac AppStore" profile
  (expires 2027-08-23) for the app, and the **Mac Installer Distribution** cert (keychain:
  "3rd Party Mac Developer Installer", expires 2027-12-04) for the `.pkg`. **A TestFlight
  or App Store install on the band computer is sandboxed, so its first launch moves the
  songs into the container** (see Mac App Store prep). Plan that switch; don't stumble into it.

**Old iPads (iPadOS 15-16, e.g. the band's iPad 5th gen):** Xcode 27 can't install to
anything below iOS 17. The iPad doesn't appear as a destination at all, and `devicectl`
calls its pairing "unsupported". The app itself is fine there (it targets iOS 15), so
install around Xcode with libimobiledevice over USB:

```bash
brew install libimobiledevice ideviceinstaller   # once
idevice_id -l                                    # the iPad's UDID (40 hex digits on old iPads)
```

1. **First time per iPad:** plug it in, unlock, tap **Trust**. Register the UDID with
   the team at developer.apple.com > Certificates, IDs & Profiles > **Devices**.
2. **Build for any iOS device, signed:**
   ```bash
   xcodebuild -project OORehearsal.xcodeproj -scheme OORehearsal-iOS -configuration Release \
     -destination 'generic/platform=iOS' -derivedDataPath build/generic \
     -allowProvisioningUpdates build
   ```
   Check the new iPad is in the signing profile:
   `security cms -D -i "build/generic/Build/Products/Release-iphoneos/OO Rehearsal.app/embedded.mobileprovision" | grep <UDID>`.
   If it isn't, Xcode reused a cached profile from before the iPad was registered.
   Move that profile out of `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`
   (match the `UUID` in the embedded profile) and build again; Xcode downloads a
   current one that lists every registered device.
3. **Install:**
   `ideviceinstaller -u <UDID> install "build/generic/Build/Products/Release-iphoneos/OO Rehearsal.app"`
4. **First time only, Developer Mode** (iPadOS 16 won't open a development build
   without it): `idevicedevmodectl -u <UDID> reveal` makes the switch appear, then on
   the iPad go to Settings > Privacy & Security > **Developer Mode**, turn it on, let it
   restart, and confirm **Turn On**.

Every app update means the cable and steps 2-3 again; Wi-Fi install doesn't work on
these. Chart-only changes don't need any of this: drop a new `songs.js` in (see below).

## Updating songs without rebuilding

- **Mac:** View > **Show Songs Folder**, drop in a new `songs.js`, then View > Reload Songs (⌘R).
- **iPad:** Files app > On My iPad > **OO Rehearsal**, drop in `songs.js`, relaunch the app.

A `songs.js` there wins over the one built into the app. Either way it's *imported*
into the app's song library (only songs whose chart changed are rewritten, and songs
edited or deleted in the app are left alone). The pedal-setup panel (K) says what the
import did. The library lives in `Song Library/` (Mac: inside the songs folder; iOS: the
app's private Application Support, not shown in Files), one `<id>.json` per song.

The song list's **Import** button (⌘I on Mac) is the other way in: pick a `lead.md`
(or any `.md` chart), a `songs.js`, a song's folder, or a folder of song folders. That
import matches songs by slug and, like the launch import, never replaces a song edited
in the app (the song list names the ones it kept), but it does bring back songs deleted
in the app. Chart warnings go to the K panel. On iPad, pick the
song's folder rather than its `lead.md` if it has a `meta.md`: the file picker only
lets the app read what you picked.

## Mac App Store prep (sandbox)

Not shipped yet, but the groundwork is in:

- **One bundle ID for Mac and iOS:** `online.owneroperators.rehearsal` (the Mac app was
  `….rehearsal.mac` until 2026-12-04). That gives one App Store listing, universal purchase
  and, later, one CloudKit container. A bundle ID can't change once an app ships.
- **Settings follow the rename.** On first launch, `Rehearsal.Saved` copies the old
  `….rehearsal.mac` preferences (last song, sounds, per-song tempos) to the new ID. It's a
  copy; the old file stays.
- **`macOS/container-migration.plist`** ships in every Mac build. It only does something in
  a *sandboxed* build: on first launch, macOS **moves** `~/Library/Application Support/OO
  Rehearsal/` (songs.js drop-in, `midi/`, the Song Library) and both preference files into
  the app's container (`~/Library/Containers/online.owneroperators.rehearsal/`). Without
  it, the store version would open on the demo song. Tested 2026-12-04 with a copy under
  a throwaway bundle ID and fake data.
- **`macOS/AppStore.entitlements`:** the sandbox plus network (linked screens, network
  MIDI) and read access to files the user picks (Import). `SANDBOX=1 ./build-cli.sh` signs
  with it.

**Don't run a sandboxed build on the band computer by accident.** The migration is a one-time
*move*: afterwards an ordinary (unsandboxed) build finds an empty library. Test sandboxing on
another Mac, or under a different bundle ID as the 2026-12-04 test did.

Done since: macOS is on the App Store Connect record (one listing with iOS), and
`./testflight.sh mac` archives and uploads (first Mac build 2026-12-04). Still to do:
checking MIDI pedals inside the sandbox, and the store listing itself.

## Played parts (MIDI)

Drop a bass part at `rehearsal/midi/<song slug>-bass.mid` (e.g. `digital-love-glitch-bass.mid`)
and rebuild: with Bass on (`N`), that song plays the part instead of the generated root
notes. Everything else stays as it was: Chords still plays its patch on top, and the click is unchanged.

- Any DAW export works: one track or many, any channel. Notes sound an octave below how they are written, as Logic's bass instruments play them (`MidiPart.transpose`).
- It follows the beat, not the clock: practice tempos, loops and the speed trainer all
  carry the part with them.
- The file can start with a lead-in (a DAW's bar 1 before the chart begins). The app
  finds it by trying whole-bar shifts until the bass notes land on the chart's chord
  roots. Press `K` to see what it found ("1-bar lead-in skipped, 111/111 chord changes on
  the root"). A low score means the part and the chart disagree, which usually means the chart is wrong.
- `midi/` is gitignored like `songs.js`: unreleased parts stay off GitHub. To update a
  device without rebuilding, put the file in a `midi` folder inside its songs folder.

## Touch (iPad with no keyboard)

Tap the right ⅔ of the screen for the next line, left ⅓ for the previous one (one line
at a time, in page mode too). Swipe left for the next screenful, right to go back a
screenful: in page mode that's a page turn, and it measures tempo like the pedal does.
The header's controls are outlined buttons with icons, and nothing else up there takes a
tap:

- **♫ Song title ▾**: the song list (`S` on the Mac).
- **Sliders · key · bpm**: the tempo & sound panel (`B`).
- **▶ / ■**: start/stop tempo mode (`P`). It fills orange while playing (yellow with a
  loop on). The beat dots and the mode label next to it are status, not buttons.
- **Link**: take this screen solo or rejoin (`L`). The icon is green when linked.

On narrow screens (under 700pt, i.e. a phone held upright) the header takes two rows:
song and ▶ on top, tempo, link, beat dots and mode underneath. Button text never goes
below 13pt on iPhone/iPad (`Theme.minControlText`). On the Mac each button also shows
its key. Tap outside a panel to close it.

## How it fits together

```text
MIDIInput (CoreMIDI) --bytes-------> Rehearsal.midi  \
iOS KeyInput / Mac key monitor ----> Rehearsal.key    > Action -> Rehearsal.fire
taps on the page area -------------> Rehearsal.pointer/
PeerLink (Multipeer) <--JSON--> Sync <--snapshots--> Rehearsal
Rehearsal --beats, ~150 ms ahead--> Synth (AVAudioEngine)
Rehearsal --@Published--> StageView / Panels (SwiftUI)
```

- `Shared/Rehearsal.swift`: the model. Navigation, page mode, the beat timeline (a run
  = fromBar + t0 + bpm + count-in + loop; every beat follows from it), tempo/loop/speed
  trainer, sounds, the song picker and setup panel state, linked-screen snapshots.
- `Shared/StageView.swift`, `Shared/Panels.swift`, `Shared/Theme.swift`: the screen.
  Sizes are fractions of the screen (vh/vw, like the CSS was), so one layout reads on a
  TV, an iPad and a phone.
- `Shared/Synth.swift`: `SynthCore` renders the click, the four chord patches and the
  bass from a fixed pool of voices, sample by sample; `Synth` puts it on AVAudioEngine.
  Each buffer records when it will be heard (host time + output latency), and beats
  are scheduled in `HostClock` ms, so a beat lands on its sample.
- `Shared/ChordTheory.swift`: chord symbol -> notes. `Tests/chords-ref.json` pins it to
  the old JS parser's answers for every chord in the charts.
- `Shared/Sync.swift`: clock offsets (NTP-style pings) and message plumbing.
  `Shared/PeerLink.swift`: MultipeerConnectivity session that carries the JSON. Needs
  `NSLocalNetworkUsageDescription` + `NSBonjourServices` (`_oo-rehearsal._tcp/_udp`) in
  `project.yml`, or discovery silently finds nobody.
- `Shared/Config.swift`: key, pedal and MIDI bindings; count-in, chord volume.
- `Shared/Song.swift`: the chart model (sections -> rows -> bars, flattened for
  navigation) and `SongLibrary`, which loads the library and imports `songs.js` into it.
- `Shared/SongStore.swift`: `SongDoc` (a song as stored: chart + id, revision, last
  edited by, tombstone) and `SongStore` (the folder of `<id>.json` files; save, delete,
  and imports that never overwrite an in-app edit).
- `Shared/SongEditor.swift`: the song editor's model (a draft `SongDoc`, the selected
  bar, chord-pad logic, undo, save rules). `Shared/EditorView.swift` draws it full
  screen in place of the stage. While it's open, `RehearsalApplication.capturing`
  (iOS) and the Mac key monitor let keys through to its text fields.
- `Shared/LeadSheet.swift`: lead.md -> `SongDoc`, ported rule for rule from
  `build.py`. `Tests/StoreTests.swift` checks it against `build.py`'s output for every
  real chart when the band repo's `songs/` is there.
- `Shared/AppCore.swift`: builds the pieces and wires them together.
- `iOS/AppDelegate.swift`: scene lifecycle, full screen, idle timer off, audio session
  `.playback` (so the silent switch doesn't mute the click).
- `iOS/KeyInput.swift` + `iOS/main.swift`: a `UIApplication` subclass that catches every
  hardware key (Bluetooth page-turner pedals, keyboards) app-wide.
- `macOS/AppDelegate.swift`: window, menus, key monitor, display-sleep assertion.
- Debug builds only: the Mac app takes test commands over a distributed notification
  (`oo.rehearsal.test`: `key:`, `tap:`, `snap:<png>`, `size:`, `audio:`), and the iOS
  app takes `-ooKeys "Enter,],p"` at launch, so a script can drive it and screenshot it.

Gotcha: on the 27 SDKs SwiftUI's `@State` is a macro whose compiler plugin ships only
with full Xcode, so `build-cli.sh` (Command Line Tools) can't compile it. Use
`@StateObject` / `@ObservedObject` instead.

Gotcha: `xcodebuild` with no `-destination` builds **only this Mac's architecture**
even with `ARCHS = arm64 x86_64`. `build.sh` passes `generic/platform=macOS` and
fails if the Intel slice is missing. Don't "simplify" that away.

Note: MultipeerConnectivity is marked deprecated in the macOS/iOS 27 SDKs ("use Network
framework"). It still builds and runs, and it's the only option that works the same back
to Monterey / iPadOS 15. If it ever stops working, rewrite `PeerLink.swift` on
`NWListener` + `NWBrowser` (Bonjour, `includePeerToPeer`) behind the same
`PeerTransport` protocol. `Sync` won't change.

Gotcha: iOS 27 kills apps at launch that haven't adopted the UIScene lifecycle
(`UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption` in the crash log).
iOS 26 doesn't, so an iPad on 26 can look fine while every iPhone on 27 crashes. The
window lives in `SceneDelegate`; keep `UIApplicationSceneManifest` in `project.yml`.
