#!/bin/bash
# Builds the engine for Android with the Swift SDK for Android, and puts it,
# stripped, with the C++ library it needs, where the library module packs its
# native libraries (src/main/jniLibs). Run by the module's buildSwift task.
#
# Needs:
#   ANDROID_HOME       the Android SDK
#   ANDROID_NDK_HOME   the Android NDK r30, by default where the SDK manager
#                      puts it
#   SWIFT              the swift of the open-source toolchain the Swift SDK
#                      for Android was built with (6.4.3)
#   CONFIGURATION      release (the default) or debug
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
package=$here/src/main/swift
jni_libs=$here/src/main/jniLibs/arm64-v8a
scratch=${SCRATCH:-$here/build/swift}
configuration=${CONFIGURATION:-release}
ANDROID_HOME=${ANDROID_HOME:-$HOME/Library/Android/sdk}
ANDROID_NDK_HOME=${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/30.0.16248370}
SWIFT=${SWIFT:-$HOME/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin/swift}
SWIFT_SDK=${SWIFT_SDK:-swift-6.4.3-RELEASE_android}
export ANDROID_HOME ANDROID_NDK_HOME ANDROID_NDK_ROOT=$ANDROID_NDK_HOME

ndk_bin=$(echo "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin)
ndk_lib=$(echo "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/sysroot/usr/lib/aarch64-linux-android)

# SwiftPM 6.4.3 fails to find the NDK about one time in two, ANDROID_NDK_HOME
# set or not ("No Android NDK is installed at any of the standard
# locations"), and finds it again when asked again
for attempt in 1 2 3 4 5 6 7 8; do
    if "$SWIFT" build -c "$configuration" --package-path "$package" --product StoneEngineJNI \
        --swift-sdk "$SWIFT_SDK" --triple aarch64-unknown-linux-android29 --static-swift-stdlib \
        --scratch-path "$scratch"; then
        break
    fi
    [ "$attempt" = 8 ] && exit 1
    echo "build-swift.sh: building the engine again ($attempt)" >&2
done

library=$(find "$scratch" -name libStoneEngineJNI.so -ipath "*$configuration*" | head -1)
mkdir -p "$jni_libs"
"$ndk_bin/llvm-strip" -o "$jni_libs/libStoneEngineJNI.so" "$library"
"$ndk_bin/llvm-strip" -o "$jni_libs/libc++_shared.so" "$ndk_lib/libc++_shared.so"
