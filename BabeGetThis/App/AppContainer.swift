import Foundation
import Observation
import Supabase
import SwiftUI

/// Composition root. Builds every long-lived dependency once and hands it to
/// the views. No DI framework: add properties here as features land.
@Observable
@MainActor
final class AppContainer {
    let config: AppConfig
    let authState: AuthStateManager
    let welcome: WelcomeRepository
    let session: StartSession
    let welcomeViewModel: WelcomeViewModel
    let database: AppDatabase
    let listRepository: ShoppingListRepository
    let itemRepository: ShoppingItemRepository
    /// Device-local ownership facts (adoption notice, locks, unverified claims).
    let ownership: any ListOwnershipStore
    @ObservationIgnored let gotThisPrefs: any GotThisPrefs
    @ObservationIgnored let gotThisSwitches: GotThisSwitches
    @ObservationIgnored let notificationRouter: NotificationRouter
    @ObservationIgnored private let notifications: any NotificationGate
    let lists: ListsViewModel
    /// The app's real `SyncKicking`: kicks on auth, network and foreground once `start()` ran.
    let syncTrigger: SyncTrigger
    /// Lists pushed on launch (from `-openList <id>`), for deterministic screenshots.
    let initialPath: [ShoppingListSummary]

    init(config: AppConfig, authState: AuthStateManager = AuthStateManager(tokenStore: KeychainTokenStore()),
         database: AppDatabase, welcome: WelcomeRepository = WelcomeRepository(), forcedScreen: StartScreen? = nil,
         initialPath: [ShoppingListSummary] = [],
         ownership: any ListOwnershipStore = PrefsListOwnershipStore(),
         gotThisPrefs: any GotThisPrefs = UserDefaultsGotThisPrefs(),
         featureFlags: (any FeatureFlagSource)? = nil,
         notifications: any NotificationGate = SystemNotificationGate(),
         telemetry: TelemetryVendors = .noOp,
         telemetryConsentStore: any TelemetryConsentStore = UserDefaultsTelemetryConsentStore(),
         telemetryMarkers: TelemetryMarkers = TelemetryMarkers()) {
        self.config = config
        self.authState = authState
        self.welcome = welcome
        let session = StartSession(authState: authState, welcome: welcome, forcedScreen: forcedScreen)
        self.session = session
        self.welcomeViewModel = WelcomeViewModel(
            welcome: welcome, analytics: TrackingWelcomeAnalytics(analytics: telemetry.analytics),
            onGuestChosen: { session.refresh() })
        self.database = database
        self.analytics = telemetry.analytics
        self.crashReporter = telemetry.crashReporter
        self.authAnalytics = TrackingAuthAnalytics(analytics: telemetry.analytics)
        let listAnalytics = TrackingListAnalytics(
            analytics: telemetry.analytics, markers: telemetryMarkers, authState: authState)
        self.listAnalytics = listAnalytics
        let telemetryConsent = TelemetryConsent(
            store: telemetryConsentStore, analytics: telemetry.analytics, crashReporter: telemetry.crashReporter)
        self.telemetryConsent = telemetryConsent
        // The monitor is made per check, so building a container starts no path monitor.
        let telemetryContext = TelemetryContext(
            analytics: telemetry.analytics, crashReporter: telemetry.crashReporter,
            isOnline: { NetworkMonitor().isOnline() }, consent: telemetryConsent,
            dataShape: DatabaseTelemetryDataShape(items: database.items, lists: database.lists),
            flavor: config.environment.rawValue)
        self.telemetryContext = telemetryContext
        self.screenTracker = ScreenTracker { screen in telemetryContext.onScreen(screen) }
        // Every repository failure is offered to crash reporting, which keeps only Unknown and
        // Database errors (ERR-03). Everything the container builds reports through this one
        // reporter; nothing outside tests uses `SilentAppErrorReporter`.
        let errorReporter = ErrorReporter(crashReporter: telemetry.crashReporter)
        self.errorReporter = errorReporter
        let safeCall = SafeCall(reporter: errorReporter)
        self.safeCall = safeCall
        self.categoryRepository = CategoryRepository(dao: database.categories, safeCall: safeCall)
        self.notifications = notifications
        self.notificationRouter = NotificationRouter(
            lists: database.lists, ownerId: { [authState] in authState.dataOwnerId }, analytics: telemetry.analytics)
        let containerRef = WeakContainerRef()
        // The trigger reaches the engine only once `start()` has turned sync on, so building the
        // container (tests, `-sampleData`) opens no Supabase client and never touches the network.
        let syncTrigger = SyncTrigger(engine: { [containerRef] in
            await containerRef.container?.syncTriggerEngine()
        }, afterSync: { [containerRef] in
            await containerRef.container?.runningLow.refresh(.allowed)
        })
        self.syncTrigger = syncTrigger
        // catchUp lets leaving an empty list that is on the server delete it (DATA-06). It goes
        // through the same gate as the trigger: an unstarted container fails it, so the list
        // stays and no Supabase client is built, and a started one uses the injected engine.
        let listRepository = ShoppingListRepository(
            listDao: database.lists, itemDao: database.items, categoryDao: database.categories,
            authStateManager: authState, syncKicker: syncTrigger, safeCall: safeCall,
            catchUp: { [containerRef] listId in
                guard let engine = await containerRef.container?.syncTriggerEngine() else {
                    return .failure(.unknown())
                }
                return try await engine.catchUp(listId: listId)
            })
        self.listRepository = listRepository
        self.itemRepository = ShoppingItemRepository(
            itemDao: database.items, categoryDao: database.categories, listDao: database.lists,
            syncKicker: syncTrigger, safeCall: safeCall)
        self.ownership = ownership
        self.gotThisPrefs = gotThisPrefs
        self.gotThisSwitches = GotThisSwitches(prefs: gotThisPrefs, flags: featureFlags ?? config.featureFlags)
        // Join goes through `shareRepository`, resolved on the first join so building the lists
        // opens no Supabase client.
        let joiner = DeferredListJoiner { [containerRef] in containerRef.container?.shareRepository }
        self.lists = ListsViewModel(repository: listRepository, authState: authState,
                                    shareJoiner: joiner, ownership: ownership, analytics: listAnalytics)
        self.initialPath = initialPath
        // Sync and auth are resolved on the first save, sign-out or deletion, so building the
        // profile opens no Supabase client.
        self.profile = ProfileViewModel(
            account: authState,
            auth: DeferredProfileAuth { [containerRef] in
                guard let container = containerRef.container else { return UnavailableProfileAuth() }
                return container.authRepository
            },
            sync: DeferredProfileSync { [containerRef] in containerRef.container?.syncEngine },
            welcome: welcome,
            disconnectApple: { [containerRef] in await containerRef.container?.appleAccess.disconnect() ?? true })
        containerRef.container = self
        gotThisSwitches.onRunningLowChanged = { [weak self] in self?.replanRunningLow() }
    }

    /// The profile sheet's state (PROF-01..03). Owned here so a sign-out or deletion finishes
    /// after the sheet closes.
    let profile: ProfileViewModel

    /// Telemetry (TEL-01..03): Firebase in Staging and Prod once configured, no-ops otherwise.
    @ObservationIgnored let analytics: any AnalyticsRepository
    @ObservationIgnored let crashReporter: any CrashReporter
    /// Sign-in and sign-up events, for the auth view models.
    @ObservationIgnored let authAnalytics: TrackingAuthAnalytics
    /// Item, list-completion and sharing events, for the lists and every list detail screen (TEL-04).
    @ObservationIgnored let listAnalytics: TrackingListAnalytics
    /// Applies a consent change at the vendor as well as storing it (TEL-02).
    @ObservationIgnored let telemetryConsent: TelemetryConsent
    @ObservationIgnored let telemetryContext: TelemetryContext
    /// Feeds `telemetryContext.onScreen(_:)` from the screens' `.reportsScreen(_:)` (TEL-03).
    @ObservationIgnored let screenTracker: ScreenTracker
    /// Keeps analytics and crash identity following the signed-in user.
    @ObservationIgnored private var telemetryIdentity: AuthStateSubscription?
    @ObservationIgnored private var runningLowOwner: AuthStateSubscription?

    /// Hands every mapped error to `crashReporter` (ERR-03), for the view models that report
    /// failures of their own (sign-in).
    @ObservationIgnored let errorReporter: any AppErrorReporter
    /// Categories for the add/edit item sheet, on the reporting `safeCall`.
    @ObservationIgnored let categoryRepository: CategoryRepository

    @ObservationIgnored private let safeCall: SafeCall
    /// What the trigger kicks; nil until `start()`, so unstarted containers never sync.
    @ObservationIgnored private var startedSyncEngine: (() -> any SyncTriggerEngine)?
    /// Mirrors Supabase's session into `authState` for as long as the app runs.
    @ObservationIgnored private var sessionObservation: Task<Void, Never>?

    /// App start (APP-05, Android `BabeGetThisApp.onCreate`): register the sync trigger, then
    /// restore the auth state, both before the first screen decision. The trigger sees the
    /// restored state, so launching signed in kicks a sync. Then Supabase's session is mirrored
    /// (AUTH-03): rotated tokens are saved and a session Supabase lost expires here.
    /// `syncEngine`, `network` and `sessionStatuses` are for tests; the app uses the real
    /// engine, `NWPathMonitor` and the Supabase client's auth events.
    func start(syncEngine engine: (any SyncTriggerEngine)? = nil,
               network: any NetworkAvailabilitySource = SystemNetworkAvailability(),
               sessionStatuses: AsyncStream<SupabaseSessionStatus>? = nil) {
        // Consent and the static crash keys before anything else is recorded.
        telemetryContext.onAppStart()
        // Identity is the Supabase user UUID only, from the same signal for both vendors.
        telemetryIdentity = authState.observeDataOwner { [telemetryContext] userId in
            telemetryContext.onUserChanged(userId)
        }
        // Signing out must take the account's planned notification along.
        runningLowOwner = authState.observeDataOwner { [weak self] _ in
            Task { @MainActor in self?.replanRunningLow() }
        }
        if let engine {
            startedSyncEngine = { engine }
        } else {
            startedSyncEngine = { [unowned self] in self.syncEngine }
        }
        syncTrigger.register(authStates: authState, network: network)
        authState.initialize()
        // After initialize(), so the first rotated token finds the restored account.
        let observer = SessionObserver(authState: authState)
        sessionObservation = if let sessionStatuses {
            observer.observe(sessionStatuses)
        } else {
            observer.observe(auth: supabaseClient.auth)
        }
        Task { await loadFeatureFlags() }
        Task.detached { [gotThisBackfill, safeCall] in
            _ = try? await safeCall { try await gotThisBackfill.runOnce() }
        }
    }

    /// Feed the app's `scenePhase` here.
    func scenePhaseChanged(_ phase: ScenePhase) {
        syncTrigger.scenePhaseChanged(phase)
        guard startedSyncEngine != nil else { return }
        switch phase {
        case .active: Task { await loadFeatureFlags() }
        case .background: Task { await runningLow.refresh(.onlyWeeksAlreadyWon) }
        default: break
        }
    }

    private func loadFeatureFlags() async {
        if await gotThisSwitches.loadFlagsIfNeeded() { syncTrigger.syncNow() }
    }

    fileprivate func syncTriggerEngine() -> (any SyncTriggerEngine)? {
        startedSyncEngine?()
    }

    /// A fresh voice capture view model per sheet: real microphone, real transcribe API.
    func makeVoiceCaptureViewModel() -> VoiceCaptureViewModel {
        let auth = TranscribeBearerAuth(tokenStore: KeychainTokenStore(), authStateManager: authState)
        return VoiceCaptureViewModel(
            recorder: AVVoiceRecorder(),
            transcriber: TranscribeClient(baseURL: config.apiBaseURL, auth: auth),
            consent: VoiceSharingConsent(currentUserId: { [authState] in authState.dataOwnerId }),
            analytics: TrackingVoiceCaptureAnalytics(analytics: analytics))
    }

    /// The list detail screen's view models for one list, both reporting to `listAnalytics`
    /// (TEL-04). A failed share shows on the items' snackbar. `sharer` is for tests; the app
    /// shares through `shareRepository`, found when a share starts, so opening a list builds no
    /// Supabase client.
    func makeListDetailModels(forList listId: String, sharer: (any ListSharing)? = nil) -> ListDetailModels {
        let items = ListDetailViewModel(listId: listId, source: itemRepository, analytics: listAnalytics,
                                        hintOutcomes: hintTracker)
        let shareLive = ShareLiveViewModel(
            listId: listId, authState: { [authState] in authState.authState },
            sharer: sharer ?? DeferredListSharer { [self] in self.shareRepository },
            analytics: listAnalytics, reportError: { items.errorMessage = $0 })
        let gotThis = GotThisViewModel(
            listId: listId, repository: gotThisRepository, switches: gotThisSwitches, tracker: hintTracker,
            prefs: gotThisPrefs, analytics: analytics, notifications: notifications,
            onHeadsUpAllowed: { [runningLow] in await runningLow.refresh(.allowed) },
            addItem: { await items.addUsual($0) },
            now: Self.nowMillis, zone: { .current })
        return ListDetailModels(items: items, shareLive: shareLive, gotThis: gotThis)
    }

    // MARK: - Supabase and sync

    /// One client for auth and PostgREST, so server calls carry the signed-in session. Built on
    /// first use: the started app opens it at launch to mirror the session, and unstarted
    /// containers (tests, previews, screenshots) never open one.
    @ObservationIgnored private var cachedSupabaseClient: SupabaseClient?

    private var supabaseClient: SupabaseClient {
        if let cachedSupabaseClient { return cachedSupabaseClient }
        let client = SupabaseClient(supabaseURL: config.supabaseURL, supabaseKey: config.supabaseAnonKey)
        cachedSupabaseClient = client
        return client
    }

    @ObservationIgnored private var cachedSharedListRemote: (any SharedListRemote)?
    @ObservationIgnored private var cachedSyncEngine: SyncEngine?
    @ObservationIgnored private var cachedShareRepository: ShareRepository?

    var sharedListRemote: any SharedListRemote {
        if let cachedSharedListRemote { return cachedSharedListRemote }
        let remote = SupabaseSharedListRemote(client: supabaseClient)
        cachedSharedListRemote = remote
        return remote
    }

    /// Built once, on the first kick, share, join or list catch-up.
    var syncEngine: SyncEngine {
        if let cachedSyncEngine { return cachedSyncEngine }
        let syncPoints = PrefsSyncPointStore()
        let gotThis = GotThisSync(
            database: database, remote: gotThisRemote, prefs: gotThisPrefs,
            syncPoints: syncPoints, backfill: gotThisBackfill, now: Self.nowMillis)
        let engine = SyncEngine(
            listDao: database.lists, itemDao: database.items, remote: sharedListRemote,
            syncPoints: syncPoints, ownership: ownership, gotThis: gotThis,
            currentUserId: { [authState] in authState.liveSessionUserId }, safeCall: safeCall)
        cachedSyncEngine = engine
        return engine
    }

    private var gotThisBackfill: GotThisBackfill {
        GotThisBackfill(database: database, prefs: gotThisPrefs, now: Self.nowMillis)
    }

    @Sendable nonisolated private static func nowMillis() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000).rounded())
    }

    var shareRepository: ShareRepository {
        if let cachedShareRepository { return cachedShareRepository }
        let repository = ShareRepository(
            lists: database.lists, remote: sharedListRemote, syncEngine: syncEngine,
            currentUserId: { [authState] in authState.liveSessionUserId }, safeCall: safeCall)
        cachedShareRepository = repository
        return repository
    }

    // MARK: - Got This

    private var gotThisRepository: GotThisRepository {
        GotThisRepository(database: database, prefs: gotThisPrefs, syncKicker: syncTrigger, safeCall: safeCall,
                          now: Self.nowMillis)
    }

    private var hintTracker: HintTracker {
        HintTracker(writer: database.writer, analytics: analytics, switches: gotThisSwitches, prefs: gotThisPrefs,
                    safeCall: safeCall, now: Self.nowMillis, zone: { .current })
    }

    var settingsDependencies: SettingsDependencies {
        SettingsDependencies(consent: telemetryConsent, gotThis: gotThisSwitches, purchaseHistory: purchaseHistory,
                             notifications: notifications)
    }

    var purchaseHistory: any PurchaseHistoryClearing {
        OwnPurchaseHistory(repository: gotThisRepository, ownerId: { [authState] in authState.dataOwnerId },
                           onCleared: { [runningLow] in await runningLow.refresh(.allowed) })
    }

    @ObservationIgnored private(set) lazy var runningLow = RunningLowScheduler(
        repository: gotThisRepository, prefs: gotThisPrefs, switches: gotThisSwitches, notifications: notifications,
        remote: { [weak self] in await self?.gotThisRemote },
        ownerId: { [authState] in authState.dataOwnerId },
        liveSessionUserId: { [authState] in authState.liveSessionUserId }, now: Self.nowMillis, zone: { .current })

    private var gotThisRemote: any GotThisRemote { SupabaseGotThisRemote(client: supabaseClient) }

    private func replanRunningLow() {
        Task { await runningLow.refresh(.allowed) }
    }

    // MARK: - Auth screens

    private var appleAccess: AppleAccess {
        AppleAccess(accountId: authState.dataOwnerId, remote: SupabaseAppleAccessRemote(client: supabaseClient),
                    reauthorizer: appleReauthorizer)
    }

    @ObservationIgnored private let appleReauthorizer = SystemAppleReauthorizer()

    @ObservationIgnored private(set) lazy var accountSwitchPrompt = AccountSwitchPrompt(
        hasUnsyncedChanges: { [weak self] accountId in
            await DeferredProfileSync { self?.syncEngine }.hasUnsyncedChanges(accountId: accountId)
        })

    @ObservationIgnored private var cachedAuthRepository: SupabaseAuthRepository?

    /// Email, Google and Apple sign-in, all on the one shared `SupabaseClient`.
    private var authRepository: SupabaseAuthRepository {
        if let cachedAuthRepository { return cachedAuthRepository }
        let repository = SupabaseAuthRepository(
            remote: SupabaseAuthRemote(client: supabaseClient), authStateManager: authState,
            networkMonitor: NetworkMonitor(), accountSwitch: accountSwitchPrompt)
        cachedAuthRepository = repository
        return repository
    }

    func makeLoginViewModel() -> LoginViewModel {
        let googleTokens = GoogleIdTokenRequester(
            infoDictionary: Bundle.main.infoDictionary, networkMonitor: NetworkMonitor(), sheet: LiveGoogleSignInSheet())
        return LoginViewModel(authRepository: authRepository, googleAuth: authRepository,
                              googleTokens: googleTokens, appleAuth: authRepository, analytics: authAnalytics,
                              reporter: errorReporter)
    }

    func makeRegisterViewModel() -> RegisterViewModel {
        RegisterViewModel(authRepository: authRepository, analytics: authAnalytics)
    }

    func makeForgotPasswordViewModel() -> ForgotPasswordViewModel {
        ForgotPasswordViewModel(authRepository: authRepository)
    }

    static func live(bundle: Bundle = .main, arguments: [String] = ProcessInfo.processInfo.arguments) -> AppContainer {
        let config: AppConfig
        do {
            config = try AppConfig(infoDictionary: bundle.infoDictionary ?? [:])
        } catch {
            fatalError("Invalid app configuration: \(error)")
        }
        // Launch arguments for screenshots and UI tests (non-prod only):
        //   -sampleData            skip Welcome and show the fixed sample lists
        //   -openList <listId>     also open that sample list's detail screen
        if config.environment != .prod, arguments.contains("-sampleData") {
            return sampleContainer(config: config, forcedScreen: .lists,
                                   initialPath: LaunchRoute.initialPath(arguments: arguments))
        }
        // Firebase only in Staging/Prod with all four settings present; Dev never touches it (TEL-01).
        // Configured before the database opens, so Crashlytics sees a failure there.
        let telemetry = TelemetryVendors.make(
            settings: FirebaseSettings.resolve(infoDictionary: bundle.infoDictionary ?? [:], environment: config.environment))
        let database: AppDatabase
        do {
            database = try AppDatabase.onDisk()
        } catch {
            fatalError("Could not open the local database: \(error)")
        }
        let container = AppContainer(config: config, database: database, telemetry: telemetry)
        container.start()
        return container
    }

    static var preview: AppContainer {
        sampleContainer(config: .preview, forcedScreen: .welcome)
    }

    /// A signed-out guest on an in-memory database seeded with the sample lists. Never started:
    /// a guest has nothing to push, and screenshots must not reach the network.
    private static func sampleContainer(config: AppConfig, forcedScreen: StartScreen,
                                        initialPath: [ShoppingListSummary] = []) -> AppContainer {
        let database: AppDatabase
        do {
            database = try AppDatabase.inMemory()
            try SampleListSeeder.seed(database)
            try SampleListSeeder.seedPurchases(database)
        } catch {
            fatalError("Could not seed the sample database: \(error)")
        }
        let authState = AuthStateManager(tokenStore: InMemoryTokenStore())
        authState.initialize()
        let gotThisPrefs = UserDefaultsGotThisPrefs(defaults: UserDefaults(suiteName: "got_this_sample") ?? .standard)
        gotThisPrefs.killed = false
        gotThisPrefs.holdoutOn = false
        return AppContainer(config: config, authState: authState, database: database,
                            forcedScreen: forcedScreen, initialPath: initialPath, gotThisPrefs: gotThisPrefs)
    }
}

extension AppConfig {
    /// The local database has no `feature_flags` table: production's was made by hand.
    fileprivate var featureFlags: any FeatureFlagSource {
        environment == .dev
            ? FixedFeatureFlags(flags: ["got_this": true])
            : SupabaseFeatureFlags(supabaseURL: supabaseURL, anonKey: supabaseAnonKey)
    }

    static let preview = AppConfig(
        environment: .dev,
        supabaseURL: URL(string: "http://127.0.0.1:54321")!,
        supabaseAnonKey: "",
        apiBaseURL: URL(string: "http://127.0.0.1:8080/")!
    )
}

/// A `ListJoining` that finds the real joiner on the main actor at join time, so the container
/// can hand the lists a joiner without building the sync stack up front.
private struct DeferredListJoiner: ListJoining {
    let resolve: @MainActor @Sendable () -> (any ListJoining)?

    func join(code: String) async throws -> Result<String, AppError> {
        guard let joiner = await resolve() else { return .failure(.unknown()) }
        return try await joiner.join(code: code)
    }
}

/// The list detail screen's view models: its items, its share-live flow, and what Got This adds.
struct ListDetailModels {
    let items: ListDetailViewModel
    let shareLive: ShareLiveViewModel
    let gotThis: GotThisViewModel
}

/// A `ListSharing` that finds the share repository on the main actor when a share starts, so
/// opening a list builds no Supabase client.
private struct DeferredListSharer: ListSharing {
    let resolve: @MainActor @Sendable () -> any ListSharing

    func share(listId: String) async throws -> Result<String, AppError> {
        try await resolve().share(listId: listId)
    }
}

/// Lets the container's init hand out a closure that reaches the container once it exists,
/// without keeping it alive.
@MainActor
private final class WeakContainerRef {
    weak var container: AppContainer?
}

/// Parses launch-argument routes. Pure, so it is unit tested.
enum LaunchRoute {
    static func initialPath(arguments: [String], lists: [ShoppingListSummary] = ShoppingListSummary.samples) -> [ShoppingListSummary] {
        guard let flag = arguments.firstIndex(of: "-openList"), arguments.indices.contains(flag + 1) else { return [] }
        let id = arguments[flag + 1]
        return lists.first { $0.id == id }.map { [$0] } ?? []
    }
}
