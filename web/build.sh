#!/bin/bash
# Builds the engine for the web with the Swift SDK for WebAssembly, and puts
# the module, stripped, beside the demo page (demo/stone_engine.wasm).
#
# Needs:
#   SWIFT       the swift of the open-source toolchain the Swift SDK for
#               WebAssembly was built with (6.4.3)
#   SWIFT_SDK   that SDK, as `swift sdk list` names it
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
scratch=${SCRATCH:-$here/.build}
toolchain=${TOOLCHAIN:-$HOME/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin}
SWIFT=${SWIFT:-$toolchain/swift}
SWIFT_SDK=${SWIFT_SDK:-swift-6.4.3-RELEASE_wasm}

"$SWIFT" build -c release --package-path "$here" --product StoneEngineWasm \
    --swift-sdk "$SWIFT_SDK" --scratch-path "$scratch"

module=$(find "$scratch" -name StoneEngineWasm.wasm -ipath "*release*" | head -1)
"$toolchain/llvm-objcopy" --strip-all "$module" "$here/demo/stone_engine.wasm"
ls -l "$here/demo/stone_engine.wasm"
