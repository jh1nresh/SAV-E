#if SAVVY_MAIN_APP && ((DEBUG && SAVVY_DATE_PLAN_PHONE_PREVIEW) || SAVVY_PUBLIC_DISCOVERY_BACKEND)
import Foundation

enum LivePublicDiscoveryValidationError: Error, Equatable {
    case invalidViewport, invalidPage, invalidPost, invalidPlace, inconsistentPlace, invalidContinuation
}

struct LivePublicDiscoveryViewport: Equatable, Sendable {
    let west: Double
    let south: Double
    let east: Double
    let north: Double

    init(west: Double, south: Double, east: Double, north: Double) throws {
        guard [west, south, east, north].allSatisfy(\.isFinite),
              (-180...180).contains(west), (-180...180).contains(east),
              (-90...90).contains(south), (-90...90).contains(north),
              south < north else { throw LivePublicDiscoveryValidationError.invalidViewport }
        self.west = west == 0 ? 0 : west
        self.south = south == 0 ? 0 : south
        self.east = east == 0 ? 0 : east
        self.north = north == 0 ? 0 : north
    }

    static func mapRegion(latitude: Double, longitude: Double, latitudeSpan: Double,
                          longitudeSpan: Double) -> Self? {
        guard [latitude, longitude, latitudeSpan, longitudeSpan].allSatisfy(\.isFinite),
              (-90...90).contains(latitude), (-180...180).contains(longitude),
              latitudeSpan > 0, longitudeSpan > 0 else { return nil }
        func wrap(_ value: Double, preferPositive180: Bool) -> Double {
            let shifted = (value + 180).truncatingRemainder(dividingBy: 360)
            let normalized = (shifted < 0 ? shifted + 360 : shifted) - 180
            if preferPositive180 && normalized == -180 && value > 0 { return 180 }
            return normalized == 0 ? 0 : normalized
        }
        return try? Self(
            west: longitudeSpan >= 360 ? -180 : wrap(longitude - longitudeSpan / 2, preferPositive180: false),
            south: max(-90, latitude - latitudeSpan / 2),
            east: longitudeSpan >= 360 ? 180 : wrap(longitude + longitudeSpan / 2, preferPositive180: true),
            north: min(90, latitude + latitudeSpan / 2)
        )
    }

    var queryValue: String { [west, south, east, north].map { String($0) }.joined(separator: ",") }

    func contains(latitude: Double, longitude: Double) -> Bool {
        guard latitude.isFinite, longitude.isFinite, (-180...180).contains(longitude),
              (south...north).contains(latitude) else { return false }
        func includes(_ longitude: Double) -> Bool {
            west <= east ? (west...east).contains(longitude) : longitude >= west || longitude <= east
        }
        return includes(longitude) || (abs(longitude) == 180 && includes(-longitude))
    }
}

struct LivePublicDiscoveryCoverage: Codable, Equatable, Sendable {
    let platform: String
    let status: String
    let indexedPostCount: Int
}

struct LivePublicDiscoveryVenueKey: Hashable, Sendable {
    static let requestHeaders = [
        "x-savvy-discovery-associations": "1",
        "x-savvy-discovery-google-venues": "1",
        "x-savvy-discovery-catalog-venues": "1",
        "x-savvy-discovery-large-index": "1"
    ]

    private static let catalogCategories = [
        "Attraction_379000000A_002265": "area",
        "Attraction_379000000A_000008": "route"
    ]

    let provider: String
    let id: String

    init?(provider: String?, id: String?) {
        guard let provider, let id else { return nil }
        if provider == "google_places" {
            guard (1...180).contains(id.utf8.count), id.utf8.allSatisfy({
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
            }) else { return nil }
        } else if provider == "taipei_catalog" {
            guard Self.catalogCategories[id] != nil else { return nil }
        } else {
            guard ["apple_maps", "amap"].contains(provider), (1...200).contains(id.utf8.count),
                  id.utf8.allSatisfy({ (33...126).contains($0) && $0 != 44 }) else { return nil }
        }
        self.provider = provider
        self.id = id
    }

    init?(savedPlace: Place) {
        if let provider = savedPlace.locationProvider,
           let existing = Self(provider: provider.rawValue,
                               id: provider == .googlePlaces ? savedPlace.googlePlaceId : savedPlace.providerPlaceId) {
            self = existing
            return
        }
        // Catalog destinations use the existing provider-ID field. They do
        // not advertise a navigation provider or borrow nearby Apple POIs.
        if savedPlace.locationProvider == nil, savedPlace.googlePlaceId == nil,
           savedPlace.coordinateSystem == .wgs84, savedPlace.isMapKitMappable,
           let catalog = Self(provider: "taipei_catalog", id: savedPlace.providerPlaceId) {
            self = catalog
            return
        }
        guard savedPlace.locationProvider == nil || savedPlace.locationProvider == .googlePlaces else { return nil }
        self.init(provider: "google_places", id: savedPlace.googlePlaceId)
    }

    // The reviewed crosswalk supplies identity only, never expired post content.
    // A current provider-scoped read must still pass the normal session/TTL gates.
    static func pocketCity(_ placeID: String?) -> Self? {
        guard let placeID else { return nil }
        return pocketCityCrosswalk[placeID]
    }

    static func pocketCity(_ placeID: String?, data: Data?) -> Self? {
        guard let placeID else { return nil }
        return decodePocketCityCrosswalk(data)[placeID]
    }

    private static func decodePocketCityCrosswalk(_ data: Data?) -> [String: Self] {
        guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["schemaVersion"] as? Int == 1,
              let venues = object["venues"] as? [[String: Any]] else { return [:] }
        let rows = venues + (object["verifiedPins"] as? [[String: Any]] ?? [])
        let groups = Dictionary(grouping: rows, by: { $0["placeId"] as? String ?? "" })
        return groups.reduce(into: [:]) { result, group in
            let (placeID, matching) = group
            guard !placeID.isEmpty, matching.count == 1, let row = matching.first,
                  let method = row["method"] as? String,
                  // The exporter requires a unique name, full door/unit and
                  // coordinate match for this method; it is not name-only search.
                  ["reviewed", "verified_savvy_location", "name_address_coordinates"].contains(method),
                  let key = Self(provider: row["provider"] as? String, id: row["providerPlaceID"] as? String) else { return }
            result[placeID] = key
        }
    }

    // Decode once, not during every map/drawer animation frame.
    private static let pocketCityCrosswalk: [String: Self] = {
        let data = Bundle.main.url(forResource: "savvy-place-sources", withExtension: "json", subdirectory: "PocketCity")
            .flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
        return decodePocketCityCrosswalk(data)
    }()

    static func matchesCatalogCategory(id: String, category: String) -> Bool {
        catalogCategories[id] == category
    }

    func matches(_ place: LivePublicDiscoveryPlace) -> Bool {
        provider == place.provider && id.utf8.elementsEqual(place.providerPlaceID.utf8)
    }
}

struct LivePublicDiscoveryGoogleMatch: Codable, Equatable, Sendable {
    let googlePlaceID: String
    let provider: String
    let providerPlaceID: String
}

/// Public attribution only. This is never a saved Place or a business photograph.
struct LivePublicDiscoveryPost: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let platform: String
    let sourceURL: String
    let authorName: String?
    let authorHandle: String?
    let title: String
    let publishedAt: String?
    let verifiedAt: String
    let visibility: String
    let locationEvidence: String
    let cover: LivePublicDiscoveryCover?
    let place: LivePublicDiscoveryPlace
    var highlightRank: Int? = nil
    var multiVenue: Bool? = nil
    var publishedOn: String? = nil

    var sourceLink: URL? { LivePublicDiscoveryPolicy.source(sourceURL, platform: platform)?.url }

    fileprivate var publicationSortDate: Date? {
        publishedAt.flatMap(LivePublicDiscoveryPolicy.date)
            ?? publishedOn.flatMap(LivePublicDiscoveryPolicy.calendarDay)
    }

    func formattedPublicationDay(locale: Locale) -> String? {
        publishedOn.flatMap(LivePublicDiscoveryPolicy.calendarDay)?.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: .gmt)
        )
    }

    func formattedPublicationDate(locale: Locale) -> String? {
        formattedPublicationDay(locale: locale)
            ?? publishedAt.flatMap(LivePublicDiscoveryPolicy.date)?.formatted(.dateTime.year().month().day().locale(locale))
    }

    fileprivate var associationKey: [String] { [id, place.provider, place.providerPlaceID] }

    fileprivate func matchesSharedOriginal(_ other: Self) -> Bool {
        multiVenue == true && other.multiVenue == true && sourceURL == other.sourceURL
            && authorName == other.authorName && authorHandle == other.authorHandle && publishedAt == other.publishedAt
            && publishedOn == other.publishedOn
    }
}

struct LivePublicDiscoveryPlace: Codable, Equatable, Sendable {
    let provider: String
    let providerPlaceID: String
    let name: String
    let address: String
    let latitude: Double
    let longitude: Double
    let coordinateSystem: String
    let category: String

    var identity: String { "\(provider):\(providerPlaceID)" }

    var placeCoordinateSystem: PlaceCoordinateSystem {
        switch coordinateSystem {
        case "GCJ02", "GCJ-02":
            return .gcj02
        case "BD09", "BD-09":
            return .bd09
        default:
            return .wgs84
        }
    }

    var wgs84Coordinate: ChinaCoordinateTransform.Coordinate {
        ChinaCoordinateTransform.wgs84Coordinate(
            latitude: latitude,
            longitude: longitude,
            coordinateSystem: coordinateSystem
        )
    }

    fileprivate func normalized() throws -> Self {
        let validProvider: Bool
        switch provider {
        case "taipei_catalog":
            validProvider = LivePublicDiscoveryVenueKey.matchesCatalogCategory(id: providerPlaceID, category: category)
        case "google_places":
            validProvider = LivePublicDiscoveryVenueKey(provider: provider, id: providerPlaceID) != nil
        default:
            validProvider = ["apple_maps", "amap"].contains(provider)
        }
        let validCoordinateSystem = coordinateSystem == "WGS84"
            || (provider == "amap" && (coordinateSystem == "GCJ02" || coordinateSystem == "GCJ-02"))
        guard validProvider, validCoordinateSystem,
              LivePublicDiscoveryPolicy.text(providerPlaceID, limit: 200),
              LivePublicDiscoveryPolicy.text(name, limit: 80), LivePublicDiscoveryPolicy.text(address, limit: 500),
              LivePublicDiscoveryPolicy.text(category, limit: 80),
              latitude.isFinite, longitude.isFinite, (-90...90).contains(latitude),
              (-180...180).contains(longitude), latitude != 0 || longitude != 0 else {
            throw LivePublicDiscoveryValidationError.invalidPlace
        }
        return Self(provider: provider, providerPlaceID: providerPlaceID.trimmingCharacters(in: .whitespacesAndNewlines),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines), address: address.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: latitude == 0 ? 0 : latitude, longitude: longitude == 0 ? 0 : longitude,
            coordinateSystem: coordinateSystem, category: category.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

struct LivePublicDiscoveryCover: Codable, Equatable, Sendable {
    let url: String
    let expiresAt: String
    let permission: String

    /// Also checks redirect destinations; the caller still owns expiry, byte limits and cancellation.
    static func validatedURL(_ raw: String, platform: String? = nil) -> URL? {
        guard let components = LivePublicDiscoveryPolicy.webURL(raw),
              let host = components.host?.lowercased(), components.path != "", components.path != "/",
              !LivePublicDiscoveryPolicy.hasToken(components) else { return nil }
        let meta = ["cdninstagram.com", "fbcdn.net"].contains { host == $0 || host.hasSuffix("." + $0) }
        let xhs = host == "xhscdn.com" || host.hasSuffix(".xhscdn.com") || isXiaohongshuImageHost(host)
        let youtube = ["ytimg.com", "img.youtube.com"].contains { host == $0 || host.hasSuffix("." + $0) }
        let tiktok = ["tiktokcdn.com", "tiktokcdn-us.com"].contains { host == $0 || host.hasSuffix("." + $0) }
        let douyin = ["douyinpic.com", "byteimg.com"].contains { host == $0 || host.hasSuffix("." + $0) }
        let x = host == "pbs.twimg.com"
        guard (platform == nil && (meta || xhs || youtube || tiktok || douyin || x))
            || (["instagram", "threads"].contains(platform ?? "") && meta)
            || (platform == "xiaohongshu" && xhs)
            || (platform == "youtube" && youtube)
            || (platform == "tiktok" && tiktok)
            || (platform == "douyin" && douyin)
            || (platform == "x" && x) else { return nil }
        return components.url
    }

    func previewURL(at now: Date, platform: String? = nil) -> URL? {
        guard ["author", "provider"].contains(permission),
              let expiry = LivePublicDiscoveryPolicy.date(expiresAt), expiry > now else { return nil }
        return Self.validatedURL(url, platform: platform)
    }

    private static func isXiaohongshuImageHost(_ host: String) -> Bool {
        guard host.hasSuffix(".xiaohongshu.com") else { return false }
        let label = String(host.dropLast(".xiaohongshu.com".count))
        return label.range(of: "^(?:ci|sns-(?:img|webpic)(?:-[a-z0-9]+)*)$", options: .regularExpression) != nil
    }
}

/// Wire-only input. Consumers must obtain the separate validated value before presenting records.
struct LivePublicDiscoveryPage: Codable, Sendable {
    let schemaVersion: Int
    let indexRevision: String
    let generatedAt: String
    let expiresAt: String
    let coverage: [LivePublicDiscoveryCoverage]
    let posts: [LivePublicDiscoveryPost]
    let nextCursor: String?
    var googlePlaceMatch: LivePublicDiscoveryGoogleMatch? = nil

    func validated(at now: Date, viewport: LivePublicDiscoveryViewport? = nil,
                   venue: LivePublicDiscoveryVenueKey? = nil, limit: Int = 50) throws -> LivePublicDiscoveryValidatedPage {
        let coveragePlatforms = Set(coverage.map(\.platform))
        guard now.timeIntervalSince1970.isFinite, schemaVersion == 1,
              indexRevision.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
              let generated = LivePublicDiscoveryPolicy.date(generatedAt),
              let expiry = LivePublicDiscoveryPolicy.date(expiresAt),
              generated <= now, now.timeIntervalSince(generated) < 86_400,
              expiry > now, expiry > generated, expiry.timeIntervalSince(now) <= 300,
              expiry.timeIntervalSince(generated) <= 86_400,
              (1...50).contains(limit), posts.count <= limit,
              nextCursor == nil || nextCursor!.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil,
              coverage.count == coveragePlatforms.count,
              LivePublicDiscoveryPolicy.corePlatforms.isSubset(of: coveragePlatforms),
              coveragePlatforms.isSubset(of: LivePublicDiscoveryPolicy.platforms),
              coverage.allSatisfy({ row in
                  ["connected", "not_connected"].contains(row.status) && row.indexedPostCount >= 0
                    && (row.status == "connected" || row.indexedPostCount == 0)
              }) else {
            throw LivePublicDiscoveryValidationError.invalidPage
        }
        var validatedPosts: [LivePublicDiscoveryPost] = []
        validatedPosts.reserveCapacity(posts.count)
        var verificationDates: [[String]: Date] = [:]
        verificationDates.reserveCapacity(posts.count)
        let coverageByPlatform = Dictionary(uniqueKeysWithValues: coverage.map { ($0.platform, $0) })
        var platformCounts: [String: Int] = [:]
        for post in posts { platformCounts[post.platform, default: 0] += 1 }
        for post in posts {
            guard let row = coverageByPlatform[post.platform], row.status == "connected",
                  (platformCounts[post.platform] ?? 0) <= row.indexedPostCount,
                  post.visibility == "public", ["explicit_geotag", "reviewed_match"].contains(post.locationEvidence),
                  post.multiVenue == nil || (post.multiVenue == true && post.locationEvidence == "reviewed_match"),
                  LivePublicDiscoveryPolicy.text(post.title, limit: 160, allowEmpty: true),
                  post.authorName == nil || LivePublicDiscoveryPolicy.text(post.authorName!, limit: 80, allowEmpty: true),
                  post.authorHandle == nil || LivePublicDiscoveryPolicy.text(post.authorHandle!, limit: 100, allowEmpty: true),
                  let source = LivePublicDiscoveryPolicy.source(post.sourceURL, platform: post.platform),
                  post.id == "\(post.platform):\(source.postID)",
                  post.highlightRank.map({ (1...3).contains($0) }) ?? true,
                  let verified = LivePublicDiscoveryPolicy.date(post.verifiedAt), verified <= generated,
                  now.timeIntervalSince(verified) < 86_400,
                  expiry <= verified.addingTimeInterval(86_400),
                  post.publishedAt == nil || LivePublicDiscoveryPolicy.date(post.publishedAt!).map({ $0 <= verified }) == true,
                  post.publishedOn == nil || (post.publishedAt == nil
                    && post.publishedOn.flatMap(LivePublicDiscoveryPolicy.calendarDay).map({ $0 <= verified }) == true) else {
                throw LivePublicDiscoveryValidationError.invalidPost
            }
            let normalizedPlace = try post.place.normalized()
            let normalizedCoordinate = normalizedPlace.wgs84Coordinate
            if let viewport, !viewport.contains(latitude: normalizedCoordinate.latitude, longitude: normalizedCoordinate.longitude) {
                throw LivePublicDiscoveryValidationError.invalidPlace
            }
            let validated = LivePublicDiscoveryPost(id: post.id, platform: post.platform,
                sourceURL: source.url.absoluteString,
                authorName: LivePublicDiscoveryPolicy.optionalText(post.authorName), authorHandle: LivePublicDiscoveryPolicy.optionalText(post.authorHandle),
                title: post.title.trimmingCharacters(in: .whitespacesAndNewlines), publishedAt: post.publishedAt, verifiedAt: post.verifiedAt,
                visibility: post.visibility, locationEvidence: post.locationEvidence,
                cover: post.cover?.previewURL(at: now, platform: post.platform) == nil ? nil : post.cover,
                place: normalizedPlace, highlightRank: post.highlightRank, multiVenue: post.multiVenue, publishedOn: post.publishedOn)
            guard verificationDates.updateValue(verified, forKey: validated.associationKey) == nil else {
                throw LivePublicDiscoveryValidationError.invalidPost
            }
            validatedPosts.append(validated)
        }
        guard matchesRequestedVenue(venue, posts: validatedPosts) else {
            throw LivePublicDiscoveryValidationError.invalidPlace
        }
        validatedPosts.sort {
            let left = verificationDates[$0.associationKey]!, right = verificationDates[$1.associationKey]!
            return left == right ? $0.associationKey.lexicographicallyPrecedes($1.associationKey) : left > right
        }
        let coverDeadline = validatedPosts.compactMap { $0.cover.flatMap { LivePublicDiscoveryPolicy.date($0.expiresAt) } }.min()
        return try LivePublicDiscoveryValidatedPage(indexRevision: indexRevision, generatedAt: generated,
            expiresAt: min(expiry, coverDeadline ?? expiry), coverage: coverage, posts: validatedPosts,
            nextCursor: nextCursor, googlePlaceMatch: googlePlaceMatch)
    }

    private func matchesRequestedVenue(_ venue: LivePublicDiscoveryVenueKey?, posts: [LivePublicDiscoveryPost]) -> Bool {
        guard let venue else { return googlePlaceMatch == nil }
        guard let alias = googlePlaceMatch else { return posts.allSatisfy { venue.matches($0.place) } }
        guard venue.provider == "google_places", venue.id == alias.googlePlaceID,
              alias.provider != "google_places",
              let canonical = LivePublicDiscoveryVenueKey(provider: alias.provider, id: alias.providerPlaceID) else { return false }
        return posts.allSatisfy { canonical.matches($0.place) }
    }
}

struct LivePublicDiscoveryVenue: Identifiable, Equatable, Sendable {
    static let highlightLimit = 3

    let id: String
    let place: LivePublicDiscoveryPlace
    let posts: [LivePublicDiscoveryPost]

    func recentTopicAccountCount(at now: Date) -> Int? {
        let start = now.addingTimeInterval(-30 * 86_400)
        let handles = Set(posts.compactMap { post -> String? in
            guard let handle = LivePublicDiscoveryPolicy.recentTopicHandle(for: post),
                  let date = post.publishedAt.flatMap(LivePublicDiscoveryPolicy.date),
                  start <= date, date <= now else { return nil }
            return handle
        })
        return handles.count >= 2 ? handles.count : nil
    }

    var postsByHighlight: [LivePublicDiscoveryPost] {
        let ordered = posts.enumerated().map {
            (index: $0.offset, post: $0.element, date: $0.element.publicationSortDate)
        }.sorted {
            let a = $0.post.highlightRank ?? Int.max, b = $1.post.highlightRank ?? Int.max
            if a != b { return a < b }
            if $0.date != $1.date { return ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            return $0.index < $1.index
        }
        return ordered.map(\.post)
    }

    var highlightedPosts: [LivePublicDiscoveryPost] {
        let ordered = postsByHighlight
        let highlights = ordered.prefix(Self.highlightLimit)
        // Freshness filtering can leave a gap in the server's highlight ranks.
        if highlights.count == Self.highlightLimit,
           let platform = highlights.first?.platform,
           highlights.allSatisfy({ $0.platform == platform }),
           let alternate = ordered.dropFirst(Self.highlightLimit).first(where: { $0.platform != platform }) {
            return Array(highlights.dropLast()) + [alternate]
        }
        return Array(highlights)
    }

    /// Call with validated pages only. Cross-page venue conflicts must also fail closed.
    fileprivate static func grouping(_ posts: [LivePublicDiscoveryPost]) throws -> [Self] {
        guard Set(posts.map(\.associationKey)).count == posts.count else {
            throw LivePublicDiscoveryValidationError.invalidPage
        }
        var places: [String: LivePublicDiscoveryPlace] = [:]
        var groups: [String: [LivePublicDiscoveryPost]] = [:]
        var originals: [String: LivePublicDiscoveryPost] = [:]
        var highlightRanks: [String: Set<Int>] = [:]
        var order: [String] = []
        for post in posts {
            _ = try post.place.normalized()
            if let previous = originals[post.id], !post.matchesSharedOriginal(previous) {
                throw LivePublicDiscoveryValidationError.invalidPost
            }
            originals[post.id] = post
            let id = post.place.identity
            if let rank = post.highlightRank, !highlightRanks[id, default: []].insert(rank).inserted {
                throw LivePublicDiscoveryValidationError.invalidPost
            }
            if let previous = places[id], previous != post.place { throw LivePublicDiscoveryValidationError.inconsistentPlace }
            if places[id] == nil { order.append(id); places[id] = post.place }
            groups[id, default: []].append(post)
        }
        return order.map { Self(id: $0, place: places[$0]!, posts: groups[$0]!) }
    }
}

/// Several venues can share a building or a single map tap target.
struct LivePublicDiscoveryPinGroup: Identifiable {
    private(set) var venues: [LivePublicDiscoveryVenue]
    var id: String { venues[0].id }

    static func grouping(_ venues: [LivePublicDiscoveryVenue], hitSize: CGFloat = 44,
                         project: (LivePublicDiscoveryPlace) -> CGPoint?) -> [Self] {
        var groups: [Self] = []
        var anchors: [CGPoint?] = []
        for venue in venues {
            let point = project(venue.place)
            if let index = groups.indices.first(where: { index in
                let first = groups[index].venues[0].place
                let longitudeDelta = abs(first.longitude - venue.place.longitude)
                let nearLongitude = min(longitudeDelta, 360 - longitudeDelta) < 0.000009
                if nearLongitude && abs(first.latitude - venue.place.latitude) < 0.000009 { return true }
                guard let firstPoint = anchors[index], let point else { return false }
                return abs(firstPoint.x - point.x) < hitSize && abs(firstPoint.y - point.y) < hitSize
            }) {
                groups[index].venues.append(venue)
            } else {
                groups.append(Self(venues: [venue]))
                anchors.append(point)
            }
        }
        return groups
    }
}

struct LivePublicDiscoveryValidatedPage: Sendable {
    let indexRevision: String
    let generatedAt: Date
    let expiresAt: Date
    let coverage: [LivePublicDiscoveryCoverage]
    let posts: [LivePublicDiscoveryPost]
    let nextCursor: String?
    let venues: [LivePublicDiscoveryVenue]
    private let consumedCursors: Set<String>
    private let googlePlaceMatch: LivePublicDiscoveryGoogleMatch?

    fileprivate init(indexRevision: String, generatedAt: Date, expiresAt: Date,
                     coverage: [LivePublicDiscoveryCoverage], posts: [LivePublicDiscoveryPost], nextCursor: String?,
                     googlePlaceMatch: LivePublicDiscoveryGoogleMatch?,
                     consumedCursors: Set<String> = []) throws {
        self.indexRevision = indexRevision; self.generatedAt = generatedAt; self.expiresAt = expiresAt
        self.coverage = coverage; self.posts = posts; self.nextCursor = nextCursor
        self.consumedCursors = consumedCursors
        self.googlePlaceMatch = googlePlaceMatch
        venues = try LivePublicDiscoveryVenue.grouping(posts)
    }

    /// Opaque cursor binding is enforced by the server; local query/session revisions remain the caller's fence.
    func validateContinuation(from previous: Self, requestedCursor: String, at now: Date) throws {
        _ = try appending(to: previous, requestedCursor: requestedCursor, at: now)
    }

    func appending(to previous: Self, requestedCursor: String, at now: Date) throws -> Self {
        guard previous.nextCursor == requestedCursor, !requestedCursor.isEmpty,
              !previous.consumedCursors.contains(requestedCursor), nextCursor != requestedCursor,
              nextCursor == nil || !previous.consumedCursors.contains(nextCursor!),
              indexRevision == previous.indexRevision, generatedAt == previous.generatedAt,
              googlePlaceMatch == previous.googlePlaceMatch,
              Set(coverage.map { "\($0.platform):\($0.status):\($0.indexedPostCount)" })
                == Set(previous.coverage.map { "\($0.platform):\($0.status):\($0.indexedPostCount)" }),
              expiresAt > now, previous.expiresAt > now else {
            throw LivePublicDiscoveryValidationError.invalidContinuation
        }
        var combined = previous.posts
        var byID = Dictionary(uniqueKeysWithValues: previous.posts.map { ($0.associationKey, $0) })
        for post in posts {
            if let existing = byID[post.associationKey] {
                guard existing == post else { throw LivePublicDiscoveryValidationError.invalidContinuation }
            } else {
                byID[post.associationKey] = post
                combined.append(post)
            }
        }
        guard coverage.allSatisfy({ row in combined.filter { $0.platform == row.platform }.count <= row.indexedPostCount }) else {
            throw LivePublicDiscoveryValidationError.invalidContinuation
        }
        var dates: [String: Date] = [:]
        for post in combined where dates[post.verifiedAt] == nil {
            dates[post.verifiedAt] = LivePublicDiscoveryPolicy.date(post.verifiedAt)!
        }
        combined.sort {
            let left = dates[$0.verifiedAt]!, right = dates[$1.verifiedAt]!
            return left == right ? $0.associationKey.lexicographicallyPrecedes($1.associationKey) : left > right
        }
        return try Self(indexRevision: indexRevision, generatedAt: generatedAt,
            expiresAt: min(expiresAt, previous.expiresAt), coverage: coverage,
            posts: combined, nextCursor: nextCursor, googlePlaceMatch: googlePlaceMatch, consumedCursors: previous.consumedCursors.union([requestedCursor]))
    }
}

private enum LivePublicDiscoveryPolicy {
    static let corePlatforms: Set<String> = ["instagram", "threads", "xiaohongshu"]
    static let platforms: Set<String> = ["instagram", "threads", "xiaohongshu", "youtube", "tiktok", "douyin", "x"]

    static func recentTopicHandle(for post: LivePublicDiscoveryPost) -> String? {
        guard let handle = post.authorHandle?.lowercased(),
              handle.range(of: "^[a-z0-9._]{1,30}$", options: .regularExpression) != nil else { return nil }
        switch post.platform {
        case "instagram":
            return handle
        case "threads":
            // Threads originals include the publishing account in the canonical path.
            let pathHandle = post.sourceLink?.path.split(separator: "/").first?.lowercased()
            return pathHandle == "@\(handle)" ? handle : nil
        default:
            return nil
        }
    }

    static func text(_ value: String, limit: Int, allowEmpty: Bool = false) -> Bool {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return (allowEmpty || !clean.isEmpty) && clean.unicodeScalars.count <= limit
            && value.range(of: "[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F]", options: .regularExpression) == nil
    }

    static func optionalText(_ value: String?) -> String? {
        guard let clean = value?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else { return nil }
        return clean
    }

    /// Allocation-free strict RFC 3339 UTC parser (YYYY-MM-DDTHH:MM:SS[.f{1,3}]Z).
    /// Rejects invalid calendar dates (e.g. Feb 30) without constructing ISO8601DateFormatter.
    static func date(_ value: String) -> Date? {
        let bytes = Array(value.utf8)
        let n = bytes.count
        guard n == 20 || (n >= 22 && n <= 24), bytes[n - 1] == 0x5A,
              bytes[4] == 0x2D, bytes[7] == 0x2D, bytes[10] == 0x54,
              bytes[13] == 0x3A, bytes[16] == 0x3A else { return nil }
        @inline(__always)
        func digit(_ i: Int) -> Int? {
            let b = bytes[i]
            guard b >= 0x30 && b <= 0x39 else { return nil }
            return Int(b - 0x30)
        }
        @inline(__always)
        func num2(_ i: Int) -> Int? {
            guard let a = digit(i), let b = digit(i + 1) else { return nil }
            return a * 10 + b
        }
        guard let y0 = digit(0), let y1 = digit(1), let y2 = digit(2), let y3 = digit(3),
              let month = num2(5), let day = num2(8),
              let hour = num2(11), let minute = num2(14), let second = num2(17) else { return nil }
        let year = y0 * 1000 + y1 * 100 + y2 * 10 + y3
        guard year >= 1, (1...12).contains(month),
              (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second) else { return nil }
        let isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
        let maxDay: Int
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: maxDay = 31
        case 4, 6, 9, 11: maxDay = 30
        default: maxDay = isLeap ? 29 : 28
        }
        guard day >= 1 && day <= maxDay else { return nil }
        var millis = 0
        if n > 20 {
            guard bytes[19] == 0x2E else { return nil }
            let fracCount = n - 21
            guard (1...3).contains(fracCount) else { return nil }
            var scale = 100
            for i in 20..<(n - 1) {
                guard let d = digit(i) else { return nil }
                millis += d * scale
                scale /= 10
            }
        }
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let daysSinceEpoch = era * 146_097 + doe - 719_468
        let seconds = Double(daysSinceEpoch) * 86_400 + Double(hour * 3_600 + minute * 60 + second) + Double(millis) / 1_000
        return Date(timeIntervalSince1970: seconds)
    }

    static func calendarDay(_ value: String) -> Date? {
        guard value.utf8.count == 10,
              value.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil else { return nil }
        return date("\(value)T00:00:00Z")
    }

    static func webURL(_ raw: String) -> URLComponents? {
        guard raw.count <= 4_096, raw.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let value = URLComponents(string: raw), value.scheme?.lowercased() == "https",
              value.user == nil, value.password == nil, value.port == nil || value.port == 443,
              let host = value.host, !host.isEmpty, !host.hasSuffix("."), value.url != nil else { return nil }
        return value
    }

    static func hasToken(_ value: URLComponents) -> Bool {
        let fragmentItems = value.fragment.map { URLComponents(string: "https://fragment.invalid/?" + $0)?.queryItems ?? [] } ?? []
        return ((value.queryItems ?? []) + fragmentItems).contains {
            $0.name.range(of: "token|auth|credential|password|passwd|cookie|session|secret|api[_-]?key|^key$",
                          options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    static func source(_ raw: String, platform: String) -> (url: URL, postID: String)? {
        guard raw.count <= 2_048, platforms.contains(platform), var value = webURL(raw), !hasToken(value),
              let host = value.host?.lowercased(), !value.percentEncodedPath.contains("%"), !value.path.contains("//") else { return nil }
        let parts = value.path.split(separator: "/").map(String.init)
        let postID: String
        var canonicalQueryItems: [URLQueryItem]? = nil
        switch platform {
        case "instagram":
            guard ["instagram.com", "www.instagram.com"].contains(host), parts.count == 2,
                  ["p", "reel", "reels", "tv"].contains(parts[0]) else { return nil }
            postID = parts[1]; value.host = "www.instagram.com"
            value.path = "/\(parts[0] == "reels" ? "reel" : parts[0])/\(postID)/"
        case "threads":
            guard ["threads.net", "www.threads.net", "threads.com", "www.threads.com"].contains(host),
                  parts.count == 3, parts[0].range(of: "^@[A-Za-z0-9_.]{1,100}$", options: .regularExpression) != nil,
                  parts[1] == "post" else { return nil }
            postID = parts[2]; value.host = "www.threads.com"
            value.path = "/" + parts.joined(separator: "/")
        case "xiaohongshu":
            guard ["xiaohongshu.com", "www.xiaohongshu.com"].contains(host),
                  (parts.count == 2 && parts[0] == "explore")
                    || (parts.count == 3 && parts[0] == "discovery" && parts[1] == "item") else { return nil }
            guard parts.last!.range(of: "^[A-Fa-f0-9]{24}$", options: .regularExpression) != nil else { return nil }
            postID = parts.last!.lowercased(); value.host = "www.xiaohongshu.com"
            value.path = "/explore/\(postID)"
        case "youtube":
            if host == "youtu.be" {
                guard parts.count == 1,
                      parts[0].range(of: "^[A-Za-z0-9_-]{6,32}$", options: .regularExpression) != nil else { return nil }
                postID = parts[0]
                value.host = "www.youtube.com"
                value.path = "/watch"
                canonicalQueryItems = [URLQueryItem(name: "v", value: postID)]
            } else if ["youtube.com", "www.youtube.com", "m.youtube.com"].contains(host) {
                if parts.count == 2, parts[0] == "shorts",
                   parts[1].range(of: "^[A-Za-z0-9_-]{6,32}$", options: .regularExpression) != nil {
                    postID = parts[1]
                    value.host = "www.youtube.com"
                    value.path = "/shorts/\(postID)"
                } else if parts == ["watch"],
                          let videoID = value.queryItems?.first(where: { $0.name == "v" })?.value,
                          videoID.range(of: "^[A-Za-z0-9_-]{6,32}$", options: .regularExpression) != nil {
                    postID = videoID
                    value.host = "www.youtube.com"
                    value.path = "/watch"
                    canonicalQueryItems = [URLQueryItem(name: "v", value: postID)]
                } else {
                    return nil
                }
            } else {
                return nil
            }
        case "tiktok":
            guard ["tiktok.com", "www.tiktok.com", "m.tiktok.com"].contains(host),
                  parts.count == 3,
                  parts[0].range(of: "^@[A-Za-z0-9_.]{1,100}$", options: .regularExpression) != nil,
                  ["video", "photo"].contains(parts[1]),
                  parts[2].range(of: "^[0-9]{1,32}$", options: .regularExpression) != nil else { return nil }
            postID = parts[2]
            value.host = "www.tiktok.com"
            value.path = "/\(parts[0])/\(parts[1])/\(postID)"
        case "douyin":
            guard ["douyin.com", "www.douyin.com", "iesdouyin.com", "www.iesdouyin.com"].contains(host) else { return nil }
            let kind: String
            if parts.count == 2, ["video", "note"].contains(parts[0]) {
                kind = parts[0]; postID = parts[1]
            } else if parts.count == 3, parts[0] == "share", ["video", "note"].contains(parts[1]) {
                kind = parts[1]; postID = parts[2]
            } else {
                return nil
            }
            guard postID.range(of: "^[0-9]{1,32}$", options: .regularExpression) != nil else { return nil }
            value.host = "www.douyin.com"
            value.path = "/\(kind)/\(postID)"
        case "x":
            guard ["x.com", "www.x.com", "twitter.com", "www.twitter.com"].contains(host),
                  parts.count == 3,
                  parts[0].range(of: "^[A-Za-z0-9_]{1,50}$", options: .regularExpression) != nil,
                  parts[1] == "status",
                  parts[2].range(of: "^[0-9]{1,32}$", options: .regularExpression) != nil else { return nil }
            postID = parts[2]
            value.host = "x.com"
            value.path = "/\(parts[0])/status/\(postID)"
        default:
            return nil
        }
        guard postID.range(of: "^[A-Za-z0-9_-]{1,100}$", options: .regularExpression) != nil else { return nil }
        value.scheme = "https"; value.port = nil; value.queryItems = canonicalQueryItems; value.fragment = nil
        guard let url = value.url else { return nil }
        return (url, postID)
    }
}
#if DEBUG && SAVVY_DATE_PLAN_PHONE_PREVIEW && SAVVY_TAIPEI_SOURCE_SNAPSHOT
import CryptoKit
import Foundation

/// Public source snapshot for an opt-in Debug build. The normal Saved/Explore
/// model still validates each page and checks the current account session.
struct LivePublicDiscoveryLocalSnapshot {
    // Historical, reviewed references are not a live feed. Keep only identity
    // and originals; never reuse expired captions, covers or engagement counts.
    var suppressedOriginalIDs: Set<String> {
        Set(manifest.posts.filter { $0.visibleUntil != nil || $0.post.visibility != "public"
            || $0.post.locationEvidence != "reviewed_match" }.map { $0.post.id })
    }
    func originalReferences(at now: Date) -> [LiveReviewedOriginal] {
        // Apply the strongest visibility restriction to every occurrence of a
        // shared original. A second venue must not resurrect a withdrawn post.
        let blocked = Set(manifest.posts.filter {
            $0.post.visibility != "public" || $0.post.locationEvidence != "reviewed_match"
                || ($0.visibleUntil != nil && (LivePublicDiscoveryPolicy.date($0.visibleUntil!) ?? .distantPast) <= now)
        }.map { $0.post.id })
        let cutoffs = Dictionary(grouping: manifest.posts, by: { $0.post.id }).mapValues {
            $0.compactMap { $0.visibleUntil.flatMap(LivePublicDiscoveryPolicy.date) }.min()
        }
        return manifest.posts.compactMap { entry in
            let post = entry.post
            guard post.visibility == "public", post.locationEvidence == "reviewed_match",
                  !blocked.contains(post.id),
                  let url = post.sourceLink, let parsed = LiveSourcePostURL.parse(url),
                  post.id == "\(parsed.platform.rawValue):\(url.lastPathComponent)",
                  let place = try? post.place.normalized(),
                  let checked = LivePublicDiscoveryPolicy.date(post.verifiedAt), checked <= now else { return nil }
            var keys = [LivePublicDiscoveryVenueKey(provider: place.provider, id: place.providerPlaceID)].compactMap { $0 }
            keys += (manifest.applePlaceAliases ?? []).filter { $0.providerPlaceID == place.providerPlaceID && place.provider == "apple_maps" }
                .compactMap { LivePublicDiscoveryVenueKey(provider: "apple_maps", id: $0.applePlaceID) }
            keys += (manifest.googlePlaceAliases ?? []).filter { $0.provider == place.provider && $0.providerPlaceID == place.providerPlaceID }
                .compactMap { LivePublicDiscoveryVenueKey(provider: "google_places", id: $0.googlePlaceID) }
            return LiveReviewedOriginal(id: post.id, source: parsed, place: place, keys: keys,
                                        allowsPreview: post.multiVenue != true, visibleUntil: cutoffs[post.id] ?? nil)
        }
    }
    private struct Entry: Decodable {
        let post: LivePublicDiscoveryPost
        let visibleUntil: String?

        private enum CodingKeys: String, CodingKey { case visibleUntil }

        init(from decoder: Decoder) throws {
            post = try LivePublicDiscoveryPost(from: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            visibleUntil = try container.decodeIfPresent(String.self, forKey: .visibleUntil)
        }
    }

    private struct Platform: Decodable {
        let platform: String
        let status: String
    }

    private struct AppleAlias: Decodable {
        let applePlaceID: String
        let providerPlaceID: String
    }

    private struct Manifest: Decodable {
        let schemaVersion: Int
        let generatedAt: String
        let expiresAt: String
        let coverage: [Platform]
        let posts: [Entry]
        let applePlaceAliases: [AppleAlias]?
        let googlePlaceAliases: [LivePublicDiscoveryGoogleMatch]?
    }

    private let manifest: Manifest
    private let deadline: Date
    private let sha: String
    private let rows: [(post: LivePublicDiscoveryPost, expiresAt: Date)]

    init(data: Data) throws {
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard manifest.schemaVersion == 1, manifest.posts.count <= 5_000,
              let generated = LivePublicDiscoveryPolicy.date(manifest.generatedAt),
              let expires = LivePublicDiscoveryPolicy.date(manifest.expiresAt),
              expires > generated, expires.timeIntervalSince(generated) <= 86_400 else {
            throw LivePublicDiscoveryValidationError.invalidPage
        }
        self.manifest = manifest
        deadline = expires
        sha = Self.digest(data).map { String(format: "%02x", $0) }.joined()
        rows = try manifest.posts.map { entry in
            guard LivePublicDiscoveryVenueKey(provider: entry.post.place.provider, id: entry.post.place.providerPlaceID) != nil,
                  (try? entry.post.place.normalized()) != nil,
                  let verified = LivePublicDiscoveryPolicy.date(entry.post.verifiedAt), verified <= generated else {
                throw LivePublicDiscoveryValidationError.invalidPost
            }
            let verifiedExpiry = verified.addingTimeInterval(86_400)
            var cutoff = min(expires, verifiedExpiry)
            if let rawLimit = entry.visibleUntil {
                guard let limit = LivePublicDiscoveryPolicy.date(rawLimit) else {
                    throw LivePublicDiscoveryValidationError.invalidPost
                }
                cutoff = min(cutoff, limit)
            }
            return (entry.post, cutoff)
        }
    }

    func page(viewport: LivePublicDiscoveryViewport, cursor: String?,
              venue: LivePublicDiscoveryVenueKey?, at now: Date) throws -> LivePublicDiscoveryPage {
        guard deadline > now,
              let generated = LivePublicDiscoveryPolicy.date(manifest.generatedAt), generated <= now else {
            throw LivePublicDiscoveryValidationError.invalidPage
        }
        let active = rows.filter { $0.expiresAt > now }
        let revision = Self.digest(Data("\(sha):\(active.count)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        let google = venue?.provider == "google_places"
            ? manifest.googlePlaceAliases?.first { $0.googlePlaceID == venue?.id } : nil
        let apple = venue?.provider == "apple_maps"
            ? manifest.applePlaceAliases?.first { $0.applePlaceID == venue?.id } : nil
        let inferred = LivePublicDiscoveryVenueKey(provider: google?.provider ?? venue?.provider,
                                                  id: google?.providerPlaceID ?? apple?.providerPlaceID ?? venue?.id)
        let matched = active.filter { row in
            let wgs = row.post.place.wgs84Coordinate
            return viewport.contains(latitude: wgs.latitude, longitude: wgs.longitude)
                && (inferred?.matches(row.post.place) ?? (venue == nil))
        }
        let coverage = manifest.coverage.map { platform in
            LivePublicDiscoveryCoverage(platform: platform.platform, status: platform.status,
                indexedPostCount: active.filter { $0.post.platform == platform.platform }.count)
        }
        let limit = 30
        func token(at offset: Int) -> String {
            let seed = [revision, viewport.queryValue, venue?.provider ?? "", venue?.id ?? "", String(offset)]
            return Data(Self.digest(Data(seed.joined(separator: "\n").utf8))).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        let offset: Int
        if let cursor {
            guard let start = stride(from: limit, to: matched.count, by: limit).first(where: { token(at: $0) == cursor }) else {
                throw LivePublicDiscoveryValidationError.invalidContinuation
            }
            offset = start
        } else {
            offset = 0
        }
        let end = min(offset + limit, matched.count)
        var posts = matched[offset..<end].map(\.post)
        if let venue, apple != nil || google?.provider == "google_places" {
            posts = posts.map { Self.withRequestedID($0, venue.id) }
        }

        // Use the earliest active cutoff so a mixed page cannot keep one expired source visible.
        let cutoff = min(now.addingTimeInterval(299), deadline, active.map(\.expiresAt).min() ?? deadline)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return LivePublicDiscoveryPage(schemaVersion: 1, indexRevision: revision, generatedAt: manifest.generatedAt,
            expiresAt: formatter.string(from: cutoff), coverage: coverage, posts: posts,
            nextCursor: end < matched.count ? token(at: end) : nil,
            googlePlaceMatch: google?.provider == "google_places" ? nil : google)
    }

    private static func digest(_ data: Data) -> [UInt8] { Array(SHA256.hash(data: data)) }

    private static func withRequestedID(_ post: LivePublicDiscoveryPost, _ id: String) -> LivePublicDiscoveryPost {
        let place = post.place
        let rewritten = LivePublicDiscoveryPlace(provider: place.provider, providerPlaceID: id,
            name: place.name, address: place.address, latitude: place.latitude, longitude: place.longitude,
            coordinateSystem: place.coordinateSystem, category: place.category)
        return LivePublicDiscoveryPost(id: post.id, platform: post.platform, sourceURL: post.sourceURL,
            authorName: post.authorName, authorHandle: post.authorHandle, title: post.title,
            publishedAt: post.publishedAt, verifiedAt: post.verifiedAt, visibility: post.visibility,
            locationEvidence: post.locationEvidence, cover: post.cover, place: rewritten, highlightRank: post.highlightRank,
            multiVenue: post.multiVenue, publishedOn: post.publishedOn)
    }
}
#endif

#if DEBUG && SAVVY_DATE_PLAN_PHONE_PREVIEW
struct LiveReviewedOriginal: Identifiable, Equatable {
    let id: String
    let source: LiveSourcePostURL
    let place: LivePublicDiscoveryPlace
    let keys: [LivePublicDiscoveryVenueKey]
    let allowsPreview: Bool
    var visibleUntil: Date? = nil

    func isVisible(at now: Date = Date()) -> Bool { visibleUntil.map { $0 > now } ?? true }
}

enum LiveReviewedOriginals {
    static func visibilityDates(_ originals: [LiveReviewedOriginal], at now: Date = Date()) -> [Date] {
        [now] + Set(originals.compactMap(\.visibleUntil).filter { $0 > now }).sorted()
    }

    static let rows: [LiveReviewedOriginal] = {
#if SAVVY_PUBLIC_DISCOVERY_BACKEND
        // A configured live service owns withdrawal and visibility. Never let
        // this local historical-link catalog supersede its response or failure.
        return []
#else
        var rows: [LiveReviewedOriginal] = []
        var suppressed = Set<String>()
#if SAVVY_TAIPEI_SOURCE_SNAPSHOT
        if let url = Bundle.main.url(forResource: "TaipeiPublicSourceSnapshot", withExtension: "json"),
           let data = try? Data(contentsOf: url), data.count <= 6 * 1_024 * 1_024,
           let snapshot = try? LivePublicDiscoveryLocalSnapshot(data: data) {
            rows = snapshot.originalReferences(at: Date())
            suppressed = snapshot.suppressedOriginalIDs
        }
#else
        _ = suppressed
#endif
        if let url = Bundle.main.url(forResource: "ReviewedOriginalLinks", withExtension: "json"),
           let data = try? Data(contentsOf: url) {
            // An unrestricted supplement cannot override snapshot withdrawal or
            // a time-limited original. Snapshot references retain their cutoff.
            rows += decode(data, at: Date()).filter { !suppressed.contains($0.id) }
        }
        return rows
#endif
    }()

    static func decode(_ data: Data, at now: Date) -> [LiveReviewedOriginal] {
        struct Key: Decodable { let provider: String; let id: String }
        struct Row: Decodable {
            let id: String; let sourceURL: String; let place: LivePublicDiscoveryPlace
            let keys: [Key]; let allowsPreview: Bool; let checkedAt: String
        }
        struct Manifest: Decodable { let schemaVersion: Int; let scope: String; let references: [Row] }
        guard data.count <= 2_000_000, let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.schemaVersion == 1, manifest.scope == "local_reviewed_original_links",
              manifest.references.count <= 5000 else { return [] }
        return manifest.references.compactMap { row in
            guard let url = URL(string: row.sourceURL), let source = LiveSourcePostURL.parse(url),
                  row.id == "\(source.platform.rawValue):\(url.lastPathComponent)",
                  let checked = LivePublicDiscoveryPolicy.date(row.checkedAt), checked <= now,
                  let place = try? row.place.normalized(), row.keys.count <= 20 else { return nil }
            let keys = row.keys.compactMap { LivePublicDiscoveryVenueKey(provider: $0.provider, id: $0.id) }
            guard keys.count == row.keys.count, keys.contains(where: { $0.matches(place) }) else { return nil }
            return LiveReviewedOriginal(id: row.id, source: source, place: place, keys: keys, allowsPreview: row.allowsPreview)
        }
    }

    private struct IndexedRow {
        let row: LiveReviewedOriginal
        let normalizedName: String
        let normalizedAddress: String
        let wgs84Lat: Double
        let wgs84Lon: Double
        let providerKey: String
    }

    private struct RowIndex {
        let byVenueKey: [LivePublicDiscoveryVenueKey: [LiveReviewedOriginal]]
        let byNormalizedName: [String: [IndexedRow]]
        let providerCountByID: [String: Int]
    }

    private static let zhTWLocale = Locale(identifier: "zh_TW")

    private static func normalizedText(_ value: String) -> String {
        (value.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? value)
            .folding(options: [.widthInsensitive, .caseInsensitive], locale: zhTWLocale)
            .replacingOccurrences(of: "臺", with: "台")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
    }

    private static let indexedRows: RowIndex = {
        var byKey: [LivePublicDiscoveryVenueKey: [LiveReviewedOriginal]] = [:]
        var byName: [String: [IndexedRow]] = [:]
        var providersByID: [String: Set<String>] = [:]
        for row in rows {
            let pKey = "\(row.place.provider):\(row.place.providerPlaceID)"
            providersByID[row.id, default: []].insert(pKey)
            for key in row.keys {
                byKey[key, default: []].append(row)
            }
            let normName = normalizedText(row.place.name)
            let wgs = row.place.wgs84Coordinate
            let indexed = IndexedRow(
                row: row,
                normalizedName: normName,
                normalizedAddress: normalizedText(LivePlaceAddress.display(row.place.address)),
                wgs84Lat: wgs.latitude,
                wgs84Lon: wgs.longitude,
                providerKey: pKey
            )
            byName[normName, default: []].append(indexed)
        }
        return RowIndex(
            byVenueKey: byKey,
            byNormalizedName: byName,
            providerCountByID: providersByID.mapValues(\.count)
        )
    }()

    static func matching(_ key: LivePublicDiscoveryVenueKey?) -> [LiveReviewedOriginal] {
        guard let key, let bucket = indexedRows.byVenueKey[key] else { return [] }
        return matching(key, in: bucket)
    }

    static func matching(_ key: LivePublicDiscoveryVenueKey?, in rows: [LiveReviewedOriginal]) -> [LiveReviewedOriginal] {
        guard let key else { return [] }
        let selected = rows.filter { $0.isVisible() && $0.keys.contains(key) }
        // Conflicting aliases must not join different branches.
        guard Set(selected.map { "\($0.place.provider):\($0.place.providerPlaceID)" }).count <= 1 else { return [] }
        var seen = Set<String>()
        return selected.filter { seen.insert($0.id).inserted }.sorted { $0.id < $1.id }
    }

    static func matching(_ place: Place) -> [LiveReviewedOriginal] {
        if let key = LivePublicDiscoveryVenueKey(savedPlace: place) {
            let selected = matching(key)
            if !selected.isEmpty { return selected }
        }
        guard place.isMapKitMappable else { return [] }
        let targetName = normalizedText(place.name)
        guard let candidates = indexedRows.byNormalizedName[targetName], !candidates.isEmpty else { return [] }
        let targetAddress = normalizedText(LivePlaceAddress.display(place.address))
        let targetWGS = place.wgs84Coordinate
        let cosLat = cos(targetWGS.latitude * .pi / 180)
        let matched = candidates.filter { item in
            item.row.isVisible()
                && item.normalizedAddress == targetAddress
                && hypot((targetWGS.latitude - item.wgs84Lat) * 110540,
                         (targetWGS.longitude - item.wgs84Lon) * 111320 * cosLat) <= 35
        }
        guard let first = matched.first,
              Set(matched.map { $0.providerKey }).count == 1 else { return [] }
        return matching(LivePublicDiscoveryVenueKey(provider: first.row.place.provider, id: first.row.place.providerPlaceID))
    }

    static func preview(in originals: [LiveReviewedOriginal]) -> LiveReviewedOriginal? {
        originals.first { candidate in
            candidate.isVisible()
                && candidate.allowsPreview
                && indexedRows.providerCountByID[candidate.id] == 1
        }
    }
}
#endif
#endif
