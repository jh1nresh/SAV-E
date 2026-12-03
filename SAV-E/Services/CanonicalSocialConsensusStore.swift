import Combine
import CoreLocation
import Foundation

/// Loads canonical unbiased social consensus ("別人怎麼說") + Inbound China survival kits.
///
/// Strategy:
/// 1. Hydrates immediately from bundled `CanonicalSocialPackSnapshot.json` so Saved & Map
///    render instantly offline with zero crash risk.
/// 2. Optionally refreshes from the backend public consensus API (`GET /public/v0/places`)
///    when configured and reachable, merging verified records in memory.
/// 3. Strictly excludes any `quarantine` or ad-flagged (`anti_shill_flags` non-empty) links.
@MainActor
final class CanonicalSocialConsensusStore: ObservableObject {
    static let shared = CanonicalSocialConsensusStore()

    @Published private(set) var places: [CanonicalPlaceRecord] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastUpdatedVersion: String?
    @Published private(set) var submittedFeedbackKeys: Set<String> = []

    private let feedbackDefaults: UserDefaults
    private static let feedbackStorageKey = "savvy.consensus.feedback.submitted.v1"

    private var linksByPlaceID: [String: [PlaceSocialSource]] = [:]
    private var placesBySavvyID: [String: CanonicalPlaceRecord] = [:]
    private var placesByGoogleID: [String: CanonicalPlaceRecord] = [:]
    private var placesByAmapID: [String: CanonicalPlaceRecord] = [:]
    private var placesByAppleMUID: [String: CanonicalPlaceRecord] = [:]
    private var placesByNormalizedName: [String: [CanonicalPlaceRecord]] = [:]

    private let apiBaseURL: String?
    private let session: URLSession
    private var hasAttemptedRemoteRefresh = false

    /// Configurable backend endpoint paths (aligned 100% with `ios/backend/src/canonicalSocialPlaces.ts`).
    static let defaultPublicPlacesPath = "/public/v0/places"
    static let defaultPublicPlaceMatchPath = "/public/v0/places/match"

    init(
        bundle: Bundle = .main,
        apiBaseURL: String? = SAVEProductionConfig.URLConfigValue(for: ["SAVE_API_URL", "WANDERLY_API_URL"]),
        session: URLSession = .shared,
        feedbackDefaults: UserDefaults = .standard
    ) {
        self.apiBaseURL = apiBaseURL
        self.session = session
        self.feedbackDefaults = feedbackDefaults
        self.submittedFeedbackKeys = Set(feedbackDefaults.stringArray(forKey: Self.feedbackStorageKey) ?? [])
        loadBundledSnapshot(from: bundle)
    }

    // MARK: - Loading

    func loadBundledSnapshot(from bundle: Bundle = .main) {
        guard let url = bundle.url(forResource: "CanonicalSocialPackSnapshot", withExtension: "json"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              data.count <= 8_000_000,
              let pack = try? JSONDecoder().decode(CanonicalSocialPack.self, from: data) else {
            return
        }
        ingest(places: pack.places, links: pack.socialLinks, version: pack.packVersion)
    }

    func refreshFromBackendIfNeeded(city: String? = nil, creator: String? = nil) async {
        guard !hasAttemptedRemoteRefresh || city != nil || creator != nil else { return }
        hasAttemptedRemoteRefresh = true
        await refreshFromBackend(city: city, creator: creator)
    }

    func refreshFromBackend(city: String? = nil, creator: String? = nil) async {
        guard let rawBase = apiBaseURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawBase.isEmpty,
              var components = URLComponents(string: rawBase) else {
            return
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + Self.defaultPublicPlacesPath
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: "500")
        ]
        if let city, !city.isEmpty {
            queryItems.append(URLQueryItem(name: "city", value: city.lowercased()))
        }
        if let creator, !creator.isEmpty {
            queryItems.append(URLQueryItem(name: "creator", value: creator))
        }
        components.queryItems = queryItems
        guard let url = components.url else { return }

        isRefreshing = true
        defer { isRefreshing = false }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  data.count <= 8_000_000 else {
                return
            }
            if let pack = try? JSONDecoder().decode(CanonicalSocialPack.self, from: data) {
                ingest(places: pack.places, links: pack.socialLinks, version: pack.packVersion)
            } else if let envelope = try? JSONDecoder().decode(CanonicalPlacesListEnvelope.self, from: data) {
                let embeddedLinks = envelope.places.flatMap { $0.socialLinks ?? [] }
                let combinedLinks = (envelope.socialLinks ?? []) + embeddedLinks
                ingest(places: envelope.places, links: combinedLinks, version: envelope.packVersion ?? envelope.places.first?.packVersion)
            }
        } catch {
            // Silently retain bundled snapshot when offline or backend unreachable.
        }
    }

    /// Ingests places and strictly filters out quarantined / ad-flagged social links.
    func ingest(places incomingPlaces: [CanonicalPlaceRecord], links incomingLinks: [PlaceSocialSource], version: String?) {
        guard !incomingPlaces.isEmpty else { return }

        var mergedPlaces = placesBySavvyID
        for place in incomingPlaces {
            mergedPlaces[place.savvyPlaceId] = place
        }

        var mergedLinks = linksByPlaceID
        var allLinks = incomingLinks
        for place in incomingPlaces {
            if let embedded = place.socialLinks {
                allLinks.append(contentsOf: embedded)
            }
        }

        for link in allLinks where link.isVerifiedUnbiased {
            var bucket = mergedLinks[link.savvyPlaceId] ?? []
            if let idx = bucket.firstIndex(where: { $0.linkId == link.linkId }) {
                bucket[idx] = link
            } else {
                bucket.append(link)
            }
            mergedLinks[link.savvyPlaceId] = bucket
        }

        // Sort sources deterministically: verified_creator first, then freshness_weight desc, then newest.
        for (placeID, bucket) in mergedLinks {
            mergedLinks[placeID] = bucket.sorted { lhs, rhs in
                let lhsCreator = lhs.trustTier == "verified_creator"
                let rhsCreator = rhs.trustTier == "verified_creator"
                if lhsCreator != rhsCreator { return lhsCreator }
                let lhsWeight = lhs.freshnessWeight ?? 0
                let rhsWeight = rhs.freshnessWeight ?? 0
                if lhsWeight != rhsWeight { return lhsWeight > rhsWeight }
                return lhs.publishedAt > rhs.publishedAt
            }
        }

        placesBySavvyID = mergedPlaces
        linksByPlaceID = mergedLinks
        places = Array(mergedPlaces.values).sorted { $0.canonicalName < $1.canonicalName }
        lastUpdatedVersion = version ?? lastUpdatedVersion
        rebuildIndices()
    }

    // MARK: - Matching APIs (Saved + Map + InkNotebook)

    func resolve(for place: Place) -> ResolvedPlaceConsensus? {
        if let record = matchPlace(
            name: place.name,
            address: place.address,
            latitude: place.hasValidCoordinate ? place.latitude : nil,
            longitude: place.hasValidCoordinate ? place.longitude : nil,
            googlePlaceId: place.googlePlaceId,
            provider: place.locationProvider?.rawValue,
            providerPlaceId: place.providerPlaceId
        ) {
            return makeResolved(record)
        }
        return nil
    }

    /// On-demand fallback query to `GET /public/v0/places/match` when a place isn't in local cache yet.
    func fetchMatchIfNeeded(for place: Place) async {
        if resolve(for: place) != nil { return }
        guard let rawBase = apiBaseURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawBase.isEmpty,
              var components = URLComponents(string: rawBase) else {
            return
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + Self.defaultPublicPlaceMatchPath
        var queryItems: [URLQueryItem] = []
        if let gid = cleanedID(place.googlePlaceId) {
            queryItems.append(URLQueryItem(name: "google_place_id", value: gid))
        }
        if let pid = cleanedID(place.providerPlaceId) {
            if place.locationProvider == .amap {
                queryItems.append(URLQueryItem(name: "amap_id", value: pid))
            } else if place.locationProvider == .appleMaps {
                queryItems.append(URLQueryItem(name: "apple_muid", value: pid))
            }
        }
        let trimmedName = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            queryItems.append(URLQueryItem(name: "name", value: trimmedName))
        }
        guard !queryItems.isEmpty else { return }
        components.queryItems = queryItems
        guard let url = components.url else { return }

        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  data.count <= 2_000_000,
                  let detail = try? JSONDecoder().decode(CanonicalPlaceDetailEnvelope.self, from: data) else {
                return
            }
            let combinedLinks = (detail.socialLinks ?? []) + (detail.place.socialLinks ?? [])
            ingest(places: [detail.place], links: combinedLinks, version: detail.packVersion ?? detail.place.packVersion)
        } catch {
            // Retain local cache offline without throwing.
        }
    }

    func resolve(for inkPlace: SaveInkPlace) -> ResolvedPlaceConsensus? {
        if let record = matchPlace(
            name: inkPlace.name,
            address: inkPlace.addressLine ?? inkPlace.street,
            latitude: inkPlace.shopLatitude,
            longitude: inkPlace.shopLongitude,
            googlePlaceId: nil,
            provider: nil,
            providerPlaceId: nil
        ) {
            return makeResolved(record)
        }
        return nil
    }

    func resolve(name: String, address: String? = nil, latitude: Double? = nil, longitude: Double? = nil, googlePlaceId: String? = nil) -> ResolvedPlaceConsensus? {
        guard let record = matchPlace(
            name: name,
            address: address,
            latitude: latitude,
            longitude: longitude,
            googlePlaceId: googlePlaceId,
            provider: nil,
            providerPlaceId: nil
        ) else {
            return nil
        }
        return makeResolved(record)
    }

    func resolvedPlace(bySavvyID savvyPlaceId: String) -> ResolvedPlaceConsensus? {
        guard let record = placesBySavvyID[savvyPlaceId] else { return nil }
        return makeResolved(record)
    }

    func allResolved(city: String? = nil, creatorHandle: String? = nil) -> [ResolvedPlaceConsensus] {
        let normalizedCity = city?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedCreator = creatorHandle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return places.compactMap { record in
            if let normalizedCity, !normalizedCity.isEmpty, record.city.lowercased() != normalizedCity {
                return nil
            }
            let resolved = makeResolved(record)
            if let normalizedCreator, !normalizedCreator.isEmpty {
                let hasCreator = resolved.verifiedSources.contains {
                    $0.creatorHandle.lowercased() == normalizedCreator
                        || ($0.creatorId?.lowercased() == normalizedCreator.replacingOccurrences(of: "@", with: ""))
                }
                if !hasCreator { return nil }
            }
            return resolved
        }
    }

    // MARK: - Internal Indexing & Matching

    private func makeResolved(_ record: CanonicalPlaceRecord) -> ResolvedPlaceConsensus {
        let sources = (linksByPlaceID[record.savvyPlaceId] ?? []).filter(\.isVerifiedUnbiased)
        return ResolvedPlaceConsensus(place: record, verifiedSources: sources)
    }

    private func rebuildIndices() {
        var googleMap: [String: CanonicalPlaceRecord] = [:]
        var amapMap: [String: CanonicalPlaceRecord] = [:]
        var appleMap: [String: CanonicalPlaceRecord] = [:]
        var nameMap: [String: [CanonicalPlaceRecord]] = [:]

        for place in places {
            if let gid = cleanedID(place.externalRefs.googlePlaceId) {
                googleMap[gid] = place
            }
            if let aid = cleanedID(place.externalRefs.amapId) {
                amapMap[aid] = place
            }
            if let muid = cleanedID(place.externalRefs.appleMuid) {
                appleMap[muid] = place
            }

            var candidateNames = [place.canonicalName]
            if let hant = place.localizedNames?.zhHant { candidateNames.append(hant) }
            if let hans = place.localizedNames?.zhHans { candidateNames.append(hans) }
            if let en = place.localizedNames?.en { candidateNames.append(en) }
            if let aliases = place.aliases { candidateNames.append(contentsOf: aliases) }

            var addedKeys = Set<String>()
            for rawName in candidateNames {
                let key = Self.normalizedMatchKey(rawName)
                guard !key.isEmpty, addedKeys.insert(key).inserted else { continue }
                nameMap[key, default: []].append(place)
            }
        }

        placesByGoogleID = googleMap
        placesByAmapID = amapMap
        placesByAppleMUID = appleMap
        placesByNormalizedName = nameMap
    }

    private func matchPlace(
        name: String,
        address: String?,
        latitude: Double?,
        longitude: Double?,
        googlePlaceId: String?,
        provider: String?,
        providerPlaceId: String?
    ) -> CanonicalPlaceRecord? {
        // 1. Exact external reference match
        if let gid = cleanedID(googlePlaceId), let hit = placesByGoogleID[gid] {
            return hit
        }
        if let pid = cleanedID(providerPlaceId) {
            if provider == "amap", let hit = placesByAmapID[pid] { return hit }
            if provider == "apple_maps", let hit = placesByAppleMUID[pid] { return hit }
            if let hit = placesBySavvyID[pid] ?? placesByGoogleID[pid] ?? placesByAmapID[pid] {
                return hit
            }
        }

        let targetNameKey = Self.normalizedMatchKey(name)
        guard !targetNameKey.isEmpty else { return nil }

        // 2. Exact normalized name match (disambiguated by coordinate distance when multiple)
        if let exactCandidates = placesByNormalizedName[targetNameKey], !exactCandidates.isEmpty {
            if let best = bestCandidate(exactCandidates, latitude: latitude, longitude: longitude, address: address) {
                return best
            }
        }

        // 3. Substring name match only when corroborated by close proximity (<= 450m)
        if let lat = latitude, let lng = longitude, lat.isFinite, lng.isFinite, (lat != 0 || lng != 0) {
            let nearby = places.filter { record in
                let dist = Self.metersDistance(lat1: lat, lng1: lng, lat2: record.canonicalWgs84.lat, lng2: record.canonicalWgs84.lng)
                let threshold: Double = (record.coordPrecision == "station_anchor" || record.coordPrecision == "city_centroid") ? 1800 : 450
                guard dist <= threshold else { return false }
                let recordKeys = ([record.canonicalName] + (record.aliases ?? []) + [record.localizedNames?.zhHant, record.localizedNames?.zhHans, record.localizedNames?.en].compactMap { $0 })
                    .map(Self.normalizedMatchKey)
                    .filter { $0.count >= 2 }
                return recordKeys.contains { key in
                    targetNameKey.contains(key) || key.contains(targetNameKey)
                }
            }
            if let best = bestCandidate(nearby, latitude: lat, longitude: lng, address: address) {
                return best
            }
        }

        return nil
    }

    private func bestCandidate(
        _ candidates: [CanonicalPlaceRecord],
        latitude: Double?,
        longitude: Double?,
        address: String?
    ) -> CanonicalPlaceRecord? {
        guard !candidates.isEmpty else { return nil }
        if candidates.count == 1 {
            let candidate = candidates[0]
            if let lat = latitude, let lng = longitude, lat.isFinite, lng.isFinite, (lat != 0 || lng != 0) {
                let dist = Self.metersDistance(lat1: lat, lng1: lng, lat2: candidate.canonicalWgs84.lat, lng2: candidate.canonicalWgs84.lng)
                // Allow city-centroid/station anchors within 15km, rooftop within 3km so same-brand other-city never collides.
                let maxMeters: Double = (candidate.coordPrecision == "station_anchor" || candidate.coordPrecision == "city_centroid") ? 15_000 : 3_000
                return dist <= maxMeters ? candidate : nil
            }
            return candidate
        }

        if let lat = latitude, let lng = longitude, lat.isFinite, lng.isFinite, (lat != 0 || lng != 0) {
            let sorted = candidates.sorted {
                Self.metersDistance(lat1: lat, lng1: lng, lat2: $0.canonicalWgs84.lat, lng2: $0.canonicalWgs84.lng)
                    < Self.metersDistance(lat1: lat, lng1: lng, lat2: $1.canonicalWgs84.lat, lng2: $1.canonicalWgs84.lng)
            }
            if let closest = sorted.first {
                let dist = Self.metersDistance(lat1: lat, lng1: lng, lat2: closest.canonicalWgs84.lat, lng2: closest.canonicalWgs84.lng)
                return dist <= 3_000 ? closest : nil
            }
        }

        if let address, !address.isEmpty {
            let addrKey = Self.normalizedMatchKey(address)
            if let match = candidates.first(where: {
                let candAddr = Self.normalizedMatchKey($0.address ?? $0.district ?? "")
                return !candAddr.isEmpty && (addrKey.contains(candAddr) || candAddr.contains(addrKey))
            }) {
                return match
            }
        }
        return candidates.first
    }

    private func cleanedID(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    static func normalizedMatchKey(_ raw: String) -> String {
        let stripped = raw.replacingOccurrences(of: #"[（(].*?[）)]"#, with: "", options: .regularExpression)
        let traditional = stripped.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? stripped
        let folded = traditional
            .precomposedStringWithCompatibilityMapping
            .lowercased()
            .replacingOccurrences(of: "臺", with: "台")
            .replacingOccurrences(of: "麵", with: "面")
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    static func metersDistance(lat1: Double, lng1: Double, lat2: Double, lng2: Double) -> Double {
        let loc1 = CLLocation(latitude: lat1, longitude: lng1)
        let loc2 = CLLocation(latitude: lat2, longitude: lng2)
        return loc1.distance(from: loc2)
    }

    // MARK: - Anonymized Trust Feedback (Zero PII)

    private static func feedbackKey(savvyPlaceId: String, signal: PlaceTrustFeedbackSignal) -> String {
        "\(savvyPlaceId)|\(signal.rawValue)"
    }

    func hasSubmittedFeedback(savvyPlaceId: String, signal: PlaceTrustFeedbackSignal) -> Bool {
        submittedFeedbackKeys.contains(Self.feedbackKey(savvyPlaceId: savvyPlaceId, signal: signal))
    }

    /// Records a 1-tap trust/reality signal locally (preventing duplicate taps & ensuring offline safety)
    /// and posts it anonymously to `POST /public/v0/places/:savvy_place_id/feedback` when backend is configured.
    @discardableResult
    func submitFeedback(
        savvyPlaceId: String,
        signal: PlaceTrustFeedbackSignal,
        surface: PlaceTrustFeedbackSurface,
        socialLinkId: String? = nil,
        reasonText: String? = nil
    ) async -> Bool {
        let key = Self.feedbackKey(savvyPlaceId: savvyPlaceId, signal: signal)
        guard !submittedFeedbackKeys.contains(key) else {
            return true
        }

        submittedFeedbackKeys.insert(key)
        // Bound persisted history cleanly so UserDefaults never grows unbounded.
        let capped = Array(submittedFeedbackKeys.prefix(500))
        feedbackDefaults.set(capped, forKey: Self.feedbackStorageKey)

        guard let rawBase = apiBaseURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawBase.isEmpty,
              let encodedPlaceID = savvyPlaceId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              var components = URLComponents(string: rawBase) else {
            return true
        }

        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = "\(basePath)/public/v0/places/\(encodedPlaceID)/feedback"
        guard let url = components.url else { return true }

        let trimmedReason = reasonText?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(160)
        let payload = PlaceTrustFeedbackPayload(
            signalType: signal.rawValue,
            socialLinkId: socialLinkId,
            clientSurface: surface.rawValue,
            reasonText: trimmedReason.flatMap { $0.isEmpty ? nil : String($0) }
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 6
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let body = try? JSONEncoder().encode(payload) else { return true }
        request.httpBody = body

        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               let decoded = try? JSONDecoder().decode(PlaceTrustFeedbackResponse.self, from: data) {
                return decoded.ok
            }
        } catch {
            // Gracefully keep local confirmation when offline or backend unreachable.
        }
        return true
    }
}

// MARK: - Trust Feedback Wire Contract (Zero PII, Zero notes key)

enum PlaceTrustFeedbackSignal: String, CaseIterable, Codable, Equatable, Identifiable {
    case helpfulConsensus = "helpful_consensus"
    case suspectedAdShill = "suspected_ad_shill"
    case placeClosed = "place_closed"
    case coordWrong = "coord_wrong"
    case foreignCardOk = "foreign_card_ok"
    case foreignCardFailed = "foreign_card_failed"
    case englishMenuOk = "english_menu_ok"

    var id: String { rawValue }

    func chipTitle(chinese: Bool) -> String {
        switch self {
        case .helpfulConsensus: return chinese ? "👍 有幫助" : "👍 Helpful"
        case .suspectedAdShill: return chinese ? "⚠️ 疑似業配" : "⚠️ Suspected ad"
        case .placeClosed: return chinese ? "❌ 已歇業" : "❌ Closed"
        case .coordWrong: return chinese ? "📍 定位有誤" : "📍 Wrong pin"
        case .foreignCardOk: return chinese ? "✅ 可刷外卡" : "✅ Foreign card OK"
        case .foreignCardFailed: return chinese ? "⚠️ 刷不了外卡" : "⚠️ Foreign card failed"
        case .englishMenuOk: return chinese ? "🌐 有英文菜單" : "🌐 English menu"
        }
    }
}

enum PlaceTrustFeedbackSurface: String, Codable, Equatable {
    case iosMap = "ios_map"
    case iosSaved = "ios_saved"
}

struct PlaceTrustFeedbackPayload: Encodable, Equatable {
    let signalType: String
    let socialLinkId: String?
    let clientSurface: String
    let reasonText: String?

    enum CodingKeys: String, CodingKey {
        case signalType = "signal_type"
        case socialLinkId = "social_link_id"
        case clientSurface = "client_surface"
        case reasonText = "reason_text"
    }
}

struct PlaceTrustFeedbackResponse: Decodable, Equatable {
    let ok: Bool
    let accepted: Bool
    let deduplicated: Bool
    let feedbackId: String
    let savvyPlaceId: String
    let signalType: String

    enum CodingKeys: String, CodingKey {
        case ok
        case accepted
        case deduplicated
        case feedbackId = "feedback_id"
        case savvyPlaceId = "savvy_place_id"
        case signalType = "signal_type"
    }
}
