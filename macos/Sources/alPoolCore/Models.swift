import Foundation

public struct BackendConnection: Codable, Sendable {
    public let baseURL: URL
    public let apiKey: String

    public init(baseURL: URL, apiKey: String) {
        self.baseURL = baseURL
        self.apiKey = apiKey
    }
}

public struct ControlSnapshot: Decodable, Sendable {
    public let runningVersion: String?
    public let clientRouting: ClientRoutingInfo?
    public let callerWindows: [String: PersonWindows]?
    public let pools: [PoolInfo]?
    public let routingDiagnostics: RoutingDiagnostics?
    public let routingSettings: RoutingSettingsInfo?
    public let unusedCapacityNotices: [String]?
    public let version: VersionInfo?
    public let upstreamSync: UpstreamSyncInfo?
    public let selfUpdate: SelfUpdateInfo?
    public let activity: ActivityInfo?
    public let currentAccount: String?
    public let routing: RoutingInfo
    public let accounts: [AccountStatus]
    public let scheduler: SchedulerInfo
    public let upstreamThrottle: ThrottleInfo?
    public let sessions: SessionInfo?
    public let control: ControlInfo
    public let efficiency: EfficiencyWindows?
    public let clientOutcomes: ClientOutcomeWindows?
}

public struct ActivityInfo: Decodable, Sendable {
    public let activeCount: Int
    public let sessionCount: Int
    public let active: [ActivityRequest]
    public let recent: [ActivityEvent]
}

public struct ActivityRequest: Decodable, Identifiable, Sendable {
    public let id: String
    public let startedAt: String
    public let elapsedMs: Double
    public let method: String
    public let path: String
    public let account: String?
}

public struct ActivityEvent: Decodable, Identifiable, Sendable {
    public let id: String
    public let timestamp: String
    public let kind: String
    public let level: String
    public let message: String
    public let method: String?
    public let path: String?
    public let account: String?
    public let status: Int?
    public let durationMs: Double?
}

public struct UpstreamSyncInfo: Decodable, Sendable {
    public let state: String
    public let phase: String?
    public let checkedAt: String?
    public let lastSuccessAt: String?
    public let installedVersion: String?
    public let installedRevision: String?
    public let availableVersion: String?
    public let availableRevision: String?
    public let error: String?
}

public struct SelfUpdateInfo: Decodable, Sendable {
    public let state: String?
    public let phase: String?
    public let checkedAt: String?
    public let updatedAt: String?
    public let runningVersion: String?
    public let latestRevision: String?
    public let toRevision: String?
    public let error: String?
    public let lastFailedAt: String?
    public let lastError: String?
}

public struct VersionInfo: Decodable, Sendable {
    public let current: String?
    public let latest: String?
    public let hasUpdate: Bool?
    public let source: String?
}

public struct RoutingInfo: Decodable, Sendable {
    public let mode: String
    public let preferredAccount: String?
    public let pinExpiresAt: Double?
    public let providerMode: String?
    public let crossProviderFallbackPolicy: String?
}

public struct SchedulerInfo: Decodable, Sendable {
    public let mode: String
    public let globalInFlight: Int
    public let admissionPaused: Bool
}

public struct ThrottleInfo: Decodable, Sendable {
    public let active: Bool
    public let until: String?
    public let reason: String?
    public let queued: Int
    public let oldestQueuedMs: Double?
}

// Every field below is optional, inner ones included: a present-but-changed object
// must not fail the whole snapshot decode (the app then shows "Backend unavailable").

/// Cache use and locally observed time to first byte (`efficiency` in the control JSON).
public struct EfficiencyWindows: Decodable, Sendable {
    public let last15m: EfficiencyWindow?
    public let last1h: EfficiencyWindow?
}

public struct EfficiencyWindow: Decodable, Sendable {
    public let claude: ProviderEfficiency?
    public let glm: ProviderEfficiency?
    /// Milliseconds from request start to first byte, across this pool's timed requests.
    public let e2eP50: Double?
    public let e2eP95: Double?
}

public struct ProviderEfficiency: Decodable, Sendable {
    /// Share of prompt tokens served from cache.
    public let hit: Double?
    /// Share of the cost spent writing the cache (Claude only).
    public let writeShare: Double?
    public let lowVolume: Bool?
}

/// How this pool's requests ended (`clientOutcomes` in the control JSON).
public struct ClientOutcomeWindows: Decodable, Sendable {
    public let last15m: ClientOutcomeCounts?
    public let last1h: ClientOutcomeCounts?
}

public struct ClientOutcomeCounts: Decodable, Sendable {
    public let total: Int?
    /// 5xx and 429: the pool or the provider failed the request.
    public let poolErrors: Int?
    /// Other 4xx: the provider rejected the request itself.
    public let requestErrors: Int?
}

public struct SessionInfo: Decodable, Sendable {
    public let stickyBindings: Int
    public let thinkingProtected: Int
    public let providerPinned: Int
    public let largeContextPinned: Int
}

public struct ControlInfo: Decodable, Sendable {
    public let generatedAt: String
    public let backendPid: Int
    public let automaticUpdates: Bool
    public let capabilities: Capabilities
}

public struct Capabilities: Decodable, Sendable {
    public let setClientRoute: Bool?
    public let setRoutingMode: Bool
    public let setAccountOrder: Bool?
    public let setMoveTable: Bool?
    public let preferAccount: Bool
    public let manageAccounts: Bool
    public let setAccountCap: Bool?
    public let addAccounts: Bool
    public let syncAccounts: Bool
    public let manageUpdates: Bool
    public let restart: Bool
    public let stop: Bool
}

public struct AccountStatus: Decodable, Identifiable, Sendable {
    public let remote: Bool?
    public let poolBenchedBy: String?
    public let resetCards: ResetCardsInfo?
    public let outsideUsage: OutsideUsageInfo?
    public let monthlyPriceUSD: Double?
    public var id: String { name }
    public let name: String
    public let type: String
    public let provider: String?
    public let enabled: Bool
    public let capUtilization: Double?
    public let capacity: AccountCapacityInfo?
    public let runtime: Bool?
    public let status: String
    public let refreshDead: Bool
    public let inFlight: Int
    public let completedRequests: Int
    public let failedRequests: Int
    public let lastStatus: Int?
    public let lastResponseMs: Double?
    public let lastError: String?
    public let cooldownUntil: String?
    /// nil for a pool-benched row: the cloud twin owns its quota (upstream fd94c72).
    public let quota: QuotaInfo?
    public let weekly: WeeklyInfo
    public let weeklyRefused: Bool?
    public let usage: UsageInfo
    public let rateLimitedUntil: String?

    /// What the account logs in to. An unknown provider is named by its own identifier
    /// rather than "Anthropic": a Codex row used to read as an Anthropic login.
    public var providerLabel: String {
        switch provider {
        case "zai": "z.ai"
        case "kimi": "Moonshot"
        case "codex": "Codex"
        case "anthropic": "Anthropic"
        case .some(let name) where !name.isEmpty:
            name.prefix(1).uppercased() + name.dropFirst()
        default:
            type == "provider" ? "Provider" : "Anthropic"
        }
    }

    /// True for a Codex login (a ChatGPT subscription), the backend's own marker for it.
    public var isCodex: Bool { provider == "codex" }

    public var needsLogin: Bool { poolBenchedBy == nil && (refreshDead || status == "reauth") }

    public var displayStatus: String {
        if poolBenchedBy != nil { return "Served in cloud" }
        if needsLogin { return enabled ? "Needs login" : "Disabled · Needs login" }
        if !enabled { return "Disabled" }
        if status == "active" || status == "throttled" || status == "blocked" {
            if weeklyRefused == true || usageWindows.weekMaxed { return "Weekly exhausted" }
            if usageWindows.sessionMaxed { return "5-hour limit reached" }
        }
        return status == "exhausted" || status == "blocked" ? "Exhausted" : status.capitalized
    }
}

public struct AccountCapacityInfo: Decodable, Sendable {
    public let session: CapacityWindowInfo?
    public let weekly: CapacityWindowInfo?
}

public struct CapacityWindowInfo: Decodable, Sendable {
    public let current: Double?
    public let latest: Double?
    public let average: Double?
    public let samples: Int
    public let usage: Double?
    public let source: String?
    public let lowerBound: Bool
    public let fresh: Bool?
    public let derived: Bool
}

public struct QuotaInfo: Decodable, Sendable {
    public let unified5h: Double?
    public let unified5hReset: Double?
    public let unified7d: Double?
    public let unified7dReset: Double?
    public let providerSes: Double?
    public let providerSesReset: Double?
    public let providerWk: Double?
    public let providerWkReset: Double?
    public let weeklyAbsent: Bool?

    public var sessionUsage: Double? { providerSes ?? unified5h }
    public var sessionReset: Double? { providerSesReset ?? unified5hReset }
    public var weeklyUsage: Double? { providerWk ?? unified7d }
    public var weeklyReset: Double? { providerWkReset ?? unified7dReset }
}

public struct WeeklyInfo: Decodable, Sendable {
    public let state: String
    public let rawState: String
    public let effectiveUsage: Double?
    public let paceState: String
}

public struct UsageInfo: Decodable, Sendable {
    public let totalInputTokens: Int
    public let totalOutputTokens: Int
    public let totalRequests: Int
}

public struct ControlResponse: Decodable, Sendable {
    public let ok: Bool
    public let message: String?
    public let error: ControlAPIError?
}

public struct ControlAPIError: Decodable, LocalizedError, Sendable {
    public let code: String
    public let message: String
    public var errorDescription: String? { message }
}

public struct ControlCommand: Encodable, Sendable {
    public struct Payload: Encodable, Sendable {
        public var mode: String?
        public var name: String?
        public var newName: String?
        public var enabled: Bool?
        public var provider: String?
        public var policy: String?
        public var capUtilization: Double?
        public var first: String?
        public var providers: [String]?
        public var zcode: [String]?
        public var reset: Bool?
        public var from: String?
        public var to: String?
        public var value: String?
        public var durationId: String?
        public var expiresAt: Double?

        public init(
            mode: String? = nil,
            name: String? = nil,
            newName: String? = nil,
            enabled: Bool? = nil,
            provider: String? = nil,
            policy: String? = nil,
            capUtilization: Double? = nil,
            first: String? = nil,
            providers: [String]? = nil,
            zcode: [String]? = nil,
            reset: Bool? = nil,
            from: String? = nil,
            to: String? = nil,
            value: String? = nil,
            durationId: String? = nil,
            expiresAt: Double? = nil
        ) {
            self.mode = mode
            self.name = name
            self.newName = newName
            self.enabled = enabled
            self.provider = provider
            self.policy = policy
            self.capUtilization = capUtilization
            self.first = first
            self.providers = providers
            self.zcode = zcode
            self.reset = reset
            self.from = from
            self.to = to
            self.value = value
            self.durationId = durationId
            self.expiresAt = expiresAt
        }
    }

    public let type: String
    public let payload: Payload

    public init(type: String, payload: Payload = .init()) {
        self.type = type
        self.payload = payload
    }
}
