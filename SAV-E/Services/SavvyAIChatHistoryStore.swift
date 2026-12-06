import CryptoKit
import Foundation

// MARK: - Persistent Savvy AI Chat History Models (Build 250)

/// Codable snapshot of `LiveAssistantGroundingPlace` stored inside a persisted AI chat turn.
nonisolated struct SavvyAIChatGroundingPlaceRecord: Codable, Equatable, Identifiable, Sendable {
    let title: String
    let uri: String
    let placeId: String?

    var id: String {
        if let placeId = placeId?.trimmingCharacters(in: .whitespacesAndNewlines), !placeId.isEmpty {
            return placeId
        }
        return uri
    }

    init(title: String, uri: String, placeId: String? = nil) {
        self.title = title
        self.uri = uri
        self.placeId = placeId
    }
}

/// Codable snapshot of `LiveGroundedTaxiCard` referencing a real saved `Place.id`.
nonisolated struct SavvyAIChatTaxiCardRecord: Codable, Equatable, Sendable {
    let placeID: UUID
    let localName: String
    let localAddress: String

    init(placeID: UUID, localName: String, localAddress: String) {
        self.placeID = placeID
        self.localName = localName
        self.localAddress = localAddress
    }
}

/// Codable snapshot of `LiveUnifiedSearchChatTurn` preserving every field 1:1 across app restarts.
nonisolated struct SavvyAIChatTurnRecord: Identifiable, Codable, Equatable, Sendable {
    enum Role: String, Codable, Equatable, Sendable {
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    let text: String
    let matchedPlaceIDs: [UUID]
    let groundingPlaces: [SavvyAIChatGroundingPlaceRecord]
    let taxiCard: SavvyAIChatTaxiCardRecord?
    let detectedURL: String?
    let isError: Bool
    let retryQuery: String?
    let isDailyAILimitReached: Bool
    let dailyAILimit: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case role
        case text
        case matchedPlaceIDs
        case groundingPlaces
        case taxiCard
        case detectedURL
        case isError
        case retryQuery
        case isDailyAILimitReached
        case dailyAILimit
    }

    init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        matchedPlaceIDs: [UUID] = [],
        groundingPlaces: [SavvyAIChatGroundingPlaceRecord] = [],
        taxiCard: SavvyAIChatTaxiCardRecord? = nil,
        detectedURL: String? = nil,
        isError: Bool = false,
        retryQuery: String? = nil,
        isDailyAILimitReached: Bool = false,
        dailyAILimit: Int? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.matchedPlaceIDs = matchedPlaceIDs
        self.groundingPlaces = groundingPlaces
        self.taxiCard = taxiCard
        self.detectedURL = detectedURL
        self.isError = isError
        self.retryQuery = retryQuery
        self.isDailyAILimitReached = isDailyAILimitReached
        self.dailyAILimit = dailyAILimit
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        role = try container.decode(Role.self, forKey: .role)
        text = try container.decode(String.self, forKey: .text)
        matchedPlaceIDs = try container.decodeIfPresent([UUID].self, forKey: .matchedPlaceIDs) ?? []
        groundingPlaces = try container.decodeIfPresent([SavvyAIChatGroundingPlaceRecord].self, forKey: .groundingPlaces) ?? []
        taxiCard = try container.decodeIfPresent(SavvyAIChatTaxiCardRecord.self, forKey: .taxiCard)
        detectedURL = try container.decodeIfPresent(String.self, forKey: .detectedURL)
        isError = try container.decodeIfPresent(Bool.self, forKey: .isError) ?? false
        retryQuery = try container.decodeIfPresent(String.self, forKey: .retryQuery)
        isDailyAILimitReached = try container.decodeIfPresent(Bool.self, forKey: .isDailyAILimitReached) ?? false
        dailyAILimit = try container.decodeIfPresent(Int.self, forKey: .dailyAILimit)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(role, forKey: .role)
        try container.encode(text, forKey: .text)
        try container.encode(matchedPlaceIDs, forKey: .matchedPlaceIDs)
        try container.encode(groundingPlaces, forKey: .groundingPlaces)
        try container.encodeIfPresent(taxiCard, forKey: .taxiCard)
        try container.encodeIfPresent(detectedURL, forKey: .detectedURL)
        try container.encode(isError, forKey: .isError)
        try container.encodeIfPresent(retryQuery, forKey: .retryQuery)
        try container.encode(isDailyAILimitReached, forKey: .isDailyAILimitReached)
        try container.encodeIfPresent(dailyAILimit, forKey: .dailyAILimit)
    }
}

/// One persisted multi-turn Savvy AI conversation thread scoped to a single account bucket.
nonisolated struct SavvyAIChatThreadRecord: Identifiable, Codable, Equatable, Sendable {
    static let defaultMaxTitleLength = 42

    let id: UUID
    var title: String
    var cityRawValue: String
    let createdAt: Date
    var updatedAt: Date
    var turns: [SavvyAIChatTurnRecord]

    init(
        id: UUID = UUID(),
        title: String? = nil,
        cityRawValue: String = "",
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        turns: [SavvyAIChatTurnRecord]
    ) {
        self.id = id
        let explicitTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.title = explicitTitle.isEmpty ? Self.derivedTitle(from: turns) : explicitTitle
        self.cityRawValue = cityRawValue
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.turns = turns
    }

    /// Extracts the first non-empty user turn, collapses internal whitespace/newlines cleanly,
    /// and truncates at `maxLength` characters with a trailing ellipsis (`…`) when longer.
    static func derivedTitle(
        from turns: [SavvyAIChatTurnRecord],
        maxLength: Int = defaultMaxTitleLength
    ) -> String {
        guard maxLength > 0 else { return "" }
        for turn in turns where turn.role == .user {
            let normalized = collapseWhitespace(turn.text)
            guard !normalized.isEmpty else { continue }
            if normalized.count <= maxLength {
                return normalized
            }
            let truncated = String(normalized.prefix(maxLength))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return truncated.isEmpty ? "" : "\(truncated)…"
        }
        return ""
    }

    private static func collapseWhitespace(_ value: String) -> String {
        value
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

// MARK: - Account-Scoped Persistent History Store

private nonisolated struct SavvyAIChatHistoryEnvelope: Codable, Equatable, Sendable {
    static let currentVersion = 1

    let version: Int
    let threads: [SavvyAIChatThreadRecord]

    init(version: Int = Self.currentVersion, threads: [SavvyAIChatThreadRecord]) {
        self.version = version
        self.threads = threads
    }
}

/// Thread-safe, account-scoped persistent store for Savvy AI chat history threads.
///
/// Storage layout: `<Application Support>/SavvyAIChatHistory/<sha256(bucketKey)>.json`.
/// - Signed-in accounts (`user:<trimmedUserId>`) and signed-out sessions (`guest`) map to
///   disjoint SHA-256 buckets so one account can never read, overwrite, or clear another's history.
/// - Every write is atomic with `.completeFileProtection`.
/// - Retains at most `maxThreads` (30) most recently updated threads per account.
nonisolated final class SavvyAIChatHistoryStore: @unchecked Sendable {
    static let shared = SavvyAIChatHistoryStore()
    static let maxThreads = 30
    static let storageDirectoryName = "SavvyAIChatHistory"

    private let overrideDirectoryURL: URL?
    private let fileManager: FileManager
    private let lock = NSLock()

    init(directoryURL: URL? = nil, fileManager: FileManager = .default) {
        self.overrideDirectoryURL = directoryURL
        self.fileManager = fileManager
    }

    // MARK: - Public API

    /// Loads up to `maxThreads` saved conversation threads for `userId`, newest `updatedAt` first.
    /// Returns `[]` gracefully if the storage file is missing or corrupted.
    func loadThreads(for userId: String?) -> [SavvyAIChatThreadRecord] {
        withLock {
            loadThreadsLocked(for: userId)
        }
    }

    /// Inserts or updates `thread` by `id` inside `userId`'s isolated bucket, updates `updatedAt`,
    /// sorts descending by `updatedAt`, trims to the newest `maxThreads` (30), and persists atomically.
    @discardableResult
    func upsertThread(
        _ thread: SavvyAIChatThreadRecord,
        for userId: String?,
        now: Date? = nil
    ) -> [SavvyAIChatThreadRecord] {
        withLock {
            var threads = loadThreadsLocked(for: userId)
            var updated = thread

            if updated.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                updated.title = SavvyAIChatThreadRecord.derivedTitle(from: updated.turns)
            }

            if let existingIndex = threads.firstIndex(where: { $0.id == updated.id }) {
                let existing = threads[existingIndex]
                if let now {
                    updated.updatedAt = now
                } else if updated.updatedAt == existing.updatedAt {
                    updated.updatedAt = max(Date(), existing.updatedAt.addingTimeInterval(0.001))
                }
                threads[existingIndex] = updated
            } else {
                if let now {
                    updated.updatedAt = now
                }
                threads.append(updated)
            }

            let normalized = normalizeThreads(threads)
            persistThreadsLocked(normalized, for: userId)
            return normalized
        }
    }

    /// Deletes a single thread by `id` from `userId`'s isolated bucket and persists the updated list.
    @discardableResult
    func deleteThread(id: UUID, for userId: String?) -> [SavvyAIChatThreadRecord] {
        withLock {
            var threads = loadThreadsLocked(for: userId)
            let beforeCount = threads.count
            threads.removeAll { $0.id == id }
            guard threads.count != beforeCount else {
                return threads
            }
            let normalized = normalizeThreads(threads)
            if normalized.isEmpty {
                removeBucketFileLocked(for: userId)
            } else {
                persistThreadsLocked(normalized, for: userId)
            }
            return normalized
        }
    }

    /// Deletes all persisted threads strictly for `userId`'s bucket without touching other accounts.
    func clearAll(for userId: String?) {
        withLock {
            removeBucketFileLocked(for: userId)
        }
    }

    // MARK: - Account Bucket Keying

    /// Canonical bucket key that cleanly isolates `"guest"` (nil/whitespace userId) from all signed-in users,
    /// including any hypothetical literal `"guest"` user ID.
    static func normalizedBucketKey(for userId: String?) -> String {
        let trimmed = userId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            return "guest"
        }
        return "user:\(trimmed)"
    }

    /// Deterministic lowercase 64-character SHA-256 hex digest for the account bucket.
    static func accountDigest(for userId: String?) -> String {
        let key = normalizedBucketKey(for: userId)
        let digest = SHA256.hash(data: Data(key.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func bucketFileName(for userId: String?) -> String {
        "\(accountDigest(for: userId)).json"
    }

    func storageFileURL(for userId: String?) -> URL? {
        guard let directory = resolvedDirectoryURL() else { return nil }
        return directory.appendingPathComponent(Self.bucketFileName(for: userId), isDirectory: false)
    }

    // MARK: - Locked Persistence Helpers

    private func loadThreadsLocked(for userId: String?) -> [SavvyAIChatThreadRecord] {
        guard let fileURL = storageFileURL(for: userId),
              fileManager.fileExists(atPath: fileURL.path) else {
            return []
        }
        do {
            let data = try Data(contentsOf: fileURL)
            guard !data.isEmpty else { return [] }
            let decoder = JSONDecoder()
            if let envelope = try? decoder.decode(SavvyAIChatHistoryEnvelope.self, from: data) {
                return normalizeThreads(envelope.threads)
            }
            if let bareThreads = try? decoder.decode([SavvyAIChatThreadRecord].self, from: data) {
                return normalizeThreads(bareThreads)
            }
            return []
        } catch {
            return []
        }
    }

    private func persistThreadsLocked(_ threads: [SavvyAIChatThreadRecord], for userId: String?) {
        guard let directoryURL = resolvedDirectoryURL(),
              let fileURL = storageFileURL(for: userId) else {
            return
        }
        do {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let payload = SavvyAIChatHistoryEnvelope(threads: threads)
            let data = try encoder.encode(payload)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        } catch {
            // Persistence failure must never crash the active chat UI; next upsert will retry atomically.
        }
    }

    private func removeBucketFileLocked(for userId: String?) {
        guard let fileURL = storageFileURL(for: userId),
              fileManager.fileExists(atPath: fileURL.path) else {
            return
        }
        try? fileManager.removeItem(at: fileURL)
    }

    private func resolvedDirectoryURL() -> URL? {
        if let overrideDirectoryURL {
            return overrideDirectoryURL
        }
        guard let appSupport = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else {
            return nil
        }
        return appSupport.appendingPathComponent(Self.storageDirectoryName, isDirectory: true)
    }

    private func normalizeThreads(_ threads: [SavvyAIChatThreadRecord]) -> [SavvyAIChatThreadRecord] {
        let sorted = threads.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        var seen = Set<UUID>()
        seen.reserveCapacity(min(sorted.count, Self.maxThreads))
        var unique: [SavvyAIChatThreadRecord] = []
        unique.reserveCapacity(min(sorted.count, Self.maxThreads))
        for thread in sorted {
            guard seen.insert(thread.id).inserted else { continue }
            unique.append(thread)
            if unique.count >= Self.maxThreads {
                break
            }
        }
        return unique
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
