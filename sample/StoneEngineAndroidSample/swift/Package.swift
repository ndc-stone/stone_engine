// swift-tools-version:5.9
import PackageDescription

// The engine as a library Android loads, and the few functions Java calls it
// by. Built by build.sh with the Swift SDK for Android
let package = Package(
    name: "StoneEngineJNI",
    products: [
        .library(name: "StoneEngineJNI", type: .dynamic, targets: ["StoneEngineJNI"]),
    ],
    dependencies: [
        .package(name: "stone_engine", path: "../../.."),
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
