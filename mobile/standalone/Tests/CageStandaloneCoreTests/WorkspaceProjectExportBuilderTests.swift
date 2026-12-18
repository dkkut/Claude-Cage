import XCTest
@testable import CageStandaloneCore

final class WorkspaceProjectExportBuilderTests: XCTestCase {
    func testBuildsNestedProjectDirectorySnapshot() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.createDirectory("Sources")
        try store.write(Data("print(1)".utf8), to: "Sources/main.swift")
        try store.write(Data("notes".utf8), to: "README.md")

        let wrapper = try WorkspaceProjectExportBuilder(store: store).build(projectName: "Demo")
        XCTAssertTrue(wrapper.isDirectory)
        XCTAssertEqual(wrapper.preferredFilename, "Demo")
        XCTAssertEqual(wrapper.fileWrappers?["README.md"]?.regularFileContents, Data("notes".utf8))
        XCTAssertEqual(wrapper.fileWrappers?["Sources"]?.fileWrappers?["main.swift"]?.regularFileContents, Data("print(1)".utf8))
    }

    func testRejectsProjectSnapshotOverTotalByteLimit() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("1234".utf8), to: "large.txt")

        let builder = WorkspaceProjectExportBuilder(store: store, maximumTotalBytes: 3)
        XCTAssertThrowsError(try builder.build(projectName: "Demo")) { error in
            XCTAssertEqual(error as? WorkspaceProjectExportError, .tooLarge)
        }
    }

    func testRejectsProjectSnapshotOverEntryLimit() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("a".utf8), to: "a.txt")
        try store.write(Data("b".utf8), to: "b.txt")

        let builder = WorkspaceProjectExportBuilder(store: store, maximumEntries: 1)
        XCTAssertThrowsError(try builder.build(projectName: "Demo")) { error in
            XCTAssertEqual(error as? WorkspaceProjectExportError, .tooManyEntries)
        }
    }
}
