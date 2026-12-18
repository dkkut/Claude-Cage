import Foundation

public enum WorkspaceEditorError: Error, Equatable {
    case unsupportedEncoding
    case concurrentModification
    case invalidDocumentPath
}

/// An editor buffer carries the exact bytes originally read from disk.
/// The original bytes are used as an optimistic concurrency token.
public struct WorkspaceDocumentBuffer: Equatable, Sendable {
    public let path: String
    public private(set) var text: String
    fileprivate let originalData: Data

    fileprivate init(path: String, text: String, originalData: Data) {
        self.path = path
        self.text = text
        self.originalData = originalData
    }

    public mutating func replaceText(_ newText: String) {
        text = newText
    }

    public var isDirty: Bool {
        guard let current = text.data(using: .utf8) else { return true }
        return current != originalData
    }
}

/// Serializes editor reads and writes. A save is rejected if the on-disk bytes
/// changed since open, preventing silent overwrites from another editor/process.
public actor WorkspaceDocumentEditor {
    private let store: WorkspaceStore

    public init(store: WorkspaceStore) {
        self.store = store
    }

    public func open(_ relativePath: String) throws -> WorkspaceDocumentBuffer {
        let data = try store.read(relativePath)
        guard let text = String(data: data, encoding: .utf8) else {
            throw WorkspaceEditorError.unsupportedEncoding
        }
        return WorkspaceDocumentBuffer(path: relativePath, text: text, originalData: data)
    }

    @discardableResult
    public func save(_ buffer: WorkspaceDocumentBuffer) throws -> WorkspaceDocumentBuffer {
        guard let updated = buffer.text.data(using: .utf8) else {
            throw WorkspaceEditorError.unsupportedEncoding
        }
        do {
            try store.write(updated, to: buffer.path, ifCurrentDataEquals: buffer.originalData)
        } catch WorkspaceStoreError.fileChanged {
            throw WorkspaceEditorError.concurrentModification
        }
        return WorkspaceDocumentBuffer(path: buffer.path, text: buffer.text, originalData: updated)
    }
}
