import Foundation
import Testing
@testable import alPoolCore

// swift-testing, not XCTest: this Mac has only the command-line tools, which
// ship Testing.framework but not XCTest.
struct ComebackOutlookTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)
    private func later(hours: Double) -> Date { now.addingTimeInterval(hours * 3_600) }

    // GLM-sized account: ~300M per 5-hour block, ~1.45B per week.
    private func glm(session: Double?, week: Double?, sessionResetIn: Double = 2, weekResetIn: Double = 144) -> UsageWindows {
        UsageWindows(sessionUsage: session, sessionReset: later(hours: sessionResetIn),
                     weeklyUsage: week, weeklyReset: later(hours: weekResetIn),
                     blockTokens: 300, weekTokens: 1_450)
    }

    @Test func weeklyMaxedComesBackWithTheWholeWeek() throws {
        let outlook = try #require(glm(session: 0, week: 1.0, weekResetIn: 30).comebackOutlook())
        #expect(outlook.state == .fullWeek)
        #expect(outlook.returnsAt == later(hours: 30))
        #expect(outlook.usableTokens == 1_450)
        #expect(outlook.emptyUntil == nil)
    }

    @Test func bothMaxedReturnsWhenTheLaterLimitResets() throws {
        let outlook = try #require(glm(session: 1.0, week: 1.0, sessionResetIn: 40, weekResetIn: 30).comebackOutlook())
        #expect(outlook.returnsAt == later(hours: 40))
        #expect(outlook.state == .fullWeek)
    }

    /// The owner's case: 5-hour limit hit with 80% of the week already used.
    @Test func fiveHourResetAtEightyPercentWeekIsALastBlock() throws {
        let outlook = try #require(glm(session: 1.0, week: 0.80).comebackOutlook())
        #expect(outlook.state == .lastBlock)
        #expect(outlook.returnsAt == later(hours: 2))
        // 20% of 1.45B = 290M, less than one 300M block: the week is the limit.
        #expect(abs(try #require(outlook.usableTokens) - 290) < 0.001)
        #expect(outlook.emptyUntil == later(hours: 144))
    }

    @Test func fiveHourResetWithRoomForAboutTwoBlocksIsPartial() throws {
        let outlook = try #require(glm(session: 1.0, week: 0.60).comebackOutlook())
        #expect(outlook.state == .partial)
        #expect(outlook.usableTokens == 300)
        #expect(outlook.emptyUntil == later(hours: 144))
    }

    @Test func fiveHourResetEarlyInTheWeekHasPlentyLeft() throws {
        let outlook = try #require(glm(session: 1.0, week: 0.20).comebackOutlook())
        #expect(outlook.state == .plentyLeft)
        #expect(outlook.usableTokens == 300)
        #expect(outlook.emptyUntil == nil)
    }

    @Test func blockThresholdsAreInclusive() throws {
        func state(_ used: Double) throws -> ComebackState {
            let windows = UsageWindows(sessionUsage: 1.0, sessionReset: later(hours: 1), weeklyUsage: used,
                                       weeklyReset: later(hours: 100), blockTokens: 100, weekTokens: 1_200)
            return try #require(windows.comebackOutlook()).state
        }
        #expect(try state(0.75) == .plentyLeft)   // exactly 3 blocks left
        #expect(try state(0.76) == .partial)
        #expect(try state(0.875) == .partial)     // exactly 1.5 blocks left
        #expect(try state(0.88) == .lastBlock)
    }

    @Test func withoutABlockSizeFallsBackToTheCardColours() throws {
        func state(_ used: Double) throws -> ComebackState {
            let windows = UsageWindows(sessionUsage: 1.0, sessionReset: later(hours: 1), weeklyUsage: used,
                                       weeklyReset: later(hours: 100), weekTokens: 2_000)
            return try #require(windows.comebackOutlook()).state
        }
        #expect(try state(0.85) == .lastBlock)
        #expect(try state(0.84) == .partial)
        #expect(try state(0.60) == .partial)
        #expect(try state(0.59) == .plentyLeft)
    }

    @Test func weekResettingBeforeTheBlockMeansAFreshWeek() throws {
        let outlook = try #require(glm(session: 1.0, week: 0.95, sessionResetIn: 4, weekResetIn: 3).comebackOutlook())
        #expect(outlook.state == .fullWeek)
        #expect(outlook.returnsAt == later(hours: 4))
        #expect(outlook.usableTokens == 1_450)
    }

    @Test func noWeeklyLimitGetsAFullBlockEveryTime() throws {
        let windows = UsageWindows(sessionUsage: 1.0, sessionReset: later(hours: 3), noWeeklyLimit: true, blockTokens: 650)
        let outlook = try #require(windows.comebackOutlook())
        #expect(outlook.state == .plentyLeft)
        #expect(outlook.noWeeklyLimit)
        #expect(outlook.usableTokens == 650)
    }

    @Test func missingWeeklyReadingIsNotGuessed() throws {
        let windows = UsageWindows(sessionUsage: 1.0, sessionReset: later(hours: 3), blockTokens: 300, weekTokens: 1_450)
        #expect(try #require(windows.comebackOutlook()).state == .weekUnknown)
    }

    @Test func unknownWeeklyResetMeansUnknownReturn() throws {
        let windows = UsageWindows(sessionUsage: 0, weeklyUsage: 1.0, weekTokens: 1_450)
        #expect(try #require(windows.comebackOutlook()).returnsAt == nil)
    }

    @Test func accountThatIsNotMaxedHasNoComeback() {
        #expect(glm(session: 0.5, week: 0.5).comebackOutlook() == nil)
    }

    @Test func runningLowFlagsOnlyLiveAccountsNearlyOutForTheWeek() {
        #expect(glm(session: 0.03, week: 0.97).isRunningLow)
        #expect(glm(session: 0.01, week: 0.84).isRunningLow)   // 16% of 1.45B ≈ 0.8 blocks
        #expect(!glm(session: 0.01, week: 0.50).isRunningLow)
        #expect(!glm(session: 1.0, week: 0.97).isRunningLow)   // maxed: listed as a comeback instead
        #expect(!UsageWindows(sessionUsage: 0.4, noWeeklyLimit: true, blockTokens: 650).isRunningLow)
        #expect(!UsageWindows(sessionUsage: 0.4, weeklyUsage: nil, blockTokens: 300).isRunningLow)
    }

    @Test func summaryBucketsUsableTokensByReturnTime() throws {
        let outlooks = [
            glm(session: 0, week: 1.0, weekResetIn: -1),   // overdue: counts as now
            glm(session: 0, week: 1.0, weekResetIn: 6),    // boundary: inside 6 hours
            glm(session: 1.0, week: 0.80, sessionResetIn: 10),
            glm(session: 0, week: 1.0, weekResetIn: 30),
            UsageWindows(sessionUsage: 0, weeklyUsage: 1.0, weekTokens: 1_450),  // unknown reset
            UsageWindows(sessionUsage: 0, weeklyUsage: 1.0, weeklyReset: later(hours: 2)),  // size not measured
        ].compactMap { $0.comebackOutlook() }

        let summary = ComebackSummary(outlooks, now: now)

        #expect(summary.within6h.count == 3)
        #expect(abs(summary.within6h.tokens - 2_900) < 0.001)
        #expect(summary.within6h.unmeasured == 1)
        #expect(summary.within24h.count == 4)
        #expect(abs(summary.within24h.tokens - 3_190) < 0.001)
        #expect(summary.later.count == 1)
        #expect(abs(summary.later.tokens - 1_450) < 0.001)
        #expect(summary.unknownReturn == 1)
    }

    @Test func accountStatusFeedsSizesAndResetTimes() throws {
        let data = Data(#"{"name":"glm","type":"provider","provider":"zai","enabled":true,"capacity":{"session":{"current":null,"latest":null,"average":300,"samples":3,"usage":null,"source":"cycles","lowerBound":false,"fresh":null,"derived":false},"weekly":{"current":1450,"latest":null,"average":1400,"samples":2,"usage":null,"source":"live","lowerBound":false,"fresh":true,"derived":false}},"runtime":true,"status":"active","refreshDead":false,"inFlight":0,"completedRequests":0,"failedRequests":0,"lastStatus":null,"lastResponseMs":null,"lastError":null,"cooldownUntil":null,"quota":{"unified5h":null,"unified5hReset":null,"unified7d":null,"unified7dReset":null,"providerSes":1.0,"providerSesReset":2000007200000,"providerWk":0.8,"providerWkReset":2000518400000,"weeklyAbsent":false},"weekly":{"state":"normal","rawState":"normal","effectiveUsage":null,"paceState":"normal"},"usage":{"totalInputTokens":0,"totalOutputTokens":0,"totalRequests":0},"rateLimitedUntil":null}"#.utf8)
        let account = try JSONDecoder().decode(AccountStatus.self, from: data)
        let windows = account.usageWindows

        #expect(windows.blockTokens == 300)        // falls back to the measured average
        #expect(windows.weekTokens == 1_450)       // prefers the live estimate
        #expect(windows.sessionReset == later(hours: 2))
        #expect(windows.weeklyReset == later(hours: 144))
        #expect(try #require(windows.comebackOutlook()).state == .lastBlock)
    }
}
