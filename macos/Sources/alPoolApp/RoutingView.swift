import SwiftUI
import alPoolCore

private struct RoutingModeOption: Identifiable {
    let id: String
    let label: String
    let detail: String
}

private struct PinDurationOption: Identifiable {
    let id: String
    let label: String
}

struct RoutingView: View {
    @EnvironmentObject private var model: AppModel
    let snapshot: ControlSnapshot
    @State private var selectedPinDuration = "4h"
    @State private var showZCodeOrder = false

    private let modes = [
        RoutingModeOption(id: "balance", label: "Balance all", detail: "Score every request across Claude, GLM and Kimi."),
        RoutingModeOption(id: "prefer-claude", label: "Prefer Claude", detail: "Claude first; providers handle overflow."),
        RoutingModeOption(id: "prefer-zai", label: "Prefer GLM", detail: "GLM first; Claude and Kimi handle overflow."),
        RoutingModeOption(id: "prefer-kimi", label: "Prefer Kimi", detail: "Kimi first; Claude and GLM handle overflow."),
        RoutingModeOption(id: "sticky", label: "One account per session", detail: "Keep each session on its starting account."),
    ]

    private let pinDurations = [
        PinDurationOption(id: "1h", label: "1 hour"),
        PinDurationOption(id: "4h", label: "4 hours"),
        PinDurationOption(id: "today", label: "Rest of today"),
        PinDurationOption(id: "tomorrow", label: "Until tomorrow (04:00)"),
        PinDurationOption(id: "forever", label: "No limit"),
    ]

    private let moveRows = ["claude", "zai", "kimi", "codex"]
    private let cellValues = ["never", "when-out", "anytime"]

    private var settings: RoutingSettingsInfo? { snapshot.routingSettings }
    private var isCustomTable: Bool { settings?.mode?.value == "custom" }
    private var activePresetId: String { snapshot.routing.providerMode ?? "balance" }
    private var accountOrder: AccountOrderInfo { settings?.accountOrder?.value ?? .defaultOrder }
    private var accountOrderSource: String { settings?.accountOrder?.source ?? "default" }
    private var moveTableCells: [String: [String: String]]? { settings?.moveTable?.value.cells }
    private var moveTableSource: String { settings?.moveTable?.source ?? "default" }

    var body: some View {
        Form {
            ClientRouteSection(snapshot: snapshot)

            if let notices = snapshot.unusedCapacityNotices, !notices.isEmpty {
                Section("Idle providers holding chats back") {
                    ForEach(Array(notices.enumerated()), id: \.offset) { _, notice in
                        Label(notice, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }

            routingModeSection
            moveTableSection
            accountOrderSection
            manualPinSection
        }
        .formStyle(.grouped)
        .navigationTitle("Routing")
    }

    // MARK: - Routing mode

    private var routingModeSection: some View {
        Section {
            if isCustomTable {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Custom move-over table").fontWeight(.semibold)
                            sourceBadge("local")
                        }
                        if let from = settings?.moveTable?.value.from,
                           let origin = modes.first(where: { $0.id == from }) {
                            Text("Started from \(origin.label). Choosing a preset below replaces your custom edits.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Restore") {
                        Task { await model.send(.init(type: "restore-move-table")) }
                    }
                    .disabled(model.commandInFlight)
                }
                .padding(.vertical, 2)
            }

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
                        if !isCustomTable && activePresetId == mode.id {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 4)
            }
        } header: {
            HStack(spacing: 6) {
                Text("Routing mode")
                if let source = settings?.mode?.source {
                    sourceBadge(source)
                }
            }
        }
    }

    // MARK: - Effective move-over table

    private var moveTableSection: some View {
        Section {
            if let cells = moveTableCells {
                VStack(alignment: .leading, spacing: 8) {
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                        GridRow {
                            Text("From \\ To")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 72, alignment: .leading)
                            ForEach(moveRows, id: \.self) { to in
                                Text(providerName(to))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 88, alignment: .leading)
                            }
                        }
                        Divider()
                        ForEach(moveRows, id: \.self) { from in
                            GridRow {
                                Text(providerName(from))
                                    .font(.callout.weight(.medium))
                                    .frame(width: 72, alignment: .leading)
                                ForEach(moveRows, id: \.self) { to in
                                    if from == to {
                                        Text("—")
                                            .foregroundStyle(.tertiary)
                                            .frame(minWidth: 88, alignment: .leading)
                                    } else {
                                        let current = cells[from]?[to] ?? "never"
                                        moveCellMenu(from: from, to: to, current: current)
                                    }
                                }
                            }
                        }
                    }

                    Text("Never waits for its own provider · When out moves once its own provider cannot serve · Anytime shares one tier.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let pools = snapshot.pools?.filter({ $0.routingSettings?.mode?.value == "custom" }), !pools.isEmpty {
                        ForEach(pools) { pool in
                            Label("\(pool.name) cloud uses its own custom move-over table for cloud accounts.", systemImage: "cloud")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)
            } else {
                Text("Move-over rules are not reported by this backend.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            HStack(spacing: 6) {
                Text("Where a chat may move")
                sourceBadge(moveTableSource)
            }
        }
    }

    private func moveCellMenu(from: String, to: String, current: String) -> some View {
        Menu {
            ForEach(cellValues, id: \.self) { option in
                Button {
                    guard option != current else { return }
                    Task {
                        await model.send(.init(
                            type: "set-move-table-cell",
                            payload: .init(from: from, to: to, value: option)
                        ))
                    }
                } label: {
                    if option == current {
                        Label(cellLabel(option), systemImage: "checkmark")
                    } else {
                        Text(cellLabel(option))
                    }
                }
            }
        } label: {
            Text(cellLabel(current))
                .font(.callout)
                .foregroundStyle(cellColor(current))
                .frame(minWidth: 82, alignment: .leading)
        }
        .menuStyle(.borderlessButton)
        .disabled(model.commandInFlight || snapshot.control.capabilities.setMoveTable == false)
        .frame(minWidth: 88, alignment: .leading)
    }

    // MARK: - Account order

    private var accountOrderSection: some View {
        Section {
            Picker("Placement priority", selection: Binding(
                get: { accountOrder.first },
                set: { nextFirst in
                    guard nextFirst != accountOrder.first else { return }
                    sendAccountOrder(accountOrder.withFirst(nextFirst))
                }
            )) {
                Text("Local accounts, then cloud").tag("local")
                Text("Cloud accounts, then local").tag("cloud")
                Text("Local and cloud together").tag("any")
            }
            .disabled(model.commandInFlight || snapshot.control.capabilities.setAccountOrder == false)

            VStack(alignment: .leading, spacing: 6) {
                Text("Provider order (Claude Code & default clients)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(Array(accountOrder.providers.enumerated()), id: \.element) { index, provider in
                    providerOrderRow(index: index, provider: provider, count: accountOrder.providers.count, forZCode: false)
                }
            }
            .padding(.vertical, 4)

            if let note = modeOverOrderNote(activePresetId) {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            DisclosureGroup("Z Code provider order", isExpanded: $showZCodeOrder) {
                VStack(alignment: .leading, spacing: 6) {
                    let zcodeList = accountOrder.effectiveZCodeProviders
                    ForEach(Array(zcodeList.enumerated()), id: \.element) { index, provider in
                        providerOrderRow(index: index, provider: provider, count: zcodeList.count, forZCode: true)
                    }
                    Text("Codex always uses ChatGPT accounts. Z Code defaults to GLM first with Claude last.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 6)
            }

            if accountOrderSource != "default" {
                Button("Reset account order to default") {
                    Task { await model.send(.init(type: "set-account-order", payload: .init(reset: true))) }
                }
                .disabled(model.commandInFlight)
            }
        } header: {
            HStack(spacing: 6) {
                Text("Account order")
                sourceBadge(accountOrderSource)
            }
        }
    }

    private func providerOrderRow(index: Int, provider: String, count: Int, forZCode: Bool) -> some View {
        HStack {
            Text("\(index + 1).")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 20, alignment: .trailing)
            Text(providerName(provider))
                .fontWeight(.medium)
            Spacer()
            Button {
                sendAccountOrder(accountOrder.movingProvider(at: index, by: -1, forZCode: forZCode))
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.borderless)
            .disabled(index == 0 || model.commandInFlight)
            .help("Move up")

            Button {
                sendAccountOrder(accountOrder.movingProvider(at: index, by: 1, forZCode: forZCode))
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .disabled(index >= count - 1 || model.commandInFlight)
            .help("Move down")
        }
        .padding(.vertical, 2)
    }

    private func sendAccountOrder(_ order: AccountOrderInfo) {
        Task {
            await model.send(.init(
                type: "set-account-order",
                payload: .init(first: order.first, providers: order.providers, zcode: order.zcode)
            ))
        }
    }

    // MARK: - Timed manual Claude pin

    private var manualPinSection: some View {
        let currentPin = snapshot.routing.mode == "preferred" ? snapshot.routing.preferredAccount : nil
        return Section("Manual Claude preference") {
            Picker("Preferred account", selection: Binding(
                get: { currentPin ?? "" },
                set: { value in
                    if value.isEmpty {
                        Task { await model.send(.init(type: "set-preferred-account", payload: .init(name: nil))) }
                    } else {
                        Task {
                            await model.send(.init(
                                type: "set-preferred-account",
                                payload: .init(name: value, durationId: selectedPinDuration)
                            ))
                        }
                    }
                }
            )) {
                Text("Automatic").tag("")
                ForEach(snapshot.accounts.filter { $0.type != "provider" && $0.enabled && $0.canManageLocally }) { account in
                    Text(account.name).tag(account.name)
                }
            }
            .disabled(model.commandInFlight)

            Picker("Pin duration", selection: $selectedPinDuration) {
                ForEach(pinDurations) { option in
                    Text(option.label).tag(option.id)
                }
            }
            .onChange(of: selectedPinDuration) { _, newDuration in
                if let pinned = currentPin {
                    Task {
                        await model.send(.init(
                            type: "set-preferred-account",
                            payload: .init(name: pinned, durationId: newDuration)
                        ))
                    }
                }
            }
            .disabled(model.commandInFlight)

            if let pinned = currentPin {
                HStack {
                    Label(pinStatusText(account: pinned, expiresAt: snapshot.routing.pinExpiresAt), systemImage: "pin.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Unpin") {
                        Task { await model.send(.init(type: "set-preferred-account", payload: .init(name: nil))) }
                    }
                    .disabled(model.commandInFlight)
                }
            }
        }
    }

    // MARK: - Helpers

    private func sourceBadge(_ source: String) -> some View {
        Text(source)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(source == "local" ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.14), in: Capsule())
            .foregroundStyle(source == "local" ? Color.accentColor : Color.secondary)
    }

    private func providerName(_ key: String) -> String {
        switch key {
        case "claude": "Claude"
        case "zai": "GLM"
        case "kimi": "Kimi"
        case "codex": "ChatGPT"
        default: key.capitalized
        }
    }

    private func cellLabel(_ value: String) -> String {
        switch value {
        case "never": "Never"
        case "when-out": "When out"
        case "anytime": "Anytime"
        default: value
        }
    }

    private func cellColor(_ value: String) -> Color {
        switch value {
        case "never": .orange
        case "anytime": .accentColor
        default: .primary
        }
    }

    private func modeOverOrderNote(_ mode: String) -> String? {
        switch mode {
        case "balance": "Balance all scores providers evenly; only placement priority applies here (Z Code keeps its own list)."
        case "prefer-claude": "Prefer Claude puts Claude first, then follows this list."
        case "prefer-zai": "Prefer GLM puts GLM first, then follows this list."
        case "prefer-kimi": "Prefer Kimi puts Kimi first, then follows this list."
        default: nil
        }
    }

    private func pinStatusText(account: String, expiresAt: Double?) -> String {
        guard let expiresAt else {
            return "Pinned to \(account) · no end set"
        }
        let endDate = Date(timeIntervalSince1970: expiresAt / 1_000)
        let remainingSec = max(0, endDate.timeIntervalSinceNow)
        let clock = endDate.formatted(date: .omitted, time: .shortened)
        let remText: String
        if remainingSec < 60 {
            remText = "<1m left"
        } else {
            let mins = Int(remainingSec / 60)
            remText = mins >= 60 ? "\(mins / 60)h \(mins % 60)m left" : "\(mins)m left"
        }
        return "Pinned to \(account) · ends \(clock) (\(remText))"
    }
}
