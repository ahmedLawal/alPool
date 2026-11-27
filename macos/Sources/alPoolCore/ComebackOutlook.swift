import Foundation

/// How much an account really brings back when a limit resets. A 5-hour reset on
/// an account that has nearly spent its week is a short visit, not a return.
public enum ComebackState: String, Equatable, Sendable {
    /// Its weekly limit resets, so it comes back with everything.
    case fullWeek
    /// Only the 5-hour limit resets and the week still has 3+ blocks left
    /// (or the account has no weekly limit).
    case plentyLeft
    /// Only the 5-hour limit resets and the week has 1½–3 blocks left.
    case partial
    /// Only the 5-hour limit resets and the week has about one block or less left:
    /// it will likely be used up on this visit, then stay out until the weekly reset.
    case lastBlock
    /// Only the 5-hour limit resets and there is no weekly reading to judge it by.
    case weekUnknown
}

public enum ComebackRules {
    public static let maxedAt = 0.999
    public static let plentyBlocks = 3.0
    public static let partialBlocks = 1.5
    /// Fallback when no 5-hour block size is measured: the account cards' colours.
    public static let lastBlockWeekUsed = 0.85
    public static let partialWeekUsed = 0.60
}

/// One account's limits and sizes. Sizes are the pool's own capacity estimates,
/// so every token figure derived from them is approximate.
public struct UsageWindows: Equatable, Sendable {
    public var sessionUsage: Double?
    public var sessionReset: Date?
    public var weeklyUsage: Double?
    public var weeklyReset: Date?
    public var noWeeklyLimit: Bool
    /// Tokens in one full 5-hour block.
    public var blockTokens: Double?
    /// Tokens in one full week.
    public var weekTokens: Double?

    public init(
        sessionUsage: Double? = nil,
        sessionReset: Date? = nil,
        weeklyUsage: Double? = nil,
        weeklyReset: Date? = nil,
        noWeeklyLimit: Bool = false,
        blockTokens: Double? = nil,
        weekTokens: Double? = nil
    ) {
        self.sessionUsage = sessionUsage
        self.sessionReset = sessionReset
        self.weeklyUsage = weeklyUsage
        self.weeklyReset = weeklyReset
        self.noWeeklyLimit = noWeeklyLimit
        self.blockTokens = blockTokens
        self.weekTokens = weekTokens
    }

    var sessionMaxed: Bool { (sessionUsage ?? 0) >= ComebackRules.maxedAt }
    var weekMaxed: Bool { (weeklyUsage ?? 0) >= ComebackRules.maxedAt }
    public var isMaxed: Bool { sessionMaxed || weekMaxed }

    /// What is left of the week right now, judged in 5-hour blocks when both
    /// sizes are measured, else by the share of the week used.
    public func weekStanding() -> WeekStanding {
        guard let used = weeklyUsage else {
            return WeekStanding(state: .weekUnknown, weekLeft: nil, tokensLeft: nil, blocksLeft: nil)
        }
        let left = min(1, max(0, 1 - used))
        let tokensLeft = weekTokens.map { $0 * left }
        if let block = blockTokens, block > 0, let tokensLeft {
            let blocks = tokensLeft / block
            let state: ComebackState = blocks >= ComebackRules.plentyBlocks ? .plentyLeft
                : blocks >= ComebackRules.partialBlocks ? .partial
                : .lastBlock
            return WeekStanding(state: state, weekLeft: left, tokensLeft: tokensLeft, blocksLeft: blocks)
        }
        let state: ComebackState = used >= ComebackRules.lastBlockWeekUsed ? .lastBlock
            : used >= ComebackRules.partialWeekUsed ? .partial
            : .plentyLeft
        return WeekStanding(state: state, weekLeft: left, tokensLeft: tokensLeft, blocksLeft: nil)
    }

    /// Nil for an account that is not maxed out.
    public func comebackOutlook() -> ComebackOutlook? {
        guard isMaxed else { return nil }
        if weekMaxed {
            // Back once every maxed limit has reset; the weekly reset brings the whole week.
            let returnsAt = weeklyReset.map { week in
                sessionMaxed ? max(week, sessionReset ?? week) : week
            }
            return ComebackOutlook(returnsAt: returnsAt, state: .fullWeek, usableTokens: weekTokens,
                                   weekLeft: 1, blocksLeft: nil, emptyUntil: nil, noWeeklyLimit: false)
        }
        if noWeeklyLimit {
            return ComebackOutlook(returnsAt: sessionReset, state: .plentyLeft, usableTokens: blockTokens,
                                   weekLeft: nil, blocksLeft: nil, emptyUntil: nil, noWeeklyLimit: true)
        }
        if let week = weeklyReset, let block = sessionReset, week <= block {
            // The week resets before the block does, so it returns to a fresh week.
            return ComebackOutlook(returnsAt: block, state: .fullWeek, usableTokens: weekTokens,
                                   weekLeft: 1, blocksLeft: nil, emptyUntil: nil, noWeeklyLimit: false)
        }
        // A maxed block can't be used, so the week's reading holds until it returns.
        let standing = weekStanding()
        let usable = [blockTokens, standing.tokensLeft].compactMap { $0 }.min()
        let shortWeek = standing.state == .partial || standing.state == .lastBlock
        return ComebackOutlook(returnsAt: sessionReset, state: standing.state, usableTokens: usable,
                               weekLeft: standing.weekLeft, blocksLeft: standing.blocksLeft,
                               emptyUntil: shortWeek ? weeklyReset : nil, noWeeklyLimit: false)
    }

    /// Usable now, but about one block or less left before the weekly reset.
    public var isRunningLow: Bool {
        !isMaxed && !noWeeklyLimit && weekStanding().state == .lastBlock
    }
}

public struct WeekStanding: Equatable, Sendable {
    public let state: ComebackState
    /// Share of the week still unused.
    public let weekLeft: Double?
    public let tokensLeft: Double?
    public let blocksLeft: Double?
}

public struct ComebackOutlook: Equatable, Sendable {
    /// Nil when the reset time isn't known.
    public let returnsAt: Date?
    public let state: ComebackState
    /// What you can actually use on return: a whole week after a weekly reset,
    /// otherwise the smaller of one 5-hour block and what is left of the week.
    public let usableTokens: Double?
    public let weekLeft: Double?
    public let blocksLeft: Double?
    /// The weekly reset, for returns that will run short before it.
    public let emptyUntil: Date?
    public let noWeeklyLimit: Bool
}

/// The bank: how many accounts come back and how much usable capacity they bring.
public struct ComebackSummary: Equatable, Sendable {
    public struct Bucket: Equatable, Sendable {
        public var count = 0
        public var tokens = 0.0
        /// Accounts counted without a token figure (size not measured yet).
        public var unmeasured = 0

        mutating func add(_ outlook: ComebackOutlook) {
            count += 1
            if let tokens = outlook.usableTokens { self.tokens += tokens } else { unmeasured += 1 }
        }
    }

    /// Back within 6 hours (overdue returns included).
    public var within6h = Bucket()
    /// Back within 24 hours, the first bucket included.
    public var within24h = Bucket()
    /// Back after 24 hours.
    public var later = Bucket()
    public var unknownReturn = 0

    public init(_ outlooks: [ComebackOutlook], now: Date) {
        for outlook in outlooks {
            guard let returnsAt = outlook.returnsAt else { unknownReturn += 1; continue }
            let wait = returnsAt.timeIntervalSince(now)
            if wait <= 6 * 3_600 { within6h.add(outlook) }
            if wait <= 24 * 3_600 { within24h.add(outlook) } else { later.add(outlook) }
        }
    }
}

public extension AccountStatus {
    var usageWindows: UsageWindows {
        UsageWindows(
            sessionUsage: quota?.sessionUsage,
            sessionReset: quota?.sessionReset.map { Date(timeIntervalSince1970: $0 / 1_000) },
            weeklyUsage: quota?.weeklyUsage,
            weeklyReset: quota?.weeklyReset.map { Date(timeIntervalSince1970: $0 / 1_000) },
            noWeeklyLimit: quota?.weeklyAbsent == true,
            blockTokens: capacity?.session?.current ?? capacity?.session?.average,
            weekTokens: capacity?.weekly?.current ?? capacity?.weekly?.average
        )
    }
}
