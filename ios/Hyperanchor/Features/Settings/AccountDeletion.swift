import AuthenticationServices

/// Deleting the account, step by step: Apple's confirmation first for an Apple account (its code lets the server revoke
/// the app's access, App Store 5.1.1(v)), then the server. Only closing Apple's own sheet stops it: when Apple can't be
/// asked at all, the account is deleted without the code, as the server allows. Anything else that goes wrong is said.
@MainActor
enum AccountDeletion {
    enum Outcome { case deleted, cancelled, sessionEnded, failed }

    /// `confirm` nil: an account that needs no confirmation.
    static func run(confirm: (() async throws -> String?)?, delete: (String?) async throws -> Void) async -> Outcome {
        var code: String?
        if let confirm {
            do {
                code = try await confirm()
            } catch let error as ASAuthorizationError where error.code == .canceled {
                return .cancelled
            } catch {
                code = nil
            }
        }
        do {
            try await delete(code)
            return .deleted
        } catch APIError.unauthorized {
            return .sessionEnded
        } catch {
            return .failed
        }
    }
}
