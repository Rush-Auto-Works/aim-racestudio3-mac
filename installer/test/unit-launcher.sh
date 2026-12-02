#!/bin/bash
# unit-launcher.sh — make-launcher (standalone) writes correct, sandboxed launcher scripts.
_T_NAME="unit-launcher"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$HERE/../src"
SBX="$(mktemp -d "${TMPDIR:-/tmp}/rs3launch.XXXXXX")"
trap 'rm -rf "$SBX" 2>/dev/null || true' EXIT

P=0; F=0
ok(){ P=$((P+1)); echo "  ok   $1"; }; bad(){ F=$((F+1)); echo "  FAIL $1" >&2; }

# Run make-launcher in standalone CLI mode, fully sandboxed (no real ~/Applications touched).
RS3_APP_SUPPORT="$SBX/app-support" RS3_APPS_DIR="$SBX/Applications" RS3_DATA_DIR="$SBX/Documents/AIM_SPORT" \
  bash "$SRC_DIR/installer-core.sh" make-launcher >/dev/null 2>&1

LS="$SBX/app-support/bin/launch.sh"
US="$SBX/app-support/bin/uninstall.sh"
CMD="$SBX/Applications/RaceStudio 3.command"

[ -f "$LS" ] && ok "launch.sh written" || bad "launch.sh missing"
[ -x "$LS" ] && ok "launch.sh executable" || bad "launch.sh not executable"
[ -f "$US" ] && ok "uninstall.sh written" || bad "uninstall.sh missing"
[ -f "$CMD" ] && ok ".command fallback created" || bad ".command missing"

# launch.sh must reference the sandboxed install root and the RS3 exe, and never ~/.wine
grep -q "$SBX/app-support" "$LS" && ok "launch.sh points at install root" || bad "launch.sh wrong root"
grep -q 'AiMRS3-64-ReleaseU.exe' "$LS" && ok "launch.sh runs the RS3 exe" || bad "launch.sh missing exe"
# Issue #37: without --disable-gpu-compositing the CEF web-maps track background renders white
# under Wine. Both the applet and the generated launch.sh MUST carry the flag on the actual launch
# command line (same line as the exe) — assert each separately so they can't drift apart.
grep -qE 'AiMRS3-64-ReleaseU\.exe.*--disable-gpu-compositing' "$LS" \
  && ok "launch.sh disables GPU compositing (web maps)" || bad "launch.sh missing --disable-gpu-compositing"
grep -qE 'AiMRS3-64-ReleaseU\.exe.*--disable-gpu-compositing' "$SRC_DIR/rs3-engine.sh" \
  && ok "engine helper disables GPU compositing (web maps)" || bad "engine helper missing --disable-gpu-compositing"
# Issue #87: RS3 3.85 deadlocks at "Managing Web Controls" when CEF logs an error during
# CefInitialize (OutputDebugStringA -> Wine's exception dispatch never returns). With CEF logging
# off it never takes that path. Both launch paths must carry the switch.
grep -qE 'AiMRS3-64-ReleaseU\.exe.*--log-severity=disable' "$LS" \
  && ok "launch.sh turns CEF logging off (#87)" || bad "launch.sh missing --log-severity=disable"
grep -qE 'AiMRS3-64-ReleaseU\.exe.*--log-severity=disable' "$SRC_DIR/rs3-engine.sh" \
  && ok "engine helper turns CEF logging off (#87)" || bad "engine helper missing --log-severity=disable"

# macOS 27: the applet must NOT start Wine as its own child. LaunchServices counts Wine's hidden
# processes as the applet's subordinates and, when the applet quits, kills them (BTM "not allowed
# in background") -> explorer.exe dies, wineserver with it, RS3 freezes. The applet hands off to the
# nested helper app via `open`, so Wine gets its own LaunchServices app and coalition.
AS="$SRC_DIR/RaceStudio3.applescript"
grep -qF '/usr/bin/open ' "$AS" && grep -qF 'Contents/Helpers/RaceStudio 3.app' "$AS" \
  && ok "applet launches RS3 via open on the helper app" || bad "applet does not open the helper app"
! grep -qE 'nohup .*wine|nohup arch' "$AS" \
  && ok "applet never runs wine as its own child" || bad "applet still nohups wine"

# The helper ships LSUIElement: it execs Wine immediately and has no UI of its own. Without it
# the macOS-27 helper launch showed a bold-but-empty app menu and dead ⌘Q (live A/B on a
# disposable prefix, 2026-09-24: LSUIElement on the helper restored both). Assert the literal
# XML bool in the build script's Info.plist heredoc, not just the word, so a comment match
# cannot pass this test.
grep -q '<key>LSUIElement</key><true/>' "$SRC_DIR/../build/build-apps.sh" \
  && ok "helper Info.plist sets LSUIElement" || bad "helper Info.plist missing LSUIElement"

# The helper's executable must compile with the CI toolchain (macos-15 runs this suite). Only the
# tagged release build compiled it before, so a Swift error surfaced at release time, not on the PR.
if command -v swiftc >/dev/null 2>&1; then
  swiftc -O -target arm64-apple-macos12.0 -o "$SBX/rs3-engine" "$SRC_DIR/rs3-engine.swift" >/dev/null 2>&1 \
    && ok "rs3-engine.swift compiles" || bad "rs3-engine.swift does not compile"
else
  echo "  skip rs3-engine compile check (no swiftc)"
fi

# Run the engine script inside a fake bundle layout with a stub `wine` that records its argv. It must
# find the OUTER app's Resources/wine and exec it (not background it) with the RS3 exe + flag.
if /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; then
  OUTER="$SBX/Fake.app/Contents"; HRES="$OUTER/Helpers/RaceStudio 3.app/Contents/Resources"
  mkdir -p "$HRES" "$OUTER/Resources/wine/bin" "$SBX/home"
  cp "$SRC_DIR/rs3-engine.sh" "$HRES/rs3-engine.sh"
  printf '#!/bin/bash\nprintf "%%s\\n" "$WINEPREFIX" "$@" > "%s/argv"\necho "${DOTNET_ROOT-unset} ${DOTNET_ROOT_X64-unset}" > "%s/dotnet-env"\n' "$SBX" "$SBX" > "$OUTER/Resources/wine/bin/wine"
  chmod +x "$OUTER/Resources/wine/bin/wine"
  LOGD="$SBX/home/Library/Application Support/RaceStudio3/logs"; mkdir -p "$LOGD"
  head -c 11000000 /dev/zero > "$LOGD/run.log"   # past the 10 MB rotation threshold
  HOME="$SBX/home" bash "$HRES/rs3-engine.sh" >/dev/null 2>&1
  [ "$(stat -f %z "$LOGD/run.log.1" 2>/dev/null || echo 0)" -eq 11000000 ] \
    && ok "engine script rotates a large run.log to run.log.1" || bad "engine script did not rotate run.log"
  [ "$(stat -f %z "$LOGD/run.log" 2>/dev/null || echo 99999999)" -lt 1000000 ] \
    && ok "engine script starts a fresh run.log" || bad "engine script kept appending to the big run.log"
  mv -f "$LOGD/run.log.1" "$SBX/old-run.log.1"
  printf 'small\n' > "$LOGD/run.log"
  # A Mac DOTNET_ROOT (Homebrew .NET) must not reach Wine: RS3's .NET Core helper would load macOS
  # binaries and prompt "install .NET Core". Run this pass with both variables set, as a shell has them.
  HOME="$SBX/home" DOTNET_ROOT=/opt/homebrew/opt/dotnet/libexec DOTNET_ROOT_X64=/opt/homebrew/opt/dotnet/libexec \
    bash "$HRES/rs3-engine.sh" >/dev/null 2>&1
  grep -qx 'unset unset' "$SBX/dotnet-env" 2>/dev/null \
    && ok "engine script clears DOTNET_ROOT before wine" || bad "engine script leaks DOTNET_ROOT into wine"
  grep -qx small "$LOGD/run.log" && [ ! -e "$LOGD/run.log.1" ] \
    && ok "engine script leaves a small run.log alone" || bad "engine script rotated a small run.log"
  # Issue #56: a read-only logs/ with an appendable oversized run.log makes the mv fail. The log must
  # still be capped (truncated), not left to grow past 10 MB on every launch.
  head -c 11000000 /dev/zero > "$LOGD/run.log"; chmod 555 "$LOGD"
  HOME="$SBX/home" bash "$HRES/rs3-engine.sh" >/dev/null 2>&1
  chmod 755 "$LOGD"
  [ "$(stat -f %z "$LOGD/run.log" 2>/dev/null || echo 99999999)" -lt 1000000 ] \
    && ok "engine script truncates run.log when the rotation mv fails" || bad "engine script left an oversized run.log after a failed mv"
  # Issue #58: a running RS3 still writes to run.log; rotating would strand its output in run.log.1.
  mkdir -p "$SBX/stubbin"; printf '#!/bin/sh\nexit 0\n' > "$SBX/stubbin/pgrep"; chmod +x "$SBX/stubbin/pgrep"
  rm -f "$LOGD/run.log.1"; head -c 11000000 /dev/zero > "$LOGD/run.log"
  PATH="$SBX/stubbin:$PATH" HOME="$SBX/home" bash "$HRES/rs3-engine.sh" >/dev/null 2>&1
  [ ! -e "$LOGD/run.log.1" ] && [ "$(stat -f %z "$LOGD/run.log" 2>/dev/null || echo 0)" -ge 11000000 ] \
    && ok "engine script skips rotation while RS3 is running" || bad "engine script rotated run.log under a running RS3"
  [ -f "$SBX/argv" ] && ok "engine script execs the outer app's wine" || bad "engine script did not run outer wine"
  grep -qxF "$SBX/home/Library/Application Support/RaceStudio3/prefix" "$SBX/argv" 2>/dev/null \
    && ok "engine script sets WINEPREFIX" || bad "engine script WINEPREFIX wrong"
  grep -qx 'C:\\AIM_SPORT\\RaceStudio3\\64\\AiMRS3-64-ReleaseU.exe' "$SBX/argv" 2>/dev/null \
    && ok "engine script passes the RS3 exe" || bad "engine script RS3 exe wrong"
  [ -f "$SBX/home/Library/Application Support/RaceStudio3/logs/run.log" ] \
    && ok "engine script logs to run.log" || bad "engine script run.log missing"
else
  echo "  skip engine exec check (no Rosetta)"
fi
# run.log is appended forever by every launch; one +winsock debug session made it 234 MB. Both
# launch paths rotate it to run.log.1 past 10 MB.
# Run the generated rotation line itself (not a hand-written copy) against an 11 MB sandbox log.
ROTL="$(grep -F 'run.log.1' "$LS")"
[ -n "$ROTL" ] && ok "launch.sh carries a run.log rotation line" || bad "launch.sh never rotates run.log"
RROOT="$SBX/rot-root"; mkdir -p "$RROOT/logs"; head -c 11000000 /dev/zero > "$RROOT/logs/run.log"
ROOT="$RROOT" bash -c "$ROTL" 2>/dev/null
[ "$(stat -f %z "$RROOT/logs/run.log.1" 2>/dev/null || echo 0)" -eq 11000000 ] && [ ! -e "$RROOT/logs/run.log" ] \
  && ok "launch.sh rotation moves a large run.log to run.log.1" || bad "launch.sh rotation does not rotate"
printf 'small\n' > "$RROOT/logs/run.log"
ROOT="$RROOT" bash -c "$ROTL" 2>/dev/null
grep -qx small "$RROOT/logs/run.log" 2>/dev/null \
  && ok "launch.sh rotation leaves a small run.log alone" || bad "launch.sh rotation moved a small run.log"
# Issue #56: the mv fails (read-only logs/) but run.log is still appendable: truncate instead of growing.
head -c 11000000 /dev/zero > "$RROOT/logs/run.log"; rm -f "$RROOT/logs/run.log.1"; chmod 555 "$RROOT/logs"
ROOT="$RROOT" bash -c "$ROTL" 2>/dev/null
chmod 755 "$RROOT/logs"
[ "$(stat -f %z "$RROOT/logs/run.log" 2>/dev/null || echo 99999999)" -lt 1000000 ] \
  && ok "launch.sh rotation truncates run.log when the mv fails" || bad "launch.sh rotation left an oversized run.log after a failed mv"
# Issue #58: skip rotation while RS3 is running (it is still writing to run.log).
mkdir -p "$SBX/stubbin"; printf '#!/bin/sh\nexit 0\n' > "$SBX/stubbin/pgrep"; chmod +x "$SBX/stubbin/pgrep"
head -c 11000000 /dev/zero > "$RROOT/logs/run.log"
PATH="$SBX/stubbin:$PATH" ROOT="$RROOT" bash -c "$ROTL" 2>/dev/null
[ ! -e "$RROOT/logs/run.log.1" ] && [ "$(stat -f %z "$RROOT/logs/run.log" 2>/dev/null || echo 0)" -ge 11000000 ] \
  && ok "launch.sh rotation skips while RS3 is running" || bad "launch.sh rotated run.log under a running RS3"
grep -q 'WINEPREFIX=' "$LS" && ok "launch.sh exports WINEPREFIX" || bad "launch.sh no WINEPREFIX"
grep -qE '^unset DOTNET_ROOT DOTNET_ROOT_X64' "$LS" && ok "launch.sh clears DOTNET_ROOT" || bad "launch.sh leaks DOTNET_ROOT"
( DOTNET_ROOT=/x DOTNET_ROOT_X64=/x PREFIX="$SBX/we/prefix" INSTALL_ROOT="$SBX/we" WINE_BIN=/usr/bin/true
  . "$SRC_DIR/lib/wine.sh" && wine_env_export && [ -z "${DOTNET_ROOT+x}${DOTNET_ROOT_X64+x}" ] ) \
  && ok "wine_env_export clears DOTNET_ROOT" || bad "wine_env_export leaks DOTNET_ROOT"
! grep -q '/.wine' "$LS" && ok "launch.sh never uses ~/.wine" || bad "launch.sh references ~/.wine"

# Every launch must re-drop Wine's `z: -> /` drive (issue #32). That per-launch repeat is how an
# already-installed prefix migrates without a reinstall, and it covers anything that later re-adds a
# root mapping. Assert the heredoc emitted a live `$ROOT` reference rather than expanding it at
# generation time — an expanded path would pin the launcher to the machine that built it.
grep -qF 'dosdevices/z:' "$LS" && ok "launch.sh drops the z: drive" || bad "launch.sh missing z: removal"
grep -qF 'zl="$ROOT/prefix/dosdevices/z:"' "$LS" \
  && ok "z: removal resolves \$ROOT at runtime" || bad "z: removal path expanded too early"
# Must only fire on a root mapping, matching drop_host_root_drive. Without the readlink guard the
# launcher would delete a deliberate z: that the shared function preserves — the two paths have to
# agree, since one runs at install time and the other on every launch.
grep -qF 'readlink "$zl"' "$LS" \
  && ok "launch.sh guards on readlink = /" || bad "launch.sh deletes z: unconditionally"

# make-launcher copies the bundled Import/Uninstall apps into the AiM apps dir when *_SRC is set.
IMP_SRC="$SBX/embed/Import RaceStudio 3 Data.app"; UNI_SRC="$SBX/embed/Uninstall RaceStudio 3.app"
mkdir -p "$IMP_SRC/Contents" "$UNI_SRC/Contents"
RS3_APP_SUPPORT="$SBX/app-support" RS3_APPS_DIR="$SBX/Applications" RS3_DATA_DIR="$SBX/Documents/AIM_SPORT" \
  IMPORT_APP_SRC="$IMP_SRC" UNINSTALL_APP_SRC="$UNI_SRC" \
  bash "$SRC_DIR/installer-core.sh" make-launcher >/dev/null 2>&1
[ -d "$SBX/Applications/Import RaceStudio 3 Data.app" ] && ok "Import app copied to AiM dir" || bad "Import app not copied"
[ -d "$SBX/Applications/Uninstall RaceStudio 3.app" ] && ok "Uninstall app copied to AiM dir" || bad "Uninstall app not copied"

# the real ~/Applications must NOT have been touched
[ ! -e "$HOME/Applications/RaceStudio 3.command" ] || echo "  note: pre-existing real launcher present (not created by this test)"

# A same-version app upgrade never re-runs the install phases, so the cache prune in phase_done
# never ran for it: a long-time install kept ~3 GB of old installers and a 684 MB unused engine
# after upgrading (2026-12-01). The applet runs `installer-core.sh prune` on every launch. It acts
# only on a finished install whose current pinned installer is cached and verified, so it can't
# delete that installer while an acquire is still copying it. The core reads a fixed pins.env, so
# run a copy of src/ with pins that match a small fixture.
PR_SRC="$SBX/prune-src"; cp -R "$SRC_DIR" "$PR_SRC"
PR_SUP="$SBX/prune-home/Library/Application Support/RaceStudio3"; PR_BUNDLE="$SBX/prune-app/wine/bin"
mkdir -p "$PR_SUP/installer" "$PR_SUP/wine/bin" "$PR_BUNDLE" "$SBX/Trash"
pr_engine() { mkdir -p "$PR_SUP/wine/bin"; printf '#!/bin/sh\n' > "$PR_SUP/wine/bin/wine"; chmod +x "$PR_SUP/wine/bin/wine"; }
pr_engine
export RS3_TRASH_BIN="$SBX/trash-stub"
printf '#!/bin/sh\nd="$(mktemp -d "%s/Trash/item.XXXXXX")" && mv "$1" "$d/"\n' "$SBX" > "$RS3_TRASH_BIN"; chmod +x "$RS3_TRASH_BIN"
printf '#!/bin/sh\n' > "$PR_BUNDLE/wine"; chmod +x "$PR_BUNDLE/wine"
PR_PIN_NAME="$(sed -nE 's/^RS3_PINNED_FILE="(.*)"/\1/p' "$SRC_DIR/pins.env")"
PR_PIN="$PR_SUP/installer/$PR_PIN_NAME"
printf 'pinned-payload' > "$PR_PIN"
PR_SIZE="$(stat -f %z "$PR_PIN")"; PR_SHA="$(shasum -a 256 "$PR_PIN" | cut -d' ' -f1)"
sed -E "s/^RS3_PINNED_SIZE=.*/RS3_PINNED_SIZE=$PR_SIZE/; s/^RS3_PINNED_SHA256=.*/RS3_PINNED_SHA256=\"$PR_SHA\"/" \
  "$SRC_DIR/pins.env" > "$PR_SRC/pins.env.new" && mv "$PR_SRC/pins.env.new" "$PR_SRC/pins.env"
PR_OLD="$PR_SUP/installer/RaceStudio3-64_38326_000000_000000_20260613_071826.exe"; : > "$PR_OLD"
run_prune() { RS3_APP_SUPPORT="$PR_SUP" RS3_APPS_DIR="$SBX/Applications" RS3_DATA_DIR="$SBX/Documents/AIM_SPORT" \
  RS3_WINE_BIN="$PR_BUNDLE/wine" bash "$PR_SRC/installer-core.sh" "$@" prune >/dev/null 2>&1; }
untouched() { [ -e "$PR_OLD" ] && [ -d "$PR_SUP/wine" ] && [ -e "$PR_PIN" ]; }
run_prune
untouched && ok "prune: leaves an unfinished install alone" || bad "prune: touched an unfinished install"
mkdir -p "$PR_SUP/state"; : > "$PR_SUP/state/installed.ok"
run_prune --dry-run
untouched && ok "prune: --dry-run deletes nothing" || bad "prune: --dry-run deleted files"
printf 'pinned-pay' > "$PR_PIN"
run_prune
untouched && ok "prune: waits while the pinned installer is still being copied" || bad "prune: pruned during a partial copy"
printf 'pinned-payload' > "$PR_PIN"
run_prune
[ ! -e "$PR_OLD" ] && ok "prune: drops an old installer on launch" || bad "prune: old installer survived"
[ -e "$PR_PIN" ] && ok "prune: keeps the current installer" || bad "prune: removed the current installer"
[ ! -e "$PR_SUP/wine" ] && ok "prune: drops the unused downloaded engine on launch" || bad "prune: downloaded engine survived"
[ -x "$PR_BUNDLE/wine" ] && ok "prune: bundled Wine untouched" || bad "prune: bundled Wine removed"
[ -n "$(find "$SBX/Trash" -mindepth 2 -maxdepth 2 -name wine)" ] && ok "prune: the engine went to the Trash" || bad "prune: the engine was not trashed"
# Only a browser-dedup copy of the current installer is cached: still a verified pin, so prune runs.
PR_DEDUP="$PR_SUP/installer/${PR_PIN_NAME%.exe} (1).exe"; mv "$PR_PIN" "$PR_DEDUP"
: > "$PR_OLD"; pr_engine
printf 'pinned-pay' > "$PR_DEDUP"
run_prune
[ -e "$PR_OLD" ] && [ -d "$PR_SUP/wine" ] && [ -e "$PR_DEDUP" ] && ok "prune: waits while a dedup-named copy is partial" || bad "prune: pruned during a partial dedup copy"
printf 'pinned-payload' > "$PR_DEDUP"
run_prune
[ ! -e "$PR_OLD" ] && [ ! -e "$PR_SUP/wine" ] && ok "prune: runs when only a dedup-named current installer is cached" || bad "prune: skipped with a dedup-named installer"
[ -e "$PR_DEDUP" ] && ok "prune: keeps the dedup-named current installer" || bad "prune: removed the dedup-named installer"
grep -qF 'quoted form of (dest & ".partial")' "$SRC_DIR/RaceStudio3.applescript" \
  && ok "picker stages its installer copy outside the prune glob" || bad "picker copies straight to the cache name"
grep -qF 'quoted form of corePath() & " prune' "$SRC_DIR/RaceStudio3.applescript" \
  && ok "applet runs the prune on launch" || bad "applet never runs the prune"

echo "unit-launcher: $P passed, $F failed"
[ "$F" -eq 0 ]
