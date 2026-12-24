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
        .library(name: "JsonParser", targets: ["JsonParser"]),
        .library(name: "CsvParser", targets: ["CsvParser"]),
        .library(name: "XmlParser", targets: ["XmlParser"]),
        .library(name: "YamlParser", targets: ["YamlParser"]),
        .library(name: "SqlParser", targets: ["SqlParser"]),
        .library(name: "MarkdownParser", targets: ["MarkdownParser"]),
        .library(name: "DbmlParser", targets: ["DbmlParser"]),
        .library(name: "RtfParser", targets: ["RtfParser"]),
        .library(name: "MermaidCore", targets: ["MermaidCore"]),
    ],
    targets: [
        // MARK: - Library Targets
        .target(name: "ParserCore"),
        .target(name: "JsonParser", dependencies: ["ParserCore"]),
        .target(name: "CsvParser", dependencies: ["ParserCore"]),
        .target(name: "XmlParser", dependencies: ["ParserCore"]),
        .target(name: "YamlParser", dependencies: ["ParserCore"]),
        .target(name: "SqlParser", dependencies: ["ParserCore"]),
        .target(name: "MarkdownParser", dependencies: ["ParserCore"]),
        .target(name: "DbmlParser", dependencies: ["ParserCore"]),
        .target(name: "RtfParser", dependencies: ["ParserCore"]),
        .target(name: "MermaidCore", dependencies: ["ParserCore"]),

        // MARK: - Test Utility Target
        .target(name: "ParserTestUtilities", dependencies: ["ParserCore"], path: "Tests/ParserTestUtilities"),

        // MARK: - Test Targets
        .testTarget(name: "ParserCoreTests", dependencies: ["ParserCore", "ParserTestUtilities"]),
        .testTarget(name: "JsonParserTests", dependencies: ["JsonParser", "ParserCore", "ParserTestUtilities"], exclude: ["Fixtures"]),
        .testTarget(name: "CsvParserTests", dependencies: ["CsvParser", "ParserCore", "ParserTestUtilities"], exclude: ["Fixtures"]),
        .testTarget(name: "XmlParserTests", dependencies: ["XmlParser", "ParserCore", "ParserTestUtilities"], exclude: ["Fixtures"]),
        .testTarget(name: "YamlParserTests", dependencies: ["YamlParser", "ParserCore", "ParserTestUtilities"]),
        .testTarget(name: "SqlParserTests", dependencies: ["SqlParser", "ParserCore", "ParserTestUtilities"], exclude: ["Fixtures"]),
        .testTarget(name: "MarkdownParserTests", dependencies: ["MarkdownParser", "ParserCore", "ParserTestUtilities"], exclude: ["Fixtures"]),
        .testTarget(name: "DbmlParserTests", dependencies: ["DbmlParser", "ParserCore", "ParserTestUtilities"], exclude: ["Fixtures"]),
        .testTarget(name: "RtfParserTests", dependencies: ["RtfParser", "ParserCore", "ParserTestUtilities"]),
        .testTarget(name: "MermaidCoreTests", dependencies: ["MermaidCore", "ParserCore", "ParserTestUtilities"]),
    ],
    swiftLanguageModes: [.v6]
)
