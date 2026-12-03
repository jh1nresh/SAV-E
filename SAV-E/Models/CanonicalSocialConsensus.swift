import CoreLocation
import Foundation

// MARK: - Canonical Social Pack & Place Models

/// Top-level canonical social-to-place pack matching `studio/schemas/canonical_place.schema.json`
/// and `studio/schemas/place_social_link.schema.json`.
struct CanonicalSocialPack: Codable, Equatable {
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
        case policy
        case creators
        case places
        case socialLinks = "social_links"
    }
}

struct CanonicalPackPolicy: Codable, Equatable {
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

struct CanonicalCreatorSummary: Codable, Equatable, Identifiable {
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
        case platforms
        case cities
    }
}

enum CanonicalJurisdiction: String, Codable, Equatable {
    case cnMainland = "CN_MAINLAND"
    case tw = "TW"
    case hkMo = "HK_MO"
    case global = "GLOBAL"
}

struct CanonicalCoordinate: Codable, Equatable {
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

struct CanonicalLocalizedNames: Codable, Equatable {
    let zhHant: String?
    let zhHans: String?
    let en: String?

    enum CodingKeys: String, CodingKey {
        case zhHant = "zh_hant"
        case zhHans = "zh_hans"
        case en
    }
}

struct CanonicalExternalRefs: Codable, Equatable {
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

struct CanonicalAntiAdBadge: Codable, Equatable {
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

struct CanonicalSocialConsensus: Codable, Equatable {
    let summary: String
    let highlights: [String]
    let caveats: [String]
    let antiAdBadge: CanonicalAntiAdBadge
    let sourceCount: Int
    let creatorCount: Int
    let platformBreakdown: [String: Int]?
    let freshnessUpdatedAt: String
    let freshnessScore: Double?

    enum CodingKeys: String, CodingKey {
        case summary
        case highlights
        case caveats
        case antiAdBadge = "anti_ad_badge"
        case sourceCount = "source_count"
        case creatorCount = "creator_count"
        case platformBreakdown = "platform_breakdown"
        case freshnessUpdatedAt = "freshness_updated_at"
        case freshnessScore = "freshness_score"
    }

    var hasSubstantiveContent: Bool {
        !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !highlights.isEmpty
            || !caveats.isEmpty
    }
}

// MARK: - Inbound China Survival Kit

struct InboundChinaKit: Codable, Equatable {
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
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.lowercased() != "unknown" else {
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

struct PlaceSocialViralitySignals: Codable, Equatable {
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

struct PlaceSocialExtractedFacts: Codable, Equatable {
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

struct PlaceSocialSource: Codable, Equatable, Identifiable {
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
        case platform
        case creatorId = "creator_id"
        case creatorHandle = "creator_handle"
        case creatorDisplayName = "creator_display_name"
        case ownership
        case trustTier = "trust_tier"
        case relation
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

struct CanonicalPlaceRecord: Codable, Equatable, Identifiable {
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
    let packVersion: String
    let updatedAt: String

    /// Optional embedded links when returned from a single-place backend endpoint.
    let socialLinks: [PlaceSocialSource]?

    enum CodingKeys: String, CodingKey {
        case savvyPlaceId = "savvy_place_id"
        case canonicalName = "canonical_name"
        case localizedNames = "localized_names"
        case aliases
        case category
        case amapTypeCode = "amap_type_code"
        case city
        case district
        case address
        case nearestTransit = "nearest_transit"
        case regionJurisdiction = "region_jurisdiction"
        case canonicalWgs84 = "canonical_wgs84"
        case displayGcj02 = "display_gcj02"
        case coordPrecision = "coord_precision"
        case externalRefs = "external_refs"
        case inboundChinaKit = "inbound_china_kit"
        case unbiasedConsensus = "unbiased_consensus"
        case packVersion = "pack_version"
        case updatedAt = "updated_at"
        case socialLinks = "social_links"
    }

    var isMainlandChina: Bool {
        regionJurisdiction == .cnMainland
    }

    /// Best display name for the taxi card (prefers Simplified Chinese for CN drivers).
    var simplifiedChineseName: String {
        if let hans = localizedNames?.zhHans?.trimmingCharacters(in: .whitespacesAndNewlines), !hans.isEmpty {
            return hans
        }
        return canonicalName.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? canonicalName
    }
}

// MARK: - Resolved Presentation Bundle

struct ResolvedPlaceConsensus: Equatable {
    let place: CanonicalPlaceRecord
    let verifiedSources: [PlaceSocialSource]

    var consensus: CanonicalSocialConsensus { place.unbiasedConsensus }
    var chinaKit: InboundChinaKit? { place.isMainlandChina ? place.inboundChinaKit : nil }

    var effectiveSourceCount: Int {
        max(consensus.sourceCount, verifiedSources.count)
    }

    var effectiveCreatorCount: Int {
        let handles = Set(verifiedSources.map { $0.creatorHandle.lowercased() })
        return max(consensus.creatorCount, handles.count)
    }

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
struct CanonicalPlacesListEnvelope: Codable {
    let schemaVersion: String?
    let packVersion: String?
    let source: String?
    let policy: CanonicalPackPolicy?
    let creators: [CanonicalCreatorSummary]?
    let total: Int?
    let places: [CanonicalPlaceRecord]
    let socialLinks: [PlaceSocialSource]?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case packVersion = "pack_version"
        case source
        case policy
        case creators
        case total
        case places
        case socialLinks = "social_links"
    }
}

/// Envelope matching `GET /public/v0/places/:savvy_place_id` and `GET /public/v0/places/match`.
struct CanonicalPlaceDetailEnvelope: Codable {
    let schemaVersion: String?
    let packVersion: String?
    let source: String?
    let policy: CanonicalPackPolicy?
    let place: CanonicalPlaceRecord
    let socialLinks: [PlaceSocialSource]?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case packVersion = "pack_version"
        case source
        case policy
        case place
        case socialLinks = "social_links"
    }
}
