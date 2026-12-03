#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import Foundation
import MapKit
import XCTest
@testable import SAVE

@MainActor
final class LivePlanningLibraryTests: XCTestCase {
    func testOnlyCurrentPendingCandidatesAppearAndResolvedRowsCannotReopen() {
        let review = candidate(status: "review")
        let needsEvidence = candidate(status: "needs_more_evidence")
        let source = candidate(status: "source_only")
        let terminal = ["saved", "confirmed", "rejected", "superseded", "unknown"].map { candidate(status: $0) }
        var replaced = candidate(status: "review")
        replaced.supersededByCandidateID = review.id
        var replacedByMany = candidate(status: "source_only")
        replacedByMany.supersededByCandidateIDs = [review.id, source.id]
        let pending = [review, needsEvidence, source]
        let projection = LiveLibraryReviewProjection(candidates: pending + terminal + [replaced, replacedByMany],
                                                      batchIDs: nil, query: "")
        XCTAssertEqual(Set(projection.matches.map(\.id)), Set(pending.map(\.id)))
        for resolved in terminal + [replaced, replacedByMany] {
            XCTAssertFalse(LiveLibraryReviewProjection.isPending(resolved))
        }
    }

    func testBatchOnlyFiltersPendingAndShowAllRestoresOlderClues() {
        let older = candidate(name: "Earlier clue", age: 20)
        let first = candidate(name: "First new clue", age: 2)
        let second = candidate(name: "Second new clue", age: 1)
        let all = [older, first, second]
        let batch = LiveLibraryReviewProjection(candidates: all, batchIDs: [first.id, second.id], query: "")
        XCTAssertEqual(batch.eligible.count, 3, "Batch is a presentation filter, never removal of retained clues")
        XCTAssertEqual(batch.matches.map(\.id), [second.id, first.id])
        XCTAssertNil(batch.emptyState)
        let cleared = LiveLibraryReviewProjection(candidates: all, batchIDs: nil, query: "")
        XCTAssertEqual(cleared.matches.map(\.id), [second.id, first.id, older.id])
        let emptySelection = LiveLibraryReviewProjection(candidates: all, batchIDs: [], query: "")
        XCTAssertTrue(emptySelection.matches.isEmpty)
        XCTAssertEqual(emptySelection.emptyState, .batchReviewed)
        XCTAssertEqual(emptySelection.eligible.count, 3)
    }

    func testSearchUsesOnlyNameAndAddressAndDoesNotSurfaceCaptionOrSourceHandleMatches() {
        let named = candidate(name: "Fixture Coffee", address: "Harbor Street")
        let addressed = candidate(name: "Fixture Bakery", address: "Coffee Road")
        var proseOnly = candidate(name: "Different clue", address: "Another street")
        proseOnly.evidence = ["Coffee is mentioned only inside a long imported caption."]
        proseOnly.sourceHandle = "coffee_publisher"
        let projection = LiveLibraryReviewProjection(candidates: [named, addressed, proseOnly], batchIDs: nil,
                                                      query: "  coffee\n")
        XCTAssertEqual(Set(projection.matches.map(\.id)), Set([named.id, addressed.id]))
        let batch = LiveLibraryReviewProjection(candidates: [named, addressed], batchIDs: [named.id], query: "road")
        XCTAssertTrue(batch.matches.isEmpty)
        XCTAssertEqual(batch.emptyState, .noSearchMatches)
        XCTAssertEqual(LiveLibraryReviewProjection(candidates: [named, addressed], batchIDs: [named.id], query: "").matches.map(\.id), [named.id])
    }

    func testStaleAndResolvedBatchHasHonestEmptyStateWhileOtherPendingCluesRemainRecoverable() {
        var resolved = candidate(name: "Now confirmed")
        resolved.status = "confirmed"
        let older = candidate(name: "Still waiting")
        let stale = LiveLibraryReviewProjection(candidates: [resolved, older], batchIDs: [resolved.id, UUID()], query: "")
        XCTAssertEqual(stale.emptyState, .batchReviewed)
        XCTAssertTrue(stale.matches.isEmpty)
        XCTAssertEqual(stale.eligible.map(\.id), [older.id])
        let cleared = LiveLibraryReviewProjection(candidates: [resolved, older], batchIDs: nil, query: "")
        XCTAssertEqual(cleared.matches.map(\.id), [older.id])
        XCTAssertNil(cleared.emptyState)
        XCTAssertEqual(LiveLibraryReviewProjection(candidates: [resolved], batchIDs: nil, query: "").emptyState, .nonePending)
    }

    func testCanonicalNewestFirstOrderingUsesStableIDForEqualDates() {
        let a = candidate(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, age: 1)
        let b = candidate(id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!, age: 1)
        let latest = candidate(age: 0)
        let projection = LiveLibraryReviewProjection(candidates: [b, latest, a], batchIDs: nil, query: "")
        XCTAssertEqual(projection.matches.map(\.id), [latest.id, a.id, b.id])
    }

    func testStateSeparatesAnalysisSourcePossiblePlaceAndUnplacedWithoutConfirmingAnything() {
        let located = candidate()
        var source = candidate(status: "source_only")
        source.latitude = nil; source.longitude = nil
        var pending = source
        pending.missingInfo = ["Analysis pending"]
        var unplaced = located
        unplaced.missingInfo = [PlaceReviewCandidate.unplacedInboxMarker]
        var unlocatedReview = candidate(status: "needs_more_evidence")
        unlocatedReview.latitude = nil; unlocatedReview.longitude = nil

        XCTAssertEqual(LiveLibraryReviewState(located), .possiblePlace)
        XCTAssertEqual(LiveLibraryReviewState(source), .sourceClue)
        XCTAssertEqual(LiveLibraryReviewState(pending), .analysisPending)
        XCTAssertEqual(LiveLibraryReviewState(unplaced), .unplaced)
        XCTAssertEqual(LiveLibraryReviewState(unlocatedReview), .sourceClue)
        XCTAssertTrue(LiveLibraryReviewProjection.isPending(unplaced), "Located Unplaced is retained until explicit recovery")
        XCTAssertEqual(unplaced.status, "review")
        XCTAssertEqual(located.status, "review")
    }

    func testCityFilterDetectsTaipeiShanghaiBeijingFromAddressesAndCoordinates() {
        XCTAssertEqual(LiveCityFilter.detect(address: "臺北市大安區永康街15號", coordinate: nil), .taipei)
        XCTAssertEqual(LiveCityFilter.detect(address: "上海市静安区南京西路1601号", coordinate: nil), .shanghai)
        XCTAssertEqual(LiveCityFilter.detect(address: "北京市朝阳区三里屯太古里", coordinate: nil), .beijing)
        XCTAssertEqual(LiveCityFilter.detect(address: "Jing'an, Shanghai, China", coordinate: nil), .shanghai)
        XCTAssertEqual(LiveCityFilter.detect(address: "淮海中路1850号",
                                             coordinate: .init(latitude: 31.2045, longitude: 121.4375)), .shanghai)
        XCTAssertEqual(LiveCityFilter.detect(address: "三里屯路19号",
                                             coordinate: .init(latitude: 39.9355, longitude: 116.4551)), .beijing)
        XCTAssertNil(LiveCityFilter.detect(address: "Unknown Street",
                                           coordinate: .init(latitude: 0, longitude: 0)))
        XCTAssertTrue(LiveCityFilter.all.matches(address: "Tokyo, Japan", coordinate: nil))
    }

    func testCollectionComposesCityCategoryAndVisitStatusFilters() {
        let taipeiCafeVisited = savedPlace(name: "永康街咖啡", address: "台北市大安區永康街10號",
                                           lat: 25.032, lon: 121.529, category: .cafe, status: .visited)
        let shanghaiCafeWant = savedPlace(name: "武康路咖啡", address: "上海市徐汇区武康路100号",
                                          lat: 31.204, lon: 121.437, category: .cafe, status: .wantToGo)
        let shanghaiFoodVisited = savedPlace(name: "萊萊小籠", address: "上海市黄浦区天津路506号",
                                             lat: 31.235, lon: 121.478, category: .food, status: .visited)
        let beijingFoodWant = savedPlace(name: "四季民福", address: "北京市东城区南池子大街11号",
                                         lat: 39.914, lon: 116.403, category: .food, status: .wantToGo)
        let places = [taipeiCafeVisited, shanghaiCafeWant, shanghaiFoodVisited, beijingFoodWant]

        let shanghaiAll = LiveLibraryCollection(places: places, query: "", regionID: nil,
                                                category: nil, city: .shanghai, status: nil)
        XCTAssertEqual(Set(shanghaiAll.matches.map(\.id)), Set([shanghaiCafeWant.id, shanghaiFoodVisited.id]))

        let shanghaiVisited = LiveLibraryCollection(places: places, query: "", regionID: nil,
                                                    category: nil, city: .shanghai, status: .visited)
        XCTAssertEqual(shanghaiVisited.matches.map(\.id), [shanghaiFoodVisited.id])

        let cafesWant = LiveLibraryCollection(places: places, query: "", regionID: nil,
                                              category: .cafe, city: .all, status: .wantToGo)
        XCTAssertEqual(cafesWant.matches.map(\.id), [shanghaiCafeWant.id])

        let beijingOnly = LiveLibraryCollection(places: places, query: "", regionID: nil,
                                                category: .food, city: .beijing, status: .wantToGo)
        XCTAssertEqual(beijingOnly.matches.map(\.id), [beijingFoodWant.id])
    }

    func testListFirstMapScopeIsolatesActiveCollaborativeListAndBroadensOnDemand() throws {
        let personal = savedPlace(name: "個人台北早餐", address: "台北市中正區忠孝東路一段108號",
                                  lat: 25.044, lon: 121.525, category: .food, status: .visited)
        let personalPin = try XCTUnwrap(LiveMapPlace.saved(personal))
        let listID = UUID()
        let listItem = SaveListItem(
            id: UUID(), source: .mapCandidate, sourceID: "list-shanghai-1",
            title: "上海散步咖啡", subtitle: "上海市静安区富民路100号",
            latitude: 31.219, longitude: 121.452, category: .cafe,
            rating: nil, reviewCount: nil, sourceURL: nil, photoURLs: [],
            note: nil, addedByDisplayName: "Alex", addedAt: Date(),
            extraPlaceIds: nil, coordinateSystem: .wgs84, locationProvider: .appleMaps,
            providerMapUrl: nil, googlePlaceId: nil
        )
        let listPin = try XCTUnwrap(LiveMapPlace.shared(listItem, listID: listID))
        let publicVenue = LivePublicDiscoveryVenue(
            id: "apple_maps:pub-1",
            place: LivePublicDiscoveryPlace(provider: "apple_maps", providerPlaceID: "pub-1",
                                            name: "公開貼文店", address: "台北市信義區市府路45號",
                                            latitude: 25.033, longitude: 121.564,
                                            coordinateSystem: "WGS84", category: "food"),
            posts: []
        )
        let publicPin = try XCTUnwrap(LiveMapPlace.discovery(publicVenue))

        // Default List-First (savedOnly == true): shows personal saves, suppresses global public dump.
        let defaultPins = LiveMapPinScope.resolve(
            saved: [personalPin], discovery: [publicPin], friendEntries: [], groupPlaces: [listPin],
            savedPlaces: [personal]
        )
        XCTAssertEqual(defaultPins.map(\.id), [personalPin.id])

        // Active collaborative list selected: isolates strictly to that list's pins unless broadened.
        let isolatedList = LiveMapPinScope.resolve(
            saved: [personalPin], discovery: [publicPin], friendEntries: [], groupPlaces: [listPin],
            savedPlaces: [personal], savedOnly: true, showsFriends: true,
            hasActiveCollaborativeList: true, broadenActiveList: false
        )
        XCTAssertEqual(isolatedList.map(\.id), [listPin.id])

        // Broadening active list adds personal saves (and Explore when savedOnly == false).
        let broadened = LiveMapPinScope.resolve(
            saved: [personalPin], discovery: [publicPin], friendEntries: [], groupPlaces: [listPin],
            savedPlaces: [personal], savedOnly: false, showsFriends: true,
            hasActiveCollaborativeList: true, broadenActiveList: true
        )
        XCTAssertEqual(Set(broadened.map(\.id)), Set([personalPin.id, listPin.id, publicPin.id]))

        // Visited status filter never promotes unconfirmed public posts.
        let visitedOnly = LiveMapPinScope.resolve(
            saved: [personalPin], discovery: [publicPin], friendEntries: [], groupPlaces: [listPin],
            savedPlaces: [personal], savedOnly: false, showsFriends: true,
            hasActiveCollaborativeList: true, broadenActiveList: true, status: .visited
        )
        XCTAssertEqual(visitedOnly.map(\.id), [personalPin.id])
    }

    func testSpatialNumericClusteringSeparatesStateLanesAndComputesZoomRegion() throws {
        let a = try XCTUnwrap(LiveMapPlace.saved(savedPlace(
            name: "店 A", address: "台北市大安區永康街1號", lat: 25.0330, lon: 121.5290, category: .food, status: .visited)))
        let b = try XCTUnwrap(LiveMapPlace.saved(savedPlace(
            name: "店 B", address: "台北市大安區永康街50號", lat: 25.0345, lon: 121.5305, category: .cafe, status: .wantToGo)))
        let pub = try XCTUnwrap(LiveMapPlace.discovery(LivePublicDiscoveryVenue(
            id: "apple_maps:pub-a",
            place: LivePublicDiscoveryPlace(provider: "apple_maps", providerPlaceID: "pub-a",
                                            name: "公開店", address: "台北市大安區永康街2號",
                                            latitude: 25.0330, longitude: 121.5290,
                                            coordinateSystem: "WGS84", category: "food"),
            posts: []
        )))

        // Zoomed-out city span clusters nearby saved pins together while keeping public posts in their own lane.
        let wideSpan = MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
        let wideGroups = LiveExplorePinGroup.group([a, b, pub], span: wideSpan)
        XCTAssertEqual(wideGroups.count, 2)
        let savedCluster = try XCTUnwrap(wideGroups.first { !$0.isPublicOnly })
        XCTAssertEqual(savedCluster.pins.count, 2)
        XCTAssertTrue(savedCluster.hasSavedPlace)
        XCTAssertTrue(savedCluster.hasVisitedPlace)
        let zoom = try XCTUnwrap(savedCluster.zoomRegion(currentSpan: wideSpan))
        XCTAssertLessThan(zoom.span.latitudeDelta, wideSpan.latitudeDelta)

        // Street-level zoom splits separated shops into individual pins.
        let tightSpan = MKCoordinateSpan(latitudeDelta: 0.002, longitudeDelta: 0.002)
        let splitGroups = LiveExplorePinGroup.group([a, b], span: tightSpan)
        XCTAssertEqual(splitGroups.count, 2)

        // Co-located same-building pins return nil zoomRegion so tapping opens the chooser dialog.
        let sameSpot = try XCTUnwrap(LiveMapPlace.saved(savedPlace(
            name: "店 A 二樓", address: "台北市大安區永康街1號2F", lat: 25.0330, lon: 121.5290, category: .cafe, status: .wantToGo)))
        let coLocated = try XCTUnwrap(LiveExplorePinGroup.group([a, sameSpot], span: wideSpan).first)
        XCTAssertEqual(coLocated.pins.count, 2)
        XCTAssertNil(coLocated.zoomRegion(currentSpan: wideSpan))

        // Confirmation-state separation: saved, shared, search, and public pins at identical
        // coordinates must NEVER merge into one cluster badge.
        let sharedItem = SaveListItem(
            id: UUID(), source: .mapCandidate, sourceID: "shared-a",
            title: "共用店 A", subtitle: "台北市大安區永康街1號",
            latitude: 25.0330, longitude: 121.5290, category: .food,
            rating: nil, reviewCount: nil, sourceURL: nil, photoURLs: [],
            note: nil, addedByDisplayName: "Sam", addedAt: Date(),
            extraPlaceIds: nil, coordinateSystem: .wgs84, locationProvider: .appleMaps,
            providerMapUrl: nil, googlePlaceId: nil
        )
        let sharedPin = try XCTUnwrap(LiveMapPlace.shared(sharedItem, listID: UUID()))
        let searchItem = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: 25.0330, longitude: 121.5290)))
        searchItem.name = "搜尋店 A"
        let searchPin = try XCTUnwrap(LiveMapPlace.search(searchItem))
        let separated = LiveExplorePinGroup.group([a, sharedPin, searchPin, pub], span: wideSpan)
        XCTAssertEqual(separated.count, 4)
        XCTAssertEqual(separated.map(\.origin), [.saved, .shared, .search, .publicPost])
    }

    func testGroundedAssistantMatchesRealSavedPlacesAndNeverFabricates() {
        let taipeiCafeWant = savedPlace(name: "永康咖啡", address: "台北市大安區永康街10號",
                                        lat: 25.032, lon: 121.529, category: .cafe, status: .wantToGo)
        let shanghaiFoodVisited = savedPlace(name: "萊萊小籠", address: "上海市黄浦区天津路506号",
                                             lat: 31.235, lon: 121.478, category: .food, status: .visited)
        let places = [taipeiCafeWant, shanghaiFoodVisited]

        let taipeiWant = LiveGroundedPlaceAssistant.evaluate(query: "台北想去的咖啡", in: places)
        XCTAssertFalse(taipeiWant.isLinkHandoff)
        XCTAssertEqual(taipeiWant.detectedCity, .taipei)
        XCTAssertEqual(taipeiWant.detectedCategory, .cafe)
        XCTAssertEqual(taipeiWant.detectedStatus, .wantToGo)
        XCTAssertTrue(taipeiWant.keywords.isEmpty)
        XCTAssertEqual(taipeiWant.matches.map(\.id), [taipeiCafeWant.id])

        // Starter prompts and plural/compound terms must consume complete tokens without stray fragments.
        for starter in ["Unvisited cafes", "還沒去過的咖啡", "台北咖啡廳", "Taipei want to go"] {
            let res = LiveGroundedPlaceAssistant.evaluate(query: starter, in: places)
            XCTAssertTrue(res.keywords.isEmpty, "Unexpected residual keywords for \(starter): \(res.keywords)")
            XCTAssertEqual(res.matches.map(\.id), [taipeiCafeWant.id], "Starter prompt \(starter) should match taipeiCafeWant")
        }
        for visitedStarter in ["Visited favorites", "去過的地點", "Shanghai food", "上海美食"] {
            let res = LiveGroundedPlaceAssistant.evaluate(query: visitedStarter, in: places)
            XCTAssertTrue(res.keywords.isEmpty, "Unexpected residual keywords for \(visitedStarter): \(res.keywords)")
            XCTAssertEqual(res.matches.map(\.id), [shanghaiFoodVisited.id], "Starter prompt \(visitedStarter) should match shanghaiFoodVisited")
        }

        let noMatch = LiveGroundedPlaceAssistant.evaluate(query: "北京酒吧", in: places)
        XCTAssertTrue(noMatch.matches.isEmpty)
        XCTAssertEqual(noMatch.totalSavedCount, 2)

        let linkQuery = LiveGroundedPlaceAssistant.evaluate(query: "https://www.threads.net/@demo/post/123", in: places)
        XCTAssertTrue(linkQuery.isLinkHandoff)
        XCTAssertTrue(linkQuery.matches.isEmpty)
    }

    func testTripCitySummaryGroupsOnlyRealSavedCities() {
        let t1 = savedPlace(name: "永康咖啡", address: "台北市大安區永康街10號",
                            lat: 25.032, lon: 121.529, category: .cafe, status: .wantToGo)
        let t2 = savedPlace(name: "阜杭豆漿", address: "台北市中正區忠孝東路一段108號",
                            lat: 25.044, lon: 121.525, category: .food, status: .visited)
        let s1 = savedPlace(name: "武康咖啡", address: "上海市徐汇区武康路100号",
                            lat: 31.204, lon: 121.437, category: .cafe, status: .wantToGo)

        let summaries = LiveTripCitySummary.build(from: [t1, t2, s1])
        XCTAssertEqual(summaries.map(\.city), [.taipei, .shanghai])
        XCTAssertEqual(summaries[0].totalCount, 2)
        XCTAssertEqual(summaries[0].visitedCount, 1)
        XCTAssertEqual(summaries[0].wantToGoCount, 1)
        XCTAssertEqual(summaries[1].totalCount, 1)
        XCTAssertTrue(LiveTripCitySummary.build(from: []).isEmpty)
    }

    func testExploreSourceFilterSeparatesCrossPlatformSharesAndSavedLanes() throws {
        var savedFromThreads = savedPlace(name: "已收藏 Threads 店", address: "台北市大安區永康街1號",
                                          lat: 25.0330, lon: 121.5290, category: .cafe, status: .wantToGo)
        savedFromThreads.sourcePlatform = .threads
        let savedPin = try XCTUnwrap(LiveMapPlace.saved(savedFromThreads))

        let threadsVenue = LivePublicDiscoveryVenue(
            id: "apple_maps:threads-1",
            place: LivePublicDiscoveryPlace(provider: "apple_maps", providerPlaceID: "threads-1",
                                            name: "Threads 分享咖啡", address: "台北市大安區永康街1號",
                                            latitude: 25.0330, longitude: 121.5290,
                                            coordinateSystem: "WGS84", category: "cafe"),
            posts: [
                LivePublicDiscoveryPost(
                    id: "post-t-1", platform: "threads", sourceURL: "https://www.threads.net/@a/post/1",
                    authorName: "Alice", authorHandle: "@a", title: "永康街好喝咖啡",
                    publishedAt: nil, verifiedAt: "2026-12-01T00:00:00Z",
                    visibility: "public", locationEvidence: "exact", cover: nil,
                    place: LivePublicDiscoveryPlace(provider: "apple_maps", providerPlaceID: "threads-1",
                                                    name: "Threads 分享咖啡", address: "台北市大安區永康街1號",
                                                    latitude: 25.0330, longitude: 121.5290,
                                                    coordinateSystem: "WGS84", category: "cafe")
                )
            ]
        )
        let xhsVenue = LivePublicDiscoveryVenue(
            id: "apple_maps:xhs-1",
            place: LivePublicDiscoveryPlace(provider: "apple_maps", providerPlaceID: "xhs-1",
                                            name: "小紅書探店", address: "上海市静安区富民路100号",
                                            latitude: 31.219, longitude: 121.452,
                                            coordinateSystem: "WGS84", category: "food"),
            posts: [
                LivePublicDiscoveryPost(
                    id: "post-x-1", platform: "xiaohongshu", sourceURL: "https://www.xiaohongshu.com/explore/1",
                    authorName: "Bob", authorHandle: "@b", title: "上海必吃",
                    publishedAt: nil, verifiedAt: "2026-12-01T00:00:00Z",
                    visibility: "public", locationEvidence: "exact", cover: nil,
                    place: LivePublicDiscoveryPlace(provider: "apple_maps", providerPlaceID: "xhs-1",
                                                    name: "小紅書探店", address: "上海市静安区富民路100号",
                                                    latitude: 31.219, longitude: 121.452,
                                                    coordinateSystem: "WGS84", category: "food")
                )
            ]
        )
        let threadsPin = try XCTUnwrap(LiveMapPlace.discovery(threadsVenue))
        let xhsPin = try XCTUnwrap(LiveMapPlace.discovery(xhsVenue))

        let threadsFiltered = LiveMapPinScope.resolve(
            saved: [savedPin], discovery: [threadsPin, xhsPin], friendEntries: [], groupPlaces: [],
            savedPlaces: [savedFromThreads], searchPin: nil, savedOnly: false,
            sourceFilter: .threads
        )
        XCTAssertEqual(Set(threadsFiltered.map(\.id)), Set([savedPin.id, threadsPin.id]))

        // Confirmed saved pin and unconfirmed public Threads pin at the exact same spot remain separate lanes.
        let grouped = LiveExplorePinGroup.group(threadsFiltered, span: .init(latitudeDelta: 0.05, longitudeDelta: 0.05))
        XCTAssertEqual(grouped.count, 2)
        XCTAssertEqual(Set(grouped.map(\.origin)), Set([.saved, .publicPost]))

        let xhsFiltered = LiveMapPinScope.resolve(
            saved: [savedPin], discovery: [threadsPin, xhsPin], friendEntries: [], groupPlaces: [],
            savedPlaces: [savedFromThreads], searchPin: nil, savedOnly: false,
            sourceFilter: .xiaohongshu
        )
        XCTAssertEqual(xhsFiltered.map(\.id), [xhsPin.id])
    }

    func testProfileShareSummaryExcludesPrivateNotes() {
        var place = savedPlace(name: "永康咖啡", address: "台北市大安區永康街10號",
                               lat: 25.032, lon: 121.529, category: .cafe, status: .visited)
        place.note = "PRIVATE_SECRET_DOOR_CODE_9981"

        let zh = LiveProfileShareSummary.text(places: [place], language: .traditionalChinese)
        XCTAssertTrue(zh.contains("永康咖啡"))
        XCTAssertTrue(zh.contains("台北"))
        XCTAssertFalse(zh.contains("PRIVATE_SECRET_DOOR_CODE_9981"))

        let en = LiveProfileShareSummary.text(places: [place], language: .english)
        XCTAssertTrue(en.contains("永康咖啡"))
        XCTAssertTrue(en.contains("Taipei"))
        XCTAssertFalse(en.contains("PRIVATE_SECRET_DOOR_CODE_9981"))
    }

    private func savedPlace(name: String, address: String, lat: Double, lon: Double,
                            category: PlaceCategory, status: PlaceStatus) -> Place {
        Place(id: UUID(), name: name, address: address, latitude: lat, longitude: lon,
              googlePlaceId: nil, category: category, status: status, rating: nil,
              note: nil, sourceUrl: nil, sourcePlatform: .other,
              coordinateSystem: .wgs84, locationProvider: .appleMaps,
              sourceImageUrl: nil, extractedDishes: nil, priceRange: nil,
              recommender: nil, googleRating: nil, googlePriceLevel: nil,
              openingHours: nil, createdAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    private func candidate(id: UUID = UUID(), name: String = "Fixture clue", address: String = "1 Fixture Street",
                           status: String = "review", age: TimeInterval = 0) -> PlaceReviewCandidate {
        PlaceReviewCandidate(id: id, captureId: nil, name: name, address: address, city: nil,
            latitude: 25.03, longitude: 121.54, evidence: [], confidence: 0.7, missingInfo: [],
            status: status, createdAt: Date(timeIntervalSince1970: 1_800_000_000 - age))
    }
}
#endif
