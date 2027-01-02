import AuthenticationServices
import Supabase
import UIKit

/// The server function that disconnects Sign in with Apple (supabase/functions/revoke-apple-access).
protocol AppleAccessRemote: Sendable {
    func isSignedInWithApple(accountId: String) -> Bool
    func isReady() async -> Bool
    func revoke(authorizationCode: String) async throws
}

struct SupabaseAppleAccessRemote: AppleAccessRemote {
    private static let function = "revoke-apple-access"
    let client: SupabaseClient

    func isSignedInWithApple(accountId: String) -> Bool {
        guard let user = client.auth.currentSession?.user,
              user.id.uuidString.lowercased() == accountId else { return false }
        return user.identities?.contains { $0.provider == "apple" } ?? false
    }

    func isReady() async -> Bool {
        (try? await client.withLiveSession.functions
            .invoke(Self.function, options: FunctionInvokeOptions(method: .get))) != nil
    }

    func revoke(authorizationCode: String) async throws {
        try await client.withLiveSession.functions
            .invoke(Self.function, options: FunctionInvokeOptions(body: ["authorization_code": authorizationCode]))
    }
}

/// Apple only revokes with a code from a fresh authorisation, so its sheet comes up once more.
enum AppleReauthorization: Equatable, Sendable {
    case authorized(code: String)
    case cancelled
    case failed
}

@MainActor
protocol AppleReauthorizing: Sendable {
    func reauthorize() async -> AppleReauthorization
}

/// Takes the app off the user's Apple Account, before their account here is deleted. Everything but the
/// user's own "Cancel" lets the deletion go on: a server without the function, no Apple sign-in, a failure.
struct AppleAccess: Sendable {
    let accountId: String?
    let remote: any AppleAccessRemote
    let reauthorizer: any AppleReauthorizing

    /// Returns false when the user closed Apple's sheet.
    func disconnect() async -> Bool {
        guard let accountId, remote.isSignedInWithApple(accountId: accountId), await remote.isReady() else { return true }
        switch await reauthorizer.reauthorize() {
        case .authorized(let code):
            try? await remote.revoke(authorizationCode: code)
            return true
        case .failed:
            return true
        case .cancelled:
            return false
        }
    }
}

@MainActor
final class SystemAppleReauthorizer: NSObject, AppleReauthorizing {
    private var waiting: CheckedContinuation<AppleReauthorization, Never>?

    func reauthorize() async -> AppleReauthorization {
        guard waiting == nil else { return .failed }
        let controller = ASAuthorizationController(authorizationRequests: [ASAuthorizationAppleIDProvider().createRequest()])
        controller.delegate = self
        controller.presentationContextProvider = self
        return await withCheckedContinuation {
            waiting = $0
            controller.performRequests()
        }
    }

    private func finish(_ result: AppleReauthorization) {
        waiting?.resume(returning: result)
        waiting = nil
    }
}

extension SystemAppleReauthorizer: ASAuthorizationControllerDelegate {
    func authorizationController(controller: ASAuthorizationController,
                                 didCompleteWithAuthorization authorization: ASAuthorization) {
        let code = (authorization.credential as? ASAuthorizationAppleIDCredential)?.authorizationCode
            .flatMap { String(data: $0, encoding: .utf8) }
        finish(code.map(AppleReauthorization.authorized) ?? .failed)
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: any Error) {
        finish(AppleIdTokenSignIn.isCancel(error) ? .cancelled : .failed)
    }
}

extension SystemAppleReauthorizer: ASAuthorizationControllerPresentationContextProviding {
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.lazy.compactMap(\.keyWindow).first ?? ASPresentationAnchor()
    }
}
