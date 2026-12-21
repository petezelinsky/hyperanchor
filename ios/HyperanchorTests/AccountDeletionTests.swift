import AuthenticationServices
import XCTest
@testable import Hyperanchor

/// Deleting the account never fails without a word: only closing Apple's own sheet stops it silently.
@MainActor
final class AccountDeletionTests: XCTestCase {
    func testClosingApplesSheetChangesNothing() async {
        var asked = false
        let outcome = await AccountDeletion.run(confirm: { throw ASAuthorizationError(.canceled) }, delete: { _ in asked = true })
        XCTAssertEqual(outcome, .cancelled)
        XCTAssertFalse(asked)
    }

    func testAppleOutOfReachStillDeletes() async {
        for error in [ASAuthorizationError(.unknown), URLError(.cannotParseResponse)] as [Error] {
            var codes: [String?] = []
            let outcome = await AccountDeletion.run(confirm: { throw error }, delete: { codes.append($0) })
            XCTAssertEqual(outcome, .deleted)
            XCTAssertEqual(codes, [nil])
        }
    }

    func testApplesCodeReachesTheServer() async {
        var codes: [String?] = []
        let outcome = await AccountDeletion.run(confirm: { "code" }, delete: { codes.append($0) })
        XCTAssertEqual(outcome, .deleted)
        XCTAssertEqual(codes, ["code"])
    }

    func testAnyFailureOfTheRequestIsSaid() async {
        let untrusted = await AccountDeletion.run(confirm: nil, delete: { _ in throw URLError(.serverCertificateUntrusted) })
        XCTAssertEqual(untrusted, .failed)
        let offline = await AccountDeletion.run(confirm: nil, delete: { _ in throw APIError.offline })
        XCTAssertEqual(offline, .failed)
        let ended = await AccountDeletion.run(confirm: nil, delete: { _ in throw APIError.unauthorized })
        XCTAssertEqual(ended, .sessionEnded)
    }
}
