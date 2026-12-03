import MapKit
import XCTest
@testable import SAVE

final class ShareRouteCodecTests: XCTestCase {
    @MainActor
    func testEmbeddedReceiptIdentityIsStableAcrossEncodingAndInputKeyOrder() throws {
        let inputs = [
            #"{"address":"7 Cap Road","category":"Cafe","id":"","lat":25.2,"lng":121.61,"name":"Offline Receipt","photoURLs":[],"sourceLabel":"Savvy"}"#,
            #"{"sourceLabel":"Savvy","photoURLs":[],"name":"Offline Receipt","lng":121.61,"lat":25.2,"id":"","category":"Cafe","address":"7 Cap Road"}"#
        ]
        let expectedReceiptID = "embedded:fafc194c67fcbe46ca2d550ecd127c97572605925e236fe16e89db985e177f39"
        var ownerAIDs = Set<UUID>()
        for input in inputs {
            let payload = try JSONDecoder().decode(SharedPlaceData.self, from: Data(input.utf8))
            let receipt = SharedPlaceReceipt.embedded(payload)
            for _ in 0..<32 {
                XCTAssertEqual(receipt.id, expectedReceiptID)
                let ownerA = receipt.privatePlace(ownerSubject: "account-a").id
                ownerAIDs.insert(ownerA)
                XCTAssertNotEqual(ownerA, receipt.privatePlace(ownerSubject: "account-b").id)
            }
        }
        XCTAssertEqual(ownerAIDs.count, 1, "Repeated receipt saves must retain one recipient-owned identity")
    }

    @MainActor
    func testSharedPlaceShortCodeKeepsPRouteWithoutDecodingAsPayload() throws {
        let url = try XCTUnwrap(URL(string: "https://sav-e-app.vercel.app/p/AbC123_x"))

        XCTAssertEqual(SharedPlaceData.shortCode(from: url), "AbC123_x")
        XCTAssertNil(SharedPlaceData.from(url: url))
    }

    @MainActor
    func testDemoPlacePathIsNeitherShortCodeNorEmbeddedPayload() throws {
        let url = try XCTUnwrap(URL(string: "https://sav-e-app.vercel.app/p/demo"))

        XCTAssertNil(SharedPlaceData.shortCode(from: url))
        XCTAssertNil(SharedPlaceData.from(url: url))
    }

    @MainActor
    func testSAVEClipLocalInvokeURLDecodesQuarterSheetsPlace() throws {
        let url = try XCTUnwrap(URL(string: Self.saveClipLocalInvokeURL))
        let decoded = try XCTUnwrap(SharedPlaceData.from(url: url))

        XCTAssertNil(SharedPlaceData.shortCode(from: url))
        XCTAssertEqual(decoded.id, "quarter-sheets-pizza-club")
        XCTAssertEqual(decoded.name, "Quarter Sheets Pizza Club")
        XCTAssertEqual(decoded.address, "1305 Portia St, Los Angeles, CA 90026")
        XCTAssertEqual(decoded.lat, 34.0779)
        XCTAssertEqual(decoded.lng, -118.2543)
        XCTAssertEqual(decoded.category, "Food")
        XCTAssertEqual(decoded.rating, 4.6)
        XCTAssertEqual(decoded.reviewCount, 412)
        XCTAssertEqual(decoded.priceRange, "$$")
        XCTAssertEqual(decoded.hours, "Wed-Sun dinner")
        XCTAssertEqual(decoded.sourceLabel, "Google")
        XCTAssertNil(decoded.sourceURL)
        XCTAssertEqual(decoded.note, "Save this for a slow dinner night")
    }

    @MainActor
    func testEmbeddedSharedPlacePayloadStillRoundTrips() throws {
        let payload = SharedPlaceData(
            id: "place_1",
            name: "Kato",
            address: "777 S Alameda St, Los Angeles, CA",
            lat: 34.035,
            lng: -118.238,
            category: "Food",
            rating: 4.8,
            reviewCount: 120,
            priceRange: "$$$",
            hours: "Open",
            sourceLabel: "Instagram",
            sourceURL: "https://www.instagram.com/reel/kato/",
            photoURLs: ["https://example.com/kato.jpg"],
            note: "Tasting menu"
        )

        let url = try XCTUnwrap(payload.toURL())
        let decoded = try XCTUnwrap(SharedPlaceData.from(url: url))

        XCTAssertNil(SharedPlaceData.shortCode(from: url))
        XCTAssertEqual(decoded.name, "Kato")
        XCTAssertEqual(decoded.address, "777 S Alameda St, Los Angeles, CA")
        XCTAssertNotEqual(payload.embeddedReceiptID, payload.withShareNote("Sit at the counter").embeddedReceiptID)

        let otherSource = SharedPlaceData(
            id: payload.id,
            name: payload.name,
            address: payload.address,
            lat: payload.lat,
            lng: payload.lng,
            category: payload.category,
            rating: payload.rating,
            reviewCount: payload.reviewCount,
            priceRange: payload.priceRange,
            hours: payload.hours,
            sourceLabel: payload.sourceLabel,
            sourceURL: "https://example.com/other-source",
            photoURLs: payload.photoURLs,
            note: payload.note
        )
        XCTAssertNotEqual(payload.embeddedReceiptID, otherSource.embeddedReceiptID)
    }

    @MainActor
    func testEmbeddedPlaceRejectsInvalidCoordinatesAndUnsafeURLs() throws {
        let invalidCoordinate = SharedPlaceData(
            id: "place_bad",
            name: "Impossible Place",
            address: "Nowhere",
            lat: 999,
            lng: -118.238,
            category: "Food",
            rating: nil,
            reviewCount: nil,
            priceRange: nil,
            hours: nil,
            sourceLabel: "Savvy",
            sourceURL: "javascript:alert(1)",
            photoURLs: ["file:///private/photo.jpg"],
            note: String(repeating: "a", count: 240)
        )
        let invalidURL = try XCTUnwrap(invalidCoordinate.toURL())
        XCTAssertNil(SharedPlaceData.from(url: invalidURL))

        let validCoordinate = SharedPlaceData(
            id: "place_safe",
            name: "Kato",
            address: "Los Angeles",
            lat: 34.035,
            lng: -118.238,
            category: "Food",
            rating: nil,
            reviewCount: nil,
            priceRange: nil,
            hours: nil,
            sourceLabel: "Savvy",
            sourceURL: "javascript:alert(1)",
            photoURLs: ["file:///private/photo.jpg"],
            note: String(repeating: "a", count: 240)
        )
        let sanitized = try XCTUnwrap(SharedPlaceData.from(url: try XCTUnwrap(validCoordinate.toURL())))
        XCTAssertNil(sanitized.sourceURL)
        XCTAssertTrue(sanitized.photoURLs.isEmpty)
        XCTAssertLessThanOrEqual(sanitized.note?.utf16.count ?? 0, 180)
        var gcj = validCoordinate
        gcj.coordinateSystem = "GCJ-02"
        gcj.locationProvider = "amap"
        gcj.providerMapUrl = "https://uri.amap.com/marker?position=139.699,35.644"
        let gcjDecoded = try XCTUnwrap(SharedPlaceData.from(url: try XCTUnwrap(gcj.toURL())))
        XCTAssertEqual(gcjDecoded.coordinateSystem, "GCJ-02")
        XCTAssertEqual(gcjDecoded.locationProvider, "amap")
        XCTAssertEqual(gcjDecoded.providerMapUrl, "https://uri.amap.com/marker?position=139.699,35.644")
        let receipt = SharedPlaceReceipt.embedded(gcjDecoded)
        XCTAssertEqual(receipt.recipientOwnedPlace().coordinateSystem, .gcj02)
        XCTAssertTrue(receipt.recipientOwnedPlace().isMapKitMappable)
        XCTAssertFalse(receipt.recipientOwnedPlace().hasWGS84Coordinate)
        XCTAssertNil(ShareRoutePayloadSanitizer.publicNote(SavvyGeneratedLine.marking("Debug: private pipeline state")))
        XCTAssertNil(ShareRoutePayloadSanitizer.publicNote("Debug: private pipeline state"))
        XCTAssertEqual(ShareRoutePayloadSanitizer.publicNote("Highlight: the bun was amazing"), "Highlight: the bun was amazing")
        XCTAssertEqual(ShareRoutePayloadSanitizer.publicNote("Vibe: casual counter seats"), "Vibe: casual counter seats")
        XCTAssertEqual(ShareRoutePayloadSanitizer.publicNote("Evidence: keep this as my memory"), "Evidence: keep this as my memory")
        XCTAssertEqual(ShareRoutePayloadSanitizer.publicNote("Access: walk up and wait"), "Access: walk up and wait")
        XCTAssertEqual(ShareRoutePayloadSanitizer.publicNote("Creator handle: @me.and.the.bun"), "Creator handle: @me.and.the.bun")
        XCTAssertEqual(ShareRoutePayloadSanitizer.publicNote("Recommender: Alice suggested the curry"), "Recommender: Alice suggested the curry")
        XCTAssertEqual(ShareRoutePayloadSanitizer.publicNote("Analysis method: I asked the barista"), "Analysis method: I asked the barista")
        XCTAssertEqual(ShareRoutePayloadSanitizer.publicNote("Source handle: @me.and.the.bun"), "Source handle: @me.and.the.bun")
        XCTAssertNil(ShareRoutePayloadSanitizer.publicNote("SavvyMemory/1\n{\"v\":1,\"note\":\"secret\"}"))
        XCTAssertLessThanOrEqual(
            ShareRoutePayloadSanitizer.publicNote(String(repeating: "🍜", count: 180))?.utf16.count ?? 0,
            180
        )

        let queryCredentialed = SharedPlaceData(
            id: "place_query_secret",
            name: "Kato",
            address: "Los Angeles",
            lat: 34.035,
            lng: -118.238,
            category: "Food",
            rating: nil,
            reviewCount: nil,
            priceRange: nil,
            hours: nil,
            sourceLabel: "Savvy",
            sourceURL: "https://example.com/place?token=secret#fragment",
            photoURLs: ["https://example.com/photo.jpg?signature=secret#fragment"],
            note: "Confidence: 92%"
        )
        let safeOutgoing = try XCTUnwrap(SharedPlaceData.from(url: try XCTUnwrap(queryCredentialed.toURL())))
        XCTAssertEqual(safeOutgoing.sourceURL, "https://example.com/place")
        XCTAssertEqual(safeOutgoing.photoURLs, ["https://example.com/photo.jpg"])
        XCTAssertNil(safeOutgoing.note)
    }

    @MainActor
    func testEmbeddedPlaceDropsGooglePhotoURLsFromSharePayloads() throws {
        let attributed = SharedPlaceData(
            id: "place_photo",
            name: "Harbor Oven",
            address: "Los Angeles",
            lat: 34.052,
            lng: -118.243,
            category: "Food",
            rating: nil,
            reviewCount: nil,
            priceRange: nil,
            hours: nil,
            sourceLabel: "Google",
            sourceURL: "https://maps.google.com/?cid=1",
            photoURLs: [
                "https://maps.googleapis.com/maps/api/place/photo?maxwidth=800&photo_reference=abc",
                "places/ChIJ123/photos/ABC",
                "https://example.com/own.jpg",
            ],
            note: nil
        )

        let shareURL = try XCTUnwrap(attributed.toURL())
        let decoded = try XCTUnwrap(SharedPlaceData.from(url: shareURL))
        XCTAssertEqual(decoded.photoURLs, ["https://example.com/own.jpg"])
        XCTAssertNil(decoded.sourceURL)
        assertNoGoogleDomainURLs(in: shareURL)
        assertNoGoogleDomainURLs(in: decoded)
    }

    @MainActor
    func testSharedPublicPayloadsContainNoGoogleDomainURLs() throws {
        let place = SharedPlaceData(
            id: "g-d-place",
            name: "Harbor Oven",
            address: "Los Angeles",
            lat: 34.052,
            lng: -118.243,
            category: "Food",
            rating: 4.5,
            reviewCount: 10,
            priceRange: "$$",
            hours: "Open",
            sourceLabel: "Google",
            sourceURL: "https://www.google.com/maps/place/Harbor+Oven",
            photoURLs: [
                "https://maps.googleapis.com/maps/api/place/photo?maxwidth=800&photo_reference=abc",
                "https://lh3.googleusercontent.com/p/owned-looking",
                "https://places.googleapis.com/v1/places/ChIJ/photos/ABC/media",
                "https://example.com/own.jpg",
            ],
            note: "Keep the bun"
        )
        let placeURL = try XCTUnwrap(place.toURL())
        let decodedPlace = try XCTUnwrap(SharedPlaceData.from(url: placeURL))
        XCTAssertEqual(decodedPlace.photoURLs, ["https://example.com/own.jpg"])
        XCTAssertNil(decodedPlace.sourceURL)
        assertNoGoogleDomainURLs(in: placeURL)
        assertNoGoogleDomainURLs(in: decodedPlace)

        var list = SaveCollaborativeList(title: "G-d list")
        list.add(
            SaveListItem(
                id: UUID(),
                source: .savedPlace,
                sourceID: "owned",
                title: "Owned Cafe",
                subtitle: "LA",
                latitude: 34.05,
                longitude: -118.24,
                category: .cafe,
                rating: nil,
                reviewCount: nil,
                sourceURL: "https://maps.google.com/?q=Owned+Cafe",
                photoURLs: ["https://example.com/own.jpg"],
                note: nil,
                addedByDisplayName: "You",
                addedAt: Date()
            )
        )
        list.add(
            SaveListItem(
                id: UUID(),
                source: .savedPlace,
                sourceID: "google",
                title: "Google Cafe",
                subtitle: "LA",
                latitude: 34.06,
                longitude: -118.25,
                category: .cafe,
                rating: nil,
                reviewCount: nil,
                sourceURL: "https://www.google.com/maps/place/Google+Cafe",
                photoURLs: [
                    "https://lh3.googleusercontent.com/p/secret",
                    "https://maps.googleapis.com/maps/api/place/photo?photo_reference=abc",
                ],
                note: nil,
                addedByDisplayName: "You",
                addedAt: Date()
            )
        )
        let listURL = try XCTUnwrap(list.shareURL())
        let listPayload = try XCTUnwrap(SaveSharedListPayload.from(url: listURL))
        XCTAssertEqual(listPayload.list.items.first?.photoURLs, ["https://example.com/own.jpg"])
        XCTAssertNil(listPayload.list.items.first?.sourceURL)
        XCTAssertEqual(listPayload.list.items.last?.photoURLs, [])
        XCTAssertNil(listPayload.list.items.last?.sourceURL)
        assertNoGoogleDomainURLs(in: listURL)
        for item in listPayload.list.items {
            if let source = item.sourceURL {
                XCTAssertFalse(containsGoogleDomain(source), source)
            }
            for photo in item.photoURLs {
                XCTAssertFalse(containsGoogleDomain(photo), photo)
            }
        }

        XCTAssertTrue(ShareRoutePayloadSanitizer.isGoogleDomainURL(URL(string: "https://maps.google.com/?q=x")!))
        XCTAssertTrue(ShareRoutePayloadSanitizer.isGoogleDomainURL(URL(string: "https://lh3.googleusercontent.com/p/x")!))
        XCTAssertTrue(ShareRoutePayloadSanitizer.isGoogleDomainURL(URL(string: "https://www.google.co.uk/maps")!))
        XCTAssertFalse(ShareRoutePayloadSanitizer.isGoogleDomainURL(URL(string: "https://example.com/own.jpg")!))
        XCTAssertFalse(ShareRoutePayloadSanitizer.isGoogleDomainURL(URL(string: "https://maps.apple.com/?q=x")!))
    }

    @MainActor
    func testLegacyEmbeddedPlaceStillDecodesWithoutPhotos() throws {
        let url = try XCTUnwrap(URL(string: Self.saveClipLocalInvokeURL))
        let decoded = try XCTUnwrap(SharedPlaceData.from(url: url))
        XCTAssertEqual(decoded.name, "Quarter Sheets Pizza Club")
        XCTAssertTrue(decoded.photoURLs.isEmpty)
    }

    @MainActor
    func testShareContentMessageLeavesTheSingleShareLinkURLToShareLink() throws {
        let fallbackURL = try XCTUnwrap(URL(string: "https://sav-e-app.vercel.app/p/embeddedPayload"))
        let shortURL = try XCTUnwrap(URL(string: "https://sav-e-app.vercel.app/p/AbC123_x"))
        let content = SavePlaceShareContent(
            subject: "Savvy Map Stamp: Kato",
            fallbackURL: fallbackURL,
            fallbackText: "Savvy Map Stamp\nKato\nOpen in Savvy: \(fallbackURL.absoluteString)",
            payload: nil,
            sourcePlaceId: nil,
            optionalShareNote: nil
        )

        let message = content.message(for: shortURL)

        XCTAssertFalse(message.contains(shortURL.absoluteString))
        XCTAssertFalse(message.contains(fallbackURL.absoluteString))
        XCTAssertEqual(message, "Savvy Map Stamp\nKato")
    }

    @MainActor
    func testShareContentWithoutFallbackURLStillBuildsSavvyPlaceLink() throws {
        let content = SavePlaceShareContent(
            subject: "Savvy Map Result: Kato",
            fallbackURL: nil,
            fallbackText: "Savvy Map Result\nKato",
            payload: SharedPlaceData(
                id: "place_1",
                name: "Kato",
                address: "Los Angeles",
                lat: 34.035,
                lng: -118.238,
                category: "Food",
                rating: nil,
                reviewCount: nil,
                priceRange: nil,
                hours: nil,
                sourceLabel: "Savvy",
                sourceURL: nil,
                photoURLs: [],
                note: nil
            ),
            sourcePlaceId: nil,
            optionalShareNote: nil
        )

        let url = try XCTUnwrap(content.immediateShareURL)
        XCTAssertEqual(SharedPlaceData.from(url: url)?.name, "Kato")
        XCTAssertTrue(content.immediateShareText.hasPrefix("Savvy Map Result\nKato\nLos Angeles\n"))
        XCTAssertFalse(content.immediateShareText.contains("maps.apple.com"))
        XCTAssertNil(content.fallbackURL)
    }

    @MainActor
    func testPrivateShareNoteIsExcludedUntilExplicitlyIncluded() throws {
        let fallbackURL = try XCTUnwrap(URL(string: "https://sav-e-app.vercel.app/p/embeddedPayload"))
        let payload = SharedPlaceData(
            id: "place_1",
            name: "Kato",
            address: "Los Angeles",
            lat: 34.035,
            lng: -118.238,
            category: "Food",
            rating: nil,
            reviewCount: nil,
            priceRange: nil,
            hours: nil,
            sourceLabel: "Savvy",
            sourceURL: nil,
            photoURLs: [],
            note: nil
        )
        let content = SavePlaceShareContent(
            subject: "Savvy Map Stamp: Kato",
            fallbackURL: fallbackURL,
            fallbackText: "Savvy Map Stamp\nKato\nOpen in Savvy: \(fallbackURL.absoluteString)",
            payload: payload,
            sourcePlaceId: UUID(),
            optionalShareNote: "Order the tasting menu"
        )

        XCTAssertNil(content.payload(includingOptionalNote: false)?.note)
        XCTAssertEqual(content.payload(includingOptionalNote: true)?.note, "Order the tasting menu")
        XCTAssertFalse(content.message(for: fallbackURL).contains("Order the tasting menu"))
        XCTAssertTrue(content.message(
            for: fallbackURL,
            includingOptionalNote: true
        ).contains("Order the tasting menu"))

        let otherNoteContent = SavePlaceShareContent(
            subject: content.subject,
            fallbackURL: content.fallbackURL,
            fallbackText: content.fallbackText,
            payload: payload,
            sourcePlaceId: content.sourcePlaceId,
            optionalShareNote: "Sit at the counter"
        )
        XCTAssertNotEqual(
            content.cacheKey(includingOptionalNote: true),
            otherNoteContent.cacheKey(includingOptionalNote: true)
        )
        XCTAssertNotEqual(content.stateKey, otherNoteContent.stateKey)
    }

    @MainActor
    func testCommunityRecommendationReshareDoesNotClaimOrLeakOriginalPlace() throws {
        var place = Place(
            id: UUID(uuidString: "7B095461-6957-4C5B-9F43-0C6D9A2F459A")!,
            name: "Koffee Mameya",
            address: "Shibuya City, Tokyo",
            latitude: 35.665,
            longitude: 139.710,
            category: .cafe,
            status: .wantToGo,
            note: "Private note: surprise birthday dinner",
            sourceUrl: "https://www.instagram.com/p/example/?token=private#fragment",
            sourcePlatform: .instagram,
            sourceImageUrl: "https://example.com/photo.jpg?signature=private",
            recommender: "Mina",
            createdAt: Date(timeIntervalSince1970: 1_721_865_600),
            visibility: .publicGuide,
            socialSignal: PlaceSocialSignal(
                kind: .communityRecommendation,
                lens: .forYou,
                friendNames: [],
                friendCount: 0,
                saveCount: 0,
                trendingRank: nil,
                categoryRank: nil,
                sourceLabel: "Mina",
                referrerId: "user-2",
                referralCode: nil
            )
        )
        place.businessPhotoUrls = ["https://example.com/other.jpg?signature=private"]

        let content = SavePlaceShareContent.communityRecommendation(place)
        let payload = try XCTUnwrap(content.payload(includingOptionalNote: false))

        XCTAssertNil(content.sourcePlaceId)
        XCTAssertNil(content.optionalShareNote)
        XCTAssertEqual(payload.id, "")
        XCTAssertNil(payload.note)
        XCTAssertNil(content.payload(includingOptionalNote: true)?.note)
        XCTAssertEqual(payload.sourceURL, "https://www.instagram.com/p/example/")
        XCTAssertEqual(payload.photoURLs, ["https://example.com/other.jpg"])
        XCTAssertFalse(content.fallbackText.contains("surprise birthday"))
        XCTAssertFalse(content.fallbackText.contains(place.id.uuidString))
    }

    @MainActor
    func testVerifiedReceiptDecodesServerOwnedSenderAndCreatesPrivateMemory() throws {
        let data = try XCTUnwrap(Self.verifiedReceiptJSON.data(using: .utf8))

        let receipt = try SharedPlaceReceipt.decode(data: data, code: "AbC123_x")
        let savedPlace = receipt.privatePlace()
        XCTAssertEqual(receipt.privatePlace(ownerSubject: "a").id, receipt.privatePlace(ownerSubject: "a").id)
        XCTAssertNotEqual(receipt.privatePlace(ownerSubject: "a").id, receipt.privatePlace(ownerSubject: "b").id)
        XCTAssertNotEqual(receipt.privatePlace(ownerSubject: "a").id.uuidString.lowercased(), receipt.sourcePlaceID?.lowercased())

        XCTAssertEqual(receipt.verifiedSenderLabel, "Mina")
        XCTAssertEqual(receipt.sourcePlaceID, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(receipt.fullAppURL?.absoluteString, "savvy://p/AbC123_x")
        XCTAssertEqual(savedPlace.recommender, "Mina")
        XCTAssertEqual(savedPlace.status, .wantToGo)
        XCTAssertEqual(savedPlace.visibility, .privateMemory)
        XCTAssertEqual(savedPlace.note, "Order the tasting menu")
        let recipientStamp = receipt.recipientOwnedPlace()
        XCTAssertNil(recipientStamp.note)
        XCTAssertNil(recipientStamp.rating)
        XCTAssertNil(recipientStamp.googleRating)
        XCTAssertEqual(recipientStamp.recommender, "Mina")

        var placeWithCredentialedSource = savedPlace
        placeWithCredentialedSource.sourceUrl = "https://user:secret@example.com/private"
        XCTAssertNil(SharedPlaceData.from(place: placeWithCredentialedSource).sourceURL)
        XCTAssertFalse(placeWithCredentialedSource.shareText.contains("secret"))

        placeWithCredentialedSource.sourceUrl = "https://example.com/private?token=secret#fragment"
        XCTAssertEqual(
            SharedPlaceData.from(place: placeWithCredentialedSource).sourceURL,
            "https://example.com/private"
        )

        let oversized = SharedPlaceData(
            id: "oversized",
            name: String(repeating: "x", count: 20_000),
            address: "Los Angeles",
            lat: 34.035,
            lng: -118.238,
            category: "Food",
            rating: nil,
            reviewCount: nil,
            priceRange: nil,
            hours: nil,
            sourceLabel: "Savvy",
            sourceURL: nil,
            photoURLs: [],
            note: nil
        )
        XCTAssertNil(oversized.toURL())
    }

    @MainActor
    func testRecipientHandoffStripsSenderNoteAndRating() throws {
        let payload = SharedPlaceData(
            id: "place-1",
            name: "Kato",
            address: "Los Angeles",
            lat: 34.035,
            lng: -118.238,
            category: "Food",
            rating: 4.8,
            reviewCount: 120,
            priceRange: "$$$",
            hours: nil,
            sourceLabel: "Savvy",
            sourceURL: "https://www.instagram.com/p/example/",
            photoURLs: [],
            note: "Order the tasting menu"
        )
        let stripped = payload.strippingSenderMemory()
        XCTAssertNil(stripped.note)
        XCTAssertNil(stripped.rating)
        let url = try XCTUnwrap(stripped.toURL())
        let decoded = try XCTUnwrap(SharedPlaceData.from(url: url))
        XCTAssertNil(decoded.note)
        XCTAssertNil(decoded.rating)
        let recipient = SharedPlaceReceipt.embedded(payload).recipientOwnedPlace()
        XCTAssertNil(recipient.note)
        XCTAssertNil(recipient.rating)
        XCTAssertNil(recipient.googleRating)
        XCTAssertEqual(payload.note, "Order the tasting menu")
        XCTAssertEqual(
            SharedPlaceReceipt.embedded(payload).payload.note,
            "Order the tasting menu",
            "Preview keeps the sender publicNote; only the saved stamp strips it"
        )
        let labeled = FriendShareNoteCopy.title(sender: "Mina")
        XCTAssertEqual(labeled.english, "Mina's note")
        XCTAssertEqual(labeled.traditionalChinese, "Mina的手寫便條")
        XCTAssertEqual(FriendShareNoteCopy.title(sender: "  ").english, "Shared note")
    }

    @MainActor
    func testEmbeddedPayloadCannotForgeVerifiedSender() throws {
        let data = try XCTUnwrap(Self.payloadForgedSenderJSON.data(using: .utf8))

        let receipt = try SharedPlaceReceipt.decode(data: data, code: "AbC123_x")

        XCTAssertNil(receipt.sender)
        XCTAssertNil(receipt.verifiedSenderLabel)
        XCTAssertNil(receipt.privatePlace().recommender)
    }

    private func assertNoGoogleDomainURLs(in url: URL, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(containsGoogleDomain(url.absoluteString), url.absoluteString, file: file, line: line)
        if let decoded = url.absoluteString.removingPercentEncoding {
            XCTAssertFalse(containsGoogleDomain(decoded), decoded, file: file, line: line)
        }
    }

    @MainActor
    private func assertNoGoogleDomainURLs(in place: SharedPlaceData, file: StaticString = #filePath, line: UInt = #line) {
        if let source = place.sourceURL {
            XCTAssertFalse(containsGoogleDomain(source), source, file: file, line: line)
        }
        for photo in place.photoURLs {
            XCTAssertFalse(containsGoogleDomain(photo), photo, file: file, line: line)
        }
    }

    private func containsGoogleDomain(_ value: String) -> Bool {
        let lower = value.lowercased()
        return [
            "google.com", "googleapis.com", "googleusercontent.com",
            "gstatic.com", "goo.gl", "g.co",
        ].contains { lower.contains($0) }
    }

    private static let saveClipLocalInvokeURL =
        "https://sav-e-app.vercel.app/p/eyJpZCI6InF1YXJ0ZXItc2hlZXRzLXBpenphLWNsdWIiLCJuYW1lIjoiUXVhcnRlciBTaGVldHMgUGl6emEgQ2x1YiIsImFkZHJlc3MiOiIxMzA1IFBvcnRpYSBTdCwgTG9zIEFuZ2VsZXMsIENBIDkwMDI2IiwibGF0IjozNC4wNzc5LCJsbmciOi0xMTguMjU0MywiY2F0ZWdvcnkiOiJGb29kIiwicmF0aW5nIjo0LjYsInJldmlld0NvdW50Ijo0MTIsInByaWNlUmFuZ2UiOiIkJCIsImhvdXJzIjoiV2VkLVN1biBkaW5uZXIiLCJzb3VyY2VMYWJlbCI6Ikdvb2dsZSIsInNvdXJjZVVSTCI6Imh0dHBzOi8vd3d3Lmdvb2dsZS5jb20vbWFwcy9wbGFjZS9RdWFydGVyK1NoZWV0cytQaXp6YStDbHViIiwicGhvdG9VUkxzIjpbXSwibm90ZSI6IlNhdmUgdGhpcyBmb3IgYSBzbG93IGRpbm5lciBuaWdodCJ9"

    private static let verifiedReceiptJSON = #"""
    {
      "payload": {
        "id": "place_1",
        "name": "Kato",
        "address": "777 S Alameda St, Los Angeles, CA",
        "lat": 34.035,
        "lng": -118.238,
        "category": "Food",
        "rating": 4.8,
        "reviewCount": 120,
        "priceRange": "$$$",
        "hours": "Open",
        "sourceLabel": "Instagram",
        "sourceURL": "https://www.instagram.com/reel/kato/",
        "photoURLs": ["https://example.com/kato.jpg"],
        "note": "Order the tasting menu"
      },
      "source_place_id": "11111111-2222-3333-4444-555555555555",
      "expires_at": "2026-08-14T00:00:00.000Z",
      "sender": {
        "display_name": "Mina",
        "handle": "mina_eats"
      }
    }
    """#

    private static let payloadForgedSenderJSON = #"""
    {
      "payload": {
        "id": "place_2",
        "name": "Kato",
        "address": "Los Angeles",
        "lat": 34.035,
        "lng": -118.238,
        "category": "Food",
        "rating": null,
        "reviewCount": null,
        "priceRange": null,
        "hours": null,
        "sourceLabel": "Savvy",
        "sourceURL": null,
        "photoURLs": [],
        "note": null,
        "sender": { "display_name": "Mallory" }
      },
      "source_place_id": null,
      "expires_at": "2026-08-14T00:00:00.000Z",
      "sender": null
    }
    """#

    @MainActor
    func testChinaCoordinateTransformAndAmapMapKitProjection() throws {
        // Mainland China cities convert deterministically and round-trip within sub-meter accuracy.
        for (name, lat, lon) in [
            ("Shanghai Bund", 31.2397, 121.4998),
            ("Shanghai Disney", 31.1434, 121.6580),
            ("Beijing Forbidden City", 39.9163, 116.3972),
            ("Shenzhen Shekou", 22.4850, 113.9160),
            ("Sanya Hainan", 18.2528, 109.5120),
        ] {
            XCTAssertTrue(ChinaCoordinateTransform.isInsideMainlandChina(latitude: lat, longitude: lon), name)
            let gcj = ChinaCoordinateTransform.wgs84ToGCJ02(latitude: lat, longitude: lon)
            let roundTrip = ChinaCoordinateTransform.gcj02ToWGS84(latitude: gcj.latitude, longitude: gcj.longitude)
            XCTAssertEqual(roundTrip.latitude, lat, accuracy: 1e-6, name)
            XCTAssertEqual(roundTrip.longitude, lon, accuracy: 1e-6, name)

            let bd = ChinaCoordinateTransform.gcj02ToBD09(latitude: gcj.latitude, longitude: gcj.longitude)
            let bdBack = ChinaCoordinateTransform.bd09ToGCJ02(latitude: bd.latitude, longitude: bd.longitude)
            XCTAssertEqual(bdBack.latitude, gcj.latitude, accuracy: 1e-5, name)
            XCTAssertEqual(bdBack.longitude, gcj.longitude, accuracy: 1e-5, name)
        }

        // Taiwan, Kinmen, Matsu, Hong Kong, Macau, and rest of world remain untouched WGS-84.
        for (name, lat, lon) in [
            ("Taipei 101", 25.0339, 121.5645),
            ("Kinmen", 24.4321, 118.3171),
            ("Matsu", 26.1505, 119.9265),
            ("Hong Kong Central", 22.2819, 114.1577),
            ("Macau", 22.1977, 113.5408),
            ("Tokyo", 35.6440, 139.6990),
        ] {
            XCTAssertFalse(ChinaCoordinateTransform.isInsideMainlandChina(latitude: lat, longitude: lon), name)
            let projected = ChinaCoordinateTransform.mapKitCoordinate(latitude: lat, longitude: lon, coordinateSystem: "WGS84")
            XCTAssertEqual(projected.latitude, lat, name)
            XCTAssertEqual(projected.longitude, lon, name)
        }

        // Shanghai Amap GCJ-02 stamp stays exact on MapKit, converts to WGS-84 for Ink/CoreLocation,
        // and rejects provider mismatches or (0, 0).
        var shanghai = Place(
            id: UUID(),
            name: "人和館",
            address: "上海市肇嘉浜路407號",
            latitude: 31.2016,
            longitude: 121.4601,
            googlePlaceId: nil,
            category: .food,
            status: .wantToGo,
            rating: nil,
            note: nil,
            sourceUrl: nil,
            sourcePlatform: .amap,
            coordinateSystem: .gcj02,
            locationProvider: .amap,
            providerPlaceId: "B00155L4J9",
            providerMapUrl: "https://uri.amap.com/marker?position=121.4601,31.2016&name=%E4%BA%BA%E5%92%8C%E9%A6%86&src=save",
            sourceImageUrl: nil,
            extractedDishes: nil,
            priceRange: nil,
            recommender: nil,
            googleRating: nil,
            googlePriceLevel: nil,
            openingHours: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        XCTAssertTrue(shanghai.isMapKitMappable)
        XCTAssertFalse(shanghai.hasWGS84Coordinate)
        XCTAssertEqual(shanghai.coordinate.latitude, 31.2016)
        XCTAssertEqual(shanghai.coordinate.longitude, 121.4601)

        let expectedWGS = ChinaCoordinateTransform.gcj02ToWGS84(latitude: 31.2016, longitude: 121.4601)
        let inkRow = SaveInkPlaceCatalog.row(place: shanghai, ink: nil)
        XCTAssertEqual(try XCTUnwrap(inkRow.shopLatitude), expectedWGS.latitude, accuracy: 1e-7)
        XCTAssertEqual(try XCTUnwrap(inkRow.shopLongitude), expectedWGS.longitude, accuracy: 1e-7)
        let inkAppleMaps = try XCTUnwrap(SaveInkAppleMaps.mapKitCoordinate(of: inkRow))
        XCTAssertEqual(inkAppleMaps.latitude, 31.2016, accuracy: 1e-6)
        XCTAssertEqual(inkAppleMaps.longitude, 121.4601, accuracy: 1e-6)

        // MapCandidateSearchService normalizes Mainland MKMapItem GCJ-02 into WGS-84 without double-shift.
        let mapSearch = MapCandidateSearchService()
        let shanghaiItem = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: 31.2016, longitude: 121.4601)))
        shanghaiItem.name = "人和館"
        let mapCandidate = try XCTUnwrap(mapSearch.mapItemCandidate(
            from: shanghaiItem,
            query: "人和館",
            searchCenter: CLLocationCoordinate2D(latitude: expectedWGS.latitude, longitude: expectedWGS.longitude)
        ))
        XCTAssertEqual(mapCandidate.latitude, expectedWGS.latitude, accuracy: 1e-7)
        XCTAssertEqual(mapCandidate.longitude, expectedWGS.longitude, accuracy: 1e-7)
        XCTAssertEqual(mapCandidate.coordinate.latitude, 31.2016, accuracy: 1e-6)
        XCTAssertEqual(mapCandidate.coordinate.longitude, 121.4601, accuracy: 1e-6)
        XCTAssertLessThan(try XCTUnwrap(mapCandidate.distanceMeters), 1.0)
        XCTAssertTrue(mapCandidate.sourceURL?.contains("31.2016,121.4601") == true)

        shanghai.locationProvider = .googlePlaces
        XCTAssertFalse(shanghai.isMapKitMappable, "GCJ-02 requires Amap provider provenance")
        shanghai.locationProvider = .amap
        shanghai.latitude = 0
        shanghai.longitude = 0
        XCTAssertFalse(shanghai.isMapKitMappable, "(0, 0) coordinates must never become mappable")
    }

    @MainActor
    func testDalianMainlandBoundaryAndSelectMapPOINormalization() throws {
        // Central Dalian on the Liaodong Peninsula must be inside Mainland China.
        XCTAssertTrue(ChinaCoordinateTransform.isInsideMainlandChina(latitude: 38.9140, longitude: 121.6147))
        let dalianGCJ = ChinaCoordinateTransform.wgs84ToGCJ02(latitude: 38.9140, longitude: 121.6147)
        XCTAssertGreaterThan(abs(dalianGCJ.longitude - 121.6147), 0.002)
        let dalianRoundTrip = ChinaCoordinateTransform.gcj02ToWGS84(latitude: dalianGCJ.latitude, longitude: dalianGCJ.longitude)
        XCTAssertEqual(dalianRoundTrip.latitude, 38.9140, accuracy: 1e-5)
        XCTAssertEqual(dalianRoundTrip.longitude, 121.6147, accuracy: 1e-5)

        // Nearby Korea / Taiwan / Hong Kong / Macau remain outside Mainland China.
        XCTAssertFalse(ChinaCoordinateTransform.isInsideMainlandChina(latitude: 37.5665, longitude: 126.9780))
        XCTAssertFalse(ChinaCoordinateTransform.isInsideMainlandChina(latitude: 25.0339, longitude: 121.5645))
        XCTAssertFalse(ChinaCoordinateTransform.isInsideMainlandChina(latitude: 22.2819, longitude: 114.1583))
        XCTAssertFalse(ChinaCoordinateTransform.isInsideMainlandChina(latitude: 22.1987, longitude: 113.5439))

        // MapViewModel.selectMapPOI normalizes MapKit GCJ-02 into WGS-84 before storing on SaveMapCandidate.
        let vm = MapViewModel()
        vm.selectMapPOI(
            title: "人和館",
            coordinate: CLLocationCoordinate2D(latitude: 31.2016, longitude: 121.4601),
            pointOfInterestCategory: "MKPOICategoryRestaurant"
        )
        let selected = try XCTUnwrap(vm.selectedMapCandidate)
        let expectedWGS = ChinaCoordinateTransform.gcj02ToWGS84(latitude: 31.2016, longitude: 121.4601)
        XCTAssertEqual(selected.latitude, expectedWGS.latitude, accuracy: 1e-7)
        XCTAssertEqual(selected.longitude, expectedWGS.longitude, accuracy: 1e-7)
        XCTAssertEqual(selected.coordinate.latitude, 31.2016, accuracy: 1e-6)
        XCTAssertEqual(selected.coordinate.longitude, 121.4601, accuracy: 1e-6)
    }
}
