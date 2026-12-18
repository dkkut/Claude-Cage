import Foundation

public enum WorkspaceProjectError: Error, Equatable {
    case invalidName
    case duplicateName
    case projectNotFound
    case invalidProjectPath
}

/// Stable project metadata. The UUID-based storage path does not change when
/// the user renames a project.
public struct WorkspaceProject: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public let relativePath: String
    public let createdAt: Date
    public var lastOpenedAt: Date?

    public init(id: UUID, name: String, relativePath: String,
                createdAt: Date, lastOpenedAt: Date?) {
        self.id = id
        self.name = name
        self.relativePath = relativePath
        self.createdAt = createdAt
        self.lastOpenedAt = lastOpenedAt
    }
}

/// Serializes project-catalog changes and stores metadata inside the app-owned
/// workspace. It intentionally has no destructive project-delete operation.
public actor WorkspaceProjectCatalog {
    private let store: WorkspaceStore
    private let catalogPath = "projects.json"
    private var projects: [WorkspaceProject]

    public init(rootURL: URL) throws {
        let store = try WorkspaceStore(rootURL: rootURL)
        self.store = store
        do {
            _ = try store.list("projects")
        } catch WorkspaceStoreError.notFound {
            try store.createDirectory("projects")
        }

        let catalogData: Data
        do {
            catalogData = try store.read(catalogPath)
        } catch WorkspaceStoreError.notFound {
            self.projects = []
            return
        }

        let loadedProjects = try JSONDecoder().decode([WorkspaceProject].self, from: catalogData)
        try validatePersistedProjects(loadedProjects)
        self.projects = loadedProjects
    }

    public func allProjects() -> [WorkspaceProject] {
        projects.sorted {
            let left = $0.lastOpenedAt ?? $0.createdAt
            let right = $1.lastOpenedAt ?? $1.createdAt
            if left != right { return left > right }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    @discardableResult
    public func createProject(name: String) throws -> WorkspaceProject {
        let normalized = try Self.validateName(name)
        guard !projects.contains(where: { $0.name.localizedCaseInsensitiveCompare(normalized) == .orderedSame }) else {
            throw WorkspaceProjectError.duplicateName
        }
        let id = UUID()
        let relativePath = "projects/" + id.uuidString.lowercased()
        try store.createDirectory(relativePath)
        let project = WorkspaceProject(id: id, name: normalized,
                                       relativePath: relativePath,
                                       createdAt: Date(), lastOpenedAt: nil)
        projects.append(project)
        do {
            try persist()
        } catch {
            // Roll back catalog state and leave the empty directory in place;
            // it is harmless and can be recovered without deleting user data.
            projects.removeAll { $0.id == id }
            throw error
        }
        return project
    }

    public func renameProject(id: UUID, to name: String) throws -> WorkspaceProject {
        let normalized = try Self.validateName(name)
        guard let index = projects.firstIndex(where: { $0.id == id }) else {
            throw WorkspaceProjectError.projectNotFound
        }
        guard !projects.contains(where: {
            $0.id != id && $0.name.localizedCaseInsensitiveCompare(normalized) == .orderedSame
        }) else {
            throw WorkspaceProjectError.duplicateName
        }
        let previous = projects[index]
        projects[index].name = normalized
        do {
            try persist()
        } catch {
            projects[index] = previous
            throw error
        }
        return projects[index]
    }

    @discardableResult
    public func markOpened(id: UUID, at date: Date = Date()) throws -> WorkspaceProject {
        guard let index = projects.firstIndex(where: { $0.id == id }) else {
            throw WorkspaceProjectError.projectNotFound
        }
        let previous = projects[index]
        projects[index].lastOpenedAt = date
        do {
            try persist()
        } catch {
            projects[index] = previous
            throw error
        }
        return projects[index]
    }

    public func workspace(for id: UUID) throws -> WorkspaceStore {
        guard let project = projects.first(where: { $0.id == id }) else {
            throw WorkspaceProjectError.projectNotFound
        }
        let expectedPath = "projects/" + project.id.uuidString.lowercased()
        guard project.relativePath == expectedPath else {
            throw WorkspaceProjectError.invalidProjectPath
        }
        // Verify the catalog entry points to an existing real directory before
        // constructing WorkspaceStore, whose initializer creates missing roots.
        _ = try store.list(expectedPath)
        return try WorkspaceStore(rootURL: store.rootURL.appendingPathComponent(expectedPath, isDirectory: true))
    }

    /// Rejects corrupt or tampered metadata before it can be used to resolve
    /// project workspaces. Every persisted project must have a unique identity,
    /// a unique user-facing name, and its canonical UUID-derived directory.
    private func validatePersistedProjects(_ values: [WorkspaceProject]) throws {
        var identifiers = Set<UUID>()
        var names = Set<String>()

        for project in values {
            guard identifiers.insert(project.id).inserted else {
                throw WorkspaceProjectError.invalidProjectPath
            }
            let normalizedName = try Self.validateName(project.name)
            let foldedName = normalizedName.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            guard names.insert(foldedName).inserted else {
                throw WorkspaceProjectError.duplicateName
            }

            let expectedPath = "projects/" + project.id.uuidString.lowercased()
            guard project.relativePath == expectedPath else {
                throw WorkspaceProjectError.invalidProjectPath
            }
            _ = try store.list(expectedPath)
        }
    }

    private func persist() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try store.write(encoder.encode(projects), to: catalogPath)
    }

    private static func validateName(_ input: String) throws -> String {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80,
              !name.contains("/"), !name.contains("\\"),
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw WorkspaceProjectError.invalidName
        }
        return name
    }
}
