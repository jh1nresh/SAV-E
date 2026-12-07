import Foundation
import XCTest
@testable import SAVE

@MainActor
final class SavvyStarterBundleTests: XCTestCase {
    private func makePlace(
        id: String,
        savvyPlaceID: String? = nil,
        googlePlaceID: String? = nil,
        name: String,
        category: String = "food",
        lat: Double = 30.2672,
        lng: Double = -97.7431
    ) -> StarterBundlePlace {
        StarterBundlePlace(
            id: id,
            savvyPlaceID: savvyPlaceID,
            googlePlaceID: googlePlaceID,
            name: name,
            address: "123 Congress Ave, Austin, TX",
            city: "Austin",
            category: category,
            latitude: lat,
            longitude: lng,
            summary: nil,
            rating: 4.6,
            reviewCount: 500,
            sourceURL: nil,
            isZeroAdConsensus: savvyPlaceID != nil
        )
    }

    func testNormalizeCategoryHandlesCompoundFoodCafeBarCollisions() {
        XCTAssertEqual(StarterBundleFilter.normalizeCategory("barbecue_restaurant"), "food")
        XCTAssertEqual(StarterBundleFilter.normalizeCategory("bbq"), "food")
        XCTAssertEqual(StarterBundleFilter.normalizeCategory("sushi_bar"), "food")
        XCTAssertEqual(StarterBundleFilter.normalizeCategory("salad_bar"), "food")
        XCTAssertEqual(StarterBundleFilter.normalizeCategory("espresso_bar"), "cafe")
        XCTAssertEqual(StarterBundleFilter.normalizeCategory("coffee_shop"), "cafe")
        XCTAssertEqual(StarterBundleFilter.normalizeCategory("cocktail_bar"), "bar")
        XCTAssertEqual(StarterBundleFilter.normalizeCategory("wine_bar"), "bar")
        XCTAssertEqual(StarterBundleFilter.normalizeCategory("pub"), "bar")
    }

    func testChainExclusionBlocksChainsAndPreservesIndependentVenues() {
        let excluded = [
            "Starbucks",
            "Starbucks Reserve Roastery",
            "McDonald's",
            "Subway",
            "Chick-fil-A",
            "7-Eleven",
            "星巴克 台北門市",
            "瑞幸咖啡",
            "   ",
        ]
        for name in excluded {
            XCTAssertTrue(StarterBundleFilter.isExcludedChain(name), "Expected excluded chain: \(name)")
        }

        let allowed = [
            "Franklin Barbecue",
            "Houndstooth Coffee",
            "Simple Kaffa",
            "Uchi Austin",
            "Radio Coffee & Beer",
        ]
        for name in allowed {
            XCTAssertFalse(StarterBundleFilter.isExcludedChain(name), "Expected local spot allowed: \(name)")
        }
    }

    func testSelectDiverseDropsInvalidCoordsChainsDuplicatesAndBalancesCategories() {
        let candidates: [StarterBundlePlace] = [
            makePlace(id: "c1", name: "Starbucks", category: "cafe", lat: 30.267, lng: -97.743),
            makePlace(id: "c2", name: "Null Island", category: "food", lat: 0.0, lng: 0.0),
            makePlace(id: "c3", name: "NaN Spot", category: "food", lat: .nan, lng: -97.743),
            makePlace(id: "c4", name: "Out Of Bounds", category: "food", lat: 120.0, lng: -97.743),
            makePlace(id: "p1", name: "Franklin Barbecue", category: "barbecue_restaurant", lat: 30.2701, lng: -97.7313),
            makePlace(id: "p1-dup", name: "  franklin   barbecue ", category: "restaurant", lat: 30.2701, lng: -97.7313),
            makePlace(id: "p2", name: "Uchi", category: "restaurant", lat: 30.2575, lng: -97.7599),
            makePlace(id: "p3", name: "Houndstooth Coffee", category: "coffee_shop", lat: 30.2664, lng: -97.7429),
            makePlace(id: "p4", name: "Midnight Cowboy", category: "cocktail_bar", lat: 30.2672, lng: -97.7401),
        ]

        let selected = StarterBundleFilter.selectDiverse(candidates, limit: 3)
        XCTAssertEqual(selected.map(\.name), ["Franklin Barbecue", "Houndstooth Coffee", "Midnight Cowboy"])
    }

    func testCacheKeySeparatesSameNamedCitiesAtDifferentCoordinates() {
        let portlandOR = SavvyStarterBundleService.cacheKey(
            city: "Portland",
            latitude: 45.5231,
            longitude: -122.6765,
            limit: 6
        )
        let portlandME = SavvyStarterBundleService.cacheKey(
            city: "Portland",
            latitude: 43.6591,
            longitude: -70.2568,
            limit: 6
        )
        XCTAssertNotEqual(portlandOR, portlandME)

        let portlandORSame = SavvyStarterBundleService.cacheKey(
            city: "  portland ",
            latitude: 45.5210,
            longitude: -122.6710,
            limit: 6
        )
        XCTAssertEqual(portlandOR, portlandORSame)
    }

    func testToMapCandidatePreservesCoordinatesCategoryAndEvidence() {
        let item = makePlace(
            id: "gplace:austin_franklin",
            googlePlaceID: "ChIJ_franklin",
            name: "Franklin Barbecue",
            category: "barbecue_restaurant",
            lat: 30.2701,
            lng: -97.7313
        )
        let candidate = item.toMapCandidate()
        XCTAssertEqual(candidate.id, "gplace:austin_franklin")
        XCTAssertEqual(candidate.title, "Franklin Barbecue")
        XCTAssertEqual(candidate.latitude, 30.2701, accuracy: 0.0001)
        XCTAssertEqual(candidate.longitude, -97.7313, accuracy: 0.0001)
        XCTAssertEqual(candidate.category, .food)
        XCTAssertEqual(candidate.rating, 4.6)
        XCTAssertFalse(candidate.evidence.isEmpty)
    }

    func testPropertySelectDiverseInvariantsAcross250SeededTrials() {
        var state: UInt64 = 0x5A77_1234_ABCD
        func nextRand() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double((state >> 33) & 0x7FFF_FFFF) / Double(0x8000_0000)
        }

        let names = [
            "Starbucks", "McDonald's", "星巴克", "   ",
            "Franklin BBQ", "franklin   bbq", "Houndstooth Coffee", "Uchi",
            "Simple Kaffa", "Bar Mood", "Loro", "Paperboy", "Midnight Cowboy",
            "Suadero Taco", "Veracruz All Natural",
        ]
        let categories = [
            "barbecue_restaurant", "coffee_shop", "espresso_bar",
            "sushi_bar", "salad_bar", "cocktail_bar", "dessert_shop", "museum",
        ]

        for trial in 0..<250 {
            let count = Int(nextRand() * 24)
            let limit = 1 + Int(nextRand() * 12)
            let candidates = (0..<count).map { idx -> StarterBundlePlace in
                let name = names[Int(nextRand() * Double(names.count))]
                let category = categories[Int(nextRand() * Double(categories.count))]
                let bad = nextRand()
                let lat: Double = bad < 0.1 ? .nan : (bad < 0.2 ? 0 : (bad < 0.25 ? 120 : -80 + nextRand() * 160))
                let lng: Double = bad < 0.2 ? 0 : -170 + nextRand() * 340
                return makePlace(id: "\(trial)-\(idx)", name: name, category: category, lat: lat, lng: lng)
            }

            let out = StarterBundleFilter.selectDiverse(candidates, limit: limit)
            XCTAssertLessThanOrEqual(out.count, min(limit, 10))

            var seen: Set<String> = []
            for item in out {
                XCTAssertTrue(StarterBundleFilter.isUsableCoordinate(latitude: item.latitude, longitude: item.longitude))
                XCTAssertFalse(StarterBundleFilter.isExcludedChain(item.name))
                let key = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                    .split(whereSeparator: \.isWhitespace)
                    .joined(separator: " ")
                XCTAssertTrue(seen.insert(key).inserted)
            }

            // Idempotence
            let again = StarterBundleFilter.selectDiverse(out, limit: limit)
            XCTAssertEqual(again.count, out.count)
        }
    }

    func testBuild252MonochromeCopyReplacesYourWalkAndHardcodedTaipeiShanghaiCTA() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let moseySource = try String(
            contentsOf: root.appendingPathComponent("Prototypes/DatePlanDemo/Main/SavvyMoseyHomeView.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(moseySource.contains("\"Your walk\""), "Confusing 'Your walk' header should be replaced")
        XCTAssertFalse(moseySource.contains("\"Start your walk\""), "Confusing 'Start your walk' CTA should be replaced")
        XCTAssertTrue(moseySource.contains("\"Check-ins\""))

        let librarySource = try String(
            contentsOf: root.appendingPathComponent("Prototypes/DatePlanDemo/Main/LivePlanningLibrary.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(librarySource.contains("Import Taipei & Shanghai starter pack"))
        XCTAssertTrue(librarySource.contains("Get a starter bundle near you"))
        XCTAssertTrue(librarySource.contains("struct LiveStarterBundleSheet"))
        XCTAssertFalse(librarySource.contains("SaveInkPalette"))
    }
}
