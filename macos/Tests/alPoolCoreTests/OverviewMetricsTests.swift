import Foundation
import Testing
@testable import alPoolCore

// swift-testing, not XCTest: this Mac has only the command-line tools.
struct OverviewMetricsTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)   // 2033-05-18T03:33:20Z
    private let future = "2033-05-18T05:00:00.000Z"
    private let past = "2033-05-18T01:00:00.000Z"
    private func later(hours: Double) -> Date { now.addingTimeInterval(hours * 3_600) }

    private func windows(session: Double?, week: Double?) -> UsageWindows {
        UsageWindows(sessionUsage: session, sessionReset: later(hours: 2), weeklyUsage: week,
                     weeklyReset: later(hours: 144), blockTokens: 300, weekTokens: 1_450)
    }

    // MARK: availability

    @Test func needsLoginOutranksEverythingElse() {
        let state = AccountLiveState(refreshDead: true, status: "throttled", rateLimitedUntil: later(hours: 1),
                                     windows: windows(session: 0, week: 1.0))
        #expect(state.availability(at: now) == .needsLogin)
    }

    @Test func maxedOutranksARateLimit() {
        let state = AccountLiveState(status: "throttled", rateLimitedUntil: later(hours: 1),
                                     windows: windows(session: 0, week: 1.0))
        #expect(state.availability(at: now) == .maxed)
    }

    @Test func rateLimitBlocksOnlyUntilItsEndTime() {
        let running = AccountLiveState(status: "throttled", rateLimitedUntil: later(hours: 1), windows: windows(session: 0.2, week: 0.2))
        let ended = AccountLiveState(status: "throttled", rateLimitedUntil: later(hours: -1), windows: windows(session: 0.2, week: 0.2))
        let noEndTime = AccountLiveState(status: "throttled", windows: windows(session: 0.2, week: 0.2))
        #expect(running.availability(at: now) == .coolingDown)
        #expect(ended.availability(at: now) == .active)
        #expect(noEndTime.availability(at: now) == .active)   // the router's own test needs an end time
    }

    @Test func cooldownAndErrorBlock() {
        let cooling = AccountLiveState(cooldownUntil: later(hours: 0.5), windows: windows(session: 0.1, week: 0.1))
        let errored = AccountLiveState(status: "error", windows: windows(session: 0.1, week: 0.1))
        #expect(cooling.availability(at: now) == .coolingDown)
        #expect(errored.availability(at: now) == .error)
    }

    @Test func unknownQuotaStillCountsAsActive() {
        // Matches "Hide maxed": only a reading that reached the limit hides an account.
        #expect(AccountLiveState(windows: UsageWindows()).availability(at: now) == .active)
    }

    // MARK: accounts overview

    @Test func overviewCountsEachAccountOnceAndTalliesTheWeekLeft() {
        let accounts = [
            AccountLiveState(inFlight: 2, windows: windows(session: 0.04, week: 0.55)),              // active
            AccountLiveState(status: "throttled", rateLimitedUntil: later(hours: 9),
                             windows: windows(session: 0, week: 1.0)),                               // maxed
            AccountLiveState(status: "throttled", rateLimitedUntil: later(hours: 1),
                             windows: windows(session: 0.3, week: 0.2)),                             // cooling down
            AccountLiveState(refreshDead: true, windows: windows(session: 0.1, week: 0.1)),         // needs login
            AccountLiveState(inFlight: 1, windows: windows(session: 0.2, week: 0.97)),              // active, running low
            AccountLiveState(windows: UsageWindows(sessionUsage: 0.4, noWeeklyLimit: true, blockTokens: 650)),  // active, no weekly limit
            AccountLiveState(windows: UsageWindows(sessionUsage: 0.1, weeklyUsage: 0.3)),           // active, size unknown
        ]

        let overview = AccountsOverview(accounts, now: now)

        #expect(overview.total == 7)
        #expect(overview.active == 4)
        #expect(overview.maxed == 1)
        #expect(overview.coolingDown == 1)
        #expect(overview.needsLogin == 1)
        #expect(overview.errored == 0)
        #expect(overview.runningLow == 1)
        // 1,450 × 45% + 1,450 × 3%
        #expect(abs(overview.weekLeft.tokens - 696) < 0.001)
        #expect(overview.weekLeft.measured == 2)
        #expect(overview.weekLeft.noWeeklyLimit == 1)
        #expect(overview.weekLeft.unmeasured == 1)
    }

    // MARK: in flight

    @Test func teamInFlightAddsThePoolAndLocalAccounts() {
        let count = InFlightCount(yours: 3, poolInFlight: [5, 3, 0], localInFlight: 1)
        #expect(count.yours == 3)
        #expect(count.team == 9)
    }

    @Test func teamInFlightNeverReadsBelowYourOwn() {
        #expect(InFlightCount(yours: 6, poolInFlight: [2], localInFlight: 0).team == 6)
    }

    @Test func teamInFlightIsUnknownWithoutALinkedPool() {
        #expect(InFlightCount(yours: 2, poolInFlight: nil, localInFlight: 2).team == nil)
    }

    // MARK: efficiency rank

    /// The team pool's 24-hour figures on 2026-11-26.
    private let day: [String: PersonCount] = [
        "ahmed": PersonCount(req: 22_065, tok: 4_206_729_960),
        "andrey": PersonCount(req: 6_072, tok: 680_721_082),
        "max": PersonCount(req: 56_627, tok: 12_172_383_358),
    ]

    @Test func ranksByTokensPerRequestLowestFirst() throws {
        let rank = try #require(EfficiencyRank(name: "ahmed", counts: day))
        #expect(rank.rank == 2)
        #expect(rank.outOf == 3)
        #expect(abs(rank.tokensPerRequest - 190_651.6) < 1)
        #expect(EfficiencyRank(name: "andrey", counts: day)?.rank == 1)
        #expect(EfficiencyRank(name: "max", counts: day)?.rank == 3)
    }

    @Test func tiesShareARankAndIdlePeopleAreLeftOut() throws {
        let counts: [String: PersonCount] = [
            "a": PersonCount(req: 10, tok: 1_000),
            "b": PersonCount(req: 20, tok: 2_000),
            "c": PersonCount(req: 10, tok: 500),
            "idle": PersonCount(req: 0, tok: 0),
        ]
        #expect(EfficiencyRank(name: "a", counts: counts)?.rank == 2)
        #expect(EfficiencyRank(name: "b", counts: counts)?.rank == 2)
        #expect(EfficiencyRank(name: "c", counts: counts)?.rank == 1)
        #expect(EfficiencyRank(name: "a", counts: counts)?.outOf == 3)
        #expect(EfficiencyRank(name: "idle", counts: counts) == nil)
        #expect(EfficiencyRank(name: "nobody", counts: counts) == nil)
    }

    // MARK: who is "you"

    @Test func matchesTheMacUserToOnePersonName() {
        let names = ["ahmed", "andrey", "max"]
        #expect(CallerIdentity.match(names, userName: "ahmedlawal", fullName: "Ahmed Lawal") == "ahmed")
        #expect(CallerIdentity.match(["Ahmed", "max"], userName: "al", fullName: "ahmed lawal") == "Ahmed")
        #expect(CallerIdentity.match(names, userName: "max", fullName: "Max K") == "max")
    }

    @Test func asksInsteadOfGuessing() {
        #expect(CallerIdentity.match(["ahmed", "ahmedlawal"], userName: "ahmedlawal", fullName: "Ahmed Lawal") == nil)
        #expect(CallerIdentity.match(["andrey", "max"], userName: "ahmedlawal", fullName: "Ahmed Lawal") == nil)
        #expect(CallerIdentity.match([], userName: "ahmedlawal", fullName: "Ahmed Lawal") == nil)
    }

    // MARK: decoding the control JSON

    private func account(_ name: String, status: String = "active", inFlight: Int = 0, session: Double, week: Double,
                         rateLimitedUntil: String? = nil, remote: Bool = true, benchedBy: String? = nil) -> String {
        let rlu = rateLimitedUntil.map { "\"\($0)\"" } ?? "null"
        let bench = benchedBy.map { "\"\($0)\"" } ?? "null"
        return #"{"name":"\#(name)","type":"provider","provider":"zai","enabled":true,"remote":\#(remote),"poolBenchedBy":\#(bench),"capacity":{"session":{"current":null,"latest":null,"average":300,"samples":3,"usage":null,"source":"cycles","lowerBound":false,"fresh":null,"derived":false},"weekly":{"current":1450,"latest":null,"average":1400,"samples":2,"usage":null,"source":"live","lowerBound":false,"fresh":true,"derived":false}},"runtime":true,"status":"\#(status)","refreshDead":false,"inFlight":\#(inFlight),"completedRequests":0,"failedRequests":0,"lastStatus":null,"lastResponseMs":null,"lastError":null,"cooldownUntil":null,"quota":{"unified5h":null,"unified5hReset":null,"unified7d":null,"unified7dReset":null,"providerSes":\#(session),"providerSesReset":2000007200000,"providerWk":\#(week),"providerWkReset":2000518400000,"weeklyAbsent":false},"weekly":{"state":"normal","rawState":"normal","effectiveUsage":null,"paceState":"normal"},"usage":{"totalInputTokens":0,"totalOutputTokens":0,"totalRequests":0},"rateLimitedUntil":\#(rlu)}"#
    }

    private func snapshot(accounts: [String], extra: String = "") throws -> ControlSnapshot {
        let json = #"{"routing":{"mode":"automatic","preferredAccount":null,"providerMode":"balance","crossProviderFallbackPolicy":"never"},"accounts":[\#(accounts.joined(separator: ","))],"scheduler":{"mode":"adaptive-least-loaded","globalInFlight":0,"admissionPaused":false},"upstreamThrottle":{"active":false,"until":null,"reason":null,"queued":2,"oldestQueuedMs":12500},"control":{"generatedAt":"2026-11-26T08:00:00Z","backendPid":1422,"automaticUpdates":true,"capabilities":{"setRoutingMode":true,"preferAccount":true,"manageAccounts":true,"addAccounts":false,"syncAccounts":true,"manageUpdates":true,"restart":true,"stop":true}}\#(extra)}"#
        return try JSONDecoder().decode(ControlSnapshot.self, from: Data(json.utf8))
    }

    @Test func snapshotFeedsTheAccountAndInFlightCards() throws {
        let snap = try snapshot(accounts: [
            account("glm6", inFlight: 2, session: 0.04, week: 0.55),
            account("glm3", status: "throttled", session: 0, week: 1.0, rateLimitedUntil: future),
            account("glm max", status: "throttled", session: 0.3, week: 0.2, rateLimitedUntil: future),
            account("stale throttle", status: "throttled", session: 0.1, week: 0.3, rateLimitedUntil: past),
            account("local", inFlight: 1, session: 0.2, week: 0.97, remote: false),
            account("GLM AL", session: 0.1, week: 0.1, remote: false, benchedBy: "team"),
        ], extra: #","pools":[{"name":"team","ok":true,"lastError":null,"accounts":[{"name":"glm6","inFlight":5},{"name":"glm7","inFlight":3}]}]"#)

        let overview = snap.accountsOverview(now: now)
        #expect(overview.total == 5)        // the benched copy is routed by the team pool, not here
        #expect(overview.active == 3)
        #expect(overview.maxed == 1)
        #expect(overview.coolingDown == 1)
        #expect(overview.runningLow == 1)
        #expect(snap.inFlightCount == InFlightCount(yours: 3, poolInFlight: [5, 3], localInFlight: 1))
        #expect(snap.inFlightCount.team == 9)
        #expect(snap.upstreamThrottle?.oldestQueuedMs == 12_500)
    }

    @Test func anUnreachablePoolGivesNoTeamFigure() throws {
        let snap = try snapshot(accounts: [account("glm6", inFlight: 2, session: 0.1, week: 0.1)],
                                extra: #","pools":[{"name":"team","ok":false,"lastError":"timeout","accounts":[{"name":"glm6","inFlight":7}]}]"#)
        #expect(snap.inFlightCount.team == nil)
        #expect(snap.inFlightCount.yours == 2)
    }

    @Test func olderBackendsWithoutTheNewFieldsStillDecode() throws {
        let snap = try snapshot(accounts: [account("glm6", session: 0.1, week: 0.1)],
                                extra: #","pools":[{"name":"team","ok":true,"lastError":null}]"#)
        #expect(snap.efficiency == nil)
        #expect(snap.clientOutcomes == nil)
        #expect(snap.pools?.first?.accounts == nil)
        #expect(snap.inFlightCount.team == nil)
    }

    @Test func liveShapedEfficiencyAndOutcomesDecode() throws {
        // Trimmed from the live control JSON on 2026-11-26, extra fields kept.
        let extra = #","efficiency":{"last15m":{"claude":{"served":513,"in":175503,"hit":0.896,"writeShare":0.582,"lowVolume":false,"movedByCause":{"busy":1}},"glm":{"served":484,"hit":0.955,"writeShare":0,"lowVolume":false},"e2eP50":12749},"last1h":{"claude":{"served":2284,"hit":0.879,"writeShare":0.617,"lowVolume":false},"glm":{"served":2157,"hit":0.94,"writeShare":0,"lowVolume":false},"e2eP95":105515}},"clientOutcomes":{"last15m":{"total":251,"poolErrors":3,"requestErrors":0},"last1h":{"total":840,"poolErrors":20,"requestErrors":3}}"#
        let snap = try snapshot(accounts: [], extra: extra)

        let cache = CacheOverview(snap.efficiency?.last1h)
        #expect(cache.claudeHit == 0.879)
        #expect(cache.glmHit == 0.94)
        #expect(cache.claudeWriteShare == 0.617)
        #expect(!cache.littleTraffic)
        #expect(snap.clientOutcomes?.last1h?.total == 840)
        #expect(snap.clientOutcomes?.last1h?.poolErrors == 20)
        #expect(snap.clientOutcomes?.last1h?.requestErrors == 3)
    }

    @Test func aChangedInnerObjectDoesNotBreakTheSnapshot() throws {
        let extra = #","efficiency":{"last1h":{"claude":{"hit":null}}},"clientOutcomes":{"last1h":{"poolErrors":4}}"#
        let snap = try snapshot(accounts: [], extra: extra)
        #expect(snap.clientOutcomes?.last1h?.total == nil)
        #expect(snap.clientOutcomes?.last1h?.poolErrors == 4)
        let cache = CacheOverview(snap.efficiency?.last1h)
        #expect(cache.littleTraffic)
    }

    @Test func firstByteAndThroughputUseTheLocalQuarterHour() throws {
        let snap = try snapshot(accounts: [], extra: #","efficiency":{"last15m":{"e2eP50":0,"e2eP95":541500,"glm":{"served":900,"e2eP50":25000}},"last1h":{"e2eP95":800000}},"clientOutcomes":{"last15m":{"total":22},"last1h":{"total":84}}"#)
        #expect(ActivityTimeFormatter.durationLabel(snap.efficiency?.last15m?.e2eP50) == "0 ms")
        #expect(ActivityTimeFormatter.durationLabel(snap.efficiency?.last15m?.e2eP95) == "9 min 2 s")
        #expect(snap.requestsPerMinute15m == 22.0 / 15)
    }

    @Test func missingTimingIsNotZeroOrAProviderFallback() throws {
        let idle = try snapshot(accounts: [], extra: #","efficiency":{"last15m":{"e2eP95":null,"glm":{"e2eP50":40}}},"clientOutcomes":{"last15m":{"total":0}}"#)
        #expect(idle.efficiency?.last15m?.e2eP50 == nil)
        #expect(ActivityTimeFormatter.durationLabel(idle.efficiency?.last15m?.e2eP95) == "—")
        #expect(idle.requestsPerMinute15m == 0)
        let older = try snapshot(accounts: [], extra: #","clientOutcomes":{"last1h":{"total":600}}"#)
        #expect(older.requestsPerMinute15m == nil)
    }

    @Test func firstByteWaitUsesReadableUnitsAcrossMinuteBoundary() {
        #expect(ActivityTimeFormatter.durationLabel(250) == "250 ms")
        #expect(ActivityTimeFormatter.durationLabel(1_500) == "1.5 s")
        #expect(ActivityTimeFormatter.durationLabel(59_999) == "1 min 0 s")
        #expect(ActivityTimeFormatter.durationLabel(-1) == "—")
    }

    @Test func littleTrafficOnlyWhenBothProvidersAreQuiet() {
        let quiet = EfficiencyWindow(claude: ProviderEfficiency(hit: 0.5, writeShare: 0.2, lowVolume: true),
                                     glm: ProviderEfficiency(hit: nil, writeShare: nil, lowVolume: false), e2eP50: nil, e2eP95: nil)
        let busy = EfficiencyWindow(claude: nil, glm: ProviderEfficiency(hit: 0.9, writeShare: 0, lowVolume: false), e2eP50: nil, e2eP95: nil)
        #expect(CacheOverview(quiet).littleTraffic)
        #expect(!CacheOverview(busy).littleTraffic)
        #expect(CacheOverview(nil).littleTraffic)
    }

    /// The live cloud Codex row's shape (2026-11-27): a login whose provider is "codex".
    private func loginRow(_ provider: String?) -> String {
        let field = provider.map { "\"\($0)\"" } ?? "null"
        return #"{"name":"max@gomokka.com ☁","type":"oauth","provider":\#(field),"enabled":true,"remote":true,"poolBenchedBy":null,"capacity":null,"runtime":true,"status":"active","refreshDead":false,"inFlight":0,"completedRequests":544,"failedRequests":0,"lastStatus":200,"lastResponseMs":954,"lastError":null,"cooldownUntil":null,"quota":null,"weekly":{"state":"normal","rawState":"normal","effectiveUsage":0.126,"paceState":"normal"},"usage":{"totalInputTokens":0,"totalOutputTokens":0,"totalRequests":0},"rateLimitedUntil":null}"#
    }

    @Test func aCodexLoginIsLabelledCodexNotAnthropic() throws {
        let snap = try snapshot(accounts: [loginRow("codex"), loginRow("anthropic"), loginRow("grok"), loginRow(nil), account("glm6", session: 0.1, week: 0.1)])
        let byProvider = Dictionary(uniqueKeysWithValues: snap.accounts.map { ("\($0.provider ?? "none")", $0.providerLabel) })
        #expect(byProvider["codex"] == "Codex")        // used to fall through to "Anthropic"
        #expect(byProvider["anthropic"] == "Anthropic")
        #expect(byProvider["grok"] == "Grok")          // a provider this app does not know: named, not mislabelled
        #expect(byProvider["none"] == "Anthropic")     // a login with no provider field (older backends)
        #expect(byProvider["zai"] == "z.ai")
        #expect(snap.accounts.filter(\.isCodex).map(\.provider) == ["codex"])
    }

    @Test func peopleComeFromTheFirstPoolThatReportsThem() throws {
        let pools = #","callerWindows":{"local":{"h24":{"req":1,"tok":10}}},"pools":[{"name":"empty","ok":true,"lastError":null,"callerWindows":{}},{"name":"team","ok":true,"lastError":null,"callerWindows":{"ahmed":{"h24":{"req":22065,"tok":4206729960}}}}]"#
        let snap = try snapshot(accounts: [], extra: pools)
        #expect(Array(snap.peopleWindows.keys) == ["ahmed"])
        let solo = try snapshot(accounts: [], extra: #","callerWindows":{"local":{"h24":{"req":1,"tok":10}}}"#)
        #expect(Array(solo.peopleWindows.keys) == ["local"])
    }
}
