// swift-tools-version:5.9
import PackageDescription

// The core of the engine is built against CoreText and CoreGraphics on Apple's
// platforms, which `STONE_APPLE` says, and without them anywhere else.
//
// `STONE_PORTABLE_CHECK=1 swift build --target stone_engine` builds the core
// on a Mac as it would be built elsewhere: without `STONE_APPLE`, without the
// views, and with the Apple types Foundation lets through on a Mac taken away
// (see STPortableCheck.swift), so that whatever still leans on them fails to
// build here rather than on another platform
let isPortableCheck = Context.environment["STONE_PORTABLE_CHECK"] != nil

// `STONE_OPENTYPE_FONTS=1 swift test` measures the text from the font files,
// as it is measured on platforms without CoreText, and draws it with
// CoreText, so that the two can be held against each other by the tests
let readsFontFiles = Context.environment["STONE_OPENTYPE_FONTS"] != nil

let engineSettings: [SwiftSetting] = isPortableCheck
    ? [.define("STONE_PORTABLE_CHECK")]
    : [.define("STONE_APPLE", .when(platforms: [.iOS, .macOS]))]
        + (readsFontFiles ? [.define("STONE_OPENTYPE_FONTS")] : [])

let package = Package(
    name: "stone_engine",
    platforms: [
        .iOS(.v17), .macOS(.v14)
    ],
    products: [
        .library(
            name: "stone_engine",
            targets: ["stone_engine"]
        ),
        .library(
            name: "StoneEngineSwiftUI",
            targets: ["StoneEngineSwiftUI"]
        ),
    ],
    targets: [
        .target(
            name: "stone_engine",
            dependencies: [
                .target(name: "CStoneAndroid", condition: .when(platforms: [.android])),
            ],
            exclude: isPortableCheck ? ["view/iOS", "view/macOS"] : [],
            swiftSettings: engineSettings,
            linkerSettings: [
                .linkedLibrary("android", .when(platforms: [.android])),
                // Swift's concurrency runs on libdispatch there, which
                // Foundation would bring in and FoundationEssentials does not
                .linkedLibrary("dispatch", .when(platforms: [.android])),
                .linkedLibrary("BlocksRuntime", .when(platforms: [.android])),
            ]
        ),
        // Where the fonts of Android are, from the NDK
        .target(
            name: "CStoneAndroid"
        ),
        .target(
            name: "StoneEngineSwiftUI",
            dependencies: ["stone_engine"]
        ),
        .testTarget(
            name: "StoneEngineSwiftUITests",
            dependencies: ["StoneEngineSwiftUI"]
        ),
        .testTarget(
            name: "stone_engineTests",
            dependencies: ["stone_engine"],
            exclude: ["__Snapshots__"]
        ),
    ]
)
