import Foundation

public enum WorkspaceStoreError: Error, Equatable {
    case invalidPath
    case outsideWorkspace
    case symbolicLink
    case notFound
    case notDirectory
    case isDirectory
    case fileTooLarge
    case fileChanged
    case alreadyExists
}

/// A directory or regular file inside the app-owned workspace.
public struct WorkspaceItem: Codable, Equatable, Sendable, Identifiable {
    public let path: String
    public let name: String
    public let isDirectory: Bool
    public let byteCount: Int64
    public let modifiedAt: Date?

    public var id: String { path }
}

/// A deliberately sandboxed local workspace store. External Files-provider
/// URLs must be handled by a separate security-scoped document adapter.
public final class WorkspaceStore: @unchecked Sendable {
    public let rootURL: URL
    private let fileManager: FileManager
    private let maximumReadBytes: Int
    private let lock = NSRecursiveLock()

    public init(rootURL: URL, fileManager: FileManager = .default,
                maximumReadBytes: Int = 16 * 1024 * 1024) throws {
        guard rootURL.isFileURL, maximumReadBytes > 0 else {
            throw WorkspaceStoreError.invalidPath
        }
        self.rootURL = rootURL.standardizedFileURL
        self.fileManager = fileManager
        self.maximumReadBytes = maximumReadBytes
        try fileManager.createDirectory(at: self.rootURL, withIntermediateDirectories: true)
        try rejectSymbolicLink(at: self.rootURL)
    }

    /// Lists only immediate children. The empty path denotes the workspace root.
    public func list(_ relativePath: String = "") throws -> [WorkspaceItem] {
        lock.lock()
        defer { lock.unlock() }
        let directory = try resolve(relativePath, allowRoot: true)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory) else {
            throw WorkspaceStoreError.notFound
        }
        guard isDirectory.boolValue else { throw WorkspaceStoreError.notDirectory }
        let urls = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )
        return try urls.map { url in
            try rejectSymbolicLink(at: url)
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
            let path = relativePath.isEmpty ? url.lastPathComponent : relativePath + "/" + url.lastPathComponent
            return WorkspaceItem(path: path, name: url.lastPathComponent,
                                 isDirectory: values.isDirectory ?? false,
                                 byteCount: Int64(values.fileSize ?? 0),
                                 modifiedAt: values.contentModificationDate)
        }.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    public func read(_ relativePath: String) throws -> Data {
        lock.lock()
        defer { lock.unlock() }
        let url = try resolve(relativePath, allowRoot: false)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw WorkspaceStoreError.notFound
        }
        guard !isDirectory.boolValue else { throw WorkspaceStoreError.isDirectory }
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        if let size = values.fileSize, size > maximumReadBytes {
            throw WorkspaceStoreError.fileTooLarge
        }
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard data.count <= maximumReadBytes else { throw WorkspaceStoreError.fileTooLarge }
        return data
    }

    public func write(_ data: Data, to relativePath: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard data.count <= maximumReadBytes else { throw WorkspaceStoreError.fileTooLarge }
        let url = try resolve(relativePath, allowRoot: false)
        let parent = url.deletingLastPathComponent()
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: parent.path, isDirectory: &isDirectory) else {
            throw WorkspaceStoreError.notFound
        }
        guard isDirectory.boolValue else { throw WorkspaceStoreError.notDirectory }
        try rejectSymbolicLink(at: parent)
        if fileManager.fileExists(atPath: url.path) {
            try rejectSymbolicLink(at: url)
            var targetIsDirectory: ObjCBool = false
            fileManager.fileExists(atPath: url.path, isDirectory: &targetIsDirectory)
            guard !targetIsDirectory.boolValue else { throw WorkspaceStoreError.isDirectory }
        }
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    /// Atomically compares and writes while holding this store's operation lock.
    /// All in-process users of this WorkspaceStore observe the same serialization.
    public func write(_ data: Data, to relativePath: String,
                      ifCurrentDataEquals expected: Data) throws {
        lock.lock()
        defer { lock.unlock() }
        let current = try read(relativePath)
        guard current == expected else { throw WorkspaceStoreError.fileChanged }
        try write(data, to: relativePath)
    }

    public func createDirectory(_ relativePath: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let url = try resolve(relativePath, allowRoot: false)
        let parent = url.deletingLastPathComponent()
        var parentIsDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: parent.path, isDirectory: &parentIsDirectory) else {
            throw WorkspaceStoreError.notFound
        }
        guard parentIsDirectory.boolValue else { throw WorkspaceStoreError.notDirectory }
        try rejectSymbolicLink(at: parent)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
    }

    /// Creates an empty file without replacing an existing entry.
    /// The existence check and write share the store lock, preventing in-process races.
    public func createFileIfAbsent(_ relativePath: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let url = try resolve(relativePath, allowRoot: false)
        let parent = url.deletingLastPathComponent()
        var parentIsDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: parent.path, isDirectory: &parentIsDirectory) else {
            throw WorkspaceStoreError.notFound
        }
        guard parentIsDirectory.boolValue else { throw WorkspaceStoreError.notDirectory }
        try rejectSymbolicLink(at: parent)
        let siblings = try fileManager.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [])
        for sibling in siblings {
            try rejectSymbolicLink(at: sibling)
            if sibling.lastPathComponent.localizedCaseInsensitiveCompare(url.lastPathComponent) == .orderedSame {
                throw WorkspaceStoreError.alreadyExists
            }
        }
        try Data().write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    public func delete(_ relativePath: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let url = try resolve(relativePath, allowRoot: false)
        guard fileManager.fileExists(atPath: url.path) else { throw WorkspaceStoreError.notFound }
        try rejectSymbolicLink(at: url)
        try fileManager.removeItem(at: url)
    }

    private func resolve(_ path: String, allowRoot: Bool) throws -> URL {
        if path.isEmpty {
            guard allowRoot else { throw WorkspaceStoreError.invalidPath }
            return rootURL
        }
        guard !path.hasPrefix("/"), !path.contains("\\"), !path.unicodeScalars.contains(where: { $0.value == 0 }) else {
            throw WorkspaceStoreError.invalidPath
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.isEmpty,
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw WorkspaceStoreError.invalidPath
        }
        let candidate = components.reduce(rootURL) { $0.appendingPathComponent(String($1), isDirectory: false) }
            .standardizedFileURL
        let prefix = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        guard candidate.path.hasPrefix(prefix) else { throw WorkspaceStoreError.outsideWorkspace }
        try rejectExistingSymlinkComponents(for: candidate)
        return candidate
    }

    private func rejectExistingSymlinkComponents(for url: URL) throws {
        let relative = String(url.path.dropFirst(rootURL.path.count)).split(separator: "/")
        var current = rootURL
        for component in relative {
            current.appendPathComponent(String(component))
            try rejectSymbolicLink(at: current)
        }
    }

    /// destinationOfSymbolicLink detects dangling links too; fileExists(atPath:)
    /// follows links and returns false for a dangling link, which is unsafe here.
    private func rejectSymbolicLink(at url: URL) throws {
        do {
            _ = try fileManager.destinationOfSymbolicLink(atPath: url.path)
            throw WorkspaceStoreError.symbolicLink
        } catch let error as WorkspaceStoreError {
            throw error
        } catch let error as NSError {
            // A missing path is not a link. Do not swallow permission or I/O errors.
            if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
                return
            }
            throw error
        }
    }
}
