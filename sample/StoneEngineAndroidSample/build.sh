#!/bin/bash
# Builds the sample's APK without Gradle: the engine with the Swift SDK for
# Android, the Java with javac and d8, and the APK with aapt2 and apksigner.
#
# Needs:
#   ANDROID_HOME       the Android SDK (build-tools 35, platform 36)
#   ANDROID_NDK_HOME   the Android NDK r30, by default where the SDK manager
#                      puts it
#   SWIFT              the swift of the open-source toolchain the Swift SDK
#                      for Android was built with (6.4.3)
#
# Writes build/StoneEngineSample.apk. `./build.sh install` installs and starts
# it on the device adb is connected to
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
out=${OUT:-$here/build}
ANDROID_HOME=${ANDROID_HOME:-$HOME/Library/Android/sdk}
SWIFT=${SWIFT:-$HOME/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin/swift}
SWIFT_SDK=${SWIFT_SDK:-swift-6.4.3-RELEASE_android}
ANDROID_NDK_HOME=${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/30.0.16248370}
# SwiftPM looks for the NDK under either name
export ANDROID_NDK_HOME ANDROID_NDK_ROOT=$ANDROID_NDK_HOME

tools=$ANDROID_HOME/build-tools/35.0.0
platform=$ANDROID_HOME/platforms/android-36/android.jar
ndk_bin=$(echo "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin)
ndk_lib=$(echo "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/sysroot/usr/lib/aarch64-linux-android)

rm -rf "$out/apk" "$out/classes" "$out/dex"
mkdir -p "$out/apk/lib/arm64-v8a" "$out/classes" "$out/dex"

# The engine, for arm64
# SwiftPM 6.4.3 fails to find the NDK about one time in two, ANDROID_NDK_HOME
# set or not ("No Android NDK is installed at any of the standard
# locations"), and finds it again when asked again
for attempt in 1 2 3 4 5 6 7 8; do
    if "$SWIFT" build -c release --package-path "$here/swift" --product StoneEngineJNI \
        --swift-sdk "$SWIFT_SDK" --triple aarch64-unknown-linux-android29 --static-swift-stdlib \
        --scratch-path "$out/swift"; then
        break
    fi
    [ "$attempt" = 8 ] && exit 1
    echo "build.sh: building the engine again ($attempt)" >&2
done
library=$(find "$out/swift" -name libStoneEngineJNI.so -path '*Release*' | head -1)
"$ndk_bin/llvm-strip" -o "$out/apk/lib/arm64-v8a/libStoneEngineJNI.so" "$library"
cp "$ndk_lib/libc++_shared.so" "$out/apk/lib/arm64-v8a/"

# The Java
javac --release 17 -classpath "$platform" -d "$out/classes" $(find "$here/app/src" -name '*.java')
"$tools/d8" --release --min-api 31 --lib "$platform" --output "$out/dex" $(find "$out/classes" -name '*.class')

# The APK
"$tools/aapt2" link -o "$out/unsigned.apk" --manifest "$here/app/AndroidManifest.xml" -I "$platform"
cp "$out/dex/classes.dex" "$out/apk/"
(cd "$out/apk" && zip -qr "$out/unsigned.apk" classes.dex lib)
"$tools/zipalign" -f -p 4 "$out/unsigned.apk" "$out/aligned.apk"
"$tools/apksigner" sign --ks "$HOME/.android/debug.keystore" --ks-pass pass:android \
    --out "$out/StoneEngineSample.apk" "$out/aligned.apk"
ls -l "$out/StoneEngineSample.apk"

if [ "${1:-}" = install ]; then
    "$ANDROID_HOME/platform-tools/adb" install -r "$out/StoneEngineSample.apk"
    "$ANDROID_HOME/platform-tools/adb" shell am start -n jp.ndc.stone.sample/.MainActivity
fi
