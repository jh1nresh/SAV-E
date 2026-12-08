import CoreLocation
import Foundation
import MapKit

// MARK: - Models

enum StarterBundleSource: String, Codable, Equatable, Sendable {
    case savvyConsensus = "savvy_consensus"
    case localFavorites = "local_favorites"
    case appleMapsNearby = "apple_maps_nearby"

    func badgeTitle(language: AppLanguage) -> String {
        switch self {
        case .savvyConsensus:
            return language.localized(
                english: "Savvy Zero-Ad Picks",
                traditionalChinese: "Savvy 無業配精選",
                simplifiedChinese: "Savvy 无广精选",
                japanese: "Savvy PRなし厳選",
                korean: "Savvy 광고 없는 추천"
            )
        case .localFavorites:
            return language.localized(
                english: "Local Starter Picks",
                traditionalChinese: "在地精選入門包",
                simplifiedChinese: "本地精选入门包",
                japanese: "ローカル厳選スターター",
                korean: "로컬 추천 스타터"
            )
        case .appleMapsNearby:
            return language.localized(
                english: "Nearby Local Spots",
                traditionalChinese: "附近在地好店",
                simplifiedChinese: "附近本地好店",
                japanese: "近くのローカルスポット",
                korean: "주변 로컬 스팟"
            )
        }
    }

    var isZeroAdConsensus: Bool {
        self == .savvyConsensus
    }
}

struct StarterBundlePlace: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let savvyPlaceID: String?
    let googlePlaceID: String?
    let name: String
    let address: String
    let city: String
    let category: String
    let latitude: Double
    let longitude: Double
    let summary: String?
    let rating: Double?
    let reviewCount: Int?
    let sourceURL: String?
    let isZeroAdConsensus: Bool

    var placeCategory: PlaceCategory {
        PlaceCategory.fromClipSnapshot(StarterBundleFilter.normalizeCategory(category))
    }

    func toMapCandidate() -> SaveMapCandidate {
        let trimmedSummary = summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        var evidence: [String] = []
        if let trimmedSummary, !trimmedSummary.isEmpty {
            evidence.append(trimmedSummary)
        } else {
            evidence.append(isZeroAdConsensus ? "Savvy zero-ad starter pick" : "Local starter bundle pick")
        }

        return SaveMapCandidate(
            id: id,
            title: name,
            subtitle: address.isEmpty ? city : address,
            latitude: latitude,
            longitude: longitude,
            category: placeCategory,
            rating: rating,
            reviewCount: reviewCount,
            sourceURL: (trimmedURL?.isEmpty == false) ? trimmedURL : nil,
            sourcePlatform: .other,
            evidence: evidence
        )
    }
}

struct StarterBundle: Equatable, Sendable {
    let cityLabel: String
    let source: StarterBundleSource
    let places: [StarterBundlePlace]
}

struct StarterBundleCityPreset: Identifiable, Equatable, Sendable {
    let id: String
    let englishName: String
    let chineseName: String
    let simplifiedChineseName: String
    let japaneseName: String
    let koreanName: String
    let queryCity: String
    let latitude: Double
    let longitude: Double

    func label(language: AppLanguage) -> String {
        language.localized(
            english: englishName,
            traditionalChinese: chineseName,
            simplifiedChinese: simplifiedChineseName,
            japanese: japaneseName,
            korean: koreanName
        )
    }

    static let defaults: [StarterBundleCityPreset] = [
        StarterBundleCityPreset(
            id: "austin",
            englishName: "Austin",
            chineseName: "奧斯汀",
            simplifiedChineseName: "奥斯汀",
            japaneseName: "オースティン",
            koreanName: "오스틴",
            queryCity: "Austin, TX",
            latitude: 30.2672,
            longitude: -97.7431
        ),
        StarterBundleCityPreset(
            id: "taipei",
            englishName: "Taipei",
            chineseName: "台北",
            simplifiedChineseName: "台北",
            japaneseName: "台北",
            koreanName: "타이베이",
            queryCity: "Taipei",
            latitude: 25.0394,
            longitude: 121.5482
        ),
        StarterBundleCityPreset(
            id: "tokyo",
            englishName: "Tokyo",
            chineseName: "東京",
            simplifiedChineseName: "东京",
            japaneseName: "東京",
            koreanName: "도쿄",
            queryCity: "Tokyo",
            latitude: 35.6762,
            longitude: 139.6503
        ),
        StarterBundleCityPreset(
            id: "nyc",
            englishName: "New York",
            chineseName: "紐約",
            simplifiedChineseName: "纽约",
            japaneseName: "ニューヨーク",
            koreanName: "뉴욕",
            queryCity: "New York, NY",
            latitude: 40.7128,
            longitude: -74.0060
        ),
        StarterBundleCityPreset(
            id: "shanghai",
            englishName: "Shanghai",
            chineseName: "上海",
            simplifiedChineseName: "上海",
            japaneseName: "上海",
            koreanName: "상하이",
            queryCity: "Shanghai",
            latitude: 31.2304,
            longitude: 121.4737
        ),
    ]
}

// MARK: - Pure Filtering & Diversity Invariants

nonisolated enum StarterBundleFilter {
    private static let excludedChainTokens: [String] = [
        "starbucks",
        "mcdonald's",
        "mcdonalds",
        "subway",
        "dunkin'",
        "dunkin donuts",
        "wendy's",
        "wendys",
        "taco bell",
        "burger king",
        "kfc",
        "kentucky fried chicken",
        "domino's",
        "dominos",
        "pizza hut",
        "7-eleven",
        "7 eleven",
        "chipotle",
        "chick-fil-a",
        "panera bread",
        "panda express",
        "popeyes",
        "jack in the box",
        "carl's jr",
        "sonic drive-in",
        "little caesars",
        "papa john's",
        "arby's",
        "whataburger",
        "denny's",
        "ihop",
        "applebee's",
        "chili's",
        "olive garden",
        "cheesecake factory",
        "familymart",
        "lawson",
        "luckin coffee",
        "星巴克",
        "麥當勞",
        "麦当劳",
        "肯德基",
        "瑞幸咖啡",
    ]

    static func isUsableCoordinate(latitude: Double, longitude: Double) -> Bool {
        latitude.isFinite
            && longitude.isFinite
            && (-90.0...90.0).contains(latitude)
            && (-180.0...180.0).contains(longitude)
            && !(abs(latitude) < 0.0001 && abs(longitude) < 0.0001)
    }

    static func isExcludedChain(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let folded = trimmed.lowercased()
        for token in excludedChainTokens {
            if token.unicodeScalars.allSatisfy({ $0.isASCII }) {
                if matchesWordBoundary(folded, token: token) {
                    return true
                }
            } else if folded.contains(token) {
                return true
            }
        }
        return false
    }

    private static func matchesWordBoundary(_ haystack: String, token: String) -> Bool {
        var searchStart = haystack.startIndex
        while let range = haystack.range(of: token, range: searchStart..<haystack.endIndex) {
            let beforeOK: Bool
            if range.lowerBound == haystack.startIndex {
                beforeOK = true
            } else {
                let prev = haystack[haystack.index(before: range.lowerBound)]
                beforeOK = !prev.isLetter && !prev.isNumber
            }
            let afterOK: Bool
            if range.upperBound == haystack.endIndex {
                afterOK = true
            } else {
                let next = haystack[range.upperBound]
                afterOK = !next.isLetter && !next.isNumber
            }
            if beforeOK && afterOK { return true }
            searchStart = range.upperBound
        }
        return false
    }

    static func normalizeCategory(_ raw: String?) -> String {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.isEmpty { return "food" }
        let tokens = Set(
            value
                .split { !$0.isLetter && !$0.isNumber }
                .map(String.init)
        )
        if value.contains("cafe") || value.contains("coffee") || value.contains("espresso") || value.contains("tea") || value.contains("bakery") {
            return "cafe"
        }
        if value.contains("dessert") || value.contains("pastry") || value.contains("ice") {
            return "dessert"
        }
        // Check barbecue/restaurant/sushi/salad before bar so compound food types never match "bar".
        if value.contains("barbecue")
            || value.contains("bbq")
            || value.contains("restaurant")
            || value.contains("food")
            || value.contains("bistro")
            || value.contains("diner")
            || value.contains("ramen")
            || value.contains("sushi")
            || value.contains("salad")
            || value.contains("taco")
            || value.contains("pizza")
            || value.contains("steak")
            || value.contains("brunch")
            || value.contains("noodle")
        {
            return "food"
        }
        if tokens.contains("bar")
            || tokens.contains("pub")
            || value.contains("cocktail")
            || value.contains("brewery")
            || value.contains("winery")
            || value.contains("nightlife")
        {
            return "bar"
        }
        if value.contains("attraction") || value.contains("museum") || value.contains("park") || value.contains("gallery") {
            return "attraction"
        }
        if value.contains("shop") || value.contains("market") || value.contains("book") {
            return "shopping"
        }
        if value.contains("hotel") || value.contains("lodging") {
            return "hotel"
        }
        return "food"
    }

    /// Deduplicates by normalized name, removes invalid coordinates and chain stores,
    /// and interleaves categories so starter packs offer a balanced mix.
    static func selectDiverse(_ candidates: [StarterBundlePlace], limit: Int) -> [StarterBundlePlace] {
        let clampedLimit = max(1, min(limit, 10))
        var seenNames: Set<String> = []
        var categoryOrder: [String] = []
        var buckets: [String: [StarterBundlePlace]] = [:]

        for item in candidates {
            guard isUsableCoordinate(latitude: item.latitude, longitude: item.longitude) else { continue }
            let cleanName = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty, !isExcludedChain(cleanName) else { continue }
            let nameKey = cleanName
                .lowercased()
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            guard seenNames.insert(nameKey).inserted else { continue }

            let category = normalizeCategory(item.category)
            if buckets[category] == nil {
                categoryOrder.append(category)
            }
            buckets[category, default: []].append(item)
        }

        var selected: [StarterBundlePlace] = []
        selected.reserveCapacity(min(clampedLimit, seenNames.count))
        var round = 0
        while selected.count < clampedLimit {
            var addedAny = false
            for category in categoryOrder {
                guard let bucket = buckets[category], round < bucket.count else { continue }
                selected.append(bucket[round])
                addedAny = true
                if selected.count >= clampedLimit { break }
            }
            if !addedAny { break }
            round += 1
        }
        return selected
    }
}

// MARK: - One-Shot City Locator

enum StarterLocationError: Equatable, Error {
    case permissionDenied
    case unavailable
    case cityNotFound
}

struct ResolvedCityLocation: Equatable, Sendable {
    let cityLabel: String
    let latitude: Double
    let longitude: Double
}

@MainActor
final class StarterBundleCityLocator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<Result<CLLocationCoordinate2D, StarterLocationError>, Never>?
    private var timeoutTask: Task<Void, Never>?

    var isAuthorized: Bool {
        manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
    }

    func resolveCurrentCity() async -> Result<ResolvedCityLocation, StarterLocationError> {
        let coordResult = await requestCurrentCoordinate()
        switch coordResult {
        case .failure(let error):
            return .failure(error)
        case .success(let coordinate):
            let cityLabel = await reverseGeocodeCity(coordinate: coordinate) ?? "Nearby"
            return .success(
                ResolvedCityLocation(
                    cityLabel: cityLabel,
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude
                )
            )
        }
    }

    func resolveCityQuery(_ query: String) async -> Result<ResolvedCityLocation, StarterLocationError> {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.cityNotFound) }
        let geocoder = CLGeocoder()
        do {
            let placemarks = try await geocoder.geocodeAddressString(trimmed)
            guard let first = placemarks.first,
                  let location = first.location,
                  StarterBundleFilter.isUsableCoordinate(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude
                  ) else {
                return .failure(.cityNotFound)
            }
            let label = Self.formatPlacemarkCity(first) ?? trimmed
            return .success(
                ResolvedCityLocation(
                    cityLabel: label,
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude
                )
            )
        } catch {
            return .failure(.cityNotFound)
        }
    }

    private func requestCurrentCoordinate() async -> Result<CLLocationCoordinate2D, StarterLocationError> {
        await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                if Task.isCancelled {
                    cont.resume(returning: .failure(.unavailable))
                    return
                }
                if continuation != nil {
                    finish(.failure(.unavailable))
                }
                continuation = cont
                manager.delegate = self
                manager.desiredAccuracy = kCLLocationAccuracyKilometer

                timeoutTask?.cancel()
                timeoutTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(8))
                    self?.finish(.failure(.unavailable))
                }

                switch manager.authorizationStatus {
                case .notDetermined:
                    manager.requestWhenInUseAuthorization()
                case .denied, .restricted:
                    finish(.failure(.permissionDenied))
                case .authorizedWhenInUse, .authorizedAlways:
                    manager.requestLocation()
                @unknown default:
                    finish(.failure(.unavailable))
                }
            }
        } onCancel: { [weak self] in
            Task { @MainActor [weak self] in
                self?.finish(.failure(.unavailable))
            }
        }
    }

    private func reverseGeocodeCity(coordinate: CLLocationCoordinate2D) async -> String? {
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let placemark = try? await geocoder.reverseGeocodeLocation(location).first else {
            return nil
        }
        return Self.formatPlacemarkCity(placemark)
    }

    private static func formatPlacemarkCity(_ placemark: CLPlacemark) -> String? {
        let locality = placemark.locality?.trimmingCharacters(in: .whitespacesAndNewlines)
        let admin = placemark.administrativeArea?.trimmingCharacters(in: .whitespacesAndNewlines)
        let country = placemark.country?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let locality, !locality.isEmpty {
            if let admin, !admin.isEmpty, admin.count <= 4, admin.lowercased() != locality.lowercased() {
                return "\(locality), \(admin)"
            }
            return locality
        }
        if let admin, !admin.isEmpty { return admin }
        if let country, !country.isEmpty { return country }
        return nil
    }

    private func finish(_ result: Result<CLLocationCoordinate2D, StarterLocationError>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(returning: result)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard continuation != nil else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                self.manager.requestLocation()
            case .denied, .restricted:
                finish(.failure(.permissionDenied))
            case .notDetermined:
                break
            @unknown default:
                finish(.failure(.unavailable))
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coord = locations.last?.coordinate
        Task { @MainActor in
            guard let coord,
                  StarterBundleFilter.isUsableCoordinate(latitude: coord.latitude, longitude: coord.longitude) else {
                finish(.failure(.unavailable))
                return
            }
            finish(.success(coord))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            finish(.failure(.unavailable))
        }
    }
}

// MARK: - 2-Tier Starter Bundle Service (Backend + On-Device Apple MapKit Fallback)

@MainActor
final class SavvyStarterBundleService {
    static let shared = SavvyStarterBundleService()

    static let backendStarterPackPath = "/public/v0/starter-pack"

    private let apiBaseURL: String?
    private let session: URLSession
    private var bundleCache: [String: StarterBundle] = [:]
    private var bundleCacheOrder: [String] = []
    private static let maxCachedCities = 24

    init(
        apiBaseURL: String? = SAVEProductionConfig.URLConfigValue(for: ["SAVE_API_URL", "WANDERLY_API_URL"]),
        session: URLSession = .shared
    ) {
        self.apiBaseURL = apiBaseURL
        self.session = session
    }

    static func cacheKey(city: String, latitude: Double?, longitude: Double?, limit: Int) -> String {
        let slug = city
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        if let latitude, let longitude,
           StarterBundleFilter.isUsableCoordinate(latitude: latitude, longitude: longitude) {
            let latBucket = String(format: "%.1f", (latitude * 5).rounded() / 5)
            let lngBucket = String(format: "%.1f", (longitude * 5).rounded() / 5)
            return "\(slug)@\(latBucket),\(lngBucket):l\(limit)"
        }
        return "\(slug):l\(limit)"
    }

    /// Resolves a location-aware Starter Bundle via 2 tiers with in-memory city caching:
    /// 1. Backend cached `GET /public/v0/starter-pack` (serves Savvy zero-ad canonical consensus for covered cities,
    ///    or cached Google Places local favorites for any other city such as Austin)
    /// 2. Parallel on-device Apple MapKit `MKLocalSearch` fallback (works in any city even offline or pre-deploy)
    func fetchStarterBundle(
        city: String,
        latitude: Double?,
        longitude: Double?,
        limit: Int = 6,
        language: AppLanguage = .english
    ) async -> StarterBundle {
        let clampedLimit = max(3, min(limit, 10))
        let trimmedCity = city.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayCity = trimmedCity.isEmpty ? "Nearby" : String(trimmedCity.prefix(80))
        let key = Self.cacheKey(city: displayCity, latitude: latitude, longitude: longitude, limit: clampedLimit)

        if let cached = bundleCache[key] {
            return cached
        }

        // Tier 1: Backend `/public/v0/starter-pack` (canonical consensus + cached Google local favorites)
        if let remote = await fetchRemoteStarterPack(
            city: displayCity,
            latitude: latitude,
            longitude: longitude,
            limit: clampedLimit
        ), !remote.places.isEmpty {
            storeInCache(key: key, bundle: remote)
            return remote
        }

        // Tier 2: Parallel on-device Apple MapKit search around the user's coordinate/city
        if let lat = latitude, let lng = longitude,
           StarterBundleFilter.isUsableCoordinate(latitude: lat, longitude: lng) {
            let mapKitPlaces = await searchAppleMapKitStarterPlaces(
                city: displayCity,
                latitude: lat,
                longitude: lng,
                limit: clampedLimit
            )
            let diverse = StarterBundleFilter.selectDiverse(mapKitPlaces, limit: clampedLimit)
            if !diverse.isEmpty {
                let result = StarterBundle(
                    cityLabel: displayCity,
                    source: .appleMapsNearby,
                    places: diverse
                )
                storeInCache(key: key, bundle: result)
                return result
            }
        }

        return StarterBundle(cityLabel: displayCity, source: .localFavorites, places: [])
    }

    private func storeInCache(key: String, bundle: StarterBundle) {
        guard !bundle.places.isEmpty else { return }
        if bundleCache[key] == nil, bundleCacheOrder.count >= Self.maxCachedCities,
           let oldest = bundleCacheOrder.first {
            bundleCacheOrder.removeFirst()
            bundleCache.removeValue(forKey: oldest)
        }
        bundleCache[key] = bundle
        bundleCacheOrder.removeAll { $0 == key }
        bundleCacheOrder.append(key)
    }

    private struct RemoteStarterPackResponse: Decodable {
        let city: String
        let source: String
        let places: [RemoteStarterPackPlace]
    }

    private struct RemoteStarterPackPlace: Decodable {
        let id: String
        let savvyPlaceId: String?
        let googlePlaceId: String?
        let name: String
        let address: String
        let city: String
        let category: String
        let latitude: Double
        let longitude: Double
        let summary: String?
        let rating: Double?
        let reviewCount: Int?
        let sourceUrl: String?
        let isZeroAdConsensus: Bool

        enum CodingKeys: String, CodingKey {
            case id
            case savvyPlaceId = "savvy_place_id"
            case googlePlaceId = "google_place_id"
            case name
            case address
            case city
            case category
            case latitude
            case longitude
            case summary
            case rating
            case reviewCount = "review_count"
            case sourceUrl = "source_url"
            case isZeroAdConsensus = "is_zero_ad_consensus"
        }
    }

    private func fetchRemoteStarterPack(
        city: String,
        latitude: Double?,
        longitude: Double?,
        limit: Int
    ) async -> StarterBundle? {
        guard let rawBase = apiBaseURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawBase.isEmpty else {
            return nil
        }
        let normalizedBase = rawBase.hasSuffix("/") ? String(rawBase.dropLast()) : rawBase
        guard var components = URLComponents(string: normalizedBase + Self.backendStarterPackPath) else {
            return nil
        }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "city", value: city),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        if let latitude, let longitude,
           StarterBundleFilter.isUsableCoordinate(latitude: latitude, longitude: longitude) {
            items.append(URLQueryItem(name: "lat", value: String(format: "%.5f", latitude)))
            items.append(URLQueryItem(name: "lng", value: String(format: "%.5f", longitude)))
        }
        components.queryItems = items
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(RemoteStarterPackResponse.self, from: data) else {
            return nil
        }

        let mapped = decoded.places.map { item in
            StarterBundlePlace(
                id: item.id,
                savvyPlaceID: item.savvyPlaceId,
                googlePlaceID: item.googlePlaceId,
                name: item.name,
                address: item.address,
                city: item.city,
                category: StarterBundleFilter.normalizeCategory(item.category),
                latitude: item.latitude,
                longitude: item.longitude,
                summary: item.summary,
                rating: item.rating,
                reviewCount: item.reviewCount,
                sourceURL: item.sourceUrl,
                isZeroAdConsensus: item.isZeroAdConsensus
            )
        }
        let diverse = StarterBundleFilter.selectDiverse(mapped, limit: limit)
        let source: StarterBundleSource = decoded.source == StarterBundleSource.savvyConsensus.rawValue
            ? .savvyConsensus
            : .localFavorites
        return StarterBundle(
            cityLabel: decoded.city.isEmpty ? city : decoded.city,
            source: source,
            places: diverse
        )
    }

    private func searchAppleMapKitStarterPlaces(
        city: String,
        latitude: Double,
        longitude: Double,
        limit: Int
    ) async -> [StarterBundlePlace] {
        let center = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let region = MKCoordinateRegion(
            center: center,
            latitudinalMeters: 16_000,
            longitudinalMeters: 16_000
        )

        let queries: [(index: Int, query: String, fallbackCategory: String)] = [
            (0, "local restaurant", "food"),
            (1, "specialty coffee", "cafe"),
            (2, "bakery dessert", "dessert"),
        ]

        // Run all 3 MapKit category queries concurrently (~3x lower cold-start latency).
        let batches: [(Int, [StarterBundlePlace])] = await withTaskGroup(of: (Int, [StarterBundlePlace]).self) { group in
            for entry in queries {
                group.addTask {
                    let request = MKLocalSearch.Request()
                    request.naturalLanguageQuery = entry.query
                    request.region = region
                    request.resultTypes = .pointOfInterest

                    guard let response = try? await MKLocalSearch(request: request).start() else {
                        return (entry.index, [])
                    }
                    var items: [StarterBundlePlace] = []
                    for item in response.mapItems.prefix(8) {
                        guard let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !name.isEmpty else { continue }
                        let coord = item.placemark.coordinate
                        guard StarterBundleFilter.isUsableCoordinate(latitude: coord.latitude, longitude: coord.longitude) else {
                            continue
                        }
                        let addressParts = [
                            item.placemark.subThoroughfare,
                            item.placemark.thoroughfare,
                            item.placemark.locality,
                        ]
                        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                        let address = addressParts.isEmpty ? city : addressParts.joined(separator: " ")
                        let category = Self.mapKitCategory(item.pointOfInterestCategory, fallback: entry.fallbackCategory)
                        let slug = "\(name.lowercased())@\(String(format: "%.4f", coord.latitude)),\(String(format: "%.4f", coord.longitude))"
                        items.append(
                            StarterBundlePlace(
                                id: "apple:\(slug)",
                                savvyPlaceID: nil,
                                googlePlaceID: nil,
                                name: name,
                                address: address,
                                city: city,
                                category: category,
                                latitude: coord.latitude,
                                longitude: coord.longitude,
                                summary: nil,
                                rating: nil,
                                reviewCount: nil,
                                sourceURL: item.url?.absoluteString,
                                isZeroAdConsensus: false
                            )
                        )
                    }
                    return (entry.index, items)
                }
            }
            var gathered: [(Int, [StarterBundlePlace])] = []
            for await batch in group {
                gathered.append(batch)
            }
            return gathered
        }

        // Preserve deterministic query order (restaurant -> coffee -> dessert) before diversity selection.
        let collected = batches
            .sorted { $0.0 < $1.0 }
            .flatMap(\.1)
        return StarterBundleFilter.selectDiverse(collected, limit: limit)
    }

    private nonisolated static func mapKitCategory(
        _ category: MKPointOfInterestCategory?,
        fallback: String
    ) -> String {
        guard let category else { return fallback }
        switch category {
        case .cafe, .bakery:
            return "cafe"
        case .brewery, .nightlife, .winery:
            return "bar"
        case .museum, .park, .nationalPark:
            return "attraction"
        case .hotel:
            return "hotel"
        case .store:
            return "shopping"
        case .restaurant, .foodMarket:
            return "food"
        default:
            return fallback
        }
    }
}
