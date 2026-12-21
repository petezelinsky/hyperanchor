import Foundation

// STUB, deleted at the merge: the data package brings these three functions of the model. They only let the screens be
// built and looked at in the demo (`-offline`: signing out finds changes that can't be sent, erasing fails).
extension AppModel {
    func signOut() async -> Bool {
        if launch.offline {
            try? await Task.sleep(for: .seconds(1.5))
            return false
        }
        signOutAnyway()
        return true
    }

    func signOutAnyway() {
        let leave: () -> Void = signOut
        leave()
    }

    func eraseData() async throws {
        // Never against a real server: what stands in for erasing here is the demo's own deletion.
        guard launch.demo else { throw APIError.offline }
        try await session.backend.deleteAccount(appleAuthorizationCode: nil)
        store?.reset()
        goals?.reset()
    }
}
