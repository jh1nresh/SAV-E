import Foundation
import XCTest
@testable import SAVE

final class SavvyAIChatHistoryStoreTests: XCTestCase {
    private var tempDirectoryURL: URL!
    private var store: SavvyAIChatHistoryStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SavvyAIChatHistoryStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        tempDirectoryURL = root
        store = SavvyAIChatHistoryStore(directoryURL: root)
    }

    override func tearDownWithError() throws {
        if let tempDirectoryURL {
            try? FileManager.default.removeItem(at: tempDirectoryURL)
        }
        store = nil
        tempDirectoryURL = nil
        try super.tearDownWithError()
    }

    // MARK: - 1. Full Round-Trip Encoding & Decoding (Zero Data Loss)

    func testRoundTripPreservesAllTurnFieldsAcrossRestart() {
        let userId = "did:privy:user-roundtrip-001"
        let matchedPlace1 = UUID()
        let matchedPlace2 = UUID()
        let taxiPlaceID = UUID()
        let threadID = UUID()
        let createdAt = Date(timeIntervalSince1970: 1_765_000_123.456)
        let updatedAt = Date(timeIntervalSince1970: 1_765_000_987.654)

        let groundingPlaces = [
            SavvyAIChatGroundingPlaceRecord(
                title: "Fuglen Tokyo",
                uri: "https://maps.google.com/?cid=12345",
                placeId: "ChIJ-fuglen-tokyo"
            ),
            SavvyAIChatGroundingPlaceRecord(
                title: "Koffee Mameya",
                uri: "https://maps.google.com/?cid=67890",
                placeId: nil
            ),
        ]

        let taxiCard = SavvyAIChatTaxiCardRecord(
            placeID: taxiPlaceID,
            localName: "フグレン トウキョウ",
            localAddress: "東京都渋谷区富ヶ谷1-16-11"
        )

        let turns: [SavvyAIChatTurnRecord] = [
            SavvyAIChatTurnRecord(
                id: UUID(),
                role: .user,
                text: "Plan a relaxed Shibuya coffee morning and taxi card for Fuglen"
            ),
            SavvyAIChatTurnRecord(
                id: UUID(),
                role: .assistant,
                text: "Start at Fuglen Tokyo, then walk to Koffee Mameya.",
                matchedPlaceIDs: [matchedPlace1, matchedPlace2],
                groundingPlaces: groundingPlaces,
                taxiCard: taxiCard,
                detectedURL: "https://instagram.com/p/C9abc123",
                isError: false,
                retryQuery: nil,
                isDailyAILimitReached: false,
                dailyAILimit: nil
            ),
            SavvyAIChatTurnRecord(
                id: UUID(),
                role: .assistant,
                text: "Daily AI limit reached (10/10).",
                matchedPlaceIDs: [],
                groundingPlaces: [],
                taxiCard: nil,
                detectedURL: nil,
                isError: true,
                retryQuery: "Add a dinner spot nearby",
                isDailyAILimitReached: true,
                dailyAILimit: 10
            ),
        ]

        let savedThread = SavvyAIChatThreadRecord(
            id: threadID,
            title: "Shibuya coffee morning",
            cityRawValue: "tokyo",
            createdAt: createdAt,
            updatedAt: updatedAt,
            turns: turns
        )

        let afterUpsert = store.upsertThread(savedThread, for: userId)
        XCTAssertEqual(afterUpsert, [savedThread])

        // Simulate app relaunch with a brand-new store instance pointing at the same directory.
        let reloadedStore = SavvyAIChatHistoryStore(directoryURL: tempDirectoryURL)
        let loaded = reloadedStore.loadThreads(for: userId)

        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0], savedThread)
        XCTAssertEqual(loaded[0].turns[1].matchedPlaceIDs, [matchedPlace1, matchedPlace2])
        XCTAssertEqual(loaded[0].turns[1].groundingPlaces, groundingPlaces)
        XCTAssertEqual(loaded[0].turns[1].groundingPlaces[0].id, "ChIJ-fuglen-tokyo")
        XCTAssertEqual(loaded[0].turns[1].groundingPlaces[1].id, "https://maps.google.com/?cid=67890")
        XCTAssertEqual(loaded[0].turns[1].taxiCard, taxiCard)
        XCTAssertEqual(loaded[0].turns[1].detectedURL, "https://instagram.com/p/C9abc123")
        XCTAssertEqual(loaded[0].turns[2].isError, true)
        XCTAssertEqual(loaded[0].turns[2].retryQuery, "Add a dinner spot nearby")
        XCTAssertEqual(loaded[0].turns[2].isDailyAILimitReached, true)
        XCTAssertEqual(loaded[0].turns[2].dailyAILimit, 10)
    }

    // MARK: - 2. 30-Thread Cap, Ordering & Upsert Refresh

    func testUpsertEnforces30ThreadCapAndEvictsOldest() {
        let userId = "did:privy:user-cap-30"
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)

        var createdIDs: [UUID] = []
        for index in 0..<35 {
            let id = UUID()
            createdIDs.append(id)
            let timestamp = baseDate.addingTimeInterval(Double(index) * 60)
            let thread = SavvyAIChatThreadRecord(
                id: id,
                title: "Thread #\(index)",
                cityRawValue: "taipei",
                createdAt: timestamp,
                updatedAt: timestamp,
                turns: [SavvyAIChatTurnRecord(role: .user, text: "Prompt \(index)")]
            )
            store.upsertThread(thread, for: userId)
        }

        let loaded = store.loadThreads(for: userId)
        XCTAssertEqual(loaded.count, SavvyAIChatHistoryStore.maxThreads)
        XCTAssertEqual(loaded.count, 30)

        // Newest 30 (indices 34 down to 5) must be kept in descending updatedAt order.
        let expectedIDs = Array(createdIDs[5..<35].reversed())
        XCTAssertEqual(loaded.map(\.id), expectedIDs)

        // Oldest 5 (indices 0..<5) must have been evicted.
        let keptSet = Set(loaded.map(\.id))
        for evictedIndex in 0..<5 {
            XCTAssertFalse(keptSet.contains(createdIDs[evictedIndex]))
        }

        // Updating an older retained thread (index 5) without manually bumping updatedAt
        // must automatically refresh its updatedAt and float it to the top.
        var revived = loaded.last!
        XCTAssertEqual(revived.id, createdIDs[5])
        revived.turns.append(SavvyAIChatTurnRecord(role: .assistant, text: "Follow-up reply"))
        let afterUpdate = store.upsertThread(revived, for: userId)

        XCTAssertEqual(afterUpdate.count, 30)
        XCTAssertEqual(afterUpdate.first?.id, createdIDs[5])
        XCTAssertEqual(afterUpdate.first?.turns.count, 2)
        XCTAssertGreaterThan(afterUpdate.first!.updatedAt, revived.updatedAt)
    }

    // MARK: - 3. Strict Cross-Account Isolation (userA vs userB vs guest)

    func testStrictCrossAccountIsolationBetweenUsersAndGuest() {
        let userA = "did:privy:account-alpha"
        let userB = "did:privy:account-beta"
        let literalGuestUser = "guest"

        let threadA = SavvyAIChatThreadRecord(
            title: "Alpha secret Taipei spots",
            cityRawValue: "taipei",
            turns: [SavvyAIChatTurnRecord(role: .user, text: "Alpha private query")]
        )
        let threadB = SavvyAIChatThreadRecord(
            title: "Beta Tokyo ramen",
            cityRawValue: "tokyo",
            turns: [SavvyAIChatTurnRecord(role: .user, text: "Beta private query")]
        )
        let guestThread = SavvyAIChatThreadRecord(
            title: "Guest exploration",
            cityRawValue: "seoul",
            turns: [SavvyAIChatTurnRecord(role: .user, text: "Guest query")]
        )
        let literalGuestUserThread = SavvyAIChatThreadRecord(
            title: "Signed-in user literally named guest",
            cityRawValue: "london",
            turns: [SavvyAIChatTurnRecord(role: .user, text: "Signed-in guest user query")]
        )

        store.upsertThread(threadA, for: userA)
        store.upsertThread(threadB, for: userB)
        store.upsertThread(guestThread, for: nil)
        store.upsertThread(literalGuestUserThread, for: literalGuestUser)

        // Each bucket sees strictly its own threads.
        XCTAssertEqual(store.loadThreads(for: userA), [threadA])
        XCTAssertEqual(store.loadThreads(for: "  \(userA)\n"), [threadA]) // trimmed equivalently
        XCTAssertEqual(store.loadThreads(for: userB), [threadB])
        XCTAssertEqual(store.loadThreads(for: nil), [guestThread])
        XCTAssertEqual(store.loadThreads(for: ""), [guestThread])
        XCTAssertEqual(store.loadThreads(for: "   \t\n "), [guestThread])
        XCTAssertEqual(store.loadThreads(for: literalGuestUser), [literalGuestUserThread])

        // SHA-256 filenames must be 64-hex + ".json", all distinct, and never leak raw userId.
        let fileA = SavvyAIChatHistoryStore.bucketFileName(for: userA)
        let fileB = SavvyAIChatHistoryStore.bucketFileName(for: userB)
        let fileGuest = SavvyAIChatHistoryStore.bucketFileName(for: nil)
        let fileLiteralGuest = SavvyAIChatHistoryStore.bucketFileName(for: literalGuestUser)

        XCTAssertEqual(Set([fileA, fileB, fileGuest, fileLiteralGuest]).count, 4)
        for fileName in [fileA, fileB, fileGuest, fileLiteralGuest] {
            XCTAssertTrue(fileName.hasSuffix(".json"))
            XCTAssertEqual(fileName.count, 64 + 5)
            XCTAssertFalse(fileName.contains("alpha"))
            XCTAssertFalse(fileName.contains("beta"))
            XCTAssertFalse(fileName.contains("privy"))
        }
    }

    // MARK: - 4. Single Delete & Account-Scoped ClearAll

    func testDeleteSingleThreadAndClearAllAreStrictlyAccountScoped() {
        let userA = "did:privy:delete-user-a"
        let userB = "did:privy:delete-user-b"

        let a1 = SavvyAIChatThreadRecord(
            title: "A1",
            createdAt: Date(timeIntervalSince1970: 1_760_000_100),
            turns: [SavvyAIChatTurnRecord(role: .user, text: "First A")]
        )
        let a2 = SavvyAIChatThreadRecord(
            title: "A2",
            createdAt: Date(timeIntervalSince1970: 1_760_000_200),
            turns: [SavvyAIChatTurnRecord(role: .user, text: "Second A")]
        )
        let b1 = SavvyAIChatThreadRecord(
            title: "B1",
            createdAt: Date(timeIntervalSince1970: 1_760_000_300),
            turns: [SavvyAIChatTurnRecord(role: .user, text: "First B")]
        )

        store.upsertThread(a1, for: userA)
        store.upsertThread(a2, for: userA)
        store.upsertThread(b1, for: userB)

        // Deleting a non-existent ID is a safe no-op.
        let afterUnknownDelete = store.deleteThread(id: UUID(), for: userA)
        XCTAssertEqual(afterUnknownDelete.map(\.id), [a2.id, a1.id])

        // Deleting a1 removes only a1 from userA; userB is untouched.
        let afterDeleteA1 = store.deleteThread(id: a1.id, for: userA)
        XCTAssertEqual(afterDeleteA1, [a2])
        XCTAssertEqual(store.loadThreads(for: userA), [a2])
        XCTAssertEqual(store.loadThreads(for: userB), [b1])

        // clearAll(for: userA) wipes only userA's file; userB remains intact.
        store.clearAll(for: userA)
        XCTAssertEqual(store.loadThreads(for: userA), [])
        XCTAssertEqual(store.loadThreads(for: userB), [b1])

        // Deleting the last thread in userB also removes its bucket file cleanly.
        let afterDeleteB1 = store.deleteThread(id: b1.id, for: userB)
        XCTAssertEqual(afterDeleteB1, [])
        XCTAssertEqual(store.loadThreads(for: userB), [])
        if let fileB = store.storageFileURL(for: userB) {
            XCTAssertFalse(FileManager.default.fileExists(atPath: fileB.path))
        }
    }

    // MARK: - 5. Corrupted & Missing File Recovery

    func testCorruptedOrEmptyJSONFileGracefullyReturnsEmptyAndSelfHealsOnUpsert() throws {
        let userId = "did:privy:corrupt-recovery"
        let fileURL = try XCTUnwrap(store.storageFileURL(for: userId))

        // 1. Missing file -> []
        XCTAssertEqual(store.loadThreads(for: userId), [])

        // 2. Invalid/truncated JSON -> []
        try Data("{not valid json!!!".utf8).write(to: fileURL)
        XCTAssertEqual(store.loadThreads(for: userId), [])

        // 3. Empty 0-byte file -> []
        try Data().write(to: fileURL)
        XCTAssertEqual(store.loadThreads(for: userId), [])

        // 4. Wrong JSON shape -> []
        try Data("{\"unexpected\": 123}".utf8).write(to: fileURL)
        XCTAssertEqual(store.loadThreads(for: userId), [])

        // 5. Subsequent upsert self-heals the bucket cleanly.
        let healthy = SavvyAIChatThreadRecord(
            title: "Recovered chat",
            cityRawValue: "tokyo",
            turns: [SavvyAIChatTurnRecord(role: .user, text: "Best matcha in Kyoto")]
        )
        let result = store.upsertThread(healthy, for: userId)
        XCTAssertEqual(result, [healthy])
        XCTAssertEqual(store.loadThreads(for: userId), [healthy])
    }

    // MARK: - 6. Title Derivation Edge Cases

    func testDerivedTitleHandlesWhitespaceCJKTruncationAndEmptyTurns() {
        // Empty turns -> empty title
        XCTAssertEqual(SavvyAIChatThreadRecord.derivedTitle(from: []), "")

        // Assistant-only or whitespace-only user turns -> skips to first non-empty user turn
        let skippedTurns = [
            SavvyAIChatTurnRecord(role: .assistant, text: "Hello! How can I help?"),
            SavvyAIChatTurnRecord(role: .user, text: "   \n\t  "),
            SavvyAIChatTurnRecord(role: .user, text: "  Best   late-night\nramen\tin  Shinjuku  "),
        ]
        XCTAssertEqual(
            SavvyAIChatThreadRecord.derivedTitle(from: skippedTurns),
            "Best late-night ramen in Shinjuku"
        )

        // Exact 42-char boundary does NOT add ellipsis
        let exact42 = String(repeating: "a", count: 42)
        XCTAssertEqual(
            SavvyAIChatThreadRecord.derivedTitle(from: [SavvyAIChatTurnRecord(role: .user, text: exact42)]),
            exact42
        )

        // 43+ chars truncates cleanly at 42 chars + ellipsis
        let over42 = String(repeating: "b", count: 50)
        XCTAssertEqual(
            SavvyAIChatThreadRecord.derivedTitle(from: [SavvyAIChatTurnRecord(role: .user, text: over42)]),
            String(repeating: "b", count: 42) + "…"
        )

        // CJK truncation at 42 grapheme clusters + ellipsis (no split UTF-8 bytes)
        let longCJK = "幫我安排明天在台北大安區和中山區的一日散步行程，要有手沖咖啡廳、安靜的獨立書店、晚餐吃拉麵，晚上再去微醺酒吧坐坐看夜景"
        XCTAssertGreaterThan(longCJK.count, 42)
        let derivedCJK = SavvyAIChatThreadRecord.derivedTitle(
            from: [SavvyAIChatTurnRecord(role: .user, text: "  \n\(longCJK)\n  ")]
        )
        XCTAssertTrue(derivedCJK.hasSuffix("…"))
        XCTAssertEqual(derivedCJK.count, 43) // 42 CJK chars + "…"
        XCTAssertEqual(String(derivedCJK.dropLast()), String(longCJK.prefix(42)))

        // Thread initializer auto-derives title when omitted or blank
        let autoTitled = SavvyAIChatThreadRecord(
            title: "   ",
            cityRawValue: "taipei",
            turns: [SavvyAIChatTurnRecord(role: .user, text: "大安區咖啡廳推薦")]
        )
        XCTAssertEqual(autoTitled.title, "大安區咖啡廳推薦")
    }
}
