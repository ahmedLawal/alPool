import Foundation

public struct PoolLinkHealth: Decodable, Sendable {
    public let probeDown: Bool
    public let missedProbes: Int
    public let failedStatusPolls: Int
    public let lastProbeAt: Double?
    public let lastStatusAt: Double?
    public let downSince: Double?
}

public struct RoutingDiagnostics: Decodable, Sendable {
    public let asOf: Double?
    public let recent: RecentRouting?
    public let service: [String: RoutingWindow]?
    public let quotaResets: [RoutingQuotaReset]?

    public func isStale(at date: Date) -> Bool {
        guard let asOf else { return true }
        return date.timeIntervalSince1970 * 1_000 - asOf > 300_000
    }
}

public struct RecentRouting: Decodable, Sendable {
    public let state: String
    public let requests: Int
    public let queuedRequests: Int
    public let capacityDenied: Int
    public let pending: Int
    public let oldestWaitMs: Double
    public let observedMs: Double
}

public struct RoutingWindow: Decodable, Sendable {
    public let requests: Int?
    public let timelyCompleted: Int?
    public let waitTargetMs: Double?
    public let queuedRequests: Int?
    public let queuedWaitP95Ms: Double?
    public let capacityDenied: Int?
    public let weeklyDenied: Int?
    public let sessionDenied: Int?
    public let concurrencyDenied: Int?
    public let unclassifiedDenied: Int?
    public let completeCoverage: Bool?
}

public struct RoutingQuotaReset: Decodable, Sendable {
    public let name: String
    public let window: String
    public let resetAt: Double
    public let unusedFraction: Double
}
