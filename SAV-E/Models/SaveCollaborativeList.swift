import CoreLocation
import Foundation

enum SaveListRole: String, Codable, CaseIterable, Hashable {
    case owner
    case editor
    case viewer

    var displayName: String {
        switch self {
        case .owner: return "Owner"
        case .editor: return "Editor"
        case .viewer: return "Viewer"
        }
    }

    var canEdit: Bool {
        self == .owner || self == .editor
    }
}

enum SaveListItemSource: String, Codable, Hashable {
    case savedPlace
    case mapCandidate

    var label: String {
        switch self {
        case .savedPlace: return "Map Stamp"
        case .mapCandidate: return "Map result"
        }
    }
}

struct SaveListItem: Identifiable, Codable, Hashable {
    var id: UUID
    var source: SaveListItemSource
    var sourceID: String
    var title: String
    var subtitle: String
    var latitude: Double
    var longitude: Double
    var category: PlaceCategory?
    var rating: Double?
    var reviewCount: Int?
    var sourceURL: String?
    var photoURLs: [String]
    var note: String?
    var addedByDisplayName: String
    var addedAt: Date
    var extraPlaceIds: [String]? = nil
    var coordinateSystem: PlaceCoordinateSystem? = nil
    var locationProvider: PlaceMatchProvider? = nil
    var providerMapUrl: String? = nil
    var googlePlaceId: String? = nil

    var coordinate: CLLocationCoordinate2D {
        let projected = ChinaCoordinateTransform.mapKitCoordinate(
            latitude: latitude,
            longitude: longitude,
            coordinateSystem: coordinateSystem?.rawValue
        )
        return CLLocationCoordinate2D(latitude: projected.latitude, longitude: projected.longitude)
    }

    var isMappable: Bool {
        latitude != 0 || longitude != 0
    }

    static func from(place: Place, addedByDisplayName: String = "You", addedAt: Date = Date()) -> SaveListItem {
        SaveListItem(
            id: UUID(),
            source: .savedPlace,
            sourceID: place.id.uuidString,
            title: place.name,
            subtitle: place.address,
            latitude: place.latitude,
            longitude: place.longitude,
            category: place.category,
            rating: place.googleRating ?? place.rating,
            reviewCount: nil,
            sourceURL: place.sourceUrl,
            photoURLs: GooglePlacesPhotoURL.persistableStrings(place.businessPhotoURLStrings) ?? [],
            note: place.note,
            addedByDisplayName: addedByDisplayName,
            addedAt: addedAt,
            coordinateSystem: place.coordinateSystem,
            locationProvider: place.locationProvider,
            providerMapUrl: place.providerMapUrl,
            googlePlaceId: place.googlePlaceId
        )
    }

    static func from(candidate: SaveMapCandidate, addedByDisplayName: String = "You", addedAt: Date = Date()) -> SaveListItem {
        SaveListItem(
            id: UUID(),
            source: .mapCandidate,
            sourceID: candidate.id,
            title: candidate.title,
            subtitle: candidate.subtitle,
            latitude: candidate.latitude,
            longitude: candidate.longitude,
            category: candidate.category,
            rating: candidate.rating,
            reviewCount: candidate.reviewCount,
            sourceURL: candidate.sourceURL,
            photoURLs: GooglePlacesPhotoURL.persistableStrings(candidate.businessPhotoURLStrings) ?? [],
            note: candidate.shareNote,
            addedByDisplayName: addedByDisplayName,
            addedAt: addedAt,
            googlePlaceId: candidate.sourcePlatform == .googleMaps ? candidate.id : nil
        )
    }

    func matches(_ other: SaveListItem) -> Bool {
        if source == other.source, sourceID == other.sourceID { return true }
        let sameTitle = title.localizedCaseInsensitiveCompare(other.title) == .orderedSame
        let nearby = abs(latitude - other.latitude) < 0.0008 && abs(longitude - other.longitude) < 0.0008
        return sameTitle && nearby
    }

    func alreadySaved(in places: [Place]) -> Bool {
        let ids = ([sourceID] + (extraPlaceIds ?? []) + [googlePlaceId].compactMap({ $0 }))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return places.contains { place in
            for id in ids {
                if let provider = place.providerPlaceId, !provider.isEmpty,
                   id.caseInsensitiveCompare(provider) == .orderedSame {
                    return true
                }
                if let google = place.googlePlaceId, !google.isEmpty,
                   id.caseInsensitiveCompare(google) == .orderedSame {
                    return true
                }
            }
            return place.matchesMapFeature(title: title, coordinate: coordinate)
                || ClipListHandoff.isNearbyDuplicate(title: title, coordinate: coordinate, place: place)
        }
    }

    func asPlace(id: UUID = UUID(), createdAt: Date = Date(), includeSenderMemory: Bool = true) -> Place {
        Place(
            id: id,
            name: title,
            address: subtitle,
            latitude: latitude,
            longitude: longitude,
            googlePlaceId: googlePlaceId ?? ([sourceID] + (extraPlaceIds ?? [])).first(where: ClipListHandoff.isGooglePlaceID),
            category: category ?? .food,
            status: .wantToGo,
            rating: nil,
            note: includeSenderMemory ? note : nil,
            sourceUrl: sourceURL,
            sourcePlatform: .other,
            coordinateSystem: coordinateSystem,
            locationProvider: locationProvider,
            providerMapUrl: providerMapUrl,
            sourceImageUrl: GooglePlacesPhotoURL.persistableString(photoURLs.first),
            businessPhotoUrls: GooglePlacesPhotoURL.persistableStrings(photoURLs),
            extractedDishes: nil,
            priceRange: nil,
            recommender: addedByDisplayName,
            googleRating: includeSenderMemory ? rating : nil,
            googlePriceLevel: nil,
            openingHours: nil,
            createdAt: createdAt
        )
    }
}

struct SaveCollaborativeList: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var note: String?
    var ownerDisplayName: String
    var viewerRole: SaveListRole
    var items: [SaveListItem]
    var createdAt: Date
    var updatedAt: Date
    /// True when this list exists on the Savvy backend (loaded from or created
    /// against `/v0/lists`). Local-only lists stay false until their create
    /// sync succeeds.
    var serverBacked: Bool

    init(
        id: UUID = UUID(),
        title: String,
        note: String? = nil,
        ownerDisplayName: String = "You",
        viewerRole: SaveListRole = .owner,
        items: [SaveListItem] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        serverBacked: Bool = false
    ) {
        self.id = id
        self.title = title
        self.note = note
        self.ownerDisplayName = ownerDisplayName
        self.viewerRole = viewerRole
        self.items = items
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.serverBacked = serverBacked
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, note, ownerDisplayName, viewerRole, items, createdAt, updatedAt, serverBacked
    }

    /// Custom decode so lists persisted before `serverBacked` existed
    /// (UserDefaults key `save.collaborativeLists.v1` and legacy `d=` links)
    /// keep decoding.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        note = try container.decodeIfPresent(String.self, forKey: .note)
        ownerDisplayName = try container.decodeIfPresent(String.self, forKey: .ownerDisplayName) ?? "You"
        viewerRole = try container.decodeIfPresent(SaveListRole.self, forKey: .viewerRole) ?? .owner
        items = try container.decodeIfPresent([SaveListItem].self, forKey: .items) ?? []
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        serverBacked = try container.decodeIfPresent(Bool.self, forKey: .serverBacked) ?? false
    }

    var shareSubject: String {
        "Savvy List: \(title)"
    }

    var placeCountLabel: String {
        items.count == 1 ? "1 place" : "\(items.count) places"
    }

    var canEdit: Bool {
        viewerRole.canEdit
    }

    mutating func add(_ item: SaveListItem, now: Date = Date()) {
        guard canEdit else { return }
        guard !items.contains(where: { $0.matches(item) }) else { return }
        items.append(item)
        updatedAt = now
    }

    func shareURL(role: SaveListRole = .viewer) -> URL? {
        SaveSharedListPayload(list: self, role: role).toURL()
    }

    func joined(as role: SaveListRole) -> SaveCollaborativeList {
        var copy = self
        copy.viewerRole = role
        return copy
    }

    func itineraryResponse() -> SaveAIResponse {
        let stops = items.enumerated().map { index, item in
            ItineraryStop(
                id: item.id,
                placeId: item.source == .savedPlace ? item.sourceID : nil,
                placeName: item.title,
                time: suggestedTime(for: index),
                duration: 60,
                note: item.source == .mapCandidate ? "Map result from shared list. Save it before treating it as your memory." : item.note
            )
        }

        return SaveAIResponse(
            componentType: .tripItinerary,
            title: "\(title) plan",
            placeIds: items.filter { $0.source == .savedPlace }.map(\.sourceID),
            navigationPlaceId: nil,
            transportMode: items.count > 3 ? .driving : .walking,
            itineraryDays: [ItineraryDay(dayNumber: 1, label: "List plan", stops: stops)],
            messageText: nil,
            mapAction: nil,
            aiMessage: "Built from this shared Savvy list. Unsaved map results stay separate until you save them."
        )
    }

    private func suggestedTime(for index: Int) -> String {
        let hour = min(21, 10 + index * 2)
        return String(format: "%02d:00", hour)
    }
}

struct SaveSharedListPayload: Codable, Hashable {
    var list: SaveCollaborativeList
    var role: SaveListRole

    static func from(url: URL) -> SaveSharedListPayload? {
        guard isListLink(url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let dataParam = components.queryItems?.first(where: { $0.name == "d" })?.value,
              let jsonData = Data(base64Encoded: dataParam),
              var payload = try? JSONDecoder().decode(SaveSharedListPayload.self, from: jsonData) else {
            return nil
        }

        if let roleValue = components.queryItems?.first(where: { $0.name == "r" })?.value,
           let role = SaveListRole(rawValue: roleValue) {
            payload.role = role
        }
        payload.list = payload.list.sanitizingPublicPayload()
        payload.list.viewerRole = payload.role
        return payload
    }

    func toURL(baseURL: String? = nil) -> URL? {
        var safePayload = self
        safePayload.list = list.sanitizingPublicPayload()
        guard let jsonData = try? JSONEncoder().encode(safePayload),
              let base64 = jsonData.base64EncodedString().addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        let base = baseURL ?? SaveCollaborativeListLinkConfig.listBaseURL
        return URL(string: "\(base)?d=\(base64)&r=\(role.rawValue)")
    }

    static func isListLink(_ url: URL) -> Bool {
        if SAVEProductionConfig.supportsCustomURLScheme(url), url.host == "list" {
            return true
        }
        return url.scheme == "https" &&
            SAVEProductionConfig.isAcceptedWebShareHost(url.host) &&
            url.path == "/list"
    }

    /// Server short-code list links carry `?c=<code>` instead of an embedded
    /// `d=` snapshot. Codes match the backend's `^[A-Za-z0-9_-]{6,32}$` shape.
    static func shareCode(from url: URL) -> String? {
        guard isListLink(url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let code = components.queryItems?.first(where: { $0.name == "c" })?.value?
                  .trimmingCharacters(in: .whitespacesAndNewlines),
              code.range(of: "^[A-Za-z0-9_-]{6,32}$", options: .regularExpression) != nil else {
            return nil
        }
        return code
    }
}

// MARK: - Server rows (`GET /v0/lists`, `POST /v0/list-joins`)

/// One item row from the lists API. `payload` is the `SaveListItem` snapshot
/// the adding client encoded with a plain `JSONEncoder`; decoding is lenient
/// so a single malformed payload drops that item, not the whole list.
struct SaveCollaborativeListServerItemRow: Codable, Hashable {
    var id: String?
    var payload: SaveListItem?
    var added_by: String?
    var created_at: String?

    init(id: String? = nil, payload: SaveListItem?, added_by: String? = nil, created_at: String? = nil) {
        self.id = id
        self.payload = payload
        self.added_by = added_by
        self.created_at = created_at
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try? container.decodeIfPresent(String.self, forKey: .id)
        payload = try? container.decodeIfPresent(SaveListItem.self, forKey: .payload)
        added_by = try? container.decodeIfPresent(String.self, forKey: .added_by)
        created_at = try? container.decodeIfPresent(String.self, forKey: .created_at)
    }
}

struct SaveCollaborativeListServerRow: Codable, Hashable {
    var id: String
    var title: String
    var note: String?
    var owner_id: String?
    var viewer_role: String?
    var items: [SaveCollaborativeListServerItemRow]?
    var created_at: String?
    var updated_at: String?
}

extension SaveCollaborativeList {
    /// Maps a server list row into the local model. Returns nil only when the
    /// row id is not a UUID (client-supplied ids always are).
    init?(serverRow row: SaveCollaborativeListServerRow) {
        guard let listID = UUID(uuidString: row.id) else { return nil }
        let role = SaveListRole(rawValue: row.viewer_role ?? "") ?? .viewer
        let items = (row.items ?? []).compactMap(\.payload)
        let createdAt = Self.serverDate(row.created_at) ?? Date()
        let updatedAt = Self.serverDate(row.updated_at) ?? createdAt
        self.init(
            id: listID,
            title: row.title,
            note: row.note,
            ownerDisplayName: role == .owner ? "You" : "Shared list",
            viewerRole: role,
            items: items,
            createdAt: createdAt,
            updatedAt: updatedAt,
            serverBacked: true
        )
        self = sanitizingPhotoURLs()
    }

    static func serverDate(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) {
            return date
        }
        return ISO8601DateFormatter().date(from: value)
    }
}

enum SaveCollaborativeListNotification {
    static let didJoin = Notification.Name("SaveCollaborativeListDidJoin")
}

@MainActor
final class SaveCollaborativeListStore {
    static let shared = SaveCollaborativeListStore()

    private let storageKey = "save.collaborativeLists.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> [SaveCollaborativeList] {
        guard let data = defaults.data(forKey: storageKey),
              let lists = try? JSONDecoder().decode([SaveCollaborativeList].self, from: data) else {
            return []
        }
        return lists
            .map { $0.sanitizingPhotoURLs() }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func save(_ lists: [SaveCollaborativeList]) {
        let safeLists = lists.map { $0.sanitizingPhotoURLs() }
        guard let data = try? JSONEncoder().encode(safeLists) else { return }
        defaults.set(data, forKey: storageKey)
    }

    @discardableResult
    func join(from url: URL) throws -> SaveCollaborativeList {
        guard let payload = SaveSharedListPayload.from(url: url) else {
            throw SaveCollaborativeListError.invalidLink
        }
        let joined = payload.list.joined(as: payload.role)
        var lists = load()
        if let index = lists.firstIndex(where: { $0.id == joined.id }) {
            lists[index] = joined
        } else {
            lists.insert(joined, at: 0)
        }
        save(lists)
        NotificationCenter.default.post(name: SaveCollaborativeListNotification.didJoin, object: joined)
        return joined
    }
}

private extension SaveCollaborativeList {
    func sanitizingPhotoURLs() -> SaveCollaborativeList {
        var copy = self
        copy.items = items.map { item in
            var safeItem = item
            safeItem.photoURLs = GooglePlacesPhotoURL.persistableStrings(item.photoURLs) ?? []
            return safeItem
        }
        return copy
    }

    func sanitizingPublicPayload() -> SaveCollaborativeList {
        var copy = sanitizingPhotoURLs()
        copy.items = copy.items.map { item in
            var safeItem = item
            safeItem.sourceURL = ShareRoutePayloadSanitizer.publicURL(from: item.sourceURL)?.absoluteString
            safeItem.photoURLs = ShareRoutePayloadSanitizer.persistablePhotoURLs(item.photoURLs)
            return safeItem
        }
        return copy
    }
}

enum SaveCollaborativeListError: LocalizedError {
    case invalidLink
    case listNotFound
    case viewerCannotEdit

    var errorDescription: String? {
        switch self {
        case .invalidLink:
            return "This Savvy list link is invalid or expired."
        case .listNotFound:
            return "Choose a list first."
        case .viewerCannotEdit:
            return "This list is viewer-only. Join with an editor link to add places."
        }
    }
}

private enum SaveCollaborativeListLinkConfig {
    static let listBaseURL: String = {
        SAVEProductionConfig.URLConfigValue(for: ["SAVE_LIST_SHARE_BASE_URL", "SAVE_SHARE_LIST_BASE_URL"])
            ?? SAVEProductionConfig.defaultListShareBaseURL
    }()
}
