import CoreLocation
import Foundation

nonisolated private func trimmedNonEmpty(_ raw: String?) -> String? {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
        return nil
    }
    return trimmed
}

nonisolated private func trimmedNonEmpty(_ items: [String]?) -> [String] {
    (items ?? []).compactMap(trimmedNonEmpty)
}

// MARK: - Canonical Social Pack & Place Models

/// Top-level canonical social-to-place pack matching `studio/schemas/canonical_place.schema.json`
/// and `studio/schemas/place_social_link.schema.json`.
nonisolated struct CanonicalSocialPack: Codable, Equatable, Sendable {
    let schemaVersion: String
    let packVersion: String
    let generatedAt: String
    let policy: CanonicalPackPolicy?
    let creators: [CanonicalCreatorSummary]?
    let places: [CanonicalPlaceRecord]
    let socialLinks: [PlaceSocialSource]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case packVersion = "pack_version"
        case generatedAt = "generated_at"
        case policy, creators, places
        case socialLinks = "social_links"
    }
}

nonisolated struct CanonicalPackPolicy: Codable, Equatable, Sendable {
    let zeroPaidAds: Bool
    let quarantineExcludedFromPublic: Bool
    let externalCopyrightMode: String?
    let nonMainlandGcj02StrictlyNull: Bool?

    enum CodingKeys: String, CodingKey {
        case zeroPaidAds = "zero_paid_ads"
        case quarantineExcludedFromPublic = "quarantine_excluded_from_public"
        case externalCopyrightMode = "external_copyright_mode"
        case nonMainlandGcj02StrictlyNull = "non_mainland_gcj02_strictly_null"
    }
}

nonisolated struct CanonicalCreatorSummary: Codable, Equatable, Identifiable, Sendable {
    var id: String { creatorId }
    let creatorId: String
    let creatorHandle: String
    let displayName: String?
    let ownership: String?
    let defaultTrustTier: String?
    let platforms: [String]?
    let cities: [String]?

    enum CodingKeys: String, CodingKey {
        case creatorId = "creator_id"
        case creatorHandle = "creator_handle"
        case displayName = "display_name"
        case ownership
        case defaultTrustTier = "default_trust_tier"
        case platforms, cities
    }
}

nonisolated enum CanonicalJurisdiction: String, Codable, Equatable, Sendable {
    case cnMainland = "CN_MAINLAND"
    case tw = "TW"
    case hkMo = "HK_MO"
    case global = "GLOBAL"
}

nonisolated struct CanonicalCoordinate: Codable, Equatable, Sendable {
    let lat: Double
    let lng: Double

    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    var isValid: Bool {
        lat.isFinite && lng.isFinite && (-90...90).contains(lat) && (-180...180).contains(lng)
            && (lat != 0 || lng != 0)
    }
}

nonisolated struct CanonicalLocalizedNames: Codable, Equatable, Sendable {
    let zhHant: String?
    let zhHans: String?
    let en: String?

    enum CodingKeys: String, CodingKey {
        case zhHant = "zh_hant"
        case zhHans = "zh_hans"
        case en
    }
}

nonisolated struct CanonicalExternalRefs: Codable, Equatable, Sendable {
    let amapId: String?
    let googlePlaceId: String?
    let appleMuid: String?
    let overtureId: String?
    let osmId: String?

    enum CodingKeys: String, CodingKey {
        case amapId = "amap_id"
        case googlePlaceId = "google_place_id"
        case appleMuid = "apple_muid"
        case overtureId = "overture_id"
        case osmId = "osm_id"
    }
}

// MARK: - Unbiased Consensus

nonisolated struct CanonicalAntiAdBadge: Codable, Equatable, Sendable {
    let zeroPaidAds: Bool
    let labelZh: String
    let labelEn: String
    let quarantinedCount: Int
    let verifiedSourceCount: Int

    enum CodingKeys: String, CodingKey {
        case zeroPaidAds = "zero_paid_ads"
        case labelZh = "label_zh"
        case labelEn = "label_en"
        case quarantinedCount = "quarantined_count"
        case verifiedSourceCount = "verified_source_count"
    }
}

nonisolated struct CanonicalMustOrderDish: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String { "\(en)|\(local)" }
    let en: String
    let local: String

    enum CodingKeys: String, CodingKey {
        case en, local
    }

    init(en: String, local: String) {
        self.en = en
        self.local = local
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.en = try container.decodeIfPresent(String.self, forKey: .en) ?? ""
        self.local = try container.decodeIfPresent(String.self, forKey: .local) ?? ""
    }

    func displayLabel(chinese: Bool) -> String {
        displayLabel(chinese: chinese, isEnglishSpeakingCity: false)
    }

    func displayLabel(chinese: Bool, isEnglishSpeakingCity: Bool) -> String {
        let e = trimmedNonEmpty(en) ?? ""
        let l = trimmedNonEmpty(local) ?? ""
        let showBilingual = isEnglishSpeakingCity ? chinese : !chinese
        if showBilingual, !e.isEmpty, !l.isEmpty, e.caseInsensitiveCompare(l) != .orderedSame {
            return "\(e) · \(l)"
        }
        let preferred = (chinese && !isEnglishSpeakingCity) ? l : (isEnglishSpeakingCity && !chinese ? e : (chinese ? l : e))
        return preferred.isEmpty ? (e.isEmpty ? l : e) : preferred
    }

    /// Best dish name to copy onto the clipboard for showing staff or searching menus locally.
    func copyableMenuName(isEnglishSpeakingCity: Bool) -> String {
        let e = trimmedNonEmpty(en) ?? ""
        let l = trimmedNonEmpty(local) ?? ""
        return isEnglishSpeakingCity ? (e.isEmpty ? l : e) : (l.isEmpty ? e : l)
    }
}

nonisolated struct CanonicalSocialConsensus: Codable, Equatable, Sendable {
    let summary: String
    let highlights: [String]
    let caveats: [String]
    let antiAdBadge: CanonicalAntiAdBadge
    let sourceCount: Int
    let creatorCount: Int
    let platformBreakdown: [String: Int]?
    let freshnessUpdatedAt: String
    let freshnessScore: Double?
    let summaryEn: String?
    let highlightsEn: [String]?
    let caveatsEn: [String]?
    let mustOrder: [CanonicalMustOrderDish]?

    enum CodingKeys: String, CodingKey {
        case summary, highlights, caveats
        case antiAdBadge = "anti_ad_badge"
        case sourceCount = "source_count"
        case creatorCount = "creator_count"
        case platformBreakdown = "platform_breakdown"
        case freshnessUpdatedAt = "freshness_updated_at"
        case freshnessScore = "freshness_score"
        case summaryEn = "summary_en"
        case highlightsEn = "highlights_en"
        case caveatsEn = "caveats_en"
        case mustOrder = "must_order"
    }

    init(
        summary: String,
        highlights: [String],
        caveats: [String],
        antiAdBadge: CanonicalAntiAdBadge,
        sourceCount: Int,
        creatorCount: Int,
        platformBreakdown: [String: Int]? = nil,
        freshnessUpdatedAt: String,
        freshnessScore: Double? = nil,
        summaryEn: String? = nil,
        highlightsEn: [String]? = nil,
        caveatsEn: [String]? = nil,
        mustOrder: [CanonicalMustOrderDish]? = nil
    ) {
        self.summary = summary
        self.highlights = highlights
        self.caveats = caveats
        self.antiAdBadge = antiAdBadge
        self.sourceCount = sourceCount
        self.creatorCount = creatorCount
        self.platformBreakdown = platformBreakdown
        self.freshnessUpdatedAt = freshnessUpdatedAt
        self.freshnessScore = freshnessScore
        self.summaryEn = summaryEn
        self.highlightsEn = highlightsEn
        self.caveatsEn = caveatsEn
        self.mustOrder = mustOrder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        self.highlights = try container.decodeIfPresent([String].self, forKey: .highlights) ?? []
        self.caveats = try container.decodeIfPresent([String].self, forKey: .caveats) ?? []
        self.antiAdBadge = try container.decode(CanonicalAntiAdBadge.self, forKey: .antiAdBadge)
        self.sourceCount = try container.decodeIfPresent(Int.self, forKey: .sourceCount) ?? 0
        self.creatorCount = try container.decodeIfPresent(Int.self, forKey: .creatorCount) ?? 0
        self.platformBreakdown = try container.decodeIfPresent([String: Int].self, forKey: .platformBreakdown)
        self.freshnessUpdatedAt = try container.decodeIfPresent(String.self, forKey: .freshnessUpdatedAt) ?? ""
        self.freshnessScore = try container.decodeIfPresent(Double.self, forKey: .freshnessScore)
        self.summaryEn = try container.decodeIfPresent(String.self, forKey: .summaryEn)
        self.highlightsEn = try container.decodeIfPresent([String].self, forKey: .highlightsEn)
        self.caveatsEn = try container.decodeIfPresent([String].self, forKey: .caveatsEn)
        self.mustOrder = try container.decodeIfPresent([CanonicalMustOrderDish].self, forKey: .mustOrder)
    }

    var validMustOrder: [CanonicalMustOrderDish] {
        (mustOrder ?? []).filter { trimmedNonEmpty($0.en) != nil || trimmedNonEmpty($0.local) != nil }
    }

    var hasEnglishConsensus: Bool {
        trimmedNonEmpty(summaryEn) != nil
            || !trimmedNonEmpty(highlightsEn).isEmpty
            || !trimmedNonEmpty(caveatsEn).isEmpty
    }

    func displaySummary(chinese: Bool) -> String {
        if !chinese, let en = trimmedNonEmpty(summaryEn) { return en }
        return trimmedNonEmpty(summary) ?? ""
    }

    func displayHighlights(chinese: Bool) -> [String] {
        if !chinese {
            let en = trimmedNonEmpty(highlightsEn)
            if !en.isEmpty { return en }
        }
        return trimmedNonEmpty(highlights)
    }

    func displayCaveats(chinese: Bool) -> [String] {
        if !chinese {
            let en = trimmedNonEmpty(caveatsEn)
            if !en.isEmpty { return en }
        }
        return trimmedNonEmpty(caveats)
    }

    var hasSubstantiveContent: Bool {
        !displaySummary(chinese: true).isEmpty
            || hasEnglishConsensus
            || !trimmedNonEmpty(highlights).isEmpty
            || !trimmedNonEmpty(caveats).isEmpty
            || !validMustOrder.isEmpty
    }
}

// MARK: - Inbound China Survival Kit

nonisolated struct InboundChinaKit: Codable, Equatable, Sendable {
    let zhTaxiCard: String
    let nearestMetroExit: String
    let paymentSupport: [String]
    let orderingMode: String
    let bookingFriction: String
    let amapMapUrl: String?

    enum CodingKeys: String, CodingKey {
        case zhTaxiCard = "zh_taxi_card"
        case nearestMetroExit = "nearest_metro_exit"
        case paymentSupport = "payment_support"
        case orderingMode = "ordering_mode"
        case bookingFriction = "booking_friction"
        case amapMapUrl = "amap_map_url"
    }

    static func isVerifiedValue(_ raw: String?) -> Bool {
        guard let trimmed = trimmedNonEmpty(raw), trimmed.lowercased() != "unknown" else {
            return false
        }
        return true
    }

    var hasVerifiedTaxiCard: Bool { Self.isVerifiedValue(zhTaxiCard) }
    var hasVerifiedMetroExit: Bool { Self.isVerifiedValue(nearestMetroExit) }

    var verifiedPayments: [String] {
        paymentSupport.filter { Self.isVerifiedValue($0) }
    }

    var validAmapURL: URL? {
        guard let raw = amapMapUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == "uri.amap.com" || host.hasSuffix(".amap.com") else {
            return nil
        }
        return url
    }

    func displayPaymentLabel(_ code: String, chinese: Bool) -> String {
        switch code {
        case "alipay_foreign_card": return chinese ? "支付寶外卡" : "Alipay (foreign card)"
        case "wechat_pay_foreign_card": return chinese ? "微信外卡" : "WeChat Pay (foreign card)"
        case "cash_cny": return chinese ? "人民幣現金" : "Cash (CNY)"
        case "unionpay": return chinese ? "銀聯卡" : "UnionPay"
        case "visa_mastercard": return "Visa / Mastercard"
        default: return chinese ? "付款方式待確認" : "Payment unverified"
        }
    }

    func displayOrderingMode(chinese: Bool) -> String? {
        guard Self.isVerifiedValue(orderingMode) else { return nil }
        switch orderingMode {
        case "wechat_mini_program": return chinese ? "微信小程式點餐" : "WeChat mini-program"
        case "alipay_mini_program": return chinese ? "支付寶小程式點餐" : "Alipay mini-program"
        case "qr_table_order": return chinese ? "桌邊掃碼點餐" : "QR table ordering"
        case "counter_verbal": return chinese ? "櫃檯口頭點餐" : "Counter order"
        case "paper_menu": return chinese ? "紙本菜單" : "Paper menu"
        default: return nil
        }
    }

    func displayBookingFriction(chinese: Bool) -> String? {
        guard Self.isVerifiedValue(bookingFriction) else { return nil }
        switch bookingFriction {
        case "walk_in_ok": return chinese ? "現場可直接入座" : "Walk-in friendly"
        case "queue_number_on_site": return chinese ? "現場取號排隊" : "On-site queue ticket"
        case "wechat_queue_needed": return chinese ? "需微信線上取號" : "WeChat queue needed"
        case "china_phone_required": return chinese ? "預約需大陸手機號" : "China phone required"
        case "passport_online_booking": return chinese ? "需護照／台胞證實名預約" : "ID/passport booking"
        default: return nil
        }
    }
}

// MARK: - Social Source Link

nonisolated struct PlaceSocialViralitySignals: Codable, Equatable, Sendable {
    let likes: Int?
    let replies: Int?
    let reposts: Int?
    let views: Int?
    let saves: Int?
    let engagementScore: Double?
    let isViralThresholdMet: Bool

    enum CodingKeys: String, CodingKey {
        case likes, replies, reposts, views, saves
        case engagementScore = "engagement_score"
        case isViralThresholdMet = "is_viral_threshold_met"
    }
}

nonisolated struct PlaceSocialExtractedFacts: Codable, Equatable, Sendable {
    let signatureItems: [String]?
    let priceNote: String?
    let hoursNote: String?
    let transitNote: String?
    let caveatNotes: [String]?

    enum CodingKeys: String, CodingKey {
        case signatureItems = "signature_items"
        case priceNote = "price_note"
        case hoursNote = "hours_note"
        case transitNote = "transit_note"
        case caveatNotes = "caveat_notes"
    }
}

nonisolated struct PlaceSocialSource: Codable, Equatable, Identifiable, Sendable {
    var id: String { linkId }

    let linkId: String
    let savvyPlaceId: String
    let canonicalUrl: String
    let platform: String
    let creatorId: String?
    let creatorHandle: String
    let creatorDisplayName: String?
    let ownership: String
    let trustTier: String
    let relation: String
    let antiShillFlags: [String]
    let viralitySignals: PlaceSocialViralitySignals?
    let evidenceQuote: String
    let extractedFacts: PlaceSocialExtractedFacts?
    let sourceTitle: String?
    let publishedAt: String
    let freshnessWeight: Double?
    let attributionRequired: Bool?
    let mediaRehosted: Bool?

    enum CodingKeys: String, CodingKey {
        case linkId = "link_id"
        case savvyPlaceId = "savvy_place_id"
        case canonicalUrl = "canonical_url"
        case platform, ownership, relation
        case creatorId = "creator_id"
        case creatorHandle = "creator_handle"
        case creatorDisplayName = "creator_display_name"
        case trustTier = "trust_tier"
        case antiShillFlags = "anti_shill_flags"
        case viralitySignals = "virality_signals"
        case evidenceQuote = "evidence_quote"
        case extractedFacts = "extracted_facts"
        case sourceTitle = "source_title"
        case publishedAt = "published_at"
        case freshnessWeight = "freshness_weight"
        case attributionRequired = "attribution_required"
        case mediaRehosted = "media_rehosted"
    }

    /// Strict client-side guard: NEVER render quarantined or ad-flagged links.
    var isVerifiedUnbiased: Bool {
        (trustTier == "verified_creator" || trustTier == "verified_viral")
            && antiShillFlags.isEmpty
            && externalURL != nil
    }

    var externalURL: URL? {
        guard let url = URL(string: canonicalUrl.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else {
            return nil
        }
        return url
    }

    var platformDisplayName: String {
        switch platform.lowercased() {
        case "threads": return "Threads"
        case "instagram": return "Instagram"
        case "youtube": return "YouTube"
        case "xiaohongshu": return "小紅書"
        case "ptt": return "PTT"
        case "reddit": return "Reddit"
        case "blog": return "Blog"
        default: return platform.capitalized
        }
    }

    var platformSymbol: String {
        switch platform.lowercased() {
        case "threads": return "at"
        case "instagram": return "camera"
        case "youtube": return "play.rectangle.fill"
        case "xiaohongshu": return "book.pages"
        case "ptt": return "text.bubble"
        case "reddit": return "bubble.left.and.bubble.right"
        default: return "link"
        }
    }

    var attributionHandleLabel: String {
        let handle = creatorHandle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !handle.isEmpty { return handle }
        return creatorDisplayName ?? platformDisplayName
    }
}

// MARK: - Canonical Place Record

nonisolated struct CanonicalPlaceInfo: Codable, Equatable, Sendable {
    let openingHours: String?
    let phone: String?
    let website: String?
    let officialSocials: [String]?

    enum CodingKeys: String, CodingKey {
        case openingHours = "opening_hours"
        case phone, website
        case officialSocials = "official_socials"
    }
}

nonisolated struct CanonicalPlaceRecord: Codable, Equatable, Identifiable, Sendable {
    var id: String { savvyPlaceId }

    let savvyPlaceId: String
    let canonicalName: String
    let localizedNames: CanonicalLocalizedNames?
    let aliases: [String]?
    let category: String
    let amapTypeCode: String?
    let city: String
    let district: String?
    let address: String?
    let nearestTransit: String?
    let regionJurisdiction: CanonicalJurisdiction
    let canonicalWgs84: CanonicalCoordinate
    let displayGcj02: CanonicalCoordinate?
    let coordPrecision: String
    let externalRefs: CanonicalExternalRefs
    let inboundChinaKit: InboundChinaKit?
    let unbiasedConsensus: CanonicalSocialConsensus
    let placeInfo: CanonicalPlaceInfo?
    let packVersion: String
    let updatedAt: String

    /// Optional embedded links when returned from a single-place backend endpoint.
    let socialLinks: [PlaceSocialSource]?

    enum CodingKeys: String, CodingKey {
        case savvyPlaceId = "savvy_place_id"
        case canonicalName = "canonical_name"
        case localizedNames = "localized_names"
        case aliases, category, city, district, address
        case amapTypeCode = "amap_type_code"
        case nearestTransit = "nearest_transit"
        case regionJurisdiction = "region_jurisdiction"
        case canonicalWgs84 = "canonical_wgs84"
        case displayGcj02 = "display_gcj02"
        case coordPrecision = "coord_precision"
        case externalRefs = "external_refs"
        case inboundChinaKit = "inbound_china_kit"
        case unbiasedConsensus = "unbiased_consensus"
        case placeInfo = "place_info"
        case packVersion = "pack_version"
        case updatedAt = "updated_at"
        case socialLinks = "social_links"
    }

    private static let englishSpeakingCitySlugs: Set<String> = [
        // Australia
        "sydney", "melbourne", "brisbane", "gold_coast", "cairns", "perth",
        // United States (25 metros)
        "new_york", "los_angeles", "san_francisco", "chicago", "seattle",
        "las_vegas", "miami", "austin", "boston", "honolulu",
        "washington_dc", "san_diego", "portland", "denver", "new_orleans",
        "philadelphia", "atlanta", "dallas", "houston", "nashville",
        "phoenix", "orlando", "san_jose", "minneapolis", "salt_lake_city"
    ]

    var isMainlandChina: Bool {
        regionJurisdiction == .cnMainland
    }

    var isEnglishSpeakingCity: Bool {
        regionJurisdiction == .global
            && Self.englishSpeakingCitySlugs.contains(city.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    /// Human-readable city display name across all 73 slugs (e.g. `new_york` -> `New York`, `washington_dc` -> `Washington, D.C.`).
    var formattedCityName: String {
        let slug = city.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch slug {
        case "washington_dc": return "Washington, D.C."
        case "xian", "xi_an": return "Xi'an"
        case "hong_kong": return "Hong Kong"
        case "": return ""
        default:
            return slug
                .split(separator: "_")
                .map { $0.prefix(1).uppercased() + $0.dropFirst() }
                .joined(separator: " ")
        }
    }

    /// Preferred display title respecting user language.
    func displayName(chinese: Bool) -> String {
        let preferred = chinese ? localizedNames?.zhHant : localizedNames?.en
        return trimmedNonEmpty(preferred) ?? canonicalName
    }

    /// Secondary subtitle name (local signage / Chinese name in English mode; English / local signage in Chinese mode).
    func secondaryDisplayName(chinese: Bool) -> String? {
        let primary = displayName(chinese: chinese)
        let candidate: String?
        if chinese {
            if regionJurisdiction == .global,
               canonicalName.caseInsensitiveCompare(primary) != .orderedSame {
                candidate = canonicalName
            } else {
                candidate = trimmedNonEmpty(localizedNames?.en)
            }
        } else {
            candidate = regionJurisdiction == .global
                ? trimmedNonEmpty(canonicalName)
                : (trimmedNonEmpty(localizedNames?.zhHant) ?? canonicalName)
        }
        guard let candidate, candidate.caseInsensitiveCompare(primary) != .orderedSame else {
            return nil
        }
        return candidate
    }

    /// Best display name for the taxi card (prefers Simplified Chinese for CN drivers).
    var simplifiedChineseName: String {
        if let hans = trimmedNonEmpty(localizedNames?.zhHans) {
            return hans
        }
        return canonicalName.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? canonicalName
    }
}

// MARK: - Resolved Presentation Bundle

nonisolated struct ResolvedPlaceConsensus: Equatable, Identifiable, Sendable {
    var id: String { place.savvyPlaceId }
    let place: CanonicalPlaceRecord
    let verifiedSources: [PlaceSocialSource]
    let effectiveSourceCount: Int
    let effectiveCreatorCount: Int
    let hasEnglishConsensus: Bool
    let hasMustOrder: Bool

    init(place: CanonicalPlaceRecord, verifiedSources: [PlaceSocialSource]) {
        self.place = place
        self.verifiedSources = verifiedSources
        self.effectiveSourceCount = max(place.unbiasedConsensus.sourceCount, verifiedSources.count)
        let handles = Set(verifiedSources.map { $0.creatorHandle.lowercased() })
        self.effectiveCreatorCount = max(place.unbiasedConsensus.creatorCount, handles.count)
        self.hasEnglishConsensus = place.unbiasedConsensus.hasEnglishConsensus
        self.hasMustOrder = !place.unbiasedConsensus.validMustOrder.isEmpty
    }

    var consensus: CanonicalSocialConsensus { place.unbiasedConsensus }
    var chinaKit: InboundChinaKit? { place.isMainlandChina ? place.inboundChinaKit : nil }

    /// Compact badge copy for Saved cards, e.g. "無業配 · 2 則"
    func compactBadgeLabel(chinese: Bool) -> String {
        let count = effectiveSourceCount
        if chinese {
            return count > 0 ? "無業配 · \(count) 則" : "無業配共識"
        } else {
            return count > 0 ? "Ad-free · \(count)" : "Ad-free"
        }
    }
}

// MARK: - Backend API Response Envelopes

/// Envelope matching `GET /public/v0/places` from `ios/backend/src/canonicalSocialPlaces.ts`.
nonisolated struct CanonicalPlacesListEnvelope: Codable, Sendable {
    let schemaVersion: String?
    let packVersion: String?
    let source: String?
    let policy: CanonicalPackPolicy?
    let creators: [CanonicalCreatorSummary]?
    let total: Int?
    let offset: Int?
    let limit: Int?
    let hasMore: Bool?
    let nextOffset: Int?
    let places: [CanonicalPlaceRecord]
    let socialLinks: [PlaceSocialSource]?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case packVersion = "pack_version"
        case source, policy, creators, total, offset, limit, places
        case hasMore = "has_more"
        case nextOffset = "next_offset"
        case socialLinks = "social_links"
    }
}

/// Envelope matching `GET /public/v0/places/:savvy_place_id` and `GET /public/v0/places/match`.
nonisolated struct CanonicalPlaceDetailEnvelope: Codable, Sendable {
    let schemaVersion: String?
    let packVersion: String?
    let source: String?
    let policy: CanonicalPackPolicy?
    let place: CanonicalPlaceRecord
    let socialLinks: [PlaceSocialSource]?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case packVersion = "pack_version"
        case source, policy, place
        case socialLinks = "social_links"
    }
}

/// Envelope matching `POST /public/v0/places/:savvy_place_id/reviews/refresh`.
nonisolated struct PlaceReviewRefreshEnvelope: Codable, Sendable {
    let refreshed: Bool?
    let cached: Bool?
    let reason: String?
    let addedLinks: Int?
    let place: CanonicalPlaceRecord?
    let socialLinks: [PlaceSocialSource]?
    let packVersion: String?

    enum CodingKeys: String, CodingKey {
        case refreshed, cached, reason, place
        case addedLinks = "added_links"
        case socialLinks = "social_links"
        case packVersion = "pack_version"
    }
}

/// Result status returned by `CanonicalSocialConsensusStore.refreshPlaceReviews(savvyPlaceID:)`.
nonisolated enum PlaceReviewRefreshStatus: Equatable, Sendable {
    case updated(addedLinks: Int)
    case cached24h
    case noneFound
    case rateLimited
    case failed(message: String?)
}
