import Foundation

/// A capability is reported as available only when its real iOS implementation
/// is present. A visible screen or a remote desktop connection is not enough.
public enum CapabilityStatus: String, Codable, Equatable, Sendable {
    case implemented
    case adapterRequired = "adapter_required"
    case platformLimited = "platform_limited"
    case blockedOnStockIOS = "blocked_on_stock_ios"
    case notAudited = "not_audited"
}

public enum CapabilityID: String, CaseIterable, Codable, Sendable {
    case workbench
    case workspaceFiles
    case terminal
    case cliSessions
    case browser
    case browserExtensions
    case claudeDesktop
    case guestVirtualMachine
    case containers
    case proxyRouting
    case toolApprovals
    case plugins
    case audio
    case notifications
    case credentialVault
    case fileTransfer
}

public struct Capability: Codable, Equatable, Sendable, Identifiable {
    public let id: CapabilityID
    public let status: CapabilityStatus
    public let explanation: String

    public init(id: CapabilityID, status: CapabilityStatus, explanation: String) {
        self.id = id
        self.status = status
        self.explanation = explanation
    }
}

/// Conservative initial policy. This is intentionally not a claim that
/// features are already implemented; the new target starts with explicit gaps.
public enum InitialCapabilityPolicy {
    public static let all: [Capability] = [
        .init(id: .workbench, status: .adapterRequired,
              explanation: "Preserve the desktop workbench design; implement the iPhone layout and native lifecycle."),
        .init(id: .workspaceFiles, status: .adapterRequired,
              explanation: "Use the app sandbox and Files document picker; access outside the app container is user-granted."),
        .init(id: .terminal, status: .platformLimited,
              explanation: "A real sandboxed project console is available for pwd, ls, cd, cat, mkdir, touch, and echo. It is not a POSIX shell, cannot spawn arbitrary processes, and does not run Claude Code or provide a PTY."),
        .init(id: .cliSessions, status: .notAudited,
              explanation: "Session state can be migrated only after a supported local execution backend exists."),
        .init(id: .browser, status: .adapterRequired,
              explanation: "Use WKWebView and validate downloads, cookies, authentication, and popup behavior."),
        .init(id: .browserExtensions, status: .platformLimited,
              explanation: "Desktop browser extension APIs are not assumed to exist in WKWebView."),
        .init(id: .claudeDesktop, status: .blockedOnStockIOS,
              explanation: "The macOS Claude Desktop application cannot run as an iOS process."),
        .init(id: .guestVirtualMachine, status: .blockedOnStockIOS,
              explanation: "The existing host VM stack is not a supported general-purpose iPhone VM runtime."),
        .init(id: .containers, status: .blockedOnStockIOS,
              explanation: "A privileged general-purpose Docker daemon is not available to an ordinary iOS app."),
        .init(id: .proxyRouting, status: .platformLimited,
              explanation: "System-wide routing requires supported Network Extension APIs and applicable entitlements."),
        .init(id: .toolApprovals, status: .adapterRequired,
              explanation: "Preserve approval details and implement authorization against the local execution backend."),
        .init(id: .plugins, status: .notAudited,
              explanation: "Each plugin needs an individual transport, permission, and dependency review."),
        .init(id: .audio, status: .adapterRequired,
              explanation: "Use AVFoundation with explicit microphone permission and audio-session interruption handling."),
        .init(id: .notifications, status: .adapterRequired,
              explanation: "Use UserNotifications; background execution is not a persistent daemon."),
        .init(id: .credentialVault, status: .adapterRequired,
              explanation: "Store secrets in Keychain; never treat ordinary preferences as a credential vault."),
        .init(id: .fileTransfer, status: .adapterRequired,
              explanation: "Use native document import/export and share-sheet adapters.")
    ]

    public static func capability(for id: CapabilityID) -> Capability? {
        all.first { $0.id == id }
    }
}
