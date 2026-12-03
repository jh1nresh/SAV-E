#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import Foundation
import XCTest
@testable import SAVE

/// Deterministic seeded property tests for core Savvy planning & discovery invariants.
@MainActor
final class LivePlanningInvariantPropertyTests: XCTestCase {
    private struct SplitMix64 {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func double(in range: ClosedRange<Double>) -> Double {
            let unit = Double(next() >> 11) * (1.0 / Double(1 << 53))
            return range.lowerBound + unit * (range.upperBound - range.lowerBound)
        }
        mutating func int(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(next() % span)
        }
    }

    /// Regression + property test: Eastern/Western Hemisphere symmetry and valid [-180, 180] bounds.
    func testViewportMapRegionBoundsAndHemisphereSymmetry() {
        let eastern = LivePublicDiscoveryViewport.mapRegion(
            latitude: 25.04, longitude: 90, latitudeSpan: 10, longitudeSpan: 180
        )
        XCTAssertNotNil(eastern)
        XCTAssertEqual(eastern?.west, 0)
        XCTAssertEqual(eastern?.east, 180)
        XCTAssertTrue(eastern?.contains(latitude: 25.04, longitude: 121.54) == true)

        let western = LivePublicDiscoveryViewport.mapRegion(
            latitude: 25.04, longitude: -90, latitudeSpan: 10, longitudeSpan: 180
        )
        XCTAssertNotNil(western)
        XCTAssertEqual(western?.west, -180)
        XCTAssertEqual(western?.east, 0)

        var rng = SplitMix64(state: 0x5A77_7901)
        for _ in 0..<2_000 {
            let lat = rng.double(in: -89.9...89.9)
            let lon = rng.double(in: -180...180)
            let latSpan = rng.double(in: 0.001...180)
            let lonSpan = rng.double(in: 0.001...720)
            guard let vp = LivePublicDiscoveryViewport.mapRegion(
                latitude: lat, longitude: lon, latitudeSpan: latSpan, longitudeSpan: lonSpan
            ) else {
                XCTFail("Expected valid viewport for lat=\(lat), lon=\(lon), spans=(\(latSpan), \(lonSpan))")
                continue
            }
            XCTAssertTrue((-180...180).contains(vp.west))
            XCTAssertTrue((-180...180).contains(vp.east))
            XCTAssertTrue((-90...90).contains(vp.south))
            XCTAssertTrue((-90...90).contains(vp.north))
            XCTAssertLessThan(vp.south, vp.north)
            XCTAssertTrue(vp.contains(latitude: lat, longitude: lon))
        }
    }

    func testCoverExpiryMatchesCanonicalDatesAndRejectsMalformedInput() throws {
        func cover(_ wire: String) -> LivePublicDiscoveryCover {
            LivePublicDiscoveryCover(url: "https://scontent.cdninstagram.com/fixture.jpg",
                                     expiresAt: wire, permission: "author")
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var rng = SplitMix64(state: 0xDA7E_0489)
        for _ in 0..<2_000 {
            let original = Date(timeIntervalSince1970: Double(rng.int(in: -2_208_988_800...4_102_444_800)))
            let wire = formatter.string(from: original)
            XCTAssertNotNil(cover(wire).previewURL(at: original.addingTimeInterval(-0.001), platform: "instagram"), wire)
            XCTAssertNil(cover(wire).previewURL(at: original, platform: "instagram"), wire)
        }
        for wire in ["1970-01-01T00:00:00Z", "2000-02-29T23:59:59.1Z",
                     "2000-02-29T23:59:59.12Z", "2000-02-29T23:59:59.123Z"] {
            let wholeSeconds = ISO8601DateFormatter()
            wholeSeconds.formatOptions = [.withInternetDateTime]
            let expected = try XCTUnwrap(formatter.date(from: wire) ?? wholeSeconds.date(from: wire))
            XCTAssertNotNil(cover(wire).previewURL(at: expected.addingTimeInterval(-0.001), platform: "instagram"), wire)
            XCTAssertNil(cover(wire).previewURL(at: expected, platform: "instagram"), wire)
        }
        for wire in ["", "2026", "1900-02-29T00:00:00Z", "2026-02-30T00:00:00Z",
                     "2026-13-01T00:00:00Z", "2026-01-00T00:00:00Z", "2026-01-01T24:00:00Z",
                     "2026-01-01T00:60:00Z", "2026-01-01T00:00:60Z", "0000-01-01T00:00:00Z",
                     "2026-01-01T00:00:00.Z", "2026-01-01T00:00:00.1234Z", "2026-01-01T00:00:00+00:00",
                     "2026-01-01T00:00:00z", "2026-01-01T00:00:00Z\n", "２０２６-01-01T00:00:00Z"] {
            XCTAssertNil(cover(wire).previewURL(at: .distantPast, platform: "instagram"), wire)
        }
    }

    /// Property test: Cached LiveLibraryCollection produces identical output across repeated queries.
    @MainActor
    func testLibraryCollectionCacheDeterminism() {
        let addresses = [
            "106台北市大安區忠孝東路四段100號",
            "臺北市信義區松仁路58號",
            "220新北市板橋區文化路一段188號",
            "Tokyo Shibuya-ku 1-2-3",
            ""
        ]
        let places = addresses.enumerated().map { idx, addr in
            Place(
                id: UUID(uuidString: "00000000-0000-4000-8000-00000000010\(idx)")!,
                name: "Spot \(idx)",
                address: addr,
                latitude: 25.03 + Double(idx) * 0.01,
                longitude: 121.54 + Double(idx) * 0.01,
                googlePlaceId: nil,
                category: .cafe,
                status: .wantToGo,
                rating: nil,
                note: nil,
                sourceUrl: nil,
                sourcePlatform: .other,
                coordinateSystem: .wgs84,
                sourceImageUrl: nil,
                extractedDishes: nil,
                priceRange: nil,
                recommender: nil,
                googleRating: nil,
                googlePriceLevel: nil,
                openingHours: nil,
                createdAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
        }
        let first = LiveLibraryCollection(places: places, query: "大安", regionID: nil, category: nil)
        let second = LiveLibraryCollection(places: places, query: "大安", regionID: nil, category: nil)
        XCTAssertEqual(first.matches.map(\.id), second.matches.map(\.id))
        XCTAssertEqual(first.regions.map(\.id), second.regions.map(\.id))
        XCTAssertEqual(first.matches.count, 1)
    }
    func testGalleryPreservesIdentityOrderAndProvenance() {
        var rng = SplitMix64(state: 0x6A11_E2F0)
        for trial in 0..<256 {
            let count = rng.int(in: 0...120)
            let items = (0..<count).map { index in
                SavedGalleryItem(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", index))!,
                    title: "Place \(index)", regionName: index.isMultiple(of: 2) ? "Taipei" : "Tokyo",
                    location: "Address \(index)", symbol: "mappin",
                    photoURL: URL(string: "https://example.invalid/photo-\(index).jpg"), aspectRatio: 1,
                    photoCredit: "Author \(index)", photoSource: URL(string: "https://example.invalid/source-\(index)"), markedVisited: rng.int(in: 0...1) == 1)
            }
            let input = items + Array(items.prefix(rng.int(in: 0...max(0, count))))
            let layout = SavedGalleryLayout(items: input)
            let output = layout.items
            XCTAssertEqual(Set(output.map(\.id)), Set(items.map(\.id)), "trial \(trial)")
            XCTAssertEqual(output.count, items.count, "A repeated saved identity never creates a second frame")
            XCTAssertEqual(output, items, "Cities never regroup the saved order")
            XCTAssertEqual(output.map { $0.markedVisited }, output.map { layout.itemsByID[$0.id]!.markedVisited })
            for item in items {
                XCTAssertEqual(layout.itemsByID[item.id], item, "Projection cannot mutate status or provenance")
            }
        }
    }

    func testSavedCategoryPartitionSearchAndInputOrderIndependence() {
        var rng = SplitMix64(state: 0x5017_2026)
        for trial in 0..<128 {
            let places = (0..<rng.int(in: 0...50)).map { index -> Place in
                var place = Place(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", index))!,
                    name: index.isMultiple(of: 3) ? "Coffee \(index)" : "Museum \(index)",
                    address: index.isMultiple(of: 2) ? "台北市大安區" : "台北市信義區",
                    latitude: 25.03, longitude: 121.54, googlePlaceId: nil, category: PlaceCategory.allCases[rng.int(in: 0...5)],
                    status: rng.int(in: 0...1) == 0 ? .wantToGo : .visited, rating: nil,
                    note: "private note", sourceUrl: nil, sourcePlatform: .other,
                    coordinateSystem: .wgs84, sourceImageUrl: nil, extractedDishes: nil,
                    priceRange: nil, recommender: nil, googleRating: nil, googlePriceLevel: nil,
                    openingHours: nil, createdAt: Date(timeIntervalSince1970: Double(rng.int(in: 0...5))))
                place.note = "private note \(trial)"
                return place
            }
            for query in ["", "Coffee", "大安", "No match"] {
                func projected(_ category: PlaceCategory?) -> [LiveLibraryCollection.Entry] {
                    LiveLibraryCollection(places: places, query: query, regionID: nil, category: category).matches
                }
                let all = projected(nil)
                var partition: [UUID] = []
                for category in PlaceCategory.allCases {
                    let subset = projected(category)
                    XCTAssertEqual(subset.map(\.id), all.filter { $0.place.category == category }.map(\.id))
                    partition.append(contentsOf: subset.map(\.id))
                    for entry in subset {
                        XCTAssertEqual(entry.place.status, places.first { $0.id == entry.id }?.status)

                    }
                }
                XCTAssertEqual(Set(partition), Set(all.map(\.id)))
                XCTAssertEqual(partition.count, Set(partition).count, "Each place belongs to exactly one category")
                let reversed = LiveLibraryCollection(places: Array(places.reversed()), query: query, regionID: nil, category: nil)
                XCTAssertEqual(all.map(\.id), reversed.matches.map(\.id), "Equal save times have a stable identity tie-break")
                for (earlier, later) in zip(all, all.dropFirst()) {
                    XCTAssertTrue(earlier.place.createdAt > later.place.createdAt
                        || (earlier.place.createdAt == later.place.createdAt && earlier.id.uuidString < later.id.uuidString),
                        "Newest save first, then ascending identity for ties")
                }
                XCTAssertTrue(all.allSatisfy { $0.place.note == "private note \(trial)" })
            }
        }
    }

    func testCaptureCardsUseOnlyCurrentIDsWithoutPromotingUncertainResults() {
        func candidate(_ status: String, latitude: Double? = nil) -> PlaceReviewCandidate {
            PlaceReviewCandidate(id: UUID(), captureId: nil, name: "Fixture", address: "Fixture address",
                city: nil, latitude: latitude, longitude: latitude == nil ? nil : 121.5,
                evidence: ["Source URL: https://example.invalid/post"], confidence: nil,
                missingInfo: [], status: status, createdAt: Date(timeIntervalSince1970: 1))
        }
        let valid = candidate("review", latitude: 25.03)
        let unresolved = candidate("source_only")
        let malformed = candidate("review", latitude: .nan)
        let resolved = candidate("resolved", latitude: 25.03)
        let unrelated = candidate("review", latitude: 25.03)
        let source = [unrelated, unresolved, valid, malformed, resolved]
        XCTAssertTrue(LiveCaptureResultSelection.candidates(ids: [], from: source).isEmpty)
        XCTAssertEqual(LiveCaptureResultSelection.candidates(ids: [valid.id], from: source), [valid])
        let result = LiveCaptureResultSelection.candidates(
            ids: [valid.id, unresolved.id, valid.id, resolved.id, malformed.id, UUID()], from: source)
        XCTAssertEqual(result.map(\.id), [valid.id, unresolved.id, malformed.id])
        XCTAssertFalse(result.contains { $0.id == unrelated.id })
        XCTAssertTrue(SavePlaceActionResolution(candidate: valid).confirmsMapStamp)
        XCTAssertFalse(SavePlaceActionResolution(candidate: unresolved).confirmsMapStamp)
        XCTAssertFalse(SavePlaceActionResolution(candidate: malformed).confirmsMapStamp)
        XCTAssertEqual(result.first?.evidence, valid.evidence)
        XCTAssertEqual(result[1].status, "source_only", "Opening a card never confirms an uncertain source")
        let session = LiveCaptureSession(candidateIDs: [unresolved.id, valid.id])
        XCTAssertEqual(session.next(after: unresolved.id, candidates: source)?.id, valid.id,
                       "Correcting an uncertain result keeps the next place in the capture")
        XCTAssertEqual(session.next(after: valid.id, candidates: source)?.id, unresolved.id,
                       "Explicit direct Save advances to another current result")
        XCTAssertNil(session.next(after: valid.id, candidates: [valid, resolved]))
        XCTAssertTrue(session.allowsCompletion(current: session, startedRouteID: "card-a", currentRouteID: "card-a"))
        XCTAssertFalse(session.allowsCompletion(current: nil, startedRouteID: "card-a", currentRouteID: nil))
        XCTAssertFalse(session.allowsCompletion(current: LiveCaptureSession(candidateIDs: session.candidateIDs),
                                               startedRouteID: "card-a", currentRouteID: "card-a"),
                       "A new capture with identical IDs still rejects old completion")
        XCTAssertFalse(session.allowsCompletion(current: session, startedRouteID: "card-a", currentRouteID: "card-b"))

    }

    func testOpeningSplashUsesAuthenticSavvyWordmarkAndPreservesOriginalOpening() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let saveAppURL = repoRoot.appendingPathComponent("SAV-E/App/SaveApp.swift")
        let source = try String(contentsOf: saveAppURL, encoding: .utf8)

        XCTAssertTrue(source.contains("SavvyOriginalOpening(startedAt: openingStartedAt)"),
                      "Opening splash must preserve the SavvyOriginalOpening animation")
        let brandMarker = "private struct SaveInkEntryBrand: View"
        let brandStart = try XCTUnwrap(source.range(of: brandMarker)?.lowerBound)
        let signInStart = try XCTUnwrap(source.range(of: "// MARK: - Sign In View")?.lowerBound)
        let brandBlock = String(source[brandStart..<signInStart])
        XCTAssertTrue(brandBlock.contains("Image(\"SavvyWordmark\")"),
                      "SaveInkEntryBrand must render the authentic SavvyWordmark asset")
        XCTAssertTrue(brandBlock.contains(".renderingMode(usesBrandTint ? .template : .original)"))
        XCTAssertFalse(brandBlock.contains("Text(\"S\")"),
                       "SaveInkEntryBrand must not render an extraneous S circle icon")
        XCTAssertFalse(brandBlock.contains("Text(\"Savvy\")"),
                       "SaveInkEntryBrand must not fall back to system-font Savvy text")

        let assetURL = repoRoot.appendingPathComponent("SAV-E/Resources/Assets.xcassets/SavvyWordmark.imageset/savvy-wordmark.png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: assetURL.path),
                      "SavvyWordmark image asset must exist in Assets.xcassets")
    }

}
#endif
