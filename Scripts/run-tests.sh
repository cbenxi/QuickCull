#!/usr/bin/env bash
#
# Builds QuickCull, seeds a fresh simulator photo library, and runs the full
# unit + UI test suite. Extra arguments are forwarded to xcodebuild test.
#
#   Scripts/run-tests.sh
#   Scripts/run-tests.sh -only-testing:QuickCullTests
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

DEVICE_NAME="${DEVICE_NAME:-QuickCull-Tests}"
PHOTO_COUNT="${PHOTO_COUNT:-8}"
# How many result bundles to keep, including the one this run is about to write.
# Each bundle is a few megabytes and nothing ever deleted them, so they used to grow without
# bound — 149 of them once filled the disk and stopped the suite from running at all.
KEEP_RESULTS="${KEEP_RESULTS:-5}"
PROJECT="QuickCullApp.xcodeproj"
SCHEME="QuickCull"
DERIVED="build/DerivedData"

log() { printf '==> %s\n' "$*"; }

# 1. Reuse (or create) the dedicated test device.
UDID=$(xcrun simctl list devices available | grep -F "$DEVICE_NAME (" | grep -oE '[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}' | head -n 1 || true)
if [ -z "$UDID" ]; then
    log "Creating simulator $DEVICE_NAME"
    UDID=$(xcrun simctl create "$DEVICE_NAME" "iPhone 17 Pro")
fi

# 2. Reset it so the photo library and permission state are deterministic.
log "Resetting simulator $UDID"
xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true
xcrun simctl erase "$UDID"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b >/dev/null

# 3. Seed photos. UI tests skip themselves when the library is empty.
SEED_DIR="$(mktemp -d)"
trap 'rm -rf "$SEED_DIR"' EXIT
count=0
for image in /System/Library/Desktop\ Pictures/*.heic; do
    [ "$count" -ge "$PHOTO_COUNT" ] && break
    cp "$image" "$SEED_DIR/seed-$count.heic"
    count=$((count + 1))
done
log "Seeding $count photos into the simulator library"
# A freshly erased device accepts addmedia only once its photo services finish starting, and
# bootstatus returns before they do, so retry rather than fail the whole run on the race.
for attempt in $(seq 1 10); do
    if xcrun simctl addmedia "$UDID" "$SEED_DIR"/*.heic >/dev/null 2>&1; then
        break
    fi
    if [ "$attempt" -eq 10 ]; then
        echo "addmedia failed after 10 attempts" >&2
        exit 1
    fi
    sleep 5
done

# 4. Prune old result bundles, keeping the newest KEEP_RESULTS-1 so that this run's bundle
# brings the total to KEEP_RESULTS. Names are timestamped, so a plain sort is chronological.
# Deliberately narrow: only directories directly under build/ whose name matches the exact
# pattern this script writes, never a recursive find or a wildcard rm.
RESULT_DIR="build"
if [ "$KEEP_RESULTS" -gt 0 ]; then
    shopt -s nullglob
    existing=("$RESULT_DIR"/TestResults-*.xcresult)
    shopt -u nullglob
    if [ "${#existing[@]}" -gt 0 ]; then
        # Sorting the array keeps the newest last; drop everything before the tail we keep.
        IFS=$'\n' sorted=($(printf '%s\n' "${existing[@]}" | sort)); unset IFS
        prune_count=$(( ${#sorted[@]} - KEEP_RESULTS + 1 ))
        if [ "$prune_count" -gt 0 ]; then
            log "Pruning $prune_count old result bundle(s), keeping $((KEEP_RESULTS - 1)) plus this run's"
            for (( i = 0; i < prune_count; i++ )); do
                rm -rf "${sorted[$i]}"
            done
        fi
    fi
fi

# 5. Run the suite.
log "Running tests on $DEVICE_NAME ($UDID)"
xcodebuild test \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -destination "platform=iOS Simulator,id=$UDID" \
    -derivedDataPath "$DERIVED" \
    -parallel-testing-enabled NO \
    -resultBundlePath "build/TestResults-$(date +%Y%m%d-%H%M%S).xcresult" \
    "$@"
