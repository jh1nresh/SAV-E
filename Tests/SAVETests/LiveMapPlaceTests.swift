#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import Foundation
import XCTest
import MapKit
@testable import SAVE

@MainActor
final class LiveMapPlaceTests: XCTestCase {
    private let venueID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    private let listID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    private let otherListID = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
    private let timestamp = Date(timeIntervalSince1970: 1_700_000_000)

    func testSavedWGS84KeepsOriginalMemoryAndStableIdentity() throws {
        let original = savedFixture()
        let first = try XCTUnwrap(LiveMapPlace.saved(original))
        let repeated = try XCTUnwrap(LiveMapPlace.saved(original))
        XCTAssertEqual(first.id, repeated.id)
        XCTAssertEqual(first.listPayload.id, repeated.listPayload.id)
        XCTAssertEqual(first.place, original)
        XCTAssertEqual(first.origin, .saved)
        XCTAssertEqual(first.sourceLabel, "已收藏")
        XCTAssertEqual(first.coordinate.latitude, original.latitude)
        XCTAssertEqual(first.coordinate.longitude, original.longitude)
        XCTAssertEqual(first.listPayload.source, .savedPlace)
        XCTAssertEqual(first.listPayload.sourceID, original.id.uuidString)
    }

    func testSavedProjectionCannotCreateASecondConfirmationCandidate() throws {
        XCTAssertNil(try XCTUnwrap(LiveMapPlace.saved(savedFixture())).confirmationCandidate)
    }

    func testNativeCandidateConfirmationKeepsExactVenueWithoutInventedMemory() throws {
        let projection = try XCTUnwrap(LiveMapPlace.search(searchFixture()))
        let candidate = try XCTUnwrap(projection.confirmationCandidate)
        XCTAssertEqual(candidate.id, projection.id)
        XCTAssertEqual(candidate.title, projection.place.name)
        XCTAssertEqual(candidate.subtitle, projection.place.address)
        XCTAssertEqual(candidate.latitude, projection.coordinate.latitude)
        XCTAssertEqual(candidate.longitude, projection.coordinate.longitude)
        XCTAssertEqual(candidate.sourcePlatform, .appleMaps)
        XCTAssertEqual(URLComponents(string: try XCTUnwrap(candidate.sourceURL))?.host, "maps.apple.com")
        XCTAssertNil(candidate.photoURL)
        XCTAssertNil(candidate.businessPhotoURLs)
        XCTAssertNil(candidate.rating)
        XCTAssertNil(candidate.reviewCount)
    }

    func testSharedConfirmationDoesNotReproduceSenderPhotosRatingOrSource() throws {
        let projection = try XCTUnwrap(LiveMapPlace.shared(teamFixture(), listID: listID))
        let candidate = try XCTUnwrap(projection.confirmationCandidate)
        XCTAssertEqual(candidate.title, projection.place.name)
        XCTAssertEqual(candidate.sourcePlatform, .other)
        XCTAssertNil(candidate.sourceURL)
        XCTAssertNil(candidate.photoURL)
        XCTAssertNil(candidate.businessPhotoURLs)
        XCTAssertNil(candidate.rating)
        XCTAssertNil(candidate.reviewCount)
        XCTAssertFalse(candidate.evidence.joined().contains("PRIVATE"))
    }

    func testNativeDuplicateResolvesToActualSavedIdentityAndMemory() throws {
        var owned = savedFixture()
        let item = searchFixture()
        owned.name = try XCTUnwrap(item.name)
        owned.latitude = item.placemark.coordinate.latitude
        owned.longitude = item.placemark.coordinate.longitude
        let candidate = try XCTUnwrap(LiveMapPlace.search(item))
        let resolved = try XCTUnwrap(candidate.existingSavedProjection(in: [owned]))
        XCTAssertEqual(resolved.origin, .saved)
        XCTAssertEqual(resolved.place, owned)
        XCTAssertEqual(resolved.place.status, .visited)
        XCTAssertEqual(resolved.place.note, "PRIVATE_NOTE_SENTINEL")
        XCTAssertNil(resolved.confirmationCandidate)
    }

    func testNativePlaceDoesNotAdoptNearbyDifferentBusinessMemory() throws {
        var owned = savedFixture()
        let item = searchFixture()
        owned.name = "A different venue"
        owned.latitude = item.placemark.coordinate.latitude
        owned.longitude = item.placemark.coordinate.longitude
        let candidate = try XCTUnwrap(LiveMapPlace.search(item))
        XCTAssertNil(candidate.existingSavedProjection(in: [owned]))
    }

    func testSavedRejectsInvalidCoordinatesAndNonWGS84() {
        for (latitude, longitude) in invalidCoordinates {
            var place = savedFixture()
            place.latitude = latitude
            place.longitude = longitude
            XCTAssertNil(LiveMapPlace.saved(place), "Rejected coordinate: \(latitude),\(longitude)")
        }
        for system in [PlaceCoordinateSystem.gcj02, .bd09] {
            var place = savedFixture()
            place.coordinateSystem = system
            XCTAssertNil(LiveMapPlace.saved(place))
        }
    }

    func testSearchReconstructedMapItemsHaveStableVenueIdentity() throws {
        let first = try XCTUnwrap(LiveMapPlace.search(searchFixture()))
        let repeated = try XCTUnwrap(LiveMapPlace.search(searchFixture()))
        XCTAssertEqual(first.id, repeated.id)
        XCTAssertEqual(first.place.id, repeated.place.id)
        XCTAssertEqual(first.listPayload, repeated.listPayload)
        XCTAssertEqual(first.origin, .search)
        XCTAssertEqual(first.sourceLabel, "搜尋結果候選")
        XCTAssertEqual(first.place.name, "Fixture Cafe")
        XCTAssertEqual(first.place.locationProvider, .appleMaps)
        XCTAssertEqual(first.place.resolvedCoordinateSystem, .wgs84)
        XCTAssertEqual(first.listPayload.source, .mapCandidate)
    }

    func testSearchSameNameAtDifferentCoordinatesDoesNotCollide() throws {
        let first = try XCTUnwrap(LiveMapPlace.search(searchFixture()))
        let second = try XCTUnwrap(LiveMapPlace.search(searchFixture(latitude: 25.045)))
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertNotEqual(first.place.id, second.place.id)
        XCTAssertNotEqual(first.listPayload.id, second.listPayload.id)
    }

    func testSearchRejectsZeroCoordinate() {
        XCTAssertNil(LiveMapPlace.search(searchFixture(latitude: 0, longitude: 0)))
    }

    func testTeamCandidateDiscardsSenderMemoryAndPreservesInput() throws {
        let item = teamFixture()
        let original = item
        XCTAssertFalse(item.photoURLs.isEmpty, "The privacy fixture must actually contain photos")
        XCTAssertNotNil(item.note)
        XCTAssertNotNil(item.rating)
        let projected = try XCTUnwrap(LiveMapPlace.shared(item, listID: listID))
        XCTAssertEqual(item, original)
        XCTAssertEqual(projected.origin, .shared)
        XCTAssertEqual(projected.sourceLabel, "隊伍候選")
        XCTAssertEqual(projected.listPayload.source, .mapCandidate)
        XCTAssertEqual(projected.place.status, .wantToGo)
        assertNoSenderMemory(projected.place)
        try assertPrivatePayloadIsEmpty(projected.listPayload)
    }

    func testFriendVisitedPostIsSharedCandidateWithoutVisitOrRecommendationMemory() throws {
        let post = postFixture()
        let original = post
        let first = try XCTUnwrap(LiveMapPlace.sharedPost(post))
        let repeated = try XCTUnwrap(LiveMapPlace.sharedPost(post))
        XCTAssertEqual(post, original)
        XCTAssertEqual(post.status, .visited)
        XCTAssertEqual(first.id, repeated.id)
        XCTAssertEqual(first.place.id, repeated.place.id)
        XCTAssertEqual(first.origin, .shared)
        XCTAssertEqual(first.sourceLabel, "朋友已分享")
        XCTAssertEqual(first.place.status, .wantToGo)
        XCTAssertEqual(first.listPayload.source, .mapCandidate)
        XCTAssertEqual(first.place.providerPlaceId, post.provider_place_id)
        assertNoSenderMemory(first.place)
        try assertPrivatePayloadIsEmpty(first.listPayload)
    }

    func testSharedSourcesRejectInvalidAndNonWGS84Coordinates() {
        for (latitude, longitude) in invalidCoordinates {
            var item = teamFixture()
            item.latitude = latitude
            item.longitude = longitude
            XCTAssertNil(LiveMapPlace.shared(item, listID: listID))
            var post = postFixture()
            post.latitude = latitude
            post.longitude = longitude
            XCTAssertNil(LiveMapPlace.sharedPost(post))
        }
        for system in [PlaceCoordinateSystem.gcj02, .bd09] {
            var item = teamFixture()
            item.coordinateSystem = system
            XCTAssertNil(LiveMapPlace.shared(item, listID: listID))
            var post = postFixture()
            post.coordinate_system = system
            XCTAssertNil(LiveMapPlace.sharedPost(post))
        }
        var missing = postFixture()
        missing.latitude = nil
        XCTAssertNil(LiveMapPlace.sharedPost(missing))
        missing = postFixture()
        missing.longitude = nil
        XCTAssertNil(LiveMapPlace.sharedPost(missing))
    }

    func testSavedSharePayloadAllowlistKeepsVenueAndTypedCoordinateIdentityOnly() throws {
        let source = savedFixture()
        let payload = try XCTUnwrap(LiveMapPlace.saved(source)).listPayload
        XCTAssertEqual(payload.title, source.name)
        XCTAssertEqual(payload.subtitle, source.address)
        XCTAssertEqual(payload.latitude, source.latitude)
        XCTAssertEqual(payload.longitude, source.longitude)
        XCTAssertEqual(payload.category, source.category)
        XCTAssertEqual(payload.coordinateSystem, .wgs84)
        XCTAssertEqual(payload.locationProvider, .googlePlaces)
        XCTAssertEqual(payload.googlePlaceId, source.googlePlaceId)
        try assertPrivatePayloadIsEmpty(payload)
        // Sanitizing a share must not erase the account's private saved memory.
        XCTAssertEqual(source.note, "PRIVATE_NOTE_SENTINEL")
        XCTAssertEqual(source.status, .visited)
        XCTAssertEqual(source.rating, 2.5)
    }

    func testListAndOriginNamespacesPreventIdentityCollisions() throws {
        let item = teamFixture()
        let first = try XCTUnwrap(LiveMapPlace.shared(item, listID: listID))
        let repeated = try XCTUnwrap(LiveMapPlace.shared(item, listID: listID))
        let anotherList = try XCTUnwrap(LiveMapPlace.shared(item, listID: otherListID))
        let saved = try XCTUnwrap(LiveMapPlace.saved(savedFixture()))
        let post = try XCTUnwrap(LiveMapPlace.sharedPost(postFixture()))
        XCTAssertEqual(first.id, repeated.id)
        XCTAssertEqual(first.listPayload.id, repeated.listPayload.id)
        XCTAssertEqual(Set([first.id, anotherList.id, saved.id, post.id]).count, 4)
        XCTAssertEqual(Set([first.place.id, anotherList.place.id, saved.place.id, post.place.id]).count, 4)
        XCTAssertEqual(Set([first.listPayload.id, anotherList.listPayload.id,
                            saved.listPayload.id, post.listPayload.id]).count, 4)
    }

    func testUnknownTeamCategoryStaysUnknownInSharedPayload() throws {
        var item = teamFixture()
        item.category = nil
        let projected = try XCTUnwrap(LiveMapPlace.shared(item, listID: listID))
        XCTAssertNil(projected.listPayload.category)
        XCTAssertEqual(projected.origin, .shared)
    }

    func testAmapGCJ02ProjectionsMapAccuratelyInMainlandChina() throws {
        var amapSaved = savedFixture()
        amapSaved.latitude = 31.2397
        amapSaved.longitude = 121.4998
        amapSaved.coordinateSystem = .gcj02
        amapSaved.locationProvider = .amap
        amapSaved.googlePlaceId = nil
        amapSaved.providerPlaceId = "B00155SHBUND"
        amapSaved.providerMapUrl = "https://uri.amap.com/marker?position=121.4998,31.2397&name=Bund&src=save"

        let savedPin = try XCTUnwrap(LiveMapPlace.saved(amapSaved))
        XCTAssertEqual(savedPin.coordinate.latitude, 31.2397, accuracy: 1e-7)
        XCTAssertEqual(savedPin.coordinate.longitude, 121.4998, accuracy: 1e-7)
        XCTAssertEqual(savedPin.listPayload.coordinateSystem, .gcj02)
        XCTAssertEqual(savedPin.listPayload.locationProvider, .amap)

        var amapShared = teamFixture()
        amapShared.latitude = 31.1434
        amapShared.longitude = 121.6580
        amapShared.coordinateSystem = .gcj02
        amapShared.locationProvider = .amap
        let sharedPin = try XCTUnwrap(LiveMapPlace.shared(amapShared, listID: listID))
        XCTAssertEqual(sharedPin.coordinate.latitude, 31.1434, accuracy: 1e-7)
        XCTAssertEqual(sharedPin.coordinate.longitude, 121.6580, accuracy: 1e-7)
        let candidate = try XCTUnwrap(sharedPin.confirmationCandidate)
        let expectedWGS = ChinaCoordinateTransform.gcj02ToWGS84(latitude: 31.1434, longitude: 121.6580)
        XCTAssertEqual(candidate.latitude, expectedWGS.latitude, accuracy: 1e-7)
        XCTAssertEqual(candidate.longitude, expectedWGS.longitude, accuracy: 1e-7)
        XCTAssertEqual(candidate.coordinate.latitude, 31.1434, accuracy: 1e-6)
        XCTAssertEqual(candidate.coordinate.longitude, 121.6580, accuracy: 1e-6)

        // Apple MapKit search inside Mainland China normalizes GCJ-02 placemark coordinates into WGS-84 storage.
        let shanghaiSearch = try XCTUnwrap(LiveMapPlace.search(searchFixture(latitude: 31.2397, longitude: 121.4998)))
        let searchWGS = ChinaCoordinateTransform.gcj02ToWGS84(latitude: 31.2397, longitude: 121.4998)
        XCTAssertEqual(shanghaiSearch.place.latitude, searchWGS.latitude, accuracy: 1e-7)
        XCTAssertEqual(shanghaiSearch.place.longitude, searchWGS.longitude, accuracy: 1e-7)
        XCTAssertEqual(shanghaiSearch.coordinate.latitude, 31.2397, accuracy: 1e-6)
        XCTAssertEqual(shanghaiSearch.coordinate.longitude, 121.4998, accuracy: 1e-6)
        XCTAssertNotNil(shanghaiSearch.existingSavedProjection(in: [amapSaved]))
    }

    func testCleanedSearchAddressTableInvariants() {
        let cases: [(name: String, title: String?, expected: String, label: String)] = [
            ("鼎泰豐", "鼎泰豐, 台北市大安區信義路二段194號", "台北市大安區信義路二段194號", "CJK comma separator"),
            ("鼎泰豐", "鼎泰豐，106台灣台北市大安區信義路二段194號", "106台灣台北市大安區信義路二段194號", "CJK fullwidth comma"),
            ("鼎泰豐", "鼎泰豐 106台灣台北市大安區信義路二段194號", "106台灣台北市大安區信義路二段194號", "CJK space separator"),
            ("藍瓶咖啡", "藍瓶咖啡 · 台北市信義區松智路17號", "台北市信義區松智路17號", "CJK middle dot separator"),
            ("藍瓶咖啡", "藍瓶咖啡 - 台北市信義區松智路17號", "台北市信義區松智路17號", "CJK dash separator"),
            ("Café Luna", "Cafe Luna, 123 Oak St, Taipei", "123 Oak St, Taipei", "Latin diacritic/case-insensitive comma"),
            ("Blue Bottle", "Blue Bottle 66 Mint St, San Francisco", "66 Mint St, San Francisco", "Latin space separator"),
            ("中山", "中山北路一段10號", "中山北路一段10號", "CJK street sharing leading characters"),
            ("Park", "Park Avenue 100, New York", "Park Avenue 100, New York", "Latin street name sharing leading word"),
            ("Fixture", "Fixture Street 1", "Fixture Street 1", "Latin Street suffix preserved"),
            ("Fika", "FikaFika Street 33", "FikaFika Street 33", "Non-boundary prefix preserved"),
            ("Fixture Cafe", "Fixture Cafe", "", "Exact duplicate becomes empty"),
            ("Fixture Cafe", "Fixture Cafe, ", "", "Duplicate with trailing separator becomes empty"),
            ("Fixture Cafe", nil, "", "Nil title stays empty"),
            ("Fixture Cafe", "", "", "Empty title stays empty"),
            ("Fixture Cafe", "   \n ", "", "Whitespace-only title stays empty"),
            ("Fixture Cafe", "106台北市大安區永康街15號", "106台北市大安區永康街15號", "Clean address untouched")
        ]

        for entry in cases {
            XCTAssertEqual(
                LiveMapPlace.cleanedSearchAddress(title: entry.title, name: entry.name),
                entry.expected,
                entry.label
            )
        }
    }

    private var invalidCoordinates: [(Double, Double)] {
        [(.nan, 121.54), (25.03, .nan), (.infinity, 121.54),
         (0, 0), (90.01, 121.54), (25.03, 180.01)]
    }

    private func savedFixture() -> Place {
        Place(id: venueID, name: "Fixture Cafe", address: "Fixture Street 1",
              latitude: 25.03, longitude: 121.54, googlePlaceId: "ChIJ_fixture_public_id",
              category: .cafe, status: .visited, rating: 2.5, note: "PRIVATE_NOTE_SENTINEL",
              sourceUrl: "https://example.invalid/PRIVATE_URL_SENTINEL", sourcePlatform: .instagram,
              coordinateSystem: .wgs84, locationProvider: .googlePlaces,
              providerPlaceId: "fixture-provider-id", providerMapUrl: "https://example.invalid/private-map",
              sourceImageUrl: "https://example.invalid/PRIVATE_PHOTO_SENTINEL",
              businessPhotoUrls: ["https://example.invalid/PRIVATE_PHOTO_SENTINEL"],
              extractedDishes: ["PRIVATE_DISH_SENTINEL"], priceRange: "PRIVATE_PRICE_SENTINEL",
              recommender: "PRIVATE_AUTHOR_SENTINEL", googleRating: 4.8,
              googlePriceLevel: 3, openingHours: "PRIVATE_HOURS_SENTINEL", createdAt: timestamp,
              visibility: .privateMemory)
    }

    private func teamFixture() -> SaveListItem {
        var item = SaveListItem.from(place: savedFixture(), addedByDisplayName: "PRIVATE_AUTHOR_SENTINEL",
                                     addedAt: timestamp)
        item.id = venueID
        item.reviewCount = 123
        // Bypass URL normalization in `from(place:)`: exercise nonempty raw sender fields.
        item.photoURLs = ["https://example.invalid/PRIVATE_PHOTO_SENTINEL"]
        item.extraPlaceIds = ["PRIVATE_ALIAS_SENTINEL"]
        return item
    }

    private func postFixture() -> SharedPlacePost {
        SharedPlacePost(id: venueID, name: "Fixture Cafe", address: "Fixture Street 1",
                        latitude: 25.03, longitude: 121.54, google_place_id: "ChIJ_fixture_public_id",
                        coordinate_system: .wgs84, location_provider: .googlePlaces,
                        provider_place_id: "fixture-provider-id",
                        provider_map_url: "https://example.invalid/PRIVATE_URL_SENTINEL",
                        category: PlaceCategory.cafe.rawValue, status: .visited, stars: 4.5,
                        caption: "PRIVATE_NOTE_SENTINEL", shared_at: "2026-11-14T06:00:00Z",
                        author_id: "fixture-author", author_name: "PRIVATE_AUTHOR_SENTINEL",
                        author_handle: "PRIVATE_HANDLE_SENTINEL",
                        author_avatar_url: "https://example.invalid/PRIVATE_PHOTO_SENTINEL",
                        visible_to_followers: true, photo_count: 3, photo_version: "fixture-version")
    }

    private func searchFixture(latitude: Double = 25.03, longitude: Double = 121.54) -> MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(
            latitude: latitude, longitude: longitude)))
        item.name = "Fixture Cafe"
        item.pointOfInterestCategory = .cafe
        return item
    }

    private func assertNoSenderMemory(_ place: Place, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(place.note, file: file, line: line)
        XCTAssertNil(place.rating, file: file, line: line)
        XCTAssertNil(place.googleRating, file: file, line: line)
        XCTAssertNil(place.recommender, file: file, line: line)
        XCTAssertNil(place.sourceUrl, file: file, line: line)
        XCTAssertNil(place.sourceImageUrl, file: file, line: line)
        XCTAssertTrue(place.businessPhotoUrls?.isEmpty ?? true, file: file, line: line)
    }

    private func assertPrivatePayloadIsEmpty(
        _ payload: SaveListItem, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        XCTAssertNil(payload.note, file: file, line: line)
        XCTAssertNil(payload.rating, file: file, line: line)
        XCTAssertNil(payload.reviewCount, file: file, line: line)
        XCTAssertNil(payload.sourceURL, file: file, line: line)
        XCTAssertTrue(payload.photoURLs.isEmpty, file: file, line: line)
        XCTAssertTrue(payload.addedByDisplayName.isEmpty, file: file, line: line)
        XCTAssertNil(payload.extraPlaceIds, file: file, line: line)
        XCTAssertNil(payload.providerMapUrl, file: file, line: line)
        let encoded = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
        XCTAssertFalse(encoded.contains("PRIVATE_"), file: file, line: line)
    }

    func testSavedDetailSupportsMappedAndUnmappedPlacesWithoutLeakingMapPins() throws {
        let cases: [(name: String, lat: Double, lon: Double, status: PlaceStatus, note: String?, expectsMapPin: Bool)] = [
            ("鼎泰豐 新生店", 25.0339, 121.5324, .wantToGo, "Starter pack curated spot", true),
            ("Source-only ramen", 0.0, 0.0, .visited, "No coordinates yet", false),
            ("NaN coord cafe", .nan, 121.54, .wantToGo, nil, false),
        ]

        for entry in cases {
            var place = savedFixture()
            place.name = entry.name
            place.latitude = entry.lat
            place.longitude = entry.lon
            place.status = entry.status
            place.note = entry.note

            if entry.expectsMapPin {
                XCTAssertNotNil(LiveMapPlace.saved(place), "\(entry.name) should produce a map pin")
            } else {
                XCTAssertNil(LiveMapPlace.saved(place), "\(entry.name) must not become a map pin")
            }

            let detail = LiveMapPlace.savedDetail(place)
            XCTAssertEqual(detail.id, "saved:\(place.id.uuidString)")
            XCTAssertEqual(detail.origin, LiveMapOrigin.saved)
            XCTAssertEqual(detail.place.id, place.id)
            XCTAssertEqual(detail.place.status, entry.status)
            XCTAssertEqual(detail.place.note, entry.note)
            XCTAssertTrue(detail.listPayload.latitude.isFinite)
            XCTAssertTrue(detail.listPayload.longitude.isFinite)
            _ = try JSONEncoder().encode(detail.listPayload)
        }
    }

    func testSavedDetailPayloadAlwaysJSONEncodableForExtremeCoordinates() throws {
        let extremeCoords: [(Double, Double, Bool)] = [
            (.nan, .nan, false),
            (.nan, 121.54, false),
            (25.04, .infinity, false),
            (-.infinity, 121.54, false),
            (0.0, 0.0, false),
            (95.0, 121.54, false),
            (25.04, 185.0, false),
            (25.0339, 121.5324, true),
        ]
        for (lat, lon, expectsMapPin) in extremeCoords {
            var place = savedFixture()
            place.latitude = lat
            place.longitude = lon
            XCTAssertEqual(LiveMapPlace.saved(place) != nil, expectsMapPin)
            let detail = LiveMapPlace.savedDetail(place)
            XCTAssertTrue(detail.listPayload.latitude.isFinite)
            XCTAssertTrue(detail.listPayload.longitude.isFinite)
            let encoded = try JSONEncoder().encode(detail.listPayload)
            XCTAssertFalse(encoded.isEmpty)
        }
    }

    func testLivePlaceMatchIndexFormalEquivalenceAcrossFuzzedPlaces() {
        var state: UInt64 = 0x5A77_CAFE_1234_5678
        func nextInt(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(upper))
        }

        let names = ["", "鼎泰豐 新生店", "Simple Kaffa", "Simple  Kaffa", "Ｓｉｍｐｌｅ　Ｋａｆｆａ", "Cafe Foo", "Ramen Bar", "Noodle House"]
        let addresses = ["", "台北市中正區信義路二段277號", "No. 27 Zhongxiao E Rd", "Da'an District"]
        let providers: [PlaceMatchProvider?] = [nil, .googlePlaces, .appleMaps, .amap]
        let providerIDs: [String?] = [nil, "", "  ", "pid_1", "pid_2", "pid_3"]
        let googleIDs: [String?] = [nil, "", "gid_1", "gid_2", "gid_3"]
        let sharedUUIDs = (0..<12).map { _ in UUID() }

        func makePlace(useSharedID: Bool) -> Place {
            let lat: Double
            let lon: Double
            switch nextInt(5) {
            case 0: lat = 25.0339; lon = 121.5324
            case 1: lat = 25.0342; lon = 121.5325 // ~35m away (<120m)
            case 2: lat = 25.0500; lon = 121.5600 // >3km away (>120m)
            case 3: lat = 0.0; lon = 0.0
            default: lat = .nan; lon = .nan
            }
            return Place(
                id: useSharedID ? sharedUUIDs[nextInt(sharedUUIDs.count)] : UUID(),
                name: names[nextInt(names.count)],
                address: addresses[nextInt(addresses.count)],
                latitude: lat,
                longitude: lon,
                googlePlaceId: googleIDs[nextInt(googleIDs.count)],
                category: .food,
                status: .wantToGo,
                sourcePlatform: .other,
                coordinateSystem: .wgs84,
                locationProvider: providers[nextInt(providers.count)],
                providerPlaceId: providerIDs[nextInt(providerIDs.count)],
                createdAt: timestamp
            )
        }

        let corpus = (0..<120).map { i in makePlace(useSharedID: i % 4 == 0) }
        let index = LivePlaceMatchIndex(corpus)

        for trial in 0..<160 {
            let query = makePlace(useSharedID: trial % 5 == 0)
            let expected = corpus.contains { $0.matches(query) }
            let actual = index.containsMatch(for: query)
            XCTAssertEqual(actual, expected, "Formal equivalence failed on trial \(trial)")
        }
    }

    func testExploreSourceFilterFastHostExtractionMatchesEveryPlatformAndRejectsSpoofs() {
        let cases: [(url: String?, filter: LiveExploreSourceFilter, expected: Bool)] = [
            ("https://www.threads.com/@savvysave_/post/abc", .threads, true),
            ("HTTPS://M.THREADS.NET:443/post/1?foo=bar#top", .threads, true),
            ("https://evilthreads.com/post/1", .threads, false),
            ("https://user:pass@instagram.com/p/123/", .instagram, true),
            ("https://www.xiaohongshu.com/explore/123", .xiaohongshu, true),
            ("https://xhslink.com/o/abc", .xiaohongshu, true),
            ("https://youtu.be/dQw4w9WgXcQ", .youtube, true),
            ("https://www.tiktok.com/@chef/video/1", .tiktok, true),
            ("https://v.douyin.com/xyz/", .douyin, true),
            ("https://x.com/user/status/1", .x, true),
            ("https://twitter.com/user/status/1", .x, true),
            ("not a url", .threads, false),
            ("", .threads, false),
            (nil, .threads, false),
        ]

        for entry in cases {
            var place = savedFixture()
            place.sourceUrl = entry.url
            let pin = LiveMapPlace.savedDetail(place)
            XCTAssertEqual(
                entry.filter.matches(pin: pin),
                entry.expected,
                "URL \(entry.url ?? "nil") for \(entry.filter.rawValue)"
            )
        }
    }
}

#endif

#if DEBUG && SAVVY_DATE_PLAN_PHONE_PREVIEW
import Foundation
import XCTest
import MapKit
@testable import SAVE

@MainActor
final class LiveMapSearchStateTests: XCTestCase {
    private let region = MKCoordinateRegion(center: .init(latitude: 25.04, longitude: 121.54),
                                             span: .init(latitudeDelta: 0.07, longitudeDelta: 0.07))
    private func result(_ name: String) throws -> LiveMapPlace {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: region.center)); item.name = name
        return try XCTUnwrap(LiveMapPlace.search(item))
    }
    func testLateOldResponseCannotReplaceNewSearch() async throws {
        var pending: [String: CheckedContinuation<[LiveMapPlace], Error>] = [:]
        let model = LiveMapSearchModel { text, _ in
            try await withCheckedThrowingContinuation { pending[text] = $0 }
        }
        model.submit("Old café", region: region)
        while pending["Old café"] == nil { await Task.yield() }
        model.submit("New café", region: region)
        while pending["New café"] == nil { await Task.yield() }
        pending["New café"]?.resume(returning: [try result("New café")])
        while model.searching { await Task.yield() }
        pending["Old café"]?.resume(returning: [try result("Old café")])
        for _ in 0..<10 { await Task.yield() }
        XCTAssertEqual(model.values.map(\.place.name), ["New café"])
        XCTAssertEqual(model.query, "New café")
    }
    func testResetRejectsInFlightResultsAndClearsHistory() async throws {
        var pending: CheckedContinuation<[LiveMapPlace], Error>?
        let model = LiveMapSearchModel { _, _ in try await withCheckedThrowingContinuation { pending = $0 } }
        model.submit("Private query", region: region)
        while pending == nil { await Task.yield() }
        model.reset()
        pending?.resume(returning: [try result("Old account result")])
        for _ in 0..<10 { await Task.yield() }
        XCTAssertTrue(model.query.isEmpty); XCTAssertTrue(model.recent.isEmpty)
        XCTAssertTrue(model.values.isEmpty); XCTAssertFalse(model.searching)
    }
    func testHistoryOnlyRecordsIntentAndReopenKeepsCompletedResults() async throws {
        let place = try result("Coffee")
        var calls = 0
        let model = LiveMapSearchModel { _, _ in calls += 1; return [place] }
        model.query = "Coffee"; model.queryChanged(region: region)
        XCTAssertTrue(model.recent.isEmpty)
        model.submit(region: region)
        while model.searching { await Task.yield() }
        model.suspend(); model.resume(region: region)
        XCTAssertEqual(model.query, "Coffee"); XCTAssertEqual(model.values.count, 1)
        XCTAssertEqual(calls, 1)
        model.submit("coffee", region: region)
        XCTAssertEqual(model.recent, ["coffee"])
        model.clearRecent(); XCTAssertTrue(model.recent.isEmpty)
        XCTAssertEqual(model.query, "coffee")
        model.reset()
    }
    func testFailureCanRetryAndEmptyQueryRestoresInitialState() async {
        var calls = 0
        let model = LiveMapSearchModel { _, _ in
            calls += 1
            if calls == 1 { throw URLError(.notConnectedToInternet) }
            return []
        }
        model.submit("Cafe", region: region)
        while model.searching { await Task.yield() }
        XCTAssertEqual(model.failure, .unavailable)
        model.submit(region: region)
        while model.searching { await Task.yield() }
        XCTAssertEqual(model.failure, .empty)
        model.query = ""; model.queryChanged(region: region)
        XCTAssertNil(model.failure); XCTAssertFalse(model.searching)
        XCTAssertEqual(model.recent, ["Cafe"])
    }
}
#endif
