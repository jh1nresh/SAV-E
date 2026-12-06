import Foundation
import XCTest
@testable import SAVE

@MainActor
final class SaveInkNotebookTests: XCTestCase {
    func testShareExtensionReadsAppSavedPlaceFromAppGroupNotIsolatedOrStandard() throws {
        let key = SavePlaceLinkGate.placesKey
        let suiteName = SAVEProductionConfig.appGroupSuiteName
        let appGroup = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let standard = UserDefaults.standard
        let isolatedName = "save.share.isolated.\(UUID().uuidString)"
        let isolated = try XCTUnwrap(UserDefaults(suiteName: isolatedName))
        XCTAssertNotEqual(isolatedName, suiteName)
        let previousAppGroup = appGroup.data(forKey: key)
        let previousStandard = standard.data(forKey: key)
        defer {
            if let previousAppGroup {
                appGroup.set(previousAppGroup, forKey: key)
            } else {
                appGroup.removeObject(forKey: key)
            }
            if let previousStandard {
                standard.set(previousStandard, forKey: key)
            } else {
                standard.removeObject(forKey: key)
            }
            isolated.removePersistentDomain(forName: isolatedName)
        }
        appGroup.removeObject(forKey: key)
        standard.removeObject(forKey: key)

        let savedName = "分享邊界小店\(String(UUID().uuidString.prefix(8)))"
        appGroup.set(try inkPlaceNamePayload(savedName), forKey: key)

        let written = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        XCTAssertEqual(SavePlaceLinkGate.names(fromInkPlaces: written.data(forKey: key)), [savedName])
        XCTAssertEqual(SavePlaceLinkGate.knownPlaceNames(), [savedName])

        let standardDecoy = "僅在標準容器"
        let isolatedDecoy = "僅在隔離容器"
        standard.set(try inkPlaceNamePayload(standardDecoy), forKey: key)
        isolated.set(try inkPlaceNamePayload(isolatedDecoy), forKey: key)

        let names = SavePlaceLinkGate.knownPlaceNames()
        XCTAssertEqual(names, [savedName])
        XCTAssertEqual(SavePlaceLinkGate.names(fromInkPlaces: written.data(forKey: key)), [savedName])
        XCTAssertEqual(SavePlaceLinkGate.names(fromInkPlaces: standard.data(forKey: key)), [standardDecoy])
        XCTAssertEqual(SavePlaceLinkGate.names(fromInkPlaces: isolated.data(forKey: key)), [isolatedDecoy])

        let video = "https://www.youtube.com/watch?v=boundary-shop"
        let shareText = "介紹\(savedName)"
        XCTAssertEqual(
            SavePlaceLinkGate.linkedPlaceName(in: shareText + "\n" + video, knownPlaceNames: names),
            savedName
        )
        XCTAssertFalse(SavePlaceLinkGate.rejects(urlString: video, evidence: shareText, knownPlaceNames: names))
    }

    func testAccountDeletionRemovesThatAccountsInkMemory() throws {
        let suiteName = "save.ink.purge.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let places = """
        [
          {"id":"saved-a","name":"甲的店","stampName":"甲的店","street":"甲","blurb":"甲","sourceLabel":"來自 甲","detailNote":"甲","ownerSubject":"account-a"},
          {"id":"saved-b","name":"乙的店","stampName":"乙的店","street":"乙","blurb":"乙","sourceLabel":"來自 乙","detailNote":"乙","ownerSubject":"account-b"}
        ]
        """
        defaults.set(Data(places.utf8), forKey: SavePlaceLinkGate.placesKey)
        defaults.set(Data("{\"v\":1}".utf8), forKey: "save.ink.visits.v1.account-a")
        defaults.set(Data("{\"v\":1}".utf8), forKey: "save.ink.visits.v1.account-b")

        try SaveInkNotebookStore.purgeAccount("account-a", defaults: defaults)

        let remaining = try JSONDecoder().decode(
            [SaveInkSavedPlaceRecord].self,
            from: XCTUnwrap(defaults.data(forKey: SavePlaceLinkGate.placesKey))
        )
        XCTAssertEqual(remaining.map(\.name), ["乙的店"])
        XCTAssertEqual(remaining.map(\.ownerSubject), ["account-b"])
        XCTAssertNil(defaults.data(forKey: "save.ink.visits.v1.account-a"))
        XCTAssertNotNil(defaults.data(forKey: "save.ink.visits.v1.account-b"))
    }

    func testAccountDeletionFailsWhenInkPlacesCannotBeRead() {
        let suiteName = "save.ink.purge-bad.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("not-json".utf8), forKey: SavePlaceLinkGate.placesKey)
        XCTAssertThrowsError(try SaveInkNotebookStore.purgeAccount("account-a", defaults: defaults))
        XCTAssertEqual(defaults.data(forKey: SavePlaceLinkGate.placesKey), Data("not-json".utf8))
    }

    func testAccountDeletionRemovesCapRejectionMarkers() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ink-purge-rejected-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = SaveLocalVaultService(overrideVaultURL: directory.appendingPathComponent("vault.json"))
        XCTAssertTrue(vault.rememberCapRejectedStamp(UUID(), owner: "account-a"))
        XCTAssertTrue(vault.rememberCapRejectedStamp(UUID(), owner: "account-b"))
        try vault.purgeUnboundShares(belongingTo: "account-a")
        XCTAssertEqual(vault.capRejectedStampIDs(owner: "account-a"), [])
        XCTAssertEqual(vault.capRejectedStampIDs(owner: "account-b")?.count, 1)
    }

    func testCoordinationFailureDoesNotClaimTheQueueRow() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ink-coordinate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let item = PendingSharedPlace(
            ownerSubject: nil,
            googlePlaceId: nil,
            name: "協調失敗",
            address: "寅路",
            category: "food",
            latitude: 25.26,
            longitude: 121.76,
            dishes: [],
            savedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let queue = PendingPlaceImportService(overrideContainerURL: directory)
        queue.restorePendingPlaces([item])
        let file = directory.appendingPathComponent(SAVEProductionConfig.pendingPlacesFileName)
        let before = try Data(contentsOf: file)
        queue.forceCoordinationFailure = true
        XCTAssertFalse(queue.bindPendingPlaces(keys: [item.deduplicationKey], to: "account-a"))
        XCTAssertFalse(queue.removeProcessedPendingPlaces([item]))
        XCTAssertEqual(try Data(contentsOf: file), before)
        queue.forceCoordinationFailure = false
        XCTAssertEqual(queue.peekPendingPlaces(ownerSubject: nil).map(\.name), ["協調失敗"])
        let eligible = queue.peekPendingPlaces(ownerSubject: "account-a")
        XCTAssertEqual(eligible.count, 1)
        XCTAssertNil(eligible.first?.ownerSubject, "A failed bind leaves the row eligible, not owned by account-a")
    }

    func testAccountDeletionRemovesOnlyThatAccountsUnboundShare() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ink-purge-ledger-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = SaveLocalVaultService(overrideVaultURL: directory.appendingPathComponent("vault.json"))
        XCTAssertTrue(vault.claimUnboundShare(key: "share-a", owner: "account-a"))
        XCTAssertTrue(vault.claimUnboundShare(key: "share-b", owner: "account-b"))
        try vault.purgeUnboundShares(belongingTo: "account-a")
        XCTAssertNil(vault.unboundShareOwner(for: "share-a"))
        XCTAssertEqual(vault.unboundShareOwner(for: "share-b"), "account-b")
        let ledger = directory.appendingPathComponent("save.ink.unbound-shares.json")
        let opaque = Data("not-json".utf8)
        try opaque.write(to: ledger)
        XCTAssertThrowsError(try vault.purgeUnboundShares(belongingTo: "account-a"))
        XCTAssertEqual(try Data(contentsOf: ledger), opaque)
    }

    func testShareLinkGateAllowsSocialChinaMapAndWebSourcesForAnalysis() throws {
        let shareURLs = [
            "https://www.instagram.com/reel/C9xYz123/",
            "https://www.threads.net/@foodie/post/DC12345",
            "https://www.xiaohongshu.com/explore/66a1b2c3d4e5",
            "http://xhslink.com/a/abc123",
            "https://www.tiktok.com/@shanghai/video/7390000000",
            "https://v.douyin.com/iYabc123/",
            "https://uri.amap.com/marker?position=121.445,31.213&name=%E5%AF%8C%E6%98%A5%E5%B0%8F%E7%B1%A0",
            "https://surl.amap.com/4bCdEf",
            "https://j.map.baidu.com/12/34ab",
            "https://m.dianping.com/shopshare/k1abc234",
            "https://guide.example/shanghai-bib-gourmand",
        ]
        for urlString in shareURLs {
            XCTAssertFalse(
                SavePlaceLinkGate.rejects(
                    urlString: urlString,
                    evidence: "",
                    knownPlaceNames: [],
                    allowUnresolvedWebSources: true
                ),
                "Expected Share Extension gate to allow \(urlString)"
            )
        }
        let amapURL = try XCTUnwrap(URL(string: "https://uri.amap.com/marker?position=121.445,31.213&name=Fuchun"))
        let baiduURL = try XCTUnwrap(URL(string: "https://j.map.baidu.com/12/34ab"))
        let xhsURL = try XCTUnwrap(URL(string: "https://www.xiaohongshu.com/explore/66a1b2c3d4e5"))
        XCTAssertTrue(SavePlaceLinkGate.isMapLink(amapURL))
        XCTAssertTrue(SavePlaceLinkGate.isMapLink(baiduURL))
        XCTAssertTrue(SavePlaceLinkGate.isSupportedPlaceSourceURL(xhsURL))
        XCTAssertFalse(SavePlaceLinkGate.rejects(urlString: amapURL.absoluteString, evidence: "", knownPlaceNames: []))
    }

    private func inkPlaceNamePayload(_ name: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [["name": name]])
    }
}
