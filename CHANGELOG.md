# Changelog

All notable changes to **RaceStudio 3 for macOS** (this community installer).

Versions are the upstream **AiM RaceStudio 3** release (e.g. `3.83.20`) plus a
downstream **packaging revision** — `-1`, `-2`, … — that increments each time we
rebuild or repackage the *same* upstream version (new installer features, fixes, or a
fresh notarized DMG). The suffix resets to `-1` when AiM ships a new RaceStudio 3
version, so the weekly auto-updater would cut `vX.Y.Z-1`. This is the Debian/RPM
`upstream-revision` convention. The bundled RaceStudio 3 is unmodified AiM software;
only this installer is versioned here.

Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [3.85.18-3] — 2026-12-02

- Same RaceStudio 3 (3.85.18) and Wine (11.21) as 3.85.18-2.
- **Safer removal.** Before the installer, reinstall or uninstall removes a folder, it checks the
  path. The path must include a RaceStudio 3 folder (`RaceStudio3`, `AiM`, `AIM_SPORT`, or a
  RaceStudio 3 app), and it is never your home folder or its Documents, Desktop, Downloads, Library
  or Applications folders. Uninstall checks every folder before it stops anything; if one is refused,
  nothing is removed and it says why.

## [3.85.18-2] — 2026-12-02

- Same RaceStudio 3 (3.85.18) and Wine (11.21) as 3.85.18-1.
- **Frees disk space.** Each update used to leave the previous RaceStudio 3 installer behind (about
  300 MB each), and installs from before the app carried its own engine kept an unused 684 MB copy.
  The app now moves both to the Trash when it opens (macOS 15 and later; older macOS leaves them in
  place), keeping only the installer for the current version. Empty the Trash to get the space
  back, or use Put Back if you want a file again. The cleanup only touches RaceStudio 3's own
  folder in Application Support. The
  app itself is about 195 MB smaller: it no longer ships Wine's GStreamer media framework, which
  RaceStudio 3 doesn't use. Lap-compare video and resource downloads were tested on this build.

## [3.85.18-1] — 2026-12-01

- **Updates the bundled RaceStudio 3 from 3.85.02 to 3.85.18** (AiM release of Nov 23rd, 2026).
  Per AiM's notes: RPM-sensor "Angular Velocity" and the "Shaft RPM" custom sensor now record the
  right value (they were off by 6x; after you transmit the configuration again, remove any math
  channel that corrected them), conditions ask
  for a new channel when theirs is disabled, a distance tool and scale bar on maps, and faster
  session import and startup.
- **Updates the Wine engine from 11.9 to 11.21.** This addresses RaceStudio 3 3.85 freezing on its
  splash screen (issues 87 and 89). Wine 11.9's crypto library faulted on every encrypted web
  response RaceStudio 3 read at startup, and each fault left an internal Wine lock one step further
  from free, so the next error report RaceStudio 3 wrote waited on that lock forever. Wine 11.21's
  crypto library does not take that path. 3.85.02 leaked the same lock but had not yet tripped over
  it.
- Wine 11.21 includes its own guard against the track-map drawing loop (issues 29 and 30), so the
  app no longer ships a patched GDI+ library for it.
- **Dash resource downloads install again** ("Error in download resources file"; tested on a Mac
  with RaceStudio 3 3.85.18). RaceStudio 3 3.85 unpacks downloaded resources into a private temporary folder, and Wine created that folder with
  no permissions at all, so the unpack failed every time. The app now ships a patched Wine security
  library that gives the folder to its owner, and the launcher clears out the empty folders the
  failed attempts left behind. Track updates unpack the same way but have not been tested.
- Not yet tested on the new engine: connecting to a dash over Wi-Fi and importing a SmartyCam SD
  card. Both worked on the previous engine; please report any trouble.

## [3.85.02-2] — 2026-11-19

- **Addresses RaceStudio 3 3.85 hanging at "Managing Web Controls"** on launch (issue 87). The
  hang happens when RaceStudio 3's built-in web view logs an error while it starts up. Under Wine
  that log call never returns. The app now starts RaceStudio 3 with that logging turned off.
- Stays on RaceStudio 3 3.85.02. RaceStudio 3 3.85.12 still hangs at startup under Wine, even with
  this fix, so it isn't shipped yet (issue 89).

## [3.84.08-2] — 2026-10-31

- **An installer saved as "… (1).exe" now works.** When the automatic download fails and the right
  installer is already in Downloads under a browser's duplicate name (Chrome's " (1)", Firefox's
  "(1)", Safari's "-1"), the app accepts it as long as its checksum matches the pinned build. The
  "Get the installer" dialog also has a Quit button, so you can close the app without a force quit
  (issue 43).
- **A reinstall keeps the RaceStudio 3 installer it already verified** instead of downloading the
  same 310 MB again. Older cached installers are still removed (issue 44).
- An installer the app remembered from outside its own folder is now copied in, so a later
  reinstall still finds it when the download fails (issue 82).

## [3.84.08-1] — 2026-10-30

- **Updates the bundled RaceStudio 3 from 3.84.04 to 3.84.08** (AiM release of Oct 21st, 2026).
  Per AiM's notes: a search bar in the ECU protocol and CAN Builder protocol windows, a "Dash Item"
  panel in Analysis, lower CPU use while moving the cursor on graphs, a fix for slow start-up with
  many configurations, a fix for configuration names in non-Latin characters, and Ethernet settings
  for the SmartyCam 4 GP Dual. The Wi-Fi bridge is unchanged.
- **The installer downloads RaceStudio 3 from AiM again.** Since about Oct 26th AiM's site has
  refused plain downloads, so a new install stopped and asked you to fetch the installer yourself.
  The installer now asks the way RaceStudio 3's own updater does, and the download works.
- Log handling edge cases around `run.log` (issues 56, 57 and 58). Addresses: when the log is past
  10 MB and moving it aside fails, the launchers now truncate it instead of letting it keep growing.
  Rotation is skipped while RaceStudio 3 is running, so a live session's output isn't stranded in
  `run.log.1`. Show Logs now lists `run.log.1` in the README when it exists but can't be copied.

## [3.84.04-2] — 2026-10-21

- **RaceStudio 3 started from a terminal no longer shows "To run this application, you must install
  .NET Core".** Wine passes the Mac environment through, and a Homebrew `DOTNET_ROOT` sent RS3's
  .NET Core helper (`aim_client/MessageHubPipe.exe`) to the Mac's .NET instead of the runtime in the
  prefix, which also broke AiM Cloud. The launcher, the generated `launch.sh` and the installer now
  clear `DOTNET_ROOT` before starting Wine. Opening RS3 from the Dock or Finder was never affected.
- A reinstall now stops with "Couldn't remove the old Wine install. Quit RaceStudio 3 and try
  again." when the old Wine or prefix can't be deleted, instead of carrying on over a half-removed
  install. The build also fails when it can't write an app's version info into its Info.plist.
  The rest of that cleanup (dead code, stale docs) changes nothing you'd see.
- Same RaceStudio 3 3.84.04 as 3.84.04-1. On one Mac with 20 configurations, 3.84.04 also no longer
  re-saves configurations on every launch the way 3.83.65 did under Wine, which is what made the
  Device Configurations view slow to open.

## [3.84.04-1] — 2026-10-18

- **Updates the bundled RaceStudio 3 from 3.83.65 to 3.84.04** (AiM release of Oct 8th, 2026).
  Per AiM's notes: SmartyCam 4 GPD support, a "Restore last state at power on" option for
  status variables and power outputs, a fix for GPS position accuracy being multiplied by 100
  in Analysis, a fix for a freeze when saving a custom protocol in a large library, and several
  fixes for configurations opened from older versions. The installer, WiFi bridge and launcher
  are unchanged from 3.83.65-1.
- The weekly updater first tagged this release `v3.84.4-1`, dropping the leading zero of AiM's
  `3.84.04`. That tag never produced a release (its build failed on a transient `hdiutil convert`
  error) and is retired. The updater now zero-pads the patch field, and a test fails when
  `pins.env` disagrees with its own installer filename.
- Adds the `/update-racestudio3` project skill for checking AiM's download page and releasing.

## [3.83.65-1] — 2026-10-06

- **Updates the bundled RaceStudio 3 from 3.83.50 to 3.83.65** (AiM release of Sep 30th, 2026).
  Per AiM's notes: HTTPS calls now validate the server's TLS certificate, WiFi devices on
  link-local addresses are accepted again on Ethernet, WiFi signal-strength icons use 5 levels,
  clearer warnings while connecting to a WiFi device, plus SafeIgnition, analysis and CAN2 keypad
  fixes. The installer, WiFi bridge and launcher are unchanged from 3.83.50-5.

## [3.83.50-5] — 2026-09-25

- **Addresses a stale "RaceStudio 3 — Running in Background" entry in the Dock after quitting
  RaceStudio 3.** On macOS 27 a quit can end RaceStudio 3 and `wineserver` while Wine's helper
  services (`services.exe`, `winedevice.exe`, `explorer.exe`) keep running as orphaned processes.
  Those orphans held the launcher's launch record open, so macOS kept showing the app as running.
  The launcher helper now waits for Wine instead of replacing itself with it, and clears any of its
  own leftover Wine processes once RaceStudio 3 has exited — first by asking a live `wineserver` to
  shut its clients down, then by killing any orphan whose command line is a Wine client and whose
  loaded files come from this app's own Wine, which also covers the case where `wineserver` is
  already gone. Verified on device with a forced quit: four live helper processes, none surviving.

## [3.83.50-4] — 2026-09-24

- **Addresses RaceStudio 3 freezing (grey, unresponsive window) every few minutes while analysing
  sessions** — two likely causes identified on a 3.83.50 install, both in the WiFi path (issue #40):
  - RaceStudio 3.83.39+ rewrote its WiFi manager and now calls `WlanSetInterface`, which Wine
    only stubs — every launch raised a Wine "unimplemented function" exception inside RS3's WiFi
    thread. The `wlanapi` patch now accepts that call on the synthetic interface and gives every
    other still-stubbed `wlanapi` export a real entry point that returns `ERROR_NOT_SUPPORTED`
    instead of raising — except the two EAP profile setters (`WlanSetProfileEapUserData`,
    `WlanSetProfileEapXmlUserData`), which stay Wine stubs; RaceStudio 3 does not use EAP.
  - The WiFi relay forwarded RS3's dash discovery to `10.0.0.1` even when the Mac was not on a
    dash /24, so a home router or hotspot at that address could answer and RS3 would chase a
    phantom dash. The relay now drops discovery and closes control connections unless an
    interface is on a dash subnet (`10/11/12.0.0.x`), re-checked on every packet.
- **The RaceStudio 3 log no longer grows forever.** Every launch appended to `run.log`, and one
  debugging session had pushed it to 234 MB. Past 10 MB it now moves to `run.log.1` at launch,
  so the previous session's log is still there after a crash. Show Logs collects both.
- **Menu bar and ⌘Q work again for launches through the app icon.** The macOS-27 helper-app
  launch (new in 3.83.50-3) registered the nested helper as the frontmost app; because it execs
  Wine immediately and draws nothing of its own, macOS showed its empty application menu (bold
  "RaceStudio 3" title, nothing in the dropdown) and ⌘Q did nothing. The helper is now a
  background app (`LSUIElement`), so Wine owns the menu bar and ⌘Q as before.

## [3.83.50-3] — 2026-09-24

**Addresses RaceStudio 3 freezing a few seconds after opening on macOS 27.** (`3.83.50-2` was a
fork's unsigned build and was never released here.)

- **RaceStudio 3 no longer freezes a few seconds after opening on macOS 27.** macOS 27 kills
  hidden helper processes that belong to an app that has just quit. The small launcher app quits
  once RS3's window is up, so macOS took down part of Wine with it and RS3 hung. RS3 now starts as
  its own app, so closing the launcher leaves it alone.

## [3.83.50-1] — 2026-08-31

**Updates RaceStudio 3 to 3.83.50.**

- **Double-clicking a `.zconf2` configuration export now imports it.** It used to fail with
  "Import: folder not found" — the importer only knew about session files and folders. A
  configuration is copied into your `cfgs/` folder (and the icons and masks it references into
  the data folder) without overwriting anything you already have; drop the same file twice and
  it says so instead of stacking a duplicate. Quit and reopen RaceStudio 3 to see it under
  Configurations. Unlike a session, a configuration needs no second Import inside RaceStudio 3.
- WiFi bridge now supports all three AiM dash gateway IPs (`10.0.0.1`, `11.0.0.1`, and
  `12.0.0.1`). The relay resolves the dash IP from the Mac's network state, and the `ws2_32`
  redirect covers all three dash subnets.

## [3.83.39-3] — 2026-08-03

**Fixes the satellite track map showing blank (white) in RaceStudio 3.**

- **The track-view map background now renders.** RaceStudio 3's embedded browser (Chromium 66)
  couldn't present its GPU-composited frames to the Wine window, so the map panel stayed white
  even though the tiles were loading. Launching with GPU compositing disabled — rasterization
  stays on — lets the frames through, and the map centers and pans normally. Fixes #37.

## [3.83.39-2] — 2026-08-02

**Installing a newer version of this app now actually updates RaceStudio 3.**

- **A newer DMG now replaces the RaceStudio 3 you already have.** Before this, it didn't. The
  installer remembered the file it downloaded the first time and never checked which version that
  file was, so it reinstalled the copy you already had. If you installed 3.83.39-1 over an older
  setup, you are still on the older RaceStudio 3. Open the app once and it offers to bring you up
  to date.
- **You get an update prompt instead of the first-run welcome.** It says the download is about
  350 MB and that your settings and telemetry are left alone. "Not Now" just opens RaceStudio 3.
- **Nothing ever puts RaceStudio 3 back to an older version.** If RaceStudio 3 updated itself past
  the version this app ships, it stays where it is.
- **"Show RaceStudio 3 Logs" now reports the version you are running.** It used to report the
  version this app expected rather than the one installed, which is how this went unnoticed. It
  shows both now, and flags a mismatch.
- **"Reinstall" reinstalls the current version**, not the one it had cached.
- **If you download the installer yourself, it gets checked first.** Whether you pick it in the
  dialog or leave it in your Downloads folder, it is used only if it is exactly the file this app
  expects.

## [3.83.39-1] — 2026-07-31

**Fixes a freeze when you clone or import a configuration, and updates RaceStudio 3 to 3.83.39.**

- **The Windows environment no longer has a `Z:` drive.** Wine points `Z:` at the root of your Mac
  and reports it as a hard disk. After you clone or import a configuration, RaceStudio 3 scans every
  hard disk it can find, and it follows folder aliases with no limit on depth. Plenty of Mac apps
  ship an alias that points back up their own folder tree, and once the scan walks into one it never
  walks back out. The path RS3 is building just keeps growing until it exceeds the length macOS
  permits. Every file operation then fails, RS3 retries, and the app stops responding with a CPU
  core pinned while `run.log` fills up with `wineserver: file_set_error() can't map error: File name
  too long`. The one that caught us was `/Applications/calibre.app`: it bundles a Qt helper app
  whose `Frameworks` alias points straight back at calibre's own `Frameworks` folder. New installs
  never get the drive, and existing ones lose it the next time you launch RaceStudio 3 or import
  data, so there's no need to reinstall. If you had deliberately pointed `Z:` at a specific folder,
  that mapping is left alone; only the one aimed at the root of your Mac is removed. Fixes #32.

  Nothing you can reach today goes away. Your home folders are already mounted in the Windows
  environment as `C:\users\<you>\Desktop`, `Documents`, `Downloads` and so on, and every external
  drive still gets its own letter, so exporting to the Mac and reading a SmartyCam card work the
  same as before. What you lose is browsing to system paths like `/usr` from RaceStudio 3's file
  picker, which isn't something you'd do with race data anyway.

- **RaceStudio 3 updated to 3.83.39** (from 3.83.26). AiM had also quietly replaced the 3.83.26
  installer at its original download URL with a different file, which broke our checksum check.
  Moving to 3.83.39 sorts that out too.

## [3.83.26-3] — 2026-07-21

**Fixes a track-map freeze (unbounded memory growth) in RaceStudio 3.**

- **GDI+ flatten-loop guard.** RS3's track-map view can draw a marker built from a degenerate
  (NaN/Infinity) ellipse coordinate. Native Windows GDI+ tolerates that input; Wine's
  `GdipFlattenPath` Bezier flattener (`flatten_bezier` in `dlls/gdiplus/graphicspath.c`) never
  converges on a non-finite control point — its "flat enough" checks are `<=` comparisons, which
  are always false against NaN — so it allocates subdivision nodes forever. RSS climbs roughly
  300 MB/s to tens of GB with one CPU core pegged, which reads as a freeze until the process is
  killed or the Mac runs out of memory. Fixed with a small patched `gdiplus.dll` (source patch,
  same one-module pipeline as the WiFi bridge's `ws2_32`/`wlanapi` DLLs): a non-finite control
  point is now treated as flat (straight line to the segment's existing endpoint, no
  subdivision), plus a hard cap on total subdivision nodes as a second line of defense.
  Fixes #29 and #30.

## [3.83.26-2] — 2026-06-23

**Ships a `.pkg` installer (with auto-launch) and fixes the uninstaller.**

- **Uninstaller now removes `/Applications/AiM`.** The generated `uninstall.sh` deferred the folder
  removal with `( sleep 2; rm -rf "$APPS" ) &`, but that detached subshell is reaped when the admin
  `do shell script` returns — so the AiM folder was left behind. Remove `$ROOT` and `$APPS`
  synchronously instead (the `--remove-data` logic and the aim-bridge `launchctl bootout` are
  preserved). Safe to delete the folder containing the running Uninstall app: the admin shell is a
  separate root process, and macOS keeps the launched applet running off its open executable.
- **New `.pkg` alongside the DMG.** `build-apps.sh` builds a component package
  (`RaceStudio3-<ver>-<rev>.pkg`, the four apps → `/Applications/AiM`) for MDM deployment
  (Mosyle/Jamf InstallApplication). A `postinstall` script auto-launches RaceStudio 3 in the console
  user's session on interactive installs (silent for unattended/MDM pushes). Signed with a Developer
  ID Installer cert + notarized when `DEVELOPER_ID_INSTALLER_CERT_P12` is configured; otherwise
  emitted unsigned (still MDM-deployable). `release-dmg.yml` imports the optional Installer cert and
  publishes the `.pkg` asset.

## [3.83.20-5-usb1] — 2026-06-17

**Experimental prerelease — USB device support (Wi-Fi/SD users don't need this).** First build that
can talk to AiM USB devices under Wine, aimed at the USB-only PDM (which has no Wi-Fi or SD-card
path). Not yet confirmed against real AiM hardware — please test and report back.

> **Install clean to test USB.** USB only activates on a freshly created Windows environment, so
> uninstall any existing RaceStudio 3 first (AiM ▸ Uninstall), then install this build. Upgrading
> in place will not enable USB. Wi-Fi and SD-card import are unchanged either way.

### Added
- **USB (WinUSB) support for AiM devices.** AiM USB devices are vendor-class WinUSB (e.g. the PDM).
  The bundled Wine shipped without libusb, so its USB bus driver was missing entirely. This build
  rebuilds Wine's `wineusb` bus driver against libusb (plus a bundled x86_64 libusb) so RaceStudio 3
  can enumerate and open AiM USB devices. Verified on the Mac side (Wine enumerates host USB through
  libusb); the final RaceStudio-3-to-device handshake is what this prerelease is testing.

## [3.83.20-4] — 2026-06-17

A Wi-Fi discovery fix found with the new diagnostics: AiM devices now appear over Wi-Fi
on dashes that reply from an ephemeral port.

### Fixed
- **Wi-Fi devices that replied from an ephemeral port were invisible.** The background helper
  accepted the dash's discovery reply only if it came from the exact port the Mac sent to
  (`36002`). Real AiM dashes answer from an *ephemeral* source port (e.g. `49861`), so every
  reply was silently dropped and RaceStudio 3 listed no connected device — even though the Mac
  was on the dash's Wi-Fi and the dash was answering. The helper now accepts any reply from the
  dash's IP regardless of source port (it still ignores other senders). First confirmed on a
  user's dash that the previous build, verified on an MXS, did not cover.
- **Diagnostics no longer mislabel a patched build as "STOCK".** The "Show RaceStudio 3 Logs"
  component check used `strings`, which ships with the Xcode Command Line Tools and is absent on
  a typical user's Mac — so it silently reported every Wi-Fi/menu component as un-patched. It now
  reads the binaries with `grep`, which is always present, so the report is accurate.

## [3.83.20-3] — 2026-06-16

Native macOS app-menu items, a smoother launch, and a Wi-Fi first-launch fix.

### Added
- **Native menu items in RaceStudio 3's own menu bar.** Opening the bold **RaceStudio 3**
  menu (top-left, while RS3 is running) now shows **Import RaceStudio 3 Data…**,
  **Uninstall RaceStudio 3…**, and **Show Logs…** above a ⌘Q **Quit** — each launches the
  matching app, so the controls are reachable without hunting in the AiM folder. Built by
  compiling a small patch into Wine's macOS driver and swapping that one module in.
- **"Show RaceStudio 3 Logs" app.** One click gathers the current logs (run/install logs,
  the Wi-Fi bridge log, and a system-info summary) into a dated folder on your Desktop and
  opens it in Finder — handy for sending diagnostics to support. Also reachable as the
  **Show Logs…** menu item above.

### Fixed
- **Wi-Fi setup prompt now actually appears on first launch.** The launcher probed the
  background-helper state with `aim-bridge-ctl status`, but that tool exits non-zero for
  every not-yet-enabled state (`notFound`, `requiresApproval`) and AppleScript's
  `do shell script` treats *any* non-zero exit as an error — so the launcher silently
  bailed before showing the "Set Up Wi-Fi" dialog. The helper was never registered, and
  Wi-Fi found no connected devices. The status/register probes now tolerate the non-zero
  exit, so the setup flow (and its Login Items follow-up) is reachable. SD-card / USB
  import was unaffected.
- **Launch no longer looks like a crash.** The Dock icon used to appear, vanish for a few
  seconds, then reappear with the window. It now stays continuously visible until the
  RaceStudio 3 window is up. (The ~3-4s startup itself is RaceStudio 3's own graphics
  initialization and is unchanged.)

### Changed
- The ⌘Q Quit shortcut and the new menu items are now a single from-source Wine driver
  patch; the previous post-build binary patcher is retired.
- **"Show RaceStudio 3 Logs" diagnostics** now capture the whole Wi-Fi picture so a single log
  bundle pinpoints any connection problem: the bridge-helper state (with a fix hint when it's
  not enabled), whether the patched Wi-Fi DLLs are active in both the app bundle and the Wine
  prefix (plus a bundle check of the menu driver), and the live network context — Wi-Fi SSID,
  the Mac's IP, and the route / reachability to the dash. The background helper and the patched
  `ws2_32`/`wlanapi` now log each step of dash discovery (helper relay traffic + the in-Wine
  redirect), so it's clear whether RS3 is sending, the dash is reachable, and the dash is replying.

## [3.83.20-2] — 2026-06-13

First release to ship the Wi-Fi fix, plus several features that had merged since the
initial release but were never cut into a build.

### Added
- **Wi-Fi to AiM devices on macOS 15 (Sequoia) and 26 (Tahoe).** The OS "Local Network"
  privacy gate silently dropped RaceStudio 3's LAN traffic to the dash under Wine — the
  device never appeared. The app now keeps RS3 on loopback (gate-exempt) and relays to the
  real dash through a small root background helper, registered on first launch (one-time
  "Allow in the Background"). Verified end-to-end on a real AiM **MXS** dash.
- **SmartyCam / SD-card import** confirmed working under Wine — insert the card *before*
  opening RaceStudio 3 (or quit and reopen with it in), and video + data import normally.
- **Native Mac keyboard shortcuts** inside RaceStudio 3 — ⌘ acts as Ctrl for the common
  shortcuts (copy/paste/etc.).
- **⌘Q quits** RaceStudio 3 the standard Mac way.

### Fixed
- **Lap-compare video renders at the correct size.** Earlier the second compare video
  shrank to a small box in the corner. RS3's embedded libVLC was falling to GPU video
  outputs that don't work under Wine on Apple Silicon (wined3d can't create a D3D11
  device); the launcher now forces VLC's software (`wingdi`) output, which sizes correctly.
- **Uninstaller** now fully removes the engine, the `/Applications/AiM` apps, the real data
  directory (only with `--remove-data`), and tears down the root Wi-Fi helper.

### Known limitations
- The lap-compare video is software-rendered, so it looks a little soft. Sharp GPU video
  isn't currently possible under Wine on Apple Silicon — the investigation and a real-fix
  plan are in `docs/plans/2026-06-13-sharp-video-vout.md`.
- Connecting AiM devices over **USB** is not supported under Wine. Use Wi-Fi or SD-card
  import.

## [3.83.20-1] — 2026-06-03

Initial public release.

### Added
- **One-click, notarized `.dmg` installer.** Drag RaceStudio 3 to Applications, open once,
  and it sets up a pinned modern Wine + RaceStudio 3 with a live progress bar — no Windows,
  no Parallels, no CrossOver.
- **Standalone Import and Uninstall apps**, shipped beside the main app in
  `/Applications/AiM` (reachable from Finder, Spotlight, Launchpad).
- **Safe data handling** — telemetry lives in `Documents/AIM_SPORT`, relocated with
  copy-if-absent + atomic symlink (never clobbers existing data); iCloud-Documents-sync
  aware so the live database can't be moved off the Mac.
- **Wine app-menu rebranded** to "RaceStudio 3" (not "Wine").
- **Weekly auto-update** that detects a newer AiM RaceStudio 3 release and cuts a new build.
- Versioned DMG filename (`RaceStudio3-<version>.dmg`).
