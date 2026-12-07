#!/usr/bin/env bash
#
# snapshot.sh — rebuild the app and render its UI snapshots into build/snapshots/.
#
# The UI target is expected to implement:
#   NetScope --snapshot <path.png>        dark appearance
#   NetScope --snapshot-light <path.png>  light appearance
#
# If the binary does not implement those flags yet (integration hasn't landed
# them, or the target is a stub), this script prints that and exits 0 — running
# it before the UI exists must never break a build or a CI job.
#
#   ./scripts/snapshot.sh [--no-build] [--help]
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"

BUILD_DIR="${BUILD_DIR:-$ROOT/build}"
APP_SOURCE_DIR="${APP_SOURCE_DIR:-$ROOT}"
PRODUCT="${PRODUCT:-NetScope}"
SNAPSHOT_TIMEOUT="${SNAPSHOT_TIMEOUT:-25}"
DO_BUILD=1

if [[ -t 1 ]]; then
    C_INFO=$'\033[1;34m'; C_WARN=$'\033[1;33m'; C_ERR=$'\033[1;31m'; C_OK=$'\033[1;32m'; C_OFF=$'\033[0m'
else
    C_INFO=''; C_WARN=''; C_ERR=''; C_OK=''; C_OFF=''
fi
info() { printf '%s==>%s %s\n' "$C_INFO" "$C_OFF" "$*"; }
ok()   { printf '%s ✓ %s %s\n' "$C_OK" "$C_OFF" "$*"; }
warn() { printf '%swarning:%s %s\n' "$C_WARN" "$C_OFF" "$*" >&2; }
die()  { printf '%serror:%s %s\n' "$C_ERR" "$C_OFF" "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
snapshot.sh — render NetScope UI snapshots

Usage: scripts/snapshot.sh [options]

Options:
  --no-build     Use the existing build/NetScope.app instead of rebuilding
  -h, --help     Show this help

Output: build/snapshots/dark.png and build/snapshots/light.png

Environment:
  SNAPSHOT_TIMEOUT  seconds to wait for a PNG before giving up (default: 25)
  APP_SOURCE_DIR    package to build (default: repo root)
  BUILD_DIR         app/snapshot directory (default: <root>/build)
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-build) DO_BUILD=0; shift ;;
        -h|--help)  usage; exit 0 ;;
        *) printf '%serror:%s unknown option %s (try --help)\n' "$C_ERR" "$C_OFF" "$1" >&2; exit 2 ;;
    esac
done

APP="$BUILD_DIR/$PRODUCT.app"
BIN="$APP/Contents/MacOS/$PRODUCT"
OUT_DIR="$BUILD_DIR/snapshots"

if (( DO_BUILD )); then
    info "building app…"
    APP_SOURCE_DIR="$APP_SOURCE_DIR" PRODUCT="$PRODUCT" BUILD_DIR="$BUILD_DIR" \
        "$SCRIPT_DIR/build-app.sh" >/dev/null || die "build-app.sh failed"
fi
[[ -x "$BIN" ]] || die "no executable at $BIN — run scripts/build-app.sh first"

mkdir -p "$OUT_DIR"

# Launch the app with one snapshot flag and wait for the file to appear. The app
# may keep running after writing (it is a GUI process), so it is killed once the
# PNG exists.
render() { # flag outfile -> 0 on success
    local flag="$1" outfile="$2" pid waited=0
    rm -f "$outfile"
    "$BIN" "$flag" "$outfile" >/dev/null 2>&1 &
    pid=$!
    while (( waited < SNAPSHOT_TIMEOUT * 10 )); do
        if [[ -s "$outfile" ]]; then
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
            return 0
        fi
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
        waited=$((waited + 1))
    done
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    [[ -s "$outfile" ]] && return 0
    return 1
}

info "rendering snapshots into $OUT_DIR"
if ! render --snapshot "$OUT_DIR/dark.png"; then
    printf '%sno snapshot support:%s %s did not produce a PNG for --snapshot.\n' "$C_WARN" "$C_OFF" "$PRODUCT"
    printf '  The UI target has not implemented --snapshot/--snapshot-light yet;\n'
    printf '  nothing to do. This is expected before integration and is not an error.\n'
    exit 0
fi
ok "dark   $OUT_DIR/dark.png"

if render --snapshot-light "$OUT_DIR/light.png"; then
    ok "light  $OUT_DIR/light.png"
else
    warn "$PRODUCT did not produce a light snapshot (--snapshot-light); dark snapshot kept"
    exit 0
fi

echo
printf '%s✓ snapshots:%s\n' "$C_OK" "$C_OFF"
printf '  %s\n  %s\n' "$OUT_DIR/dark.png" "$OUT_DIR/light.png"
