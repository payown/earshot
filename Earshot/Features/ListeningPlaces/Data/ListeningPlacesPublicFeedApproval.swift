import CryptoKit
import Foundation
import SwiftData

/// A local eligibility marker requires a verified directory identity and an
/// anonymous, non-redirected feed response for that exact URL. The Apple
/// directory follow path can stage one; generic fetching cannot. URL spelling,
/// a generic successful fetch, and legacy approvals cannot turn sharing on.
/// This local marker stores only a hash, never a feed URL.
enum ListeningPlacesPublicFeedApproval {
    enum ApprovalError: Error { case invalidEvidence }
    private static let prefix = "listening_places_public_feed_approval_v2:"
    private static let verifiedValue = "apple-directory-exact-anonymous-v2"

    struct Evidence: Sendable {
        enum Origin: Sendable { case appleITunesDirectory, userEntered, opml, genericFetch, unknown }
        enum Access: Sendable { case provenAnonymous, usedCredentialsOrCookies, unknown }

        let origin: Origin
        let directoryResponseURL: String?
        let directoryFeedURL: String?
        let requestedFeedURL: String
        let resolvedFeedURL: String?
        let redirectCount: Int?
        let access: Access
        let hasStoredCredentials: Bool?
        let deviceOnly: Bool
    }

    static func key(_ feedURL: String) -> String {
        // No canonical aliasing: an approved URL cannot grant a different
        // trailing slash, query spelling, scheme or redirected destination.
        let exact = feedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let hash = SHA256.hash(data: Data(exact.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return prefix + hash
    }

    private static func publicDNSHost(_ rawHost: String) -> Bool {
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard host.contains("."),
              !host.hasSuffix(".local"), !host.hasSuffix(".internal"),
              !host.hasSuffix(".home.arpa"),
              !host.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789.").contains($0) })
        else { return false }
        return true
    }

    static func eligibleFeedURL(_ evidence: Evidence) -> String? {
        guard case .appleITunesDirectory = evidence.origin,
              case .provenAnonymous = evidence.access,
              evidence.hasStoredCredentials == false,
              !evidence.deviceOnly,
              evidence.redirectCount == 0,
              let directoryResponseURL = evidence.directoryResponseURL,
              let directoryFeedURL = evidence.directoryFeedURL,
              let resolvedFeedURL = evidence.resolvedFeedURL,
              let directory = URLComponents(string: directoryResponseURL),
              directory.scheme?.lowercased() == "https",
              directory.host?.lowercased() == "itunes.apple.com",
              directory.port == nil || directory.port == 443,
              directory.user == nil, directory.password == nil,
              directory.path == "/search" || directory.path == "/lookup"
        else { return nil }

        let requested = evidence.requestedFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        // Require the directory, requested and *final response* identity to
        // match byte-for-byte. A URLSession response alone does not reveal its
        // redirect chain; absent redirect evidence remains ineligible.
        guard !requested.isEmpty, directoryFeedURL == requested,
              resolvedFeedURL == requested,
              let feed = URLComponents(string: requested),
              feed.scheme?.lowercased() == "https",
              let host = feed.host, publicDNSHost(host),
              feed.user == nil, feed.password == nil,
              feed.query == nil, feed.fragment == nil,
              ListeningPlacesSubscriptionIdentity.shareableID(requested) != nil
        else { return nil }
        return requested
    }

    static func isApproved(_ feed: String, in context: ModelContext) throws -> Bool {
        let matches = try LocalAppSettingIdentity.rows(for: key(feed), in: context)
        return matches.count == 1 && matches.first?.value == verifiedValue
    }

    static func approvedKeys(in context: ModelContext) throws -> Set<String> {
        let prefix = Self.prefix
        let rows = try context.fetch(FetchDescriptor<LocalAppSetting>(predicate: #Predicate {
            $0.key.starts(with: prefix)
        }))
        let grouped = Dictionary(grouping: rows, by: \.key)
        return Set(grouped.compactMap { key, values in
            values.count == 1 && values[0].value == verifiedValue ? key : nil
        })
    }

    static func stageVerifiedDirectoryEvidence(_ evidence: Evidence, in context: ModelContext) throws {
        guard let feedURL = eligibleFeedURL(evidence) else {
            throw ApprovalError.invalidEvidence
        }
        try LocalAppSettingIdentity.setValue(verifiedValue, for: key(feedURL), in: context)
    }

    static func revoke(feedURL: String, in context: ModelContext) throws {
        for row in try LocalAppSettingIdentity.rows(for: key(feedURL), in: context) {
            context.delete(row)
        }
    }

    #if DEBUG
    /// XCTest and the isolated in-memory screen only. These reserved domains
    /// never contact a directory or feed and cannot approve a live address.
    static func stageSyntheticDirectoryFixture(for feedURL: String, in context: ModelContext) throws {
        let host = URLComponents(string: feedURL)?.host?.lowercased()
        guard host == "example.com" || host == "example.invalid" else {
            throw ApprovalError.invalidEvidence
        }
        try stageVerifiedDirectoryEvidence(Evidence(
            origin: .appleITunesDirectory,
            directoryResponseURL: "https://itunes.apple.com/search?media=podcast",
            directoryFeedURL: feedURL, requestedFeedURL: feedURL,
            resolvedFeedURL: feedURL, redirectCount: 0,
            access: .provenAnonymous, hasStoredCredentials: false,
            deviceOnly: false
        ), in: context)
    }
    #endif
}
