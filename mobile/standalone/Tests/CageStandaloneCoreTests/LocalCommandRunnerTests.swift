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
        XCTAssertTrue(help.output.contains("ограниченная локальная консоль Cage"))
        XCTAssertTrue(help.output.contains("mkdir"))

        let mkdir = await runner.run("mkdir Sources")
        let cdInto = await runner.run("cd Sources")
        let touch = await runner.run("touch main.swift")
        let pwd = await runner.run("pwd")
        let cdOut = await runner.run("cd ..")
        let listing = await runner.run("ls")
        XCTAssertFalse(mkdir.isError)
        XCTAssertEqual(cdInto.currentDirectory, "/Sources")
        XCTAssertFalse(touch.isError)
        XCTAssertEqual(try store.read("Sources/main.swift"), Data())
        XCTAssertEqual(pwd.output, "/Sources")
        XCTAssertEqual(cdOut.currentDirectory, "/")
        XCTAssertEqual(listing.output, "Sources/")
    }

    func testCatAndQuotedEcho() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("Hello Cage".utf8), to: "hello.txt")
        let runner = LocalCommandRunner(store: store)

        let cat = await runner.run("cat hello.txt")
        let echo = await runner.run("echo \"hello world\"")
        XCTAssertEqual(cat.output, "Hello Cage")
        XCTAssertEqual(echo.output, "hello world")
    }

    func testRejectsShellOperatorsAndUnknownCommands() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        let runner = LocalCommandRunner(store: store)

        let semicolon = await runner.run("echo safe; rm -rf /")
        let pipe = await runner.run("echo safe | cat")
        let shell = await runner.run("sh -c whoami")
        let unknown = await runner.run("unknown-command")
        XCTAssertTrue(semicolon.isError)
        XCTAssertTrue(pipe.isError)
        XCTAssertTrue(shell.isError)
        XCTAssertTrue(unknown.isError)
        XCTAssertEqual(try store.list("").count, 0)
    }

    func testCannotEscapeProjectWithParentTraversal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        let runner = LocalCommandRunner(store: store)

        let escape = await runner.run("cd ..")
        let outside = await runner.run("cat ../../etc/passwd")
        let pwd = await runner.run("pwd")
        XCTAssertTrue(escape.isError)
        XCTAssertTrue(outside.isError)
        XCTAssertEqual(pwd.output, "/")
    }

    func testTextInspectionCommands() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("Alpha one\nBeta two\nGamma three\n".utf8), to: "notes.txt")
        let runner = LocalCommandRunner(store: store)

        let head = await runner.run("head -n 2 notes.txt")
        let tail = await runner.run("tail notes.txt")
        let wc = await runner.run("wc notes.txt")
        let grep = await runner.run("grep beta notes.txt")
        XCTAssertEqual(head.output, "Alpha one\nBeta two")
        XCTAssertEqual(tail.output, "Gamma three")
        XCTAssertTrue(wc.output.contains("3 строк"))
        XCTAssertTrue(wc.output.contains("6 слов"))
        XCTAssertEqual(grep.output, "2:Beta two")
        XCTAssertFalse(head.isError || tail.isError || wc.isError || grep.isError)
    }

    func testTextInspectionRejectsInvalidCountsAndMissingFiles() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        let runner = LocalCommandRunner(store: store)

        let invalidHead = await runner.run("head -n 0 missing.txt")
        let invalidTail = await runner.run("tail -n 1001 missing.txt")
        let missingGrep = await runner.run("grep word missing.txt")
        XCTAssertTrue(invalidHead.isError)
        XCTAssertTrue(invalidTail.isError)
        XCTAssertTrue(missingGrep.isError)
    }

    func testFindSearchesNestedNamesWithinProject() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.createDirectory("Sources")
        try store.createDirectory("Sources/Models")
        try store.write(Data("struct User {}".utf8), to: "Sources/Models/UserModel.swift")
        try store.write(Data("let value = 1".utf8), to: "Sources/main.swift")
        let runner = LocalCommandRunner(store: store)

        let found = await runner.run("find usermodel")
        XCTAssertFalse(found.isError)
        XCTAssertEqual(found.output, "Sources/Models/UserModel.swift")
        let missing = await runner.run("find absent-file")
        XCTAssertEqual(missing.output, "Совпадений нет.")
    }

    func testFindRejectsMissingArgument() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        let runner = LocalCommandRunner(store: store)
        let result = await runner.run("find")
        XCTAssertTrue(result.isError)
    }

    func testTextInspectionHandlesEmptyAndSingleNewlineFiles() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data(), to: "empty.txt")
        try store.write(Data("\n".utf8), to: "blank.txt")
        let runner = LocalCommandRunner(store: store)

        let emptyHead = await runner.run("head empty.txt")
        let emptyTail = await runner.run("tail empty.txt")
        let blankTail = await runner.run("tail blank.txt")
        let blankCount = await runner.run("wc blank.txt")
        XCTAssertEqual(emptyHead.output, "")
        XCTAssertEqual(emptyTail.output, "")
        XCTAssertEqual(blankTail.output, "")
        XCTAssertTrue(blankCount.output.contains("1 строк"))
    }

    func testTreeShowsNestedWorkspaceStructure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.createDirectory("Sources")
        try store.createDirectory("Sources/Models")
        try store.write(Data("struct User {}".utf8), to: "Sources/Models/User.swift")
        try store.write(Data("let value = 1".utf8), to: "Sources/main.swift")
        let runner = LocalCommandRunner(store: store)

        let tree = await runner.run("tree")
        XCTAssertFalse(tree.isError)
        XCTAssertTrue(tree.output.contains("Sources/"))
        XCTAssertTrue(tree.output.contains("Models/"))
        XCTAssertTrue(tree.output.contains("User.swift"))
        XCTAssertTrue(tree.output.contains("main.swift"))

        let scopedTree = await runner.run("tree Sources/Models")
        XCTAssertFalse(scopedTree.isError)
        XCTAssertTrue(scopedTree.output.contains("User.swift"))
        XCTAssertFalse(scopedTree.output.contains("main.swift"))
    }

    func testTreeRejectsTooManyArguments() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        let runner = LocalCommandRunner(store: store)
        let result = await runner.run("tree one two")
        XCTAssertTrue(result.isError)
    }

    func testDiskUsageCountsNestedFilesAndDirectories() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.createDirectory("Sources")
        try store.createDirectory("Sources/Models")
        try store.write(Data("12345".utf8), to: "Sources/Models/User.swift")
        try store.write(Data("abc".utf8), to: "Sources/main.swift")
        let runner = LocalCommandRunner(store: store)

        let projectUsage = await runner.run("du")
        let scopedUsage = await runner.run("du Sources/Models")
        let fileUsage = await runner.run("du Sources/main.swift")
        XCTAssertFalse(projectUsage.isError)
        XCTAssertTrue(projectUsage.output.contains("8 байт"))
        XCTAssertTrue(projectUsage.output.contains("файлов: 2"))
        XCTAssertTrue(projectUsage.output.contains("папок: 3"))
        XCTAssertTrue(scopedUsage.output.contains("5 байт"))
        XCTAssertTrue(scopedUsage.output.contains("файлов: 1"))
        XCTAssertTrue(fileUsage.output.contains("3 байт"))
    }

    func testDiskUsageRejectsMissingPathAndExtraArguments() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        let runner = LocalCommandRunner(store: store)
        let missing = await runner.run("du missing")
        let extra = await runner.run("du one two")
        XCTAssertTrue(missing.isError)
        XCTAssertTrue(extra.isError)
    }

    func testTouchNeverOverwritesExistingFile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try WorkspaceStore(rootURL: root)
        try store.write(Data("keep".utf8), to: "existing.txt")
        let runner = LocalCommandRunner(store: store)

        let touch = await runner.run("touch existing.txt")
        XCTAssertTrue(touch.isError)
        XCTAssertEqual(try store.read("existing.txt"), Data("keep".utf8))
    }
}
