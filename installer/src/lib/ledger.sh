# lib/ledger.sh — a real resume ledger. Each step writes a marker AND has a postcondition
# checker that re-verifies the actual on-disk result (not merely "a marker exists"), so a
# truncated wine/ or a half-moved user/ is detected and redone, never skipped.
#
# Markers live in $STATE_DIR (…/Application Support/RaceStudio3/state/).

ledger_mark()  { mkdir -p "$STATE_DIR"; : > "$STATE_DIR/$1.ok"; }
ledger_clear() { rm -f "$STATE_DIR/$1.ok" 2>/dev/null || true; }
ledger_has()   { [ -f "$STATE_DIR/$1.ok" ]; }

# ledger_verify <step> : returns 0 only if the step's POSTCONDITION currently holds.
# Used by --repair / resume to find the first genuinely-incomplete step.
ledger_verify() {
  case "$1" in
    rosetta)
      # Intel Macs: trivially satisfied. Apple Silicon: x86-64 must run.
      [ "$(uname -m)" != "arm64" ] || arch -x86_64 /usr/bin/true 2>/dev/null ;;
    wine)
      # Runs AND is the pinned version: a standalone install that already had an older Wine must
      # not keep it (11.9 hangs RS3 3.85 at startup, issue 89). `wine --version` prints
      # "wine-<ver> (Staging)".
      [ -n "${WINE_BIN:-}" ] && [ -x "${WINE_BIN:-/nonexistent}" ] || return 1
      case "$(arch -x86_64 "$WINE_BIN" --version 2>/dev/null)" in
        "wine-$WINE_PINNED_VER "*|"wine-$WINE_PINNED_VER") return 0 ;;
        *) return 1 ;;
      esac ;;
    prefix)
      [ -f "$PREFIX/system.reg" ] && [ -d "$PREFIX/drive_c/windows" ] ;;
    installed)
      # Structural AND version. The old check was "the exe exists and is a PE32+", which is true
      # of any RaceStudio 3 — so after a DMG upgrade phase_silent_install saw the marker satisfied,
      # skipped, and left the user on the old build. ">=" not "==": if RS3's own updater has moved
      # the user ahead of our pin, that is satisfied too, so nothing here downgrades anyone.
      # An unreadable version counts as NOT satisfied — reinstalling the pinned build over an
      # unknown one is safe (user data lives outside the prefix, symlinked to $DATA_DIR).
      [ -f "$PREFIX/drive_c/$RS3_REL_EXE" ] \
        && file "$PREFIX/drive_c/$RS3_REL_EXE" | grep -q 'PE32+ executable' \
        && rs3_installed_at_least "$RS3_PINNED_VER" ;;
    data)
      # the user dir inside the prefix is a symlink to the chosen DATA_DIR, which exists
      local src="$PREFIX/drive_c/$RS3_REL_USER"
      [ -L "$src" ] && [ -d "$DATA_DIR" ] \
        && [ "$(readlink "$src")" = "$DATA_DIR" ] ;;
    launcher)
      [ -d "$LAUNCHER_APP" ] ;;
    *) return 1 ;;
  esac
}

# ledger_done <step> : verify postcondition, then mark. Returns nonzero if postcondition fails.
ledger_done() { if ledger_verify "$1"; then ledger_mark "$1"; else return 1; fi; }

# ledger_skip_if_done <step> : echo "skip" (and return 0) when both the marker exists AND the
# postcondition still holds; otherwise clears any stale marker and returns 1 (=> do the work).
ledger_skip_if_done() {
  if ledger_has "$1" && ledger_verify "$1"; then return 0; fi
  ledger_clear "$1"; return 1
}

# ledger_reset_for_reinstall : put the ledger back to "nothing done" for --reinstall.
#
# Clearing the markers alone was not enough: the remembered INSTALLER_EXE and the cached exe both
# survived, so "reinstall" faithfully reinstalled the same old RaceStudio 3. Keeps the rest of
# config.env (DATA_DIR above all) and keeps the Wine tarball, which is sha-verified on reuse —
# no reason to make every reinstall re-download 190 MB. The same goes for a cached installer that
# IS the current pin by verify_local_asset (name or browser-dedup name, size, sha): only older
# builds go, so a reinstall doesn't re-fetch ~310 MB it just verified (issue #44).
ledger_reset_for_reinstall() {
  rm -f "$STATE_DIR"/*.ok 2>/dev/null || true
  # Copy a verified installer remembered outside the cache in before forgetting its path (#82).
  local pre; pre="$(ui_recall INSTALLER_EXE || true)"
  if [ -n "$pre" ] && verify_local_asset "$pre" "$RS3_PINNED_FILE" "$RS3_PINNED_SIZE" "$RS3_PINNED_SHA256"; then
    adopt_local_installer "$pre" >/dev/null
  fi
  ui_forget INSTALLER_EXE
  prune_old_installers
}

# path_is_removable PATH : true only for an absolute path at least two folders deep, with no "."
# or ".." parts, that sits in a RaceStudio 3 folder (a RaceStudio3, AiM or AIM_SPORT folder, or a
# "RaceStudio 3" app), and is not a system folder or one of the user's top-level folders. Matching
# ignores case, as APFS does. Every rm -rf on an install or data path goes through rm_rf_checked,
# so an empty or wrong variable can't expand to "/", the home folder, or ~/Documents.
path_is_removable() {
  local p h
  p="$(printf '%s' "$1" | tr -s / | tr '[:upper:]' '[:lower:]')"
  h="$(printf '%s' "${HOME:-}" | tr -s / | tr '[:upper:]' '[:lower:]')"; h="${h%/}"
  while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p="${p%/}"; done
  case "$p" in
    /*/*) ;;
    *) return 1 ;;
  esac
  case "$p/" in */../*|*/./*) return 1 ;; esac
  case "$p/" in
    */racestudio3/*|*/aim/*|*/aim_sport/*|*/*"racestudio 3"*.app/*) ;;
    *) return 1 ;;
  esac
  case "$p" in
    /applications|/users|/library|/system|/private|/tmp|/var|/volumes|/opt|/usr) return 1 ;;
  esac
  [ -n "$h" ] || return 1
  case "$p" in
    "$h"|"$h/library"|"$h/library/application support"|"$h/documents"|"$h/desktop"|"$h/downloads"|"$h/applications") return 1 ;;
  esac
  return 0
}

# rm_rf_checked PATH... : rm -rf, but refuses (and deletes nothing) if any path fails
# path_is_removable.
rm_rf_checked() {
  local p
  for p in "$@"; do
    path_is_removable "$p" || { ui_warn "Refusing to delete '$p': not a RaceStudio 3 folder."; return 1; }
  done
  rm -rf "$@"
}

# Cache cleanup never deletes: it moves items to the user's Trash, so a wrong call can be put back.
# It only runs inside the app's own ".../Library/Application Support/RaceStudio3" folder, and with
# no trash command (macOS before 15) it leaves everything where it is.
prune_root_ok() {
  case "$INSTALL_ROOT" in
    /*/Library/"Application Support"/RaceStudio3) ;;
    *) return 1 ;;
  esac
  case "$INSTALL_ROOT" in *..*) return 1 ;; esac
  [ "$INSTALLER_CACHE" = "$INSTALL_ROOT/installer" ] || return 1
  [ -d "$INSTALL_ROOT" ] && [ ! -L "$INSTALL_ROOT" ] || return 1
  [ -d "$INSTALLER_CACHE" ] && [ ! -L "$INSTALLER_CACHE" ] || return 1
  [ -x "${RS3_TRASH_BIN:-/usr/bin/trash}" ]
}

# trash_cache_item PATH : move one direct child of INSTALL_ROOT or INSTALLER_CACHE to the Trash.
# A symlink, a missing path, or anything elsewhere is left alone.
trash_cache_item() {
  local p="$1"
  [ -e "$p" ] && [ ! -L "$p" ] || return 0
  case "$(dirname "$p")" in "$INSTALL_ROOT"|"$INSTALLER_CACHE") ;; *) return 0 ;; esac
  "${RS3_TRASH_BIN:-/usr/bin/trash}" "$p" >/dev/null 2>&1 || true
}

# prune_old_installers : trash every cached RS3 installer except the current pin. Same bar as
# acquire-installer, so a GUI-picked "… (1).exe" with the right sha stays too.
prune_old_installers() {
  prune_root_ok || return 0
  local f
  for f in "$INSTALLER_CACHE"/RaceStudio3-64_*.exe; do
    [ -f "$f" ] || continue
    verify_local_asset "$f" "$RS3_PINNED_FILE" "$RS3_PINNED_SIZE" "$RS3_PINNED_SHA256" && continue
    trash_cache_item "$f"
  done
}

# prune_install_cache : after a finished install, keep only what a reinstall needs. Every DMG
# upgrade left the previous installer behind (~300 MB each), and installs from before the app
# bundled Wine keep a downloaded engine (684 MB) and its tarball that nothing uses any more. The
# engine and tarball only go when this run uses a bundled Wine outside INSTALL_ROOT/wine.
prune_install_cache() {
  prune_old_installers
  [ -n "${RS3_WINE_BIN:-}" ] && [ -x "$RS3_WINE_BIN" ] || return 0
  case "$RS3_WINE_BIN" in "$INSTALL_ROOT/wine/"*) return 0 ;; esac
  prune_root_ok || return 0
  local f
  for f in "$INSTALLER_CACHE"/wine-*.tar.xz; do
    [ -f "$f" ] && trash_cache_item "$f"
  done
  find_wine_binary "$INSTALL_ROOT/wine" >/dev/null || return 0
  trash_cache_item "$INSTALL_ROOT/wine"
}
