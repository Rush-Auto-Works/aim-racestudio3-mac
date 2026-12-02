#!/bin/bash
# unit-uninstall-daemon.sh — the generated uninstall.sh must tear down the aim-bridge root daemon.
# Sources installer-core.sh with the harmless `help` action (its dispatch just prints usage), then
# calls write_uninstall_script with sandbox paths and asserts the emitted script boots out the
# daemon by its exact label and still removes the engine.
_T_NAME="unit-uninstall-daemon"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/harness.sh"

LABEL="com.rushautoworks.racestudio3.bridge"

# Define the engine's functions without running an install. `help` -> usage() only.
# shellcheck source=/dev/null
. "$SRC_DIR/installer-core.sh" help >/dev/null 2>&1 || true

assert_true "type write_uninstall_script >/dev/null 2>&1" "write_uninstall_script is defined"

# Point the generator at the sandbox (installer-core's own init set these to real paths on source).
INSTALL_ROOT="$SANDBOX/engine"; mkdir -p "$INSTALL_ROOT/bin"
LAUNCHER_APP="$SANDBOX/AiM/RaceStudio 3.app"
UNINSTALL_APP="$SANDBOX/AiM/Uninstall RaceStudio 3.app"
IMPORT_APP="$SANDBOX/AiM/Import RaceStudio 3 Data.app"
APPS_DIR="$SANDBOX/AiM"
DATA_DIR="$SANDBOX/AIM_SPORT"

# Writing the script must not run anything from its text. The heredoc is unquoted, so a backtick
# in a comment is a command substitution: one used to run `( sleep 2; rm -rf "$APPS" ) &` at
# install time, and only set -u stopped it. With APPS set to a decoy, that would delete the decoy.
DECOY="$SANDBOX/decoy"; mkdir -p "$DECOY"
ERR="$(APPS="$DECOY" write_uninstall_script 2>&1 >/dev/null)"
sleep 3   # outlast the old background "sleep 2"
U="$INSTALL_ROOT/bin/uninstall.sh"
assert_eq "$ERR" "" "writing uninstall.sh prints no errors"
assert_true "[ -d '$DECOY' ]" "writing uninstall.sh deletes nothing"
assert_true "grep -Fq '\`do shell script\`' '$U'" "comment backticks are written literally"

assert_file "$U"
assert_true "[ -x '$U' ]"                                             "uninstall.sh is executable"
assert_true "grep -Fq 'launchctl bootout system/$LABEL' '$U'"        "boots out the daemon by label"
assert_true "grep -q 'wineserver' '$U' || true; grep -q 'rm -rf' '$U'" "still removes the engine"
# bootout must precede the rm that deletes the daemon binary (stop before delete)
bo="$(grep -n 'launchctl bootout' "$U" | head -1 | cut -d: -f1)"
rmln="$(grep -n '^rm -rf "\$@"' "$U" | head -1 | cut -d: -f1)"
assert_true "[ -n '$bo' ] && [ -n '$rmln' ] && [ '$bo' -lt '$rmln' ]"  "bootout runs before the engine rm"
# the generated script must be valid bash
assert_true "bash -n '$U'"                                            "generated uninstall.sh parses"

# --- the admin uninstall.sh never deletes a path that is empty, shallow, or a top-level folder ---
# Generated with a fake HOME and run with launchctl stubbed, so a failed guard can only hit the sandbox.
FAKEHOME="$SANDBOX/fakehome"; mkdir -p "$FAKEHOME/Documents" "$SANDBOX/stub"
printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/stub/launchctl"; chmod +x "$SANDBOX/stub/launchctl"
gen_and_run() { # <root> <apps> <data> [--remove-data]
  ( HOME="$FAKEHOME"; INSTALL_ROOT="$SANDBOX/engine"; APPS_DIR="$2"; DATA_DIR="$3"
    write_uninstall_script
    sed "s#^ROOT=.*#ROOT=\"$1\"#" "$U" > "$U.t" && mv "$U.t" "$U" && chmod +x "$U" )
  PATH="$SANDBOX/stub:$PATH" bash "$U" "${4:-}" >/dev/null 2>&1
}
: > "$FAKEHOME/Documents/keep.txt"
gen_and_run "" "" "$FAKEHOME/Documents" --remove-data
assert_file "$FAKEHOME/Documents/keep.txt"
gen_and_run "$FAKEHOME" "$FAKEHOME/" "$FAKEHOME/Documents/" --remove-data
assert_file "$FAKEHOME/Documents/keep.txt"
gen_and_run "$FAKEHOME/x/../" "$FAKEHOME/Documents" "$FAKEHOME" --remove-data
assert_true "[ -d '$FAKEHOME' ] && [ -f '$FAKEHOME/Documents/keep.txt' ]" "uninstall.sh: .. paths and the home folder are refused"
# One refused target means nothing goes, and the script fails instead of reporting success.
mkdir -p "$SANDBOX/RaceStudio3/prefix"
gen_and_run "$SANDBOX/RaceStudio3" "$FAKEHOME/Documents" "$FAKEHOME/Documents/AIM_SPORT"
OUT="$(PATH="$SANDBOX/stub:$PATH" bash "$U" 2>&1)"; RC=$?
assert_true "[ $RC -ne 0 ]" "uninstall.sh: a refused target exits non-zero"
assert_true "[ -d '$SANDBOX/RaceStudio3/prefix' ]" "uninstall.sh: a refused target leaves the valid ones too"
assert_false "printf '%s' \"\$OUT\" | grep -q 'Removed RaceStudio 3'" "uninstall.sh: no success message after a refusal"
mkdir -p "$FAKEHOME/Pictures"; : > "$FAKEHOME/Pictures/p.jpg"
gen_and_run "$SANDBOX/RaceStudio3" "$SANDBOX/AiM" "$FAKEHOME/Pictures" --remove-data
assert_file "$FAKEHOME/Pictures/p.jpg"
# A real install still goes: engine, AiM folder, and the data folder when asked.
gen_and_run "$SANDBOX/RaceStudio3" "$SANDBOX/AiM" "$FAKEHOME/Documents/AIM_SPORT"
assert_true "PATH='$SANDBOX/stub:$PATH' bash '$U' | grep -qx 'Removed RaceStudio 3.'" "uninstall.sh: says data kept when not asked to remove it"
mkdir -p "$SANDBOX/RaceStudio3/prefix" "$SANDBOX/AiM/App.app" "$FAKEHOME/Documents/AIM_SPORT"
gen_and_run "$SANDBOX/RaceStudio3" "$SANDBOX/AiM" "$FAKEHOME/Documents/AIM_SPORT" --remove-data
assert_absent "$SANDBOX/RaceStudio3"
assert_absent "$SANDBOX/AiM"
assert_absent "$FAKEHOME/Documents/AIM_SPORT"
assert_file "$FAKEHOME/Documents/keep.txt"

finish
