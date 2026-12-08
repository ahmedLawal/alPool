import Foundation

@main struct CheckInsights {
    static func main() throws {
        let base: [String: Any] = [
            "name": "GLM", "type": "provider", "provider": "zai", "enabled": true,
            "status": "active", "refreshDead": false, "inFlight": 0, "completedRequests": 1,
            "failedRequests": 0, "quota": [:],
            "weekly": ["state": "normal", "rawState": "normal", "paceState": "normal"],
            "usage": ["totalInputTokens": 2, "totalOutputTokens": 1, "totalRequests": 1]
        ]
        func account(_ extra: [String: Any] = [:]) throws -> AccountStatus {
            let fields = base.merging(extra) { _, value in value }
            return try JSONDecoder().decode(AccountStatus.self, from: JSONSerialization.data(withJSONObject: fields))
        }
        let legacy = try account()
        precondition(legacy.locationLabel == "Local" && legacy.canManageLocally)
        precondition(legacy.pricePerMillionTokens == nil)
        let cloud = try account(["remote": true, "poolBenchedBy": "Team"])
        precondition(cloud.locationLabel == "Cloud" && !cloud.canManageLocally)
        precondition(cloud.displayStatus == "Served in cloud")
        let exhausted = try account(["status": "throttled", "quota": ["providerWk": 1, "providerSes": 1]])
        precondition(exhausted.displayStatus == "Weekly exhausted" && !exhausted.needsLogin)
        let sessionLimited = try account(["status": "throttled", "quota": ["providerWk": 0.4, "providerSes": 1]])
        precondition(sessionLimited.displayStatus == "5-hour limit reached")
        let needsLogin = try account(["enabled": false, "refreshDead": true, "quota": ["providerWk": 1]])
        precondition(needsLogin.displayStatus == "Disabled · Needs login" && needsLogin.needsLogin)
        let now = Date(timeIntervalSince1970: 1000)
        let cards = try account(["resetCards": ["weekly": [
            ["recordId": 1, "expiresAt": 1001000, "expired": false],
            ["recordId": 2, "expiresAt": 999000, "expired": false],
            ["recordId": 3, "expiresAt": 1001000, "expired": true]
        ]]])
        precondition(cards.availableWeeklyCards(at: now).count == 1)
        let priced = try account(["monthlyPriceUSD": 11, "capacity": ["session": [
            "average": 1000000, "samples": 2, "lowerBound": false, "derived": false
        ]]])
        precondition(abs((priced.weeklyTokenEstimate ?? 0) - 5500000) < 0.01)
        precondition(abs((priced.pricePerMillionTokens ?? 0) - 0.4599211564) < 0.000001)
        let unlimited = try account(["quota": ["weeklyAbsent": true], "capacity": ["session": [
            "average": 1000000, "samples": 2, "lowerBound": false, "derived": false
        ]]])
        precondition(abs((unlimited.weeklyTokenEstimate ?? 0) - 33600000) < 0.01)
        let people = try JSONDecoder().decode(PersonWindows.self, from: Data(#"{"d7":{"req":12,"tok":2400},"d7p":{"req":8,"tok":1000}}"#.utf8))
        precondition(people.d7?.req == 12 && people.d7p?.req == 8)
        let decoder = JSONDecoder()
        let oldPool = try decoder.decode(PoolInfo.self, from: Data(#"{"name":"Team","ok":true}"#.utf8))
        precondition(oldPool.health == nil && oldPool.routingDiagnostics == nil)
        let pool = try decoder.decode(PoolInfo.self, from: Data(#"""
            {
                "name":"Team","ok":false,
                "health":{"probeDown":true,"missedProbes":3,"failedStatusPolls":0,"lastStatusAt":1000000,"downSince":1010000},
                "routingDiagnostics":{"asOf":1000000,"recent":{"state":"tight","requests":20,"queuedRequests":3,"capacityDenied":1,"pending":1,"oldestWaitMs":3000,"observedMs":900000},
                    "service":{"1h":{"requests":20,"queuedRequests":3,"capacityDenied":1,"completeCoverage":false}},
                    "quotaResets":[{"name":"GLM","window":"wk","resetAt":1000000,"unusedFraction":0.05}]}
            }
            """#.utf8))
        precondition(pool.health?.probeDown == true && pool.health?.missedProbes == 3)
        precondition(pool.routingDiagnostics?.recent?.pending == 1)
        precondition(pool.routingDiagnostics?.service?["1h"]?.capacityDenied == 1)
        precondition(pool.routingDiagnostics?.quotaResets?.first?.unusedFraction == 0.05)
        precondition(pool.routingDiagnostics?.isStale(at: now) == false)
        precondition(pool.routingDiagnostics?.isStale(at: now.addingTimeInterval(301)) == true)
        print("Native insights checks passed: legacy data, cloud controls, expired cards, weekly pricing, unlimited plans, people analytics.")
    }
}
