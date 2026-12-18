import XCTest
@testable import CageStandaloneCore

final class WorkspaceSearchTests: XCTestCase {
    func testSearchesNestedFilesByNameAndContentCaseInsensitively() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.createDirectory("Sources")
        try store.createDirectory("Sources/Networking")
        try store.write(Data("first line\nTunnelConnection is stable\nlast line".utf8),
                        to: "Sources/Networking/Client.swift")
        try store.write(Data("nothing relevant".utf8), to: "README.md")

        let result = try WorkspaceSearch(store: store).search("tUnNeLcOnNeCtIoN")
        XCTAssertEqual(result.matches.count, 1)
        XCTAssertEqual(result.matches[0].path, "Sources/Networking/Client.swift")
        XCTAssertEqual(result.matches[0].lineNumber, 2)
        XCTAssertFalse(result.matches[0].isFileNameMatch)

        let byName = try WorkspaceSearch(store: store).search("client")
        XCTAssertEqual(byName.matches.first?.path, "Sources/Networking/Client.swift")
        XCTAssertTrue(byName.matches.first?.isFileNameMatch == true)
    }

    func testEmptyQueryReturnsNoResults() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("content".utf8), to: "file.txt")
        let result = try WorkspaceSearch(store: store).search("  ")
        XCTAssertTrue(result.matches.isEmpty)
        XCTAssertEqual(result.scannedEntries, 0)
    }

    func testSkipsOversizedFilesAndReportsLimit() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("needle".utf8), to: "small.txt")
        try store.write(Data("needle too".utf8), to: "large.txt")
        let result = try WorkspaceSearch(store: store, maximumFileBytes: 6).search("needle")
        XCTAssertEqual(result.matches.map(\.path), ["small.txt"])
        XCTAssertEqual(result.skippedLargeFiles, 1)
    }

    func testCapsNumberOfEntriesAndMatches() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        for index in 0..<5 {
            try store.write(Data("needle".utf8), to: "file-\(index).txt")
        }
        let result = try WorkspaceSearch(store: store, maximumEntries: 3, maximumMatches: 2)
            .search("needle")
        XCTAssertLessThanOrEqual(result.scannedEntries, 3)
        XCTAssertLessThanOrEqual(result.matches.count, 2)
        XCTAssertTrue(result.wasTruncated)
    }
}
