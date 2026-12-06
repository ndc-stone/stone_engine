#!/bin/bash
# Checks that the core of the engine builds without Apple's frameworks, as it
# has to for a platform other than Apple's (Android, say).
#
# 1. Every import of an Apple framework in the core is inside `#if STONE_APPLE`.
#    The build below cannot see this: on a Mac the frameworks are there.
# 2. The core builds without STONE_APPLE, with the Apple types Foundation lets
#    through on a Mac taken away (see Sources/stone_engine/platform/STPortableCheck.swift).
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
