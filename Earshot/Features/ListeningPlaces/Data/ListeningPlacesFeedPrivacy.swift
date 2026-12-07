import CryptoKit
import Foundation
import SwiftData

/// Prospective per-device Listening Places exclusion. The marker is local to
/// this installation and is never mirrored to iCloud or written to a peer
/// file. No UI or inbound subscription application invokes it yet.
enum ListeningPlacesFeedPrivacy {
    private static let prefix = "listening_places_device_only_v1:"

    /// One indexed local-settings read for a background catalog pass instead
    /// of one query per podcast on each file write.
    static func deviceOnlyKeys(in context: ModelContext) throws -> Set<String> {
        let keyPrefix = prefix
        return Set(try context.fetch(FetchDescriptor<LocalAppSetting>(predicate: #Predicate {
            $0.key.starts(with: keyPrefix)
        })).map(\.key))
    }

    static func mayShare(
        feedURL: String, deviceOnlyKeys: Set<String>,
        hasStoredCredentials: Bool = false
    ) -> Bool {
        ListeningPlacesSubscriptionIdentity.shareableID(
            feedURL, hasStoredCredentials: hasStoredCredentials
        ) != nil && !deviceOnlyKeys.contains(key(feedURL))
    }

    static func isDeviceOnly(feedURL: String, in context: ModelContext) throws -> Bool {
        try !LocalAppSettingIdentity.rows(for: key(feedURL), in: context).isEmpty
    }

    static func mayShare(
        feedURL: String, hasStoredCredentials: Bool = false,
        in context: ModelContext
    ) throws -> Bool {
        try mayShare(
            feedURL: feedURL, deviceOnlyKeys: deviceOnlyKeys(in: context),
            hasStoredCredentials: hasStoredCredentials
        )
    }

    /// Caller commits this with its own user-choice transaction. It does not
    /// unfollow, delete a podcast, or publish an iCloud tombstone.
    static func stageDeviceOnly(feedURL: String, in context: ModelContext) throws {
        try LocalAppSettingIdentity.setValue("1", for: key(feedURL), in: context)
        try ListeningPlacesPublicFeedApproval.revoke(feedURL: feedURL, in: context)
    }

    static func clearForExplicitSharing(feedURL: String, in context: ModelContext) throws {
        for row in try LocalAppSettingIdentity.rows(for: key(feedURL), in: context) {
            context.delete(row)
        }
    }

    private static func key(_ feedURL: String) -> String {
        let canonical = FeedURLIdentity.canonical(feedURL)
        let hash = SHA256.hash(data: Data(canonical.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return prefix + hash
    }
}
