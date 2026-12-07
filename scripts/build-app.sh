#!/usr/bin/env bash
#
# build-app.sh — turn the NetScope SwiftPM executable into a signed .app bundle.
#
#   ./scripts/build-app.sh [--debug] [--no-icon] [--open] [--help]
#
# Environment overrides (all optional):
#   APP_SOURCE_DIR   SwiftPM package to build (default: repo root)
#   PRODUCT          executable product name      (default: NetScope)
#   BUILD_DIR        where the .app is written    (default: <root>/build)
#   CONFIGURATION    swift build configuration    (default: release)
#   VERSION          CFBundleShortVersionString   (default: 1.0.0)
#   BUNDLE_ID        CFBundleIdentifier           (default: de.zopyx.netscope)
#   ICON_PATH        .icns to embed               (default: <root>/Artwork/NetScope.icns)
#
# The APP_SOURCE_DIR/PRODUCT pair exists so this script can package any checkout
# of the package (CI, a work/<agent> sandbox, a reviewer's clone) without touching
# the script or the repo layout. On a normal checkout the defaults are correct.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"

APP_SOURCE_DIR="${APP_SOURCE_DIR:-$ROOT}"
PRODUCT="${PRODUCT:-NetScope}"
CONFIGURATION="${CONFIGURATION:-release}"
BUILD_DIR="${BUILD_DIR:-$ROOT/build}"
VERSION="${VERSION:-1.0.0}"
BUNDLE_ID="${BUNDLE_ID:-de.zopyx.netscope}"
ICON_PATH="${ICON_PATH:-$ROOT/Artwork/NetScope.icns}"

OPEN_AFTER=0
USE_ICON=1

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
build-app.sh — build NetScope and assemble build/NetScope.app

Usage: scripts/build-app.sh [options]

Options:
  --debug        Build the debug configuration instead of release
  --no-icon      Do not embed an icon (skips Artwork/NetScope.icns entirely)
  --open         Launch the app after signing it
  -h, --help     Show this help

Environment:
  APP_SOURCE_DIR  SwiftPM package to build        (default: repo root)
  PRODUCT         Executable product name         (default: NetScope)
  BUILD_DIR       Output directory for the .app   (default: <root>/build)
  CONFIGURATION   Swift build configuration       (default: release)
  VERSION         Marketing version               (default: 1.0.0)
  BUNDLE_ID       Bundle identifier               (default: de.zopyx.netscope)
  ICON_PATH       .icns file to embed             (default: <root>/Artwork/NetScope.icns)

The app is signed ad-hoc (\`codesign --sign -\`) and verified with
\`codesign --verify --deep --strict\`. There is no Developer ID requirement, so
Gatekeeper on another Mac will still quarantine it; see Support/ExportOptions-README.md.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --debug)   CONFIGURATION="debug"; shift ;;
        --no-icon) USE_ICON=0; shift ;;
        --open)    OPEN_AFTER=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf '%serror:%s unknown option %s (try --help)\n' "$C_ERR" "$C_OFF" "$1" >&2; exit 2 ;;
    esac
done

# ---------------------------------------------------------------- preconditions
[[ -f "$APP_SOURCE_DIR/Package.swift" ]] \
    || die "no Package.swift in APP_SOURCE_DIR ($APP_SOURCE_DIR). Set APP_SOURCE_DIR to the package root."

# Support/ lives next to scripts/ on a real checkout; fall back to the package
# being built so the script also works from a sandbox that only has scripts/.
SUPPORT_DIR="$ROOT/Support"
[[ -f "$SUPPORT_DIR/Info.plist" ]] || SUPPORT_DIR="$APP_SOURCE_DIR/Support"
[[ -f "$SUPPORT_DIR/Info.plist" ]] || die "Support/Info.plist not found (looked in $ROOT/Support and $APP_SOURCE_DIR/Support)"
ENTITLEMENTS="$SUPPORT_DIR/NetScope.entitlements"
[[ -f "$ENTITLEMENTS" ]] || warn "no entitlements file at $ENTITLEMENTS — signing without entitlements"

for tool in swift codesign plutil otool ditto; do
    command -v "$tool" >/dev/null 2>&1 || die "required tool not found: $tool"
done

APP_NAME="$PRODUCT"
APP_PATH="$BUILD_DIR/$APP_NAME.app"

info "package        $APP_SOURCE_DIR"
info "product        $PRODUCT"
info "configuration  $CONFIGURATION"
info "output         $APP_PATH"

# ---------------------------------------------------------------- version stamp
# CFBundleVersion must be numeric, so the git hash is folded in as a decimal
# suffix: <yyyymmdd>.<hhmm>.<hex-as-int>.
GIT_HASH=""
for candidate in "$APP_SOURCE_DIR" "$ROOT"; do
    if command -v git >/dev/null 2>&1 && git -C "$candidate" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        GIT_HASH="$(git -C "$candidate" rev-parse --short=7 HEAD 2>/dev/null || true)"
        GIT_STATUS="$(git -C "$candidate" status --porcelain 2>/dev/null | head -n 1 || true)"
        [[ -n "$GIT_STATUS" ]] && GIT_HASH="${GIT_HASH}-dirty"
        break
    fi
done
[[ -n "$GIT_HASH" ]] || GIT_HASH="nogit"

HASH_CORE="${GIT_HASH%%-*}"
if [[ "$HASH_CORE" =~ ^[0-9a-f]{4,}$ ]]; then
    HASH_INT=$((16#${HASH_CORE:0:4}))
else
    HASH_INT=0
fi
BUILD_DATE="$(date -u +%Y%m%d.%H%M)"
BUILD_VERSION="${BUILD_DATE}.${HASH_INT}"
BUILD_TIMESTAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

info "version        $VERSION ($BUILD_VERSION), git $GIT_HASH"

# ---------------------------------------------------------------- swift build
info "building…"
pushd "$APP_SOURCE_DIR" >/dev/null
if ! swift build -c "$CONFIGURATION" --product "$PRODUCT"; then
    popd >/dev/null
    die "swift build -c $CONFIGURATION --product $PRODUCT failed"
fi
BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"
popd >/dev/null

BIN="$BIN_DIR/$PRODUCT"
[[ -x "$BIN" ]] || die "build succeeded but no executable at $BIN"
ok "built $BIN"

# ---------------------------------------------------------------- assemble
info "assembling bundle…"
rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"

# Copy the executable and make sure the kernel honours the chmod bits.
ditto "$BIN" "$APP_PATH/Contents/MacOS/$PRODUCT"
chmod 755 "$APP_PATH/Contents/MacOS/$PRODUCT"
[[ -x "$APP_PATH/Contents/MacOS/$PRODUCT" ]] || die "executable was not copied into the bundle"

# SwiftPM emits resource bundles next to the executable. Bundle.module looks for
# them in main bundle Contents/Resources at runtime, so they must move with the
# binary — a missing bundle shows up much later as a fatalError in Bundle.module.
# (No arrays here: macOS /bin/bash 3.2 errors on empty-array expansion under set -u.)
RESOURCE_COUNT=0
for candidate in "$BIN_DIR"/*.bundle "$BIN_DIR"/*.resources; do
    [[ -e "$candidate" ]] || continue
    # ditto keeps the directory structure and file metadata verbatim.
    ditto "$candidate" "$APP_PATH/Contents/Resources/$(basename "$candidate")"
    ok "resource bundle $(basename "$candidate")"
    RESOURCE_COUNT=$((RESOURCE_COUNT + 1))
done
if (( RESOURCE_COUNT == 0 )); then
    warn "SwiftPM produced no *.bundle next to the executable — Bundle.module will fail at runtime if the product declares resources"
fi

# ---------------------------------------------------------------- icon
if (( USE_ICON )); then
    if [[ ! -f "$ICON_PATH" ]]; then
        if [[ -f "$ROOT/scripts/make-icon.swift" ]]; then
            info "icon missing, generating it…"
            swift "$ROOT/scripts/make-icon.swift" >/dev/null || die "make-icon.swift failed"
        fi
    fi
    if [[ -f "$ICON_PATH" ]]; then
        cp -p "$ICON_PATH" "$APP_PATH/Contents/Resources/NetScope.icns"
        ok "icon $(basename "$ICON_PATH") ($(wc -c < "$ICON_PATH" | tr -d ' ') bytes)"
    else
        warn "no icon at $ICON_PATH — the app will use the generic application icon"
    fi
else
    info "icon skipped (--no-icon)"
fi

# PkgInfo is legacy but Finder and some launch services still read it.
printf 'APPL????' > "$APP_PATH/Contents/PkgInfo"

# ---------------------------------------------------------------- Info.plist
info "writing Info.plist…"
cp "$SUPPORT_DIR/Info.plist" "$APP_PATH/Contents/Info.plist"

PB=/usr/libexec/PlistBuddy
[[ -x "$PB" ]] || die "PlistBuddy not found at $PB"
set_plist() { # key value
    "$PB" -c "Set :$1 $2" "$APP_PATH/Contents/Info.plist" >/dev/null 2>&1 \
        || "$PB" -c "Add :$1 string $2" "$APP_PATH/Contents/Info.plist" >/dev/null \
        || die "could not set $1 in Info.plist"
}
set_plist CFBundleShortVersionString "$VERSION"
set_plist CFBundleVersion "$BUILD_VERSION"
set_plist CFBundleIdentifier "$BUNDLE_ID"
set_plist CFBundleExecutable "$PRODUCT"
set_plist CFBundleName "$APP_NAME"
set_plist NSNetScopeBuildHash "$GIT_HASH"
set_plist NSNetScopeBuildDate "$BUILD_TIMESTAMP"
plutil -lint "$APP_PATH/Contents/Info.plist" >/dev/null || die "Info.plist is not a valid property list"
ok "Info.plist valid"

# Extended attributes from the build (quarantine, FinderInfo, resource forks)
# break codesign, so strip them before signing.
xattr -cr "$APP_PATH" 2>/dev/null || true

# ---------------------------------------------------------------- codesign
info "signing (ad-hoc)…"
SIGN_ARGS=(--force --deep --sign - --timestamp=none)
if [[ -f "$ENTITLEMENTS" ]]; then
    SIGN_ARGS+=(--entitlements "$ENTITLEMENTS")
fi
codesign "${SIGN_ARGS[@]}" "$APP_PATH" || die "codesign failed"

if ! codesign --verify --deep --strict --verbose=2 "$APP_PATH"; then
    die "codesign --verify --deep --strict failed"
fi
ok "signature verified"

# ---------------------------------------------------------------- report
echo
info "bundle contents:"
( cd "$(dirname "$APP_PATH")" && find "$APP_NAME.app" -mindepth 1 -print | LC_ALL=C sort | sed 's|^|    |' )

echo
info "bundle size: $(du -sh "$APP_PATH" | cut -f1)"
info "otool -L Contents/MacOS/$PRODUCT:"
otool -L "$APP_PATH/Contents/MacOS/$PRODUCT" | sed 's|^|    |'

echo
info "Info.plist (identity keys):"
/usr/libexec/PlistBuddy -c "Print" "$APP_PATH/Contents/Info.plist" 2>/dev/null \
    | grep -E 'CFBundleIdentifier|CFBundleShortVersionString|CFBundleVersion|LSMinimumSystemVersion|NSNetScopeBuildHash|CFBundleIconFile' \
    | sed 's|^|    |' || true

echo
printf '%s✓ %s is ready%s\n' "$C_OK" "$APP_PATH" "$C_OFF"

if (( OPEN_AFTER )); then
    info "launching…"
    open "$APP_PATH"
    sleep 1
    # Match on the executable path, not the name: another NetScope build (or a
    # shell whose command line mentions it) must not count as our launch.
    RUNNING_PIDS="$(ps -Ao pid=,comm= | awk -v want="$APP_PATH/Contents/MacOS/$PRODUCT" '$2 == want { printf "%s ", $1 }')"
    if [[ -n "${RUNNING_PIDS// /}" ]]; then
        ok "running: PID ${RUNNING_PIDS% } ($APP_PATH)"
    else
        warn "'open' returned but no $PRODUCT process is running (the binary may exit immediately, e.g. a stub target)"
    fi
fi
