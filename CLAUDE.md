# aim-racestudio3-mac — project notes for agents

Free one-click macOS (Apple Silicon) installer for AiM RaceStudio 3 (Wine-backed, notarized DMG).
**Read `codemaps/*.md` first** — architecture, the bash engine, and the build/release pipeline live there.
This file is constraints, conventions, and hard-won gotchas only.

## Conventions

- **Releases**: tag `v<RS3 version>-<pkg rev>` (e.g. `v3.83.20-2`) on `main` — Debian/RPM-style
  `upstream-revision`. The tag triggers `release-dmg.yml` → build + notarize + publish. The upstream
  version is `RS3_PINNED_VER`; the packaging revision is `RS3_PKG_REV` (both in `pins.env`). Asset is
  `RaceStudio3-<version>-<rev>.dmg`; `CFBundleShortVersionString` = upstream version (clean, what users
  see), `CFBundleVersion` = `<version>.<rev>`. Bump `RS3_PKG_REV` by hand when re-releasing the same
  upstream version; it resets to `1` on an upstream bump (`check-rs3-update.sh --apply` does this and
  tags `v<newver>-1`). Keep `CHANGELOG.md` in sync (one `## [<ver>-<rev>]` entry per release).
- **Updating RS3**: don't hand-edit version pins. `weekly-rs3-update.yml` (Mon 12:00 UTC) detects a
  newer AiM release and auto-bumps `pins.env` + tags + releases. To do it manually, run
  `installer/build/check-rs3-update.sh --apply` then tag.
- **The DMG build is macOS-only** (osacompile/codesign/hdiutil/notarytool). It does NOT run on
  Ubicloud/Linux. `release-dmg.yml` and the weekly *check* both use `macos-15` (the check moved off
  Ubicloud because AiM's Cloudflare blocks that IP; see the AiM gotcha below).
- **A local `build-apps.sh` run is signed but NOT notarized** (no notary creds locally). Notarized
  artifacts only come from CI (ASC key in secrets) or by setting `NOTARY_PROFILE`/`NOTARY_KEY…`.
- **CodeRabbit findings**: use the `cr-check` skill (or `~/.claude/scripts/cr-check.sh`), never raw
  `gh api` comment parsing. Follow the bot-review loop: green CI **and** `reviewDecision == APPROVED` before merge.
- **End-of-session learnings** for this Rush repo: `session-learnings-rush` skill (PR to the shared KB).

## Hard rules (don't break)

- **Data safety** (`lib/data.sh::data_relocate_safe`): copy-if-absent + atomic symlink swap, fully
  re-entrant. Never make it overwrite an existing user file or `rm -rf` the data dir. The user's data wins.
- **App-menu name** comes from `CFBundleName` patched into each Wine unix-loader's embedded
  `__info_plist` at build time (`patch-wine-appname.py`), NOT argv[0]. Keep step 1c before signing.
- **macOS gotchas**: BSD `stat -f` (not `-c`); Unix socket paths ≤104 chars; writing `/Applications`
  needs admin (engine falls back to `~/Applications/AiM`).

## Don't retry (ruled out, with reasons)

- **NSStatusItem menu-bar helper** (removed): invisible under Bartender / Tahoe. Abandoned.
- **Custom items in Wine's macOS app menu** — **SUPERSEDED (achieved, PR #14).** `winemac.drv`
  builds the menu in compiled Cocoa with no config hook, so it *does* require rebuilding from source —
  but that's just ONE module (`winemac.so`), not all of Wine. We patch `dlls/winemac.drv/cocoa_app.m`
  (`installer/wine-patch/winemac-native-menu.patch`) to add Import / Uninstall / Show Logs items + fold
  in ⌘Q, build the single x86_64 module (`build-winemac-so.sh`, under Rosetta to match the osx64
  bundle), and swap it in (`build-apps.sh` step 1d). The old "not worth it" framing assumed a full
  Wine rebuild. Build-verified; on-device acceptance is the final gate.
- **Cmd-Q to quit RS3**: the native app-menu Quit (`terminate:`) **does reliably quit RS3** — verified
  on device 2026-06-07 (⌘⌥Q quit a running RS3). The old "RS3 ignores `WM_QUERYENDSESSION`" worry
  applies to *forwarding a keystroke into the app*, NOT the AppKit menu item, which terminates the Wine
  process directly. We bind it to the Mac-standard ⌘Q in the `winemac.so` source patch (a
  `setKeyEquivalentModifierMask:` change folded into `winemac-native-menu.patch`; was the
  `patch-wine-cmdq.py` post-build binary edit before PR #14, now retired) — no Accessibility grant
  needed (the menu owns ⌘Q; no global keystroke intercept). `wineserver -k` is still the hard kill
  used by the Uninstall app.
- **Trusting `lsappinfo`/`localizedName`** for the menu name (filename-derived, not the menu title).
- **Patching `CFBundleExecutable` to fix the Dock name** ("wine"): doesn't work — macOS derives the
  Dock/process name from the real on-disk loader filename, not the plist. Worse, a `CFBundleExecutable`
  that doesn't match the actual binary breaks LaunchServices icon resolution → blank Dock icon.
  `patch-wine-appname.py` patches `CFBundleName` only. Verified 2026-06-02. Dock "wine" is accepted (like Cmd-Q).
- **`DYLD_INSERT_LIBRARIES` to interpose Wine's sockets** (for the WiFi loopback redirect): doesn't
  fire — DYLD insert is **not honored for Rosetta-translated x86_64 processes** (macOS 26.4.1), and the
  Wine unix-loader is x86_64-under-Rosetta. Proven 2026-06-07 via `installer/bridge/test/interpose_rewrite.c`
  (loads into native arm64, never into `arch -x86_64`; independent of signing/hardened-runtime). The
  WiFi redirect (Phase 2) uses a Wine **source patch** instead. See `docs/plans/2026-06-05-wifi-loopback-bridge.md`.
- **win32 `ws2_32` proxy/hook DLL** (to redirect RS3's sockets without rebuilding Wine): no clean
  injection — **Wine doesn't implement `AppInit_DLLs`** (its `user32.dll` has no AppInit code at all),
  and a same-named forwarder `ws2_32.dll` can't reach the builtin (name collision). Verified 2026-06-07
  via `installer/bridge/test/appinit_probe.c`. The Phase 2 redirect is the Wine **source patch**.

## Gotchas

- **`~/AIM_SPORT` vs `~/Documents/AIM_SPORT`**: on an iCloud-Documents-synced Mac the installer
  deliberately uses `~/AIM_SPORT` (non-synced) so iCloud "Optimize Storage" can't move the live DB.
  This is expected, not a bug (`preflight.sh::icloud_documents_synced`).
- **In-app RS3 updater (msiexec)**: Wine has `msiexec`+`msi.dll` so it launches and likely installs,
  but in-place update while RS3 runs hits locked-file replacement (no Wine reboot) — untested/unreliable.
  Prefer the pin-bump + rebuild path.
- **PIL fallback fonts lack glyphs** like `▸` (renders as tofu in the DMG background) — use ASCII.
- **Tests**: `bash installer/test/run-all.sh` before committing engine changes;
  `bash installer/bridge/run-bridge-tests.sh` before committing WiFi-bridge changes.
- **WiFi bridge (macOS 15+ Local Network gate) — WORKS, verified on real MXS dash + macOS 26
  (2026-06-11).** The gate drops the Wine guest's LAN traffic to the dash. The fix needs FOUR
  pieces (all load-bearing; each prior one is necessary-but-insufficient — don't drop any):
  1. **`wlanapi.dll` patch** (`wine-patch/wlanapi-synth-iface.patch`) — Wine's `wlanapi` reports
     zero Wi-Fi interfaces, so RS3 never starts discovery. Present ONE synthetic *connected*
     interface (`WlanEnumInterfaces` + `WlanQueryInterface(current_connection)`). **And never let
     `wlanapi` raise into RS3**: 3.83.39+ calls `WlanSetInterface` (accepted) and may reach other
     exports — every former `@ stub` now returns `ERROR_NOT_SUPPORTED` instead of Wine's stub
     exception, EXCEPT `WlanSetProfileEapUserData`/`WlanSetProfileEapXmlUserData` (by-value
     `EAP_METHOD_TYPE`, inexpressible in the `.spec`; RS3 does no EAP), which still raise. The
     stub exception unwound RS3's Wi-Fi thread on every launch and matched a grey-freeze-every-
     10-minutes report on 3.83.50 (2026-09-05, issue #40).
  2. **`ws2_32.dll` outbound redirect** (`wine-patch/ws2_32-localnet.patch`) — RS3 addresses
     aim-ka discovery to **`0.0.0.0:36002`** under Wine (NOT `10.0.0.255`/gateway). Redirect the
     dash subnets `10.0.0.0/24`, `11.0.0.0/24`, and `12.0.0.0/24` plus `0.0.0.0:36002` →
     `127.0.0.1`, remap port `36002`→`36003`.
  3. **`ws2_32.dll` inbound source-rewrite** — the relay replies from `127.0.0.1:36003`; RS3
     ignores replies not from the dash, so rewrite the recv source back to `10.0.0.1:36002`.
  4. **root `SMAppService` daemon `aim-bridge`** — listens `127.0.0.1:36003`(UDP)/`:2000`(TCP),
     relays to `dash:36002`/`:2000` (registered by `aim-bridge-ctl`; one-time Login Items approval).
     It relays **only while an interface is on a dash /24** (10/11/12.0.0.x) — otherwise UDP is
     dropped and TCP closed, because `10.0.0.1` over the default route is a home router/hotspot
     that RS3 would "discover" as a phantom dash and stall on (seen 2026-09-05).
  Both DLLs built in CI by `wine-patch/build-wine-dlls.sh`, swapped by `build-apps.sh` step 1e.
  Wine loads PE builtins from the BUNDLE `lib/wine/`, not the prefix — the launcher refreshes the
  prefix copies of BOTH DLLs on upgrade (Wine only seeds them at prefix-creation). Full detail:
  memory `wifi-bridge-COMPLETE`, `docs/plans/2026-06-05-wifi-loopback-bridge.md`, `installer/bridge/README.md`.
- **Lap-compare video = embedded libVLC 3.0.9.2; ship the `wingdi` vout.** RS3 plays compare/
  SmartyCam video through embedded libVLC. Under Wine on Apple Silicon, `wined3d` can't make a
  D3D11 device (so VLC's `direct3d11` vout never opens), the `direct3d9` vout shrinks the 2nd
  compare video on a shared fake device, and the OpenGL vout corrupts the frame. Only `wingdi`
  (GDI) renders correctly at the right size (software-scaled → soft, accepted). The launcher
  hygiene (`RaceStudio3.applescript` + generated `bin/launch.sh`) disables the GPU vout plugins
  (`libdirect3d11/d3d9/gl/glwin32/wgl_plugin.dll`) in the prefix so VLC falls to wingdi —
  idempotent, re-applies after an RS3 in-app update. Sharp-GPU-video is NOT a config fix (libVLC
  ignores `vlcrc`, takes no options; the d3d11 vout bails upstream of D3D needing dcomp, so DXVK
  AND DXMT can't help). Full detail + the real-fix plan: memory `rs3-video-is-libvlc`,
  `docs/plans/2026-06-13-sharp-video-vout.md`.
- **SmartyCam SD-card import WORKS; card SWAP needs an RS3 restart (accepted, not fixable).**
  RS3 reads a SmartyCam 3 card under Wine with no code changes — insert it before launch (startup
  scan) OR while running (Wine's mountmgr broadcasts `DBT_DEVICEARRIVAL`; RS3's `MyDeviceChange`
  rescans). The one limitation: pull card A, insert card B → RS3 still shows A. Root cause is
  inside RS3's closed binary — it caches the card **by drive letter** (`L:`), ignores
  `DBT_DEVICEREMOVECOMPLETE`, and dedups a same-letter re-insert. Wine is blameless: its `send_notify`
  (`dlls/mountmgr.sys/device.c`) broadcasts BOTH arrival and removal, Windows-identical
  (`flags=DBTF_MEDIA`), and RS3 receives both (verified 2026-06-13). Not cleanly fixable: a userspace
  process can't inject the broadcast (only the mountmgr driver host can), and the only Wine lever
  (assign a fresh letter per card) is invasive + leaky. **Don't re-litigate.** Full detail: memory
  `smartycam-sd-import-works`.
- **Configurations live on disk; sessions live in the database.** PR #47 established that RS3 only
  shows telemetry it imported itself (parsed + registered in `database/data.xrd`), so a dropped
  `.xrk`/`.drk` can only be staged and the user pointed at RS3's own Import. That does **not**
  generalise: `data.xrd` has no configurations table, and RS3 lists whatever `cfgs/<cfg_*>` folders
  it finds. So a `.zconf2` really can be imported by copying — `import_config_archive`
  (`lib/data.sh`) unpacks it into `cfgs/` with RS3's own `_NN` collision suffix and merges the
  archive's `to_copy_in_app_root_folder/user/` payload (overlay icons and masks) into the data
  root. The configuration appears after RS3 restarts. RS3's own importer leaves the unpacked
  `to_copy_in_app_root_NN` folders behind in `cfgs/`; ours doesn't.
- **RS3 must never run as a child of the launcher applet (macOS 27).** An app's child GUI processes
  are its LaunchServices "subordinates". When the applet quits, loginwindow asks Background Task
  Management, gets "not allowed to run in background", and force-quits the hidden subordinates
  (`applicationDeath: ... is not allowed by BTM so terminating its subordinates`). explorer.exe is
  one of them. Its death takes wineserver down, and RS3's window stays up frozen with no server
  (every Wine fd `->(none)`, orphaned `winedevice.exe` that `wineserver -k` can't reach). Started
  with macOS 27.0; diagnosed 2026-09-23. The fix: `launchRS3` runs the hygiene, then `open`s the
  nested helper `Contents/Helpers/RaceStudio 3.app`, which execs `rs3-engine.sh` → Wine. Launched
  that way, Wine is its own app in its own coalition. **Ruled out, don't retry:**
  `responsibility_spawnattrs_setdisclaim` (the kill keys on the coalition, not responsibility);
  a stay-open applet that hides its Dock tile (BTM kills a non-foreground, never-visible app and its
  subordinates about 30 s later, even with Automatic Termination disabled);
  `NSSupportsAutomaticTermination=false` (unrelated to this kill). Read the verdicts with
  `log show --predicate 'process=="loginwindow" AND eventMessage CONTAINS "BTM"' --info`.
- **The prefix must NOT have a `z:` drive.** Wine's default `z: -> /` hands RS3 the whole Mac as a
  fixed disk, and RS3 recursively walks every fixed drive after a config clone/import with no depth
  cap. Any directory-symlink cycle out there traps it forever: the path grows past macOS `PATH_MAX`
  (1024), every syscall then returns `ENAMETOOLONG`, and since Wine maps that errno in neither
  `server/file.c::file_set_error()` nor ntdll's `errno_to_status()`, RS3 only ever sees
  `STATUS_UNSUCCESSFUL` and retries. Symptom: RS3 hangs and `run.log` fills with `wineserver:
  file_set_error() can't map error: File name too long`. Diagnosed 2026-07-31 (issue #32) on
  `/Applications/calibre.app`, whose `QtWebEngineCore.framework` helper app symlinks back up to
  `calibre.app/Contents/Frameworks`. `drop_host_root_drive` (`lib/wine.sh`) deletes the link at
  prefix creation, on every launch, and on import. It only removes a `z:` that resolves to `/`, so a
  deliberate mapping survives. The per-launch repeat is what migrates an already-installed prefix
  without a reinstall — **not** because `wineboot` recreates the link: `programs/wineboot/wineboot.c`
  in Wine 11.9 contains no drive-symlink code at all (checked 2026-07-31, after a reviewer claimed
  otherwise). `mountmgr` is what creates dosdevices entries for volumes it discovers at runtime.
  **Ruled out, don't retry:** typing the drive `"z:"="network"` in `Software\Wine\Drives` (RS3 walks
  it anyway — verified on device), and narrowing `z:` to some host subtree (every host-wide mount
  point reintroduces a cycle: `/Volumes` holds `Macintosh HD -> /`, and `~/Movies`/`~/Pictures` hold
  iMovie libraries whose `.fcpcache` links loop back). Nothing is lost by removing it: home folders
  are already `C:\users\<user>\{Desktop,Documents,Downloads,…}` and external volumes get their own
  letters, so host export still works. `collect-logs.sh` reports the drive's presence.
- **Slow Device Configurations view = RS3 3.83.65's config re-save loop, fixed in 3.84.04.** The view
  waits on a launch-time job that re-saves configs, about 6 s per MXS config under Wine. On 3.83.65
  under Wine it re-saved 12 of 20 configs on every launch (Windows: once, then never). On 3.84.04 it
  re-saved one config on the first two launches, then 0 of 20, and launch CPU fell from 30-42 s to
  about 14 s. What 3.83.65 checks was never found and isn't worth chasing (issue #67). Measure it by
  counting `cfgs/` files newer than a launch marker across **two** launches: one launch can't tell a
  one-time catch-up from a loop. **Ruled out, don't retry:** `options-rs3.txt` dev markers (it loops
  with a 2-line file), timezone, the `.aimcfg` version history, file mtimes vs `LastModDate`, AES
  speed, and wineserver `realpath()` (real per-open cost, 2.3x on open+close, but about 10% of total
  CPU). Separately, the dev marker `WUProts-02 = WebTestPath` fetches ECU protocol indexes from AiM's
  beta folder, where 7 of 12 files 404, and RS3 saves the 404 page as the index: keep it out of real
  installs.
- **RS3 3.85 froze at startup on Wine 11.9; Wine 11.21 fixes it (issue 89).** Symptom: the splash
  stops ("Managing Web Controls" on 3.85.02/.12, "Managing OEMs" on 3.85.18) at 0% CPU, and
  `WINEDEBUG=err+sync` shows `vectored_handlers_section` blocked by thread 0000. Cause: 11.9's
  `bcrypt.dll` decrypts TLS through a gnutls unix call, and each call (one per record, about 1500 at
  startup from RS3's `InternetCheckConnectionW` to aim-sportline.com) faulted inside ntdll with no TEB
  in GS. The fault aborts `RtlEnterCriticalSection` after its `LockCount` increment, so the lock
  ends with `LockCount` 1501 and no owner, and the next exception (any `OutputDebugStringA`) waits
  forever. 3.85.02 on 11.9 leaked to 7504 too; it just hadn't raised an exception yet. Wine 11.11
  made bcrypt PE-only ("bcrypt: Get rid of the unixlib", SymCrypt), so 11.21 never makes the call.
  Read the lock with winedbg `x /10x 0x6ffffffd9168` on 11.9 (healthy: `ffffffff` at the third
  word; the address moves with the ntdll build). `--log-severity=disable` (PR #88) stays on: it only
  avoided one exception. **Ruled out, don't retry:** our patched DLLs (pristine Gcenx 11.9 hung the
  same), inline hooks by RS3 (export bytes matched disk), and the HWBKPT hunk in `handle_syscall_trap`.
  To get stacks from a hung RS3, write `attach 0x<pid>` / `bt all` to a file in `drive_c` and run
  `wine winedbg --file 'C:\file'` (the prefix has no `z:`).
- **RS3 3.85 resource downloads failed until sechost was patched.** Symptom: "Error in download
  resources file", and RS3's own log (`AIM_SPORT/RaceStudio3/logs/zu_*_AiM_RS3.log`) shows
  `Overlay resources: extraction failed for '…/temp/<device>/<n>/<device>.zres'` while
  `temp/overlay/` (and `tracks_updates/Tracks/` for track updates) fills with empty `.aim-extract-*`
  dirs of mode `d---------`, 64 per attempt for overlays. The
  download itself is fine. RS3 creates each extract dir with SDDL `D:P(A;;FA;;;OW)`
  (`AiMRS3-64-ReleaseU.exe` +0x1518a9b), and Wine's `server/file.c::sd_to_mode` matches ACEs only
  against Everyone, the token and the owner, never OWNER RIGHTS (S-1-3-4), so the dir gets mode 000
  and `CreateDirectoryW` fails with access denied. Present on 11.9 and 11.21, not fixed upstream as
  of 2026-12-01. Fix: `sechost-owner-rights.patch` maps an `OW` ACE trustee to the token user's SID
  during SDDL parsing (build step 1e2); the launcher's hygiene removes the empty leftovers. **Ruled
  out, don't retry:** a patched `wineserver` (it must match the staging bundle's client protocol, 971
  vs 972 from a vanilla build), and GENERIC_ALL mapping (`(A;;GA;;;<user>)` works).
- **A Mac `DOTNET_ROOT` breaks RS3's .NET Core helper.** Wine passes the Mac environment through, and
  `aim_client/MessageHubPipe.exe` (.NET Core 3.1 apphost) checks `DOTNET_ROOT` before the prefix's
  own runtime in `C:\Program Files\dotnet`. A Homebrew value points it at macOS binaries, so it shows
  "install .NET Core" and AiM Cloud fails. Only launches from a shell carry it (launchd has none).
  All three Wine entry points unset `DOTNET_ROOT` and `DOTNET_ROOT_X64` (PR #68); keep that in any new
  one, and unset it by hand when running RS3 from a terminal.
- **AiM's site answers 403 unless the request looks like RS3's WebUpdater.** Since about 2026-10-26
  `www.aim-sportline.com` sits behind a Cloudflare check. It lets a request through only with
  HTTP/1.1 **and** RS3's WinINet user agent (`AIM_HTTP_UA` in `pins.env`). Either one alone still
  gets 403, and curl defaults to HTTP/2. Every AiM fetch goes through `lib/net.sh::set_curl_opts`
  (or adds `--http1.1 -A "$AIM_HTTP_UA"` itself, as `check-rs3-update.sh` does). The IP counts too:
  a home Mac and GitHub's macos-15 runner get 200, the Ubicloud runner gets 403 with the right
  shape (2026-10-30). To re-capture the shape if AiM changes it, run RS3 for about a minute with
  `WINEDEBUG=+wininet` and grep the log for `create_request`. RS3's web updater reads its release
  index from `/aim-software-betas/elenco-release.htm` (cached in the prefix under
  `AIM_SPORT/RaceStudio3/web_updates/`). **Ruled out, don't retry:** spoofing a browser user agent
  over HTTP/2, a headless browser (it gets the JavaScript challenge), and mirroring the installer.
