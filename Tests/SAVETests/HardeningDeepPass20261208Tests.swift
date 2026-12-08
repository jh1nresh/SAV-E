import Foundation
import XCTest
@testable import SAVE

@MainActor
final class HardeningDeepPass20261208Tests: XCTestCase {

    private struct SeededRNG {
        private var state: UInt64
        init(seed: UInt64) { self.state = seed }
        mutating func nextUInt64() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func nextInt(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(nextUInt64() % span)
        }
        mutating func pick<T>(_ items: [T]) -> T {
            items[nextInt(in: 0...(items.count - 1))]
        }
    }

    // MARK: - Pillar 3 & 4: Coordinate Invariant Across All LiveMapPlace Candidate Factories

    func testProperty_LiveMapPlaceFactoriesNeverAcceptNonFiniteOutOfRangeOrNonWGS84Coordinates() {
        let invalidPairs: [(Double, Double)] = [
            (.nan, 121.54),
            (25.04, .nan),
            (.nan, .nan),
            (.infinity, 121.54),
            (-.infinity, 121.54),
            (25.04, .infinity),
            (25.04, -.infinity),
            (90.0001, 121.54),
            (-90.0001, 121.54),
            (25.04, 180.0001),
            (25.04, -180.0001),
            (0, 0),
        ]
        let listID = UUID()

        for (idx, (lat, lng)) in invalidPairs.enumerated() {
            let item = SaveListItem(
                id: UUID(),
                source: .mapCandidate,
                sourceID: "bad-\(idx)",
                title: "Bad Coord \(idx)",
                subtitle: "Taipei",
                latitude: lat,
                longitude: lng,
                category: .food,
                rating: nil,
                reviewCount: nil,
                sourceURL: nil,
                photoURLs: [],
                note: nil,
                addedByDisplayName: "",
                addedAt: Date(),
                extraPlaceIds: nil,
                coordinateSystem: .wgs84,
                locationProvider: .googlePlaces,
                providerMapUrl: nil,
                googlePlaceId: "ChIJ_bad_\(idx)"
            )
            XCTAssertNil(
                LiveMapPlace.shared(item, listID: listID),
                "LiveMapPlace.shared must reject invalid coordinates (\(lat), \(lng))"
            )

            let post = SharedPlacePost(
                id: UUID(),
                name: "Bad Post \(idx)",
                address: "Taipei",
                latitude: lat,
                longitude: lng,
                google_place_id: "ChIJ_post_\(idx)",
                coordinate_system: .wgs84,
                location_provider: .googlePlaces,
                provider_place_id: "ChIJ_post_\(idx)",
                provider_map_url: nil,
                category: "food",
                status: .wantToGo,
                stars: nil,
                caption: nil,
                shared_at: "2026-12-08T00:00:00Z",
                author_id: "u1",
                author_name: "Friend",
                author_handle: "friend",
                author_avatar_url: nil,
                visible_to_followers: true,
                photo_count: nil,
                photo_version: nil
            )
            XCTAssertNil(
                LiveMapPlace.sharedPost(post),
                "LiveMapPlace.sharedPost must reject invalid coordinates (\(lat), \(lng))"
            )

            let canonicalRecord = CanonicalPlaceRecord(
                savvyPlaceId: "svp_taipei_bad_\(idx)",
                canonicalName: "Bad Canonical \(idx)",
                localizedNames: nil,
                aliases: nil,
                category: "food",
                amapTypeCode: nil,
                city: "taipei",
                district: nil,
                address: "Taipei",
                nearestTransit: nil,
                regionJurisdiction: .tw,
                canonicalWgs84: CanonicalCoordinate(lat: lat, lng: lng),
                displayGcj02: nil,
                coordPrecision: "exact",
                externalRefs: CanonicalExternalRefs(amapId: nil, googlePlaceId: nil, appleMuid: nil, overtureId: nil, osmId: nil),
                inboundChinaKit: nil,
                unbiasedConsensus: CanonicalSocialConsensus(
                    summary: "s",
                    highlights: [],
                    caveats: [],
                    antiAdBadge: CanonicalAntiAdBadge(zeroPaidAds: true, labelZh: "", labelEn: "", quarantinedCount: 0, verifiedSourceCount: 0),
                    sourceCount: 0,
                    creatorCount: 0,
                    platformBreakdown: nil,
                    freshnessUpdatedAt: "2026-12-08T00:00:00Z",
                    freshnessScore: nil,
                    summaryEn: nil,
                    highlightsEn: nil,
                    caveatsEn: nil,
                    mustOrder: nil
                ),
                placeInfo: nil,
                packVersion: "v1",
                updatedAt: "2026-12-08T00:00:00Z",
                socialLinks: nil
            )
            XCTAssertNil(
                LiveMapPlace.canonicalDiscovery(ResolvedPlaceConsensus(place: canonicalRecord, verifiedSources: [])),
                "LiveMapPlace.canonicalDiscovery must reject invalid coordinates (\(lat), \(lng))"
            )
        }
    }

    // MARK: - Pillar 3 & 4: JSON Envelope Unwrap Escape Ordering & Zero-Leak Invariant (#588/#609)

    func testProperty_UnwrapJSONEnvelopeHandlesEscapedBackslashesAndNeverLeaksEnvelopeKeys() {
        // Direct counterexample: truncated JSON envelope containing literal `\\n` (escaped backslash + 'n')
        // Previously `.replacingOccurrences(of: "\\n", with: "\n")` ran before `"\\\\"` and turned `\\n` into `\` + newline!
        let truncatedWithEscapedBackslash = #"{"answer":"Path C:\\new\\taipei\nLine 2 \"quoted\"","matchedPlaceIds":["abc""#
        let unwrapped = LiveGroundedAssistantClient.unwrapJSONEnvelopeAnswerIfNeeded(truncatedWithEscapedBackslash)
        XCTAssertEqual(unwrapped, "Path C:\\new\\taipei\nLine 2 \"quoted\"")
        XCTAssertFalse(unwrapped.contains("\"matchedPlaceIds\""))
        XCTAssertFalse(unwrapped.contains("\"taxiCard\""))

        var rng = SeededRNG(seed: 0x5A771_6410)
        let fragments = [
            "Try Din Tai Fung",
            "Path C:\\\\new\\\\spot",
            "Line1\\nLine2\\tTabbed",
            "Say \\\"hello\\\" to staff",
            "台北市大安區仁愛路四段",
            "Open 11:00–21:00",
        ]

        for trial in 0..<80 {
            let body = (0..<3).map { _ in rng.pick(fragments) }.joined(separator: " ")
            let fenced = trial % 2 == 0
            let truncated = trial % 3 == 0
            let rawEnvelope: String
            if truncated {
                rawEnvelope = #"{"answer":""# + body + #"","matchedPlaceIds":["id_1""#
            } else {
                rawEnvelope = #"{"answer":""# + body + #"","matchedPlaceIds":[],"taxiCard":null}"#
            }
            let input = fenced ? "```json\n\(rawEnvelope)\n```" : rawEnvelope
            let output = LiveGroundedAssistantClient.unwrapJSONEnvelopeAnswerIfNeeded(input)
            XCTAssertFalse(output.isEmpty, "Trial \(trial) returned empty string unexpectedly")
            XCTAssertFalse(output.contains("\"matchedPlaceIds\""), "Trial \(trial) leaked matchedPlaceIds")
            XCTAssertFalse(output.contains("\"taxiCard\""), "Trial \(trial) leaked taxiCard")
            if body.contains("C:\\\\new\\\\spot") {
                XCTAssertTrue(output.contains("C:\\new\\spot"), "Trial \(trial) mangled escaped backslash before n: \(output)")
            }
        }
    }

    // MARK: - Pillar 1 & 4: SupabaseDateCoding Round-Trip Invariant & Measured Speedup

    func testProperty_SupabaseDateCodingRoundTripAndMeasuredSpeedup() {
        var rng = SeededRNG(seed: 0xDA7E_2026)
        let baselineISO = ISO8601DateFormatter()
        baselineISO.formatOptions = [.withInternetDateTime]

        // 1. Round-trip & fractional-second equivalence across 100 timestamps
        for _ in 0..<100 {
            let epoch = TimeInterval(rng.nextInt(in: 1_577_836_800...1_893_456_000))
            let date = Date(timeIntervalSince1970: epoch)
            let formatted = SupabaseDateCoding.isoString(from: date)
            XCTAssertEqual(formatted, baselineISO.string(from: date))
            let reparsed = SupabaseDateCoding.parseISO(formatted)
            XCTAssertEqual(reparsed, date)

            // Fractional-second Postgres format
            let fracString = formatted.replacingOccurrences(of: "Z", with: ".250Z")
            let fracDate = SupabaseDateCoding.parseISO(fracString)
            XCTAssertNotNil(fracDate)
            if let fracDate {
                XCTAssertEqual(fracDate.timeIntervalSince1970, epoch + 0.25, accuracy: 0.002)
            }

            // Calendar day round-trip
            let dayStr = SupabaseDateCoding.dayString(from: date)
            XCTAssertEqual(dayStr.count, 10)
            XCTAssertNotNil(SupabaseDateCoding.parseDay(dayStr))
        }

        // Invalid strings fail cleanly without crashing
        for bad in ["", "   ", "not-a-date", "2026-99-99T99:99:99Z"] {
            XCTAssertNil(SupabaseDateCoding.parseISO(bad))
            XCTAssertNil(SupabaseDateCoding.parseDay(bad))
        }

        // 2. Measured before vs after benchmark (2,000 parses: fresh ISO8601DateFormatter vs cached SupabaseDateCoding)
        let samples = (0..<2000).map { i in "2026-12-08T10:\(String(format: "%02d", i % 60)):\(String(format: "%02d", (i / 60) % 60)).123Z" }

        let t0 = CFAbsoluteTimeGetCurrent()
        var baselineCount = 0
        for s in samples {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if (f.date(from: s) ?? ISO8601DateFormatter().date(from: s)) != nil { baselineCount += 1 }
        }
        let baselineMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0

        let t1 = CFAbsoluteTimeGetCurrent()
        var cachedCount = 0
        for s in samples {
            if SupabaseDateCoding.parseISO(s) != nil { cachedCount += 1 }
        }
        let cachedMs = (CFAbsoluteTimeGetCurrent() - t1) * 1000.0

        XCTAssertEqual(baselineCount, 2000)
        XCTAssertEqual(cachedCount, 2000)
        let speedup = baselineMs / max(cachedMs, 0.001)
        print(String(format: "[BENCH] SupabaseDateCoding x2000: baseline=%.2fms cached=%.2fms speedup=%.1fx", baselineMs, cachedMs, speedup))
        XCTAssertLessThan(cachedMs, baselineMs, "Cached SupabaseDateCoding must be strictly faster than per-call formatter allocation")
    }
}
