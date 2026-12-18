import Foundation

public struct WorkspaceSearchMatch: Equatable, Sendable, Identifiable {
    public let path: String
    public let lineNumber: Int?
    public let preview: String
    public let isFileNameMatch: Bool

    public var id: String {
        "\(path)#\(lineNumber.map(String.init) ?? "name")"
    }
}

public struct WorkspaceSearchResult: Equatable, Sendable {
    public let matches: [WorkspaceSearchMatch]
    public let scannedEntries: Int
    public let skippedLargeFiles: Int
    public let wasTruncated: Bool
}

/// Bounded recursive search over one app-owned project workspace.
/// It never follows symbolic links (WorkspaceStore rejects them), executes
/// content, or reads files larger than the configured search-file limit.
public struct WorkspaceSearch: Sendable {
    private let store: WorkspaceStore
    private let maximumEntries: Int
    private let maximumMatches: Int
    private let maximumFileBytes: Int

    public init(store: WorkspaceStore,
                maximumEntries: Int = 5_000,
                maximumMatches: Int = 100,
                maximumFileBytes: Int = 1 * 1024 * 1024) {
        self.store = store
        self.maximumEntries = max(1, maximumEntries)
        self.maximumMatches = max(1, maximumMatches)
        self.maximumFileBytes = max(1, maximumFileBytes)
    }

    public func search(_ rawQuery: String) throws -> WorkspaceSearchResult {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return WorkspaceSearchResult(matches: [], scannedEntries: 0,
                                         skippedLargeFiles: 0, wasTruncated: false)
        }

        let needle = query.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                   locale: Locale(identifier: "en_US_POSIX"))
        var pendingDirectories = [""]
        var matches: [WorkspaceSearchMatch] = []
        var scanned = 0
        var skippedLarge = 0
        var truncated = false

        while let directory = pendingDirectories.popLast() {
            let entries = try store.list(directory)
            for entry in entries {
                if scanned >= maximumEntries || matches.count >= maximumMatches {
                    truncated = true
                    break
                }
                scanned += 1

                if entry.isDirectory {
                    pendingDirectories.append(entry.path)
                    continue
                }

                let filename = entry.name.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                                  locale: Locale(identifier: "en_US_POSIX"))
                if filename.contains(needle) {
                    matches.append(WorkspaceSearchMatch(
                        path: entry.path, lineNumber: nil,
                        preview: entry.name, isFileNameMatch: true
                    ))
                    if matches.count >= maximumMatches {
                        truncated = !pendingDirectories.isEmpty || entries.last?.id != entry.id
                        break
                    }
                    continue
                }

                guard entry.byteCount <= maximumFileBytes else {
                    skippedLarge += 1
                    continue
                }

                let data = try store.read(entry.path)
                // Metadata may have changed between list() and read(); enforce
                // the byte ceiling against the bytes actually returned as well.
                guard data.count <= maximumFileBytes else {
                    skippedLarge += 1
                    continue
                }
                guard let text = String(data: data, encoding: .utf8) else { continue }
                for (offset, line) in text.components(separatedBy: .newlines).enumerated() {
                    let foldedLine = line.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                                  locale: Locale(identifier: "en_US_POSIX"))
                    guard foldedLine.contains(needle) else { continue }
                    let preview = String(line.prefix(240))
                    matches.append(WorkspaceSearchMatch(
                        path: entry.path, lineNumber: offset + 1,
                        preview: preview, isFileNameMatch: false
                    ))
                    if matches.count >= maximumMatches {
                        truncated = true
                        break
                    }
                }
                if matches.count >= maximumMatches { break }
            }
            if truncated || matches.count >= maximumMatches { break }
        }

        return WorkspaceSearchResult(matches: matches, scannedEntries: scanned,
                                      skippedLargeFiles: skippedLarge, wasTruncated: truncated)
    }
}
