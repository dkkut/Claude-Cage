import XCTest
@testable import CageStandaloneCore

final class StandaloneCredentialVaultTests: XCTestCase {
    private var vault: StandaloneCredentialVault!
    private var service: String!

    override func setUp() {
        super.setUp()
        service = "io.github.dkkut.claude-cage.tests.\(UUID().uuidString)"
        vault = StandaloneCredentialVault(service: service)
    }

    override func tearDown() {
        try? vault.remove("token")
        vault = nil
        service = nil
        super.tearDown()
    }

    func testMissingCredentialReturnsNil() throws {
        XCTAssertNil(try vault.data(for: "token"))
    }

    func testStoresAndReadsOpaqueData() throws {
        let secret = Data([0, 1, 2, 128, 255])
        try vault.set(secret, for: "token")
        XCTAssertEqual(try vault.data(for: "token"), secret)
    }

    func testSetReplacesExistingCredential() throws {
        try vault.set(Data("old".utf8), for: "token")
        try vault.set(Data("new".utf8), for: "token")
        XCTAssertEqual(try vault.data(for: "token"), Data("new".utf8))
    }

    func testRemoveIsIdempotent() throws {
        try vault.set(Data("secret".utf8), for: "token")
        try vault.remove("token")
        try vault.remove("token")
        XCTAssertNil(try vault.data(for: "token"))
    }

    func testRejectsEmptyIdentifier() {
        XCTAssertThrowsError(try vault.set(Data(), for: ""))
    }

    func testServicesAreIsolated() throws {
        let other = StandaloneCredentialVault(service: service + ".other")
        try vault.set(Data("first".utf8), for: "token")
        try other.set(Data("second".utf8), for: "token")
        XCTAssertEqual(try vault.data(for: "token"), Data("first".utf8))
        XCTAssertEqual(try other.data(for: "token"), Data("second".utf8))
        try other.remove("token")
    }
}
