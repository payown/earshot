import Foundation

/// The local episode's provenance. An old zero or nonzero checkpoint cannot be
/// treated as a fresh event merely because it was read or exported today.
enum ListeningPlacesLocalPlace: Equatable, Sendable {
    case unknownLegacy
    case knownNoEvent
    case event(ListeningPlacesStateEvent)
}

struct ListeningPlacesStateEvent: Equatable, Sendable {
    let id: String
    let positionMilliseconds: Int
    let played: Bool
    let updatedAt: Date
    let sourceDeviceID: String
    let isReset: Bool
}

struct ListeningPlacesRemoteEvent: Sendable {
    let deviceID: String
    let entry: ListeningPlacesInboundEntry
}

enum ListeningPlacesMergeDecision: Equatable, Sendable {
    case keepLocal
    case deferLoaded(ListeningPlacesStateEvent)
    case apply(ListeningPlacesStateEvent)
}

/// Pure per-ID decision. The caller must first exclude stale/wrong-device files,
/// confirm the local episode identity, and never apply a decision directly to
/// PlayerService. No store or player mutation happens here.
enum ListeningPlacesMergePlanner {
    // Stable Cast CONFLICT_GAP_MS. Compare only after the incoming event wins.
    static func disagreement(local: ListeningPlacesLocalPlace, accepted: ListeningPlacesStateEvent) -> Bool {
        guard case .event(let current) = local, current.positionMilliseconds >= 0,
              accepted.positionMilliseconds >= 0 else { return false }
        return abs(current.positionMilliseconds - accepted.positionMilliseconds) >= 300_000
    }

    static func decide(
        id: String,
        local: ListeningPlacesLocalPlace,
        remote: [ListeningPlacesRemoteEvent],
        isLoaded: Bool,
        ownDeviceID: String
    ) -> ListeningPlacesMergeDecision {
        guard local != .unknownLegacy else { return .keepLocal }
        let candidates = remote.compactMap { item -> ListeningPlacesStateEvent? in
            let record = item.entry.record
            guard record.id == id else { return nil }
            if record.deleted == true {
                return ListeningPlacesStateEvent(
                    id: id, positionMilliseconds: 0, played: false,
                    updatedAt: item.entry.effectiveUpdatedAt,
                    sourceDeviceID: item.deviceID, isReset: true
                )
            }
            guard let position = record.positionMilliseconds,
                  let played = record.played else { return nil }
            return ListeningPlacesStateEvent(
                id: id, positionMilliseconds: position, played: played,
                updatedAt: item.entry.effectiveUpdatedAt,
                sourceDeviceID: item.deviceID, isReset: false
            )
        }
        guard let newest = candidates.max(by: precedes) else { return .keepLocal }
        // One device must not publish two incompatible facts for the same ID
        // and event time. A file-order choice here could delete a valid place.
        guard !candidates.contains(where: {
            $0.sourceDeviceID == newest.sourceDeviceID
                && $0.updatedAt == newest.updatedAt && $0 != newest
        }) else { return .keepLocal }
        if case .event(let current) = local {
            if newest == current || newest.updatedAt < current.updatedAt {
                return .keepLocal
            }
            if newest.updatedAt == current.updatedAt,
               current.sourceDeviceID != ownDeviceID {
                // An accepted peer fact cannot be replaced by a conflicting
                // fact from that same source/time. For different peers, keep
                // the stable device-ID winner even when its file is absent.
                guard newest.sourceDeviceID != current.sourceDeviceID,
                      newest.sourceDeviceID > current.sourceDeviceID else {
                    return .keepLocal
                }
            }
        }
        return isLoaded ? .deferLoaded(newest) : .apply(newest)
    }

    private static func precedes(_ lhs: ListeningPlacesStateEvent, _ rhs: ListeningPlacesStateEvent) -> Bool {
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
        // A tie against this device is handled above in favor of the remote.
        // Two remote files need a stable rule independent of enumeration order.
        return lhs.sourceDeviceID < rhs.sourceDeviceID
    }
}
