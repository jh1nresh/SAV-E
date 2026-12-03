#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import Foundation
import MapKit

enum LiveMapOrigin: Equatable, Hashable {
    case saved, search, shared, publicPost
}

/// Cross-platform source filter for Tab 3 (Explore / Map).
/// Keeps confirmed `.saved` pins and unconfirmed `.publicPost` pins in separate origin lanes.
enum LiveExploreSourceFilter: String, CaseIterable, Identifiable, Equatable {
    case saved, all, friends, threads, instagram, xiaohongshu, youtube, tiktok, douyin, x
    var id: String { rawValue }
    var isSocialPlatform: Bool { socialPlatformKey != nil }

    var socialPlatformKey: String? {
        switch self {
        case .threads: "threads"
        case .instagram: "instagram"
        case .xiaohongshu: "xiaohongshu"
        case .youtube: "youtube"
        case .tiktok: "tiktok"
        case .douyin: "douyin"
        case .x: "x"
        case .saved, .all, .friends: nil
        }
    }

    var sourcePlatform: SourcePlatform? {
        socialPlatformKey.flatMap(SourcePlatform.init(rawValue:))
    }

    var symbol: String {
        if let key = socialPlatformKey {
            return Self.symbol(for: key)
        }
        switch self {
        case .saved: return "bookmark.fill"
        case .all: return "globe.asia.australia"
        case .friends: return "person.2.fill"
        default: return "link"
        }
    }

    func title(language: AppLanguage) -> String {
        switch (self, language) {
        case (.saved, .english): "Saved"
        case (.saved, .traditionalChinese): "收藏"
        case (.all, .english): "All"
        case (.all, .traditionalChinese): "全部"
        case (.friends, .english): "Friends"
        case (.friends, .traditionalChinese): "朋友"
        case (.threads, _): "Threads"
        case (.instagram, _): "Instagram"
        case (.xiaohongshu, .english): "Xiaohongshu"
        case (.xiaohongshu, .traditionalChinese): "小紅書"
        case (.youtube, _): "YouTube"
        case (.tiktok, _): "TikTok"
        case (.douyin, .english): "Douyin"
        case (.douyin, .traditionalChinese): "抖音"
        case (.x, _): "X"
        }
    }

    static func shortBadge(for platformRaw: String, language: AppLanguage) -> String {
        switch platformRaw.lowercased() {
        case "threads": "Threads"
        case "instagram": "IG"
        case "xiaohongshu": language == .english ? "XHS" : "小紅書"
        case "youtube": "YouTube"
        case "tiktok": "TikTok"
        case "douyin": language == .english ? "Douyin" : "抖音"
        case "x", "twitter": "X"
        default: platformRaw
        }
    }

    static func symbol(for platformRaw: String) -> String {
        switch platformRaw.lowercased() {
        case "threads": "at"
        case "instagram": "camera"
        case "xiaohongshu": "book.pages"
        case "youtube": "play.rectangle"
        case "tiktok", "douyin": "music.note"
        case "x", "twitter": "bubble.left"
        default: "link"
        }
    }

    private static func hostMatches(_ host: String, domains: [String]) -> Bool {
        domains.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    private static func savedSourceURLMatches(_ rawURL: String?, platformKey: String) -> Bool {
        guard let rawURL,
              let host = URLComponents(string: rawURL)?.host?.lowercased(),
              !host.isEmpty else { return false }
        switch platformKey {
        case "threads": return hostMatches(host, domains: ["threads.com", "threads.net"])
        case "instagram": return hostMatches(host, domains: ["instagram.com"])
        case "xiaohongshu": return hostMatches(host, domains: ["xiaohongshu.com", "xhslink.com"])
        case "youtube": return hostMatches(host, domains: ["youtube.com", "youtu.be"])
        case "tiktok": return hostMatches(host, domains: ["tiktok.com"])
        case "douyin": return hostMatches(host, domains: ["douyin.com", "iesdouyin.com"])
        case "x": return hostMatches(host, domains: ["x.com", "twitter.com"])
        default: return false
        }
    }

    func matches(pin: LiveMapPlace) -> Bool {
        switch self {
        case .all: return true
        case .saved: return pin.origin == .saved || pin.origin == .search
        case .friends: return pin.origin == .shared || pin.origin == .search
        case .threads, .instagram, .xiaohongshu, .youtube, .tiktok, .douyin, .x:
            guard let key = socialPlatformKey else { return true }
            switch pin.origin {
            case .publicPost:
                if !pin.publicSourcePlatforms.isEmpty {
                    return pin.publicSourcePlatforms.contains(key)
                }
                return sourcePlatform.map { pin.publicSourcePlatform == $0 } ?? false
            case .saved:
                if let platform = sourcePlatform, pin.place.sourcePlatform == platform {
                    return true
                }
                return Self.savedSourceURLMatches(pin.place.sourceUrl, platformKey: key)
            case .shared: return false
            case .search: return true
            }
        }
    }
}

/// Pure Explore source state machine unifying source pills and layer toggles without deadlocks.
struct LiveExploreSourceState: Equatable {
    var sourceFilter: LiveExploreSourceFilter = .saved
    var savedOnly: Bool = true
    var showsFriends: Bool = false
    var broadenActiveList: Bool = false

    func isActiveListIsolated(hasSelectedList: Bool) -> Bool {
        showsFriends && hasSelectedList && !broadenActiveList && !sourceFilter.isSocialPlatform && sourceFilter != .saved
    }

    func wantsDiscovery(hasSelectedList: Bool) -> Bool {
        (!savedOnly || sourceFilter.isSocialPlatform)
            && !isActiveListIsolated(hasSelectedList: hasSelectedList)
            && sourceFilter != .saved
            && sourceFilter != .friends
    }

    mutating func select(_ source: LiveExploreSourceFilter) {
        sourceFilter = source
        switch source {
        case .saved:
            savedOnly = true; showsFriends = false; broadenActiveList = false
        case .all:
            savedOnly = false; showsFriends = false; broadenActiveList = false
        case .friends:
            showsFriends = true; broadenActiveList = false
        case .threads, .instagram, .xiaohongshu, .youtube, .tiktok, .douyin, .x:
            savedOnly = false; showsFriends = false; broadenActiveList = false
        }
    }

    mutating func setSavedOnly(_ enabled: Bool) {
        savedOnly = enabled
        if enabled {
            broadenActiveList = false
            if sourceFilter == .all || sourceFilter.isSocialPlatform { sourceFilter = .saved }
        } else if sourceFilter == .saved {
            sourceFilter = .all
        }
    }

    mutating func setShowsFriends(_ enabled: Bool) {
        showsFriends = enabled
        if !enabled {
            broadenActiveList = false
            if sourceFilter == .friends { sourceFilter = savedOnly ? .saved : .all }
        } else if sourceFilter == .saved || sourceFilter.isSocialPlatform {
            sourceFilter = .friends
        }
    }

    mutating func setBroadenActiveList(_ enabled: Bool) {
        broadenActiveList = enabled
        if enabled {
            showsFriends = true; savedOnly = false; sourceFilter = .all
        } else if showsFriends {
            sourceFilter = .friends
        }
    }

    mutating func openTripList() {
        showsFriends = true; broadenActiveList = false; sourceFilter = .friends
    }

    mutating func reset() {
        self = LiveExploreSourceState()
    }
}

/// O(n) spatial hash grid pin clustering, strictly partitioned by confirmation origin
/// (`.saved`, `.shared`, `.search`, `.publicPost`) so confirmed personal saves and unconfirmed
/// candidates never merge into one ambiguous marker.
struct LiveExplorePinGroup: Identifiable {
    let id: String
    let pins: [LiveMapPlace]
    let center: CLLocationCoordinate2D
    var origin: LiveMapOrigin { pins[0].origin }
    var isPublicOnly: Bool { origin == .publicPost }
    var hasSavedPlace: Bool { origin == .saved }
    var hasVisitedPlace: Bool { origin == .saved && pins.contains { $0.place.status == .visited } }

    init(pins: [LiveMapPlace], center: CLLocationCoordinate2D) {
        self.pins = pins
        self.center = center
        self.id = Self.structuralID(for: pins)
    }

    private static func originKey(_ origin: LiveMapOrigin) -> String {
        switch origin {
        case .saved: "saved"
        case .search: "search"
        case .shared: "shared"
        case .publicPost: "publicPost"
        }
    }

    /// Deterministic structural identity encoding origin, cardinality, and sorted members so
    /// Cluster <-> Single collapses and `N -> 0 -> N` category switches never collide in SwiftUI `Map` `ForEach`.
    static func structuralID(for pins: [LiveMapPlace]) -> String {
        guard let first = pins.first else { return "empty" }
        let key = originKey(first.origin)
        if pins.count == 1 {
            return "single:\(key):\(first.id)"
        }
        let members = pins.map(\.id).sorted().joined(separator: ",")
        return "cluster:\(key):\(pins.count):\(members)"
    }

    func zoomRegion(currentSpan: MKCoordinateSpan) -> MKCoordinateRegion? {
        guard pins.count > 1,
              currentSpan.latitudeDelta.isFinite, currentSpan.longitudeDelta.isFinite,
              currentSpan.latitudeDelta > 0, currentSpan.longitudeDelta > 0,
              max(currentSpan.latitudeDelta, currentSpan.longitudeDelta) > 0.0016 else { return nil }
        var minLat = Double.greatestFiniteMagnitude
        var maxLat = -Double.greatestFiniteMagnitude
        var minLon = Double.greatestFiniteMagnitude
        var maxLon = -Double.greatestFiniteMagnitude
        for pin in pins {
            let lat = Self.clampedLat(pin.coordinate.latitude)
            let lon = Self.clampedLon(pin.coordinate.longitude)
            if lat < minLat { minLat = lat }
            if lat > maxLat { maxLat = lat }
            if lon < minLon { minLon = lon }
            if lon > maxLon { maxLon = lon }
        }
        let spreadLat = maxLat - minLat
        let spreadLon = maxLon - minLon
        guard max(spreadLat, spreadLon) > 0.00025 else { return nil }
        let clampedCurLat = min(currentSpan.latitudeDelta, 180.0)
        let clampedCurLon = min(currentSpan.longitudeDelta, 360.0)
        let nextLat = min(max(spreadLat * 2.2, 0.0012), clampedCurLat * 0.45)
        let nextLon = min(max(spreadLon * 2.2, 0.0012), clampedCurLon * 0.45)
        guard nextLat.isFinite, nextLon.isFinite, nextLat > 0, nextLon > 0 else { return nil }
        return MKCoordinateRegion(center: center,
                                  span: MKCoordinateSpan(latitudeDelta: nextLat, longitudeDelta: nextLon))
    }

    func selectionTitle(for pin: LiveMapPlace) -> String {
        let name = pin.place.name
        let hasSameNameNeighbor = pins.contains {
            $0.id != pin.id && $0.place.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
        return hasSameNameNeighbor ? "\(name) · \(pin.place.address)" : name
    }

    private struct CellKey: Hashable {
        let origin: LiveMapOrigin
        let latBucket: Int
        let lonBucket: Int
    }

    private static func clampedLat(_ value: Double) -> Double {
        value.isFinite ? min(max(value, -90.0), 90.0) : 0.0
    }

    private static func clampedLon(_ value: Double) -> Double {
        value.isFinite ? min(max(value, -180.0), 180.0) : 0.0
    }

    static func group(_ pins: [LiveMapPlace], span: MKCoordinateSpan? = nil) -> [Self] {
        guard !pins.isEmpty else { return [] }
        let cellLat: Double
        let cellLon: Double
        if let span, span.latitudeDelta.isFinite, span.longitudeDelta.isFinite,
           span.latitudeDelta > 0, span.longitudeDelta > 0 {
            cellLat = max(0.00012, min(span.latitudeDelta, 180.0) * 0.11)
            cellLon = max(0.00012, min(span.longitudeDelta, 360.0) * 0.11)
        } else {
            cellLat = 0.00005
            cellLon = 0.00005
        }
        var cellGroups: [CellKey: [Int]] = [:]
        cellGroups.reserveCapacity(min(pins.count, 512))
        var buckets: [[LiveMapPlace]] = []
        var latSums: [Double] = []
        var lonSums: [Double] = []
        var groupKeys: [CellKey] = []
        for pin in pins {
            let lat = clampedLat(pin.coordinate.latitude)
            let lon = clampedLon(pin.coordinate.longitude)
            let latBucket = Int(floor(lat / cellLat))
            let lonBucket = Int(floor(lon / cellLon))

            var bestIdx: Int?
            var bestDistSq = Double.greatestFiniteMagnitude
            for dLat in -1...1 {
                for dLon in -1...1 {
                    let neighbor = CellKey(origin: pin.origin,
                                           latBucket: latBucket + dLat,
                                           lonBucket: lonBucket + dLon)
                    guard let candidates = cellGroups[neighbor] else { continue }
                    for idx in candidates {
                        let count = Double(buckets[idx].count)
                        let dLatNorm = abs(lat - latSums[idx] / count) / cellLat
                        let dLonNorm = abs(lon - lonSums[idx] / count) / cellLon
                        guard dLatNorm <= 1.0 && dLonNorm <= 1.0 else { continue }
                        let distSq = dLatNorm * dLatNorm + dLonNorm * dLonNorm
                        if distSq < bestDistSq || (distSq == bestDistSq && idx < (bestIdx ?? Int.max)) {
                            bestDistSq = distSq
                            bestIdx = idx
                        }
                    }
                }
            }

            if let idx = bestIdx {
                buckets[idx].append(pin)
                latSums[idx] += lat
                lonSums[idx] += lon
                let count = Double(buckets[idx].count)
                let newKey = CellKey(origin: pin.origin,
                                     latBucket: Int(floor((latSums[idx] / count) / cellLat)),
                                     lonBucket: Int(floor((lonSums[idx] / count) / cellLon)))
                let oldKey = groupKeys[idx]
                if newKey != oldKey {
                    if var list = cellGroups[oldKey] {
                        list.removeAll { $0 == idx }
                        cellGroups[oldKey] = list.isEmpty ? nil : list
                    }
                    cellGroups[newKey, default: []].append(idx)
                    groupKeys[idx] = newKey
                }
            } else {
                let newIdx = buckets.count
                let key = CellKey(origin: pin.origin, latBucket: latBucket, lonBucket: lonBucket)
                cellGroups[key, default: []].append(newIdx)
                buckets.append([pin])
                latSums.append(lat)
                lonSums.append(lon)
                groupKeys.append(key)
            }
        }
        return (0..<buckets.count).map { idx in
            let list = buckets[idx]
            let count = Double(list.count)
            let center = CLLocationCoordinate2D(latitude: clampedLat(latSums[idx] / count),
                                                longitude: clampedLon(lonSums[idx] / count))
            return Self(pins: list, center: center)
        }
    }
}

/// Deterministic List-First map pin projection shared between LivePlanningMapRoot and unit tests.
@MainActor
enum LiveMapPinScope {
    static func resolve(
        saved: [LiveMapPlace],
        discovery: [LiveMapPlace],
        friendEntries: [LiveFriendMapPlace],
        groupPlaces: [LiveMapPlace],
        savedPlaces: [Place],
        searchPin: LiveMapPlace? = nil,
        savedOnly: Bool = true,
        showsFriends: Bool = false,
        hasActiveCollaborativeList: Bool = false,
        broadenActiveList: Bool = false,
        city: LiveCityFilter = .all,
        category: PlaceCategory? = nil,
        status: PlaceStatus? = nil,
        sourceFilter: LiveExploreSourceFilter = .all
    ) -> [LiveMapPlace] {
        let savedStatusByKey: [LivePublicDiscoveryVenueKey: PlaceStatus] = Dictionary(
            savedPlaces.compactMap { place in
                LivePublicDiscoveryVenueKey(savedPlace: place).map { ($0, place.status) }
            },
            uniquingKeysWith: { first, _ in first }
        )

        func matches(_ pin: LiveMapPlace, friendVisited: Bool? = nil) -> Bool {
            guard sourceFilter.matches(pin: pin) else { return false }
            guard city.matches(address: pin.place.address, coordinate: pin.coordinate) else { return false }
            guard category == nil || pin.place.category == category else { return false }
            if let status {
                switch pin.origin {
                case .saved:
                    return pin.place.status == status
                case .shared:
                    if let friendVisited {
                        return status == .visited ? friendVisited : !friendVisited
                    }
                    if let key = LivePublicDiscoveryVenueKey(savedPlace: pin.place),
                       let ownedStatus = savedStatusByKey[key] {
                        return ownedStatus == status
                    }
                    return status == .wantToGo
                case .publicPost:
                    return false
                case .search:
                    return true
                }
            }
            return true
        }

        var values: [LiveMapPlace] = []
        if showsFriends && hasActiveCollaborativeList && !broadenActiveList && !sourceFilter.isSocialPlatform && sourceFilter != .saved {
            values = groupPlaces.filter { matches($0) }
        } else {
            if sourceFilter != .friends {
                values = saved.filter { matches($0) }
            }
            if !savedOnly || sourceFilter.isSocialPlatform {
                values += discovery.filter { matches($0) }
            }
            if (showsFriends || sourceFilter == .friends) && !sourceFilter.isSocialPlatform && sourceFilter != .saved {
                let groupedFriends = LiveFriendMapPlace.groupedByVenue(friendEntries)
                let friends: [LiveMapPlace] = groupedFriends.compactMap { group in
                    guard let pin = group.first?.pin else { return nil }
                    let anyVisited = group.contains(where: \.hasVisited)
                    return matches(pin, friendVisited: anyVisited) ? pin : nil
                }
                let listCandidates = groupPlaces.filter { groupPin in
                    !friends.contains { $0.place.matches(groupPin.place) } && matches(groupPin)
                }
                values += friends + listCandidates
            }
        }
        if let searchPin, !values.contains(where: { $0.id == searchPin.id }) {
            values.append(searchPin)
        }
        return values
    }
}

/// An ephemeral venue projection. Only `.saved` represents the account's collection.
/// Creating or sharing this value never confirms a place or records a visit.
struct LiveMapPlace: Identifiable {
    let id: String
    let place: Place
    let origin: LiveMapOrigin
    let sourceLabel: String
    var nativeMapItem: MKMapItem? = nil
    var publicSourceURL: String? = nil
    var publicSourcePlatform: SourcePlatform? = nil
    var publicSourcePlatforms: Set<String> = []
    var canonicalConsensus: ResolvedPlaceConsensus? = nil
    private let payload: SaveListItem

    var mapKitCoordinate: CLLocationCoordinate2D { place.mapKitCoordinate }
    var wgs84Coordinate: CLLocationCoordinate2D { place.wgs84Coordinate }
    var coordinate: CLLocationCoordinate2D { mapKitCoordinate }
    var listPayload: SaveListItem { payload }

    /// Reuse the canonical venue identity rule; preserve the account's real ID,
    /// note and visit state instead of relabeling a native duplicate as unsaved.
    func existingSavedProjection(in places: [Place]) -> LiveMapPlace? {
        guard let owned = places.first(where: { $0.matches(place) }),
              var projection = Self.saved(owned) else { return nil }
        projection.nativeMapItem = nativeMapItem
        return projection
    }

    /// User confirmation input only. A projection does not become a saved place until
    /// the canonical MapViewModel save completes; no sender memory becomes evidence.
    var confirmationCandidate: SaveMapCandidate? {
        guard origin != .saved, place.isMapKitMappable else { return nil }
        let mapKit = place.mapKitCoordinate
        let wgs84 = place.wgs84Coordinate
        var components = URLComponents(string: "https://maps.apple.com/")!
        components.queryItems = [URLQueryItem(name: "q", value: place.name),
                                 URLQueryItem(name: "ll", value: "\(mapKit.latitude),\(mapKit.longitude)")]
        return SaveMapCandidate(
            id: id, title: place.name, subtitle: place.address,
            latitude: wgs84.latitude, longitude: wgs84.longitude,
            category: payload.category,
            sourceURL: origin == .publicPost ? publicSourceURL : (origin == .search ? components.url?.absoluteString : nil),
            sourcePlatform: origin == .publicPost ? (publicSourcePlatform ?? .other) : (origin == .search ? .appleMaps : .other),
            evidence: origin == .search ? ["Apple Maps POI"] : []
        )
    }

    static func saved(_ place: Place) -> LiveMapPlace? {
        guard place.isMapKitMappable else { return nil }
        let id = "saved:\(place.id.uuidString)"
        let payload = venuePayload(
            id: id, source: .savedPlace, sourceID: place.id.uuidString,
            name: place.name, address: place.address,
            latitude: place.latitude, longitude: place.longitude, category: place.category,
            coordinateSystem: place.coordinateSystem, provider: place.locationProvider,
            googleID: place.googlePlaceId, addedAt: place.createdAt
        )
        // Preserve the actual saved value, including its status; sanitize only the payload.
        return LiveMapPlace(id: id, place: place, origin: .saved,
                            sourceLabel: "已收藏", payload: payload)
    }

    static func search(_ item: MKMapItem) -> LiveMapPlace? {
        let name = (item.name ?? item.placemark.name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let coordinate = item.placemark.coordinate
        guard ChinaCoordinateTransform.isValid(latitude: coordinate.latitude, longitude: coordinate.longitude) else {
            return nil
        }
        let wgs84 = ChinaCoordinateTransform.wgs84Coordinate(
            fromMapKitLatitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
        let address = item.placemark.title ?? ""
        let providerID: String?
        if #available(iOS 18.0, *) {
            providerID = item.identifier?.rawValue
        } else {
            providerID = nil
        }
        // Bit patterns avoid locale/rounding changes. Length prefixes avoid ambiguous joins.
        let fallback = "\(name.utf8.count):\(name):\(address.utf8.count):\(address):"
            + "\(coordinate.latitude.bitPattern):\(coordinate.longitude.bitPattern)"
        let id = "search:\(stableUUID(providerID ?? fallback).uuidString)"
        let payload = venuePayload(
            id: id, source: .mapCandidate, sourceID: providerID ?? id,
            name: name, address: address,
            latitude: wgs84.latitude, longitude: wgs84.longitude,
            category: PlaceCategory.from(pointOfInterestCategory: item.pointOfInterestCategory),
            coordinateSystem: .wgs84, provider: .appleMaps, googleID: nil,
            addedAt: unknownCreationDate
        )
        var place = candidatePlace(payload, markerID: id)
        place.sourcePlatform = .appleMaps
        place.providerPlaceId = providerID
        var projection = candidate(id: id, place: place, origin: .search,
                                   label: "搜尋結果候選", payload: payload)
        projection?.nativeMapItem = item
        return projection
    }

    static func shared(_ item: SaveListItem, listID: UUID) -> LiveMapPlace? {
        let id = "list:\(listID.uuidString):\(item.id.uuidString)"
        let payload = venuePayload(
            id: id, source: .mapCandidate, sourceID: item.source == .mapCandidate ? item.sourceID : id,
            name: item.title, address: item.subtitle,
            latitude: item.latitude, longitude: item.longitude, category: item.category,
            coordinateSystem: item.coordinateSystem, provider: item.locationProvider,
            googleID: item.googlePlaceId, addedAt: item.addedAt
        )
        return candidate(id: id, place: candidatePlace(payload, markerID: id),
                         origin: .shared, label: "隊伍候選", payload: payload)
    }

    static func sharedPost(_ post: SharedPlacePost) -> LiveMapPlace? {
        guard let latitude = post.latitude, let longitude = post.longitude else { return nil }
        let id = "post:\(post.id.uuidString)"
        let payload = venuePayload(
            id: id, source: .mapCandidate, sourceID: post.provider_place_id ?? id,
            name: post.name, address: post.address, latitude: latitude, longitude: longitude,
            category: PlaceCategory(rawValue: post.category),
            coordinateSystem: post.coordinate_system, provider: post.location_provider,
            googleID: post.google_place_id,
            addedAt: ISO8601DateFormatter().date(from: post.shared_at) ?? unknownCreationDate
        )
        var place = candidatePlace(payload, markerID: id)
        place.providerPlaceId = post.provider_place_id
        // The author's status, caption, stars and identity are not recipient memory.
        return candidate(id: id, place: place, origin: .shared,
                         label: "朋友已分享", payload: payload)
    }

    static func discovery(_ venue: LivePublicDiscoveryVenue) -> LiveMapPlace? {
        let value = venue.place
        let id = "public:\(venue.id)"
        let payload = venuePayload(id: id, source: .mapCandidate, sourceID: value.providerPlaceID,
            name: value.name, address: value.address, latitude: value.latitude, longitude: value.longitude,
            category: PlaceCategory(rawValue: value.category), coordinateSystem: value.placeCoordinateSystem,
            provider: PlaceMatchProvider(rawValue: value.provider),
            googleID: value.provider == "google_places" ? value.providerPlaceID : nil, addedAt: unknownCreationDate)
        var place = candidatePlace(payload, markerID: id)
        place.providerPlaceId = value.providerPlaceID
        var pin = candidate(id: id, place: place, origin: .publicPost, label: "公開貼文 · 尚未收藏", payload: payload)
        pin?.publicSourceURL = venue.posts.first?.sourceURL
        pin?.publicSourcePlatform = venue.posts.first.flatMap { SourcePlatform(rawValue: $0.platform) }
        pin?.publicSourcePlatforms = Set(venue.posts.map { $0.platform.lowercased() })
        return pin
    }

    static func consensus(_ resolved: ResolvedPlaceConsensus) -> LiveMapPlace? {
        let record = resolved.place
        guard record.canonicalWgs84.isValid else { return nil }
        let id = "consensus:\(record.savvyPlaceId)"
        let mappedCategory: PlaceCategory
        switch record.category.lowercased() {
        case "cafe": mappedCategory = .cafe
        case "bar": mappedCategory = .bar
        case "hotel": mappedCategory = .stay
        case "shopping": mappedCategory = .shopping
        case "attraction", "street_walk": mappedCategory = .attraction
        default: mappedCategory = .food
        }
        let address = record.address ?? [record.city.capitalized, record.district].compactMap { $0 }.joined(separator: " · ")
        let provider: PlaceMatchProvider? = record.externalRefs.googlePlaceId != nil ? .googlePlaces : (record.externalRefs.amapId != nil ? .amap : nil)
        let providerID = record.externalRefs.googlePlaceId ?? record.externalRefs.amapId ?? record.savvyPlaceId
        let payload = venuePayload(
            id: id, source: .mapCandidate, sourceID: providerID,
            name: record.canonicalName, address: address,
            latitude: record.canonicalWgs84.lat, longitude: record.canonicalWgs84.lng,
            category: mappedCategory, coordinateSystem: .wgs84,
            provider: provider, googleID: record.externalRefs.googlePlaceId,
            addedAt: unknownCreationDate
        )
        var place = candidatePlace(payload, markerID: id)
        place.providerPlaceId = providerID
        place.providerMapUrl = record.inboundChinaKit?.amapMapUrl
        var pin = candidate(id: id, place: place, origin: .publicPost, label: "無業配共識", payload: payload)
        pin?.publicSourceURL = resolved.verifiedSources.first?.canonicalUrl
        pin?.publicSourcePlatform = resolved.verifiedSources.first.flatMap { SourcePlatform(rawValue: $0.platform) }
        pin?.publicSourcePlatforms = Set(resolved.verifiedSources.map { $0.platform.lowercased() })
        pin?.canonicalConsensus = resolved
        return pin
    }

    private static func candidate(
        id: String, place: Place, origin: LiveMapOrigin, label: String, payload: SaveListItem
    ) -> LiveMapPlace? {
        guard place.isMapKitMappable else { return nil }
        return LiveMapPlace(id: id, place: place, origin: origin, sourceLabel: label, payload: payload)
    }

    private static func candidatePlace(_ payload: SaveListItem, markerID: String) -> Place {
        var place = payload.asPlace(id: stableUUID(markerID), createdAt: payload.addedAt,
                                    includeSenderMemory: false)
        // Place requires a category; keep unknown payload categories nil rather than exporting
        // this generic display fallback as source evidence. `.wantToGo` is its candidate default,
        // never proof of a confirmed save; `origin` remains the collection-membership authority.
        place.category = payload.category ?? .attraction
        place.recommender = nil
        return place
    }

    /// Explicit allowlist: never use `from(place:)`, which includes private memory and photos.
    private static func venuePayload(
        id: String, source: SaveListItemSource, sourceID: String,
        name: String, address: String, latitude: Double, longitude: Double,
        category: PlaceCategory?, coordinateSystem: PlaceCoordinateSystem?,
        provider: PlaceMatchProvider?, googleID: String?, addedAt: Date
    ) -> SaveListItem {
        SaveListItem(
            id: stableUUID(id), source: source, sourceID: sourceID,
            title: name, subtitle: address, latitude: latitude, longitude: longitude,
            category: category, rating: nil, reviewCount: nil, sourceURL: nil,
            photoURLs: [], note: nil, addedByDisplayName: "", addedAt: addedAt,
            extraPlaceIds: nil, coordinateSystem: coordinateSystem, locationProvider: provider,
            providerMapUrl: nil, googlePlaceId: googleID
        )
    }

    private static func stableUUID(_ source: String) -> UUID {
        SaveRecipientPlaceIdentity.id(source: "live-map:\(source)", ownerSubject: nil)
    }

    // Required storage field only; a search result provides no venue creation timestamp.
    private static var unknownCreationDate: Date { Date(timeIntervalSince1970: 0) }
}
#endif
