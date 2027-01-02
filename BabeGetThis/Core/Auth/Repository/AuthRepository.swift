import Foundation

/// The signed-in user as the app sees it (Android `core/auth/model/User`).
struct AuthUser: Equatable, Sendable {
    let id: String
    let email: String
    let name: String
}

/// The two outcomes of a *successful* sign-up (Android `RegisterResult`):
/// - `signedIn`: "Confirm email" is OFF, so a session exists and the user is in now.
/// - `confirmationRequired`: "Confirm email" is ON, so the user must confirm first.
enum AuthRegisterResult: Equatable, Sendable {
    case signedIn(AuthUser)
    case confirmationRequired
}

/// Email account operations (Android `AuthRepository`). Every call except `logout`
/// fails fast with `.network` when offline. Cancellation is rethrown, never mapped.
protocol AuthRepository: Sendable {
    func register(email: String, password: String, name: String) async throws(CancellationError) -> Result<AuthRegisterResult, AppError>
    func login(email: String, password: String) async throws(CancellationError) -> Result<AuthUser, AppError>

    /// Always succeeds: the local sign-out never depends on the network.
    func logout() async -> Result<Void, AppError>
    func updateUserName(_ name: String) async throws(CancellationError) -> Result<AuthUser, AppError>

    /// Password reset: the request emails an 8-digit code, which works once; verifying it opens a
    /// session, in which the new password can be set as often as it takes. That leaves the user signed in.
    func requestPasswordReset(email: String) async throws(CancellationError) -> Result<Void, AppError>
    func verifyResetCode(email: String, code: String) async throws(CancellationError) -> Result<Void, AppError>
    func setNewPassword(_ newPassword: String, email: String) async throws(CancellationError) -> Result<AuthUser, AppError>

    /// Permanently deletes the account on the server and clears local auth state.
    /// Lists live on the device, so they are untouched.
    func deleteAccount() async throws(CancellationError) -> Result<Void, AppError>
}
