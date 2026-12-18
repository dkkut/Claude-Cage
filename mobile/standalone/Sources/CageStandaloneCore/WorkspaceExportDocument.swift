import SwiftUI
import UniformTypeIdentifiers

/// Immutable file or directory snapshot handed to the native iOS exporter.
/// Snapshots are built from WorkspaceStore reads, never from untrusted raw paths.
public struct WorkspaceExportDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.data, .folder] }

    private let snapshot: FileWrapper

    public init(data: Data, filename: String? = nil) {
        let wrapper = FileWrapper(regularFileWithContents: data)
        wrapper.preferredFilename = filename
        snapshot = wrapper
    }

    public init(directory: FileWrapper) {
        snapshot = directory
    }

    public init(configuration: ReadConfiguration) throws {
        snapshot = configuration.file
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        snapshot
    }
}

public enum WorkspaceProjectExportError: Error, Equatable {
    case tooManyEntries
    case tooDeep
    case tooLarge
}

/// Creates a bounded directory snapshot. Each file is read through WorkspaceStore,
/// preserving its path/symlink checks and per-file read ceiling.
public struct WorkspaceProjectExportBuilder {
    private let store: WorkspaceStore
    private let maximumEntries: Int
    private let maximumDepth: Int
    private let maximumTotalBytes: Int

    public init(store: WorkspaceStore, maximumEntries: Int = 5_000,
                maximumDepth: Int = 32, maximumTotalBytes: Int = 64 * 1024 * 1024) {
        self.store = store
        self.maximumEntries = maximumEntries
        self.maximumDepth = maximumDepth
        self.maximumTotalBytes = maximumTotalBytes
    }

    public func build(projectName: String) throws -> FileWrapper {
        var entryCount = 0
        var totalBytes = 0
        let root = try buildDirectory(path: "", name: projectName, depth: 0,
                                      entryCount: &entryCount, totalBytes: &totalBytes)
        return root
    }

    private func buildDirectory(path: String, name: String, depth: Int,
                                entryCount: inout Int, totalBytes: inout Int) throws -> FileWrapper {
        let items = try store.list(path)
        var children: [String: FileWrapper] = [:]
        for item in items {
            entryCount += 1
            guard entryCount <= maximumEntries else {
                throw WorkspaceProjectExportError.tooManyEntries
            }
            let child: FileWrapper
            if item.isDirectory {
                guard depth < maximumDepth else {
                    throw WorkspaceProjectExportError.tooDeep
                }
                child = try buildDirectory(path: item.path, name: item.name, depth: depth + 1,
                                           entryCount: &entryCount, totalBytes: &totalBytes)
            } else {
                let data = try store.read(item.path)
                totalBytes += data.count
                guard totalBytes <= maximumTotalBytes else {
                    throw WorkspaceProjectExportError.tooLarge
                }
                let file = FileWrapper(regularFileWithContents: data)
                file.preferredFilename = item.name
                child = file
            }
            children[item.name] = child
        }
        let directory = FileWrapper(directoryWithFileWrappers: children)
        directory.preferredFilename = name
        return directory
    }
}
