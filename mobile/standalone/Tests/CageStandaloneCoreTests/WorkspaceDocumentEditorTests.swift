import XCTest
@testable import CageStandaloneCore

final class WorkspaceDocumentEditorTests: XCTestCase {
    func testOpenEditAndSaveDocument() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("first line".utf8), to: "notes.txt")
        let editor = WorkspaceDocumentEditor(store: store)

        var buffer = try await editor.open("notes.txt")
        XCTAssertFalse(buffer.isDirty)
        buffer.replaceText("updated line")
        XCTAssertTrue(buffer.isDirty)

        let saved = try await editor.save(buffer)
        XCTAssertFalse(saved.isDirty)
        XCTAssertEqual(try store.read("notes.txt"), Data("updated line".utf8))
    }

    func testRejectsSaveWhenFileChangedOutsideEditor() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("original".utf8), to: "notes.txt")
        let editor = WorkspaceDocumentEditor(store: store)
        var buffer = try await editor.open("notes.txt")
        buffer.replaceText("my edit")

        try store.write(Data("external change".utf8), to: "notes.txt")
        do {
            _ = try await editor.save(buffer)
            XCTFail("Expected concurrent modification conflict")
        } catch WorkspaceEditorError.concurrentModification {}
        XCTAssertEqual(try store.read("notes.txt"), Data("external change".utf8))
    }

    func testRejectsBinaryFilesInsteadOfLossyTextConversion() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data([0xFF, 0xFE, 0x00]), to: "binary.dat")
        let editor = WorkspaceDocumentEditor(store: store)
        do {
            _ = try await editor.open("binary.dat")
            XCTFail("Binary content must not be decoded as text")
        } catch WorkspaceEditorError.unsupportedEncoding {}
    }
}
