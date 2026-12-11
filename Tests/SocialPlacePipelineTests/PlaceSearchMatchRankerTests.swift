import CoreLocation
import XCTest
@testable import SAVE

@MainActor
final class PlaceSearchMatchRankerTests: XCTestCase {
    func testChainQueryDropsUnrelatedNoiseAndPreservesDistinctBranchesSortedByNear() {
        let anhe = makeMatch(
            provider: .appleMaps,
            id: "bahe-anhe",
            name: "八和和牛燒肉專門店",
            address: "4號 安和路一段102巷, 敦安里, 大安區, 台北市, 106064, 台灣",
            latitude: 25.0332,
            longitude: 121.5528
        )
        let laoshandong = makeMatch(
            provider: .appleMaps,
            id: "laoshandong",
            name: "老山東牛肉麵",
            address: "70號 西寧南路, 萬華區, 台北市, 108001, 台灣",
            latitude: 25.0445,
            longitude: 121.5063
        )
        let wagyushabu = makeMatch(
            provider: .appleMaps,
            id: "wagyushabu",
            name: "和牛涮",
            address: "280號 文化路一段, 板橋區, 新北市, 220002, 台灣",
            latitude: 25.0150,
            longitude: 121.4660
        )
        let dunbei = makeMatch(
            provider: .appleMaps,
            id: "bahe-dunbei",
            name: "八和和牛燒肉專門店 敦北店",
            address: "100號 敦化北路, 松山區, 台北市, 105, 台灣",
            latitude: 25.0548,
            longitude: 121.5491
        )

        let nearDunbei = CLLocationCoordinate2D(latitude: 25.0540, longitude: 121.5490)
        let rankedNearDunbei = PlaceSearchMatchRanker.rank(
            [anhe, laoshandong, wagyushabu, dunbei],
            for: "八和和牛",
            near: nearDunbei
        )
        XCTAssertEqual(rankedNearDunbei.map(\.id), ["bahe-dunbei", "bahe-anhe"])

        let nearAnhe = CLLocationCoordinate2D(latitude: 25.0330, longitude: 121.5530)
        let rankedNearAnhe = PlaceSearchMatchRanker.rank(
            [dunbei, laoshandong, wagyushabu, anhe],
            for: "八和和牛",
            near: nearAnhe
        )
        XCTAssertEqual(rankedNearAnhe.map(\.id), ["bahe-anhe", "bahe-dunbei"])
    }

    func testSimplifiedTraditionalEquivalenceAndLatinMultiTokenBrandFiltering() {
        let simplifiedMatch = makeMatch(
            provider: .appleMaps,
            id: "bahe-hans",
            name: "八和和牛烧肉专门店",
            address: "台北市大安区安和路一段102巷4号",
            latitude: 25.0332,
            longitude: 121.5528
        )
        let noise = makeMatch(
            provider: .appleMaps,
            id: "noise",
            name: "老山東牛肉麵",
            address: "台北市萬華區西寧南路70號",
            latitude: 25.0445,
            longitude: 121.5063
        )
        let cjkRanked = PlaceSearchMatchRanker.rank([noise, simplifiedMatch], for: "八和和牛燒肉", near: nil)
        XCTAssertEqual(cjkRanked.map(\.id), ["bahe-hans"])

        let blueBottle1 = makeMatch(
            provider: .googlePlaces,
            id: "bb-aoyama",
            name: "Blue Bottle Coffee - Aoyama Cafe",
            address: "3-13-14 Minami-Aoyama, Minato City, Tokyo",
            latitude: 35.6655,
            longitude: 139.7130
        )
        let blueBottle2 = makeMatch(
            provider: .googlePlaces,
            id: "bb-shinjuku",
            name: "Blue Bottle Coffee - Shinjuku Cafe",
            address: "4-1-6 Shinjuku, Shinjuku City, Tokyo",
            latitude: 35.6889,
            longitude: 139.7010
        )
        let starbucks = makeMatch(
            provider: .googlePlaces,
            id: "sbux",
            name: "Starbucks Coffee",
            address: "Shibuya, Tokyo",
            latitude: 35.6595,
            longitude: 139.7004
        )
        let latinRanked = PlaceSearchMatchRanker.rank(
            [starbucks, blueBottle1, blueBottle2],
            for: "Blue Bottle Coffee",
            near: CLLocationCoordinate2D(latitude: 35.6890, longitude: 139.7005)
        )
        XCTAssertEqual(latinRanked.map(\.id), ["bb-shinjuku", "bb-aoyama"])
    }

    func testSemanticFallbackDoesNotDropAllResultsWhenNoLexicalOverlapExists() {
        let cafeA = makeMatch(
            provider: .googlePlaces,
            id: "cafe-a",
            name: "Fika Fika Cafe",
            address: "台北市中山區伊通街33號",
            latitude: 25.0510,
            longitude: 121.5345
        )
        let cafeB = makeMatch(
            provider: .googlePlaces,
            id: "cafe-b",
            name: "Simple Kaffa",
            address: "台北市中正區忠孝東路二段27號",
            latitude: 25.0435,
            longitude: 121.5270
        )
        let ranked = PlaceSearchMatchRanker.rank(
            [cafeA, cafeB],
            for: "手沖咖啡",
            near: CLLocationCoordinate2D(latitude: 25.0436, longitude: 121.5271)
        )
        XCTAssertEqual(ranked.map(\.id), ["cafe-b", "cafe-a"])
    }

    func testCrossProviderDedupMergesSameBranchWithin150mAndPreservesSiblingBranches() {
        let googleBranch1 = makeMatch(
            provider: .googlePlaces,
            id: "g-1",
            name: "八和和牛燒肉專門店",
            address: "106台灣台北市大安區安和路一段102巷4號",
            latitude: 25.03320,
            longitude: 121.55280
        )
        let appleBranch1Dup = makeMatch(
            provider: .appleMaps,
            id: "a-1",
            name: "八和和牛燒肉專門店",
            address: "4號 安和路一段102巷, 大安區, 台北市, 106064, 台灣",
            latitude: 25.03340, // ~22m away
            longitude: 121.55290
        )
        let appleBranch2 = makeMatch(
            provider: .appleMaps,
            id: "a-2",
            name: "八和和牛燒肉專門店",
            address: "100號 敦化北路, 松山區, 台北市, 105, 台灣",
            latitude: 25.05480, // ~2.4km away
            longitude: 121.54910
        )

        let ranked = PlaceSearchMatchRanker.rank(
            [googleBranch1, appleBranch1Dup, appleBranch2],
            for: "八和和牛",
            near: nil
        )
        XCTAssertEqual(ranked.map(\.id), ["g-1", "a-2"])
    }

    func testSingleTokenBrandQueryDropsSharedPrefixLookalikesAndHandlesInvalidNear() {
        let ws1 = makeMatch(
            provider: .appleMaps,
            id: "ws-1",
            name: "和牛涮 日式鍋物放題 台北林森北店",
            address: "台北市中山區林森北路",
            latitude: 25.052,
            longitude: 121.525
        )
        let ws2 = makeMatch(
            provider: .appleMaps,
            id: "ws-2",
            name: "和牛涮 日式鍋物放題 板橋文化店",
            address: "新北市板橋區文化路一段280號",
            latitude: 25.015,
            longitude: 121.466
        )
        let lookalike = makeMatch(
            provider: .appleMaps,
            id: "other-wagyu",
            name: "和牛燒肉",
            address: "台北市大安區",
            latitude: 25.033,
            longitude: 121.553
        )
        let ranked = PlaceSearchMatchRanker.rank(
            [lookalike, ws1, ws2],
            for: "和牛涮",
            near: CLLocationCoordinate2D(latitude: 25.016, longitude: 121.467)
        )
        XCTAssertEqual(ranked.map(\.id), ["ws-2", "ws-1"])

        let nanSafe = PlaceSearchMatchRanker.rank(
            [ws1, ws2],
            for: "和牛涮",
            near: CLLocationCoordinate2D(latitude: .nan, longitude: 0)
        )
        XCTAssertEqual(nanSafe.map(\.id), ["ws-1", "ws-2"])

        // Reverse-ordered Apple Maps address ("4號 安和路一段102巷...") matches user-order address query ("安和路一段102巷4號").
        let appleAnhe = makeMatch(
            provider: .appleMaps,
            id: "a-anhe",
            name: "八和和牛燒肉專門店",
            address: "4號 安和路一段102巷, 大安區, 台北市, 106064, 台灣",
            latitude: 25.0332,
            longitude: 121.5528
        )
        let addrRanked = PlaceSearchMatchRanker.rank([lookalike, appleAnhe], for: "安和路一段102巷4號", near: nil)
        XCTAssertEqual(addrRanked.map(\.id), ["a-anhe"])

        // Mixed EN/CJK query and 1-char query.
        let xover = makeMatch(
            provider: .googlePlaces,
            id: "xover",
            name: "COFFEE XOVER 咖啡手搖概念店",
            address: "台北市中山區錦西街31號",
            latitude: 25.058,
            longitude: 121.522
        )
        let sbux = makeMatch(
            provider: .googlePlaces,
            id: "sbux",
            name: "Starbucks Coffee",
            address: "台北市中山區",
            latitude: 25.058,
            longitude: 121.523
        )
        XCTAssertEqual(PlaceSearchMatchRanker.rank([sbux, xover], for: "COFFEE XOVER 咖啡", near: nil).map(\.id), ["xover"])
        XCTAssertEqual(PlaceSearchMatchRanker.rank([sbux, ws1], for: "牛", near: nil).map(\.id), ["ws-1"])
    }

    @MainActor
    func testPlaceResolverServiceIntegratesRankerAndLocationSorting() async throws {
        final class StubGoogle: GooglePlacesServiceProtocol {
            func searchPlace(query: String, near: CLLocationCoordinate2D?) async throws -> [GooglePlaceMatch] {
                throw GooglePlacesError.noResults
            }
            func getPlaceDetails(placeId: String) async throws -> GooglePlaceDetails {
                throw GooglePlacesError.noResults
            }
            func photoURL(reference: String, maxWidth: Int) -> URL? { nil }
        }
        final class StubApple: AppleMapsPlaceSearchServiceProtocol {
            func searchPlace(query: String, near: CLLocationCoordinate2D?) async throws -> [PlaceProviderMatch] {
                [
                    PlaceProviderMatch(
                        provider: .appleMaps, id: "bahe-anhe", name: "八和和牛燒肉專門店",
                        address: "4號 安和路一段102巷, 敦安里, 大安區, 台北市, 106064, 台灣",
                        latitude: 25.0332, longitude: 121.5528,
                        rating: nil, reviewCount: nil, priceLevel: nil, types: [], coordinateSystem: .wgs84
                    ),
                    PlaceProviderMatch(
                        provider: .appleMaps, id: "laoshandong", name: "老山東牛肉麵",
                        address: "70號 西寧南路, 萬華區, 台北市, 108001, 台灣",
                        latitude: 25.0445, longitude: 121.5063,
                        rating: nil, reviewCount: nil, priceLevel: nil, types: [], coordinateSystem: .wgs84
                    ),
                    PlaceProviderMatch(
                        provider: .appleMaps, id: "wagyushabu", name: "和牛涮",
                        address: "280號 文化路一段, 板橋區, 新北市, 220002, 台灣",
                        latitude: 25.0150, longitude: 121.4660,
                        rating: nil, reviewCount: nil, priceLevel: nil, types: [], coordinateSystem: .wgs84
                    ),
                    PlaceProviderMatch(
                        provider: .appleMaps, id: "bahe-dunbei", name: "八和和牛燒肉專門店 敦北店",
                        address: "100號 敦化北路, 松山區, 台北市, 105, 台灣",
                        latitude: 25.0548, longitude: 121.5491,
                        rating: nil, reviewCount: nil, priceLevel: nil, types: [], coordinateSystem: .wgs84
                    )
                ]
            }
        }
        final class EmptyBackend: BackendPlaceResolverServiceProtocol {
            func searchPlace(query: String, near: CLLocationCoordinate2D?) async throws -> [PlaceProviderMatch] { [] }
        }

        let resolver = PlaceResolverService(
            googlePlacesService: StubGoogle(),
            appleMapsPlaceSearchService: StubApple(),
            backendPlaceResolverService: EmptyBackend()
        )
        let matches = try await resolver.searchPlace(
            query: "八和和牛",
            near: CLLocationCoordinate2D(latitude: 25.0545, longitude: 121.5492)
        )
        XCTAssertEqual(matches.map(\.id), ["bahe-dunbei", "bahe-anhe"])
    }

    func testPartialBrandMatchRanksBelowCompleteMultiTokenQueryMatchEvenWhenCloser() {
        let nearbyWrongCity = makeMatch(
            provider: .googlePlaces,
            id: "sbux-taipei",
            name: "Starbucks Coffee",
            address: "台北市大安區忠孝東路四段",
            latitude: 25.0418,
            longitude: 121.5490
        )
        let requestedBranch = makeMatch(
            provider: .googlePlaces,
            id: "sbux-shibuya",
            name: "Starbucks Shibuya Tsutaya",
            address: "21-6 Udagawacho, Shibuya City, Tokyo",
            latitude: 35.6595,
            longitude: 139.7004
        )
        let taipeiUser = CLLocationCoordinate2D(latitude: 25.0419, longitude: 121.5491)
        let ranked = PlaceSearchMatchRanker.rank(
            [nearbyWrongCity, requestedBranch],
            for: "Starbucks Shibuya",
            near: taipeiUser
        )
        XCTAssertEqual(ranked.map(\.id), ["sbux-shibuya", "sbux-taipei"])
    }

    func testGenericCategoryQueryPreservesValidVenuesWithoutLiteralCategoryName() {
        let louisa = makeMatch(
            provider: .googlePlaces,
            id: "louisa",
            name: "路易莎",
            address: "台北市大安區仁愛路四段",
            latitude: 25.0378,
            longitude: 121.5490,
            types: ["cafe"]
        )
        let literalCafe = makeMatch(
            provider: .googlePlaces,
            id: "literal-cafe",
            name: "某某咖啡",
            address: "台北市大安區忠孝東路四段",
            latitude: 25.0418,
            longitude: 121.5510,
            types: ["cafe"]
        )
        let noTypesCafe = makeMatch(
            provider: .appleMaps,
            id: "simple-kaffa",
            name: "Simple Kaffa",
            address: "台北市中正區忠孝東路二段27號",
            latitude: 25.0435,
            longitude: 121.5270,
            types: []
        )

        let pureCategory = PlaceSearchMatchRanker.rank(
            [louisa, literalCafe, noTypesCafe],
            for: "咖啡",
            near: CLLocationCoordinate2D(latitude: 25.0380, longitude: 121.5490)
        )
        XCTAssertEqual(Set(pureCategory.map(\.id)), Set(["literal-cafe", "louisa", "simple-kaffa"]))

        let cityCategory = PlaceSearchMatchRanker.rank(
            [louisa, literalCafe],
            for: "台北 咖啡",
            near: CLLocationCoordinate2D(latitude: 25.0380, longitude: 121.5490)
        )
        XCTAssertEqual(Set(cityCategory.map(\.id)), Set(["literal-cafe", "louisa"]))
    }

    private func makeMatch(
        provider: PlaceMatchProvider,
        id: String,
        name: String,
        address: String,
        latitude: Double,
        longitude: Double,
        types: [String] = []
    ) -> PlaceProviderMatch {
        PlaceProviderMatch(
            provider: provider,
            id: id,
            name: name,
            address: address,
            latitude: latitude,
            longitude: longitude,
            rating: nil,
            reviewCount: nil,
            priceLevel: nil,
            types: types,
            coordinateSystem: .wgs84
        )
    }
}
