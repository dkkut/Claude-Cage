import XCTest
@testable import CageStandaloneCore

final class WorkspaceProjectCatalogTests: XCTestCase {
    func testCreateRenameAndPersistProjectsAcrossCatalogInstances() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }

        let first = try WorkspaceProjectCatalog(rootURL: root)
        let created = try await first.createProject(name: "  Sky Workspace  ")
        XCTAssertEqual(created.name, "Sky Workspace")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: root.appendingPathComponent(created.relativePath).path
        ))

        let renamed = try await first.renameProject(id: created.id, to: "Sky Mobile")
        XCTAssertEqual(renamed.relativePath, created.relativePath)

        let reopened = try WorkspaceProjectCatalog(rootURL: root)
        let restored = await reopened.allProjects()
        XCTAssertEqual(restored, [renamed])
    }

    func testRejectsInvalidAndDuplicateProjectNames() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = try WorkspaceProjectCatalog(rootURL: root)

        _ = try await catalog.createProject(name: "Project A")
        do {
            _ = try await catalog.createProject(name: "project a")
            XCTFail("Expected case-insensitive duplicate rejection")
        } catch WorkspaceProjectError.duplicateName {}

        for name in ["", "  ", "../escape", "folder/name", "bad\\name"] {
            do {
                _ = try await catalog.createProject(name: name)
                XCTFail("Expected invalid name rejection: \(name)")
            } catch WorkspaceProjectError.invalidName {}
        }
    }

    func testWorkspaceAccessIsScopedToKnownProject() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = try WorkspaceProjectCatalog(rootURL: root)
        let project = try await catalog.createProject(name: "Project")
        let workspace = try await catalog.workspace(for: project.id)
        try workspace.write(Data("source".utf8), to: "main.txt")
        XCTAssertEqual(try workspace.read("main.txt"), Data("source".utf8))
        do {
            _ = try await catalog.workspace(for: UUID())
            XCTFail("Unknown project must not return a workspace")
        } catch WorkspaceProjectError.projectNotFound {}
    }

    func testLastOpenedUpdatesOrdering() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = try WorkspaceProjectCatalog(rootURL: root)
        let older = try await catalog.createProject(name: "Older")
        let newer = try await catalog.createProject(name: "Newer")
        _ = try await catalog.markOpened(id: older.id, at: Date().addingTimeInterval(60))
        let sorted = await catalog.allProjects()
        XCTAssertEqual(sorted.first?.id, older.id)
        XCTAssertEqual(sorted.last?.id, newer.id)
    }

    func testRejectsTamperedProjectStoragePathOnCatalogLoad() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = try WorkspaceProjectCatalog(rootURL: root)
        let project = try await catalog.createProject(name: "Trusted")
        let tampered = WorkspaceProject(
            id: project.id,
            name: project.name,
            relativePath: "projects/../../outside",
            createdAt: project.createdAt,
            lastOpenedAt: project.lastOpenedAt
        )
        let encoder = JSONEncoder()
        try encoder.encode([tampered]).write(to: root.appendingPathComponent("projects.json"))

        XCTAssertThrowsError(try WorkspaceProjectCatalog(rootURL: root)) { error in
            XCTAssertEqual(error as? WorkspaceProjectError, .invalidProjectPath)
        }
    }

    func testRejectsDuplicateProjectIdentityAndNameInPersistedCatalog() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = try WorkspaceProjectCatalog(rootURL: root)
        let first = try await catalog.createProject(name: "First")
        let second = try await catalog.createProject(name: "Second")
        let encoder = JSONEncoder()

        let duplicateIdentity = [first, second, WorkspaceProject(
            id: first.id,
            name: "Third",
            relativePath: first.relativePath,
            createdAt: Date(),
            lastOpenedAt: nil
        )]
        try encoder.encode(duplicateIdentity).write(to: root.appendingPathComponent("projects.json"))
        XCTAssertThrowsError(try WorkspaceProjectCatalog(rootURL: root)) { error in
            XCTAssertEqual(error as? WorkspaceProjectError, .invalidProjectPath)
        }

        let duplicateName = [
            WorkspaceProject(id: first.id, name: "Same", relativePath: first.relativePath,
                             createdAt: first.createdAt, lastOpenedAt: nil),
            WorkspaceProject(id: second.id, name: "same", relativePath: second.relativePath,
                             createdAt: second.createdAt, lastOpenedAt: nil)
        ]
        try encoder.encode(duplicateName).write(to: root.appendingPathComponent("projects.json"))
        XCTAssertThrowsError(try WorkspaceProjectCatalog(rootURL: root)) { error in
            XCTAssertEqual(error as? WorkspaceProjectError, .duplicateName)
        }
    }


    func testMissingProjectDirectoryIsNotTreatedAsEmptyCatalog() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = try WorkspaceProjectCatalog(rootURL: root)
        let project = try await catalog.createProject(name: "Keep me")
        try FileManager.default.removeItem(at: root.appendingPathComponent(project.relativePath))

        XCTAssertThrowsError(try WorkspaceProjectCatalog(rootURL: root)) { error in
            XCTAssertEqual(error as? WorkspaceStoreError, .notFound)
        }
    }

}
