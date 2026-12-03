#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import SwiftUI
import ImageIO
import CoreLocation
import Darwin

/// A read-only choice from existing business metadata, not a venue lookup or photo verifier.
enum LiveBusinessPhotoSource: Equatable {
    case available(URL)
    case bundled(LiveBundledBusinessPhoto)
    case missingMetadata
    case providerRestricted
    case unsupportedMetadata

    var hasPhoto: Bool {
        switch self {
        case .available, .bundled: true
        default: false
        }
    }

    static func resolve(_ place: Place) -> Self {
        let values = (place.businessPhotoUrls ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let bundled = LiveBundledBusinessPhoto.resolve(place)
        // An already verified, packaged branch photo does not depend on an
        // expiring remote URL and is shared by Saved and its map detail.
        if let bundled { return .bundled(bundled) }
        guard !values.isEmpty else { return .missingMetadata }
        let sourceImage = place.sourceImageUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
        var hasRestrictedPhoto = false
        for value in values {
            // `businessPhotoURLStrings` also appends sourceImageUrl, and source merging can
            // put that image in this array. A post/screenshot is not business-photo proof.
            guard let url = URL(string: value),
                  ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  let host = url.host, !host.isEmpty,
                  url.user == nil, url.password == nil else { continue }
            guard let safeURL = GooglePlacesPhotoSourceMarkMetrics.mapSafePhotoURL(url) else {
                hasRestrictedPhoto = true
                continue
            }
            guard value != sourceImage else { continue }
            return .available(safeURL)
        }
        return bundled.map(Self.bundled) ?? (hasRestrictedPhoto ? .providerRestricted : .unsupportedMetadata)
    }
}

/// Private Saved and saved-place detail presentation (non-map surfaces).
/// Map pins/callouts stay strictly on `LiveBusinessPhotoSource` (`mapSafePhotoURL`).
/// Non-map Saved cards and Place Detail may display verified Google Places photos
/// when paired with the compliant `GooglePlacesPhotoSourceMark` attribution strip.
enum LiveSavedPlaceCoverSource: Equatable {
    case business(LiveBusinessPhotoSource)
    case googleBusiness(URL)
    case savedSource(URL)
    case postPreview(LiveReviewedOriginal)
    case missing

    var url: URL? {
        switch self {
        case .business(.available(let url)), .googleBusiness(let url), .savedSource(let url): url
        case .business(.bundled(let photo)): photo.fileURL
        case .postPreview(let original): original.source.originalURL
        default: nil
        }
    }
    var requiresGoogleAttribution: Bool {
        if case .googleBusiness = self { return true }
        return false
    }
    var isSavedSource: Bool {
        if case .savedSource = self { return true }
        return false
    }
    var isPostPreview: Bool {
        if case .postPreview = self { return true }
        return false
    }
    static func resolve(
        _ place: Place,
        allowsGooglePhotos: Bool = GoogleMapsPlatformAvailability.isAllowed()
    ) -> Self {
        let business = LiveBusinessPhotoSource.resolve(place)
        if business.hasPhoto { return .business(business) }
        let sourceImage = place.sourceImageUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = sourceImage,
           let url = URL(string: value), url.scheme?.lowercased() == "https",
           let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
           let safeURL = GooglePlacesPhotoSourceMarkMetrics.mapSafePhotoURL(url) {
            return .savedSource(safeURL)
        }
        if allowsGooglePhotos {
            let values = (place.businessPhotoUrls ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            for value in values {
                guard value != sourceImage,
                      let url = URL(string: value),
                      url.scheme?.lowercased() == "https",
                      let host = url.host, !host.isEmpty,
                      url.user == nil, url.password == nil,
                      GooglePlacesPhotoSourceMarkMetrics.isGooglePhotoURL(url) else { continue }
                return .googleBusiness(url)
            }
        }
        return LiveReviewedOriginals.preview(in: LiveReviewedOriginals.matching(place)).map(Self.postPreview) ?? .missing
    }
}

/// Client for the authenticated Railway Place Photo Resolve + Proxy endpoints
/// (`POST /v0/places/photos/resolve` and `GET /v0/places/photo?ref=...&maxWidth=800`).
/// Enables reliable photo loading on clean Debug/TestFlight builds (no bundled Google key)
/// and in Mainland China (AMap storefront photos + Railway-proxied Google Places photos).
enum LiveRailwayPlacePhotoClient {
    struct ResolveRequest: Encodable {
        let name: String
        let address: String?
        let latitude: Double?
        let longitude: Double?
        let googlePlaceId: String?
        let providerPlaceId: String?
        let locationProvider: String?
    }

    struct ResolveResponse: Decodable, Equatable {
        let provider: String
        let url: String
        let requiresGoogleAttribution: Bool
        let attribution: String?
        let authorName: String?
    }

    private static let maximumImageBytes = 4 * 1_024 * 1_024
    private static let photoRefPattern = #"^places/[A-Za-z0-9_-]{1,200}/photos/[A-Za-z0-9_-]{1,400}$"#

    private static var defaultAPIBaseURL: String? {
        SAVEProductionConfig.URLConfigValue(for: ["SAVE_API_URL", "WANDERLY_API_URL"])
    }

    static func isSameAPIOrigin(_ url: URL, apiBaseURL: String?) -> Bool {
        guard let apiBaseURL,
              let base = URL(string: apiBaseURL),
              let baseScheme = base.scheme?.lowercased(),
              let baseHost = base.host?.lowercased(),
              let targetScheme = url.scheme?.lowercased(),
              let targetHost = url.host?.lowercased(),
              url.user == nil, url.password == nil else { return false }
        let basePort = base.port ?? (baseScheme == "https" ? 443 : 80)
        let targetPort = url.port ?? (targetScheme == "https" ? 443 : 80)
        return baseScheme == targetScheme && baseHost == targetHost && basePort == targetPort
    }

    static func isProxyPhotoURL(_ url: URL, apiBaseURL: String?) -> Bool {
        isSameAPIOrigin(url, apiBaseURL: apiBaseURL) && url.path == "/v0/places/photo"
    }

    static func extractGoogleV1PhotoRef(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "places.googleapis.com",
              url.user == nil, url.password == nil else { return nil }
        let path = url.path
        guard path.hasPrefix("/v1/"), path.hasSuffix("/media") else { return nil }
        let start = path.index(path.startIndex, offsetBy: 4)
        let end = path.index(path.endIndex, offsetBy: -6)
        guard start < end else { return nil }
        let ref = String(path[start..<end])
        guard ref.range(of: photoRefPattern, options: .regularExpression) != nil else { return nil }
        return ref
    }

    static func proxyPhotoURL(
        for googlePhotoURL: URL,
        apiBaseURL: String? = SAVEProductionConfig.URLConfigValue(for: ["SAVE_API_URL", "WANDERLY_API_URL"]),
        maxWidth: Int = 800
    ) -> URL? {
        guard let apiBaseURL,
              let ref = extractGoogleV1PhotoRef(from: googlePhotoURL),
              var components = URLComponents(string: apiBaseURL) else { return nil }
        let clampedWidth = min(1_200, max(200, maxWidth))
        components.path = "/v0/places/photo"
        components.queryItems = [
            URLQueryItem(name: "ref", value: ref),
            URLQueryItem(name: "maxWidth", value: String(clampedWidth))
        ]
        return components.url
    }

    static func validatedResolvedPhotoURL(_ raw: String, apiBaseURL: String?) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.user == nil, url.password == nil else { return nil }
        if isProxyPhotoURL(url, apiBaseURL: apiBaseURL) { return url }
        guard url.scheme?.lowercased() == "https",
              let rawHost = url.host?.lowercased(), !rawHost.isEmpty else { return nil }
        let host = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let labels = host.split(separator: ".")
        var ipv4 = in_addr()
        guard labels.count >= 2, !host.contains(":"), !host.contains("["),
              host.withCString({ inet_aton($0, &ipv4) }) == 0,
              !["localhost", "local", "internal", "lan", "home", "test", "invalid"]
                .contains(String(labels.last ?? "")) else { return nil }
        return url
    }

    static func buildResolveRequest(for place: Place) -> ResolveRequest? {
        let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let address = place.address.trimmingCharacters(in: .whitespacesAndNewlines)
        let lat = place.hasValidCoordinate ? place.latitude : nil
        let lon = place.hasValidCoordinate ? place.longitude : nil
        return ResolveRequest(
            name: name,
            address: address.isEmpty ? nil : address,
            latitude: lat,
            longitude: lon,
            googlePlaceId: place.googlePlaceId?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            providerPlaceId: place.providerPlaceId?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            locationProvider: place.locationProvider?.rawValue
        )
    }

    @MainActor
    static func resolve(for place: Place, apiBaseURL: String? = nil) async -> (url: URL, requiresGoogleAttribution: Bool)? {
#if targetEnvironment(simulator)
        if LivePlanningReviewFixture.isRequested { return nil }
#endif
        let base = apiBaseURL ?? defaultAPIBaseURL
        guard let base,
              let endpoint = URL(string: "\(base)/v0/places/photos/resolve"),
              let payload = buildResolveRequest(for: place),
              let body = try? JSONEncoder().encode(payload),
              let token = try? await PrivyAuthService.shared.accessToken(),
              !token.isEmpty else { return nil }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard !Task.isCancelled,
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let decoded = try? JSONDecoder().decode(ResolveResponse.self, from: data),
                  let resolvedURL = validatedResolvedPhotoURL(decoded.url, apiBaseURL: base) else {
                return nil
            }
            return (resolvedURL, decoded.requiresGoogleAttribution)
        } catch {
            return nil
        }
    }

    @MainActor
    private static let proxiedMemoryCache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 120
        cache.totalCostLimit = 36 * 1_024 * 1_024
        return cache
    }()

    @MainActor
    static func cachedProxiedImage(for url: URL) -> UIImage? {
        proxiedMemoryCache.object(forKey: url as NSURL)
    }

    @MainActor
    static func loadImage(from url: URL, apiBaseURL: String? = nil) async -> UIImage? {
        let base = apiBaseURL ?? defaultAPIBaseURL
        if isProxyPhotoURL(url, apiBaseURL: base) {
            if let hit = proxiedMemoryCache.object(forKey: url as NSURL) { return hit }
            guard let token = try? await PrivyAuthService.shared.accessToken(), !token.isEmpty else { return nil }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = 8
            request.cachePolicy = .returnCacheDataElseLoad
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("image/*", forHTTPHeaderField: "Accept")
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard !Task.isCancelled,
                      let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode),
                      data.count <= maximumImageBytes,
                      let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                      let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 960
                      ] as CFDictionary) else { return nil }
                let image = UIImage(cgImage: cgImage)
                proxiedMemoryCache.setObject(image, forKey: url as NSURL, cost: cgImage.bytesPerRow * cgImage.height)
                return image
            } catch {
                return nil
            }
        }
        return try? await CachedImageStore.shared.loadImage(for: url)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Asynchronous cover photo hydrator for saved places that lack pre-stored photo URLs.
/// Uses Railway `POST /v0/places/photos/resolve` first (supporting both AMap in China and
/// Railway-proxied Google Places globally without requiring a client Google key), falling back
/// to local `PlaceBusinessEnricher` and public social preview extraction.
@MainActor
final class LiveSavedPlacePhotoHydrator {
    static let shared = LiveSavedPlacePhotoHydrator()

    enum HydratedCover: Equatable {
        case source(LiveSavedPlaceCoverSource)
        case proxiedGoogle(URL)
        case socialImage(UIImage)
        case missing

        var hasVisual: Bool {
            switch self {
            case .source(let source): source != .missing
            case .proxiedGoogle, .socialImage: true
            case .missing: false
            }
        }
    }

    private final class CacheEntry: NSObject {
        let cover: HydratedCover
        let expiry: Date
        init(_ cover: HydratedCover, ttl: TimeInterval) {
            self.cover = cover
            self.expiry = Date().addingTimeInterval(ttl)
        }
    }

    private let cache = NSCache<NSString, CacheEntry>()
    private var inFlight: [UUID: Task<HydratedCover, Never>] = [:]
    private var active = 0
    private let maxConcurrent = 3

    init() {
        cache.countLimit = 200
    }

    func cachedCover(for placeID: UUID) -> HydratedCover? {
        guard let entry = cache.object(forKey: placeID.uuidString as NSString),
              entry.expiry > Date() else { return nil }
        return entry.cover
    }

    func hydrate(_ place: Place) async -> HydratedCover {
        let direct = LiveSavedPlaceCoverSource.resolve(place)
        if direct != .missing { return .source(direct) }
        if let hit = cachedCover(for: place.id) { return hit }
        if let existing = inFlight[place.id] { return await existing.value }

        let task = Task<HydratedCover, Never> { @MainActor in
            let deadline = Date().addingTimeInterval(15)
            while active >= maxConcurrent {
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return .missing }
                guard Date() < deadline else { return .missing }
            }
            guard !Task.isCancelled else { return .missing }
            active += 1
            defer { active -= 1 }

            if let railway = await LiveRailwayPlacePhotoClient.resolve(for: place) {
                let result: HydratedCover = railway.requiresGoogleAttribution
                    ? .proxiedGoogle(railway.url)
                    : .source(.business(.available(railway.url)))
                cache.setObject(CacheEntry(result, ttl: 1_800), forKey: place.id.uuidString as NSString)
                return result
            }

            if !Task.isCancelled, let enriched = await PlaceBusinessEnricher.enrich(place) {
                let resolved = LiveSavedPlaceCoverSource.resolve(enriched)
                if resolved != .missing {
                    let result = HydratedCover.source(resolved)
                    cache.setObject(CacheEntry(result, ttl: 1_800), forKey: place.id.uuidString as NSString)
                    return result
                }
            }

            if !Task.isCancelled,
               let rawSource = place.sourceUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
               let url = URL(string: rawSource),
               let parsed = LiveSourcePostURL.parse(url),
               let image = await LiveSocialPreviewStore.shared.image(for: parsed) {
                let result = HydratedCover.socialImage(image)
                cache.setObject(CacheEntry(result, ttl: 900), forKey: place.id.uuidString as NSString)
                return result
            }

            if !Task.isCancelled {
                cache.setObject(CacheEntry(.missing, ttl: 300), forKey: place.id.uuidString as NSString)
            }
            return .missing
        }
        inFlight[place.id] = task
        let value = await task.value
        inFlight[place.id] = nil
        return value
    }
}

@MainActor
private struct LiveAuthenticatedPhotoView: View {
    let url: URL
    let fallbackCategory: PlaceCategory
    let accessibilityLabelText: String
    @State private var image: UIImage?
    @State private var loadedURL: URL?

    var body: some View {
        Group {
            if let image, loadedURL == url {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .accessibilityLabel(accessibilityLabelText)
            } else {
                Image(systemName: fallbackCategory.iconName)
                    .font(.system(.title2, design: .rounded, weight: .medium))
                    .foregroundStyle(Color(hex: "6E6E73"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: "F2F2F5"))
                    .accessibilityLabel(accessibilityLabelText)
            }
        }
        .task(id: url) {
            if let cached = LiveRailwayPlacePhotoClient.cachedProxiedImage(for: url) {
                image = cached
                loadedURL = url
                return
            }
            let fetched = await LiveRailwayPlacePhotoClient.loadImage(from: url)
            guard !Task.isCancelled else { return }
            image = fetched
            loadedURL = url
        }
    }
}

@MainActor
struct LiveSavedPlaceCover: View {
    let place: Place
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var containerWidth: CGFloat = GooglePlacesPhotoSourceMarkMetrics.typicalContainerWidth
    @State private var hydrated: LiveSavedPlacePhotoHydrator.HydratedCover?

    private var directSource: LiveSavedPlaceCoverSource {
        LiveSavedPlaceCoverSource.resolve(place)
    }

    var body: some View {
        Group {
            if directSource != .missing {
                coverContent(for: directSource)
            } else if let hydrated {
                switch hydrated {
                case .source(let source):
                    coverContent(for: source)
                case .proxiedGoogle(let url):
                    attributedGooglePhoto(url: url, preferProxy: true)
                case .socialImage(let image):
                    Image(uiImage: image).resizable().scaledToFill()
                        .accessibilityLabel(language.localized(english: "Original post preview image", traditionalChinese: "原文預覽圖片"))
                case .missing:
                    LiveBusinessPhoto(place: place)
                }
            } else {
                LiveBusinessPhoto(place: place)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .readingGooglePhotoContainerWidth($containerWidth)
        .task(id: place.id) {
            if directSource != .missing {
                hydrated = nil
                return
            }
            if let cached = LiveSavedPlacePhotoHydrator.shared.cachedCover(for: place.id) {
                hydrated = cached
                return
            }
            hydrated = nil
            let result = await LiveSavedPlacePhotoHydrator.shared.hydrate(place)
            guard !Task.isCancelled else { return }
            hydrated = result
        }
    }

    @ViewBuilder
    private func attributedGooglePhoto(url: URL, preferProxy: Bool) -> some View {
        let canDisplay = GooglePlacesPhotoSourceMarkMetrics.canShowGooglePhoto(
            in: containerWidth,
            dynamicType: dynamicTypeSize
        )
        if canDisplay {
            let voiceOver = "\(language.localized(english: "Place photo", traditionalChinese: "地點照片")), \(GooglePlacesPhotoSourceMarkMetrics.voiceOverLabel(language: language.language))"
            let resolvedURL: URL = {
                if preferProxy { return url }
                if GooglePlacesService.shared.authorizedPhotoRequest(for: url) == nil,
                   let proxied = LiveRailwayPlacePhotoClient.proxyPhotoURL(for: url) {
                    return proxied
                }
                return url
            }()
            VStack(alignment: .leading, spacing: 0) {
                // Non-overlaid attribution strip directly above the photo (Google Maps ToS compliant).
                GooglePlacesPhotoSourceMark(style: .footer)
                    .padding(.horizontal, 8)
                    .padding(.trailing, 34)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white)
                if preferProxy || LiveRailwayPlacePhotoClient.isProxyPhotoURL(
                    resolvedURL,
                    apiBaseURL: SAVEProductionConfig.URLConfigValue(for: ["SAVE_API_URL", "WANDERLY_API_URL"])
                ) {
                    LiveAuthenticatedPhotoView(
                        url: resolvedURL,
                        fallbackCategory: place.category,
                        accessibilityLabelText: voiceOver
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                } else {
                    CachedAsyncImage(url: resolvedURL) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                                .accessibilityLabel(voiceOver)
                        } else if case .failure = phase,
                                  let proxied = LiveRailwayPlacePhotoClient.proxyPhotoURL(for: url) {
                            LiveAuthenticatedPhotoView(
                                url: proxied,
                                fallbackCategory: place.category,
                                accessibilityLabelText: voiceOver
                            )
                        } else {
                            neutralPlaceholder(
                                label: language.localized(english: "Loading photo", traditionalChinese: "照片載入中")
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                }
            }
        } else {
            neutralPlaceholder(
                label: language.localized(english: "Place category", traditionalChinese: "地點分類")
            )
        }
    }

    @ViewBuilder
    private func coverContent(for source: LiveSavedPlaceCoverSource) -> some View {
        switch source {
        case .postPreview:
            LiveSocialPostPhoto(originals: LiveReviewedOriginals.matching(place)) {
                LiveBusinessPhoto(place: place)
            }
        case .googleBusiness(let url):
            attributedGooglePhoto(url: url, preferProxy: false)
        case .savedSource(let url):
            CachedAsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFill()
                        .accessibilityLabel(language.localized(english: "Saved source image", traditionalChinese: "收藏來源圖片"))
                } else {
                    neutralPlaceholder(
                        label: language.localized(english: "Source image unavailable", traditionalChinese: "來源圖片暫時無法顯示")
                    )
                }
            }
        case .business(.available(let url)):
            CachedAsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFill()
                        .accessibilityLabel(language.localized(english: "Place photo", traditionalChinese: "地點照片"))
                } else {
                    neutralPlaceholder(
                        label: language.localized(english: "Photo unavailable", traditionalChinese: "照片暫時無法顯示")
                    )
                }
            }
        default:
            LiveBusinessPhoto(place: place)
        }
    }

    private func neutralPlaceholder(label: String) -> some View {
        Image(systemName: place.category.iconName)
            .font(.system(.title2, design: .rounded, weight: .medium))
            .foregroundStyle(Color(hex: "6E6E73"))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: "F3F3F6"))
            .accessibilityLabel(label)
    }
}

@MainActor
struct LiveSocialPostPhoto<Fallback: View>: View {
    let originals: [LiveReviewedOriginal]
    @ViewBuilder var fallback: () -> Fallback
    @State private var result: (id: String, image: UIImage)?
    @Environment(\.scenePhase) private var phase
    @Environment(\.appLanguageSettings) private var language
    var body: some View {
        TimelineView(.explicit(LiveReviewedOriginals.visibilityDates(originals))) { context in
            photo(at: context.date)
        }
    }
    private func photo(at now: Date) -> some View {
        let candidates = originals.filter { $0.isVisible(at: now) && LiveReviewedOriginals.preview(in: [$0]) != nil }
        let identity = candidates.map(\.id).joined(separator: "|")
        return Group {
            if let result, candidates.contains(where: { $0.id == result.id }), phase == .active {
                Image(uiImage: result.image).resizable().scaledToFill()
                    .accessibilityLabel(language.localized(english: "Original post preview image", traditionalChinese: "原文預覽圖片"))
                    .accessibilityIdentifier("live.post.preview." + result.id)
            } else { fallback() }
        }
        .accessibilityElement(children: .contain)
        .allowsHitTesting(false)
        .task(id: "\(identity):\(phase == .active)") {
            result = nil
            guard phase == .active else { return }
            let selected = await LiveSocialPreviewStore.shared.selection(for: candidates)
            guard !Task.isCancelled else { return }
            result = selected
        }
        .onDisappear { result = nil }
    }
}

/// Caller supplies the size and clipping shape (for example, a pin circle or library tile).
/// This component never enriches, persists or shares the Place or its private images.
@MainActor
struct LiveBusinessPhoto: View {
    let place: Place
    @Environment(\.appLanguageSettings) private var language

    init(place: Place) { self.place = place }

    var body: some View {
        Group {
            switch LiveBusinessPhotoSource.resolve(place) {
            case .available(let url):
                CachedAsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                            .accessibilityLabel(copy("Place photo", "地點照片"))
                    case .failure:
                        fallback(copy("Photo could not load", "照片暫時無法載入"))
                    case .empty:
                        fallback(copy("Loading photo", "照片載入中"))
                    @unknown default:
                        fallback(copy("Photo unavailable", "照片暫時無法顯示"))
                    }
                }
            case .bundled(let photo):
                if let image = LiveBundledPhotoImage.image(photo) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .accessibilityLabel(photo.alt)
                } else {
                    fallback(copy("Photo could not load", "照片暫時無法載入"))
                }
            case .missingMetadata:
                fallback(copy("Business photo unavailable", "暫無店家照片"))
            case .providerRestricted:
                fallback(copy("This photo source is unavailable on this map", "此地圖無法顯示這個來源的照片"))
            case .unsupportedMetadata:
                fallback(copy("No supported business photo", "尚無適用的商家照片"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "F3F3F6"))
    }

    private func fallback(_ status: String) -> some View {
        Image(systemName: place.category.iconName)
            .font(.system(.title2, design: .rounded, weight: .medium))
            .foregroundStyle(Color(hex: "6E6E73"))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(copy("Place category", "地點分類"))
            .accessibilityValue(status)
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }
}
/// Public, licensed Pocket City thumbnails. Never uses imported post screenshots or
/// guesses by brand name. Existing records can match a reviewed street address only
/// when the name and WGS84 coordinate also agree; ambiguous branches stay without a photo.
struct LiveBundledBusinessPhoto: Decodable, Equatable {
    let id: String
    let name: String
    let point: [Double]
    let file: String
    let alt: String
    let credit: String
    let commonsFile: String
    let width: Int
    let height: Int
    let streetAddress: String

    var aspectRatio: CGFloat { CGFloat(width) / CGFloat(height) }
    var original: URL? {
        var url = URLComponents(string: "https://commons.wikimedia.org")!
        url.path = "/wiki/File:" + commonsFile
        return url.url
    }
    var fileURL: URL? {
        guard file.range(of: #"^[A-Za-z0-9_-]+\.jpg$"#, options: .regularExpression) != nil else { return nil }
        return Bundle.main.url(forResource: file, withExtension: nil, subdirectory: "PocketCity/assets/place-photos")
    }
    static let catalog: [Self] = {
        guard let url = Bundle.main.url(forResource: "place-photo-data", withExtension: "js", subdirectory: "PocketCity"),
              let module = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return decode(module)
    }()
    static func decode(_ module: String) -> [Self] {
        let text = module.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("export default "), text.hasSuffix(";") else { return [] }
        let json = String(text.dropFirst("export default ".count).dropLast())
        guard let rows = try? JSONDecoder().decode([Self].self, from: Data(json.utf8)),
              Set(rows.map(\.id)).count == rows.count else { return [] }
        return rows.filter { $0.point.count == 2 && $0.point.allSatisfy(\.isFinite)
            && (-180...180).contains($0.point[0]) && (-90...90).contains($0.point[1])
            && (1...20000).contains($0.width) && (1...20000).contains($0.height)
            && !$0.credit.isEmpty && !$0.commonsFile.isEmpty }
    }
    static func resolve(_ place: Place) -> Self? {
        match(place, in: catalog).flatMap { $0.fileURL == nil ? nil : $0 }
    }
    static func match(_ place: Place, in rows: [Self]) -> Self? {
        guard place.hasWGS84Coordinate else { return nil }
        let providerID = place.providerPlaceId ?? ""
        let canonical = providerID.replacingOccurrences(of: #"^osm-(node|way|relation)-(\d+)$"#,
                                                        with: "poi/$1/$2", options: .regularExpression)
        let hasAtlasID = canonical.hasPrefix("poi/")
        let matches = rows.filter { photo in
            guard photo.point.count == 2 else { return false }
            let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
            let distance = location.distance(from: CLLocation(latitude: photo.point[1], longitude: photo.point[0]))
            if hasAtlasID { return photo.id == canonical && distance <= 60 }
            return distance <= 35 && normalized(place.name) == normalized(photo.name)
                && !photo.streetAddress.isEmpty
                && normalized(place.address).hasSuffix(normalized(photo.streetAddress))
        }
        return matches.count == 1 ? matches[0] : nil
    }
    private static func normalized(_ text: String) -> String {
        // Fold both spellings to the same script; Hans→Hant cannot infer 麵 from 面 reliably.
        let canonical = text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
        return canonical.folding(options: [.widthInsensitive, .caseInsensitive], locale: Locale(identifier: "zh_TW"))
            .replacingOccurrences(of: "臺", with: "台")
            .components(separatedBy: .whitespacesAndNewlines).joined()
    }
}

@MainActor
private enum LiveBundledPhotoImage {
    static let cache = NSCache<NSURL, UIImage>()
    static func image(_ photo: LiveBundledBusinessPhoto) -> UIImage? {
        guard let url = photo.fileURL else { return nil }
        if let image = cache.object(forKey: url as NSURL) { return image }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 640
              ] as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cgImage)
        cache.totalCostLimit = 12 * 1024 * 1024
        cache.setObject(image, forKey: url as NSURL, cost: cgImage.bytesPerRow * cgImage.height)
        return image
    }
}
#endif
