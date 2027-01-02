import Foundation

/// Port of Android's `SupabaseAuthRepository`: email sign-up/in, password reset, profile
/// name, sign-out and account deletion, persisting the session through `AuthStateManager`.
final class SupabaseAuthRepository: AuthRepository, LoginGoogleAuthenticating, LoginAppleAuthenticating {
    private let remote: any AuthRemote
    private let idTokenRemote: (any AuthIdTokenRemote)?
    private let authStateManager: AuthStateManager
    private let networkMonitor: NetworkMonitor
    private let accountSwitch: (any AccountSwitchConfirming)?

    /// `idTokenRemote` defaults to `remote` when it can sign in with an id token.
    init(remote: any AuthRemote, authStateManager: AuthStateManager, networkMonitor: NetworkMonitor,
         idTokenRemote: (any AuthIdTokenRemote)? = nil, accountSwitch: (any AccountSwitchConfirming)? = nil) {
        self.remote = remote
        self.idTokenRemote = idTokenRemote ?? (remote as? any AuthIdTokenRemote)
        self.authStateManager = authStateManager
        self.networkMonitor = networkMonitor
        self.accountSwitch = accountSwitch
    }

    /// AUTH-05 (Android `signInWithGoogle`). Google puts the email and name in user_metadata,
    /// so there is nothing to fall back on.
    func signInWithGoogle(idToken: String, rawNonce: String) async -> Result<AuthUser, AppError> {
        await signInWithIdToken(.google, idToken: idToken, rawNonce: rawNonce, fallbackName: "",
                                failureMessage: AuthErrorMapper.googleSignInFailed)
    }

    /// AUTH-06. Apple gives the full name only on the first authorisation and Supabase doesn't
    /// keep it, so a non-empty one is stored as `user_metadata.name` right after signing in.
    func signInWithApple(idToken: String, rawNonce: String, fullName: String?) async -> Result<AuthUser, AppError> {
        let name = fullName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let result = await signInWithIdToken(.apple, idToken: idToken, rawNonce: rawNonce, fallbackName: name,
                                             failureMessage: AuthErrorMapper.appleSignInFailed)
        guard case .success = result, !name.isEmpty else { return result }
        // The user is signed in either way; a failed name update keeps the sign-in.
        if case .success(let renamed)? = try? await updateUserName(name) { return .success(renamed) }
        return result
    }

    /// Both providers' failures read as "<provider> sign-in failed"; offline and timeouts keep
    /// their own messages.
    private func signInWithIdToken(_ provider: IdTokenProvider, idToken: String, rawNonce: String,
                                   fallbackName: String, failureMessage: String) async -> Result<AuthUser, AppError> {
        guard let idTokenRemote else { return .failure(.auth(failureMessage)) }
        let result: Result<AuthUser, AppError>
        do {
            result = try await runCatchingAuth {
                let session = try await idTokenRemote.signInWithIdToken(
                    provider: provider, idToken: idToken, rawNonce: rawNonce)
                return try await persist(session, fallbackName: fallbackName, fallbackEmail: "")
            }
        } catch {
            return .failure(.auth(failureMessage))
        }
        if case .failure(.auth(_)) = result { return .failure(.auth(failureMessage)) }
        return result
    }

    func register(email: String, password: String, name: String) async throws(CancellationError) -> Result<AuthRegisterResult, AppError> {
        try await runCatchingAuth {
            // "Confirm email" OFF: sign-up creates a session at once. ON: no session yet.
            guard let session = try await remote.signUp(email: email, password: password, name: name) else {
                return .confirmationRequired
            }
            return .signedIn(try await persist(session, fallbackName: name, fallbackEmail: email))
        }
    }

    func login(email: String, password: String) async throws(CancellationError) -> Result<AuthUser, AppError> {
        try await runCatchingAuth {
            let session = try await remote.signIn(email: email, password: password)
            return try await persist(session, fallbackName: Self.localPart(of: email), fallbackEmail: email)
        }
    }

    func logout() async -> Result<Void, AppError> {
        // NOT wrapped in runCatchingAuth: its offline guard would abort logout and leave
        // the user stuck signed in. Logout must always succeed locally.
        //
        // Our own state first: clearing the Supabase session fires its signed-out event,
        // which the app mirrors as a LOST session, a no-op only once the user id is gone.
        // The other way round, every sign-out passed through "session expired".
        authStateManager.logout()
        await clearSupabaseSession()
        return .success(())
    }

    func updateUserName(_ name: String) async throws(CancellationError) -> Result<AuthUser, AppError> {
        try await runCatchingAuth {
            let updated = try await remote.updateName(name)
            // Keep the locally cached name in sync for the profile screen.
            authStateManager.updateName(name)
            return Self.user(updated, fallbackName: name, fallbackEmail: authStateManager.currentEmail() ?? "")
        }
    }

    func requestPasswordReset(email: String) async throws(CancellationError) -> Result<Void, AppError> {
        try await runCatchingAuth {
            try await remote.requestPasswordReset(email: email)
        }
    }

    func verifyResetCode(email: String, code: String) async throws(CancellationError) -> Result<Void, AppError> {
        try await runCatchingAuth {
            try await remote.verifyRecoveryCode(email: email, code: code)
        }
    }

    func setNewPassword(_ newPassword: String, email: String) async throws(CancellationError) -> Result<AuthUser, AppError> {
        try await runCatchingAuth {
            try await remote.updatePassword(newPassword)
            guard let session = remote.currentSession() else { throw AuthRepositoryFailure.noSession }
            return try await persist(session, fallbackName: Self.localPart(of: email), fallbackEmail: email)
        }
    }

    func deleteAccount() async throws(CancellationError) -> Result<Void, AppError> {
        try await runCatchingAuth {
            try requireSessionToDelete()
            do {
                try await remote.deleteUser()
            } catch {
                // Supabase drops a session whose refresh was refused.
                try requireSessionToDelete()
                throw error
            }
            // The user row is gone, so the server can't cleanly end the session: clear
            // everything locally, in the same order as logout().
            authStateManager.logout()
            await clearSupabaseSession()
        }
    }

    // MARK: - Helpers

    /// The session must be that of the account on screen. After a lost session Supabase can hold
    /// another's: an unfinished password reset signs its account in there.
    private func requireSessionToDelete() throws {
        guard let session = remote.currentSession(), session.user.id == authStateManager.dataOwnerId else {
            throw AppErrorException(.auth(String(localized: .authErrorSignInToDelete)))
        }
    }

    /// After a lost session the last account's lists are still here, and another account's sign-in
    /// removes them (ACCT-03), with the changes that never reached the server.
    private func confirmReplacingLists(with userId: String) async throws {
        guard let accountSwitch, let previous = authStateManager.dataOwnerId, previous != userId,
              await !accountSwitch.mayReplaceLists(of: previous) else { return }
        await clearSupabaseSession()
        throw AppErrorException(.unauthorized(String(localized: .accountSwitchDeclined)))
    }

    /// A failed sign-out (offline) still clears the stored session, so it is ignored.
    private func clearSupabaseSession() async {
        try? await remote.signOut()
    }

    /// Copies the session into our own storage (which flips the state to authenticated)
    /// and returns the domain user.
    private func persist(_ session: AuthRemoteSession, fallbackName: String,
                         fallbackEmail: String) async throws -> AuthUser {
        let user = session.user
        try await confirmReplacingLists(with: user.id)
        let email = user.email ?? fallbackEmail
        // No name anywhere: use the email's local part rather than a blank name.
        let name = user.metadataName ?? (Self.isBlank(fallbackName) ? Self.localPart(of: email) : fallbackName)
        authStateManager.login(token: session.accessToken, userId: user.id, userName: name, userEmail: email)
        return AuthUser(id: user.id, email: email, name: name)
    }

    private static func user(_ user: AuthRemoteUser, fallbackName: String, fallbackEmail: String) -> AuthUser {
        AuthUser(id: user.id, email: user.email ?? fallbackEmail, name: user.metadataName ?? fallbackName)
    }

    /// Kotlin's `substringBefore("@")`: the whole string when there is no "@".
    private static func localPart(of email: String) -> String {
        String(email.prefix { $0 != "@" })
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// One place to turn auth failures into AppErrors. Supabase errors are mapped by
    /// message (`AuthErrorMapper`), not by `SafeCall`'s status mapping.
    private func runCatchingAuth<T>(_ block: () async throws -> T) async throws(CancellationError) -> Result<T, AppError> {
        // Fail fast offline with a clean message instead of a raw transport error.
        guard networkMonitor.isOnline() else { return .failure(.network()) }
        do {
            return .success(try await block())
        } catch is CancellationError {
            // A screen torn down mid-login simply stops; it is not "Authentication failed".
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled && Task.isCancelled {
            throw CancellationError()
        } catch let error as AppErrorException {
            return .failure(error.appError)
        } catch let error as URLError where error.code == .timedOut {
            return .failure(.timeout())
        } catch {
            // The connection can drop mid-request with the transport error wrapped
            // several causes deep: walk the chain before calling it bad credentials.
            if AuthErrorMapper.isNetworkFailure(error) { return .failure(.network()) }
            return .failure(.auth(AuthErrorMapper.friendlyMessage(for: error)))
        }
    }
}

/// Repository-side failures. Their text is never shown: the mapper turns them into
/// generic copy, as Android does for its `error(...)` calls.
enum AuthRepositoryFailure: Error, Equatable {
    case noSession
}
