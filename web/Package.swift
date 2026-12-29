// swift-tools-version:5.9
import PackageDescription

// The engine as the WebAssembly module a page loads, and the functions
// JavaScript calls it by (see demo/stone.js). Built by build.sh with the
// Swift SDK for WebAssembly
let package = Package(
    name: "StoneEngineWasm",
    dependencies: [
        .package(name: "stone_engine", path: ".."),
    ],
    targets: [
        .executableTarget(
            name: "StoneEngineWasm",
            dependencies: [
                .product(name: "stone_engine", package: "stone_engine"),
            ],
            linkerSettings: [
                // A library the page calls into, rather than a program it runs
                .unsafeFlags(["-Xclang-linker", "-mexec-model=reactor"]),
            ]
        ),
    ]
)
