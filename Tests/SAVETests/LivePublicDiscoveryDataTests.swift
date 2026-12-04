#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import Foundation
import XCTest
@testable import SAVE

/// Redacted wire fixtures only: no transport, account, imagery or saved-place writes.
@MainActor
final class LivePublicDiscoveryDataTests: XCTestCase {
    func testAtlasCrosswalkOnlySuppliesExactReviewedIdentity() throws {
        let row: [String: Any] = ["placeId": "poi/node/123", "provider": "apple_maps",
                                  "providerPlaceID": "branch-one", "method": "reviewed"]
        func data(_ rows: [[String: Any]]) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "expiresAt": "2000-01-01T00:00:00Z",
                                                         "venues": rows, "verifiedPins": []])
        }
        XCTAssertEqual(LivePublicDiscoveryVenueKey.pocketCity("poi/node/123", data: try data([row])),
                       LivePublicDiscoveryVenueKey(provider: "apple_maps", id: "branch-one"))
        XCTAssertNil(LivePublicDiscoveryVenueKey.pocketCity("poi/node/124", data: try data([row])))
        XCTAssertNil(LivePublicDiscoveryVenueKey.pocketCity("poi/node/123", data: try data([row, row])))
        var unreviewed = row; unreviewed["method"] = "name_only"
        XCTAssertNil(LivePublicDiscoveryVenueKey.pocketCity("poi/node/123", data: try data([unreviewed])))
        var exact = row; exact["method"] = "name_address_coordinates"
        XCTAssertEqual(LivePublicDiscoveryVenueKey.pocketCity("poi/node/123", data: try data([exact])),
                       LivePublicDiscoveryVenueKey(provider: "apple_maps", id: "branch-one"))
        var conflicting = exact; conflicting["providerPlaceID"] = "other-branch"
        XCTAssertNil(LivePublicDiscoveryVenueKey.pocketCity("poi/node/123", data: try data([exact, conflicting])))
    }

    private let now = Date(timeIntervalSince1970: 1_794_657_600) // 2026-11-14 12:00 UTC
    private let revision = String(repeating: "a", count: 64)
    private let cursor = String(repeating: "c", count: 43)

    func testCamelCaseWireRoundTripCreatesOnlyValidatedPublicVenue() throws {
        let raw = try decode(page())
        let decoded = try JSONDecoder().decode(LivePublicDiscoveryPage.self, from: JSONEncoder().encode(raw))
        let result = try decoded.validated(at: now)
        XCTAssertEqual(result.posts.count, 1)
        XCTAssertEqual(result.venues.first?.id, "apple_maps:fixture-venue")
        XCTAssertEqual(result.venues.first?.posts.first?.authorName, "Fixture publisher")
        XCTAssertEqual(result.expiresAt, now.addingTimeInterval(300))
        XCTAssertNil(result.posts.first?.publishedAt, "Verification time cannot invent a publication date")
        XCTAssertNil(result.posts.first?.cover)
    }

    func testVenueHighlightsRemainLimitedWithoutDroppingOtherOriginals() throws {
        let first = post(id: "Highlight", overrides: ["highlightRank": 1])
        let second = post(id: "Second", overrides: ["highlightRank": 2])
        let dated = post(id: "Dated", overrides: ["publishedAt": timestamp(now.addingTimeInterval(-3_600))])
        let undated = post(id: "Unknown")
        let result = try decode(page(posts: [undated, dated, second, first])).validated(at: now)
        XCTAssertEqual(result.venues.first?.postsByHighlight.map(\.id), ["threads:Highlight", "threads:Second", "threads:Dated", "threads:Unknown"])
        XCTAssertEqual(result.venues.first?.posts.count, 4)
        XCTAssertThrowsError(try decode(page(posts: [first, post(id: "Bad", overrides: ["highlightRank": 1])])).validated(at: now))
        XCTAssertThrowsError(try decode(page(posts: [post(id: "Invalid", overrides: ["highlightRank": 4])])).validated(at: now))
    }

    func testVenueHighlightsKeepBothPlatformsAfterRankedPostExpires() throws {
        func instagram(_ id: String, rank: Int? = nil) -> [String: Any] {
            var overrides: [String: Any] = [
                "id": "instagram:\(id)", "platform": "instagram",
                "sourceURL": "https://www.instagram.com/p/\(id)/"
            ]
            if let rank { overrides["highlightRank"] = rank }
            return post(overrides: overrides)
        }
        let rows = [instagram("First", rank: 1), instagram("Second", rank: 2),
                    instagram("Third"), post(id: "Survivor")]
        let page = try decode(page(posts: rows)).validated(at: now)
        let venue = try XCTUnwrap(page.venues.first)
        XCTAssertEqual(venue.highlightedPosts.map(\.id), ["instagram:First", "instagram:Second", "threads:Survivor"])
        XCTAssertEqual(venue.postsByHighlight.count, 4)
    }

    func testPublicationCalendarDateRoundTripsAndOrdersWithoutInventingTime() throws {
        let day = post(id: "Calendar", overrides: ["publishedOn": "2026-11-13"])
        let older = post(id: "Exact", overrides: ["publishedAt": "2026-11-12T23:59:59Z"])
        let raw = try decode(page(posts: [post(id: "Unknown"), older, day]))
        let roundTrip = try JSONDecoder().decode(LivePublicDiscoveryPage.self, from: JSONEncoder().encode(raw))
        let result = try roundTrip.validated(at: now)
        let ordered = try XCTUnwrap(result.venues.first?.postsByHighlight)
        XCTAssertEqual(ordered.map(\.id), ["threads:Calendar", "threads:Exact", "threads:Unknown"])
        XCTAssertEqual(ordered.first?.publishedOn, "2026-11-13")
        XCTAssertNil(ordered.first?.publishedAt)
        XCTAssertEqual(ordered.first?.formattedPublicationDay(locale: Locale(identifier: "en_US")), "Nov 13, 2026")
        XCTAssertNil(ordered.last?.formattedPublicationDay(locale: Locale(identifier: "en_US")))
    }

    func testCalendarPublicationDateRejectsInvalidAndConflictingValues() throws {
        for overrides: [String: Any] in [
            ["publishedOn": "2026-02-30"],
            ["publishedOn": "2026-11-15"],
            ["publishedOn": "2026-11-13T00:00:00Z"],
            ["publishedOn": "2026-11-13", "publishedAt": "2026-11-13T00:00:00Z"]
        ] {
            XCTAssertThrowsError(try decode(page(posts: [post(overrides: overrides)])).validated(at: now))
        }
    }

    func testRecentTopicsCountDifferentAccountsAtTheExactBranch() throws {
        let boundary = now.addingTimeInterval(-30 * 86_400)
        let current = timestamp(now)
        var otherBranch = place()
        otherBranch["providerPlaceID"] = "fixture-other-branch"
        otherBranch["name"] = "Other Fixture Cafe"

        let posts = [
            post(id: "First", overrides: ["publishedAt": timestamp(boundary)]),
            post(id: "Repeated", overrides: ["publishedAt": timestamp(boundary), "authorHandle": "FIXTURE"]),
            post(id: "Other", overrides: [
                "id": "instagram:Other", "platform": "instagram",
                "sourceURL": "https://www.instagram.com/p/Other/",
                "publishedAt": current, "authorHandle": "another"
            ]),
            post(id: "Stale", overrides: [
                "sourceURL": "https://www.threads.com/@old/post/Stale",
                "publishedAt": timestamp(boundary.addingTimeInterval(-60)), "authorHandle": "old"
            ]),
            post(id: "WrongAccount", overrides: ["publishedAt": current, "authorHandle": "other_publisher"]),
            post(id: "InvalidAccount", overrides: [
                "id": "instagram:InvalidAccount", "platform": "instagram",
                "sourceURL": "https://www.instagram.com/p/InvalidAccount/",
                "publishedAt": current, "authorHandle": "Invalid handle"
            ]),
            post(id: "Undated", overrides: ["authorHandle": "undated"]),
            post(id: "Anonymous", overrides: ["publishedAt": current, "authorHandle": NSNull()]),
            post(id: "SameCoordinates", overrides: [
                "sourceURL": "https://www.threads.com/@unrelated/post/SameCoordinates",
                "publishedAt": current, "authorHandle": "unrelated", "place": otherBranch
            ])
        ]
        let result = try decode(page(posts: posts)).validated(at: now)
        let cafe = try XCTUnwrap(result.venues.first { $0.place.providerPlaceID == "fixture-venue" })
        let other = try XCTUnwrap(result.venues.first { $0.place.providerPlaceID == "fixture-other-branch" })
        XCTAssertEqual(cafe.recentTopicAccountCount(at: now), 2)
        XCTAssertNil(cafe.recentTopicAccountCount(at: now.addingTimeInterval(1)))
        XCTAssertNil(cafe.recentTopicAccountCount(at: now.addingTimeInterval(-1)))
        XCTAssertNil(other.recentTopicAccountCount(at: now))

        let pins = try [cafe, other].map { try XCTUnwrap(LiveMapPlace.discovery($0)) }
        let groups = LiveExplorePinGroup.group(pins)
        XCTAssertEqual(groups.count, 1)
        let group = try XCTUnwrap(groups.first)
        XCTAssertEqual(group.pins.map(\.id), pins.map(\.id))
        XCTAssertEqual(group.pins.map(\.place.name), ["Fixture Cafe", "Other Fixture Cafe"])
        XCTAssertEqual(group.pins.map { group.selectionTitle(for: $0) }, ["Fixture Cafe", "Other Fixture Cafe"])
    }

    func testCoLocatedBranchesWithTheSameNameHaveDistinctChoices() throws {
        var otherBranch = place()
        otherBranch["providerPlaceID"] = "fixture-other-branch"
        otherBranch["address"] = "1 Fixture Street, level 2"
        let rows = [post(), post(id: "OtherBranch", overrides: ["place": otherBranch])]
        let venues = try decode(page(posts: rows)).validated(at: now).venues
        let pins = try venues.map { try XCTUnwrap(LiveMapPlace.discovery($0)) }
        let group = try XCTUnwrap(LiveExplorePinGroup.group(pins).first)
        XCTAssertEqual(Set(group.pins.map { group.selectionTitle(for: $0) }), [
            "Fixture Cafe · 1 Fixture Street", "Fixture Cafe · 1 Fixture Street, level 2"
        ])
    }

    func testExactGoogleAliasRejectsOtherBranchesAndCannotEnterExplore() throws {
        let key = try XCTUnwrap(LivePublicDiscoveryVenueKey(provider: "google_places", id: "ChIJExact"))
        let alias = ["googlePlaceID": "ChIJExact", "provider": "apple_maps", "providerPlaceID": "fixture-venue"]
        let raw = try decode(page(overrides: ["googlePlaceMatch": alias]))
        XCTAssertEqual(try raw.validated(at: now, venue: key).venues.map(\.id), ["apple_maps:fixture-venue"])
        XCTAssertThrowsError(try raw.validated(at: now))
        let otherGoogle = try XCTUnwrap(LivePublicDiscoveryVenueKey(provider: "google_places", id: "ChIJOther"))
        XCTAssertThrowsError(try raw.validated(at: now, venue: otherGoogle))

        var other = place()
        other["providerPlaceID"] = "fixture-other"
        let sameCoordinates = post(id: "WrongBranch", overrides: ["place": other])
        let forged = try decode(page(posts: [sameCoordinates], overrides: ["googlePlaceMatch": alias]))
        XCTAssertThrowsError(try forged.validated(at: now, venue: key))
        XCTAssertThrowsError(try decode(page()).validated(at: now, venue: key))
    }

    func testExplicitlyReviewedOriginalMayAppearAtTwoExactVenues() throws {
        var sameCoordinateBranch = place()
        sameCoordinateBranch["provider"] = "google_places"
        sameCoordinateBranch["providerPlaceID"] = "ChIJOther"
        sameCoordinateBranch["name"] = "Other Fixture Cafe"
        let a = post(overrides: ["multiVenue": true, "highlightRank": 1])
        let b = post(overrides: ["multiVenue": true, "highlightRank": 2, "place": sameCoordinateBranch])
        let validated = try decode(page(posts: [a, b])).validated(at: now)
        XCTAssertEqual(validated.venues.map(\.id), ["apple_maps:fixture-venue", "google_places:ChIJOther"])
        XCTAssertEqual(validated.venues.map { $0.posts.first?.highlightRank }, [1, 2])
        for invalid in [
            post(overrides: ["place": sameCoordinateBranch]),
            post(overrides: ["multiVenue": true, "place": sameCoordinateBranch, "authorHandle": "wrong"]),
            post(overrides: ["multiVenue": true, "place": sameCoordinateBranch, "publishedOn": "2026-11-10"])
        ] {
            XCTAssertThrowsError(try decode(page(posts: [a, invalid])).validated(at: now))
        }
        XCTAssertThrowsError(try decode(page(posts: [a, a])).validated(at: now))
    }

    func testMalformedSchemaDatesFreshnessAndPublicBoundaryFailClosed() throws {
        for overrides: [String: Any] in [
            ["schemaVersion": 2], ["indexRevision": "not-a-revision"],
            ["generatedAt": "not-a-date"], ["generatedAt": timestamp(now.addingTimeInterval(1))],
            ["generatedAt": timestamp(now.addingTimeInterval(-86_401))],
            ["expiresAt": timestamp(now)], ["expiresAt": timestamp(now.addingTimeInterval(301))]
        ] {
            XCTAssertThrowsError(try decode(page(overrides: overrides)).validated(at: now))
        }
        for overrides: [String: Any] in [
            ["visibility": "friends"], ["visibility": "private"], ["locationEvidence": "inferred"],
            ["verifiedAt": timestamp(now.addingTimeInterval(1))],
            ["verifiedAt": timestamp(now.addingTimeInterval(-86_401))],
            ["verifiedAt": timestamp(now.addingTimeInterval(-86_300))], // Page outlives source check.
            ["publishedAt": timestamp(now.addingTimeInterval(1))],
            ["title": String(repeating: "x", count: 161)], ["authorName": String(repeating: "x", count: 81)]
        ] {
            XCTAssertThrowsError(try decode(page(posts: [post(overrides: overrides)])).validated(at: now))
        }
        var missing = post(); missing.removeValue(forKey: "sourceURL")
        XCTAssertThrowsError(try decode(page(posts: [missing])))
        var wrongType = post(); wrongType["verifiedAt"] = 123
        XCTAssertThrowsError(try decode(page(posts: [wrongType])))
    }

    func testCanonicalSourcesRejectProfilesShortLinksTokensAndWrongIdentity() throws {
        let cases = [
            ("instagram", "Ab_C", "https://instagram.com/reels/Ab_C?utm_source=fixture#view", "https://www.instagram.com/reel/Ab_C/"),
            ("threads", "FixtureA", "https://threads.net/@fixture/post/FixtureA?igshid=fixture#view", "https://www.threads.com/@fixture/post/FixtureA"),
            ("xiaohongshu", "abcdef0123456789abcdef01", "https://xiaohongshu.com/discovery/item/ABCDEF0123456789ABCDEF01", "https://www.xiaohongshu.com/explore/abcdef0123456789abcdef01")
        ]
        for (platform, id, url, expected) in cases {
            let result = try decode(page(posts: [post(overrides: ["id": "\(platform):\(id)", "platform": platform, "sourceURL": url])])).validated(at: now)
            XCTAssertEqual(result.posts.first?.sourceURL, expected)
            XCTAssertEqual(result.posts.first?.sourceLink?.absoluteString, expected)
        }
        for url in ["https://threads.com/@fixture", "https://threads.com/login", "https://threads.com/search?q=cafe",
                    "https://threads.com.evil.invalid/@fixture/post/FixtureA", "https://user:pass@threads.com/@fixture/post/FixtureA",
                    "http://threads.com/@fixture/post/FixtureA", "https://threads.com/@fixture/post/FixtureA?access_token=fixture",
                    "https://threads.com/@fixture/post/FixtureA#access_token=fixture", "https://threads.com/@fixture/post/FixtureA?auth=fixture",
                    "https://threads.com/@fixture/post/FixtureA?key=fixture", "https://xhslink.com/fixture",
                    "https://threads.com/@fixture/post/FixtureA/extra", "https://threads.com/@fixture/post/Fixture%2FA"] {
            XCTAssertThrowsError(try decode(page(posts: [post(overrides: ["sourceURL": url])])).validated(at: now), url)
        }
        XCTAssertThrowsError(try decode(page(posts: [post(overrides: ["id": "threads:different"])])).validated(at: now))
    }

    func testOptionalAttributionStaysUnknownAndIncompletePagesAreNotFullCoverage() throws {
        let result = try decode(page(posts: [post(overrides: ["authorName": NSNull(), "authorHandle": NSNull()])])).validated(at: now)
        XCTAssertNil(result.posts.first?.authorName)
        XCTAssertNil(result.posts.first?.authorHandle)
        XCTAssertEqual(result.coverage.first?.indexedPostCount, 10)
        XCTAssertEqual(result.posts.count, 1, "An incomplete page need not contain every indexed post")
        let emptyCoverage = ["instagram", "threads", "xiaohongshu"].map {
            ["platform": $0, "status": "not_connected", "indexedPostCount": 0] as [String: Any]
        }
        XCTAssertTrue(try decode(page(posts: [], overrides: ["coverage": emptyCoverage])).validated(at: now).venues.isEmpty)
        XCTAssertThrowsError(try decode(page(overrides: ["coverage": emptyCoverage])).validated(at: now))
        XCTAssertThrowsError(try decode(page(overrides: ["coverage": Array(emptyCoverage.prefix(2))])).validated(at: now))
        var duplicate = emptyCoverage; duplicate[2] = duplicate[0]
        XCTAssertThrowsError(try decode(page(posts: [], overrides: ["coverage": duplicate])).validated(at: now))
    }

    func testCoverGrantsExpiryHostAndPlatformAreEnforcedWithoutLosingPublicPost() throws {
        let good = cover()
        let accepted = try decode(page(posts: [post(overrides: ["cover": good])])).validated(at: now)
        XCTAssertEqual(accepted.expiresAt, now.addingTimeInterval(60), "Page cannot expose a cover after its preview grant expires")
        XCTAssertNotNil(accepted.posts.first?.cover?.previewURL(at: now, platform: "threads"))
        XCTAssertNil(accepted.posts.first?.cover?.previewURL(at: now.addingTimeInterval(60), platform: "threads"))
        for overrides: [String: Any] in [
            ["permission": "unknown"], ["expiresAt": timestamp(now)], ["expiresAt": "invalid"],
            ["url": "https://127.0.0.1/photo.jpg"], ["url": "https://cdninstagram.com.evil.invalid/photo.jpg"],
            ["url": "http://scontent.cdninstagram.com/photo.jpg"], ["url": "https://u:p@scontent.cdninstagram.com/photo.jpg"],
            ["url": "https://scontent.cdninstagram.com/photo.jpg?api_key=fixture"],
            ["url": "https://sns-webpic-qc.xhscdn.com/photo.jpg"], ["url": "https://api.xiaohongshu.com/photo.jpg"]
        ] {
            var invalid = good; overrides.forEach { invalid[$0.key] = $0.value }
            let result = try decode(page(posts: [post(overrides: ["cover": invalid])])).validated(at: now)
            XCTAssertEqual(result.posts.count, 1)
            XCTAssertNil(result.posts.first?.cover, "Rejected post cover must remain explicitly missing")
        }
        XCTAssertNotNil(LivePublicDiscoveryCover.validatedURL("https://sns-webpic-qc.xhscdn.com/photo.jpg", platform: "xiaohongshu"))
        XCTAssertNil(LivePublicDiscoveryCover.validatedURL("https://www.xiaohongshu.com/explore/fixture", platform: "xiaohongshu"))
        XCTAssertNil(LivePublicDiscoveryCover.validatedURL("https://scontent.fbcdn.net/photo.jpg", platform: "unknown"))
    }

    func testViewportHandlesDatelineAndRejectsInvalidBoundsOrOutOfRequestRecords() throws {
        let crossing = try LivePublicDiscoveryViewport(west: 170, south: -20, east: -170, north: 20)
        XCTAssertTrue(crossing.contains(latitude: 0, longitude: 179))
        XCTAssertTrue(crossing.contains(latitude: 0, longitude: -179))
        XCTAssertFalse(crossing.contains(latitude: 0, longitude: 0))
        XCTAssertEqual(try LivePublicDiscoveryViewport(west: -0.0, south: -20, east: 10, north: 20).queryValue, "0.0,-20.0,10.0,20.0")
        for bounds in [(Double.nan, -10.0, 20.0, 10.0), (-181, -10, 20, 10), (10, 20, 30, -20)] {
            XCTAssertThrowsError(try LivePublicDiscoveryViewport(west: bounds.0, south: bounds.1, east: bounds.2, north: bounds.3))
        }
        let datelineEdge = try LivePublicDiscoveryViewport(west: 180, south: -10, east: 180, north: 10)
        XCTAssertTrue(datelineEdge.contains(latitude: 0, longitude: -180))
        let local = try LivePublicDiscoveryViewport(west: 121, south: 25, east: 122, north: 26)
        XCTAssertEqual(try decode(page()).validated(at: now, viewport: local, limit: 1).posts.count, 1)
        XCTAssertThrowsError(try decode(page()).validated(at: now, viewport: crossing))
        XCTAssertThrowsError(try decode(page()).validated(at: now, limit: 0))
    }

    func testVenueLookupPathPreservesLiteralPlusInExactIdentity() throws {
        let viewport = try LivePublicDiscoveryViewport(west: 121, south: 25, east: 122, north: 26)
        let venue = try XCTUnwrap(LivePublicDiscoveryVenueKey(provider: "apple_maps", id: "Branch+B"))
        let path = try XCTUnwrap(SupabaseService.publicDiscoveryPostsPath(viewport: viewport, cursor: cursor, venue: venue))
        let components = try XCTUnwrap(URLComponents(string: path))
        XCTAssertEqual(components.path, "/v0/discovery/posts")
        XCTAssertTrue(components.percentEncodedQueryItems?.contains(URLQueryItem(name: "placeID", value: "Branch%2BB")) == true)
        XCTAssertEqual(components.queryItems?.first { $0.name == "placeID" }?.value, venue.id)
        XCTAssertEqual(components.queryItems?.first { $0.name == "provider" }?.value, venue.provider)
        XCTAssertEqual(components.queryItems?.first { $0.name == "cursor" }?.value, cursor)
    }

    func testExactProviderIdentityGroupsAllAuthorsAndRejectsMetadataConflicts() throws {
        let first = post()
        let second = post(id: "FixtureB", overrides: ["authorName": "Second publisher"])
        let result = try decode(page(posts: [second, first])).validated(at: now)
        XCTAssertEqual(result.venues.count, 1)
        XCTAssertEqual(result.venues.first?.posts.map(\.id), ["threads:FixtureA", "threads:FixtureB"])
        XCTAssertEqual(Set(result.venues.first!.posts.compactMap(\.authorName)).count, 2)
        var otherProvider = place(); otherProvider["provider"] = "amap"
        let separate = try decode(page(posts: [first, post(id: "FixtureB", overrides: ["place": otherProvider])])).validated(at: now)
        XCTAssertEqual(Set(separate.venues.map(\.id)), ["apple_maps:fixture-venue", "amap:fixture-venue"])
        for gcjCode in ["GCJ02", "GCJ-02"] {
            var amapGCJ = place()
            amapGCJ["provider"] = "amap"
            amapGCJ["latitude"] = 31.2304
            amapGCJ["longitude"] = 121.4737
            amapGCJ["coordinateSystem"] = gcjCode
            let validated = try decode(page(posts: [post(overrides: ["place": amapGCJ])])).validated(at: now)
            let venue = try XCTUnwrap(validated.venues.first)
            XCTAssertEqual(venue.place.coordinateSystem, gcjCode)
            let pin = try XCTUnwrap(LiveMapPlace.discovery(venue))
            XCTAssertEqual(pin.place.resolvedCoordinateSystem, .gcj02)
            XCTAssertEqual(pin.coordinate.latitude, 31.2304, accuracy: 1e-7)
            XCTAssertEqual(pin.coordinate.longitude, 121.4737, accuracy: 1e-7)
        }
        for field in ["name", "address", "category", "latitude"] {
            var inconsistent = place(); inconsistent[field] = field == "latitude" ? 25.031 as Any : "different" as Any
            XCTAssertThrowsError(try decode(page(posts: [first, post(id: "FixtureB", overrides: ["place": inconsistent])])).validated(at: now))
        }
        for overrides: [String: Any] in [["coordinateSystem": "GCJ02"], ["latitude": 91], ["latitude": 0, "longitude": 0], ["providerPlaceID": ""]] {
            var invalid = place(); overrides.forEach { invalid[$0.key] = $0.value }
            XCTAssertThrowsError(try decode(page(posts: [post(overrides: ["place": invalid])])).validated(at: now))
        }
    }

    func testContinuationBindsCursorRevisionCoverageAndIdenticalDuplicatesOnly() throws {
        let first = try decode(page(overrides: ["nextCursor": cursor])).validated(at: now)
        let next = try decode(page(posts: [post(), post(id: "FixtureB")])).validated(at: now)
        let appended = try next.appending(to: first, requestedCursor: cursor, at: now)
        XCTAssertEqual(appended.posts.count, 2)
        XCTAssertEqual(appended.venues.count, 1)
        XCTAssertNil(appended.nextCursor)
        XCTAssertThrowsError(try next.appending(to: first, requestedCursor: "wrong", at: now))
        XCTAssertThrowsError(try next.appending(to: first, requestedCursor: cursor, at: now.addingTimeInterval(300)))
        for overrides: [String: Any] in [["indexRevision": String(repeating: "b", count: 64)],
                                        ["generatedAt": timestamp(now.addingTimeInterval(-1))], ["nextCursor": cursor]] {
            let changedPost = post(id: "FixtureB", overrides: overrides["generatedAt"].map { ["verifiedAt": $0] } ?? [:])
            let changed = try decode(page(posts: [changedPost], overrides: overrides)).validated(at: now)
            XCTAssertThrowsError(try changed.appending(to: first, requestedCursor: cursor, at: now))
        }
        let conflict = try decode(page(posts: [post(overrides: ["title": "changed post"])] )).validated(at: now)
        XCTAssertThrowsError(try conflict.appending(to: first, requestedCursor: cursor, at: now))
        var changedPlace = place(); changedPlace["address"] = "Different branch address"
        let crossPagePlaceConflict = try decode(page(posts: [post(id: "FixtureB", overrides: ["place": changedPlace])])).validated(at: now)
        XCTAssertThrowsError(try crossPagePlaceConflict.appending(to: first, requestedCursor: cursor, at: now))
        var coverageChanged = page()
        var coverage = coverageChanged["coverage"] as! [[String: Any]]
        coverage[0]["indexedPostCount"] = 11; coverageChanged["coverage"] = coverage
        let changedCoverage = try decode(coverageChanged).validated(at: now)
        XCTAssertThrowsError(try changedCoverage.appending(to: first, requestedCursor: cursor, at: now))
        XCTAssertThrowsError(try decode(page(overrides: ["nextCursor": "not-a-server-cursor"])).validated(at: now))
        XCTAssertThrowsError(try decode(page(posts: [post(), post()])).validated(at: now))
        let secondCursor = String(repeating: "d", count: 43)
        let middle = try decode(page(posts: [post(id: "FixtureB")], overrides: ["nextCursor": secondCursor])).validated(at: now)
        let middleCombined = try middle.appending(to: first, requestedCursor: cursor, at: now)
        let replay = try decode(page(posts: [post(id: "FixtureC")], overrides: ["nextCursor": cursor])).validated(at: now)
        XCTAssertThrowsError(try replay.appending(to: middleCombined, requestedCursor: secondCursor, at: now))
    }

    func testBlankAttributionAndTitlesRemainUnknownWhileMalformedCalendarAndNonfinitePlacesFail() throws {
        let unknown = try decode(page(posts: [post(overrides: ["authorName": " \n", "authorHandle": "", "title": ""])])).validated(at: now)
        XCTAssertNil(unknown.posts.first?.authorName)
        XCTAssertNil(unknown.posts.first?.authorHandle)
        XCTAssertEqual(unknown.posts.first?.title, "")
        for value in ["2026-02-30T12:00:00Z", "2026-11-14T12:00:00+00:00", "2026-11-14", "2026-11-14T12:00:00.0001Z"] {
            XCTAssertThrowsError(try decode(page(overrides: ["generatedAt": value])).validated(at: now))
        }
        var invalidPlace = place(); invalidPlace["longitude"] = "NaN"
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        let raw = try decoder.decode(LivePublicDiscoveryPage.self,
            from: JSONSerialization.data(withJSONObject: page(posts: [post(overrides: ["place": invalidPlace])])))
        XCTAssertThrowsError(try raw.validated(at: now))
    }

    func testIndexTotalsAboveFiveThousandKeepPageAndNonnegativeCountValidation() throws {
        var coverage: [[String: Any]] = [
            ["platform": "threads", "status": "connected", "indexedPostCount": 5_001],
            ["platform": "instagram", "status": "not_connected", "indexedPostCount": 0],
            ["platform": "xiaohongshu", "status": "not_connected", "indexedPostCount": 0]
        ]
        let valid = try decode(page(overrides: ["coverage": coverage])).validated(at: now)
        XCTAssertEqual(valid.posts.count, 1)
        XCTAssertEqual(valid.coverage.first?.indexedPostCount, 5_001)
        XCTAssertThrowsError(try decode(page(posts: [post(), post(id: "FixtureB")],
            overrides: ["coverage": coverage])).validated(at: now, limit: 1))
        coverage[0]["indexedPostCount"] = -1
        XCTAssertThrowsError(try decode(page(posts: [], overrides: ["coverage": coverage])).validated(at: now))
    }

    private func decode(_ object: [String: Any]) throws -> LivePublicDiscoveryPage {
        try JSONDecoder().decode(LivePublicDiscoveryPage.self, from: JSONSerialization.data(withJSONObject: object))
    }
    private func timestamp(_ value: Date) -> String { ISO8601DateFormatter().string(from: value) }
#if SAVVY_TAIPEI_SOURCE_SNAPSHOT
    func testExpiredFeedOnlyProvidesReviewedOriginalReferences() throws {
        let raw = page(posts: [post(), post(id: "Withdrawn", overrides: ["visibleUntil": timestamp(now.addingTimeInterval(20))]),
                              post(id: "Private", overrides: ["visibility": "private"])])
        let snapshot = try LivePublicDiscoveryLocalSnapshot(data: JSONSerialization.data(withJSONObject: raw))
        let later = now.addingTimeInterval(86400 * 3)
        let references = snapshot.originalReferences(at: later)
        XCTAssertEqual(references.map(\.id), ["threads:FixtureA"])
        XCTAssertEqual(snapshot.suppressedOriginalIDs, ["threads:Withdrawn", "threads:Private"])
        XCTAssertThrowsError(try snapshot.page(viewport: .init(west: -180, south: -90, east: 180, north: 90), cursor: nil, venue: nil, at: later))
        XCTAssertEqual(LiveReviewedOriginals.matching(.init(provider: "apple_maps", id: "fixture-venue"), in: references).count, 1)
        XCTAssertTrue(LiveReviewedOriginals.matching(.init(provider: "apple_maps", id: "fixture-other-branch"), in: references).isEmpty)
    }

    func testCatalogAreaDoesNotDiscardOtherBranchesInSnapshot() throws {
        var area = place()
        area["provider"] = "taipei_catalog"
        area["providerPlaceID"] = "Attraction_379000000A_002265"
        area["category"] = "area"
        let raw = page(posts: [post(), post(id: "Area", overrides: ["place": area, "multiVenue": true])])
        let snapshot = try LivePublicDiscoveryLocalSnapshot(data: JSONSerialization.data(withJSONObject: raw))
        XCTAssertEqual(snapshot.originalReferences(at: now.addingTimeInterval(86400)).map(\.id),
                       ["threads:FixtureA", "threads:Area"])
        area["providerPlaceID"] = "unknown-catalog"
        XCTAssertThrowsError(try LivePublicDiscoveryLocalSnapshot(data: JSONSerialization.data(withJSONObject:
            page(posts: [post(overrides: ["place": area])]))))
    }

    func testTimeLimitedOriginalRetainsDeadlineWithoutSupplementResurrection() throws {
        let cutoff = now.addingTimeInterval(600)
        let raw = page(posts: [post(id: "Event", overrides: ["visibleUntil": timestamp(cutoff)])])
        let snapshot = try LivePublicDiscoveryLocalSnapshot(data: JSONSerialization.data(withJSONObject: raw))
        let reference = try XCTUnwrap(snapshot.originalReferences(at: now).first)
        XCTAssertEqual(reference.visibleUntil, cutoff)
        XCTAssertTrue(reference.isVisible(at: now))
        XCTAssertFalse(reference.isVisible(at: cutoff))
        var early = reference; early.visibleUntil = now.addingTimeInterval(30)
        var past = reference; past.visibleUntil = now.addingTimeInterval(-1)
        XCTAssertEqual(LiveReviewedOriginals.visibilityDates([reference, early, reference, past], at: now),
                       [now, now.addingTimeInterval(30), cutoff])
        XCTAssertTrue(snapshot.originalReferences(at: cutoff).isEmpty)
        XCTAssertTrue(snapshot.suppressedOriginalIDs.contains(reference.id), "Unrestricted supplement must not override an event deadline")
        let withdrawn = page(posts: [post(), post(overrides: ["visibility": "private"])])
        XCTAssertTrue(try LivePublicDiscoveryLocalSnapshot(data: JSONSerialization.data(withJSONObject: withdrawn))
            .originalReferences(at: now).isEmpty)
    }

    func testPackagedFullSourceCatalogLoadsEveryEligibleBranch() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SAVE_VERIFY_FULL_SOURCE_CATALOG"] == "1")
        let url = try XCTUnwrap(Bundle.main.url(forResource: "TaipeiPublicSourceSnapshot", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let posts = try XCTUnwrap(raw["posts"] as? [[String: Any]])
        XCTAssertEqual(posts.count, 987, "Verification fixture changed; re-audit coverage instead of guessing")
        let snapshot = try LivePublicDiscoveryLocalSnapshot(data: data)
        let references = snapshot.originalReferences(at: Date())
        let identities = Set(references.map { $0.place.identity })
        XCTAssertGreaterThan(identities.count, 750)
        for identity in identities {
            let ref = try XCTUnwrap(references.first { $0.place.identity == identity })
            let key = try XCTUnwrap(LivePublicDiscoveryVenueKey(provider: ref.place.provider, id: ref.place.providerPlaceID))
            XCTAssertFalse(LiveReviewedOriginals.matching(key).isEmpty, "Missing entire branch: \(identity)")
        }
        print("FULL_SOURCE_CATALOG references=\(references.count) branches=\(identities.count) mergedBranches=\(Set(LiveReviewedOriginals.rows.filter { $0.isVisible() }.map { $0.place.identity }).count)")
    }
#endif

    func testAmapGCJ02ViewportChecksUseNormalizedWGS84Coordinate() throws {
        let gcjLat = 31.2016
        let gcjLon = 121.4601
        let wgs = ChinaCoordinateTransform.gcj02ToWGS84(latitude: gcjLat, longitude: gcjLon)
        let tightWGSViewport = try LivePublicDiscoveryViewport(
            west: wgs.longitude - 0.001,
            south: wgs.latitude - 0.001,
            east: wgs.longitude + 0.001,
            north: wgs.latitude + 0.001
        )
        XCTAssertTrue(tightWGSViewport.contains(latitude: wgs.latitude, longitude: wgs.longitude))
        XCTAssertFalse(tightWGSViewport.contains(latitude: gcjLat, longitude: gcjLon))

        let amapPlace: [String: Any] = [
            "provider": "amap",
            "providerPlaceID": "B00155L4J9",
            "name": "人和館",
            "address": "上海市徐匯區肇嘉浜路407號",
            "latitude": gcjLat,
            "longitude": gcjLon,
            "coordinateSystem": "GCJ02",
            "category": "food",
        ]
        let amapPost = post(id: "ShanghaiEdge", overrides: ["place": amapPlace])
        let rawPage = page(posts: [amapPost])

        let decoded = try decode(rawPage)
        let validated = try decoded.validated(at: now, viewport: tightWGSViewport)
        XCTAssertEqual(validated.posts.map(\.id), ["threads:ShanghaiEdge"])

#if SAVVY_TAIPEI_SOURCE_SNAPSHOT
        let snapshot = try LivePublicDiscoveryLocalSnapshot(data: JSONSerialization.data(withJSONObject: rawPage))
        let snapshotPage = try snapshot.page(viewport: tightWGSViewport, cursor: nil, venue: nil, at: now)
        XCTAssertEqual(snapshotPage.posts.map(\.id), ["threads:ShanghaiEdge"])
#endif
    }

    func testAllSevenPlatformsCanonicalSourcesAndCoverageValidation() throws {
        let sevenCoverage: [[String: Any]] = [
            "instagram", "threads", "xiaohongshu", "youtube", "tiktok", "douyin", "x"
        ].map { ["platform": $0, "status": "connected", "indexedPostCount": 5] as [String: Any] }

        let cases: [(platform: String, id: String, rawURL: String, expectedURL: String)] = [
            ("youtube", "dQw4w9WgXcQ", "https://youtu.be/dQw4w9WgXcQ?si=tracking", "https://www.youtube.com/watch?v=dQw4w9WgXcQ"),
            ("youtube", "AbCdEf12345", "https://m.youtube.com/watch?v=AbCdEf12345&feature=share", "https://www.youtube.com/watch?v=AbCdEf12345"),
            ("youtube", "ShortVid99", "https://www.youtube.com/shorts/ShortVid99?feature=share", "https://www.youtube.com/shorts/ShortVid99"),
            ("tiktok", "7321000000000000001", "https://m.tiktok.com/@taipei_eats/video/7321000000000000001?is_from_webapp=1", "https://www.tiktok.com/@taipei_eats/video/7321000000000000001"),
            ("douyin", "7321000000000000002", "https://www.iesdouyin.com/share/video/7321000000000000002?region=CN", "https://www.douyin.com/video/7321000000000000002"),
            ("x", "1850000000000000001", "https://twitter.com/foodie_tw/status/1850000000000000001?s=20", "https://x.com/foodie_tw/status/1850000000000000001")
        ]

        for entry in cases {
            let row = post(overrides: [
                "id": "\(entry.platform):\(entry.id)",
                "platform": entry.platform,
                "sourceURL": entry.rawURL
            ])
            let validated = try decode(page(posts: [row], overrides: ["coverage": sevenCoverage])).validated(at: now)
            XCTAssertEqual(validated.posts.first?.sourceURL, entry.expectedURL)
            XCTAssertEqual(validated.posts.first?.sourceLink?.absoluteString, entry.expectedURL)
        }

        // Secret query tokens, spoofed hosts, and unrecognized platforms must fail closed.
        for bad: (String, String, String) in [
            ("youtube", "dQw4w9WgXcQ", "https://youtu.be/dQw4w9WgXcQ?api_key=secret"),
            ("youtube", "dQw4w9WgXcQ", "https://youtube.com.evil.invalid/watch?v=dQw4w9WgXcQ"),
            ("tiktok", "7321000000000000001", "https://www.tiktok.com/@taipei_eats"),
            ("douyin", "7321000000000000002", "https://v.douyin.com/shortlink"),
            ("x", "1850000000000000001", "https://x.com/foodie_tw/status/1850000000000000001?token=leak")
        ] {
            let row = post(overrides: ["id": "\(bad.0):\(bad.1)", "platform": bad.0, "sourceURL": bad.2])
            XCTAssertThrowsError(try decode(page(posts: [row], overrides: ["coverage": sevenCoverage])).validated(at: now), bad.2)
        }

        var unknownCoverage = sevenCoverage
        unknownCoverage.append(["platform": "facebook", "status": "connected", "indexedPostCount": 0])
        XCTAssertThrowsError(try decode(page(posts: [], overrides: ["coverage": unknownCoverage])).validated(at: now))

        // Official cover CDNs for the new platforms are allowed only for their matching platform.
        XCTAssertNotNil(LivePublicDiscoveryCover.validatedURL("https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg", platform: "youtube"))
        XCTAssertNil(LivePublicDiscoveryCover.validatedURL("https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg", platform: "threads"))
        XCTAssertNotNil(LivePublicDiscoveryCover.validatedURL("https://p16-sign-va.tiktokcdn.com/thumb.jpeg", platform: "tiktok"))
        XCTAssertNotNil(LivePublicDiscoveryCover.validatedURL("https://p3-sign.douyinpic.com/thumb.jpeg", platform: "douyin"))
        XCTAssertNotNil(LivePublicDiscoveryCover.validatedURL("https://pbs.twimg.com/media/FixturePhoto.jpg", platform: "x"))
    }

    private func page(posts: [[String: Any]]? = nil, overrides: [String: Any] = [:]) -> [String: Any] {
        var result: [String: Any] = ["schemaVersion": 1, "indexRevision": revision,
            "generatedAt": timestamp(now), "expiresAt": timestamp(now.addingTimeInterval(300)),
            "coverage": ["instagram", "threads", "xiaohongshu"].map {
                ["platform": $0, "status": "connected", "indexedPostCount": 10] as [String: Any]
            }, "posts": posts ?? [post()], "nextCursor": NSNull()]
        overrides.forEach { result[$0.key] = $0.value }; return result
    }
    private func post(id: String = "FixtureA", overrides: [String: Any] = [:]) -> [String: Any] {
        var result: [String: Any] = ["id": "threads:\(id)", "platform": "threads",
            "sourceURL": "https://www.threads.com/@fixture/post/\(id)", "authorName": "Fixture publisher",
            "authorHandle": "fixture", "title": "Fixture public post", "publishedAt": NSNull(),
            "verifiedAt": timestamp(now), "visibility": "public", "locationEvidence": "reviewed_match",
            "cover": NSNull(), "place": place()]
        overrides.forEach { result[$0.key] = $0.value }; return result
    }
    private func place() -> [String: Any] {
        ["provider": "apple_maps", "providerPlaceID": "fixture-venue", "name": "Fixture Cafe",
         "address": "1 Fixture Street", "latitude": 25.03, "longitude": 121.54, "coordinateSystem": "WGS84", "category": "cafe"]
    }
    private func cover() -> [String: Any] {
        ["url": "https://scontent.cdninstagram.com/fixture.jpg", "expiresAt": timestamp(now.addingTimeInterval(60)), "permission": "author"]
    }
}
#endif
