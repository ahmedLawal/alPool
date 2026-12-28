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
    public let waitReasons: Bool?
    public let requests: Int
    public let queuedRequests: Int
    public let stickyWaited: Int?
    public let stickyPending: Int?
    public let stickyLongestMs: Double?
    public let stickyOldestMs: Double?
    public let capacityWaited: Int?
    public let capacityPending: Int?
    public let capacityLongestMs: Double?
    public let capacityOldestMs: Double?
    public let capacityWaitP95Ms: Double?
    public let networkWaited: Int?
    public let networkPending: Int?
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
    public let stickyWaited: Int?
    public let capacityWaited: Int?
    public let networkWaited: Int?
    public let stickyLongestMs: Double?
    public let capacityLongestMs: Double?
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

/// A single routing setting paired with its origin (`default`, `local`, or `env`).
public struct SettingValue<Value: Decodable & Sendable>: Decodable, Sendable {
    public let value: Value
    public let source: String
}

public struct AccountOrderInfo: Codable, Equatable, Sendable {
    public let version: Int?
    public let first: String
    public let providers: [String]
    public let zcode: [String]?

    public static let defaultOrder = AccountOrderInfo(
        version: 1,
        first: "local",
        providers: ["claude", "codex", "zai", "kimi"],
        zcode: nil
    )

    public init(version: Int? = 1, first: String, providers: [String], zcode: [String]? = nil) {
        self.version = version
        self.first = first
        self.providers = providers
        self.zcode = zcode
    }

    /// Mirrors `providersFor(order, 'zcode')` in `src/account-order.js`.
    public var effectiveZCodeProviders: [String] {
        if let zcode, zcode.count == 4 { return zcode }
        return ["zai"] + providers.filter { $0 != "zai" && $0 != "claude" } + ["claude"]
    }

    /// Returns a copy with the provider at `index` moved by `delta` (-1 up, +1 down).
    public func movingProvider(at index: Int, by delta: Int, forZCode: Bool = false) -> AccountOrderInfo {
        var list = forZCode ? effectiveZCodeProviders : providers
        let destination = index + delta
        guard list.indices.contains(index), list.indices.contains(destination) else { return self }
        list.swapAt(index, destination)
        if forZCode {
            return AccountOrderInfo(version: 1, first: first, providers: providers, zcode: list)
        }
        return AccountOrderInfo(version: 1, first: first, providers: list, zcode: zcode)
    }

    public func withFirst(_ nextFirst: String) -> AccountOrderInfo {
        AccountOrderInfo(version: 1, first: nextFirst, providers: providers, zcode: zcode)
    }
}

public struct MoveTableValue: Decodable, Equatable, Sendable {
    public let version: Int?
    public let from: String?
    public let cells: [String: [String: String]]
}

/// Local pool's routing settings from `describeRoutingSettings` (`status.routingSettings`).
public struct RoutingSettingsInfo: Decodable, Sendable {
    public let version: Int?
    public let mode: SettingValue<String>?
    public let defaultTable: Bool?
    public let moveTable: SettingValue<MoveTableValue>?
    public let accountOrder: SettingValue<AccountOrderInfo>?
    public let pausePoint: SettingValue<Double>?
}

/// Linked cloud pool's move-over table shape from `readReportedSettings`.
public struct ReportedMoveTable: Decodable, Equatable, Sendable {
    public let source: String?
    public let from: String?
    public let cells: [String: [String: String]]
}

/// Linked cloud pool's routing settings from `readReportedSettings` (`pools[].routingSettings`).
public struct ReportedRoutingSettings: Decodable, Sendable {
    public let mode: SettingValue<String>?
    public let defaultTable: Bool?
    public let moveTable: ReportedMoveTable?
    public let pausePoint: SettingValue<Double>?
}
