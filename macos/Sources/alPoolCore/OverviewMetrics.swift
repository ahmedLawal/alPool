import Foundation

/// Whether an enabled account can take traffic right now. Mirrors the router's hard
/// stops the app can see (`_unavailableCause` in src/account-manager.js): a login that
/// needs renewing, a maxed limit, a rate limit or cooldown still running, an error
/// state. Busy or paced accounts still count as active: they take traffic, just less.
public enum AccountAvailability: String, Equatable, Sendable {
    case active
    case needsLogin
    case maxed
    case coolingDown
    case error
}

public struct AccountLiveState: Equatable, Sendable {
    public var refreshDead: Bool
    public var status: String
    public var rateLimitedUntil: Date?
    public var cooldownUntil: Date?
    /// Your requests holding this account now (the card's Serving badge).
    public var inFlight: Int
    public var windows: UsageWindows

    public init(
        refreshDead: Bool = false,
        status: String = "active",
        rateLimitedUntil: Date? = nil,
        cooldownUntil: Date? = nil,
        inFlight: Int = 0,
        windows: UsageWindows = UsageWindows()
    ) {
        self.refreshDead = refreshDead
        self.status = status
        self.rateLimitedUntil = rateLimitedUntil
        self.cooldownUntil = cooldownUntil
        self.inFlight = inFlight
        self.windows = windows
    }

    public func availability(at now: Date) -> AccountAvailability {
        if refreshDead { return .needsLogin }
        if windows.isMaxed { return .maxed }
        // The router's own test: a throttled status only blocks until its end time.
        if status == "throttled", let until = rateLimitedUntil, until > now { return .coolingDown }
        if let until = cooldownUntil, until > now { return .coolingDown }
        if status == "error" { return .error }
        return .active
    }
}

/// The Overview's account cards: how many accounts can take traffic, why the rest
/// can't, and how much the active ones have left this week.
public struct AccountsOverview: Equatable, Sendable {
    public private(set) var total = 0
    public private(set) var active = 0
    public private(set) var maxed = 0
    public private(set) var coolingDown = 0
    public private(set) var needsLogin = 0
    public private(set) var errored = 0
    /// Active accounts with about one 5-hour block or less left before their weekly reset.
    public private(set) var runningLow = 0
    public private(set) var weekLeft = WeekLeftTally()

    public init(_ accounts: [AccountLiveState], now: Date) {
        for account in accounts {
            total += 1
            switch account.availability(at: now) {
            case .needsLogin: needsLogin += 1
            case .maxed: maxed += 1
            case .coolingDown: coolingDown += 1
            case .error: errored += 1
            case .active:
                active += 1
                if account.windows.isRunningLow { runningLow += 1 }
                weekLeft.add(account.windows)
            }
        }
    }
}

/// Tokens left this week across some accounts. Sizes are the pool's own capacity
/// estimates, so the total is approximate.
public struct WeekLeftTally: Equatable, Sendable {
    public private(set) var tokens = 0.0
    public private(set) var measured = 0
    /// Week size or usage not known yet: not added to `tokens`.
    public private(set) var unmeasured = 0
    /// No weekly limit, so nothing to count down: not added to `tokens`.
    public private(set) var noWeeklyLimit = 0

    mutating func add(_ windows: UsageWindows) {
        if windows.noWeeklyLimit { noWeeklyLimit += 1; return }
        guard let used = windows.weeklyUsage, let week = windows.weekTokens else { unmeasured += 1; return }
        tokens += week * min(1, max(0, 1 - used))
        measured += 1
    }
}

/// Requests being served right now: yours (live) and the whole team's.
public struct InFlightCount: Equatable, Sendable {
    public let yours: Int
    /// Nil when no linked pool reports its load.
    public let team: Int?

    /// - Parameters:
    ///   - yours: your requests holding an account, summed over every row.
    ///   - poolInFlight: each reachable linked pool's per-account in-flight from its last
    ///     poll; it already includes your requests on those accounts. Nil without one.
    ///   - localInFlight: your requests on accounts that run on this Mac, which no pool sees.
    public init(yours: Int, poolInFlight: [Int]?, localInFlight: Int) {
        self.yours = yours
        guard let poolInFlight else { team = nil; return }
        // The pool figure is seconds old; never show the team below your own live count.
        team = max(yours, poolInFlight.reduce(0, +) + localInFlight)
    }
}

/// Where one person ranks on tokens per request in a window, lowest first.
public struct EfficiencyRank: Equatable, Sendable {
    public let rank: Int
    public let outOf: Int
    public let tokensPerRequest: Double

    /// Ranks only people with requests in the window; ties share a rank.
    /// Nil when `name` has no requests in it.
    public init?(name: String, counts: [String: PersonCount]) {
        let rates = counts.compactMapValues { count -> Double? in
            count.req > 0 ? Double(count.tok) / Double(count.req) : nil
        }
        guard let mine = rates[name] else { return nil }
        rank = 1 + rates.values.filter { $0 < mine }.count
        outOf = rates.count
        tokensPerRequest = mine
    }
}

public enum CallerIdentity {
    /// The one person name that is plainly this Mac's user: the account's short name or
    /// the first word of its full name, ignoring case. Nil when none or several match,
    /// so the app asks rather than guesses.
    public static func match(_ names: [String], userName: String, fullName: String) -> String? {
        let firstName = fullName.split(separator: " ").first.map(String.init) ?? ""
        let candidates = Set([userName, firstName].map { $0.lowercased() }.filter { !$0.isEmpty })
        let matches = names.filter { candidates.contains($0.lowercased()) }
        return matches.count == 1 ? matches[0] : nil
    }
}

/// Cache hit rates of your own traffic in one window, read the way the TUI's Cache line reads them.
public struct CacheOverview: Equatable, Sendable {
    public let claudeHit: Double?
    public let glmHit: Double?
    /// Share of Claude cost spent writing the cache: the TUI never shows the hit rate without it.
    public let claudeWriteShare: Double?
    /// Both providers saw too few requests to read anything into.
    public let littleTraffic: Bool

    public init(_ window: EfficiencyWindow?) {
        claudeHit = window?.claude?.hit
        glmHit = window?.glm?.hit
        claudeWriteShare = window?.claude?.writeShare
        func quiet(_ provider: ProviderEfficiency?) -> Bool {
            provider?.hit == nil || provider?.lowVolume == true
        }
        littleTraffic = quiet(window?.claude) && quiet(window?.glm)
    }
}

public extension AccountStatus {
    var liveState: AccountLiveState {
        AccountLiveState(
            refreshDead: refreshDead,
            status: status,
            rateLimitedUntil: rateLimitedUntil.flatMap { ActivityTimeFormatter.parse($0) },
            cooldownUntil: cooldownUntil.flatMap { ActivityTimeFormatter.parse($0) },
            inFlight: inFlight,
            windows: usageWindows
        )
    }
}

public extension ControlSnapshot {
    /// Finished local message requests (including errors), averaged over the full 15 minutes.
    var requestsPerMinute15m: Double? {
        guard let total = clientOutcomes?.last15m?.total, total >= 0 else { return nil }
        return Double(total) / 15
    }

    /// Enabled accounts this pool routes: the set the Overview lists.
    var routedAccounts: [AccountStatus] {
        accounts.filter { $0.enabled && $0.poolBenchedBy == nil }
    }

    func accountsOverview(now: Date) -> AccountsOverview {
        AccountsOverview(routedAccounts.map(\.liveState), now: now)
    }

    var inFlightCount: InFlightCount {
        let reachable = (pools ?? []).filter(\.ok).compactMap(\.accounts)
        return InFlightCount(
            yours: accounts.reduce(0) { $0 + $1.inFlight },
            poolInFlight: reachable.isEmpty ? nil : reachable.flatMap { $0.compactMap(\.inFlight) },
            localInFlight: accounts.filter { $0.remote != true }.reduce(0) { $0 + $1.inFlight }
        )
    }

    /// People's usage from the first linked pool that reports any, else this pool's own.
    var peopleWindows: [String: PersonWindows] {
        for pool in pools ?? [] {
            if let windows = pool.callerWindows, !windows.isEmpty { return windows }
        }
        return callerWindows ?? [:]
    }
}
