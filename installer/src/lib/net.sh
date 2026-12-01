# lib/net.sh — downloads + string validation. HTTPS-only, size/sha-verified, atomic.
#
# Rules from the debate:
#   - HTTPS only. Reject anything else before it reaches curl.
#   - Download to *.partial; resume only if the partial is <= expected; size-(and sha-)verify;
#     then atomic mv into place. Fall back on ANY non-200 (covers GitHub 403 rate-limit), not
#     just connection failure.
#   - All scraped strings validated against strict regexes before they touch a filename/URL/argv.
#   - Array argv only; no eval, no built command strings.

https_guard() {  # <url>
  case "$1" in
    https://*) return 0 ;;
    *) ui_error "Refusing non-HTTPS URL: $1"; return 1 ;;
  esac
}

validate_version() {  # <s> : e.g. 11.9 or 3.83.20
  printf '%s' "$1" | grep -Eq '^[0-9]+(\.[0-9]+){1,3}$'
}

validate_wine_asset() {  # <s> : wine-staging-11.9-macos-x64.tar.xz
  printf '%s' "$1" | grep -Eq '^wine-(staging|devel|stable)-[0-9.]+-macos-x64\.tar\.xz$'
}

validate_rs3_asset() {  # <s> : RaceStudio3-64_38320_..._145224.exe
  printf '%s' "$1" | grep -Eq '^RaceStudio3-64_[0-9]+(_[0-9]+){3,}\.exe$'
}

# set_curl_opts <url> -> sets the CURL_OPTS array for fetching <url>. AiM URLs also get the
# request shape of RS3's WebUpdater (HTTP/1.1 + AIM_HTTP_UA, see pins.env); without it AiM's
# site answers 403. The array is never empty, so "${CURL_OPTS[@]}" is safe under bash 3.2 set -u.
set_curl_opts() {  # <url>
  CURL_OPTS=(--proto '=https')
  case "$1" in
    https://www.aim-sportline.com/*) CURL_OPTS+=(--http1.1 -A "$AIM_HTTP_UA") ;;
  esac
}

# rs3_url_from_html <html> <filename> -> prints the first https href for <filename> in <html>.
# Pure (no network) so it's unit-testable. Exact-filename only, so even when the page lists
# several versions we return the SAME file the pin names — the caller re-verifies size+sha.
rs3_url_from_html() {  # <html> <filename>
  local html="$1" file="$2" esc
  validate_rs3_asset "$file" || return 1     # filename is safe to embed in the regex below
  esc="$(printf '%s' "$file" | sed 's/\./\\./g')"   # only '.' is regex-special in the asset name
  printf '%s' "$html" | grep -oE "https://[^\"' ]*${esc}" | head -1
}

# rs3_url_from_page <page_url> <filename> -> prints the page's live href for <filename>.
# The hardcoded RS3_PINNED_URL path can go stale even when the file itself is unchanged:
# AiM moves the installer between server directories without renaming it. We scrape the
# download page for the SAME filename and return its current URL.
rs3_url_from_page() {  # <page_url> <filename>
  local page="$1" file="$2" html
  validate_rs3_asset "$file" || return 1
  https_guard "$page" || return 1
  set_curl_opts "$page"
  html="$(curl "${CURL_OPTS[@]}" -fsSL --compressed --max-time 60 "$page" 2>/dev/null)" || return 1
  rs3_url_from_html "$html" "$file"
}

# file_size <path> -> bytes (BSD stat)
file_size() { stat -f %z "$1" 2>/dev/null || echo 0; }

# sha256 <path> -> hex
sha256() { shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1; }

# download_verified <url> <dest> <expected_size> [expected_sha256] [timeout]
# Returns 0 on a verified file at <dest>; nonzero (and leaves no partial in place) otherwise.
download_verified() {
  local url="$1" dest="$2" want_size="$3" want_sha="${4:-}" tmo="${5:-1200}"
  https_guard "$url" || return 1
  local part="$dest.partial"

  # Already have a verified file? skip.
  if [ -f "$dest" ]; then
    if [ "$(file_size "$dest")" = "$want_size" ]; then
      if [ -z "$want_sha" ] || [ "$(sha256 "$dest")" = "$want_sha" ]; then return 0; fi
    fi
    rm -f "$dest"
  fi

  # Decide whether to resume: partial must be <= expected size, else restart clean.
  if [ -f "$part" ]; then
    local psz; psz="$(file_size "$part")"
    if [ "$psz" -gt "$want_size" ] 2>/dev/null; then rm -f "$part"; fi
  fi

  # -f: fail (nonzero) on HTTP >=400 so a 403/404 body is never saved as the file.
  # -C -: resume the partial. --max-time bounds the whole transfer.
  set_curl_opts "$url"
  if ! watchdog "$tmo" curl "${CURL_OPTS[@]}" -fSL -C - --max-time "$tmo" \
        -o "$part" "$url"; then
    ui_warn "download failed or non-200 for $url"
    return 1
  fi

  # Verify size.
  if [ "$(file_size "$part")" != "$want_size" ]; then
    ui_warn "size mismatch for $url (got $(file_size "$part"), want $want_size)"
    rm -f "$part"; return 1
  fi
  # Verify sha if we have one.
  if [ -n "$want_sha" ]; then
    if [ "$(sha256 "$part")" != "$want_sha" ]; then
      ui_warn "sha256 mismatch for $url"
      rm -f "$part"; return 1
    fi
  fi
  mv -f "$part" "$dest"
}

# is_dedup_name <basename> <want_name> : true when basename is want_name plus a browser's
# duplicate-download suffix before the extension: " (N)", "(N)", "-N" or " N".
is_dedup_name() {
  local base="$1" stem="${2%.*}" ext="${2##*.}" mid
  case "$base" in "$stem"*".$ext") ;; *) return 1 ;; esac
  mid="${base#"$stem"}"; mid="${mid%".$ext"}"
  printf '%s' "$mid" | grep -Eq '^( ?\([0-9]+\)|[ -][0-9]+)$'
}

# adopt_local_installer <verified path> : prints the path to install from. One that isn't directly
# in $INSTALLER_CACHE (a hand-edited or older config.env, a cache subfolder) is copied to the pinned
# name there, because --reinstall forgets INSTALLER_EXE and later lookups only check the cache root
# and Downloads (issue #82). The copy goes through a scratch folder and replaces the cache entry
# only once it verifies, so a failed copy (full disk) never removes a good one; then the original
# path is printed and the install still works.
adopt_local_installer() {
  local c="$1" want="$INSTALLER_CACHE/$RS3_PINNED_FILE" tmpd
  if [ "$(dirname "$c")" = "$INSTALLER_CACHE" ]; then printf '%s\n' "$c"; return 0; fi
  # Only over nothing or a regular file: mv onto a directory drops the copy inside it.
  if [ -e "$want" ] && [ ! -f "$want" ]; then printf '%s\n' "$c"; return 0; fi
  tmpd="$INSTALLER_CACHE/.adopt.$$"
  if mkdir -p "$tmpd" && ditto "$c" "$tmpd/$RS3_PINNED_FILE" 2>/dev/null \
     && verify_local_asset "$tmpd/$RS3_PINNED_FILE" "$RS3_PINNED_FILE" "$RS3_PINNED_SIZE" "$RS3_PINNED_SHA256" \
     && mv -f "$tmpd/$RS3_PINNED_FILE" "$want" \
     && verify_local_asset "$want" "$RS3_PINNED_FILE" "$RS3_PINNED_SIZE" "$RS3_PINNED_SHA256"; then
    c="$want"
  fi
  rm -rf "$tmpd" 2>/dev/null || true
  printf '%s\n' "$c"
}

# verify_local_asset <path> <want_name> <want_size> [want_sha256]
# True only when the file on disk IS the asset we mean to install. Every path that produces an
# installer WITHOUT downloading it — a filename remembered in config.env, a file the user picked in
# the GUI, one found in ~/Downloads — goes through this, so none of them can smuggle in a different
# (or corrupt) build than download_verified would have accepted. Name is checked as well as bytes:
# a correct-looking file of the WRONG VERSION is the failure this exists to stop.
#
# One loosening: a browser that finds the file already in Downloads saves the new copy under a dedup
# name (Chrome "x (1).exe", Firefox "x(1).exe", Safari "x-1.exe" or "x 2.exe"). That name no longer
# proves the version, so it is accepted only when a sha is given and matches (issue #43).
verify_local_asset() {
  local p="$1" name="$2" want_size="$3" want_sha="${4:-}" base
  case "$p" in *$'\n'*) return 1 ;; esac
  [ -f "$p" ] || return 1
  base="$(basename "$p")"
  if [ "$base" != "$name" ]; then
    [ -n "$want_sha" ] && is_dedup_name "$base" "$name" || return 1
  fi
  [ "$(file_size "$p")" = "$want_size" ] || return 1
  [ -z "$want_sha" ] || [ "$(sha256 "$p")" = "$want_sha" ]
}
