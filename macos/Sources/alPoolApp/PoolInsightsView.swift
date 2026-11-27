import SwiftUI
import alPoolCore

struct AccountInsights: View {
    let account: AccountStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let guardedBy = account.poolBenchedBy {
                Label("Handled by \(guardedBy) in the cloud; the local copy does not route.", systemImage: "cloud")
                    .foregroundStyle(.secondary)
            }
            if account.resetCards != nil {
                let cards = account.availableWeeklyCards
                HStack(spacing: 6) {
                    Label("\(cards.count) weekly reset card\(cards.count == 1 ? "" : "s")", systemImage: "arrow.counterclockwise.circle")
                    if let expiry = cards.compactMap(\.expiresAt).min() {
                        Text("· Expires \(Date(timeIntervalSince1970: expiry / 1000).formatted(date: .abbreviated, time: .omitted))")
                    }
                }
                .foregroundStyle(.secondary)
            }
            if account.outsideUsage?.outside == true {
                Label("Outside usage detected · reset cards are held", systemImage: "exclamationmark.shield.fill")
                    .foregroundStyle(.orange)
                if let vendor = account.outsideUsage?.zaiCalls, let pool = account.outsideUsage?.poolCalls {
                    Text("Provider counted \(vendor) calls; this pool sent \(pool) in the compared window.")
                        .foregroundStyle(.secondary)
                }
            }
            if account.outsideUsage?.stale == true {
                Text("Outside-usage reading is stale; the backend will check again.").foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }
}

struct PeopleView: View {
    let snapshot: ControlSnapshot
    @State private var period = "d7"
    @State private var sortOrder = [KeyPathComparator(\PersonRow.tokens, order: .reverse)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Picker("Usage window", selection: $period) {
                    Text("24 hours").tag("h24")
                    Text("7 days").tag("d7")
                    Text("30 days").tag("d30")
                }.pickerStyle(.segmented).labelsHidden()

                peopleTable("Local pool", people: snapshot.callerWindows ?? [:])
                ForEach(snapshot.pools ?? []) { pool in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(pool.name).font(.headline)
                            Label(pool.ok ? "Connected" : "Unavailable", systemImage: pool.ok ? "cloud.fill" : "cloud.slash")
                                .font(.caption)
                                .foregroundStyle(pool.ok ? Color.secondary : Color.orange)
                        }
                        if let message = pool.lastError, !pool.ok {
                            Text(message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    peopleTable("\(pool.name) · People", people: pool.callerWindows ?? [:])
                }
                Text("Usage is shown separately for each pool to avoid counting forwarded requests twice. Named callers appear when client identities are configured. Tokens per request is the average tokens one request uses; lower is more efficient. Click a column header to sort.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle("People")
    }

    @ViewBuilder private func peopleTable(_ title: String, people: [String: PersonWindows]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if people.isEmpty {
                Text("No named callers yet").foregroundStyle(.secondary)
            } else {
                let rows = people.map { PersonRow(name: $0.key, windows: $0.value, period: period) }
                    .sorted(using: sortOrder)
                Table(rows, sortOrder: $sortOrder) {
                    TableColumn("Person", value: \.name) { row in
                        Label(row.name, systemImage: "person.circle")
                    }
                    TableColumn("Requests", value: \.requests) { row in
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(row.requests.formatted())
                            if let delta = row.requestDelta {
                                Text("\(delta >= 0 ? "+" : "")\(delta.formatted()) vs previous")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    TableColumn("Tokens", value: \.tokens) { row in
                        Text(compactTokens(row.tokens))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    TableColumn("Tokens per request", value: \.tokensPerRequestSort) { row in
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(row.tokensPerRequest.map { compactTokens(Int($0.rounded())) } ?? "—")
                            if let change = row.efficiencyChange {
                                Text("\(change >= 0 ? "+" : "")\(change)% vs previous")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .monospacedDigit()
                .frame(height: CGFloat(rows.count) * 44 + 32)
            }
        }
    }

    private func compactTokens(_ value: Int) -> String {
        if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fK", Double(value) / 1_000) }
        return "\(value)"
    }
}

struct PersonRow: Identifiable {
    let name: String
    let requests: Int
    let tokens: Int
    let requestDelta: Int?
    let tokensPerRequest: Double?
    /// Percent change in tokens per request vs the previous period.
    let efficiencyChange: Int?

    var id: String { name }
    /// People with no requests sort after everyone with a figure.
    var tokensPerRequestSort: Double { tokensPerRequest ?? .greatestFiniteMagnitude }

    init(name: String, windows: PersonWindows, period: String) {
        let current: PersonCount?
        let previous: PersonCount?
        switch period {
        case "h24": current = windows.h24; previous = windows.h24p
        case "d30": current = windows.d30; previous = windows.d30p
        default: current = windows.d7; previous = windows.d7p
        }
        self.name = name
        requests = current?.req ?? 0
        tokens = current?.tok ?? 0
        requestDelta = previous.map { (current?.req ?? 0) - $0.req }
        tokensPerRequest = Self.perRequest(current)
        if let now = tokensPerRequest, let before = Self.perRequest(previous), before > 0 {
            efficiencyChange = Int(((now - before) / before * 100).rounded())
        } else {
            efficiencyChange = nil
        }
    }

    private static func perRequest(_ count: PersonCount?) -> Double? {
        guard let count, count.req > 0 else { return nil }
        return Double(count.tok) / Double(count.req)
    }
}

struct ClientRouteSection: View {
    @EnvironmentObject var model: AppModel
    let snapshot: ControlSnapshot
    @State private var confirmDirect = false

    var body: some View {
        Section("Claude Code connection") {
            let gate = snapshot.clientRouting?.gateAvailable == true
            let direct = gate && snapshot.clientRouting?.mode == "direct"
            LabeledContent("Route", value: direct ? "Direct to Anthropic" : "alPool proxy")
            if gate {
                Text("Applies to Claude Code sessions using rc-gate. Changes take effect on their next request.")
                    .font(.caption).foregroundStyle(.secondary)
                Button(direct ? "Use alPool" : "Bypass pool") {
                    if direct { Task { await model.send(.init(type: "set-client-route", payload: .init(mode: "pool"))) } }
                    else { confirmDirect = true }
                }.disabled(model.commandInFlight || snapshot.control.capabilities.setClientRoute != true)
            } else {
                Text("Connected clients use the local alPool proxy. Live pool/direct switching requires rc-gate.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .confirmationDialog("Bypass alPool?", isPresented: $confirmDirect, titleVisibility: .visible) {
            Button("Route directly to Anthropic") {
                Task { await model.send(.init(type: "set-client-route", payload: .init(mode: "direct"))) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("rc-gate sessions will stop using the pooled GLM keys. Direct requests need valid Anthropic credentials. Sessions pointing straight at the local proxy remain on alPool.")
        }
    }
}
