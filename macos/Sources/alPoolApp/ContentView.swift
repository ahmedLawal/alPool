import Foundation
import SwiftUI
import alPoolCore

private enum AppSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case activity = "Activity"
    case people = "People"
    case capacity = "Capacity"
    case accounts = "Accounts"
    case routing = "Routing"
    case notifications = "Notifications"
    case updates = "Updates"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.67percent"
        case .activity: "waveform.path.ecg"
        case .people: "person.3"
        case .capacity: "fuelpump"
        case .accounts: "person.2"
        case .routing: "arrow.triangle.branch"
        case .notifications: "bell"
        case .updates: "arrow.triangle.2.circlepath"
        }
    }
}

private struct SidebarSectionLabelStyle: LabelStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            Group {
                if selected {
                    configuration.icon
                } else {
                    configuration.icon.foregroundStyle(.tint)
                }
            }
            .frame(width: 28)

            configuration.title
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: AppSection? = .overview
    @State private var confirmation: LifecycleConfirmation?

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.symbol)
                    .labelStyle(SidebarSectionLabelStyle(selected: selection == section))
                    .tag(section)
            }
            .navigationTitle("alPool")
        } detail: {
            Group {
                if let snapshot = model.snapshot {
                    switch selection ?? .overview {
                    case .overview: OverviewView(snapshot: snapshot)
                    case .activity: ActivityView(snapshot: snapshot)
                    case .people: PeopleView(snapshot: snapshot)
                    case .capacity: CapacityView(snapshot: snapshot)
                    case .accounts: AccountsView(snapshot: snapshot)
                    case .routing: RoutingView(snapshot: snapshot)
                    case .notifications: NotificationsView(coordinator: model.notifications)
                    case .updates: UpdatesView(snapshot: snapshot)
                    }
                } else {
                    VStack(spacing: 16) {
                        ContentUnavailableView(
                            "Backend unavailable",
                            systemImage: "bolt.horizontal.circle",
                            description: Text(model.lastMessage ?? "Start alPool, then refresh.")
                        )
                        Button("Start backend") { Task { await model.startBackend() } }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) { statusBar }
        }
        .confirmationDialog(
            confirmation?.title ?? "",
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            titleVisibility: .visible
        ) {
            if let confirmation {
                Button(confirmation.button, role: confirmation.role) {
                    Task { await model.send(.init(type: confirmation.command)) }
                    self.confirmation = nil
                }
                Button("Cancel", role: .cancel) { self.confirmation = nil }
            }
        } message: {
            Text(confirmation?.message ?? "")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button { Task { await model.refresh() } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(model.commandInFlight)

            Button { confirmation = .restart } label: {
                Label("Restart backend", systemImage: "restart")
            }
            .disabled(model.snapshot?.control.capabilities.restart != true)

            Menu {
                Button("Stop backend", role: .destructive) { confirmation = .stop }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.connectionState == "Connected" ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
            Text(model.connectionState)
            if let message = model.lastMessage {
                Text("·")
                Text(message).lineLimit(1)
            }
            Spacer()
            if let pid = model.snapshot?.control.backendPid { Text("Backend \(pid)") }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal)
        .padding(.vertical, 7)
        .background(.bar)
    }
}

private struct NotificationsView: View {
    @ObservedObject var coordinator: NotificationCoordinator

    var body: some View {
        Form {
            Section("Permission") {
                LabeledContent("System notifications") {
                    Label(coordinator.permissionState.rawValue, systemImage: permissionSymbol)
                        .foregroundStyle(permissionColor)
                }

                if coordinator.permissionState == .denied {
                    Button("Open notification settings") {
                        coordinator.openNotificationSettings()
                    }
                } else if coordinator.permissionState == .notRequested {
                    Button("Allow notifications") {
                        Task { await coordinator.requestPermission() }
                    }
                }

                Button("Send test notification") {
                    Task { await coordinator.sendTestNotification() }
                }
                .disabled(coordinator.permissionState == .denied)
            }

            Section("Quota alerts") {
                Toggle("Threshold alerts", isOn: Binding(
                    get: { coordinator.thresholdAlertsEnabled },
                    set: { enabled in coordinator.setThresholdAlertsEnabled(enabled) }
                ))
                Text("Notify when an enabled account crosses 60%, 85%, or 100% usage in its 5-hour or weekly window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Reset alerts", isOn: Binding(
                    get: { coordinator.resetAlertsEnabled },
                    set: { enabled in coordinator.setResetAlertsEnabled(enabled) }
                ))
                Text("Notify when alPool confirms that a quota window has rolled over and usage has dropped.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Text("alPool checks quota with the existing two-second backend snapshot. Alerts are deduplicated across app relaunches. Closing the window keeps alerts active; quitting alPool stops them.")
                    .foregroundStyle(.secondary)
                if let error = coordinator.lastDeliveryError {
                    Text(error).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Notifications")
        .task { await coordinator.refreshPermissionState() }
    }

    private var permissionSymbol: String {
        switch coordinator.permissionState {
        case .allowed: "checkmark.circle.fill"
        case .denied: "exclamationmark.triangle.fill"
        case .checking, .notRequested: "clock"
        }
    }

    private var permissionColor: Color {
        switch coordinator.permissionState {
        case .allowed: .green
        case .denied: .red
        case .checking, .notRequested: .orange
        }
    }
}

private enum LifecycleConfirmation: Equatable {
    case restart, stop
    var title: String { self == .restart ? "Restart alPool backend?" : "Stop alPool backend?" }
    var button: String { self == .restart ? "Restart" : "Stop" }
    var command: String { self == .restart ? "restart" : "stop" }
    var role: ButtonRole? { self == .stop ? .destructive : nil }
    var message: String {
        self == .restart
            ? "In-flight requests finish on the current worker while a replacement starts."
            : "New requests stop and active requests drain before the backend exits. Closing this app alone never stops it."
    }
}

private enum OverviewAccountDensity: String {
    case compact
    case detailed
}

private struct OverviewView: View {
    let snapshot: ControlSnapshot
    @AppStorage("overviewAccountDensity") private var densityValue = OverviewAccountDensity.detailed.rawValue
    @AppStorage("overviewHideMaxed") private var hideMaxed = false
    @AppStorage("overviewShowComingBack") private var showComingBack = false
    /// Who "you" are on the People list; empty = take the match for this Mac's user.
    @AppStorage("overviewCallerName") private var callerName = ""

    private var enabledAccounts: [AccountStatus] {
        snapshot.accounts.filter(\.enabled).filter { $0.poolBenchedBy == nil }
    }

    private var visibleAccounts: [AccountStatus] {
        guard hideMaxed else { return enabledAccounts }
        return enabledAccounts.filter { account in
            // Unknown quota (nil) never hides an account — only a reading that
            // has actually reached the limit does. Fractions can exceed 1.0.
            (account.quota?.sessionUsage ?? 0) < 0.999 && (account.quota?.weeklyUsage ?? 0) < 0.999
        }
    }

    private var hiddenCount: Int { enabledAccounts.count - visibleAccounts.count }

    private var density: OverviewAccountDensity {
        OverviewAccountDensity(rawValue: densityValue) ?? .detailed
    }

    private var people: [String: PersonWindows] { snapshot.peopleWindows }

    /// Your name on the People list: the one you picked, else this Mac's user's.
    private var me: String {
        if people[callerName] != nil { return callerName }
        return CallerIdentity.match(Array(people.keys), userName: NSUserName(), fullName: NSFullUserName()) ?? ""
    }

    /// Your tokens-per-request rank over the last 24 hours; nil with no requests in that window.
    private var rank: EfficiencyRank? {
        EfficiencyRank(name: me, counts: people.compactMapValues(\.h24))
    }

    var body: some View {
        let now = Date()
        let overview = snapshot.accountsOverview(now: now)
        let inFlight = snapshot.inFlightCount
        let outlooks = enabledAccounts.compactMap { $0.usageWindows.comebackOutlook() }
        let comeback = ComebackSummary(outlooks, now: now)
        let nextBack = outlooks.compactMap(\.returnsAt).min()
        let cache = CacheOverview(snapshot.efficiency?.last1h)
        let outcomes = snapshot.clientOutcomes?.last1h

        ScrollView {
            if let pools = snapshot.pools, !pools.isEmpty {
                TeamPoolHealthView(pools: pools)
                    .padding([.horizontal, .top])
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16)], spacing: 16) {
                MetricCard(title: "Active accounts", value: "\(overview.active) of \(overview.total)", symbol: "person.2",
                           detail: availabilityDetail(overview))
                MetricCard(title: "Left this week", value: overview.weekLeft.measured > 0 ? "≈ \(approxTokens(overview.weekLeft.tokens)) tokens" : "—",
                           symbol: "fuelpump", detail: weekLeftDetail(overview.weekLeft, active: overview.active))
                MetricCard(title: "Back within 24 hours", value: plural(comeback.within24h.count, "account"), symbol: "arrow.counterclockwise",
                           detail: backDetail(comeback, nextBack, now: now))

                MetricCard(title: "In flight", value: plural(inFlight.yours, "request"), symbol: "waveform.path.ecg",
                           detail: inFlight.team.map { "Yours now · \($0) across the team" } ?? "Yours now · team figure unavailable")
                MetricCard(title: "Queued", value: snapshot.upstreamThrottle.map { "\($0.queued)" } ?? "—", symbol: "clock.arrow.circlepath",
                           detail: queuedDetail(snapshot.upstreamThrottle))
                MetricCard(title: "Failed requests", value: failedLabel(outcomes), symbol: "exclamationmark.triangle",
                           detail: failedDetail(outcomes))

                let times = snapshot.efficiency?.last15m
                MetricCard(title: "Typical wait for first byte", value: ActivityTimeFormatter.durationLabel(times?.e2eP50),
                           symbol: "stopwatch", detail: times?.e2eP50 == nil ? "No timing reported · last 15 min" : "Median on this Mac · last 15 min")
                MetricCard(title: "Slow wait for first byte", value: ActivityTimeFormatter.durationLabel(times?.e2eP95),
                           symbol: "hourglass", detail: times?.e2eP95 == nil ? "No timing reported · last 15 min" : "95th percentile on this Mac · last 15 min")
                MetricCard(title: "Requests per minute", value: snapshot.requestsPerMinute15m.map { String(format: "%.2f", $0) } ?? "—",
                           symbol: "speedometer", detail: snapshot.clientOutcomes?.last15m?.total.map { "\($0) finished on this Mac · last 15 min" } ?? "Count unavailable · last 15 min")

                MetricCard(title: me.isEmpty ? "Efficiency rank" : "Efficiency rank · \(me)",
                           value: rank.map { "#\($0.rank) of \($0.outOf)" } ?? "—", symbol: "chart.bar.xaxis",
                           detail: rankDetail(rank),
                           accessory: { callerMenu })
                MetricCard(title: "Cache hit · Claude / GLM", value: cacheValue(cache), symbol: "arrow.triangle.merge",
                           detail: cacheDetail(cache))
                MetricCard(title: "Routing", value: routingLabel(snapshot.routing), symbol: "arrow.triangle.branch",
                           detail: "")
            }
            .padding()

            OverviewRoutingView(snapshot: snapshot, now: now)
                .padding([.horizontal, .bottom])

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    Text("Accounts").font(.title2.bold())
                    Spacer()
                    Toggle("Hide maxed", isOn: $hideMaxed)
                        .controlSize(.small)
                        .fixedSize()
                    Toggle("Coming back", isOn: $showComingBack)
                        .controlSize(.small)
                        .fixedSize()
                    Picker("Account detail", selection: $densityValue) {
                        Text("Compact").tag(OverviewAccountDensity.compact.rawValue)
                        Text("Detailed").tag(OverviewAccountDensity.detailed.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)
                    SafetyLegend()
                }
                ForEach(visibleAccounts) { account in
                    AccountCard(account: account, density: density, hidesRoutineStatus: true)
                }
                if hideMaxed && hiddenCount > 0 {
                    Text(hiddenCount == 1
                         ? "1 account hidden — 5-hour or weekly limit reached"
                         : "\(hiddenCount) accounts hidden — 5-hour or weekly limit reached")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if showComingBack {
                    ComingBackPanel(accounts: enabledAccounts, now: now)
                }
            }
            .padding([.horizontal, .bottom])
        }
        .navigationTitle("Overview")
    }

    // The second line under each card's number.

    private func availabilityDetail(_ overview: AccountsOverview) -> String {
        var parts: [String] = []
        if overview.maxed > 0 { parts.append("\(overview.maxed) maxed") }
        if overview.coolingDown > 0 { parts.append("\(overview.coolingDown) cooling down") }
        if overview.needsLogin > 0 { parts.append(overview.needsLogin == 1 ? "1 needs a login" : "\(overview.needsLogin) need a login") }
        if overview.errored > 0 { parts.append("\(overview.errored) in error") }
        if overview.runningLow > 0 {
            parts.append(overview.runningLow == 1 ? "1 active one nearly out for the week" : "\(overview.runningLow) active ones nearly out for the week")
        }
        if overview.total == 0 {
            return snapshot.pools?.contains(where: { !$0.ok }) == true
                ? "No accounts available · team link needs attention"
                : "No accounts available"
        }
        return parts.isEmpty ? "Every account can take traffic" : parts.joined(separator: " · ")
    }

    private func weekLeftDetail(_ tally: WeekLeftTally, active: Int) -> String {
        var text = "Across \(plural(active, "active account"))"
        if tally.noWeeklyLimit > 0 { text += " · \(tally.noWeeklyLimit == 1 ? "1 has" : "\(tally.noWeeklyLimit) have") no weekly limit" }
        if tally.unmeasured > 0 { text += " · \(tally.unmeasured) not measured yet" }
        return text
    }

    private func backDetail(_ summary: ComebackSummary, _ nextBack: Date?, now: Date) -> String {
        let next = nextBack.map { date in
            date <= now ? "one due now" : "next in \(comebackBackIn(date, now: now))"
        }
        guard summary.within24h.count > 0 else {
            return next.map { "None in the next day · \($0)" } ?? "No accounts waiting on a reset"
        }
        var text = "≈ \(approxTokens(summary.within24h.tokens)) tokens"
        if summary.within24h.unmeasured > 0 { text += ", \(summary.within24h.unmeasured) not measured yet" }
        if let next { text += " · \(next)" }
        return text
    }

    private func queuedDetail(_ throttle: ThrottleInfo?) -> String {
        guard let throttle else { return "Backend didn't report its queue" }
        guard throttle.queued > 0 else { return "None of yours waiting for an account" }
        let seconds = Int((throttle.oldestQueuedMs ?? 0) / 1_000)
        return seconds < 60 ? "Yours · oldest has waited \(max(1, seconds))s" : "Yours · oldest has waited \(seconds / 60)m"
    }

    private func failedLabel(_ outcomes: ClientOutcomeCounts?) -> String {
        guard let outcomes else { return "—" }
        let failed = (outcomes.poolErrors ?? 0) + (outcomes.requestErrors ?? 0)
        return outcomes.total.map { "\(failed) of \($0)" } ?? "\(failed)"
    }

    private func failedDetail(_ outcomes: ClientOutcomeCounts?) -> String {
        guard let outcomes else { return "Backend didn't report outcomes" }
        return "Yours, last hour · \(outcomes.poolErrors ?? 0) pool errors, \(outcomes.requestErrors ?? 0) rejected"
    }

    private func rankDetail(_ rank: EfficiencyRank?) -> String {
        guard !me.isEmpty else { return "Pick who you are to see your rank" }
        guard let rank else { return "No requests from you in the last 24 hours" }
        return "\(perRequestTokens(rank.tokensPerRequest)) tokens per request, 24h · lower ranks higher"
    }

    private func cacheValue(_ cache: CacheOverview) -> String {
        guard !cache.littleTraffic else { return "—" }
        let percent = { (value: Double?) in value.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }
        return "\(percent(cache.claudeHit)) / \(percent(cache.glmHit))"
    }

    private func cacheDetail(_ cache: CacheOverview) -> String {
        guard !cache.littleTraffic else { return "Too few requests in the last hour to say" }
        if let share = cache.claudeWriteShare {
            return "Yours, last hour · \(Int((share * 100).rounded()))% of Claude cost is cache writes"
        }
        return "Yours, last hour"
    }

    /// Switches the rank card to another person on the list.
    private var callerMenu: some View {
        Menu {
            ForEach(people.keys.sorted(), id: \.self) { name in
                Button {
                    callerName = name
                } label: {
                    if name == me { Label(name, systemImage: "checkmark") } else { Text(name) }
                }
            }
        } label: {
            Image(systemName: "person.crop.circle").font(.title3)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Pick who you are on the People list")
    }
}

private func plural(_ count: Int, _ noun: String) -> String {
    count == 1 ? "1 \(noun)" : "\(count) \(noun)s"
}

/// The People page's style: 190.7K.
private func perRequestTokens(_ value: Double) -> String {
    if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
    if value >= 1_000 { return String(format: "%.1fK", value / 1_000) }
    return String(format: "%.0f", value)
}

private func comebackBackIn(_ date: Date?, now: Date) -> String {
    guard let date else { return "Unknown" }
    let remaining = date.timeIntervalSince(now)
    if remaining <= 0 { return "Due now" }
    guard let minutes = Int(exactly: (remaining / 60).rounded()) else { return "Unknown" }
    if minutes == 0 { return "Under 1m" }
    let days = minutes / 1_440
    let hours = (minutes / 60) % 24
    let minuteLabel = "\(minutes % 60)m"
    if days > 0 { return "\(days)d \(hours)h \(minuteLabel)" }
    if hours > 0 { return "\(hours)h \(minuteLabel)" }
    return minuteLabel
}

private struct ComingBackPanel: View {
    let accounts: [AccountStatus]
    let now: Date

    private struct Comeback: Identifiable {
        let account: AccountStatus
        let outlook: ComebackOutlook
        var id: String { account.id }
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM"
        return formatter
    }()

    /// Maxed accounts, soonest return first (unknown return times last).
    private var comebacks: [Comeback] {
        accounts.compactMap { account in
            account.usageWindows.comebackOutlook().map { Comeback(account: account, outlook: $0) }
        }
        .sorted { ($0.outlook.returnsAt ?? .distantFuture) < ($1.outlook.returnsAt ?? .distantFuture) }
    }

    /// Live accounts that look available but have about one 5-hour block or less left this week.
    private var runningLow: [AccountStatus] {
        accounts.filter { $0.usageWindows.isRunningLow }
            .sorted { ($0.quota?.weeklyUsage ?? 0) > ($1.quota?.weeklyUsage ?? 0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let rows = comebacks
            let low = runningLow
            Text("Coming back").font(.headline)
            if rows.isEmpty {
                Label("No accounts waiting on a reset", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                Text(summary(rows.map(\.outlook)))
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                    GridRow {
                        header("Back in")
                        header("Account")
                        header("State")
                        header("What you actually get")
                    }
                    Divider().gridCellColumns(4)
                    // Each account must sit in its own GridRow: loose cells inside
                    // ForEach each become a one-cell row and the columns collapse.
                    ForEach(rows) { row in
                        GridRow {
                            Text(comebackBackIn(row.outlook.returnsAt, now: now))
                                .monospacedDigit()
                                .fixedSize(horizontal: true, vertical: false)
                            Text(row.account.name)
                            ComebackStateBadge(state: row.outlook.state)
                            Text(whatYouGet(row.outlook))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            if !low.isEmpty {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(.red)
                    Text("Running low: on your list now, but about one 5-hour block or less left this week")
                        .font(.callout.weight(.medium))
                }
                ForEach(low) { account in
                    Text("• \(account.name): \(runLowDetail(account))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func summary(_ outlooks: [ComebackOutlook]) -> String {
        let summary = ComebackSummary(outlooks, now: now)
        var parts = [
            part("Next 6 hours", summary.within6h),
            part("Next 24 hours", summary.within24h),
            part("Rest of the week", summary.later),
        ]
        if summary.unknownReturn > 0 {
            parts.append("\(summary.unknownReturn) with unknown reset time")
        }
        return parts.joined(separator: " · ")
    }

    private func part(_ title: String, _ bucket: ComebackSummary.Bucket) -> String {
        var text = "\(title): \(bucket.count) back"
        if bucket.tokens > 0 { text += ", ≈ \(approxTokens(bucket.tokens)) tokens" }
        if bucket.unmeasured > 0 { text += " (\(bucket.unmeasured) size not measured yet)" }
        return text
    }

    private func whatYouGet(_ outlook: ComebackOutlook) -> String {
        let tokens = outlook.usableTokens.map { "≈ \(approxTokens($0)) tokens" } ?? "size not measured yet"
        switch outlook.state {
        case .fullWeek:
            return "\(tokens) for the whole week"
        case .plentyLeft:
            if outlook.noWeeklyLimit { return "\(tokens) every 5 hours, no weekly limit" }
            return "\(tokens) each 5 hours, \(share(outlook.weekLeft)) still left"
        case .partial:
            return "\(tokens) this visit · \(blocks(outlook.blocksLeft, outlook.weekLeft)) left · out again from \(day(outlook.emptyUntil))"
        case .lastBlock:
            return "\(tokens) this visit, then out until \(day(outlook.emptyUntil))"
        case .weekUnknown:
            return "\(tokens) this visit · week usage unknown"
        }
    }

    private func runLowDetail(_ account: AccountStatus) -> String {
        let windows = account.usageWindows
        let standing = windows.weekStanding()
        var text = "\(blocks(standing.blocksLeft, standing.weekLeft)) left this week"
        if let tokens = standing.tokensLeft { text += " (≈ \(approxTokens(tokens)) tokens)" }
        text += ", then out until \(day(windows.weeklyReset))"
        return text
    }

    /// Whole blocks when the block size is measured ("about 2 5-hour blocks"),
    /// else the share of the week ("16% of the week").
    private func blocks(_ blocks: Double?, _ weekLeft: Double?) -> String {
        guard let blocks else { return share(weekLeft) }
        if blocks >= 1.5 { return "about \(Int(blocks.rounded())) 5-hour blocks" }
        if blocks >= 0.5 { return "\(share(weekLeft)), about one 5-hour block" }
        return share(weekLeft)
    }

    private func share(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int((value * 100).rounded()))% of the week"
    }

    private func day(_ date: Date?) -> String {
        guard let date else { return "its weekly reset" }
        return Self.dayFormatter.string(from: date)
    }
}

private struct ComebackStateBadge: View {
    let state: ComebackState

    var body: some View {
        Label(label, systemImage: "circle.fill")
            .font(.callout.weight(.medium))
            .imageScale(.small)
            .foregroundStyle(color)
    }

    private var label: String {
        switch state {
        case .fullWeek: "Full week"
        case .plentyLeft: "Plenty left"
        case .partial: "Partial"
        case .lastBlock: "Last block"
        case .weekUnknown: "Week unknown"
        }
    }

    private var color: Color {
        switch state {
        case .fullWeek, .plentyLeft: .green
        case .partial: .orange
        case .lastBlock: .red
        case .weekUnknown: .secondary
        }
    }
}

private func approxTokens(_ value: Double) -> String {
    if value >= 1_000_000_000 { return String(format: "%.1fB", value / 1_000_000_000) }
    if value >= 1_000 { return String(format: "%.1fM", value / 1_000_000) }
    return String(format: "%.0fK", value / 1_000)
}

private struct ActivityView: View {
    let snapshot: ControlSnapshot

    private var active: [ActivityRequest] { snapshot.activity?.active ?? [] }
    private var recent: [ActivityEvent] { snapshot.activity?.recent ?? [] }

    var body: some View {
        List {
            Section {
                if active.isEmpty {
                    Text("No requests in flight").foregroundStyle(.secondary)
                } else {
                    ForEach(active) { request in
                        ActiveRequestRow(request: request)
                    }
                }
            } header: {
                Text(inFlightHeader)
            }

            Section("Recent") {
                if recent.isEmpty {
                    ContentUnavailableView(
                        "No activity yet",
                        systemImage: "waveform.path.ecg",
                        description: Text("Request routing and backend events appear here as they happen.")
                    )
                } else {
                    ForEach(recent) { event in
                        ActivityEventRow(event: event)
                    }
                }
            }
        }
        .navigationTitle("Activity")
        .safeAreaInset(edge: .bottom) {
            Text("Updates every 2 seconds. Request bodies and credentials are never shown.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.bar)
        }
    }

    private var inFlightHeader: String {
        let activeCount = snapshot.activity?.activeCount ?? active.count
        let sessionCount = snapshot.activity?.sessionCount ?? 0
        let requests = "\(activeCount) in flight"
        guard sessionCount > 0 else { return requests }
        return "\(requests) · \(sessionCount) session\(sessionCount == 1 ? "" : "s")"
    }
}

private struct ActiveRequestRow: View {
    let request: ActivityRequest

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(request.method) \(request.path)")
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                HStack(spacing: 6) {
                    if let account = request.account { Text(account) }
                    Text(ActivityTimeFormatter.durationLabel(request.elapsedMs))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}

private struct ActivityEventRow: View {
    let event: ActivityEvent

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: event.level == "error" ? "exclamationmark.circle.fill" : "checkmark.circle")
                .foregroundStyle(event.level == "error" ? Color.red : Color.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.message)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                Text(ActivityTimeFormatter.localTime(event.timestamp))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}

private enum CapacityWindow: String {
    case session
    case weekly
}

private struct CapacityView: View {
    let snapshot: ControlSnapshot
    @AppStorage("capacityWindow") private var windowValue = CapacityWindow.weekly.rawValue
    @State private var sortOrder = [KeyPathComparator(\CapacityRow.name)]

    private var rows: [CapacityRow] {
        let window = CapacityWindow(rawValue: windowValue) ?? .weekly
        return snapshot.routedAccounts
            .map { CapacityRow(account: $0, window: window) }
            .sorted(using: sortOrder)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Capacity window", selection: $windowValue) {
                Text("5 hour").tag(CapacityWindow.session.rawValue)
                Text("Weekly").tag(CapacityWindow.weekly.rawValue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 240)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 10)

            Divider()
            accountTable
            Divider()

            Text("Capacity is shown in tokens. ≥ indicates a lower bound and ~ indicates a derived estimate. Est. $/1M uses estimated monthly capacity (weekly capacity × 30.44 ÷ 7).")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.vertical, 8)
        }
        .navigationTitle("Capacity")
    }

    private var accountTable: some View {
        let rows = rows
        return Table(rows, sortOrder: $sortOrder) {
            TableColumn("Account", value: \.name) { row in
                Label(row.name, systemImage: row.account.remote == true ? "cloud" : "desktopcomputer")
                    .lineLimit(1)
                    .help("\(row.name) · \(row.account.locationLabel)")
            }
            .width(min: 145, ideal: 225)

            TableColumn("Provider", value: \.provider)
                .width(min: 66, ideal: 100)

            TableColumn("Current", value: \.currentSort) { row in
                metric(row.currentLabel)
                    .help(row.currentHelp)
            }
            .width(min: 60, ideal: 105)

            TableColumn("Latest measured", value: \.latestSort) { row in
                metric(tokenCountLabel(row.info?.latest))
            }
            .width(min: 99, ideal: 125)

            TableColumn("Measured average", value: \.averageSort) { row in
                metric(tokenCountLabel(row.info?.average))
            }
            .width(min: 105, ideal: 135)

            TableColumn("Samples", value: \.samplesSort) { row in
                metric(row.info?.samples.formatted() ?? "—")
            }
            .width(min: 54, ideal: 70)

            TableColumn("Used", value: \.usageSort) { row in
                metric(row.usage?.formatted(.percent.precision(.fractionLength(0))) ?? "—")
            }
            .width(min: 44, ideal: 62)

            TableColumn("Plan / month", value: \.monthlyPriceSort) { row in
                metric(priceLabel(row.account.monthlyPriceUSD))
            }
            .width(min: 78, ideal: 100)

            TableColumn("Est. $/1M", value: \.pricePerMillionSort) { row in
                metric(row.account.pricePerMillionTokens.map { estimate in
                    estimate >= 0.1 ? priceLabel(estimate) : "$" + estimate.formatted(.number.precision(.significantDigits(2)))
                } ?? "—")
            }
            .width(min: 68, ideal: 95)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .overlay {
            if rows.isEmpty {
                ContentUnavailableView("No accounts available", systemImage: "fuelpump")
                    .allowsHitTesting(false)
            }
        }
    }

    private func metric(_ label: String) -> some View {
        Text(label)
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func priceLabel(_ value: Double?) -> String {
        value.map { String(format: "$%.2f", $0) } ?? "—"
    }
}

private struct CapacityRow: Identifiable {
    let account: AccountStatus
    let window: CapacityWindow

    var id: String { account.id }
    var name: String { account.name }
    var provider: String { account.providerLabel }
    var info: CapacityWindowInfo? {
        switch window {
        case .session: account.capacity?.session
        case .weekly: account.capacity?.weekly
        }
    }
    var usage: Double? { info?.derived == true ? nil : info?.usage }
    var currentSort: Double { info?.current ?? -1 }
    var latestSort: Double { info?.latest ?? -1 }
    var averageSort: Double { info?.average ?? -1 }
    var samplesSort: Int { info?.samples ?? -1 }
    var usageSort: Double { usage ?? -1 }
    var monthlyPriceSort: Double { account.monthlyPriceUSD ?? -1 }
    var pricePerMillionSort: Double { account.pricePerMillionTokens ?? -1 }

    var currentLabel: String {
        guard let current = info?.current, current >= 0 else { return "—" }
        let estimate = info?.derived == true ? "~" : ""
        let lowerBound = info?.lowerBound == true ? "≥" : ""
        return "\(estimate)\(lowerBound)\(tokenCountLabel(current))"
    }

    var currentHelp: String {
        if info?.derived == true {
            return "No weekly limit. Estimated from measured 5-hour capacity × 33.6."
        }
        if info?.current != nil { return "Current capacity in tokens" }
        if window == .weekly, account.quota?.weeklyAbsent == true {
            return "Collecting complete 5-hour samples for the weekly estimate"
        }
        return "Collecting usage and completed-window samples"
    }
}

private func tokenCountLabel(_ value: Double?) -> String {
    guard let value, value >= 0 else { return "—" }
    if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
    if value >= 1_000 { return String(format: "%.0fK", value / 1_000) }
    return String(format: "%.0f", value)
}

private struct AccountsView: View {
    private enum Location: String, CaseIterable {
        case all = "All locations"
        case local = "Local"
        case cloud = "Cloud"

        func includes(_ account: AccountStatus) -> Bool {
            switch self {
            case .all: true
            case .local: account.remote != true
            case .cloud: account.remote == true
            }
        }
    }

    @EnvironmentObject private var model: AppModel
    let snapshot: ControlSnapshot
    @State private var searchText = ""
    @State private var location = Location.all
    @State private var renameTarget: AccountStatus?
    @State private var renameValue = ""
    @State private var deleteTarget: AccountStatus?
    @State private var capTarget: AccountStatus?

    private var searchTerms: [Substring] { searchText.split(whereSeparator: \.isWhitespace) }

    private var filteredAccounts: [AccountStatus] {
        let terms = searchTerms
        return snapshot.accounts.filter { account in
            guard account.remote != true || account.enabled, location.includes(account) else { return false }
            let fields = [account.name, account.providerLabel, account.provider ?? "", account.displayStatus]
            return terms.allSatisfy { term in
                fields.contains { $0.localizedStandardContains(String(term)) }
            }
        }
    }

    var body: some View {
        let accounts = filteredAccounts
        List(accounts) { account in
            AccountCard(
                account: account,
                showsControls: true,
                canSetCap: snapshot.control.capabilities.setAccountCap == true && account.canManageLocally,
                capAction: { capTarget = account }
            ) {
                Task {
                    await model.send(.init(
                        type: "set-account-enabled",
                        payload: .init(name: account.name, enabled: !account.enabled)
                    ))
                }
            }
            .contextMenu {
                Button("Rename") { renameTarget = account; renameValue = account.name }.disabled(!account.canManageLocally)
                Button("Delete", role: .destructive) { deleteTarget = account }
                    .disabled(!account.canManageLocally || account.runtime == true || account.inFlight > 0)
            }
        }
        .navigationTitle("Accounts")
        .searchable(text: $searchText, prompt: "Search name, provider, or status")
        .overlay {
            if accounts.isEmpty && (!searchTerms.isEmpty || location != .all) {
                ContentUnavailableView {
                    Label("No matching accounts", systemImage: "magnifyingglass")
                } actions: {
                    Button("Clear filters") {
                        searchText = ""
                        location = .all
                    }
                }
            }
        }
        .toolbar {
            Picker("Account location", selection: $location) {
                ForEach(Location.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.menu)
            Button("Sync accounts") { Task { await model.send(.init(type: "sync-accounts")) } }
        }
        .sheet(item: $renameTarget) { account in
            VStack(alignment: .leading, spacing: 16) {
                Text("Rename account").font(.title2.bold())
                TextField("Account name", text: $renameValue)
                HStack {
                    Spacer()
                    Button("Cancel") { renameTarget = nil }
                    Button("Rename") {
                        Task {
                            await model.send(.init(type: "rename-account", payload: .init(name: account.name, newName: renameValue)))
                        }
                        renameTarget = nil
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(renameValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(24)
            .frame(width: 420)
        }
        .sheet(item: $capTarget) { account in
            UsageCapEditor(account: account) { cap in
                Task {
                    await model.send(.init(
                        type: "set-account-cap",
                        payload: .init(name: account.name, capUtilization: cap)
                    ))
                }
                capTarget = nil
            }
        }
        .confirmationDialog(
            "Delete \(deleteTarget?.name ?? "account")?",
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible
        ) {
            if let account = deleteTarget {
                Button("Delete", role: .destructive) {
                    Task { await model.send(.init(type: "delete-account", payload: .init(name: account.name))) }
                    deleteTarget = nil
                }
            }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("This removes the account from alPool configuration. Provider secrets in GCP are left alone.")
        }
    }
}

private struct UsageCapEditor: View {
    let account: AccountStatus
    let onSave: (Double?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var enabled: Bool
    @State private var percent: Int

    init(account: AccountStatus, onSave: @escaping (Double?) -> Void) {
        self.account = account
        self.onSave = onSave
        let existing = account.capUtilization
        _enabled = State(initialValue: existing != nil)
        _percent = State(initialValue: max(1, min(99, Int((existing ?? 0.50) * 100))))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Usage cap").font(.title2.bold())
            Text(account.name).foregroundStyle(.secondary)

            Toggle("Reserve capacity on this account", isOn: $enabled)
            if enabled {
                Stepper("Stop routing at \(percent)%", value: $percent, in: 1...99)
                ProgressView(value: Double(percent), total: 100)
            }
            Text(enabled
                 ? "alPool stops placing new requests on this account when either its 5-hour or weekly usage reaches \(percent)%."
                 : "No account-specific cap. Normal routing thresholds apply.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") { onSave(enabled ? Double(percent) / 100 : nil) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}

private struct RoutingView: View {
    @EnvironmentObject private var model: AppModel
    let snapshot: ControlSnapshot
    private let modes = [
        RoutingModeOption(id: "balance", label: "Balance all", detail: "Score every request across Claude, GLM and Kimi."),
        RoutingModeOption(id: "prefer-claude", label: "Prefer Claude", detail: "Claude first; providers handle overflow."),
        RoutingModeOption(id: "prefer-zai", label: "Prefer GLM", detail: "GLM first; Claude and Kimi handle overflow."),
        RoutingModeOption(id: "prefer-kimi", label: "Prefer Kimi", detail: "Kimi first; Claude and GLM handle overflow."),
        RoutingModeOption(id: "sticky", label: "One account per session", detail: "Keep each session on its starting account."),
    ]

    var body: some View {
        Form {
            ClientRouteSection(snapshot: snapshot)
            Section("Routing mode") {
                ForEach(modes) { mode in
                    Button {
                        Task { await model.send(.init(type: "set-routing-mode", payload: .init(mode: mode.id))) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(mode.label).foregroundStyle(.primary)
                                Text(mode.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if snapshot.routingMode == mode.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 4)
                }
            }

            Section("Manual Claude preference") {
                Picker("Preferred account", selection: Binding(
                    get: { snapshot.routing.preferredAccount ?? "" },
                    set: { value in Task { await model.send(.init(type: "set-preferred-account", payload: .init(name: value.isEmpty ? nil : value))) } }
                )) {
                    Text("Automatic").tag("")
                    ForEach(snapshot.accounts.filter { $0.type != "provider" && $0.enabled && $0.canManageLocally }) { account in
                        Text(account.name).tag(account.name)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Routing")
    }
}

private struct UpdatesView: View {
    @EnvironmentObject private var model: AppModel
    let snapshot: ControlSnapshot

    var body: some View {
        Form {
            Section("Backend") {
                LabeledContent("Running", value: (snapshot.runningVersion ?? snapshot.version?.current).map { "v\($0)" } ?? "Unknown")
                LabeledContent("Latest on GitHub", value: snapshot.version?.latest ?? "Unknown")
                Toggle("Install and apply backend updates automatically", isOn: Binding(
                    get: { snapshot.control.automaticUpdates },
                    set: { enabled in Task { await model.send(.init(type: "set-automatic-updates", payload: .init(enabled: enabled))) } }
                ))
                Button("Check and apply now") { Task { await model.send(.init(type: "check-update")) } }
            }
            Section("Update status") {
                LabeledContent("Status") {
                    Label(selfUpdateLabel, systemImage: selfUpdateSymbol)
                        .foregroundStyle(selfUpdateColor)
                }
                if let checkedAt = snapshot.selfUpdate?.checkedAt {
                    LabeledContent("Last checked", value: ActivityTimeFormatter.shortDateTime(checkedAt))
                }
                if let updatedAt = snapshot.selfUpdate?.updatedAt {
                    LabeledContent("Last updated", value: lastUpdatedLabel(updatedAt))
                }
                if snapshot.selfUpdate?.state == "failed" {
                    Text(snapshot.selfUpdate?.error ?? "The update failed. The running version is still active.")
                        .foregroundStyle(.red)
                } else if let lastFailedAt = snapshot.selfUpdate?.lastFailedAt, let lastError = snapshot.selfUpdate?.lastError {
                    Text("Last failure \(ActivityTimeFormatter.shortDateTime(lastFailedAt)) — \(lastError)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section("MaxPool upstream") {
                LabeledContent("Installed", value: versionLabel(snapshot.upstreamSync?.installedVersion ?? snapshot.version?.current))
                LabeledContent("Latest found", value: versionLabel(snapshot.upstreamSync?.availableVersion))
                LabeledContent("Sync status") {
                    Label(upstreamStatusLabel, systemImage: upstreamStatusSymbol)
                        .foregroundStyle(upstreamStatusColor)
                }
                Button("Pull from Max's upstream now") { Task { await model.send(.init(type: "sync-upstream")) } }
                if snapshot.upstreamSync?.state == "failed" {
                    Text(snapshot.upstreamSync?.error ?? "The upstream update failed. The installed version is still active.")
                        .foregroundStyle(.red)
                }
            }
            Section {
                Text("The native app is only the IO layer. Backend updates do not replace or rewrite the SwiftUI app.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Updates")
    }

    private func versionLabel(_ version: String?) -> String {
        guard let version, !version.isEmpty else { return "Not checked" }
        return version.hasPrefix("v") ? version : "v\(version)"
    }

    private func lastUpdatedLabel(_ updatedAt: String) -> String {
        guard let revision = snapshot.selfUpdate?.toRevision.map({ String($0.prefix(7)) }) else {
            return ActivityTimeFormatter.shortDateTime(updatedAt)
        }
        return "\(ActivityTimeFormatter.shortDateTime(updatedAt)) · main@\(revision)"
    }

    private var selfUpdateLabel: String {
        switch snapshot.selfUpdate?.state {
        case "up-to-date": "Up to date"
        case "update-available": "Update available"
        case "checking": "Checking"
        case "failed": "Update failed"
        default: "Not checked yet"
        }
    }

    private var selfUpdateSymbol: String {
        switch snapshot.selfUpdate?.state {
        case "up-to-date": "checkmark.circle.fill"
        case "failed": "exclamationmark.triangle.fill"
        case "checking": "arrow.triangle.2.circlepath"
        case "update-available": "arrow.down.circle.fill"
        default: "clock"
        }
    }

    private var selfUpdateColor: Color {
        switch snapshot.selfUpdate?.state {
        case "up-to-date": .green
        case "failed": .red
        case "checking", "update-available": .orange
        default: .secondary
        }
    }

    private var upstreamStatusLabel: String {
        switch snapshot.upstreamSync?.state {
        case "up-to-date": "Up to date"
        case "update-available": "Update found"
        case "checking": "Checking"
        case "failed": "Update failed"
        default: "Not checked"
        }
    }

    private var upstreamStatusSymbol: String {
        switch snapshot.upstreamSync?.state {
        case "up-to-date": "checkmark.circle.fill"
        case "failed": "exclamationmark.triangle.fill"
        case "checking": "arrow.triangle.2.circlepath"
        default: "clock"
        }
    }

    private var upstreamStatusColor: Color {
        switch snapshot.upstreamSync?.state {
        case "up-to-date": .green
        case "failed": .red
        case "checking", "update-available": .orange
        default: .secondary
        }
    }
}

private struct MetricCard<Accessory: View>: View {
    let title: String
    let value: String
    let symbol: String
    /// One line under the number saying what it counts. Every card keeps the
    /// room for it, so the cards in a row come out the same height.
    var detail = ""
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.7)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
            }
            Spacer(minLength: 0)
            accessory()
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

private extension MetricCard where Accessory == EmptyView {
    init(title: String, value: String, symbol: String, detail: String = "") {
        self.init(title: title, value: value, symbol: symbol, detail: detail) { EmptyView() }
    }
}

private struct AccountCard: View {
    let account: AccountStatus
    var density = OverviewAccountDensity.detailed
    var hidesRoutineStatus = false
    var showsControls = false
    var canSetCap = false
    var capAction: (() -> Void)?
    var toggle: (() -> Void)?

    private var visibleStatus: String? {
        let status = account.displayStatus
        return hidesRoutineStatus && status == "Active" ? nil : status
    }

    var body: some View {
        VStack(alignment: .leading, spacing: density == .compact ? 7 : 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(account.name).font(.headline)
                    Text("·").foregroundStyle(.tertiary)
                    Text(account.providerLabel).font(.caption).foregroundStyle(.secondary)
                    Label(account.locationLabel, systemImage: account.remote == true ? "cloud" : "desktopcomputer")
                        .font(.caption2).foregroundStyle(.secondary)
                    if let visibleStatus {
                        Text("·").foregroundStyle(.tertiary)
                        Text(visibleStatus)
                            .font(.caption)
                            .foregroundStyle(account.needsLogin ? Color.red : Color.secondary)
                    }
                }
                .lineLimit(1)
                Spacer()
                if account.inFlight > 0 {
                    Label("Serving \(account.inFlight)", systemImage: "waveform")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.green.opacity(0.14), in: Capsule())
                        .accessibilityLabel("\(account.inFlight) requests in flight")
                }
                if showsControls, canSetCap, let capAction {
                    Button(capLabel, action: capAction)
                }
                if showsControls, let toggle {
                    Button(account.enabled ? "Disable" : "Enable", action: toggle)
                        .disabled(!account.canManageLocally)
                }
            }
            QuotaRow(label: "5 hour", value: account.quota?.sessionUsage, reset: account.quota?.sessionReset)
            QuotaRow(
                label: "Weekly",
                value: account.quota?.weeklyUsage,
                reset: account.quota?.weeklyReset,
                empty: account.quota == nil ? "Served by the cloud copy" : (account.quota?.weeklyAbsent == true ? "No weekly limit" : "Waiting for quota")
            )
            if density == .detailed {
                AccountInsights(account: account)
                HStack {
                    Text("\(account.usage.totalRequests) requests")
                    Text("·")
                    Text("\(account.usage.totalInputTokens + account.usage.totalOutputTokens) tokens")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(density == .compact ? 12 : 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(account.inFlight > 0 ? Color.green.opacity(0.75) : Color.clear, lineWidth: 1.5)
        }
        .opacity(account.enabled ? 1 : 0.65)
    }

    private var capLabel: String {
        guard let cap = account.capUtilization else { return "Set cap" }
        return "Cap \(Int((cap * 100).rounded()))%"
    }
}

private struct SafetyLegend: View {
    var body: some View {
        HStack(spacing: 10) {
            SafetyLegendItem(label: "Safe <60%", color: .green)
            SafetyLegendItem(label: "Caution 60–84%", color: .orange)
            SafetyLegendItem(label: "Critical ≥85%", color: .red)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Usage safety: safe below 60 percent, caution from 60 to 84 percent, critical at 85 percent or more")
    }
}

private struct SafetyLegendItem: View {
    let label: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
        }
    }
}

private struct QuotaRow: View {
    let label: String
    let value: Double?
    let reset: Double?
    var empty = "Waiting for quota"

    var body: some View {
        HStack {
            Text(label)
                .font(.body.weight(.medium))
                .frame(width: 68, alignment: .leading)
            if let value {
                ProgressView(value: min(max(value, 0), 1))
                    .tint(quotaSafetyColor(value))
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .font(.caption)
                    .monospacedDigit().frame(width: 42, alignment: .trailing)
                Text(resetLabel(reset))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 72, alignment: .trailing)
            } else {
                Text(empty).font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private func resetLabel(_ timestamp: Double?) -> String {
        guard let timestamp else { return "" }
        let remaining = max(0, timestamp / 1000 - Date().timeIntervalSince1970)
        if remaining < 60 { return "\(Int(remaining))s" }
        if remaining < 3600 { return "\(Int(remaining / 60))m" }
        if remaining < 86_400 { return "\(Int(remaining / 3600))h" }
        return "\(Int(remaining / 86_400))d"
    }
}

private func quotaSafetyColor(_ usage: Double) -> Color {
    if usage >= 0.85 { return .red }
    if usage >= 0.60 { return .orange }
    return .green
}

private func routingLabel(_ routing: RoutingInfo) -> String {
    if routing.mode == "preferred", let account = routing.preferredAccount { return "Prefer \(account)" }
    return routing.mode.replacingOccurrences(of: "-", with: " ").capitalized
}

private extension ControlSnapshot {
    var routingMode: String {
        routing.providerMode ?? "balance"
    }
}

private struct RoutingModeOption: Identifiable {
    let id: String
    let label: String
    let detail: String
}
