#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import SwiftUI
import MapKit
import UIKit
import XCTest
import Combine
@testable import SAVE

/// Simulator-hosted component evidence, not a full-app UI or account integration test.
@MainActor
final class LivePlanningSurfaceTests: XCTestCase {
    func testRepeatedPocketCitySearchResendsTheSameBounds() throws {
        let region = MKCoordinateRegion(center: .init(latitude: 25.1, longitude: 121.8),
                                        span: .init(latitudeDelta: 0.012, longitudeDelta: 0.012))
        let first = try XCTUnwrap(PocketCityViewport(region, requestID: 1))
        let repeated = try XCTUnwrap(PocketCityViewport(region, requestID: 2))
        XCTAssertEqual(first.bounds, repeated.bounds)
        XCTAssertNotEqual(first, repeated)
        XCTAssertEqual(repeated, PocketCityViewport(region, requestID: 2))
    }

    func testPublicGuideChooserLightAndDarkWithoutWriting() async throws {
        let now = Date()
        let page = try LivePublicDiscoveryModelTests.page(now: now).validated(at: now)
        let venue = try XCTUnwrap(page.venues.first)
        var renderedModels: [LivePublicGuideModel] = []
        func freshChooser() -> LivePublicGuideChooser {
            let model = LivePublicGuideModel(venue: venue, expiresAt: page.expiresAt,
                ownerSubject: "component-fixture", sessionGeneration: 0, backend: PublicGuideComponentBackend(),
                sessionIsCurrent: { true }, now: { now })
            renderedModels.append(model)
            return LivePublicGuideChooser(venue: venue, expiresAt: page.expiresAt, ownerSubject: "component-fixture",
                sessionGeneration: 0, model: model,
                onDestination: { _ in XCTFail("Rendering must not open Guide or manage lists") },
                onClose: { XCTFail("Rendering must not dismiss") })
        }
        try await recordComponent("public-guide-chooser", beforeCapture: {
            let model = try XCTUnwrap(renderedModels.last)
            let ready = self.expectation(description: "Each theme mounts a fresh ready chooser")
            let observation = model.$state.filter { $0 == .ready }.prefix(1).sink { _ in ready.fulfill() }
            await self.fulfillment(of: [ready], timeout: 2)
            XCTAssertEqual(model.state, .ready)
            XCTAssertEqual(model.lists.count, 2)
            XCTAssertFalse(model.attemptedWrite)
            withExtendedLifetime(observation) {}
        }) { freshChooser() }
        XCTAssertEqual(renderedModels.count, 2)
        XCTAssertTrue(renderedModels.allSatisfy { !$0.attemptedWrite })
        renderedModels.forEach { $0.deactivate() }
    }

    func testPublicDiscoverySummaryAndDetailLightAndDark() async throws {
        let now = Date()
        let raw = try LivePublicDiscoveryModelTests.page(now: now)
        let page = try raw.validated(at: now)
        let model = LivePublicDiscoveryModel(backend: DiscoveryComponentBackend(page: raw),
                                            sessionIsCurrent: { true }, now: { now })
        await model.refresh(try LivePublicDiscoveryModelTests.viewport())
        XCTAssertEqual(model.page?.venues.count, 1)
        try await recordComponent("public-discovery-summary") {
            VStack { Spacer(); LivePublicDiscoverySummary(model: model,
                onRetry: { XCTFail("Rendering must not reload") },
                onMore: { XCTFail("Rendering must not paginate") }).demoCard() }
        }
        let venue = try XCTUnwrap(page.venues.first)
        try await recordComponent("public-discovery-detail") {
            LivePublicDiscoveryDetail(venue: venue, ownerSubject: "component-fixture", sessionGeneration: 0,
                alreadySaved: false, isSaving: false, saveError: nil,
                onSave: { XCTFail("Rendering must not save") },
                onDirections: { XCTFail("Rendering must not navigate") },
                onClose: { XCTFail("Rendering must not dismiss") }, discoveryExpiresAt: page.expiresAt,
                onGuideDestination: { _ in XCTFail("Rendering must not navigate to a Guide") })
        }
        model.clear()
    }

    func testGuideReadyAndProgressComponentsLightAndDark() async throws {
        let model = LiveRoutePlan(ownerSubject: "component-fixture", sessionGeneration: 0,
                                  makeDirections: { _ in GuideComponentDirections() }, sessionIsCurrent: { true })
        let stops = try fixtures.prefix(2).map { try XCTUnwrap(LiveMapPlace.saved($0)) }
        model.beginsAt = Date(timeIntervalSince1970: 1_800_000_000)
        await model.build(stops, listID: UUID())
        XCTAssertTrue(model.isAccessValidated)
        try await recordComponent("guide-ready") {
            LiveGuidePanel(title: "週六下午", plan: model,
                           onManage: { XCTFail("Rendering must not open team settings") },
                           onSelect: { _ in XCTFail("Rendering must not open stop") })
                .frame(height: 485).demoCard()
        }
        model.start(); model.advance()
        try await recordComponent("guide-progress") {
            LiveGuidePanel(title: "週六下午", plan: model,
                           onManage: { XCTFail("Rendering must not open team settings") },
                           onSelect: { _ in XCTFail("Rendering must not open stop") })
                .frame(height: 485).demoCard()
        }
        XCTAssertEqual(model.currentIndex, 1)
    }

    func testLibraryComponentLightAndDark() async throws {
        try await recordComponent("library") {
            LivePlanningLibraryView(places: fixtures, isLoading: false,
                                    onOpen: { _ in XCTFail("Rendering must not open a place") },
                                    onCapture: { XCTFail("Rendering must not start capture") })
        }
    }

    func testPendingLibraryBatchLightAndDark() async throws {
        let source = PlaceReviewCandidate(id: UUID(), captureId: nil, name: "貼文裡的咖啡店",
            address: "尚未確認地址", city: nil, latitude: nil, longitude: nil,
            evidence: [], confidence: nil, missingInfo: [], status: "source_only", createdAt: Date())
        let possible = PlaceReviewCandidate(id: UUID(), captureId: nil, name: "信義區午餐線索",
            address: "台北市信義區 · 請確認店址", city: "台北", latitude: 25.033,
            longitude: 121.565, evidence: [], confidence: nil, missingInfo: [],
            status: "review", createdAt: Date())
        func library() -> some View {
            LivePlanningLibraryView(places: Array(fixtures.prefix(1)), isLoading: false,
                onOpen: { _ in XCTFail("Rendering must not open saved detail") },
                onCapture: { XCTFail("Rendering must not start capture") },
                reviewCandidates: [source, possible], reviewBatchIDs: [source.id, possible.id],
                onOpenReview: { _ in XCTFail("Rendering must not confirm or open a clue") },
                onClearReviewBatch: { XCTFail("Rendering must not clear the current batch") }, reviewOnly: true)
        }
        try await recordComponent("library-review-batch") { library() }
        try await recordComponent("library-review-batch-AX", dynamicTypeSize: .accessibility3) { library() }
    }

    func testPassportComponentLightAndDark() async throws {
        try await recordComponent("passport") {
            LivePlanningPassportView(places: fixtures,
                                     onOpenLibrary: { XCTFail("Rendering must not navigate") },
                                     onOpenAccount: { XCTFail("Rendering must not open account settings") })
        }
    }

    func testPlaceDetailComponentLightAndDark() async throws {
        var place = fixtures[0]
        place.note = "手寫筆記：想坐窗邊，先散步再來喝咖啡。\n這段原文必須保留。\n和朋友確認集合時間。\n備案留到下雨時使用。\n下一行應該可展開閱讀。"
        place.sourceUrl = "https://example.invalid/posts/saved-place"
        let pin = try XCTUnwrap(LiveMapPlace.saved(place))
        try await recordComponent("place-detail") {
            LivePlaceDetail(pin: pin, isSaving: false, saveError: nil,
                onSave: nil, onOpenSaved: { XCTFail("Render must not open saved editor") },
                onDirections: { XCTFail("Render must not start navigation") },
                onAddToOuting: nil, canAddToOuting: false,
                onClose: { XCTFail("Render must not close detail") })
        }
    }

    func testSourceLinkDoesNotPromotePrivateNoteURLs() throws {
        var place = fixtures[0]
        place.note = "Private note https://example.invalid/personal"
        let pin = try XCTUnwrap(LiveMapPlace.saved(place))
        XCTAssertNil(LivePlaceSourceLink.url(for: pin))
        XCTAssertEqual(pin.place.note, place.note)
    }

    func testSourceLinksAcceptExplicitWebSourcesAndRejectCredentialsOrSchemes() throws {
        var place = fixtures[0]
        for value in ["javascript:alert(1)", "file:///private/note", "https://user:pass@example.invalid/source"] {
            place.sourceUrl = value
            XCTAssertNil(LivePlaceSourceLink.url(for: try XCTUnwrap(LiveMapPlace.saved(place))))
        }
        place.sourceUrl = " https://example.invalid/posts/saved-place "
        XCTAssertEqual(LivePlaceSourceLink.url(for: try XCTUnwrap(LiveMapPlace.saved(place)))?.host, "example.invalid")
    }

    func testCityTripShareBuilderBuildsValidAppClipLinkAndStripsPrivateNotes() throws {
        var taipeiPlaces: [Place] = []
        for idx in 0..<25 {
            let p = Place(
                id: UUID(),
                name: "台北店 \(idx)",
                address: "台北市大安區永康街\(idx)號",
                latitude: 25.033 + Double(idx) * 0.0001,
                longitude: 121.529,
                googlePlaceId: nil,
                category: .cafe,
                status: .wantToGo,
                rating: nil,
                note: "PRIVATE_DOOR_CODE_\(idx)",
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
                createdAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(idx))
            )
            taipeiPlaces.append(p)
        }
        XCTAssertNil(LiveCityTripShareBuilder.shareURL(for: .all, places: taipeiPlaces, language: .traditionalChinese))
        XCTAssertNil(LiveCityTripShareBuilder.shareURL(for: .shanghai, places: taipeiPlaces, language: .traditionalChinese))

        let trip = try XCTUnwrap(LiveCityTripShareBuilder.makeSharedTrip(for: .taipei, places: taipeiPlaces, language: .traditionalChinese))
        XCTAssertTrue(trip.stops.allSatisfy { $0.note == nil }, "City trip share must never include private notes")
        let url = try XCTUnwrap(trip.toURL())
        XCTAssertTrue(url.absoluteString.contains("/trip/"))
        XCTAssertFalse(url.absoluteString.contains("PRIVATE_DOOR_CODE"))

        // Single-place App Clip link also strips private notes.
        let placeURL = try XCTUnwrap(SharedPlaceData.from(place: taipeiPlaces[0]).toURL())
        XCTAssertTrue(placeURL.absoluteString.contains("/p/"))
        XCTAssertFalse(placeURL.absoluteString.contains("PRIVATE_DOOR_CODE"))
    }

    func testPlaceDetailGalleryCollectsMultiPhotoURLsDeduplicatesAndEnforcesAttributionProperty() throws {
        var state: UInt64 = 0xD00D_2090
        func nextInt(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int(state % UInt64(upper))
        }
        let apiBase = "https://api.savvy.example"
        let pool = [
            "https://store.is.autonavi.com/showpic/a1.jpg",
            "https://aos-comment.amap.com/p/a2.jpg",
            "https://places.googleapis.com/v1/places/ChIJ123/photos/PH1/media?maxWidthPx=800",
            "https://places.googleapis.com/v1/places/ChIJ123/photos/PH2/media?maxWidthPx=800",
            "https://lh3.googleusercontent.com/p/abc123",
            "http://store.is.autonavi.com/insecure.jpg",
            "https://user:pass@store.is.autonavi.com/secret.jpg",
            "file:///tmp/local.jpg"
        ]

        // Deterministic multi-photo ordering & Railway proxy rewrite when direct Google key is absent.
        var multiPlace = fixtures[0]
        multiPlace.businessPhotoUrls = [pool[0], pool[2], pool[3], pool[0]]
        let multiItems = LivePlaceDetailGallery.resolveItems(
            for: multiPlace, hydrated: nil, allowsGooglePhotos: true, hasDirectGoogleKey: false, apiBaseURL: apiBase
        )
        XCTAssertEqual(multiItems.count, 3)
        XCTAssertFalse(multiItems[0].requiresGoogleAttribution)
        XCTAssertTrue(multiItems[1].requiresGoogleAttribution)
        XCTAssertTrue(multiItems[2].requiresGoogleAttribution)
        if case .proxied(let proxyURL) = multiItems[1].kind {
            XCTAssertEqual(proxyURL.path, "/v0/places/photo")
        } else {
            XCTFail("Expected Google v1 photo to rewrite to Railway proxy when direct key is absent")
        }

        // Direct Google photo item provides a Railway proxy fallback URL if direct loading fails;
        // non-Google and already-proxied items return nil.
        let directItems = LivePlaceDetailGallery.resolveItems(
            for: multiPlace, hydrated: nil, allowsGooglePhotos: true, hasDirectGoogleKey: true, apiBaseURL: apiBase
        )
        XCTAssertEqual(directItems.count, 3)
        XCTAssertNil(LivePlaceDetailGallery.proxyFallbackURL(for: directItems[0], apiBaseURL: apiBase))
        let fallbackProxy = try XCTUnwrap(LivePlaceDetailGallery.proxyFallbackURL(for: directItems[1], apiBaseURL: apiBase))
        XCTAssertEqual(fallbackProxy.path, "/v0/places/photo")
        XCTAssertNil(LivePlaceDetailGallery.proxyFallbackURL(for: multiItems[1], apiBaseURL: apiBase))

        // Railway proxy URLs in businessPhotoUrls and extraPhotoURLs must be excluded when allowsGooglePhotos == false.
        let rawProxyURL = try XCTUnwrap(URL(string: "\(apiBase)/v0/places/photo?ref=places/ChIJ123/photos/PH1&maxWidthPx=800"))
        var proxyPlace = fixtures[0]
        proxyPlace.businessPhotoUrls = [rawProxyURL.absoluteString]
        let disallowedProxyItems = LivePlaceDetailGallery.resolveItems(
            for: proxyPlace,
            hydrated: nil,
            extraPhotoURLs: [(url: rawProxyURL, requiresGoogleAttribution: false)],
            allowsGooglePhotos: false,
            hasDirectGoogleKey: false,
            apiBaseURL: apiBase
        )
        XCTAssertTrue(disallowedProxyItems.isEmpty, "Proxy Google photos must be blocked when allowsGooglePhotos is false")

        // Map photo pins AND verified business photo gallery must never promote unverified sourceImageUrl
        // or hydrated saved-source/social preview images into unlabelled business photos.
        var sourceOnlyPlace = fixtures[0]
        sourceOnlyPlace.businessPhotoUrls = nil
        let sourcePreviewURL = try XCTUnwrap(URL(string: "https://cdn.example.invalid/post-screenshot.jpg"))
        sourceOnlyPlace.sourceImageUrl = sourcePreviewURL.absoluteString
        XCTAssertFalse(LiveBusinessPhotoSource.resolve(sourceOnlyPlace).hasPhoto)
        XCTAssertTrue(
            LivePlaceDetailGallery.resolveItems(
                for: sourceOnlyPlace,
                hydrated: .source(.savedSource(sourcePreviewURL)),
                allowsGooglePhotos: true,
                hasDirectGoogleKey: false,
                apiBaseURL: apiBase
            ).isEmpty,
            "sourceImageUrl and hydrated .savedSource must remain outside verified business gallery"
        )
        XCTAssertTrue(
            LivePlaceDetailGallery.resolveItems(
                for: sourceOnlyPlace,
                hydrated: .socialImage(UIImage()),
                allowsGooglePhotos: true,
                hasDirectGoogleKey: false,
                apiBaseURL: apiBase
            ).isEmpty,
            "Hydrated .socialImage must remain outside verified business gallery"
        )

        // Hydrated resolvedPhotoSet URLs passed via extraPhotoInputs strip sourceImageUrl & file:// URLs
        // while keeping up to 6 verified AMap + Railway-proxied Google photos with accurate per-URL attribution.
        let hydratedURLs: [URL] = [
            sourcePreviewURL,
            URL(fileURLWithPath: "/tmp/bundled-duplicate.jpg"),
            try XCTUnwrap(URL(string: "https://store.is.autonavi.com/showpic/hydrated1.jpg")),
            try XCTUnwrap(URL(string: "\(apiBase)/v0/places/photo?ref=places/ChIJ123/photos/H1&maxWidthPx=800")),
            try XCTUnwrap(URL(string: "\(apiBase)/v0/places/photo?ref=places/ChIJ123/photos/H2&maxWidthPx=800")),
            try XCTUnwrap(URL(string: "\(apiBase)/v0/places/photo?ref=places/ChIJ123/photos/H3&maxWidthPx=800")),
            try XCTUnwrap(URL(string: "\(apiBase)/v0/places/photo?ref=places/ChIJ123/photos/H4&maxWidthPx=800")),
            try XCTUnwrap(URL(string: "\(apiBase)/v0/places/photo?ref=places/ChIJ123/photos/H5&maxWidthPx=800")),
            try XCTUnwrap(URL(string: "\(apiBase)/v0/places/photo?ref=places/ChIJ123/photos/H6&maxWidthPx=800"))
        ]
        let hydratedExtras = LivePlaceDetailGallery.extraPhotoInputs(from: hydratedURLs, apiBaseURL: apiBase)
        let hydratedGallery = LivePlaceDetailGallery.resolveItems(
            for: sourceOnlyPlace,
            hydrated: nil,
            extraPhotoURLs: hydratedExtras,
            allowsGooglePhotos: true,
            hasDirectGoogleKey: false,
            apiBaseURL: apiBase
        )
        XCTAssertEqual(hydratedGallery.count, LivePlaceDetailGallery.maxGalleryPhotos)
        XCTAssertFalse(hydratedGallery[0].requiresGoogleAttribution, "AMap photo must not force Google attribution")
        XCTAssertTrue(hydratedGallery.dropFirst().allSatisfy(\.requiresGoogleAttribution))
        XCTAssertFalse(hydratedGallery.contains(where: { $0.id == sourcePreviewURL.absoluteString }))

        // 100-trial seeded property test verifying max-6 cap, deduplication, HTTPS/credential safety, and attribution.
        for trial in 0..<100 {
            var p = fixtures[0]
            let count = nextInt(10)
            p.businessPhotoUrls = (0..<count).map { _ in pool[nextInt(pool.count)] }
            let allowsGoogle = (trial % 2 == 0)
            let items = LivePlaceDetailGallery.resolveItems(
                for: p, hydrated: nil, allowsGooglePhotos: allowsGoogle, hasDirectGoogleKey: false, apiBaseURL: apiBase
            )
            XCTAssertLessThanOrEqual(items.count, LivePlaceDetailGallery.maxGalleryPhotos)
            XCTAssertEqual(Set(items.map(\.id)).count, items.count, "Gallery items must be deduplicated")
            for item in items {
                if !allowsGoogle { XCTAssertFalse(item.requiresGoogleAttribution) }
                switch item.kind {
                case .remote(let url), .proxied(let url):
                    XCTAssertEqual(url.scheme?.lowercased(), "https")
                    XCTAssertNil(url.user)
                    XCTAssertNil(url.password)
                case .bundled:
                    break
                }
            }
        }
    }

    func testPlaceDetailGalleryAllowsNonMainlandProxyPhotosWhenTravelerInChinaAndKeepsMainlandAmapOnly() throws {
        let apiBase = "https://api.savvy.example"
        let amapURL = "https://store.is.autonavi.com/showpic/beijing-amap.jpg"
        let googleV1URL = "https://places.googleapis.com/v1/places/ChIJTaipei/photos/PH1/media?maxWidthPx=800"
        let unproxyableGoogleURL = "https://lh3.googleusercontent.com/p/unproxyable-cn"
        let proxy1 = try XCTUnwrap(URL(string: "\(apiBase)/v0/places/photo?ref=places/ChIJTaipei/photos/P1&maxWidth=800"))
        let proxy2 = try XCTUnwrap(URL(string: "\(apiBase)/v0/places/photo?ref=places/ChIJTaipei/photos/P2&maxWidth=800"))
        let proxy3 = try XCTUnwrap(URL(string: "\(apiBase)/v0/places/photo?ref=places/ChIJTaipei/photos/P3&maxWidth=800"))

        // (a) Non-Mainland venue (Taipei) renders Railway-proxied business photos even when traveler GPS is CN (platformAllowsGoogle == false).
        var taipeiPlace = fixtures[0]
        taipeiPlace.name = "醇一拉麵 總店"
        taipeiPlace.latitude = 25.0339
        taipeiPlace.longitude = 121.5645
        taipeiPlace.coordinateSystem = .wgs84
        taipeiPlace.businessPhotoUrls = [googleV1URL, unproxyableGoogleURL, proxy1.absoluteString]

        XCTAssertTrue(
            LivePlaceDetailGallery.allowsGoogleBusinessPhotos(for: taipeiPlace, platformAllowsGoogle: false),
            "Non-Mainland venue must allow Railway-proxied Google business photos when traveler is in CN"
        )
        let taipeiExtras = LivePlaceDetailGallery.extraPhotoInputs(from: [proxy1, proxy2], apiBaseURL: apiBase)
        let taipeiItems = LivePlaceDetailGallery.resolveItems(
            for: taipeiPlace,
            hydrated: .proxiedGoogle(proxy3),
            extraPhotoURLs: taipeiExtras,
            platformAllowsGoogle: false,
            hasDirectGoogleKey: true,
            apiBaseURL: apiBase
        )
        XCTAssertEqual(taipeiItems.count, 4, "Should resolve rewritten v1 proxy + proxy1 + proxy2 + hydrated proxy3, skipping unproxyable direct Google URL in CN")
        XCTAssertTrue(taipeiItems.allSatisfy(\.requiresGoogleAttribution), "All Google/proxied Taipei photos must carry Google attribution")
        for item in taipeiItems {
            if case .proxied(let url) = item.kind {
                XCTAssertEqual(url.path, "/v0/places/photo")
            } else {
                XCTFail("Expected Railway .proxied item for Taipei venue when traveler is in CN, got \(item.kind)")
            }
        }

        // (b) Mainland China venues (Beijing WGS-84 & Shanghai GCJ-02) remain strictly non-Google / AMap-only when platformAllowsGoogle == false.
        var beijingPlace = fixtures[2]
        beijingPlace.name = "北京三里屯餐廳"
        beijingPlace.latitude = 39.9042
        beijingPlace.longitude = 116.4074
        beijingPlace.coordinateSystem = .wgs84
        beijingPlace.businessPhotoUrls = [amapURL, googleV1URL, proxy1.absoluteString]

        XCTAssertFalse(
            LivePlaceDetailGallery.allowsGoogleBusinessPhotos(for: beijingPlace, platformAllowsGoogle: false),
            "Mainland China venue must block Google/proxied photos when platformAllowsGoogle is false"
        )
        let beijingItems = LivePlaceDetailGallery.resolveItems(
            for: beijingPlace,
            hydrated: .proxiedGoogle(proxy3),
            extraPhotoURLs: taipeiExtras,
            platformAllowsGoogle: false,
            hasDirectGoogleKey: false,
            apiBaseURL: apiBase
        )
        XCTAssertEqual(beijingItems.count, 1)
        XCTAssertEqual(beijingItems[0].id, amapURL)
        XCTAssertFalse(beijingItems[0].requiresGoogleAttribution)

        var shanghaiPlace = fixtures[2]
        shanghaiPlace.name = "上海靜安咖啡"
        shanghaiPlace.latitude = 31.2304
        shanghaiPlace.longitude = 121.4737
        shanghaiPlace.coordinateSystem = .gcj02
        shanghaiPlace.businessPhotoUrls = [googleV1URL, proxy1.absoluteString]
        XCTAssertFalse(LivePlaceDetailGallery.allowsGoogleBusinessPhotos(for: shanghaiPlace, platformAllowsGoogle: false))
        XCTAssertTrue(
            LivePlaceDetailGallery.resolveItems(
                for: shanghaiPlace,
                hydrated: .proxiedGoogle(proxy3),
                extraPhotoURLs: taipeiExtras,
                platformAllowsGoogle: false,
                hasDirectGoogleKey: false,
                apiBaseURL: apiBase
            ).isEmpty
        )

        // Invalid coordinates fail closed when platformAllowsGoogle == false.
        var invalidPlace = fixtures[0]
        invalidPlace.latitude = 0
        invalidPlace.longitude = 0
        XCTAssertFalse(LivePlaceDetailGallery.allowsGoogleBusinessPhotos(for: invalidPlace, platformAllowsGoogle: false))
    }

    func testPlaceDetailSilencesApplePlaceNotFoundError() async throws {
#if targetEnvironment(simulator)
        var place = fixtures[0]
        place.name = "醇一拉麵 總店"
        place.address = "台北市大安區市民大道四段123號"
        let pin = try XCTUnwrap(LiveMapPlace.saved(place))
        let reader = NotFoundPlaceInformationReader()
        let infoModel = LivePlaceInformationModel(reader: reader) { owner, generation in
            owner == "cn-traveler" && generation == 1
        }
        let scene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive },
            "Test requires foreground simulator UIWindowScene"
        )
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "place-detail-silent-error.\(UUID().uuidString)"))
        let language = AppLanguageSettings(userDefaults: defaults, preferredLanguages: { ["zh-Hant"] })
        let root = LivePlaceDetail(
            pin: pin,
            isSaving: false,
            saveError: nil,
            ownerSubject: "cn-traveler",
            sessionGeneration: 1,
            informationModel: infoModel,
            onSave: nil,
            onOpenSaved: {},
            onDirections: {},
            onAddToOuting: nil,
            canAddToOuting: false,
            onClose: {}
        )
        .environment(\.appLanguageSettings, language)
        .environment(\.locale, Locale(identifier: "zh-Hant"))

        let host = UIHostingController(rootView: root)
        let size = CGSize(width: 393, height: 852)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
        window.rootViewController = host
        window.isHidden = false
        defer {
            infoModel.cancel()
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        let notFoundExpectation = expectation(description: "Background Apple Maps lookup finishes with .notFound")
        let cancellable = infoModel.$error
            .filter { $0 == .notFound }
            .prefix(1)
            .sink { _ in notFoundExpectation.fulfill() }
        await fulfillment(of: [notFoundExpectation], timeout: 3)
        withExtendedLifetime(cancellable) {}
        try await Task.sleep(nanoseconds: 250_000_000)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        XCTAssertEqual(infoModel.error, .notFound)

        func collectVisibleText(from object: Any) -> [String] {
            var texts: [String] = []
            if let label = object as? UILabel, let text = label.text, !text.isEmpty {
                texts.append(text)
            }
            if let element = object as? NSObject {
                if let accLabel = element.accessibilityLabel, !accLabel.isEmpty {
                    texts.append(accLabel)
                }
                if let accValue = element.accessibilityValue, !accValue.isEmpty {
                    texts.append(accValue)
                }
                if let elements = element.accessibilityElements {
                    for child in elements {
                        texts.append(contentsOf: collectVisibleText(from: child))
                    }
                }
            }
            if let view = object as? UIView {
                for subview in view.subviews {
                    texts.append(contentsOf: collectVisibleText(from: subview))
                }
            }
            return texts
        }

        let renderedTexts = collectVisibleText(from: host.view)
        XCTAssertTrue(
            renderedTexts.contains(where: { $0.contains("醇一拉麵 總店") }),
            "Expected place title in rendered accessibility tree, got: \(renderedTexts)"
        )
        for forbidden in ["找不到確切符合的 Apple 地點", "No exact Apple place match", "重試", "Retry"] {
            XCTAssertFalse(
                renderedTexts.contains(where: { $0.contains(forbidden) }),
                "Place Detail must never display Apple enrichment error text '\(forbidden)'"
            )
        }
#else
        throw XCTSkip("Requires simulator UIWindowScene")
#endif
    }

    func testAssistantGroundingPlacesDecodingSanitizationAndBackwardsCompatibility() async throws {
        // 0. Request builder opts into Google Maps grounding attribution (supportsGroundingSources: true).
        let builtRequest = try XCTUnwrap(
            LiveGroundedAssistantClient.buildRequest(
                query: "台北拉麵",
                places: fixtures,
                language: .traditionalChinese,
                activeCity: .taipei
            )
        )
        XCTAssertEqual(builtRequest.supportsGroundingSources, true)
        let encodedRequestData = try JSONEncoder().encode(builtRequest)
        let encodedRequestJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedRequestData) as? [String: Any])
        XCTAssertEqual(encodedRequestJSON["supportsGroundingSources"] as? Bool, true)

        // 1. Decoding payload WITH groundingPlaces (including valid URLs, invalid/unsafe URLs, duplicates, and >6 overflow).
        let payloadWithGrounding = #"""
        {
          "answer": "推薦台北深夜拉麵與咖啡。",
          "matchedPlaceIds": ["00000000-0000-4000-8000-000000000001"],
          "detectedUrl": null,
          "taxiCard": null,
          "mode": "gemini",
          "model": "gemini-2.5-flash",
          "groundingPlaces": [
            {"title": "醇一拉麵 總店", "uri": "https://maps.google.com/?cid=1001", "placeId": "ChIJ_Ramen1"},
            {"title": "Duplicate By PlaceId", "uri": "https://maps.google.com/?cid=1001-alt", "placeId": "chij_ramen1"},
            {"title": "Duplicate By URI", "uri": "https://maps.google.com/?cid=1001", "placeId": "ChIJ_Other"},
            {"title": "   ", "uri": "https://maps.google.com/?cid=blank"},
            {"title": "Insecure HTTP", "uri": "http://maps.google.com/?cid=insecure"},
            {"title": "XSS Scheme", "uri": "javascript:alert(1)"},
            {"title": "File Scheme", "uri": "file:///etc/passwd"},
            {"title": "Credentialed URL", "uri": "https://user:pass@maps.google.com/?cid=secret"},
            {"title": "Localhost", "uri": "https://localhost/maps"},
            {"title": "Loopback IP", "uri": "https://127.0.0.1/maps"},
            {"title": "IPv6 Literal", "uri": "https://[::1]/maps"},
            {"title": "Private TLD", "uri": "https://maps.internal/place"},
            {"title": "Empty Label Host", "uri": "https://maps..google.com/?cid=bad"},
            {"title": "Onns Shisha Bar", "uri": "https://maps.app.goo.gl/onns123", "placeId": "ChIJ_Onns"},
            {"title": "Rufous Coffee", "uri": "https://www.google.com/maps/place/?q=place_id:ChIJ_Rufous"},
            {"title": "Fika Fika Cafe", "uri": "https://maps.google.com/?cid=1004", "placeId": "ChIJ_Fika"},
            {"title": "Simple Kaffa", "uri": "https://maps.google.com/?cid=1005", "placeId": "ChIJ_Kaffa"},
            {"title": "Moonshine Coffee", "uri": "https://maps.google.com/?cid=1006", "placeId": "ChIJ_Moon"},
            {"title": "Seventh Overflow Place", "uri": "https://maps.google.com/?cid=1007", "placeId": "ChIJ_Seven"}
          ]
        }
        """#

        let decoded = try JSONDecoder().decode(SaveAssistantQueryResponse.self, from: Data(payloadWithGrounding.utf8))
        XCTAssertEqual(decoded.groundingPlaces?.count, 19)

        let local = LiveGroundedPlaceAssistant.evaluate(query: "台北拉麵", in: fixtures)
        let sanitized = LiveGroundedAssistantClient.sanitize(
            response: decoded,
            against: fixtures,
            language: .traditionalChinese,
            fallback: local
        )
        XCTAssertEqual(sanitized.source, .gemini)
        XCTAssertEqual(sanitized.groundingPlaces.count, LiveGroundedAssistantClient.maxGroundingPlaces)
        XCTAssertEqual(
            sanitized.groundingPlaces.map(\.title),
            ["醇一拉麵 總店", "Onns Shisha Bar", "Rufous Coffee", "Fika Fika Cafe", "Simple Kaffa", "Moonshine Coffee"]
        )
        XCTAssertEqual(sanitized.groundingPlaces[0].placeId, "ChIJ_Ramen1")
        XCTAssertNil(sanitized.groundingPlaces[2].placeId)
        for place in sanitized.groundingPlaces {
            XCTAssertNotNil(LiveGroundedAssistantClient.validatedPublicHTTPSURL(place.uri))
        }

        // 2. Backwards-compatible decoding when groundingPlaces is omitted, null, or empty [].
        for (label, extraField) in [
            ("omitted", ""),
            ("null", #", "groundingPlaces": null"#),
            ("empty", #", "groundingPlaces": []"#)
        ] {
            let legacyJSON = #"""
            {
              "answer": "找到 1 個台北地點。",
              "matchedPlaceIds": ["00000000-0000-4000-8000-000000000001"],
              "detectedUrl": null,
              "taxiCard": null,
              "mode": "gemini",
              "model": "gemini-2.5-flash"\#(extraField)
            }
            """#
            let response = try JSONDecoder().decode(SaveAssistantQueryResponse.self, from: Data(legacyJSON.utf8))
            let reply = LiveGroundedAssistantClient.sanitize(
                response: response,
                against: fixtures,
                language: .traditionalChinese,
                fallback: local
            )
            XCTAssertTrue(reply.groundingPlaces.isEmpty, "Expected empty groundingPlaces for \(label) payload")
            XCTAssertEqual(reply.matches.count, 1, "Saved matches must decode cleanly for \(label) payload")
        }

        // 3. Resilient resolve(...) preserves groundingPlaces on success and empties them on offline fallback.
        let resolved = try await LiveGroundedAssistantClient.resolve(
            query: "台北拉麵",
            places: fixtures,
            language: .traditionalChinese,
            activeCity: .taipei,
            remote: { _ in decoded }
        )
        XCTAssertEqual(resolved.groundingPlaces.count, 6)

        let offline = try await LiveGroundedAssistantClient.resolve(
            query: "台北拉麵",
            places: fixtures,
            language: .traditionalChinese,
            activeCity: .taipei,
            remote: { _ in throw URLError(.notConnectedToInternet) }
        )
        XCTAssertEqual(offline.source, .localFallback)
        XCTAssertTrue(offline.groundingPlaces.isEmpty)
    }

    func testAssistantGroundingPlacesCardComponentLightAndDark() async throws {
        let groundingPlaces = [
            LiveAssistantGroundingPlace(
                title: "醇一拉麵 總店",
                uri: "https://maps.google.com/?cid=1001",
                placeId: "ChIJ_Ramen1"
            ),
            LiveAssistantGroundingPlace(
                title: "Onns Shisha Bar",
                uri: "https://maps.app.goo.gl/onns123",
                placeId: "ChIJ_Onns"
            ),
            LiveAssistantGroundingPlace(
                title: "Blocked HTTP",
                uri: "http://maps.google.com/?cid=bad",
                placeId: "ChIJ_Bad"
            )
        ]
        try await recordComponent("ai-grounding-places-card") {
            VStack {
                LiveAssistantGroundingPlacesCard(
                    places: groundingPlaces,
                    onCaptureURL: { _ in XCTFail("Rendering must not trigger capture") }
                )
                Spacer()
            }
        }
    }

    func testMapDeclutterLabelThresholdsAndClusteringSpan() {
        // City / district zoom hides floating name pills unless the pin is active.
        let citySpan = MKCoordinateSpan(latitudeDelta: 0.07, longitudeDelta: 0.07)
        let districtSpan = MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)
        let streetSpan = MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
        XCTAssertFalse(LiveInteractiveMapSurface.shouldShowPinLabel(visibleSpan: citySpan, isActive: false))
        XCTAssertFalse(LiveInteractiveMapSurface.shouldShowPinLabel(visibleSpan: districtSpan, isActive: false))
        XCTAssertTrue(LiveInteractiveMapSurface.shouldShowPinLabel(visibleSpan: citySpan, isActive: true))
        XCTAssertTrue(LiveInteractiveMapSurface.shouldShowPinLabel(visibleSpan: streetSpan, isActive: false))
        XCTAssertFalse(LiveInteractiveMapSurface.shouldShowPinLabel(visibleSpan: MKCoordinateSpan(latitudeDelta: .nan, longitudeDelta: 0.01), isActive: false))

        // Wider clustering span stays finite, clamped, and strictly broader than visibleSpan.
        let widened = LiveInteractiveMapSurface.clusteringSpan(for: citySpan)
        XCTAssertGreaterThan(widened.latitudeDelta, citySpan.latitudeDelta)
        XCTAssertGreaterThan(widened.longitudeDelta, citySpan.longitudeDelta)
        let extreme = LiveInteractiveMapSurface.clusteringSpan(for: MKCoordinateSpan(latitudeDelta: 170, longitudeDelta: 340))
        XCTAssertLessThanOrEqual(extreme.latitudeDelta, 180.0)
        XCTAssertLessThanOrEqual(extreme.longitudeDelta, 360.0)
    }

    func testFriendsMapComponentLightAndDark() async throws {
        let json = #"""
        [{"id":"11111111-1111-4111-8111-111111111111","name":"測試咖啡店","address":"測試街1號","latitude":25.03,"longitude":121.54,"coordinate_system":"WGS84","location_provider":"apple_maps","category":"cafe","status":"visited","stars":null,"caption":null,"shared_at":"2026-11-14T10:00:00Z","author_id":"fixture-a","author_name":"名字非常長的測試朋友小安","author_handle":null,"author_avatar_url":null,"visible_to_followers":true},
         {"id":"22222222-2222-4222-8222-222222222222","name":"測試咖啡店","address":"測試街1號","latitude":25.03,"longitude":121.54,"coordinate_system":"WGS84","location_provider":"apple_maps","category":"cafe","status":"wantToGo","stars":null,"caption":null,"shared_at":"2026-11-14T10:00:00Z","author_id":"fixture-b","author_name":"小明","author_handle":null,"author_avatar_url":null,"visible_to_followers":true}]
        """#
        let posts = try JSONDecoder().decode([SharedPlacePost].self, from: Data(json.utf8))
        let friends = LiveFriendMapPlace.projections(posts: posts)
        let pins = LiveFriendMapPlace.groupedByVenue(friends).compactMap { $0.first?.pin }
        XCTAssertEqual(pins.count, 1)
        XCTAssertEqual(friends.count, 2)
        try await recordComponent("friends-map") {
            LiveInteractiveMapSurface(
                position: .constant(.region(MKCoordinateRegion(center: .init(latitude: 25.03, longitude: 121.54),
                    span: .init(latitudeDelta: 0.008, longitudeDelta: 0.008)))),
                pins: pins, routes: [], activePinID: nil, friends: friends,
                ownerSubject: "component-fixture", sessionGeneration: 0,
                onSelect: { _ in XCTFail("Rendering must not select a friend venue") },
                onCameraSettled: { _, _ in })
        }
    }

    private func recordComponent<Content: View>(
        _ name: String, dynamicTypeSize: DynamicTypeSize = .large,
        beforeCapture: (@MainActor () async throws -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) async throws {
#if targetEnvironment(simulator)
        let scene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive },
            "Component proof requires the simulator test host's foreground UIWindowScene"
        )
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("live-planning-ui-proof", isDirectory: true)
            .appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // Read-only, isolated defaults: no standard preference is read or changed. A fresh
        // suite has no app language value, so the injected supported language determines it.
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "live-planning-proof.\(UUID().uuidString)"))
        let language = AppLanguageSettings(userDefaults: defaults, preferredLanguages: { ["zh-Hant"] })
        XCTAssertEqual(language.language, .traditionalChinese)
        let size = CGSize(width: 393, height: 852)

        for (label, scheme, style) in [
            ("light", ColorScheme.light, UIUserInterfaceStyle.light),
            ("dark", ColorScheme.dark, UIUserInterfaceStyle.dark)
        ] {
            let root = ZStack {
                DateTheme.canvas.ignoresSafeArea()
                content().padding(16)
            }
            .frame(width: size.width, height: size.height)
            .environment(\.appLanguageSettings, language)
            .environment(\.locale, Locale(identifier: "zh-Hant"))
            .environment(\.dynamicTypeSize, dynamicTypeSize)
            .environment(\.colorScheme, scheme)
            .preferredColorScheme(scheme)
            let host = UIHostingController(rootView: root)
            host.overrideUserInterfaceStyle = style
            host.safeAreaRegions = []
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: size)
            window.overrideUserInterfaceStyle = style
            window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
            window.rootViewController = host
            window.isHidden = false
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            host.view.frame = CGRect(origin: .zero, size: size)
            host.view.backgroundColor = UIColor(DateTheme.canvas)
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            // Yield to UIKit/SwiftUI so TextField and the lazy collection actually mount.
            try await Task.sleep(nanoseconds: ["place-detail", "friends-map"].contains(name) ? 1_000_000_000 : 150_000_000)
            try await beforeCapture?()
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            XCTAssertTrue(host.view.window === window)
            XCTAssertEqual(host.view.bounds.size, size)
            XCTAssertEqual(host.traitCollection.userInterfaceStyle, style)

            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            format.opaque = true
            format.preferredRange = .standard
            var complete = false
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor(DateTheme.canvas).resolvedColor(with: host.traitCollection).setFill()
                context.cgContext.fill(CGRect(origin: .zero, size: size))
                complete = host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            }
            XCTAssertTrue(complete, "UIKit reported an incomplete \(name)/\(label) hierarchy draw")
            try assertVisibleRender(image)
            let png = try XCTUnwrap(image.pngData())
            XCTAssertGreaterThan(png.count, 1_024, "A valid component capture must contain image content")
            let filename = "component-only-\(name)-\(label)-393x852pt-2x.png"
            try png.write(to: directory.appendingPathComponent(filename), options: .atomic)
            let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
            attachment.name = filename
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let receipt = XCTAttachment(string: "Component-only proof; real views, synthetic URL-free Places; "
            + "UIKit drawHierarchy; 393x852 points at 2x; Dynamic Type large; zh-Hant; "
            + "light and dark. Not full-app UI, live data, interaction or account proof. Output: \(directory.path)")
        receipt.name = "component-only-\(name)-receipt"
        receipt.lifetime = .keepAlways
        add(receipt)
        print("LIVE_PLANNING_COMPONENT_PROOF \(directory.path)")
#else
        throw XCTSkip("Component render proof runs only in the simulator test host; no device windows")
#endif
    }

    private func assertVisibleRender(_ image: UIImage) throws {
        let cgImage = try XCTUnwrap(image.cgImage)
        XCTAssertEqual(cgImage.width, 786)
        XCTAssertEqual(cgImage.height, 1_704)
        // A broad content check, not a visual baseline: reject uniform/empty canvases.
        let width = 64, height = 128
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            return true
        }
        XCTAssertTrue(rendered)
        var darkest = 255, lightest = 0
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let brightness = (Int(pixels[offset]) + Int(pixels[offset + 1]) + Int(pixels[offset + 2])) / 3
            darkest = min(darkest, brightness)
            lightest = max(lightest, brightness)
        }
        XCTAssertGreaterThan(lightest - darkest, 32, "Capture must contain visible foreground content")
    }

    private var fixtures: [Place] {
        let names = ["測試咖啡店", "測試公園", "測試餐廳", "測試書店"]
        let categories: [PlaceCategory] = [.cafe, .attraction, .food, .shopping]
        return names.indices.map { index in
            Place(id: UUID(uuidString: "00000000-0000-4000-8000-00000000000\(index + 1)")!,
                  name: names[index], address: "測試街 \(index + 1) 號",
                  latitude: 25.03 + Double(index) * 0.001, longitude: 121.54,
                  googlePlaceId: nil, category: categories[index],
                  status: index.isMultiple(of: 2) ? .wantToGo : .visited,
                  rating: nil, note: nil, sourceUrl: nil, sourcePlatform: .other,
                  coordinateSystem: .wgs84, sourceImageUrl: nil, extractedDishes: nil,
                  priceRange: nil, recommender: nil, googleRating: nil,
                  googlePriceLevel: nil, openingHours: nil,
                  createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        }
    }
}

@MainActor
private final class NotFoundPlaceInformationReader: LivePlaceInformationReading {
    func appleItem(identifier: String) async throws -> MKMapItem? { nil }
    func search(name: String, address: String, coordinate: CLLocationCoordinate2D) async throws -> [MKMapItem] { [] }
    func cancel() {}
}

@MainActor
private final class GuideComponentDirections: LiveWalkingDirections {
    func route() async throws -> MKRoute { MKRoute() }
    func cancel() {}
}

@MainActor
private struct DiscoveryComponentBackend: LivePublicDiscoveryBackend {
    let page: LivePublicDiscoveryPage
    func fetchPublicDiscovery(viewport: LivePublicDiscoveryViewport, cursor: String?) async throws -> LivePublicDiscoveryPage { page }
}

@MainActor
private struct PublicGuideComponentBackend: LiveOutingBackend {
    let isConfigured = true
    func fetchCollaborativeListRows() async throws -> [SaveCollaborativeListServerRow] {
        [SaveCollaborativeListServerRow(id: "11111111-1111-4111-8111-111111111111", title: "週六午後・兩個人的半天約會",
            owner_id: "fixture-owner", viewer_role: "editor", items: []),
         SaveCollaborativeListServerRow(id: "22222222-2222-4222-8222-222222222222", title: "朋友的觀察清單",
            owner_id: "fixture-other-owner", viewer_role: "viewer", items: [])]
    }
    func fetchListMembers(listID: UUID) async throws -> [SaveListMemberRow] { throw unexpected() }
    func fetchSharedPosts(mine: Bool, filter: SharedPostFilter, cursor: String?) async throws -> SharedPlacePostsPage { throw unexpected() }
    func createCollaborativeListRow(id: UUID, title: String, note: String?) async throws { throw unexpected() }
    func joinCollaborativeList(code: String) async throws -> SaveCollaborativeListServerRow { throw unexpected() }
    func createListShareCode(listID: UUID, role: SaveListRole) async throws -> (code: String, url: URL) { throw unexpected() }
    func addCollaborativeListItem(listID: UUID, payload: SaveListItem) async throws { throw unexpected() }
    private func unexpected() -> Error {
        XCTFail("Read-only chooser rendering must not access feeds, members or mutations")
        return CocoaError(.userCancelled)
    }
}
#endif
