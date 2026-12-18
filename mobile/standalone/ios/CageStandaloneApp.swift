import SwiftUI
import CageStandaloneCore

@main
struct CageStandaloneApp: App {
    private let workspaceRoot: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let root = base.appendingPathComponent("CageStandaloneWorkspace", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }()

    var body: some Scene {
        WindowGroup {
            WorkspaceBrowserView(rootURL: workspaceRoot)
                .preferredColorScheme(nil)
        }
    }
}
