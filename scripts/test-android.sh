#!/bin/bash
# Runs the engine's tests on an Android device or emulator, with its fonts
# (Noto Sans CJK, Roboto, Noto Color Emoji): builds them with the Swift SDK
# for Android, pushes them with the Swift libraries they need to
# /data/local/tmp, and runs them in adb shell. The device need not be
# unlocked.
#
#   scripts/test-android.sh                          all of them
#   scripts/test-android.sh stone_engineTests.STLayoutSnapshotTests
#   SNAPSHOT_RECORD=1 scripts/test-android.sh stone_engineTests.STLayoutSnapshotTests
#                                                    writes what the device
#                                                    lays out to
#                                                    __Snapshots__/android
#
# Needs, as android/stone-engine/build-swift.sh does:
#   ANDROID_HOME, ANDROID_NDK_HOME, SWIFT, SWIFT_SDK
#   ANDROID_SERIAL     the device, when more than one is connected
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
scratch=${SCRATCH:-$root/.build/android-tests}
ANDROID_HOME=${ANDROID_HOME:-$HOME/Library/Android/sdk}
ANDROID_NDK_HOME=${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/30.0.16248370}
SWIFT=${SWIFT:-$HOME/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin/swift}
SWIFT_SDK=${SWIFT_SDK:-swift-6.4.3-RELEASE_android}
export ANDROID_HOME ANDROID_NDK_HOME ANDROID_NDK_ROOT=$ANDROID_NDK_HOME
adb=$ANDROID_HOME/platform-tools/adb
snapshots=$root/Tests/stone_engineTests/__Snapshots__
device_dir=/data/local/tmp/stone-engine-tests

# XCTest comes as a shared library only, so the tests are linked against
# the Swift libraries dynamically and those go to the device with them.
# SwiftPM 6.4.3 fails to find the NDK now and then (see build-swift.sh)
for attempt in 1 2 3 4 5 6 7 8; do
    if "$SWIFT" build --build-tests --package-path "$root" --swift-sdk "$SWIFT_SDK" \
        --triple aarch64-unknown-linux-android29 --scratch-path "$scratch"; then
        break
    fi
    [ "$attempt" = 8 ] && exit 1
    echo "test-android.sh: building the tests again ($attempt)" >&2
done

products=$(dirname "$(find "$scratch" -name stone_engineTests-test-runner -type f | head -1)")
swift_libs=$(find ~/Library/org.swift.swiftpm/swift-sdks/"$SWIFT_SDK".artifactbundle -path "*swift-aarch64/android" -type d | head -1)
cxx_lib=$(echo "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so)

"$adb" shell "rm -rf $device_dir/__Snapshots__ && mkdir -p $device_dir/lib"
"$adb" push -q --sync "$swift_libs"/*.so "$cxx_lib" "$device_dir/lib/" > /dev/null
"$adb" push -q "$products/stone_engineTests-test-runner" "$products/stone_engineTests.so" "$device_dir/" > /dev/null
"$adb" push -q "$snapshots" "$device_dir/" > /dev/null

record=${SNAPSHOT_RECORD:+SNAPSHOT_RECORD=1}
log=$(mktemp)
status=0
"$adb" shell "cd $device_dir && LD_LIBRARY_PATH=$device_dir:$device_dir/lib TMPDIR=$device_dir \
    STONE_SNAPSHOTS=$device_dir/__Snapshots__ $record ./stone_engineTests-test-runner $*" 2>&1 | tee "$log" || status=$?

# Recording: the tests print what they laid out, each line after a §
if [ -n "$record" ] && grep -q '^§' "$log"; then
    mkdir -p "$snapshots/android"
    sed -n 's/^§//p' "$log" | tr -d '\r' | sed '$ {/^$/d;}' > "$snapshots/android/layout.txt"
    echo "test-android.sh: wrote $snapshots/android/layout.txt" >&2
fi
rm -f "$log"

# adb shell passes the exit status of the command on
exit $status
