import XCTest
@testable import CageStandaloneCore

final class LocalCommandRunnerTests: XCTestCase {
    func testHelpAndBasicWorkspaceCommands() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        let runner = LocalCommandRunner(store: store)

        let help = await runner.run("help")
        XCTAssertFalse(help.isError)
        XCTAssertTrue(help.output.contains("Ограниченная локальная консоль") == false)
        XCTAssertTrue(help.output.contains("mkdir"))

        XCTAssertEqual(await runner.run("mkdir Sources").isError, false)
        XCTAssertEqual(await runner.run("cd Sources").currentDirectory, "/Sources")
        XCTAssertEqual(await runner.run("touch main.swift").isError, false)
        XCTAssertEqual(try store.read("Sources/main.swift"), Data())
        XCTAssertEqual(await runner.run("pwd").output, "/Sources")
        XCTAssertEqual(await runner.run("cd ..").currentDirectory, "/")
        XCTAssertEqual(await runner.run("ls").output, "Sources/")
    }

    func testCatAndQuotedEcho() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("Hello Cage".utf8), to: "hello.txt")
        let runner = LocalCommandRunner(store: store)

        XCTAssertEqual(await runner.run("cat hello.txt").output, "Hello Cage")
        XCTAssertEqual(await runner.run("echo \"hello world\"").output, "hello world")
    }

    func testRejectsShellOperatorsAndUnknownCommands() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        let runner = LocalCommandRunner(store: store)

        XCTAssertTrue((await runner.run("echo safe; rm -rf /")).isError)
        XCTAssertTrue((await runner.run("echo safe | cat")).isError)
        XCTAssertTrue((await runner.run("sh -c whoami")).isError)
        XCTAssertTrue((await runner.run("unknown-command")).isError)
        XCTAssertEqual(try store.list("").count, 0)
    }

    func testCannotEscapeProjectWithParentTraversal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        let runner = LocalCommandRunner(store: store)

        XCTAssertTrue((await runner.run("cd ..")).isError)
        XCTAssertTrue((await runner.run("cat ../../etc/passwd")).isError)
        XCTAssertEqual(await runner.run("pwd").output, "/")
    }

    func testTouchNeverOverwritesExistingFile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("keep".utf8), to: "existing.txt")
        let runner = LocalCommandRunner(store: store)

        XCTAssertTrue((await runner.run("touch existing.txt")).isError)
        XCTAssertEqual(try store.read("existing.txt"), Data("keep".utf8))
    }
}
