import Foundation

public struct FixtureLoader {

    private let fixtureDirectory: URL

    public init(testFile: String = #filePath, fixturesSubdirectory: String = "Fixtures") {
        let testDir = URL(fileURLWithPath: testFile).deletingLastPathComponent()
        self.fixtureDirectory = testDir.appendingPathComponent(fixturesSubdirectory)
    }

    public init(directory: URL) {
        self.fixtureDirectory = directory
    }

    public func loadFixture(_ name: String) throws -> String {
        let url = fixtureDirectory.appendingPathComponent(name)
        return try String(contentsOf: url, encoding: .utf8)
    }
}
