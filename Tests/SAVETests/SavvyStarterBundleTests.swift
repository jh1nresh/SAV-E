import CoreLocation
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

    // MARK: - Covered Cities Catalog & Denied-Location Guidance

    private func makeCanonicalPlace(
        id: String,
        name: String,
        city: String,
        category: String = "restaurant",
        lat: Double,
        lng: Double,
        sourceCount: Int = 3
    ) -> CanonicalPlaceRecord {
        CanonicalPlaceRecord(
            savvyPlaceId: id,
            canonicalName: name,
            localizedNames: CanonicalLocalizedNames(zhHant: name, zhHans: nil, en: name),
            aliases: nil,
            category: category,
            amapTypeCode: nil,
            city: city,
            district: nil,
            address: "\(name) Ave",
            nearestTransit: nil,
            regionJurisdiction: .global,
            canonicalWgs84: CanonicalCoordinate(lat: lat, lng: lng),
            displayGcj02: nil,
            coordPrecision: "rooftop",
            externalRefs: CanonicalExternalRefs(
                amapId: nil,
                googlePlaceId: nil,
                appleMuid: nil,
                overtureId: nil,
                osmId: nil
            ),
            inboundChinaKit: nil,
            unbiasedConsensus: CanonicalSocialConsensus(
                summary: "Zero-ad consensus pick for \(name)",
                highlights: ["Local favorite"],
                caveats: [],
                antiAdBadge: CanonicalAntiAdBadge(
                    zeroPaidAds: true,
                    labelZh: "零業配",
                    labelEn: "Zero Paid Ads",
                    quarantinedCount: 0,
                    verifiedSourceCount: sourceCount
                ),
                sourceCount: sourceCount,
                creatorCount: 1,
                freshnessUpdatedAt: "2026-12-01T00:00:00Z",
                summaryEn: "Zero-ad consensus pick for \(name)"
            ),
            placeInfo: nil,
            packVersion: "test",
            updatedAt: "2026-12-01T00:00:00Z",
            socialLinks: nil
        )
    }

    func testCoveredCitiesDerivedFromCanonicalPlacesSortsDedupesAndFiltersInvalidCoords() throws {
        let records: [CanonicalPlaceRecord] = [
            // Taipei: 3 valid unique places (+ 1 duplicate ID + 2 invalid coords that must be ignored)
            makeCanonicalPlace(id: "tp-1", name: "Simple Kaffa", city: "taipei", lat: 25.0440, lng: 121.5300),
            makeCanonicalPlace(id: "tp-1", name: "Simple Kaffa Dup", city: "taipei", lat: 25.0440, lng: 121.5300),
            makeCanonicalPlace(id: "tp-2", name: "Fuhang Soy Milk", city: "Taipei", lat: 25.0442, lng: 121.5248),
            makeCanonicalPlace(id: "tp-3", name: "Din Tai Fung", city: "taipei", lat: 25.0337, lng: 121.5297),
            makeCanonicalPlace(id: "tp-zero", name: "Null Island Spot", city: "taipei", lat: 0.0, lng: 0.0),
            makeCanonicalPlace(id: "tp-nan", name: "NaN Spot", city: "taipei", lat: .nan, lng: 121.53),
            makeCanonicalPlace(id: "tp-oob", name: "OOB Spot", city: "taipei", lat: 95.0, lng: 121.53),

            // Los Angeles: 2 valid places
            makeCanonicalPlace(id: "la-1", name: "Quarter Sheets", city: "los_angeles", lat: 34.0779, lng: -118.2543),
            makeCanonicalPlace(id: "la-2", name: "Holbox", city: "Los Angeles, CA", lat: 34.0176, lng: -118.2785),

            // Austin: 2 valid places (ties with Los Angeles on count -> "austin" < "los_angeles" alphabetically)
            makeCanonicalPlace(id: "atx-1", name: "Franklin BBQ", city: "austin", lat: 30.2701, lng: -97.7313),
            makeCanonicalPlace(id: "atx-2", name: "Houndstooth", city: "austin", lat: 30.2664, lng: -97.7429),

            // Tokyo: 1 valid place
            makeCanonicalPlace(id: "tyo-1", name: "Le Nougat", city: "tokyo", lat: 35.6693, lng: 139.7649),

            // Empty / invalid-only city must be excluded
            makeCanonicalPlace(id: "empty-city", name: "Ghost", city: "   ", lat: 35.0, lng: 139.0),
            makeCanonicalPlace(id: "bad-city", name: "Bad Seoul", city: "seoul", lat: 0.0, lng: 0.0),
        ]

        let covered = StarterBundleCityPreset.coveredCities(from: records)
        XCTAssertEqual(covered.map(\.id), ["taipei", "austin", "los_angeles", "tokyo"])
        XCTAssertEqual(covered.map(\.placeCount), [3, 2, 2, 1])

        let la = try XCTUnwrap(covered.first(where: { $0.id == "los_angeles" }))
        XCTAssertEqual(la.englishName, "Los Angeles")
        XCTAssertEqual(la.chineseName, "洛杉磯")
        XCTAssertEqual(la.label(language: .english), "Los Angeles")
        XCTAssertEqual(la.label(language: .traditionalChinese), "洛杉磯")
        XCTAssertEqual(la.label(language: .simplifiedChinese), "洛杉矶")
        XCTAssertEqual(la.label(language: .japanese), "ロサンゼルス")
        XCTAssertEqual(la.label(language: .korean), "로스앤젤레스")
        XCTAssertEqual(la.placeCount, 2)
        XCTAssertEqual(la.placeCountLabel(language: .english), "2 spots")
        XCTAssertEqual(la.placeCountLabel(language: .traditionalChinese), "2 間")
        XCTAssertEqual(la.placeCountLabel(language: .simplifiedChinese), "2 家")
        XCTAssertEqual(la.placeCountLabel(language: .japanese), "2件")
        XCTAssertEqual(la.placeCountLabel(language: .korean), "2곳")
        XCTAssertEqual(la.latitude, (34.0779 + 34.0176) * 0.5, accuracy: 0.0001)
        XCTAssertEqual(la.longitude, (-118.2543 + -118.2785) * 0.5, accuracy: 0.0001)

        for city in covered {
            XCTAssertTrue(
                StarterBundleFilter.isUsableCoordinate(latitude: city.latitude, longitude: city.longitude),
                "Expected valid coordinates for \(city.id)"
            )
        }
    }

    func testCoveredCitiesFallsBackCleanlyWhenSnapshotEmptyOrInvalid() {
        let emptyFallback = StarterBundleCityPreset.coveredCities(from: [])
        XCTAssertFalse(emptyFallback.isEmpty)
        XCTAssertTrue(emptyFallback.contains(where: { $0.id == "los_angeles" }))
        XCTAssertTrue(emptyFallback.contains(where: { $0.id == "taipei" }))
        XCTAssertTrue(emptyFallback.contains(where: { $0.id == "tokyo" }))
        for city in emptyFallback {
            XCTAssertTrue(StarterBundleFilter.isUsableCoordinate(latitude: city.latitude, longitude: city.longitude))
        }

        let allInvalid = [
            makeCanonicalPlace(id: "bad-1", name: "Zero", city: "los_angeles", lat: 0, lng: 0),
            makeCanonicalPlace(id: "bad-2", name: "NaN", city: "taipei", lat: .nan, lng: .infinity),
        ]
        let invalidFallback = StarterBundleCityPreset.coveredCities(from: allInvalid)
        XCTAssertEqual(invalidFallback, emptyFallback)
    }

    func testCoveredCitiesDerivedFromBundledCanonicalSnapshotIncludesAllCoveredCitiesAndLosAngeles() throws {
        let store = CanonicalSocialConsensusStore(
            bundle: .main,
            apiBaseURL: nil,
            loadBundledSynchronously: true
        )
        XCTAssertFalse(store.places.isEmpty, "Bundled CanonicalSocialPackSnapshot.json should hydrate places")

        let covered = StarterBundleCityPreset.coveredCities(from: store.places)
        XCTAssertGreaterThanOrEqual(covered.count, 50)

        let la = try XCTUnwrap(covered.first(where: { $0.id == "los_angeles" }))
        XCTAssertEqual(la.englishName, "Los Angeles")
        XCTAssertEqual(la.chineseName, "洛杉磯")
        XCTAssertGreaterThanOrEqual(la.placeCount, 20)
        XCTAssertTrue(StarterBundleFilter.isUsableCoordinate(latitude: la.latitude, longitude: la.longitude))

        // Verify deterministic descending sort by placeCount then alphabetical id.
        for idx in 1..<covered.count {
            let prev = covered[idx - 1]
            let curr = covered[idx]
            XCTAssertGreaterThan(prev.placeCount, 0)
            XCTAssertTrue(
                prev.placeCount > curr.placeCount || (prev.placeCount == curr.placeCount && prev.id < curr.id),
                "Covered cities not deterministically sorted at index \(idx): \(prev.id)(\(prev.placeCount)) vs \(curr.id)(\(curr.placeCount))"
            )
            XCTAssertTrue(StarterBundleFilter.isUsableCoordinate(latitude: curr.latitude, longitude: curr.longitude))
        }
    }

    func testFilterCoveredCitiesSupportsBilingualAliasesAndUncoveredFallback() {
        let catalog: [StarterBundleCityPreset] = [
            StarterBundleCityPreset(id: "taipei", englishName: "Taipei", chineseName: "台北", queryCity: "Taipei", latitude: 25.0439, longitude: 121.5360, placeCount: 793, aliases: ["tpe", "臺北"]),
            StarterBundleCityPreset(id: "new_taipei", englishName: "New Taipei", chineseName: "新北", queryCity: "New Taipei", latitude: 25.0151, longitude: 121.5135, placeCount: 311, aliases: ["新北市"]),
            StarterBundleCityPreset(id: "dallas", englishName: "Dallas", chineseName: "達拉斯", queryCity: "Dallas, TX", latitude: 32.8203, longitude: -96.8027, placeCount: 67, aliases: ["dfw"]),
            StarterBundleCityPreset(id: "new_orleans", englishName: "New Orleans", chineseName: "紐奧良", queryCity: "New Orleans, LA", latitude: 29.9556, longitude: -90.0688, placeCount: 56, aliases: ["nola"]),
            StarterBundleCityPreset(id: "los_angeles", englishName: "Los Angeles", chineseName: "洛杉磯", queryCity: "Los Angeles, CA", latitude: 34.0755, longitude: -118.3143, placeCount: 20, aliases: ["la", "l.a.", "losangeles", "洛杉矶"]),
            StarterBundleCityPreset(id: "las_vegas", englishName: "Las Vegas", chineseName: "拉斯維加斯", queryCity: "Las Vegas, NV", latitude: 36.1098, longitude: -115.1744, placeCount: 21, aliases: ["vegas"]),
            StarterBundleCityPreset(id: "new_york", englishName: "New York", chineseName: "紐約", queryCity: "New York, NY", latitude: 40.7369, longitude: -73.9882, placeCount: 15, aliases: ["nyc", "纽约"]),
        ]

        // Empty / whitespace returns entire catalog in original order.
        XCTAssertEqual(StarterBundleCityPreset.filterCoveredCities(catalog, query: "", language: .english).count, catalog.count)
        XCTAssertEqual(StarterBundleCityPreset.filterCoveredCities(catalog, query: "   \t\n ", language: .traditionalChinese).count, catalog.count)

        // "LA" alias puts Los Angeles first and never falsely matches Dallas or New Orleans, LA.
        let laMatches = StarterBundleCityPreset.filterCoveredCities(catalog, query: "LA", language: .english)
        XCTAssertEqual(laMatches.first?.id, "los_angeles")
        XCTAssertFalse(laMatches.contains(where: { $0.id == "dallas" }))
        XCTAssertFalse(laMatches.contains(where: { $0.id == "new_orleans" }))

        for query in ["  l.a. ", "los angeles", "LOS ANGELES", "los_angeles", "洛杉磯", "洛杉矶"] {
            let matches = StarterBundleCityPreset.filterCoveredCities(catalog, query: query, language: .english)
            XCTAssertEqual(matches.first?.id, "los_angeles", "Expected Los Angeles first for query '\(query)'")
        }

        // Traditional/Simplified/variant Chinese and English queries for Taipei.
        for query in ["taipei", "TAIPEI", "  taipei  ", "台北", "臺北"] {
            let matches = StarterBundleCityPreset.filterCoveredCities(catalog, query: query, language: .traditionalChinese)
            XCTAssertEqual(matches.first?.id, "taipei", "Expected Taipei first for query '\(query)'")
        }

        // Exact covered city matcher routes Enter-key submission for aliases without catching uncovered queries.
        XCTAssertEqual(StarterBundleCityPreset.exactCoveredCityMatch(for: "LA", in: catalog)?.id, "los_angeles")
        XCTAssertEqual(StarterBundleCityPreset.exactCoveredCityMatch(for: "紐約", in: catalog)?.id, "new_york")
        XCTAssertEqual(StarterBundleCityPreset.exactCoveredCityMatch(for: "臺北", in: catalog)?.id, "taipei")
        XCTAssertNil(StarterBundleCityPreset.exactCoveredCityMatch(for: "Reykjavik", in: catalog))

        // Uncovered city returns empty covered-city matches so free-text search fallback triggers.
        XCTAssertTrue(StarterBundleCityPreset.filterCoveredCities(catalog, query: "Reykjavik", language: .english).isEmpty)
        XCTAssertTrue(StarterBundleCityPreset.filterCoveredCities(catalog, query: "雷克雅維克", language: .traditionalChinese).isEmpty)
        XCTAssertTrue(StarterBundleCityPreset.filterCoveredCities(catalog, query: "???", language: .english).isEmpty)
    }

    func testDeniedRestrictedAndFailedLocationStatesEmphasizeCoveredCitiesWithBilingualGuidance() {
        let denied = StarterBundleLocationMode.from(authorizationStatus: .denied)
        XCTAssertEqual(denied, .permissionDenied)
        XCTAssertTrue(denied.emphasizesCoveredCities)
        XCTAssertNotNil(denied.guidanceTitle(language: .english))
        XCTAssertNotNil(denied.guidanceTitle(language: .traditionalChinese))
        XCTAssertTrue(denied.guidanceBody(coveredCityCount: 73, language: .english)?.contains("73") == true)
        XCTAssertTrue(denied.guidanceBody(coveredCityCount: 73, language: .english)?.contains("Nothing is saved until you confirm") == true)
        XCTAssertTrue(denied.guidanceBody(coveredCityCount: 73, language: .traditionalChinese)?.contains("73") == true)
        XCTAssertTrue(denied.guidanceBody(coveredCityCount: 73, language: .traditionalChinese)?.contains("確認之前不會加入任何地點") == true)

        let restricted = StarterBundleLocationMode.from(authorizationStatus: .restricted)
        XCTAssertEqual(restricted, .permissionDenied)
        XCTAssertTrue(restricted.emphasizesCoveredCities)

        let deniedAfterPrompt = StarterBundleLocationMode.from(
            authorizationStatus: .notDetermined,
            lastError: .permissionDenied
        )
        XCTAssertEqual(deniedAfterPrompt, .permissionDenied)
        XCTAssertTrue(deniedAfterPrompt.emphasizesCoveredCities)

        let unavailable = StarterBundleLocationMode.from(
            authorizationStatus: .authorizedWhenInUse,
            lastError: .unavailable
        )
        XCTAssertEqual(unavailable, .locationUnavailable)
        XCTAssertTrue(unavailable.emphasizesCoveredCities)
        for lang in AppLanguage.allCases {
            XCTAssertFalse(denied.guidanceTitle(language: lang)?.isEmpty ?? true)
            XCTAssertTrue(denied.guidanceBody(coveredCityCount: 73, language: lang)?.contains("73") == true)
            XCTAssertFalse(denied.locateButtonTitle(language: lang).isEmpty)
            XCTAssertFalse(unavailable.guidanceTitle(language: lang)?.isEmpty ?? true)
            XCTAssertTrue(unavailable.guidanceBody(coveredCityCount: 73, language: lang)?.contains("73") == true)
            XCTAssertNotEqual(
                unavailable.locateButtonTitle(language: lang),
                StarterBundleLocationMode.ready.locateButtonTitle(language: lang)
            )
        }

        let ready = StarterBundleLocationMode.from(authorizationStatus: .authorizedWhenInUse, lastError: nil)
        XCTAssertEqual(ready, .ready)
        XCTAssertFalse(ready.emphasizesCoveredCities)
        XCTAssertNil(ready.guidanceTitle(language: .english))
        XCTAssertNil(ready.guidanceBody(coveredCityCount: 73, language: .english))
    }

    func testStarterBundleSheetPreservesUserInitiatedOpeningAndAccessibilityIdentifiers() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let librarySource = try String(
            contentsOf: root.appendingPathComponent("Prototypes/DatePlanDemo/Main/LivePlanningLibrary.swift"),
            encoding: .utf8
        )
        let requiredIdentifiers = [
            "live.starterBundle.close",
            "live.starterBundle.locate",
            "live.starterBundle.cityField",
            "live.starterBundle.search",
            "live.starterBundle.preset.",
            "live.starterBundle.confirm",
            "live.starterBundle.locationGuidance",
            "live.starterBundle.coveredCities",
            "live.starterBundle.uncoveredSearch",
        ]
        for identifier in requiredIdentifiers {
            XCTAssertTrue(librarySource.contains(identifier), "Missing accessibility identifier: \(identifier)")
        }

        // Empty-state opening must remain user-initiated (starterBundlePresented starts false).
        let mapRootSource = try String(
            contentsOf: root.appendingPathComponent("Prototypes/DatePlanDemo/Main/LivePlanningMapRoot.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(mapRootSource.contains("starterBundlePresented = false"))
    }

    func testPropertyBoundaryChecksOnWeirdStringsEmptyCityAndLimitClamping() async {
        // Limit clamping invariant: 3...10
        XCTAssertEqual(SavvyStarterBundleService.clampedLimit(-100), 3)
        XCTAssertEqual(SavvyStarterBundleService.clampedLimit(0), 3)
        XCTAssertEqual(SavvyStarterBundleService.clampedLimit(2), 3)
        XCTAssertEqual(SavvyStarterBundleService.clampedLimit(3), 3)
        XCTAssertEqual(SavvyStarterBundleService.clampedLimit(6), 6)
        XCTAssertEqual(SavvyStarterBundleService.clampedLimit(10), 10)
        XCTAssertEqual(SavvyStarterBundleService.clampedLimit(999), 10)

        // Prototype / adversarial / emoji / long strings must never crash or produce spurious matches.
        let weirdStrings = [
            "",
            "   ",
            "__proto__",
            "constructor",
            "toString",
            "../../../etc/passwd",
            "<script>alert(1)</script>",
            "🍜🏙️✨",
            "\u{200B}\u{FEFF}",
            String(repeating: "a", count: 500),
            "Los Angeles\n\t\r",
        ]
        let fallbackCatalog = StarterBundleCityPreset.fallbackDefaults
        for raw in weirdStrings {
            _ = StarterBundleCityPreset.normalizeCitySlug(raw)
            let filtered = StarterBundleCityPreset.filterCoveredCities(fallbackCatalog, query: raw, language: .english)
            XCTAssertLessThanOrEqual(filtered.count, fallbackCatalog.count)
            _ = StarterBundleCityPreset.exactCoveredCityMatch(for: raw, in: fallbackCatalog)
            let key = SavvyStarterBundleService.cacheKey(city: raw, latitude: nil, longitude: nil, limit: 6)
            XCTAssertTrue(key.hasSuffix(":l6"))
        }

        // Service limit clamping & offline bundled canonical fallback with 12 Los Angeles places.
        let categories = ["restaurant", "cafe", "dessert", "cocktail_bar", "museum", "shopping"]
        let twelveLAPlaces = (0..<12).map { idx in
            makeCanonicalPlace(
                id: "la-\(idx)",
                name: "LA Independent Spot \(idx)",
                city: "los_angeles",
                category: categories[idx % categories.count],
                lat: 34.05 + Double(idx) * 0.002,
                lng: -118.25 - Double(idx) * 0.002,
                sourceCount: 20 - idx
            )
        }
        let service = SavvyStarterBundleService(
            apiBaseURL: nil,
            canonicalPlacesProvider: { twelveLAPlaces }
        )

        // Limit below 3 clamps up to 3.
        let lowLimitBundle = await service.fetchStarterBundle(
            city: "Los Angeles, CA",
            latitude: 34.0755,
            longitude: -118.3143,
            limit: 1,
            language: .english
        )
        XCTAssertEqual(lowLimitBundle.source, .savvyConsensus)
        XCTAssertEqual(lowLimitBundle.places.count, 3)

        // Limit above 10 clamps down to 10.
        let highLimitBundle = await service.fetchStarterBundle(
            city: "Los Angeles, CA",
            latitude: 34.0755,
            longitude: -118.3143,
            limit: 25,
            language: .traditionalChinese,
            displayCityLabel: "洛杉磯"
        )
        XCTAssertEqual(highLimitBundle.source, .savvyConsensus)
        XCTAssertEqual(highLimitBundle.cityLabel, "洛杉磯")
        XCTAssertEqual(highLimitBundle.places.count, 10)

        // Empty city with no coordinates returns clean empty bundle with "Nearby" label (no crash).
        let emptyCityBundle = await service.fetchStarterBundle(
            city: "   ",
            latitude: nil,
            longitude: nil,
            limit: 6,
            language: .english
        )
        XCTAssertEqual(emptyCityBundle.cityLabel, "Nearby")
        XCTAssertTrue(emptyCityBundle.places.isEmpty)
    }

    func testCacheKeyAndBundleCacheIsolateLocalizedPlaceNamesAndSummariesAcrossLanguages() async {
        // Every supported AppLanguage must produce a distinct cache key for the same city & coordinates.
        let keys = Set(
            AppLanguage.allCases.map { lang in
                SavvyStarterBundleService.cacheKey(
                    city: "Taipei",
                    latitude: 25.0439,
                    longitude: 121.5360,
                    limit: 6,
                    language: lang
                )
            }
        )
        XCTAssertEqual(keys.count, AppLanguage.allCases.count)

        let bilingualPlace = CanonicalPlaceRecord(
            savvyPlaceId: "tp-localized-1",
            canonicalName: "興波咖啡",
            localizedNames: CanonicalLocalizedNames(
                zhHant: "興波咖啡",
                zhHans: "兴波咖啡",
                en: "Simple Kaffa"
            ),
            aliases: nil,
            category: "cafe",
            amapTypeCode: nil,
            city: "taipei",
            district: "中正區",
            address: "No. 27, Sec. 2, Zhongxiao E. Rd.",
            nearestTransit: nil,
            regionJurisdiction: .global,
            canonicalWgs84: CanonicalCoordinate(lat: 25.0440, lng: 121.5300),
            displayGcj02: nil,
            coordPrecision: "rooftop",
            externalRefs: CanonicalExternalRefs(
                amapId: nil,
                googlePlaceId: nil,
                appleMuid: nil,
                overtureId: nil,
                osmId: nil
            ),
            inboundChinaKit: nil,
            unbiasedConsensus: CanonicalSocialConsensus(
                summary: "台北必去冠軍手沖咖啡",
                highlights: ["Champion barista"],
                caveats: [],
                antiAdBadge: CanonicalAntiAdBadge(
                    zeroPaidAds: true,
                    labelZh: "零業配",
                    labelEn: "Zero Paid Ads",
                    quarantinedCount: 0,
                    verifiedSourceCount: 12
                ),
                sourceCount: 12,
                creatorCount: 4,
                freshnessUpdatedAt: "2026-12-01T00:00:00Z",
                summaryEn: "Award-winning pour-over coffee in Taipei"
            ),
            placeInfo: nil,
            packVersion: "test",
            updatedAt: "2026-12-01T00:00:00Z",
            socialLinks: nil
        )

        let service = SavvyStarterBundleService(
            apiBaseURL: nil,
            canonicalPlacesProvider: { [bilingualPlace] },
            mapKitPlacesProvider: { _, _, _, _ in [] }
        )

        let englishBundle = await service.fetchStarterBundle(
            city: "Taipei",
            latitude: 25.0439,
            longitude: 121.5360,
            limit: 6,
            language: .english,
            displayCityLabel: "Taipei"
        )
        XCTAssertEqual(englishBundle.source, .savvyConsensus)
        XCTAssertEqual(englishBundle.places.first?.name, "Simple Kaffa")
        XCTAssertEqual(englishBundle.places.first?.summary, "Award-winning pour-over coffee in Taipei")

        // Switching to Traditional Chinese on the SAME service instance must NOT return stale English cache.
        let zhHantBundle = await service.fetchStarterBundle(
            city: "Taipei",
            latitude: 25.0439,
            longitude: 121.5360,
            limit: 6,
            language: .traditionalChinese,
            displayCityLabel: "台北"
        )
        XCTAssertEqual(zhHantBundle.source, .savvyConsensus)
        XCTAssertEqual(zhHantBundle.cityLabel, "台北")
        XCTAssertEqual(zhHantBundle.places.first?.name, "興波咖啡")
        XCTAssertEqual(zhHantBundle.places.first?.summary, "台北必去冠軍手沖咖啡")

        // Switching to Simplified Chinese must return zhHans name rather than stale zhHant or English.
        let zhHansBundle = await service.fetchStarterBundle(
            city: "Taipei",
            latitude: 25.0439,
            longitude: 121.5360,
            limit: 6,
            language: .simplifiedChinese,
            displayCityLabel: "台北"
        )
        XCTAssertEqual(zhHansBundle.source, .savvyConsensus)
        XCTAssertEqual(zhHansBundle.places.first?.name, "兴波咖啡")
        XCTAssertEqual(zhHansBundle.places.first?.summary, "台北必去冠軍手沖咖啡")
    }

    func testBundledSlugMatchValidatesCoordinatesSoHomonymCitiesFallThroughToMapKit() async {
        let portlandORPlaces = [
            makeCanonicalPlace(id: "pdx-1", name: "Screen Door", city: "portland", category: "restaurant", lat: 45.5231, lng: -122.6416),
            makeCanonicalPlace(id: "pdx-2", name: "Heart Coffee", city: "portland", category: "cafe", lat: 45.5228, lng: -122.6430),
            makeCanonicalPlace(id: "pdx-3", name: "Salt & Straw", city: "portland", category: "dessert", lat: 45.5267, lng: -122.6987),
        ]
        let portlandMEMapKitFallback = [
            StarterBundlePlace(
                id: "apple:eventide",
                savvyPlaceID: nil,
                googlePlaceID: nil,
                name: "Eventide Oyster Co.",
                address: "86 Middle St, Portland, ME",
                city: "Portland, ME",
                category: "food",
                latitude: 43.6591,
                longitude: -70.2512,
                summary: nil,
                rating: nil,
                reviewCount: nil,
                sourceURL: nil,
                isZeroAdConsensus: false
            ),
            StarterBundlePlace(
                id: "apple:tandem",
                savvyPlaceID: nil,
                googlePlaceID: nil,
                name: "Tandem Coffee + Bakery",
                address: "742 Congress St, Portland, ME",
                city: "Portland, ME",
                category: "cafe",
                latitude: 43.6531,
                longitude: -70.2683,
                summary: nil,
                rating: nil,
                reviewCount: nil,
                sourceURL: nil,
                isZeroAdConsensus: false
            ),
        ]

        var mapKitCalledForCities: [String] = []
        let service = SavvyStarterBundleService(
            apiBaseURL: nil,
            canonicalPlacesProvider: { portlandORPlaces },
            mapKitPlacesProvider: { city, _, _, _ in
                mapKitCalledForCities.append(city)
                return portlandMEMapKitFallback
            }
        )

        // Portland, ME shares slug "portland" with bundled Portland, OR, but coordinates are ~4,000 km away.
        // Must reject distant Portland, OR records and fall through to Tier 3 MapKit.
        let maineBundle = await service.fetchStarterBundle(
            city: "Portland, ME",
            latitude: 43.6591,
            longitude: -70.2568,
            limit: 6,
            language: .english
        )
        XCTAssertEqual(maineBundle.source, .appleMapsNearby)
        XCTAssertEqual(Set(maineBundle.places.map(\.name)), Set(["Eventide Oyster Co.", "Tandem Coffee + Bakery"]))
        XCTAssertEqual(mapKitCalledForCities, ["Portland, ME"])

        // Portland, OR coordinates match the bundled Portland, OR metro radius and serve zero-ad consensus.
        let oregonBundle = await service.fetchStarterBundle(
            city: "Portland, OR",
            latitude: 45.5231,
            longitude: -122.6765,
            limit: 6,
            language: .english
        )
        XCTAssertEqual(oregonBundle.source, .savvyConsensus)
        XCTAssertEqual(oregonBundle.places.count, 3)
        XCTAssertTrue(oregonBundle.places.contains(where: { $0.name == "Screen Door" }))
        XCTAssertEqual(mapKitCalledForCities, ["Portland, ME"])

        // Without coordinates, bare slug or matching state/country qualifiers resolve bundled Portland, OR cleanly,
        // while conflicting qualifiers (e.g. offline "Portland, ME") must NOT return Portland, OR spots.
        for matchingQuery in ["Portland", "Portland, OR", "Portland, Oregon", "Portland, OR, USA", "Portland, US"] {
            let matchedBundle = await service.fetchStarterBundle(
                city: matchingQuery,
                latitude: nil,
                longitude: nil,
                limit: 6,
                language: .english
            )
            XCTAssertEqual(matchedBundle.source, .savvyConsensus, "Expected bundled Portland, OR for '\(matchingQuery)'")
            XCTAssertEqual(matchedBundle.places.count, 3, "Expected 3 Portland, OR places for '\(matchingQuery)'")
        }

        for conflictingQuery in ["Portland, ME", "Portland, Maine", "Portland, ME, USA", "Portland, UK"] {
            let rejectedBundle = await service.fetchStarterBundle(
                city: conflictingQuery,
                latitude: nil,
                longitude: nil,
                limit: 6,
                language: .english
            )
            XCTAssertEqual(rejectedBundle.source, .localFavorites, "Must reject bundled Portland, OR for '\(conflictingQuery)'")
            XCTAssertTrue(rejectedBundle.places.isEmpty, "Must not return Portland, OR places for '\(conflictingQuery)'")
        }

        // Direct qualifier matcher invariants across US, AU, and Taiwan cities.
        XCTAssertTrue(StarterBundleCityPreset.matchesGeographicQualifiers(query: "Melbourne, VIC", forCitySlug: "melbourne"))
        XCTAssertTrue(StarterBundleCityPreset.matchesGeographicQualifiers(query: "Melbourne, Australia", forCitySlug: "melbourne"))
        XCTAssertFalse(StarterBundleCityPreset.matchesGeographicQualifiers(query: "Melbourne, FL", forCitySlug: "melbourne"))
        XCTAssertTrue(StarterBundleCityPreset.matchesGeographicQualifiers(query: "Austin, TX", forCitySlug: "austin"))
        XCTAssertFalse(StarterBundleCityPreset.matchesGeographicQualifiers(query: "Austin, MN", forCitySlug: "austin"))
        XCTAssertTrue(StarterBundleCityPreset.matchesGeographicQualifiers(query: "Taipei, Taiwan", forCitySlug: "taipei"))
        XCTAssertFalse(StarterBundleCityPreset.matchesGeographicQualifiers(query: "Taipei, Japan", forCitySlug: "taipei"))
    }

    private func makeSocialSource(
        linkId: String,
        savvyPlaceId: String,
        url: String,
        trustTier: String,
        antiShillFlags: [String] = []
    ) -> PlaceSocialSource {
        PlaceSocialSource(
            linkId: linkId,
            savvyPlaceId: savvyPlaceId,
            canonicalUrl: url,
            platform: "threads",
            creatorId: nil,
            creatorHandle: "@localfood",
            creatorDisplayName: "Local Food",
            ownership: "third_party",
            trustTier: trustTier,
            relation: "review",
            antiShillFlags: antiShillFlags,
            viralitySignals: nil,
            evidenceQuote: "Worth the visit",
            extractedFacts: nil,
            sourceTitle: nil,
            publishedAt: "2026-12-01T00:00:00Z",
            freshnessWeight: 1.0,
            attributionRequired: nil,
            mediaRehosted: nil
        )
    }

    private func makeCanonicalPlaceWithLinks(
        id: String,
        name: String,
        city: String,
        category: String,
        lat: Double,
        lng: Double,
        links: [PlaceSocialSource]?
    ) -> CanonicalPlaceRecord {
        CanonicalPlaceRecord(
            savvyPlaceId: id,
            canonicalName: name,
            localizedNames: CanonicalLocalizedNames(zhHant: name, zhHans: nil, en: name),
            aliases: nil,
            category: category,
            amapTypeCode: nil,
            city: city,
            district: nil,
            address: "\(name) St",
            nearestTransit: nil,
            regionJurisdiction: .global,
            canonicalWgs84: CanonicalCoordinate(lat: lat, lng: lng),
            displayGcj02: nil,
            coordPrecision: "rooftop",
            externalRefs: CanonicalExternalRefs(
                amapId: nil,
                googlePlaceId: nil,
                appleMuid: nil,
                overtureId: nil,
                osmId: nil
            ),
            inboundChinaKit: nil,
            unbiasedConsensus: CanonicalSocialConsensus(
                summary: "Zero-ad pick for \(name)",
                highlights: ["Local favorite"],
                caveats: [],
                antiAdBadge: CanonicalAntiAdBadge(
                    zeroPaidAds: true,
                    labelZh: "零業配",
                    labelEn: "Zero Paid Ads",
                    quarantinedCount: 0,
                    verifiedSourceCount: 3
                ),
                sourceCount: 3,
                creatorCount: 1,
                freshnessUpdatedAt: "2026-12-01T00:00:00Z",
                summaryEn: "Zero-ad pick for \(name)"
            ),
            placeInfo: nil,
            packVersion: "test",
            updatedAt: "2026-12-01T00:00:00Z",
            socialLinks: links
        )
    }

    func testBundledStarterBundleSelectsOnlyVerifiedUnbiasedSourceURLs() async {
        let verifiedURL = "https://www.threads.net/@localfood/post/verified-1"
        let mixedPlace = makeCanonicalPlaceWithLinks(
            id: "tp-mixed-links",
            name: "Mixed Links Cafe",
            city: "taipei",
            category: "cafe",
            lat: 25.0440,
            lng: 121.5300,
            links: [
                makeSocialSource(
                    linkId: "q-1",
                    savvyPlaceId: "tp-mixed-links",
                    url: "https://example.com/quarantined",
                    trustTier: "quarantine"
                ),
                makeSocialSource(
                    linkId: "ad-1",
                    savvyPlaceId: "tp-mixed-links",
                    url: "https://example.com/sponsored",
                    trustTier: "verified_creator",
                    antiShillFlags: ["sponsored_hashtag"]
                ),
                makeSocialSource(
                    linkId: "bad-scheme",
                    savvyPlaceId: "tp-mixed-links",
                    url: "javascript:alert(1)",
                    trustTier: "verified_creator"
                ),
                makeSocialSource(
                    linkId: "ok-1",
                    savvyPlaceId: "tp-mixed-links",
                    url: "  \(verifiedURL)  ",
                    trustTier: "verified_creator"
                ),
            ]
        )

        let onlyUnverifiedPlace = makeCanonicalPlaceWithLinks(
            id: "tp-unverified-only",
            name: "All Quarantined Kitchen",
            city: "taipei",
            category: "restaurant",
            lat: 25.0445,
            lng: 121.5310,
            links: [
                makeSocialSource(
                    linkId: "q-2",
                    savvyPlaceId: "tp-unverified-only",
                    url: "https://example.com/quarantined-only",
                    trustTier: "quarantine"
                ),
                makeSocialSource(
                    linkId: "ad-2",
                    savvyPlaceId: "tp-unverified-only",
                    url: "https://example.com/shill-only",
                    trustTier: "verified_viral",
                    antiShillFlags: ["promo_code_or_affiliate_shill"]
                ),
            ]
        )

        let embeddedService = SavvyStarterBundleService(
            apiBaseURL: nil,
            canonicalPlacesProvider: { [mixedPlace, onlyUnverifiedPlace] },
            verifiedSourcesProvider: { _ in nil },
            mapKitPlacesProvider: { _, _, _, _ in [] }
        )

        let bundle = await embeddedService.fetchStarterBundle(
            city: "Taipei",
            latitude: 25.0440,
            longitude: 121.5300,
            limit: 6,
            language: .english
        )
        XCTAssertEqual(bundle.source, .savvyConsensus)

        let mixedResult = bundle.places.first(where: { $0.savvyPlaceID == "tp-mixed-links" })
        XCTAssertEqual(mixedResult?.sourceURL, verifiedURL)
        XCTAssertEqual(mixedResult?.toMapCandidate().sourceURL, verifiedURL)

        let unverifiedResult = bundle.places.first(where: { $0.savvyPlaceID == "tp-unverified-only" })
        XCTAssertNil(unverifiedResult?.sourceURL)
        XCTAssertNil(unverifiedResult?.toMapCandidate().sourceURL)

        // Store-backed quarantine eviction: if store's authoritative verifiedSources is empty,
        // starter bundle must not fall back to stale embedded links on CanonicalPlaceRecord.
        let store = CanonicalSocialConsensusStore(
            bundle: .main,
            apiBaseURL: nil,
            loadBundledSynchronously: false
        )
        let staleRecord = makeCanonicalPlaceWithLinks(
            id: "tp-evicted-links",
            name: "Evicted Link Bistro",
            city: "taipei",
            category: "restaurant",
            lat: 25.0450,
            lng: 121.5320,
            links: [
                makeSocialSource(
                    linkId: "old-ok",
                    savvyPlaceId: "tp-evicted-links",
                    url: "https://www.threads.net/@localfood/post/old-link",
                    trustTier: "verified_creator"
                ),
            ]
        )
        store.ingest(places: [staleRecord], links: [], version: "test-v1", overwrite: true)
        XCTAssertEqual(store.resolvedPlace(bySavvyID: "tp-evicted-links")?.verifiedSources.count, 1)
        let replacementQuarantined = makeSocialSource(
            linkId: "new-q",
            savvyPlaceId: "tp-evicted-links",
            url: "https://example.com/now-quarantined",
            trustTier: "quarantine"
        )
        let refreshedWithQuarantinedLink = makeCanonicalPlaceWithLinks(
            id: "tp-evicted-links",
            name: "Evicted Link Bistro",
            city: "taipei",
            category: "restaurant",
            lat: 25.0450,
            lng: 121.5320,
            links: [replacementQuarantined]
        )
        store.ingest(
            places: [refreshedWithQuarantinedLink],
            links: [],
            version: "test-v2",
            overwrite: true,
            authoritativeLinks: true
        )
        XCTAssertEqual(store.resolvedPlace(bySavvyID: "tp-evicted-links")?.verifiedSources, [])

        let storeBackedService = SavvyStarterBundleService(
            apiBaseURL: nil,
            canonicalPlacesProvider: { store.places },
            verifiedSourcesProvider: { store.resolvedPlace(bySavvyID: $0)?.verifiedSources },
            mapKitPlacesProvider: { _, _, _, _ in [] }
        )
        let evictedBundle = await storeBackedService.fetchStarterBundle(
            city: "Taipei",
            latitude: 25.0450,
            longitude: 121.5320,
            limit: 6,
            language: .english
        )
        let evictedResult = evictedBundle.places.first(where: { $0.savvyPlaceID == "tp-evicted-links" })
        XCTAssertNotNil(evictedResult)
        XCTAssertNil(evictedResult?.sourceURL)
        XCTAssertNil(evictedResult?.toMapCandidate().sourceURL)
    }
}
