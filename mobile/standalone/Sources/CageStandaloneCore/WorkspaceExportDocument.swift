import SwiftUI
import UniformTypeIdentifiers

/// Immutable snapshot of a workspace file for the system document exporter.
/// The exporter receives bytes read through WorkspaceStore, never a raw path.
public struct WorkspaceExportDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.data] }

    public let data: Data

    public init(data: Data) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
