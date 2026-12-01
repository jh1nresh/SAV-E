#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import XCTest
@testable import SAV_E

/// Deterministic seeded property tests for core Savvy planning & discovery invariants.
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
        // Explicit regression for the previously broken Eastern Hemisphere counterexample.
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
            // Center point must always be contained in its own viewport.
            XCTAssertTrue(vp.contains(latitude: lat, longitude: lon))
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
                name: "Spot \(idx)",
                address: addr,
                latitude: 25.03 + Double(idx) * 0.01,
                longitude: 121.54 + Double(idx) * 0.01,
                category: .cafe
            )
        }
        let first = LiveLibraryCollection(places: places, query: "大安", regionID: nil, category: nil)
        let second = LiveLibraryCollection(places: places, query: "大安", regionID: nil, category: nil)
        XCTAssertEqual(first.matches.map(\.id), second.matches.map(\.id))
        XCTAssertEqual(first.regions.map(\.id), second.regions.map(\.id))
        XCTAssertEqual(first.matches.count, 1)
    }
}
#endif
