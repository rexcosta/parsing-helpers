// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "ParsingHelpers",
    platforms: [
        .macOS(.v26),
        .iOS(.v26)
    ],
    products: [
        .library(name: "ParserCore", targets: ["ParserCore"]),
    ],
    targets: [
        // MARK: - Library Targets
        .target(name: "ParserCore"),

        // MARK: - Test Utility Target
        .target(name: "ParserTestUtilities", dependencies: ["ParserCore"], path: "Tests/ParserTestUtilities"),

        // MARK: - Test Targets
        .testTarget(name: "ParserCoreTests", dependencies: ["ParserCore", "ParserTestUtilities"]),
    ],
    swiftLanguageModes: [.v6]
)
