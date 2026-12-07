#!/usr/bin/env bash
#
# make-dmg.sh — build NetScope.app and wrap it in a release .dmg with a
# /Applications drop target. The result is verified by mounting it read-only,
# listing the volume and detaching again.
#
#   ./scripts/make-dmg.sh [--no-build] [--out <file.dmg>] [--version <ver>] [--help]
#
# Environment overrides:
#   BUILD_DIR   where NetScope.app and the .dmg live   (default: <root>/build)
#   VERSION     version in the file name               (default: 1.0.0)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"

BUILD_DIR="${BUILD_DIR:-$ROOT/build}"
VERSION="${VERSION:-1.0.0}"
APP_SOURCE_DIR="${APP_SOURCE_DIR:-$ROOT}"
PRODUCT="${PRODUCT:-NetScope}"
VOLUME_NAME="NetScope"
DO_BUILD=1
OUT_DMG=""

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
    cat <<EOF
make-dmg.sh — package NetScope.app into a distributable disk image

Usage: scripts/make-dmg.sh [options]

Options:
  --no-build         Use the existing build/NetScope.app instead of rebuilding
  --out <file.dmg>   Output path (default: build/NetScope-$VERSION.dmg)
  --version <ver>    Version used for the file name and the app (default: 1.0.0)
  -h, --help         Show this help

The image is created with:
  hdiutil create -volname $VOLUME_NAME -srcfolder <stage> -ov -format UDZO -fs HFS+

then mounted read-only and -nobrowse, listed, and detached again. The script
fails if /Volumes/$VOLUME_NAME is still present after detaching.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-build) DO_BUILD=0; shift ;;
        --out)      [[ $# -ge 2 ]] || die "--out needs a path"; OUT_DMG="$2"; shift 2 ;;
        --version)  [[ $# -ge 2 ]] || die "--version needs a value"; VERSION="$2"; shift 2 ;;
        -h|--help)  usage; exit 0 ;;
        *) printf '%serror:%s unknown option %s (try --help)\n' "$C_ERR" "$C_OFF" "$1" >&2; exit 2 ;;
    esac
done

for tool in hdiutil shasum ditto; do
    command -v "$tool" >/dev/null 2>&1 || die "required tool not found: $tool"
done

APP="$BUILD_DIR/NetScope.app"
MOUNT_POINT="/Volumes/$VOLUME_NAME"
STAGE="$BUILD_DIR/.dmg-stage"
OUT_DMG="${OUT_DMG:-$BUILD_DIR/NetScope-$VERSION.dmg}"

cleanup() {
    # Only ever detach the volume this run mounted: the user may legitimately
    # have another NetScope image open, and ejecting it would be hostile.
    if [[ "${MOUNTED_BY_US:-0}" == "1" ]]; then
        hdiutil detach "$MOUNT_POINT" -force >/dev/null 2>&1 || true
    fi
    rm -rf "$STAGE"
}
trap cleanup EXIT INT TERM
MOUNTED_BY_US=0

# Fail before doing any work if a stale volume would shadow our mount point:
# hdiutil silently picks /Volumes/NetScope 1 otherwise.
if [[ -e "$MOUNT_POINT" ]]; then
    die "$MOUNT_POINT already exists — detach it first (hdiutil detach \"$MOUNT_POINT\")"
fi

# ---------------------------------------------------------------- build
if (( DO_BUILD )); then
    info "building app…"
    VERSION="$VERSION" BUILD_DIR="$BUILD_DIR" APP_SOURCE_DIR="$APP_SOURCE_DIR" PRODUCT="$PRODUCT" \
        "$SCRIPT_DIR/build-app.sh" >/dev/null \
        || die "build-app.sh failed"
    ok "app rebuilt"
fi
[[ -d "$APP" ]] || die "no app at $APP — run scripts/build-app.sh first or drop --no-build"

# ---------------------------------------------------------------- stage
info "staging…"
rm -rf "$STAGE"
mkdir -p "$STAGE"
# ditto keeps the signature and resource forks of the signed bundle intact.
ditto "$APP" "$STAGE/NetScope.app"
ln -s /Applications "$STAGE/Applications"
ok "staged $(du -sh "$STAGE/NetScope.app" | cut -f1) app + /Applications symlink"

# ---------------------------------------------------------------- create
mkdir -p "$(dirname "$OUT_DMG")"
rm -f "$OUT_DMG"
info "creating $OUT_DMG"
hdiutil create \
    -volname "$VOLUME_NAME" \
    -srcfolder "$STAGE" \
    -ov \
    -format UDZO \
    -fs HFS+ \
    "$OUT_DMG" >/dev/null || die "hdiutil create failed"

[[ -s "$OUT_DMG" ]] || die "hdiutil reported success but $OUT_DMG is empty/missing"
ok "created $(basename "$OUT_DMG") ($(du -h "$OUT_DMG" | cut -f1))"

# ---------------------------------------------------------------- checksum
SHA_LINE="$(shasum -a 256 "$OUT_DMG")"
info "$SHA_LINE"
printf '%s\n' "$SHA_LINE" > "$OUT_DMG.sha256"
ok "checksum written to $(basename "$OUT_DMG").sha256"

# ---------------------------------------------------------------- verify
info "verifying image…"
ATTACH_LOG="$(hdiutil attach "$OUT_DMG" -readonly -nobrowse -noautoopen)" \
    || die "could not mount $OUT_DMG"
MOUNTED_BY_US=1

# The mount point appears asynchronously; poll briefly for it.
for _ in $(seq 1 50); do
    [[ -d "$MOUNT_POINT" ]] && break
    sleep 0.1
done

if [[ ! -d "$MOUNT_POINT" ]]; then
    printf '%s\n' "$ATTACH_LOG" | sed 's|^|    |'
    hdiutil detach "$OUT_DMG" >/dev/null 2>&1 || true
    die "image mounted but $MOUNT_POINT never appeared"
fi
# Keep only the device/mount lines: hdiutil's checksum chatter is localised.
printf '%s\n' "$ATTACH_LOG" | grep -E '/dev/disk|/Volumes' | sed 's|^|    |' || true

echo
info "contents of $MOUNT_POINT:"
ls -la "$MOUNT_POINT" | sed 's|^|    |'

[[ -d "$MOUNT_POINT/NetScope.app" ]] || die "NetScope.app missing from the image"
[[ -L "$MOUNT_POINT/Applications" ]] || die "Applications symlink missing from the image"
[[ -L "$MOUNT_POINT/Applications" && "$(readlink "$MOUNT_POINT/Applications")" == "/Applications" ]] \
    || die "Applications symlink does not point at /Applications"

# The copy inside the image must still carry a valid signature.
codesign --verify --deep --strict "$MOUNT_POINT/NetScope.app" \
    || die "app inside the image has an invalid signature"
ok "app in image is signed and valid"

info "detaching…"
DETACHED=0
for attempt in 1 2 3 4 5; do
    if hdiutil detach "$MOUNT_POINT" >/dev/null 2>&1; then DETACHED=1; break; fi
    sleep 1
done
(( DETACHED )) || die "could not detach $MOUNT_POINT — run: hdiutil detach \"$MOUNT_POINT\""
MOUNTED_BY_US=0

# Belt and braces: a wedged volume stays visible even after detach returns 0.
if [[ -e "$MOUNT_POINT" ]]; then
    die "$MOUNT_POINT still exists after detaching"
fi
ok "detached, mount point is gone"

rm -rf "$STAGE"
echo
printf '%s✓ %s (%s)%s\n' "$C_OK" "$OUT_DMG" "$(du -h "$OUT_DMG" | cut -f1)" "$C_OFF"
