import Foundation
import Testing
@testable import alPoolCore

struct RoutingSettingsTests {
    @Test func decodesRoutingSettingsMoveTableAccountOrderWaitReasonsAndTimedPin() throws {
        let json = """
        {
          "routing": {
            "mode": "preferred",
            "preferredAccount": "claude-1",
            "pinExpiresAt": 2000014400000,
            "providerMode": "sticky",
            "crossProviderFallbackPolicy": "never"
          },
          "routingSettings": {
            "version": 1,
            "mode": { "value": "custom", "source": "local" },
            "moveTable": {
              "value": {
                "version": 1,
                "from": "sticky",
                "cells": {
                  "claude": { "zai": "never", "kimi": "when-out", "codex": "when-out" },
                  "zai": { "claude": "anytime", "kimi": "never", "codex": "when-out" },
                  "kimi": { "claude": "anytime", "zai": "never", "codex": "when-out" },
                  "codex": { "claude": "anytime", "zai": "never", "kimi": "never" }
                }
              },
              "source": "local"
            },
            "accountOrder": {
              "value": { "version": 1, "first": "cloud", "providers": ["zai", "claude", "codex", "kimi"] },
              "source": "local"
            },
            "pausePoint": { "value": 0.9, "source": "default" }
          },
          "unusedCapacityNotices": ["Claude → GLM is Never: 2 GLM idle, 3 waiting."],
          "routingDiagnostics": {
            "asOf": 2000000000000,
            "recent": {
              "state": "tight",
              "waitReasons": true,
              "requests": 20,
              "queuedRequests": 6,
              "stickyWaited": 4,
              "stickyPending": 2,
              "capacityWaited": 2,
              "capacityPending": 1,
              "networkWaited": 0,
              "networkPending": 0,
              "capacityDenied": 1,
              "pending": 3,
              "oldestWaitMs": 5000,
              "observedMs": 900000
            },
            "service": {
              "1h": {
                "requests": 100,
                "timelyCompleted": 92,
                "queuedRequests": 8,
                "stickyWaited": 5,
                "capacityWaited": 3,
                "networkWaited": 0,
                "capacityLongestMs": 12000
              }
            }
          },
          "pools": [
            {
              "name": "team",
              "ok": true,
              "lastError": null,
              "routingSettings": {
                "mode": { "value": "custom", "source": "local" },
                "moveTable": {
                  "source": "local",
                  "from": "sticky",
                  "cells": {
                    "claude": { "zai": "never", "kimi": "never", "codex": "when-out" }
                  }
                }
              }
            }
          ],
          "accounts": [],
          "scheduler": { "mode": "adaptive-least-loaded", "globalInFlight": 0, "admissionPaused": false },
          "control": {
            "generatedAt": "2026-12-28T12:00:00Z",
            "backendPid": 13498,
            "automaticUpdates": true,
            "capabilities": {
              "setRoutingMode": true,
              "setAccountOrder": true,
              "setMoveTable": true,
              "preferAccount": true,
              "manageAccounts": true,
              "addAccounts": false,
              "syncAccounts": true,
              "manageUpdates": true,
              "restart": true,
              "stop": true
            }
          }
        }
        """

        let snap = try JSONDecoder().decode(ControlSnapshot.self, from: Data(json.utf8))
        #expect(snap.routing.pinExpiresAt == 2_000_014_400_000)
        #expect(snap.routingSettings?.mode?.value == "custom")
        #expect(snap.routingSettings?.moveTable?.value.cells["claude"]?["zai"] == "never")
        #expect(snap.routingSettings?.accountOrder?.value.first == "cloud")
        #expect(snap.routingSettings?.accountOrder?.value.providers == ["zai", "claude", "codex", "kimi"])
        #expect(snap.unusedCapacityNotices == ["Claude → GLM is Never: 2 GLM idle, 3 waiting."])
        #expect(snap.routingDiagnostics?.recent?.waitReasons == true)
        #expect(snap.routingDiagnostics?.recent?.stickyWaited == 4)
        #expect(snap.routingDiagnostics?.recent?.capacityPending == 1)
        #expect(snap.routingDiagnostics?.service?["1h"]?.stickyWaited == 5)
        #expect(snap.routingDiagnostics?.service?["1h"]?.capacityWaited == 3)
        #expect(snap.pools?.first?.routingSettings?.mode?.value == "custom")
        #expect(snap.pools?.first?.routingSettings?.moveTable?.cells["claude"]?["zai"] == "never")
    }

    @Test func accountOrderReorderingAndDefaultZCodeList() {
        let base = AccountOrderInfo.defaultOrder
        #expect(base.effectiveZCodeProviders == ["zai", "codex", "kimi", "claude"])

        let movedUp = base.movingProvider(at: 2, by: -1)
        #expect(movedUp.providers == ["claude", "zai", "codex", "kimi"])
        #expect(movedUp.zcode == nil)
        #expect(movedUp.effectiveZCodeProviders == ["zai", "codex", "kimi", "claude"])

        let zcodeMoved = base.movingProvider(at: 3, by: -1, forZCode: true)
        #expect(zcodeMoved.providers == ["claude", "codex", "zai", "kimi"])
        #expect(zcodeMoved.zcode == ["zai", "codex", "claude", "kimi"])
    }

    @Test func controlCommandsEncodeNewRoutingPayloads() throws {
        let orderCmd = ControlCommand(
            type: "set-account-order",
            payload: .init(first: "cloud", providers: ["zai", "claude", "codex", "kimi"])
        )
        let orderObj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(orderCmd)) as? [String: Any]
        #expect(orderObj?["type"] as? String == "set-account-order")
        #expect((orderObj?["payload"] as? [String: Any])?["first"] as? String == "cloud")

        let cellCmd = ControlCommand(
            type: "set-move-table-cell",
            payload: .init(from: "claude", to: "zai", value: "when-out")
        )
        let cellObj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(cellCmd)) as? [String: Any]
        #expect((cellObj?["payload"] as? [String: Any])?["value"] as? String == "when-out")

        let pinCmd = ControlCommand(
            type: "set-preferred-account",
            payload: .init(name: "claude-1", durationId: "4h")
        )
        let pinObj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(pinCmd)) as? [String: Any]
        #expect((pinObj?["payload"] as? [String: Any])?["durationId"] as? String == "4h")
    }
}
