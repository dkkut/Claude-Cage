import XCTest
@testable import CageStandaloneCore

final class CapabilityTests: XCTestCase {
    func testEveryCapabilityHasAnExplicitInitialStatus() {
        XCTAssertEqual(
            Set(InitialCapabilityPolicy.all.map(\.id)),
            Set(CapabilityID.allCases)
        )
        XCTAssertTrue(InitialCapabilityPolicy.all.allSatisfy {
            !$0.explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
    }

    func testDesktopOnlyRuntimeIsNotAdvertisedAsImplemented() {
        XCTAssertEqual(
            InitialCapabilityPolicy.capability(for: .claudeDesktop)?.status,
            .blockedOnStockIOS
        )
        XCTAssertEqual(
            InitialCapabilityPolicy.capability(for: .guestVirtualMachine)?.status,
            .blockedOnStockIOS
        )
        XCTAssertEqual(
            InitialCapabilityPolicy.capability(for: .containers)?.status,
            .blockedOnStockIOS
        )
        XCTAssertEqual(
            InitialCapabilityPolicy.capability(for: .terminal)?.status,
            .platformLimited
        )
    }

    func testUnknownFutureCapabilityCannotBeSilentlyMarkedAvailable() {
        XCTAssertEqual(InitialCapabilityPolicy.all.count, CapabilityID.allCases.count)
        XCTAssertFalse(InitialCapabilityPolicy.all.contains { $0.status == .implemented })
    }
}
