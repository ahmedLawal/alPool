import SwiftUI
import alPoolCore

struct TeamPoolHealthView: View {
    let pools: [PoolInfo]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Team pool health").font(.headline)
            ForEach(pools) { pool in
                let down = pool.health?.probeDown == true || pool.lastError != nil
                let degraded = (pool.health?.missedProbes ?? 0) > 0 || (pool.health?.failedStatusPolls ?? 0) > 0
                let label = down ? "Unavailable" : !pool.ok ? "Connecting" : degraded ? "Degraded" : "Connected"
                HStack(alignment: .top, spacing: 14) {
                    Label(pool.name, systemImage: down ? "cloud.slash" : "cloud")
                        .fontWeight(.semibold)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(label).fontWeight(.semibold)
                            .foregroundStyle(down || degraded ? Color.orange : Color.secondary)
                        if let reason = reason(pool) {
                            Text(reason).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        if let lastStatus = pool.health?.lastStatusAt {
                            Text("Last status \(dateLabel(lastStatus))")
                        }
                        if let lastProbe = pool.health?.lastProbeAt {
                            Text("Last probe reply \(dateLabel(lastProbe))")
                        }
                        if let downSince = pool.health?.downSince, down {
                            Text("Down since \(dateLabel(downSince))")
                        }
                    }
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
                .font(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func reason(_ pool: PoolInfo) -> String? {
        if pool.health?.probeDown == true {
            return "Health probes timed out. Cloud accounts are paused for new requests."
        }
        if let error = pool.lastError { return "Status check failed: \(error)" }
        if !pool.ok { return "Waiting for the first successful status check." }
        if let misses = pool.health?.missedProbes, misses > 0 {
            return "\(misses) unanswered health \(misses == 1 ? "probe" : "probes") in a row."
        }
        if let failures = pool.health?.failedStatusPolls, failures > 0 {
            return "\(failures) failed status \(failures == 1 ? "check" : "checks") in a row."
        }
        return nil
    }
}

struct OverviewRoutingView: View {
    let snapshot: ControlSnapshot
    let now: Date
    @State private var worker: String?
    @State private var period = "1h"

    private var pool: PoolInfo? { snapshot.pools?.first { $0.name == worker } }

    var body: some View {
        let report = pool == nil ? snapshot.routingDiagnostics : pool?.routingDiagnostics
        let stale = report?.isStale(at: now) == true || pool?.ok == false
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Routing diagnostics").font(.headline)
                Spacer()
                if let pools = snapshot.pools, !pools.isEmpty {
                    Picker("Worker", selection: Binding(
                        get: { pool?.name },
                        set: { worker = $0 }
                    )) {
                        Text("This Mac").tag(nil as String?)
                        ForEach(pools) { pool in
                            Text(pool.name).tag(Optional(pool.name))
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Picker("Time window", selection: $period) {
                    Text("1 hour").tag("1h")
                    Text("24 hours").tag("24h")
                    Text("7 days").tag("7d")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 225)
            }

            if let report {
                if stale {
                    Label(report.asOf.map { "Last report \(dateLabel($0)) · may be stale" } ?? "Report freshness unavailable",
                          systemImage: "clock.badge.exclamationmark")
                        .foregroundStyle(.orange)
                } else if let recent = report.recent {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text(headroom(recent.state)).fontWeight(.semibold)
                                .foregroundStyle(["tight", "short"].contains(recent.state) ? Color.orange : Color.primary)
                            Text(recentSummary(recent))
                                .foregroundStyle(.secondary)
                        }
                        if let split = recentWaitBreakdown(recent) {
                            Text(split)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if let window = report.service?[period] {
                    windowMetrics(window)
                } else {
                    Text("No routing history for this time window.").foregroundStyle(.secondary)
                }
                if let resets = report.quotaResets, !resets.isEmpty {
                    DisclosureGroup("Unused quota at last measured reset") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(resets.enumerated()), id: \.offset) { _, reset in
                                HStack {
                                    Text(reset.name).lineLimit(1)
                                    Spacer()
                                    Text(reset.window == "wk" ? "Weekly" : "5 hour")
                                    Text(dateLabel(reset.resetAt))
                                    Text(reset.unusedFraction.formatted(.percent.precision(.fractionLength(0))))
                                        .frame(minWidth: 42, alignment: .trailing)
                                }
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            }
                        }
                        .padding(.top, 6)
                    }
                }
            } else {
                Text("This worker hasn’t reported routing diagnostics.").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func headroom(_ state: String) -> String {
        switch state {
        case "ok": "Keeping up"
        case "tight": "Getting tight"
        case "short": "Short of capacity"
        default: "Little traffic"
        }
    }

    private func recentSummary(_ recent: RecentRouting) -> String {
        let coverage = ActivityTimeFormatter.durationLabel(recent.observedMs)
        let oldest = recent.pending > 0 ? " (oldest \(ActivityTimeFormatter.durationLabel(recent.oldestWaitMs)))" : ""
        return "\(recent.pending.formatted()) waiting now\(oldest) · \(recent.queuedRequests.formatted()) of \(recent.requests.formatted()) queued and \(recent.capacityDenied.formatted()) denied in \(coverage)"
    }

    private func recentWaitBreakdown(_ recent: RecentRouting) -> String? {
        guard recent.waitReasons == true else { return nil }
        var sections: [String] = []
        if recent.pending > 0 {
            var waitingNow: [String] = []
            if let sticky = recent.stickyPending, sticky > 0 { waitingNow.append("\(sticky.formatted()) own account") }
            if let cap = recent.capacityPending, cap > 0 { waitingNow.append("\(cap.formatted()) capacity") }
            if let net = recent.networkPending, net > 0 { waitingNow.append("\(net.formatted()) network") }
            if !waitingNow.isEmpty { sections.append("Waiting now: " + waitingNow.joined(separator: " · ")) }
        }
        if recent.queuedRequests > 0 {
            let sticky = recent.stickyWaited ?? 0
            let cap = recent.capacityWaited ?? 0
            let net = recent.networkWaited ?? 0
            if sticky > 0 || cap > 0 || net > 0 {
                var parts = ["\(sticky.formatted()) own account", "\(cap.formatted()) capacity"]
                if net > 0 { parts.append("\(net.formatted()) network") }
                sections.append("Recent waits: " + parts.joined(separator: " · "))
            }
        }
        return sections.isEmpty ? nil : sections.joined(separator: "  |  ")
    }

    private func windowMetrics(_ window: RoutingWindow) -> some View {
        let wait = window.queuedRequests.map { $0 > 0 } == true ? window.queuedWaitP95Ms : nil
        return VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 133), alignment: .leading)], alignment: .leading, spacing: 8) {
                metric("Timely completions", value: "\(count(window.timelyCompleted)) / \(count(window.requests))")
                metric("Queued requests", value: count(window.queuedRequests))
                metric("95th percentile queue wait", value: wait.map { "≤ " + ActivityTimeFormatter.durationLabel($0) } ?? "—")
                metric("Capacity denials", value: count(window.capacityDenied))
            }
            if let queued = window.queuedRequests, queued > 0,
               window.stickyWaited != nil || window.capacityWaited != nil || window.networkWaited != nil {
                let sticky = window.stickyWaited ?? 0
                let cap = window.capacityWaited ?? 0
                let net = window.networkWaited ?? 0
                let capLongest = (cap > 0 ? window.capacityLongestMs : nil)
                    .map { " (longest capacity wait \(ActivityTimeFormatter.durationLabel($0)))" } ?? ""
                Text("Wait causes: \(sticky.formatted()) own account · \(cap.formatted()) capacity · \(net.formatted()) network\(capLongest)")
                    .foregroundStyle(.secondary)
            }
            if let target = window.waitTargetMs {
                Text("Timely means completed with no more than \(ActivityTimeFormatter.durationLabel(target)) of router wait.")
                    .foregroundStyle(.secondary)
            }
            if let denied = window.capacityDenied, denied > 0 {
                Text("Denials: \(count(window.weeklyDenied)) weekly · \(count(window.sessionDenied)) session · \(count(window.concurrencyDenied)) concurrency · \(count(window.unclassifiedDenied)) other")
                    .foregroundStyle(.secondary)
            }
            if window.completeCoverage == false {
                Text("Partial history for this time window.").foregroundStyle(.secondary)
            }
        }
    }

    private func count(_ value: Int?) -> String { value?.formatted() ?? "—" }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
        }
    }
}

private func dateLabel(_ milliseconds: Double) -> String {
    Date(timeIntervalSince1970: milliseconds / 1_000).formatted(date: .abbreviated, time: .standard)
}
