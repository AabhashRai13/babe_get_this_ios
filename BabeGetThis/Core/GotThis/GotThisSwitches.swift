import Observation

/// Decides whether hints and suggestions may show: the server's kill switch, the holdout group and
/// the person's own switches. Observable, so a screen follows a switch that changes while it is open.
@MainActor
@Observable
final class GotThisSwitches {
    private static let featureFlag = "got_this"
    private static let holdoutFlag = "got_this_holdout"

    private let prefs: any GotThisPrefs
    private let flags: any FeatureFlagSource
    private var flagsLoaded = false
    private var killed: Bool { didSet { prefs.killed = killed } }
    private var holdoutOn: Bool { didSet { prefs.holdoutOn = holdoutOn } }

    var hintsEnabled: Bool { didSet { prefs.hintsEnabled = hintsEnabled } }
    var runningLowEnabled: Bool {
        didSet {
            prefs.runningLowEnabled = runningLowEnabled
            onRunningLowChanged()
        }
    }
    /// The planned notification has to follow the switch.
    @ObservationIgnored var onRunningLowChanged: () -> Void = {}

    init(prefs: any GotThisPrefs, flags: any FeatureFlagSource) {
        self.prefs = prefs
        self.flags = flags
        killed = prefs.killed
        holdoutOn = prefs.holdoutOn
        hintsEnabled = prefs.hintsEnabled
        runningLowEnabled = prefs.runningLowEnabled
    }

    /// Fetches the flags until that has worked once since launch; a failure keeps what was known.
    /// Returns whether the feature has just come on.
    func loadFlagsIfNeeded() async -> Bool {
        guard !flagsLoaded, let found = try? await flags.fetch() else { return false }
        flagsLoaded = true
        let wasKilled = killed
        killed = found[Self.featureFlag] != true
        holdoutOn = found[Self.holdoutFlag] == true
        return wasKilled && !killed
    }

    /// A tenth of people see nothing while the holdout runs, to compare against.
    func isHoldout(_ accountId: String?) -> Bool {
        let number = accountId.map(GotThisIds.holdoutNumber) ?? prefs.guestHoldoutNumber
        return holdoutOn && number < GotThisRules.holdoutPercent
    }

    func showsHints(for accountId: String?) -> Bool { hintsAreOn && !isHoldout(accountId) }
    func showsRunningLow(for accountId: String?) -> Bool { runningLowIsOn && !isHoldout(accountId) }

    /// On for people in the holdout too: what they would have seen is measured.
    var hintsAreOn: Bool { !killed && hintsEnabled }
    var runningLowIsOn: Bool { !killed && runningLowEnabled }
}
