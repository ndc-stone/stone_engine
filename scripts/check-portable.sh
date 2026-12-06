#!/bin/bash
# Checks that the core of the engine builds without Apple's frameworks, as it
# has to for a platform other than Apple's (Android, say).
#
# 1. Every import of an Apple framework in the core is inside `#if STONE_APPLE`.
#    The build below cannot see this: on a Mac the frameworks are there.
# 2. The core builds without STONE_APPLE, with the Apple types Foundation lets
#    through on a Mac taken away (see Sources/stone_engine/platform/STPortableCheck.swift).
# 3. Where the Swift SDK for Android is installed, the core builds for Android,
#    on FoundationEssentials alone: a Mac has no FoundationEssentials to build
#    on, and the build in 2 cannot see what is only in the whole of Foundation.
#    Set SKIP_ANDROID=1 to leave it out.
#
# Run from anywhere: scripts/check-portable.sh
set -euo pipefail
cd "$(dirname "$0")/.."

status=0
apple='^import (UIKit|AppKit|Cocoa|CoreText|CoreGraphics|QuartzCore|SwiftUI)$'
while IFS= read -r file; do
    # The line each conditional block opens on, and the first Apple import
    # outside an `#if STONE_APPLE` block
    if ! awk -v apple="$apple" '
        /^#if / { depth++; guarded[depth] = ($0 ~ /STONE_APPLE/ && $0 !~ /!STONE_APPLE/) }
        /^#endif/ { delete guarded[depth]; depth-- }
        $0 ~ apple {
            ok = 0
            for (d = 1; d <= depth; d++) if (guarded[d]) ok = 1
            if (!ok) { printf "%s:%d: %s outside #if STONE_APPLE\n", FILENAME, NR, $0; bad = 1 }
        }
        END { exit bad }
    ' "$file"; then
        status=1
    fi
done < <(find Sources/stone_engine -name '*.swift' -not -path '*/view/iOS/*' -not -path '*/view/macOS/*' \
    -not -name 'STPortableCheck.swift')

if [ $status -ne 0 ]; then
    echo "Apple frameworks are imported outside #if STONE_APPLE" >&2
    exit 1
fi

STONE_PORTABLE_CHECK=1 swift build --target stone_engine \
    --scratch-path "${TMPDIR:-/tmp}/stone_engine-portable-check"
echo "The core builds without Apple's frameworks"

# 3. On Android, as android/stone-engine/build-swift.sh builds it
ANDROID_HOME=${ANDROID_HOME:-$HOME/Library/Android/sdk}
ANDROID_NDK_HOME=${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/30.0.16248370}
SWIFT=${SWIFT:-$HOME/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin/swift}
SWIFT_SDK=${SWIFT_SDK:-swift-6.4.3-RELEASE_android}
if [ -n "${SKIP_ANDROID:-}" ] || [ ! -x "$SWIFT" ] || [ ! -d "$ANDROID_NDK_HOME" ] \
    || ! "$SWIFT" sdk list 2>/dev/null | grep -qx "$SWIFT_SDK"; then
    echo "The build for Android is skipped: no Swift SDK for Android here"
    exit 0
fi
export ANDROID_HOME ANDROID_NDK_HOME ANDROID_NDK_ROOT=$ANDROID_NDK_HOME

# SwiftPM sometimes says it finds no NDK where there is one, and is right
# the next time
for attempt in 1 2 3 4 5 6 7 8; do
    if "$SWIFT" build --target stone_engine --swift-sdk "$SWIFT_SDK" \
        --triple aarch64-unknown-linux-android29 \
        --scratch-path "${TMPDIR:-/tmp}/stone_engine-portable-check-android"; then
        break
    fi
    [ "$attempt" = 8 ] && exit 1
    echo "check-portable.sh: building for Android again ($attempt)" >&2
done
echo "The core builds for Android on FoundationEssentials"
