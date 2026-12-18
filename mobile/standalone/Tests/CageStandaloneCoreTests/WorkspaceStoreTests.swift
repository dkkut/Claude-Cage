import XCTest
@testable import CageStandaloneCore

final class WorkspaceStoreTests: XCTestCase {
    func testCreateWriteReadListAndDeleteWithinWorkspace() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.createDirectory("project")
        try store.write(Data("hello".utf8), to: "project/notes.txt")
        XCTAssertEqual(try store.read("project/notes.txt"), Data("hello".utf8))
        let items = try store.list("project")
        XCTAssertEqual(items.map(\.name), ["notes.txt"])
        XCTAssertFalse(items[0].isDirectory)
        try store.delete("project/notes.txt")
        XCTAssertThrowsError(try store.read("project/notes.txt"))
    }

    func testRejectsTraversalAbsolutePathsAndEmptyComponents() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        for path in ["../outside", "a/../../outside", "/etc/passwd", "a//b", "./secret", "a/.."] {
            XCTAssertThrowsError(try store.read(path), "accepted unsafe path: \(path)")
        }
    }

    func testRejectsSymbolicLinkEscape() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: outside.appendingPathComponent("secret.txt"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("escape"), withDestinationURL: outside)
        let store = try WorkspaceStore(rootURL: root)
        XCTAssertThrowsError(try store.read("escape/secret.txt"))
        XCTAssertThrowsError(try store.list(""), "root listing must reject symbolic-link entries")
    }

    func testRejectsDanglingSymbolicLinkOnWrite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside.deletingLastPathComponent()
                .appendingPathComponent(outside.lastPathComponent))
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let link = root.appendingPathComponent("dangling.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        let store = try WorkspaceStore(rootURL: root)
        XCTAssertThrowsError(try store.write(Data("must-not-escape".utf8), to: "dangling.txt"))
        XCTAssertThrowsError(try store.createFileIfAbsent("dangling.txt"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: outside.path))
    }

    func testEnforcesReadAndWriteSizeLimit() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root, maximumReadBytes: 4)
        XCTAssertThrowsError(try store.write(Data("12345".utf8), to: "large.txt"))
        try Data("12345".utf8).write(to: root.appendingPathComponent("large.txt"))
        XCTAssertThrowsError(try store.read("large.txt"))
    }

    func testCompareAndWriteRejectsChangedContent() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("initial".utf8), to: "document.txt")
        try store.write(Data("external".utf8), to: "document.txt")

        XCTAssertThrowsError(
            try store.write(Data("overwrite".utf8), to: "document.txt",
                            ifCurrentDataEquals: Data("initial".utf8))
        ) { error in
            XCTAssertEqual(error as? WorkspaceStoreError, .fileChanged)
        }
        XCTAssertEqual(try store.read("document.txt"), Data("external".utf8))
    }

    func testCreateDirectoryRequiresExistingParentAndRejectsDuplicate() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.createDirectory("Sources")
        XCTAssertTrue(try store.list("").first { $0.name == "Sources" }?.isDirectory == true)
        XCTAssertThrowsError(try store.createDirectory("Sources"))
        XCTAssertThrowsError(try store.createDirectory("missing/Child"))
        XCTAssertThrowsError(try store.createDirectory("../outside"))
    }

    func testCreateFileIfAbsentNeverOverwritesAndChecksCaseInsensitiveNames() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.createFileIfAbsent("Notes.txt")
        XCTAssertEqual(try store.read("Notes.txt"), Data())
        XCTAssertThrowsError(try store.createFileIfAbsent("notes.TXT")) { error in
            XCTAssertEqual(error as? WorkspaceStoreError, .alreadyExists)
        }
        try store.write(Data("keep".utf8), to: "Existing.txt")
        XCTAssertThrowsError(try store.createFileIfAbsent("existing.TXT"))
        XCTAssertEqual(try store.read("Existing.txt"), Data("keep".utf8))
    }

    func testCannotDeleteWorkspaceRoot() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        XCTAssertThrowsError(try store.delete(""))
    }
}
