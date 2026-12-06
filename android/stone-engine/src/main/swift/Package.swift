// swift-tools-version:5.9
import PackageDescription

// The engine as the library Android loads, and the functions Kotlin calls it
// by (see StoneNative.kt). Built by build-swift.sh with the Swift SDK for
// Android, for the library module to carry
let package = Package(
    name: "StoneEngineJNI",
    products: [
        .library(name: "StoneEngineJNI", type: .dynamic, targets: ["StoneEngineJNI"]),
    ],
    dependencies: [
        .package(name: "stone_engine", path: "../../../../.."),
    ],
    targets: [
        .target(name: "CJNI"),
        .target(
            name: "StoneEngineJNI",
            dependencies: [
                "CJNI",
                .product(name: "stone_engine", package: "stone_engine"),
            ]
        ),
    ]
)
