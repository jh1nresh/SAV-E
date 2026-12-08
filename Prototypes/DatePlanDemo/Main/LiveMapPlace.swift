#if SAVVY_MAIN_APP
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
        switch self {
        case .saved:
            return language.localized(
                english: "Saved",
                traditionalChinese: "收藏",
                simplifiedChinese: "收藏",
                japanese: "保存済み",
                korean: "저장됨"
            )
        case .all:
            return language.localized(
                english: "All",
                traditionalChinese: "全部",
                simplifiedChinese: "全部",
                japanese: "すべて",
                korean: "전체"
            )
        case .friends:
            return language.localized(
                english: "Friends",
                traditionalChinese: "朋友",
                simplifiedChinese: "朋友",
                japanese: "友だち",
                korean: "친구"
            )
        case .threads: return "Threads"
        case .instagram: return "Instagram"
        case .xiaohongshu:
            return language.localized(
                english: "Xiaohongshu",
                traditionalChinese: "小紅書",
                simplifiedChinese: "小红书",
                japanese: "小紅書 (RED)",
                korean: "샤오홍슈"
            )
        case .youtube: return "YouTube"
        case .tiktok: return "TikTok"
        case .douyin:
            return language.localized(
                english: "Douyin",
                traditionalChinese: "抖音",
                simplifiedChinese: "抖音",
                japanese: "Douyin",
                korean: "더우인"
            )
        case .x: return "X"
        }
    }

    static func shortBadge(for platformRaw: String, language: AppLanguage) -> String {
        switch platformRaw.lowercased() {
        case "threads": "Threads"
        case "instagram": "IG"
        case "xiaohongshu":
            language.localized(
                english: "XHS",
                traditionalChinese: "小紅書",
                simplifiedChinese: "小红书",
                japanese: "小紅書",
                korean: "샤오홍슈"
            )
        case "youtube": "YouTube"
        case "tiktok": "TikTok"
        case "douyin":
            language.localized(
                english: "Douyin",
                traditionalChinese: "抖音",
                simplifiedChinese: "抖音",
                japanese: "Douyin",
                korean: "더우인"
            )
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

    private static func fastLowercasedHost(from rawURL: String) -> String? {
        let utf8 = rawURL.utf8
        guard let colonIndex = utf8.firstIndex(of: UInt8(ascii: ":")) else { return nil }
        let afterColon = utf8.index(after: colonIndex)
        guard afterColon < utf8.endIndex, utf8[afterColon] == UInt8(ascii: "/") else { return nil }
        let afterFirstSlash = utf8.index(after: afterColon)
        guard afterFirstSlash < utf8.endIndex, utf8[afterFirstSlash] == UInt8(ascii: "/") else { return nil }
        var hostStart = utf8.index(after: afterFirstSlash)
        var authorityEnd = hostStart
        var needsFallback = false
        while authorityEnd < utf8.endIndex {
            let byte = utf8[authorityEnd]
            if byte == UInt8(ascii: "/") || byte == UInt8(ascii: "?") || byte == UInt8(ascii: "#") {
                break
            }
            if byte == UInt8(ascii: "@") {
                hostStart = utf8.index(after: authorityEnd)
            } else if byte == UInt8(ascii: "%") || byte == UInt8(ascii: "[") || byte >= 0x80 {
                needsFallback = true
            }
            authorityEnd = utf8.index(after: authorityEnd)
        }
        if needsFallback {
            return URLComponents(string: rawURL)?.host?.lowercased()
        }
        var hostEnd = authorityEnd
        var cursor = hostStart
        while cursor < authorityEnd {
            if utf8[cursor] == UInt8(ascii: ":") {
                hostEnd = cursor
                break
            }
            cursor = utf8.index(after: cursor)
        }
        guard hostStart < hostEnd else { return nil }
        return String(rawURL[hostStart..<hostEnd]).lowercased()
    }

    private static func savedSourceURLMatches(_ rawURL: String?, platformKey: String) -> Bool {
        guard let rawURL,
              let host = fastLowercasedHost(from: rawURL),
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
                let friendIndex = LivePlaceMatchIndex(friends.map(\.place))
                let listCandidates = groupPlaces.filter { groupPin in
                    matches(groupPin) && !friendIndex.containsMatch(for: groupPin.place)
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
        return makeSavedProjection(place)
    }

    /// Detail-sheet projection for any confirmed saved place, including
    /// source-only entries without map coordinates. Map pins continue to use
    /// `saved(_:)` so unmapped entries never appear on the map.
    static func savedDetail(_ place: Place) -> LiveMapPlace {
        makeSavedProjection(place)
    }

    private static func makeSavedProjection(_ place: Place) -> LiveMapPlace {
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

    private static let leadingAddressSeparators = CharacterSet(charactersIn: ",，、·•|｜/:：-–—\n\r")
    private static let streetTypeContinuations: Set<String> = [
        "street", "st", "avenue", "ave", "road", "rd", "boulevard", "blvd",
        "lane", "ln", "drive", "dr", "way", "place", "pl", "court", "ct",
        "terrace", "ter", "plaza", "square", "sq", "highway", "hwy",
        "parkway", "pkwy", "alley", "aly", "circle", "cir", "loop",
        "trail", "trl", "sec", "section"
    ]

    /// Strips a duplicated leading venue `name` from Apple Maps `MKPlacemark.title`
    /// while preserving street/district/city lines and avoiding false strips when
    /// the street itself shares a leading word with the venue name.
    static func cleanedSearchAddress(title: String?, name: String) -> String {
        let cleanedTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty else { return "" }
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedName.isEmpty,
              let match = cleanedTitle.range(
                of: cleanedName,
                options: [.anchored, .caseInsensitive, .diacriticInsensitive, .widthInsensitive]
              ) else {
            return cleanedTitle
        }
        if match.upperBound == cleanedTitle.endIndex {
            return ""
        }
        let after = cleanedTitle[match.upperBound...]
        let trimmedAfterSpaces = after.drop(while: { $0.isWhitespace && !$0.isNewline })
        if let first = trimmedAfterSpaces.first,
           first.unicodeScalars.allSatisfy({ leadingAddressSeparators.contains($0) }) {
            let stripped = trimmedAfterSpaces
                .drop(while: { $0.isWhitespace || $0.unicodeScalars.allSatisfy({ leadingAddressSeparators.contains($0) }) })
            return String(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let firstChar = after.first, firstChar.isWhitespace else {
            return cleanedTitle
        }
        let remainder = String(trimmedAfterSpaces).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remainder.isEmpty else { return "" }
        let firstToken = remainder
            .split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == "，" || $0 == "." })
            .first
            .map { $0.lowercased() } ?? ""
        if streetTypeContinuations.contains(firstToken) {
            return cleanedTitle
        }
        return remainder
    }

    static func search(_ item: MKMapItem) -> LiveMapPlace? {
        let rawName = (item.name ?? item.placemark.name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawName.isEmpty else { return nil }
        let coordinate = item.placemark.coordinate
        guard ChinaCoordinateTransform.isValid(latitude: coordinate.latitude, longitude: coordinate.longitude) else {
            return nil
        }
        let wgs84 = ChinaCoordinateTransform.wgs84Coordinate(
            fromMapKitLatitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
        let rawAddress = Self.cleanedSearchAddress(title: item.placemark.title, name: rawName)
        let name = SavePlaceScriptNormalizer.normalizePlaceName(rawName)
        let address = SavePlaceScriptNormalizer.normalizePlaceAddress(rawAddress)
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
        guard item.latitude.isFinite, item.longitude.isFinite else { return nil }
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
        guard let latitude = post.latitude, let longitude = post.longitude,
              latitude.isFinite, longitude.isFinite else { return nil }
        let id = "post:\(post.id.uuidString)"
        let payload = venuePayload(
            id: id, source: .mapCandidate, sourceID: post.provider_place_id ?? id,
            name: post.name, address: post.address, latitude: latitude, longitude: longitude,
            category: PlaceCategory(rawValue: post.category),
            coordinateSystem: post.coordinate_system, provider: post.location_provider,
            googleID: post.google_place_id,
            addedAt: SupabaseDateCoding.parseISO(post.shared_at) ?? unknownCreationDate
        )
        var place = candidatePlace(payload, markerID: id)
        place.providerPlaceId = post.provider_place_id
        // The author's status, caption, stars and identity are not recipient memory.
        return candidate(id: id, place: place, origin: .shared,
                         label: "朋友已分享", payload: payload)
    }

    static func discovery(_ venue: LivePublicDiscoveryVenue) -> LiveMapPlace? {
        let value = venue.place
        guard value.latitude.isFinite, value.longitude.isFinite else { return nil }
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

    /// Projects a 73-city canonical social-consensus place into a map discovery pin (`.publicPost`).
    /// Preserves a deterministic UUID (`stableSavedUUID`) so `CanonicalSocialConsensusStore.resolve(for:)`
    /// resolves 1:1 in O(1) even if the user later saves and renames the place.
    static func canonicalDiscovery(_ resolved: ResolvedPlaceConsensus, chinese: Bool = false) -> LiveMapPlace? {
        canonicalDiscovery(resolved, language: chinese ? .traditionalChinese : .english)
    }

    static func canonicalDiscovery(_ resolved: ResolvedPlaceConsensus, language: AppLanguage) -> LiveMapPlace? {
        let record = resolved.place
        guard record.canonicalWgs84.isValid else { return nil }
        let id = "canonical:\(record.savvyPlaceId)"
        let googleID = record.externalRefs.googlePlaceId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let amapID = record.externalRefs.amapId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let appleMuid = record.externalRefs.appleMuid?.trimmingCharacters(in: .whitespacesAndNewlines)

        let provider: PlaceMatchProvider?
        let providerPlaceID: String
        if let googleID, !googleID.isEmpty {
            provider = .googlePlaces
            providerPlaceID = googleID
        } else if let amapID, !amapID.isEmpty {
            provider = .amap
            providerPlaceID = amapID
        } else if let appleMuid, !appleMuid.isEmpty {
            provider = .appleMaps
            providerPlaceID = appleMuid
        } else {
            provider = nil
            providerPlaceID = record.savvyPlaceId
        }

        let displayName = record.displayName(language: language)
        let trimmedAddress = record.address?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let address = trimmedAddress.isEmpty ? record.formattedCityName : trimmedAddress
        let payload = venuePayload(
            id: id,
            source: .mapCandidate,
            sourceID: providerPlaceID,
            name: displayName,
            address: address,
            latitude: record.canonicalWgs84.lat,
            longitude: record.canonicalWgs84.lng,
            category: PlaceCategory.fromClipSnapshot(record.category),
            coordinateSystem: .wgs84,
            provider: provider,
            googleID: provider == .googlePlaces ? providerPlaceID : nil,
            addedAt: unknownCreationDate
        )
        var place = payload.asPlace(
            id: CanonicalSocialConsensusStore.stableSavedUUID(for: record.savvyPlaceId),
            createdAt: payload.addedAt,
            includeSenderMemory: false
        )
        place.category = payload.category ?? .food
        place.recommender = nil
        place.providerPlaceId = providerPlaceID
        var pin = candidate(
            id: id,
            place: place,
            origin: .publicPost,
            label: resolved.compactBadgeLabel(language: language),
            payload: payload
        )
        pin?.publicSourceURL = resolved.verifiedSources.first?.externalURL?.absoluteString
        pin?.publicSourcePlatform = resolved.verifiedSources.first.flatMap { SourcePlatform(rawValue: $0.platform.lowercased()) }
        pin?.publicSourcePlatforms = Set(resolved.verifiedSources.map { $0.platform.lowercased() })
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
        let safeLatitude = latitude.isFinite ? latitude : 0
        let safeLongitude = longitude.isFinite ? longitude : 0
        return SaveListItem(
            id: stableUUID(id), source: source, sourceID: sourceID,
            title: name, subtitle: address, latitude: safeLatitude, longitude: safeLongitude,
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

/// District-level trending / hot-area heat zone rendered on the 2D MapKit overview
/// and used for subtle street-level hot-spot badges.
struct LiveMapHeatZone: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let latitude: Double
    let longitude: Double
    let radiusMeters: CLLocationDistance
    let discussionCount: Int
    let placeCount: Int
    let heatScore: Double
    let isSocialBacked: Bool
    let hotPlaceIDs: Set<String>

    var center: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init(
        id: String,
        label: String,
        center: CLLocationCoordinate2D,
        radiusMeters: CLLocationDistance,
        discussionCount: Int,
        placeCount: Int,
        heatScore: Double,
        isSocialBacked: Bool,
        hotPlaceIDs: Set<String>
    ) {
        self.id = id
        self.label = label
        self.latitude = center.latitude
        self.longitude = center.longitude
        self.radiusMeters = radiusMeters
        self.discussionCount = discussionCount
        self.placeCount = placeCount
        self.heatScore = heatScore
        self.isSocialBacked = isSocialBacked
        self.hotPlaceIDs = hotPlaceIDs
    }

    func subtitle(language: AppLanguage) -> String {
        if isSocialBacked {
            return language.localized(
                english: "Trending",
                traditionalChinese: "大家在討論",
                simplifiedChinese: "大家在讨论",
                japanese: "話題のエリア",
                korean: "화제의 장소"
            )
        }
        return language.localized(
            english: "Hot area",
            traditionalChinese: "熱門聚集",
            simplifiedChinese: "热门聚集",
            japanese: "人気エリア",
            korean: "인기 지역"
        )
    }
}

/// Pure O(n) spatial-hash district heat-zone engine.
///
/// Primary signal: public social discovery venues weighted by post recency (1.5x within 14d)
/// and cross-platform consensus (1.35x when >= 2 platforms discuss the venue).
/// Fallback signal when discovery venues are empty: saved places carrying a social `sourceUrl`
/// or dense saved neighborhood clusters (>= 2 saved spots in the same ~650m cell), honestly
/// marked `isSocialBacked = false`.
enum LiveMapHeatZoneEngine {
    static let cellMeters: Double = 650.0
    static let maxZones = 5
    static let minRadiusMeters: CLLocationDistance = 320.0
    static let maxRadiusMeters: CLLocationDistance = 850.0
    static let recencyWindowSeconds: TimeInterval = 14.0 * 86_400.0
    static let recencyMultiplier: Double = 1.5
    static let crossPlatformMultiplier: Double = 1.35

    private static let latStepDegrees: Double = cellMeters / 111_320.0
    private static let nonAdministrativeSuffixes: Set<String> = [
        "小區", "社區", "園區", "景區", "商區", "特區", "街區", "地區",
        "校區", "港區", "廠區", "工區", "展區", "片區", "郊區"
    ]
    private static let cjkCityDistrictRegex = try! NSRegularExpression(
        pattern: #"(?:台北市|新北市|桃園市|台中市|台南市|高雄市|基隆市|新竹市|嘉義市|新竹縣|苗栗縣|彰化縣|南投縣|雲林縣|嘉義縣|屏東縣|宜蘭縣|花蓮縣|台東縣|澎湖縣|金門縣|連江縣|上海市|北京市|深圳市|廣州市|成都市|杭州市|南京市|蘇州市|重慶市|天津市|武漢市|西安市|廈門市)([\p{Han}]{1,4}[區鄉鎮])"#
    )
    private static let cjkStandaloneDistrictRegex = try! NSRegularExpression(
        pattern: #"(?:^|[0-9\s,，台灣省中國]+)([\p{Han}]{2,4}[區鄉鎮])"#
    )
    private static let englishDistrictRegex = try! NSRegularExpression(
        pattern: #"\b([A-Za-z][A-Za-z'\-]{1,20}(?:\s+[A-Za-z][A-Za-z'\-]{1,20})?)\s+District\b"#,
        options: [.caseInsensitive]
    )

    private static let isoFormatterWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoFormatterBasic: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let calendarDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func parsePostDate(publishedAt: String?, publishedOn: String?) -> Date? {
        if let raw = publishedAt?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            if let date = isoFormatterWithFractional.date(from: raw) ?? isoFormatterBasic.date(from: raw) {
                return date
            }
        }
        if let raw = publishedOn?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return calendarDayFormatter.date(from: raw)
        }
        return nil
    }

    private struct CellKey: Hashable {
        let lat: Int
        let lon: Int
    }

    private struct Bucket {
        var weightedLatSum: Double = 0
        var weightedLonSum: Double = 0
        var totalWeight: Double = 0
        var discussionCount: Int = 0
        var placeCount: Int = 0
        var hasSocialSourceURL: Bool = false
        var points: [(lat: Double, lon: Double)] = []
        var addresses: [String] = []
        var hotPlaceIDs: Set<String> = []
    }

    static func compute(
        discoveryVenues: [LivePublicDiscoveryVenue],
        savedPlaces: [Place],
        referenceDate: Date = Date()
    ) -> [LiveMapHeatZone] {
        // Pre-index saved places by venue key and spatial cell in O(n) so social-backed
        // zones also badge matching/co-located saved pins at street zoom.
        var savedIDsByVenueKey: [LivePublicDiscoveryVenueKey: [String]] = [:]
        var savedIDsByCell: [CellKey: [String]] = [:]
        var validSaved: [(place: Place, wgsLat: Double, wgsLon: Double, cell: CellKey)] = []
        validSaved.reserveCapacity(savedPlaces.count)

        for place in savedPlaces {
            guard place.hasValidCoordinate, place.isMapKitMappable else { continue }
            let wgs = place.wgs84Coordinate
            guard isValidNonZeroCoordinate(latitude: wgs.latitude, longitude: wgs.longitude) else { continue }
            let cell = cellKey(latitude: wgs.latitude, longitude: wgs.longitude)
            let savedPinID = "saved:\(place.id.uuidString)"
            savedIDsByCell[cell, default: []].append(savedPinID)
            if let key = LivePublicDiscoveryVenueKey(savedPlace: place) {
                savedIDsByVenueKey[key, default: []].append(savedPinID)
            }
            validSaved.append((place, wgs.latitude, wgs.longitude, cell))
        }

        // Primary signal: public social discovery venues.
        var socialBuckets: [CellKey: Bucket] = [:]
        for venue in discoveryVenues {
            guard !venue.posts.isEmpty else { continue }
            let wgs = venue.place.wgs84Coordinate
            guard isValidNonZeroCoordinate(latitude: wgs.latitude, longitude: wgs.longitude) else { continue }

            var score: Double = 0
            var platforms = Set<String>()
            for post in venue.posts {
                let postDate = parsePostDate(publishedAt: post.publishedAt, publishedOn: post.publishedOn)
                let isRecent: Bool
                if let postDate {
                    let age = referenceDate.timeIntervalSince(postDate)
                    isRecent = age >= 0 && age <= recencyWindowSeconds
                } else {
                    isRecent = false
                }
                score += isRecent ? recencyMultiplier : 1.0
                let normalizedPlatform = post.platform.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !normalizedPlatform.isEmpty {
                    platforms.insert(normalizedPlatform)
                }
            }
            if platforms.count >= 2 {
                score *= crossPlatformMultiplier
            }
            guard score.isFinite, score > 0 else { continue }

            let cell = cellKey(latitude: wgs.latitude, longitude: wgs.longitude)
            var bucket = socialBuckets[cell] ?? Bucket()
            bucket.weightedLatSum += wgs.latitude * score
            bucket.weightedLonSum += wgs.longitude * score
            bucket.totalWeight += score
            bucket.discussionCount += venue.posts.count
            bucket.placeCount += 1
            bucket.points.append((wgs.latitude, wgs.longitude))
            if !venue.place.address.isEmpty {
                bucket.addresses.append(venue.place.address)
            }
            bucket.hotPlaceIDs.insert("public:\(venue.id)")
            if let venueKey = LivePublicDiscoveryVenueKey(provider: venue.place.provider, id: venue.place.providerPlaceID),
               let matchingSaved = savedIDsByVenueKey[venueKey] {
                bucket.hotPlaceIDs.formUnion(matchingSaved)
            }
            if let colocatedSaved = savedIDsByCell[cell] {
                bucket.hotPlaceIDs.formUnion(colocatedSaved)
            }
            socialBuckets[cell] = bucket
        }

        if !socialBuckets.isEmpty {
            return finalizeZones(from: socialBuckets, isSocialBacked: true)
        }

        // Smart fallback when discoveryVenues is empty: group saved places with a social
        // sourceUrl or dense saved neighborhood clusters (>= 2 spots in the same ~650m cell).
        var savedBuckets: [CellKey: Bucket] = [:]
        var savedPlatformsByCell: [CellKey: Set<SourcePlatform>] = [:]
        for entry in validSaved {
            let trimmedSource = entry.place.sourceUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let hasSocialURL = !trimmedSource.isEmpty
            let weight: Double = hasSocialURL ? 1.5 : 1.0
            var bucket = savedBuckets[entry.cell] ?? Bucket()
            bucket.weightedLatSum += entry.wgsLat * weight
            bucket.weightedLonSum += entry.wgsLon * weight
            bucket.totalWeight += weight
            bucket.discussionCount += 1
            bucket.placeCount += 1
            if hasSocialURL {
                bucket.hasSocialSourceURL = true
            }
            bucket.points.append((entry.wgsLat, entry.wgsLon))
            if !entry.place.address.isEmpty {
                bucket.addresses.append(entry.place.address)
            }
            bucket.hotPlaceIDs.insert("saved:\(entry.place.id.uuidString)")
            savedBuckets[entry.cell] = bucket

            if hasSocialURL, entry.place.sourcePlatform != .other {
                savedPlatformsByCell[entry.cell, default: []].insert(entry.place.sourcePlatform)
            }
        }

        var qualifiedSavedBuckets: [CellKey: Bucket] = [:]
        for (cell, var bucket) in savedBuckets {
            guard bucket.placeCount >= 2 || bucket.hasSocialSourceURL else { continue }
            if (savedPlatformsByCell[cell]?.count ?? 0) >= 2 {
                bucket.totalWeight *= crossPlatformMultiplier
            }
            qualifiedSavedBuckets[cell] = bucket
        }

        return finalizeZones(from: qualifiedSavedBuckets, isSocialBacked: false)
    }

    static func extractDistrictLabel(
        from addresses: [String],
        wgs84Center: CLLocationCoordinate2D
    ) -> String {
        var counts: [String: Int] = [:]
        for raw in addresses {
            if let district = extractSingleDistrict(from: raw) {
                counts[district, default: 0] += 1
            }
        }
        if let best = counts.max(by: { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value < rhs.value }
            return lhs.key > rhs.key
        }) {
            return best.key
        }

        for raw in addresses {
            if let city = LiveCityFilter.detect(address: raw, coordinate: nil) {
                return city.displayName(language: .traditionalChinese)
            }
        }
        if let city = LiveCityFilter.detect(address: "", coordinate: wgs84Center) {
            return city.displayName(language: .traditionalChinese)
        }
        return "熱門區"
    }

    static func extractSingleDistrict(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let hasCJKDistrictHint = trimmed.contains("區") || trimmed.contains("区")
            || trimmed.contains("鄉") || trimmed.contains("乡")
            || trimmed.contains("鎮") || trimmed.contains("镇")
        if hasCJKDistrictHint {
            let traditional = (trimmed.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? trimmed)
                .replacingOccurrences(of: "臺", with: "台")
                .replacingOccurrences(of: "区", with: "區")
                .replacingOccurrences(of: "乡", with: "鄉")
                .replacingOccurrences(of: "镇", with: "鎮")
                .replacingOccurrences(of: "海澱區", with: "海淀區")
            let compact = traditional.components(separatedBy: .whitespacesAndNewlines).joined()
            let nsRange = NSRange(compact.startIndex..<compact.endIndex, in: compact)
            if let match = cjkCityDistrictRegex.firstMatch(in: compact, range: nsRange),
               let range = Range(match.range(at: 1), in: compact) {
                let candidate = String(compact[range])
                if !nonAdministrativeSuffixes.contains(where: { candidate.hasSuffix($0) }) {
                    return candidate
                }
            }
            if let match = cjkStandaloneDistrictRegex.firstMatch(in: compact, range: nsRange),
               let range = Range(match.range(at: 1), in: compact) {
                let candidate = String(compact[range])
                if !nonAdministrativeSuffixes.contains(where: { candidate.hasSuffix($0) }) {
                    return candidate
                }
            }
        }

        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        if let match = englishDistrictRegex.firstMatch(in: trimmed, range: nsRange),
           let range = Range(match.range(at: 1), in: trimmed) {
            let name = trimmed[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                return "\(name) District"
            }
        }
        return nil
    }

    private static func finalizeZones(
        from buckets: [CellKey: Bucket],
        isSocialBacked: Bool
    ) -> [LiveMapHeatZone] {
        var zones: [LiveMapHeatZone] = []
        zones.reserveCapacity(buckets.count)

        for (cell, bucket) in buckets {
            guard bucket.totalWeight.isFinite, bucket.totalWeight > 0, bucket.placeCount > 0 else { continue }
            let wgsLat = bucket.weightedLatSum / bucket.totalWeight
            let wgsLon = bucket.weightedLonSum / bucket.totalWeight
            guard isValidNonZeroCoordinate(latitude: wgsLat, longitude: wgsLon) else { continue }

            let cosLat = max(0.2, cos(wgsLat * .pi / 180.0))
            var maxSpreadMeters: Double = 0
            for pt in bucket.points {
                let dLat = (pt.lat - wgsLat) * 111_320.0
                let dLon = (pt.lon - wgsLon) * 111_320.0 * cosLat
                let dist = hypot(dLat, dLon)
                if dist.isFinite, dist > maxSpreadMeters {
                    maxSpreadMeters = dist
                }
            }
            let baseByCount = minRadiusMeters + Double(min(bucket.placeCount, 12)) * 35.0
            let radius = min(maxRadiusMeters, max(minRadiusMeters, max(maxSpreadMeters + 180.0, baseByCount)))

            let wgsCenter = CLLocationCoordinate2D(latitude: wgsLat, longitude: wgsLon)
            let projected = ChinaCoordinateTransform.mapKitCoordinate(
                latitude: wgsLat,
                longitude: wgsLon,
                coordinateSystem: "WGS84"
            )
            let mapKitCenter = CLLocationCoordinate2D(latitude: projected.latitude, longitude: projected.longitude)
            let label = extractDistrictLabel(from: bucket.addresses, wgs84Center: wgsCenter)
            let id = "heat:\(isSocialBacked ? "social" : "saved"):\(cell.lat):\(cell.lon)"

            zones.append(LiveMapHeatZone(
                id: id,
                label: label,
                center: mapKitCenter,
                radiusMeters: radius,
                discussionCount: bucket.discussionCount,
                placeCount: bucket.placeCount,
                heatScore: bucket.totalWeight,
                isSocialBacked: isSocialBacked,
                hotPlaceIDs: bucket.hotPlaceIDs
            ))
        }

        zones.sort { lhs, rhs in
            if lhs.heatScore != rhs.heatScore { return lhs.heatScore > rhs.heatScore }
            if lhs.discussionCount != rhs.discussionCount { return lhs.discussionCount > rhs.discussionCount }
            if lhs.placeCount != rhs.placeCount { return lhs.placeCount > rhs.placeCount }
            return lhs.id < rhs.id
        }

        // Consolidate adjacent overlapping cells (< 1,200m, or same district < 2,400m)
        // in O(k) (k <= maxZones = 5) so pills never stack on top of each other.
        var consolidated: [LiveMapHeatZone] = []
        consolidated.reserveCapacity(maxZones)
        for candidate in zones {
            let mergeIndex = consolidated.firstIndex { existing in
                let dist = approxMeters(from: existing.center, to: candidate.center)
                if dist < 1_200.0 { return true }
                if existing.label == candidate.label && candidate.label != "熱門區" && dist < 2_400.0 {
                    return true
                }
                return false
            }
            if let idx = mergeIndex {
                let existing = consolidated[idx]
                let combinedScore = existing.heatScore + candidate.heatScore
                let mergedLat = (existing.latitude * existing.heatScore + candidate.latitude * candidate.heatScore) / combinedScore
                let mergedLon = (existing.longitude * existing.heatScore + candidate.longitude * candidate.heatScore) / combinedScore
                let mergedCount = existing.placeCount + candidate.placeCount
                let separation = approxMeters(from: existing.center, to: candidate.center)
                let mergedRadius = min(
                    maxRadiusMeters,
                    max(existing.radiusMeters, max(candidate.radiusMeters, separation * 0.55 + 220.0))
                )
                consolidated[idx] = LiveMapHeatZone(
                    id: existing.id,
                    label: existing.label,
                    center: CLLocationCoordinate2D(latitude: mergedLat, longitude: mergedLon),
                    radiusMeters: mergedRadius,
                    discussionCount: existing.discussionCount + candidate.discussionCount,
                    placeCount: mergedCount,
                    heatScore: combinedScore,
                    isSocialBacked: existing.isSocialBacked || candidate.isSocialBacked,
                    hotPlaceIDs: existing.hotPlaceIDs.union(candidate.hotPlaceIDs)
                )
            } else if consolidated.count < maxZones {
                consolidated.append(candidate)
            }
        }

        consolidated.sort { lhs, rhs in
            if lhs.heatScore != rhs.heatScore { return lhs.heatScore > rhs.heatScore }
            if lhs.discussionCount != rhs.discussionCount { return lhs.discussionCount > rhs.discussionCount }
            if lhs.placeCount != rhs.placeCount { return lhs.placeCount > rhs.placeCount }
            return lhs.id < rhs.id
        }
        return consolidated
    }

    private static func approxMeters(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let midLat = (a.latitude + b.latitude) * 0.5
        let cosLat = max(0.2, cos(midLat * .pi / 180.0))
        let dLat = (a.latitude - b.latitude) * 111_320.0
        let dLon = (a.longitude - b.longitude) * 111_320.0 * cosLat
        return hypot(dLat, dLon)
    }

    /// Suppresses grouped cluster pills (`🔖 N`) that would visually stack on top of an
    /// active district heat-zone pill (`🔥 大安區 · N`) at overview zoom.
    /// Single pins (`group.pins.count == 1`) are never suppressed by this rule.
    static func shouldSuppressClusterPill(
        group: LiveExplorePinGroup,
        heatZones: [LiveMapHeatZone]
    ) -> Bool {
        guard group.pins.count > 1, !heatZones.isEmpty else { return false }
        let groupPinIDs = Set(group.pins.map(\.id))
        for zone in heatZones {
            let threshold = max(zone.radiusMeters * 1.15, 650.0)
            let distance = approxMeters(from: group.center, to: zone.center)
            if distance.isFinite && distance <= threshold {
                return true
            }
            if !zone.hotPlaceIDs.isDisjoint(with: groupPinIDs) {
                return true
            }
        }
        return false
    }

    private static func cellKey(latitude: Double, longitude: Double) -> CellKey {
        let latBucket = Int(floor(latitude / latStepDegrees))
        let cosLat = max(0.2, cos(latitude * .pi / 180.0))
        let lonStep = latStepDegrees / cosLat
        let lonBucket = Int(floor(longitude / lonStep))
        return CellKey(lat: latBucket, lon: lonBucket)
    }

    private static func isValidNonZeroCoordinate(latitude: Double, longitude: Double) -> Bool {
        ChinaCoordinateTransform.isValid(latitude: latitude, longitude: longitude)
            && (latitude != 0 || longitude != 0)
    }
}

/// Compact quick-scope filter integrated inside `LiveInteractiveMapSurface` (`全部 / 想去 / 🔥 熱議`).
enum LiveMapQuickScope: String, CaseIterable, Identifiable, Equatable, Sendable {
    case all
    case wantToGo
    case hot

    var id: String { rawValue }

    func title(language: AppLanguage) -> String {
        switch self {
        case .all:
            return language.localized(
                english: "All",
                traditionalChinese: "全部",
                simplifiedChinese: "全部",
                japanese: "すべて",
                korean: "전체"
            )
        case .wantToGo:
            return language.localized(
                english: "Want to go",
                traditionalChinese: "想去",
                simplifiedChinese: "想去",
                japanese: "行きたい",
                korean: "가고 싶은 곳"
            )
        case .hot:
            return language.localized(
                english: "Trending",
                traditionalChinese: "🔥 熱議",
                simplifiedChinese: "🔥 热议",
                japanese: "🔥 話題",
                korean: "🔥 인기"
            )
        }
    }

    func filter(
        pins: [LiveMapPlace],
        heatZones: [LiveMapHeatZone],
        topicPinIDs: Set<String> = []
    ) -> [LiveMapPlace] {
        switch self {
        case .all:
            return pins
        case .wantToGo:
            return pins.filter { pin in
                switch pin.origin {
                case .saved:
                    return pin.place.status == .wantToGo
                case .search:
                    return true
                case .shared, .publicPost:
                    return false
                }
            }
        case .hot:
            let hotIDs: Set<String> = heatZones.reduce(into: topicPinIDs) { $0.formUnion($1.hotPlaceIDs) }
            return pins.filter { pin in
                pin.origin == .publicPost || hotIDs.contains(pin.id)
            }
        }
    }

    func filterHeatZones(
        _ heatZones: [LiveMapHeatZone],
        visiblePinIDs: Set<String>
    ) -> [LiveMapHeatZone] {
        switch self {
        case .all, .hot:
            return heatZones
        case .wantToGo:
            return heatZones.filter { !$0.hotPlaceIDs.isDisjoint(with: visiblePinIDs) }
        }
    }
}
/// O(1)-amortized lookup index formally equivalent to `places.contains { $0.matches(query) }`.
///
/// Proof of equivalence: every `true` path in `Place.matches(_:)` requires at least one of
/// identical `id`, identical `(locationProvider, providerPlaceId)`, identical `googlePlaceId`,
/// or identical non-empty `name.normalizedVenueIdentity`. Collecting bucket candidates across
/// those four keys and verifying exact `candidate.matches(query)` preserves all precedence and
/// negative-match rules while reducing O(G * F) scans to O(G + F).
struct LivePlaceMatchIndex {
    private struct ProviderKey: Hashable {
        let provider: PlaceMatchProvider
        let id: String
    }

    private var byID: [UUID: [Place]] = [:]
    private var byProvider: [ProviderKey: [Place]] = [:]
    private var byGoogleID: [String: [Place]] = [:]
    private var byNormalizedName: [String: [Place]] = [:]

    init(_ places: [Place]) {
        byID.reserveCapacity(places.count)
        byNormalizedName.reserveCapacity(places.count)
        for place in places {
            byID[place.id, default: []].append(place)
            if let provider = place.locationProvider,
               let providerID = Self.nonEmpty(place.providerPlaceId) {
                byProvider[ProviderKey(provider: provider, id: providerID), default: []].append(place)
            }
            if let googleID = Self.nonEmpty(place.googlePlaceId) {
                byGoogleID[googleID, default: []].append(place)
            }
            let normalizedName = place.name.normalizedVenueIdentity
            if !normalizedName.isEmpty {
                byNormalizedName[normalizedName, default: []].append(place)
            }
        }
    }

    func containsMatch(for query: Place) -> Bool {
        if let candidates = byID[query.id], candidates.contains(where: { $0.matches(query) }) {
            return true
        }
        if let provider = query.locationProvider,
           let providerID = Self.nonEmpty(query.providerPlaceId),
           let candidates = byProvider[ProviderKey(provider: provider, id: providerID)],
           candidates.contains(where: { $0.matches(query) }) {
            return true
        }
        if let googleID = Self.nonEmpty(query.googlePlaceId),
           let candidates = byGoogleID[googleID],
           candidates.contains(where: { $0.matches(query) }) {
            return true
        }
        let normalizedName = query.name.normalizedVenueIdentity
        if !normalizedName.isEmpty,
           let candidates = byNormalizedName[normalizedName],
           candidates.contains(where: { $0.matches(query) }) {
            return true
        }
        return false
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

#endif
