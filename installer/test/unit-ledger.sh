#!/bin/bash
# unit-ledger.sh — markers + postcondition verifiers detect real on-disk state, not just markers.
_T_NAME="unit-ledger"
. "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

# mark / has / clear
ledger_mark foo
assert_true  "ledger_has foo" "mark then has"
ledger_clear foo
assert_false "ledger_has foo" "clear then not has"

# installed postcondition: needs exe with a real PE32+ header
mkdir -p "$PREFIX/drive_c/$(dirname "$RS3_REL_EXE")"
printf 'not-a-pe\n' > "$PREFIX/drive_c/$RS3_REL_EXE"
assert_false "ledger_verify installed" "installed: rejects non-PE file"

# Use a real PE32+ binary if the reference prefix has one
REFEXE="$HOME/.rs3-w11-test/drive_c/$RS3_REL_EXE"
if [ -f "$REFEXE" ]; then
  ditto "$REFEXE" "$PREFIX/drive_c/$RS3_REL_EXE"
  # A valid PE is no longer enough: the version AiM recorded must be >= the pin, or an upgrade
  # would see "already installed" and skip the install that IS the upgrade.
  mkdir -p "$PREFIX/drive_c/$(dirname "$RS3_REL_XMV")"
  ditto "$(dirname "${BASH_SOURCE[0]}")/fixtures/RaceStudio3-3.83.26.xmv" "$PREFIX/drive_c/$RS3_REL_XMV"
  assert_false "ledger_verify installed" "installed: real exe but OLDER version is not satisfied"

  printf '<p n="VERSION">%s</p>\r\n' "$RS3_PINNED_VER" > "$PREFIX/drive_c/$RS3_REL_XMV"
  assert_true  "ledger_verify installed" "installed: real exe at the pinned version is satisfied"

  printf '<p n="VERSION">99.0.0</p>\r\n' > "$PREFIX/drive_c/$RS3_REL_XMV"
  assert_true  "ledger_verify installed" "installed: a NEWER version is satisfied (never downgrade)"

  rm -f "$PREFIX/drive_c/$RS3_REL_XMV"
  assert_false "ledger_verify installed" "installed: unknown version is not satisfied"
fi

# wine postcondition: it must run AND be the pinned version. A standalone install that already had
# Wine 11.9 otherwise kept it under RS3 3.85.18, the pair that hangs at startup (issue 89).
FAKEWINE="$SANDBOX/fakewine"; mkdir -p "$FAKEWINE"
printf '#!/bin/sh\necho "wine-11.9 (Staging)"\n' > "$FAKEWINE/old"; chmod +x "$FAKEWINE/old"
printf '#!/bin/sh\necho "wine-%s (Staging)"\n' "$WINE_PINNED_VER" > "$FAKEWINE/pinned"; chmod +x "$FAKEWINE/pinned"
_SAVED_WINE_BIN="${WINE_BIN:-}"
WINE_BIN="$FAKEWINE/old";    assert_false "ledger_verify wine" "wine: an engine older than the pin is not satisfied"
WINE_BIN="$FAKEWINE/pinned"; assert_true  "ledger_verify wine" "wine: the pinned engine is satisfied"
WINE_BIN="$_SAVED_WINE_BIN"

# prefix postcondition
assert_false "ledger_verify prefix" "prefix: rejects empty"
mkdir -p "$PREFIX/drive_c/windows"; : > "$PREFIX/system.reg"
assert_true "ledger_verify prefix" "prefix: accepts system.reg + drive_c/windows"

# data postcondition: SRC symlink -> DATA_DIR
SRC="$PREFIX/drive_c/$RS3_REL_USER"
mkdir -p "$(dirname "$SRC")" "$DATA_DIR"
ln -s "$DATA_DIR" "$SRC"
assert_true "ledger_verify data" "data: accepts symlink to DATA_DIR"

# ledger_skip_if_done clears a stale marker when postcondition fails
ledger_mark wine                      # marker present but no wine binary => stale
WINE_BIN=""
assert_false "ledger_skip_if_done wine" "skip_if_done: returns do-the-work when postcondition fails"
assert_false "ledger_has wine"          "skip_if_done: cleared the stale marker"

# --- ui_forget --------------------------------------------------------------------------------
ui_persist DATA_DIR "$DATA_DIR"
ui_persist INSTALLER_EXE "/some/old/RaceStudio3-64_38326_000000_000000_20260613_071826.exe"
assert_eq "$(ui_recall INSTALLER_EXE)" "/some/old/RaceStudio3-64_38326_000000_000000_20260613_071826.exe" "persisted"
ui_forget INSTALLER_EXE
assert_false "ui_recall INSTALLER_EXE" "ui_forget drops the key"
assert_eq "$(ui_recall DATA_DIR)" "$DATA_DIR" "ui_forget keeps every OTHER key"

ui_persist DATA_DIR_BACKUP "$DATA_DIR/backup"
ui_forget DATA_DIR
assert_eq "$(ui_recall DATA_DIR_BACKUP)" "$DATA_DIR/backup" "ui_forget keeps a longer key with the same prefix"

ui_persist DATA_DIR "$DATA_DIR"
ui_forget 'DATA.DIR'
assert_eq "$(ui_recall DATA_DIR)" "$DATA_DIR" "ui_forget treats regex metacharacters literally"

BEFORE_FORGET="$STATE_DIR/config-before-missing-key.env"
cp "$CONFIG_ENV" "$BEFORE_FORGET"
ui_forget NOT_PRESENT
assert_true "cmp -s \"$CONFIG_ENV\" \"$BEFORE_FORGET\"" "ui_forget preserves bytes when the key is absent"

MISSING_CONFIG_ENV="$STATE_DIR/missing-config.env"
CONFIG_ENV="$MISSING_CONFIG_ENV"
assert_true "ui_forget NOT_PRESENT" "ui_forget accepts a missing config.env"
assert_absent "$MISSING_CONFIG_ENV"
CONFIG_ENV="$STATE_DIR/config.env"

# --- ledger_reset_for_reinstall -----------------------------------------------------------------
# A reinstall that keeps the remembered installer and the cached exe reinstalls exactly the version
# the user is trying to get off.
ledger_mark installed; ledger_mark wine
ui_persist INSTALLER_EXE "$INSTALLER_CACHE/RaceStudio3-64_38326_000000_000000_20260613_071826.exe"
: > "$INSTALLER_CACHE/RaceStudio3-64_38326_000000_000000_20260613_071826.exe"
: > "$INSTALLER_CACHE/wine-staging-11.9-macos-x64.tar.xz"

ledger_reset_for_reinstall

assert_false "ledger_has installed" "reset: cleared the installed marker"
assert_false "ledger_has wine"      "reset: cleared the wine marker"
assert_false "ui_recall INSTALLER_EXE" "reset: forgot the remembered installer"
assert_absent "$INSTALLER_CACHE/RaceStudio3-64_38326_000000_000000_20260613_071826.exe"
assert_file   "$INSTALLER_CACHE/wine-staging-11.9-macos-x64.tar.xz"
assert_eq "$(ui_recall DATA_DIR)" "$DATA_DIR" "reset: kept the user's chosen data folder"

# --- --reinstall keeps the cached installer that IS the current pin (issue #44) -----------------
# Deleting it made every reinstall re-download ~310 MB that was just verified. Only an exe matching
# the pin's name, size AND sha survives; a same-name file with other bytes still goes.
_SAVED_SIZE="$RS3_PINNED_SIZE"; _SAVED_SHA="$RS3_PINNED_SHA256"
PINNED_EXE="$INSTALLER_CACHE/$RS3_PINNED_FILE"
printf 'pinned-payload' > "$PINNED_EXE"
RS3_PINNED_SIZE="$(file_size "$PINNED_EXE")"; RS3_PINNED_SHA256="$(sha256 "$PINNED_EXE")"
OLD_EXE="$INSTALLER_CACHE/RaceStudio3-64_38326_000000_000000_20260613_071826.exe"
: > "$OLD_EXE"
ui_persist INSTALLER_EXE "$PINNED_EXE"
ledger_reset_for_reinstall
assert_file   "$PINNED_EXE"
assert_absent "$OLD_EXE"
assert_false "ui_recall INSTALLER_EXE" "reset: still forgets the remembered path"

# The GUI copies a picked file into the cache under its own name, so a browser-dedup copy that
# passes verification lives there too. Reset must keep it as well: deleting it can leave a
# reinstall with no installer when the download fails.
PICKED_EXE="$INSTALLER_CACHE/${RS3_PINNED_FILE%.exe} (1).exe"
printf 'pinned-payload' > "$PICKED_EXE"
ledger_reset_for_reinstall
assert_file   "$PICKED_EXE"

printf 'pinned-paylo4d' > "$PINNED_EXE"      # same name and size, different bytes
printf 'pinned-paylo4d' > "$PICKED_EXE"
ledger_reset_for_reinstall
assert_absent "$PINNED_EXE"
assert_absent "$PICKED_EXE"
# A verified installer remembered OUTSIDE the cache is copied in before reset forgets the path,
# or an offline reinstall can't find it (issue #82, an older config.env reaching --reinstall).
rm -f "$INSTALLER_CACHE"/*.exe
EXT_DIR="$(dirname "$INSTALLER_CACHE")/elsewhere"; mkdir -p "$EXT_DIR"
printf 'pinned-payload' > "$EXT_DIR/$RS3_PINNED_FILE"
ui_persist INSTALLER_EXE "$EXT_DIR/$RS3_PINNED_FILE"
ledger_reset_for_reinstall
assert_file  "$INSTALLER_CACHE/$RS3_PINNED_FILE"
assert_false "ui_recall INSTALLER_EXE" "reset: forgets the external path after copying it in"
rm -rf "$EXT_DIR" "$INSTALLER_CACHE"/*.exe

# --- prune_install_cache: a finished install keeps only what a reinstall needs ------------------
# Every DMG upgrade used to leave the previous RS3 installer (~300 MB each) and, once the app
# bundled Wine, the old downloaded engine (684 MB) behind: 3.5 GB on a long-time install.
printf 'pinned-payload' > "$INSTALLER_CACHE/$RS3_PINNED_FILE"
RS3_PINNED_SIZE="$(file_size "$INSTALLER_CACHE/$RS3_PINNED_FILE")"; RS3_PINNED_SHA256="$(sha256 "$INSTALLER_CACHE/$RS3_PINNED_FILE")"
OLD1="$INSTALLER_CACHE/RaceStudio3-64_38326_000000_000000_20260613_071826.exe"; : > "$OLD1"
OLD2="$INSTALLER_CACHE/RaceStudio3-64_38502_000000_000000_20261102_040502.exe"; : > "$OLD2"
TARBALL="$INSTALLER_CACHE/wine-staging-11.9-osx64.tar.xz"; : > "$TARBALL"
mkdir -p "$INSTALL_ROOT/wine/Wine Staging.app/Contents/Resources/wine/bin"
printf '#!/bin/sh\n' > "$INSTALL_ROOT/wine/Wine Staging.app/Contents/Resources/wine/bin/wine"
chmod +x "$INSTALL_ROOT/wine/Wine Staging.app/Contents/Resources/wine/bin/wine"
BUNDLED="$(dirname "$INSTALL_ROOT")/App.app/wine/bin"; mkdir -p "$BUNDLED"
printf '#!/bin/sh\n' > "$BUNDLED/wine"; chmod +x "$BUNDLED/wine"

RS3_WINE_BIN="" prune_install_cache
assert_file   "$INSTALLER_CACHE/$RS3_PINNED_FILE"
assert_absent "$OLD1"
assert_absent "$OLD2"
assert_file   "$TARBALL"
assert_true   "[ -d \"$INSTALL_ROOT/wine\" ]" "prune: a downloaded-Wine install keeps its engine and tarball"

RS3_WINE_BIN="$BUNDLED/wine" prune_install_cache
assert_file   "$INSTALLER_CACHE/$RS3_PINNED_FILE"
assert_absent "$TARBALL"
assert_false  "[ -e \"$INSTALL_ROOT/wine\" ]" "prune: a bundled-Wine install drops the old downloaded engine"
assert_true   "[ -x \"$BUNDLED/wine\" ]" "prune: never touches the bundled Wine"
assert_eq "$(ui_recall DATA_DIR)" "$DATA_DIR" "prune: keeps the user's chosen data folder"
assert_true "in_test_trash wine" "prune: the old engine went to the Trash, not rm"
assert_true "in_test_trash $(basename "$OLD1")" "prune: an old installer went to the Trash, not rm"
assert_true "in_test_trash $(basename "$TARBALL")" "prune: the tarball went to the Trash, not rm"

# --- path_is_removable / rm_rf_checked: an empty or wrong variable never reaches rm -rf --------
for bad in "" "/" "//" "relative/dir" "/Applications" "/Applications/" "/Users" "$HOME" "$HOME/" \
           "$HOME/Documents" "$HOME/Documents/" "$HOME/Library" "$HOME/Library/Application Support" \
           "$HOME/Desktop" "$HOME/Downloads" "$HOME/Applications" "/a/b/../c" "/a/./b" "$HOME//" "/$HOME/Documents" "/System/Library" "/usr/local" \
           "$HOME/Pictures" "$HOME/.ssh" "/Users/someone-else" "/Applications/Safari.app" "/Volumes/Macintosh HD" \
           "/a/RaceStudio3/../b" "$HOME/Library/Application Support/RaceStudio3/.."; do
  assert_false "path_is_removable '$bad'" "path_is_removable refuses '$bad'"
done
for good in "$HOME/Library/Application Support/RaceStudio3" "/Applications/AiM" "$HOME/Documents/AIM_SPORT" \
            "$HOME/AIM_SPORT" "$INSTALL_ROOT/wine" "$HOME//AIM_SPORT" "/Applications/AiM/RaceStudio 3.app" \
            "$HOME/Applications/AiM" "/applications/aim" "$HOME/Documents/aim_sport"; do
  assert_true "path_is_removable '$good'" "path_is_removable allows '$good'"
done
( HOME=""; path_is_removable "/a/RaceStudio3/c" ) && _fail "path_is_removable allowed a path with HOME unset" || _ok "path_is_removable refuses everything with HOME unset"
KEEP="$SANDBOX/RaceStudio3/keep"; mkdir -p "$KEEP"
rm_rf_checked "$KEEP" "" >/dev/null 2>&1
assert_true "[ -d '$KEEP' ]" "rm_rf_checked deletes nothing when any path is refused"
rm_rf_checked "$KEEP" >/dev/null 2>&1
assert_absent "$KEEP"

# --- prune guards: nothing outside the app's own folder, no symlinks, no trash command ------------
# Each case puts an old installer and an engine at the root it hands the prune, then checks both
# are still there.
prune_fixture_at() {
  mkdir -p "$1/installer" "$1/wine/bin"
  : > "$1/installer/RaceStudio3-64_38326_000000_000000_20260613_071826.exe"
  printf '#!/bin/sh\n' > "$1/wine/bin/wine"; chmod +x "$1/wine/bin/wine"
}
prune_left_at() { [ -e "$1/installer/RaceStudio3-64_38326_000000_000000_20260613_071826.exe" ] && [ -x "$1/wine/bin/wine" ]; }
prune_at() { ( INSTALL_ROOT="$1"; INSTALLER_CACHE="$2"; RS3_WINE_BIN="$BUNDLED/wine" prune_install_cache ); }
OTHER="$SANDBOX/home/Library/Application Support/OtherApp"; prune_fixture_at "$OTHER"
prune_at "$OTHER" "$OTHER/installer"
assert_true "prune_left_at \"$OTHER\"" "prune guard: a root that is not .../RaceStudio3 trashes nothing"
NOLIB="$SANDBOX/RaceStudio3"; prune_fixture_at "$NOLIB"
prune_at "$NOLIB" "$NOLIB/installer"
assert_true "prune_left_at \"$NOLIB\"" "prune guard: a RaceStudio3 folder outside Library/Application Support trashes nothing"
prune_fixture_at "$INSTALL_ROOT"
prune_at "$INSTALL_ROOT/../RaceStudio3" "$INSTALL_ROOT/../RaceStudio3/installer"
assert_true "prune_left_at \"$INSTALL_ROOT\"" "prune guard: a root with .. trashes nothing"
prune_fixture_at "$OTHER"
prune_at "$INSTALL_ROOT" "$OTHER/installer"
assert_true "prune_left_at \"$OTHER\" && prune_left_at \"$INSTALL_ROOT\"" "prune guard: a cache outside INSTALL_ROOT trashes nothing"
( RS3_TRASH_BIN="$SANDBOX/no-such-trash"; RS3_WINE_BIN="$BUNDLED/wine" prune_install_cache )
assert_true "prune_left_at \"$INSTALL_ROOT\"" "prune guard: no trash command means nothing is removed"
# A symlinked engine folder: the link stays and its target is never touched.
mv "$INSTALL_ROOT/wine" "$SANDBOX/linked-wine"; ln -s "$SANDBOX/linked-wine" "$INSTALL_ROOT/wine"
RS3_WINE_BIN="$BUNDLED/wine" prune_install_cache
assert_true "[ -L \"$INSTALL_ROOT/wine\" ] && [ -x \"$SANDBOX/linked-wine/bin/wine\" ]" "prune guard: a symlinked wine folder and its target are left alone"
rm -f "$INSTALL_ROOT/wine"; mv "$SANDBOX/linked-wine" "$INSTALL_ROOT/wine"
# A symlinked installer: the link stays and the file it points at is never touched.
EXT_OLD="$SANDBOX/user-file.exe"; : > "$EXT_OLD"
ln -s "$EXT_OLD" "$INSTALLER_CACHE/RaceStudio3-64_38339_000000_000000_20260716_190217.exe"
RS3_WINE_BIN="$BUNDLED/wine" prune_install_cache
assert_true "[ -L \"$INSTALLER_CACHE/RaceStudio3-64_38339_000000_000000_20260716_190217.exe\" ] && [ -e \"$EXT_OLD\" ]" "prune guard: a symlinked installer and its target are left alone"
rm -f "$INSTALLER_CACHE/RaceStudio3-64_38339_000000_000000_20260716_190217.exe"
# A wine folder with no Wine engine in it is not ours to clean.
mkdir -p "$INSTALL_ROOT/wine/bin"; : > "$INSTALL_ROOT/wine/bin/notes.txt"
RS3_WINE_BIN="$BUNDLED/wine" prune_install_cache
assert_file "$INSTALL_ROOT/wine/bin/notes.txt"
rm -rf "$INSTALL_ROOT/wine" "$OTHER" "$NOLIB"
rm -rf "$BUNDLED" "$INSTALLER_CACHE"/*.exe
RS3_PINNED_SIZE="$_SAVED_SIZE"; RS3_PINNED_SHA256="$_SAVED_SHA"

# adopt_local_installer never clobbers a good cache entry when its copy fails.
printf 'pinned-payload' > "$INSTALLER_CACHE/$RS3_PINNED_FILE"
assert_eq "$(adopt_local_installer "$(dirname "$INSTALLER_CACHE")/missing/$RS3_PINNED_FILE")" \
  "$(dirname "$INSTALLER_CACHE")/missing/$RS3_PINNED_FILE" "adopt: a failed copy returns the original path"
assert_file "$INSTALLER_CACHE/$RS3_PINNED_FILE"
rm -f "$INSTALLER_CACHE"/*.exe
# A DIRECTORY at the pinned cache name: mv would drop the copy inside it, so adopt must keep the
# original path rather than return the directory.
mkdir -p "$INSTALLER_CACHE/$RS3_PINNED_FILE"
EXT_DIR="$(dirname "$INSTALLER_CACHE")/elsewhere"; mkdir -p "$EXT_DIR"
printf 'pinned-payload' > "$EXT_DIR/$RS3_PINNED_FILE"
assert_eq "$(adopt_local_installer "$EXT_DIR/$RS3_PINNED_FILE")" "$EXT_DIR/$RS3_PINNED_FILE" \
  "adopt: a directory at the cache name keeps the original path"
rm -rf "$EXT_DIR" "$INSTALLER_CACHE/$RS3_PINNED_FILE"
RS3_PINNED_SIZE="$_SAVED_SIZE"; RS3_PINNED_SHA256="$_SAVED_SHA"

finish
