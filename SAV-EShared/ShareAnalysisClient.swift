import Foundation
import Security

/// A revocable analysis-only session. Never contains the user's Privy or model keys.
struct ShareAnalysisCredential: Codable, Equatable, Sendable {
    var token: String
    var ownerSubject: String
    var expiresAt: Date
    var apiBaseURL: String

    func isUsable(at now: Date = Date()) -> Bool {
        !token.isEmpty && !ownerSubject.isEmpty && expiresAt > now &&
            URL(string: apiBaseURL)?.scheme == "https"
    }
}

/// Binds newly captured share data to the active app account, independently of
/// the optional analysis-only credential. An explicit nil snapshot stays signed
/// out; it must never be rebound to an account that signs in during parsing.
struct ShareOwnerSnapshot: Sendable {
    let ownerSubject: String?

    init(cachedActiveOwner: String?) {
        ownerSubject = cachedActiveOwner.flatMap { $0.isEmpty ? nil : $0 }
    }

    func validate(cachedActiveOwner: String?, credential: ShareAnalysisCredential?) throws {
        do {
            try SaveActiveOwnerSnapshot(ownerSubject: ownerSubject)
                .revalidate(currentOwner: cachedActiveOwner)
        } catch {
            throw ShareAnalysisError.sessionChanged
        }
        guard credential == nil || credential?.ownerSubject == ownerSubject else {
            throw ShareAnalysisError.sessionChanged
        }
    }

    /// Validate the exact credential that will be sent, rather than a separate
    /// keychain read which may belong to the previous account.
    func validatedAnalysisCredential(
        cachedActiveOwner: String?, credential: ShareAnalysisCredential?
    ) throws -> ShareAnalysisCredential {
        try validate(cachedActiveOwner: cachedActiveOwner, credential: credential)
        guard let credential, credential.isUsable() else {
            throw ShareAnalysisError.sessionUnavailable
        }
        return credential
    }

    /// Only newly captured input is stamped. Existing queue/vault rows are not
    /// passed here, and a candidate already owned by another account is rejected.
    func ownerForNewItem(existingOwner: String?) throws -> String? {
        guard existingOwner == nil || existingOwner == ownerSubject else {
            throw ShareAnalysisError.sessionChanged
        }
        return ownerSubject
    }
}

enum ShareAnalysisKeychain {
#if DEBUG
    static var usesTestStore = false
    static var testStore: ShareAnalysisCredential?
#endif

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.wanderly.share-analysis",
         kSecAttrAccount as String: "active-session",
         kSecAttrAccessGroup as String: "JC6858UYM9.group.com.wanderly.app",
         kSecUseDataProtectionKeychain as String: true]
    }

    static func read() -> ShareAnalysisCredential? {
#if DEBUG
        if usesTestStore { return testStore }
#endif
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(ShareAnalysisCredential.self, from: data)
    }

    static func write(_ credential: ShareAnalysisCredential) throws {
#if DEBUG
        if usesTestStore {
            testStore = credential
            return
        }
#endif
        let data = try JSONEncoder().encode(credential)
        let attributes: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes, uniquingKeysWith: { _, new in new }) as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ShareAnalysisError.sessionUnavailable }
    }

    static func clear() {
#if DEBUG
        if usesTestStore {
            testStore = nil
            return
        }
#endif
        SecItemDelete(query as CFDictionary)
    }
}

enum ShareAnalysisError: LocalizedError {
    case sessionUnavailable, sessionChanged, serviceUnavailable, noPlaceEvidence, analysisFailed
    case usageLimit, analysisInProgress, timedOut, networkUnavailable
    case sourceUnavailable(reason: String?)

    /// Retrying cannot repair missing evidence, an exhausted allowance, or a stale session.
    var offersImmediateRetry: Bool {
        switch self {
        case .sourceUnavailable, .noPlaceEvidence, .usageLimit, .sessionUnavailable, .sessionChanged:
            return false
        case .serviceUnavailable, .analysisFailed, .analysisInProgress, .timedOut, .networkUnavailable:
            return true
        }
    }

    var errorDescription: String? {
        let zh = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        switch self {
        case .sessionUnavailable:
            return zh ? "請先開啟 Savvy 登入，再回來分享。也可以先保存這個連結。" : "Open Savvy and sign in, then share again. You can also keep this link for later."
        case .sessionChanged:
            return zh ? "帳號已變更，請重新分享以保存在目前帳號。" : "Your account changed. Share again to save to the current account."
        case .serviceUnavailable, .analysisFailed:
            return zh ? "分析暫時無法完成。請重試，或先保存來源。" : "Analysis is temporarily unavailable. Retry or keep the source."
        case .noPlaceEvidence:
            return zh ? "這次未能核對到確切地點。可重試，或先保存來源。" : "No exact place could be verified this time. Retry or keep the source."
        case .usageLimit:
            return zh ? "目前已達分析用量上限。請先保存來源，稍後再試。" : "The analysis usage limit has been reached. Keep the source and try again later."
        case .analysisInProgress:
            return zh ? "這次分析仍在處理中。請稍後重試，或先保存來源。" : "This analysis is still in progress. Retry shortly or keep the source."
        case .timedOut:
            return zh ? "分析等待逾時。請重試以取得結果，或先保存來源。" : "The analysis request timed out. Retry to retrieve the result or keep the source."
        case .networkUnavailable:
            return zh ? "連線中斷。請檢查網路後重試，或先保存來源。" : "The connection was interrupted. Check your network and retry, or keep the source."
        case .sourceUnavailable(let reason):
            switch reason {
            case "login_required":
                return zh ? "Instagram 等來源平台要求登入，暫時讀不到貼文內容。請先保存來源，再於 Savvy 補上貼文文字或地址。" : "The source platform requires a login, so the post could not be read. Keep the source, then add its caption or address in Savvy."
            case "expired":
                return zh ? "來源連結已失效或內容已移除。請先保存來源，再於 Savvy 補上貼文文字或地址。" : "The source link has expired or its content was removed. Keep the source, then add its caption or address in Savvy."
            case "source_out_of_bounds":
                return zh ? "貼文文字超過分析長度上限。請先保存來源，再於 Savvy 補上較短的原文或地址。" : "The post exceeds the analysis text limit. Keep the source, then add a shorter original caption or address in Savvy."
            default:
                return zh ? "暫時讀不到足夠的貼文內容。請先保存來源，再於 Savvy 補上貼文文字或地址。" : "There is not enough readable post content. Keep the source, then add its caption or address in Savvy."
            }
        }
    }
}

nonisolated struct ShareDeliveryLink: Codable, Equatable, Sendable {
    var provider: String
    var url: String
}

nonisolated struct ShareQuickFacts: Codable, Equatable, Sendable {
    var priceSummary: String? = nil
    var priceSource: String? = nil
    var openNow: Bool? = nil
    var hoursSummary: String? = nil
    var reservable: Bool? = nil
    var websiteUrl: String? = nil
    var bookingUrl: String? = nil
    var bookingProvider: String? = nil
    var phoneNumber: String? = nil
    var mapsUrl: String? = nil
    var deliveryLinks: [ShareDeliveryLink]? = nil
    var alreadySaved: Bool? = nil
    var needsBranchConfirmation: Bool? = nil
}

nonisolated enum ShareSuggestedAction: String, Codable, Equatable, Sendable {
    case saveReview = "save_review"
    case saveSource = "save_source"
    case openBooking = "open_booking"
    case callPlace = "call_place"
    case openDelivery = "open_delivery"
}

nonisolated struct ShareQuickFactChip: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case price
        case openStatus
        case alreadySaved
        case branchConfirmation
    }

    let id: String
    let kind: Kind
    let text: String
    let sourceLabel: String?
    let systemImage: String
    let isProminent: Bool

    var displayText: String {
        if let sourceLabel, !sourceLabel.isEmpty {
            return "\(text) · \(sourceLabel)"
        }
        return text
    }
}

nonisolated enum ShareQuickFactsPresenter {
    static var defaultIsChinese: Bool {
        Locale.preferredLanguages.first?.hasPrefix("zh") == true
    }

    /// Honest source attribution for quick facts. Never fabricates a source when absent or unknown.
    static func sourceLabel(
        for priceSource: String?,
        needsBranchConfirmation: Bool = false,
        isChinese: Bool = defaultIsChinese
    ) -> String? {
        guard let normalized = priceSource?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty else {
            return nil
        }
        switch normalized {
        case "screenshot":
            return isChinese ? "截圖菜單" : "Screenshot menu"
        case "caption":
            return isChinese ? "公開貼文" : "Public post"
        case "places":
            if needsBranchConfirmation {
                return isChinese ? "Google Places（待確認分店）" : "Google Places (confirm branch)"
            }
            return "Google Places"
        default:
            return nil
        }
    }

    static func chips(
        for facts: ShareQuickFacts?,
        isChinese: Bool = defaultIsChinese
    ) -> [ShareQuickFactChip] {
        guard let facts else { return [] }
        let needsBranch = facts.needsBranchConfirmation == true
        var result: [ShareQuickFactChip] = []
        var placesSourceShownWithBranch = false

        if let rawPrice = facts.priceSummary?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawPrice.isEmpty {
            let source = sourceLabel(
                for: facts.priceSource,
                needsBranchConfirmation: needsBranch,
                isChinese: isChinese
            )
            if facts.priceSource?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "places",
               needsBranch {
                placesSourceShownWithBranch = true
            }
            result.append(ShareQuickFactChip(
                id: "price",
                kind: .price,
                text: rawPrice,
                sourceLabel: source,
                systemImage: "dollarsign.circle",
                isProminent: false
            ))
        }

        if let openNow = facts.openNow {
            result.append(ShareQuickFactChip(
                id: "open_status",
                kind: .openStatus,
                text: openNow
                    ? (isChinese ? "營業中" : "Open now")
                    : (isChinese ? "目前休息" : "Closed now"),
                sourceLabel: nil,
                systemImage: openNow ? "clock.fill" : "clock",
                isProminent: openNow
            ))
        }

        if facts.alreadySaved == true {
            result.append(ShareQuickFactChip(
                id: "already_saved",
                kind: .alreadySaved,
                text: isChinese ? "已收藏" : "Already saved",
                sourceLabel: nil,
                systemImage: "checkmark.circle.fill",
                isProminent: false
            ))
        }

        if needsBranch {
            let text: String
            if placesSourceShownWithBranch {
                text = isChinese ? "待確認分店" : "Confirm branch"
            } else {
                text = isChinese ? "Google Places（待確認分店）" : "Google Places (confirm branch)"
            }
            result.append(ShareQuickFactChip(
                id: "branch_confirmation",
                kind: .branchConfirmation,
                text: text,
                sourceLabel: nil,
                systemImage: "mappin.and.ellipse",
                isProminent: false
            ))
        }

        return result
    }

    static func hoursSubtitle(for facts: ShareQuickFacts?) -> String? {
        guard let raw = facts?.hoursSummary?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    /// Extracts explicit price or minimum-spend text from local screenshot OCR lines,
    /// always attributing `priceSource = "screenshot"`. Returns nil when no price appears.
    static func screenshotQuickFacts(fromOCRLines lines: [String]) -> ShareQuickFacts? {
        let joined = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        guard !joined.isEmpty else { return nil }

        let patterns = [
            #"低消[^\n，,。；;]{1,18}"#,
            #"(?:NT\$|NTD|TWD|USD|JPY|HKD|¥|￥|\$)\s*\d[\d,]*(?:\s*[-–~]\s*(?:NT\$|NTD|TWD|USD|JPY|HKD|¥|￥|\$)?\s*\d[\d,]*)?\+?"#,
        ]
        for pattern in patterns {
            if let range = joined.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                let matched = String(joined[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !matched.isEmpty {
                    return ShareQuickFacts(priceSummary: matched, priceSource: "screenshot")
                }
            }
        }
        return nil
    }
}

nonisolated struct ShareHandoffAction: Identifiable, Equatable, Sendable {
    enum Payload: Equatable, Sendable {
        case openSafari(URL)
        case callPhone(url: URL, displayNumber: String)
        case openDelivery([ShareDeliveryLink])
    }

    let action: ShareSuggestedAction
    let title: String
    let systemImage: String
    let payload: Payload

    var id: String { action.rawValue }
}

nonisolated enum ShareHandoffResolver {
    static let maxActions = 3

    /// Accepts only `https` URLs with a valid host and no embedded credentials.
    static func sanitizedHTTPSURL(_ raw: String?) -> URL? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host,
              !host.isEmpty,
              host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              components.user == nil,
              components.password == nil,
              let url = components.url else {
            return nil
        }
        return url
    }

    /// Accepts only clean phone numbers containing `+` (optional leading only), ASCII digits,
    /// and standard separators (` `, `-`, `(`, `)`, `.`), with 6...20 digits total.
    static func sanitizedTelURL(_ raw: String?) -> URL? {
        guard let dialable = sanitizedDialablePhone(raw) else { return nil }
        return URL(string: "tel://\(dialable)")
    }

    static func sanitizedPhoneDisplay(_ raw: String?) -> String? {
        guard let raw, sanitizedDialablePhone(raw) != nil else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func sanitizedDialablePhone(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let allowedSeparators: Set<Character> = [" ", "-", "(", ")", "."]
        var dialable = ""
        var digitCount = 0

        for scalar in trimmed.unicodeScalars {
            let char = Character(scalar)
            if scalar.value >= 48 && scalar.value <= 57 {
                dialable.append(char)
                digitCount += 1
            } else if char == "+" {
                guard dialable.isEmpty else { return nil }
                dialable.append(char)
            } else if allowedSeparators.contains(char) {
                continue
            } else {
                return nil
            }
        }

        guard digitCount >= 6, digitCount <= 20 else { return nil }
        return dialable
    }

    static func sanitizedDeliveryLinks(from facts: ShareQuickFacts?) -> [ShareDeliveryLink] {
        guard let links = facts?.deliveryLinks, !links.isEmpty else { return [] }
        var seenProviders: Set<String> = []
        var sanitized: [ShareDeliveryLink] = []
        for link in links {
            let provider = link.provider.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !provider.isEmpty,
                  let validURL = sanitizedHTTPSURL(link.url) else { continue }
            let key = provider.lowercased()
            guard seenProviders.insert(key).inserted else { continue }
            sanitized.append(ShareDeliveryLink(provider: provider, url: validURL.absoluteString))
        }
        return sanitized
    }

    static func deliveryProviderDisplayName(_ provider: String) -> String {
        let trimmed = provider.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "ubereats", "uber_eats", "uber eats":
            return "Uber Eats"
        case "foodpanda":
            return "foodpanda"
        default:
            return trimmed
        }
    }

    static func bookingTargetURL(from facts: ShareQuickFacts?) -> URL? {
        sanitizedHTTPSURL(facts?.bookingUrl)
            ?? sanitizedHTTPSURL(facts?.websiteUrl)
            ?? sanitizedHTTPSURL(facts?.mapsUrl)
    }

    static func hasDirectBooking(in facts: ShareQuickFacts?) -> Bool {
        sanitizedHTTPSURL(facts?.bookingUrl) != nil
    }

    /// Resolves up to 3 actions (1 primary + up to 2 secondary).
    /// Unsupported and legacy trip-planning actions are always excluded.
    static func resolveActions(
        suggestedActions: [String]?,
        quickFacts: ShareQuickFacts?,
        isSourceOnly: Bool
    ) -> [ShareSuggestedAction] {
        let primary: ShareSuggestedAction = isSourceOnly ? .saveSource : .saveReview
        guard !isSourceOnly else { return [primary] }

        var secondaries: [ShareSuggestedAction] = []
        func appendSecondary(_ action: ShareSuggestedAction) {
            guard secondaries.count < maxActions - 1, !secondaries.contains(action) else { return }
            switch action {
            case .saveReview, .saveSource:
                return
            case .openBooking:
                guard bookingTargetURL(from: quickFacts) != nil else { return }
            case .callPlace:
                guard sanitizedTelURL(quickFacts?.phoneNumber) != nil else { return }
            case .openDelivery:
                guard !sanitizedDeliveryLinks(from: quickFacts).isEmpty else { return }
            }
            secondaries.append(action)
        }

        if let rawActions = suggestedActions {
            for raw in rawActions {
                guard let action = ShareSuggestedAction(rawValue: raw) else { continue }
                appendSecondary(action)
            }
            return [primary] + secondaries
        }

        if sanitizedHTTPSURL(quickFacts?.bookingUrl) != nil
            || sanitizedHTTPSURL(quickFacts?.websiteUrl) != nil
            || (quickFacts?.reservable == true && sanitizedHTTPSURL(quickFacts?.mapsUrl) != nil) {
            appendSecondary(.openBooking)
        }
        if sanitizedTelURL(quickFacts?.phoneNumber) != nil {
            appendSecondary(.callPlace)
        }
        if !sanitizedDeliveryLinks(from: quickFacts).isEmpty {
            appendSecondary(.openDelivery)
        }
        return [primary] + secondaries
    }

    static func secondaryHandoffActions(
        suggestedActions: [String]?,
        quickFacts: ShareQuickFacts?,
        isSourceOnly: Bool,
        isChinese: Bool = ShareQuickFactsPresenter.defaultIsChinese
    ) -> [ShareHandoffAction] {
        let resolved = resolveActions(
            suggestedActions: suggestedActions,
            quickFacts: quickFacts,
            isSourceOnly: isSourceOnly
        )
        return resolved.compactMap { action in
            switch action {
            case .saveReview, .saveSource:
                return nil
            case .openBooking:
                guard let url = bookingTargetURL(from: quickFacts) else { return nil }
                let isBookingIntent = hasDirectBooking(in: quickFacts) || quickFacts?.reservable == true
                return ShareHandoffAction(
                    action: .openBooking,
                    title: isBookingIntent
                        ? (isChinese ? "去訂位" : "Book table")
                        : (isChinese ? "看官網 / 訂位" : "Website / Book"),
                    systemImage: isBookingIntent ? "calendar.badge.clock" : "safari",
                    payload: .openSafari(url)
                )
            case .callPlace:
                guard let telURL = sanitizedTelURL(quickFacts?.phoneNumber),
                      let display = sanitizedPhoneDisplay(quickFacts?.phoneNumber) else { return nil }
                return ShareHandoffAction(
                    action: .callPlace,
                    title: quickFacts?.reservable == true
                        ? (isChinese ? "撥打電話訂位" : "Call to reserve")
                        : (isChinese ? "撥打電話" : "Call place"),
                    systemImage: "phone.fill",
                    payload: .callPhone(url: telURL, displayNumber: display)
                )
            case .openDelivery:
                let links = sanitizedDeliveryLinks(from: quickFacts)
                guard !links.isEmpty else { return nil }
                return ShareHandoffAction(
                    action: .openDelivery,
                    title: isChinese ? "外送找這家" : "Find on delivery",
                    systemImage: "bag.fill",
                    payload: .openDelivery(links)
                )
            }
        }
    }
}

struct ShareAnalysisCandidate: Decodable, Equatable, Sendable {
    var name: String
    var address: String
    var latitude: Double?
    var longitude: Double?
    var placeId: String?
    var types: [String]?
    var evidence: [String]
    var confidence: Double
    var missingInfo: [String]
    var coordinateSystem: String? = nil
    var locationProvider: String? = nil
    var providerPlaceId: String? = nil
    var providerMapUrl: String? = nil
    var quickFacts: ShareQuickFacts? = nil
    var suggestedActions: [String]? = nil

    var isVerified: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let placeId, !placeId.isEmpty, let latitude, let longitude else { return false }
        return latitude.isFinite && longitude.isFinite && abs(latitude) <= 90 && abs(longitude) <= 180
    }

    var category: String {
        let types = types ?? []
        if types.contains("cafe") { return "cafe" }
        if types.contains("restaurant") || types.contains("food") { return "food" }
        if types.contains("lodging") { return "stay" }
        if types.contains("bar") { return "bar" }
        if types.contains("store") || types.contains("shopping_mall") { return "shopping" }
        return "attraction"
    }
}

struct ShareAnalysisResponse: Decodable, Sendable {
    struct Receipt: Decodable, Sendable {
        struct FailureReason: Decodable, Sendable {
            var kind: String
            var reason: String?
        }
        var failureReason: FailureReason?
    }
    var ownerSubject: String
    var candidates: [ShareAnalysisCandidate]
    var semanticStatus: String?
    var receipt: Receipt?
    var quickFacts: ShareQuickFacts? = nil
    var suggestedActions: [String]? = nil
    var pendingError: ShareAnalysisError {
        guard let failure = receipt?.failureReason, failure.kind == "insufficient_source" else {
            return .serviceUnavailable
        }
        return .sourceUnavailable(reason: failure.reason)
    }
    enum CodingKeys: String, CodingKey {
        case ownerSubject = "owner_subject"
        case candidates, semanticStatus, receipt, quickFacts, suggestedActions
    }
}

struct ShareAnalysisClient: Sendable {
    var session: URLSession = .shared

    func issue(bearer: String, ownerSubject: String, installationID: String, apiBaseURL: String) async throws -> ShareAnalysisCredential {
        var request = try request(base: apiBaseURL, path: "sessions", method: "POST")
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["installation_id": installationID])
        let data = try await send(request)
        struct Issued: Decodable { let token: String; let owner_subject: String; let expires_at: String }
        let issued = try JSONDecoder().decode(Issued.self, from: data)
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard issued.owner_subject == ownerSubject,
              let expiresAt = fractional.date(from: issued.expires_at) ?? ISO8601DateFormatter().date(from: issued.expires_at) else {
            throw ShareAnalysisError.sessionChanged
        }
        let credential = ShareAnalysisCredential(token: issued.token, ownerSubject: ownerSubject, expiresAt: expiresAt, apiBaseURL: apiBaseURL)
        guard credential.isUsable() else { throw ShareAnalysisError.sessionUnavailable }
        return credential
    }

    func revoke(_ credential: ShareAnalysisCredential) async {
        guard var request = try? request(base: credential.apiBaseURL, path: "sessions", method: "DELETE") else { return }
        request.setValue(credential.token, forHTTPHeaderField: "x-save-share-token")
        _ = try? await send(request)
    }

    func analyze(
        sourceURL: String,
        caption: String,
        ocrText: String? = nil,
        credential: ShareAnalysisCredential,
        analysisID: UUID = UUID()
    ) async throws -> ShareAnalysisResponse {
        guard credential.isUsable() else { throw ShareAnalysisError.sessionUnavailable }
        var request = try request(base: credential.apiBaseURL, path: "analyze", method: "POST")
        request.timeoutInterval = 90
        request.setValue(credential.token, forHTTPHeaderField: "x-save-share-token")
        var payload: [String: Any] = [
            "source_url": sourceURL,
            "caption": caption,
            "analysis_id": analysisID.uuidString,
        ]
        if let trimmedOCR = ocrText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedOCR.isEmpty {
            payload["ocr_text"] = trimmedOCR
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let result = try JSONDecoder().decode(ShareAnalysisResponse.self, from: await send(request))
        guard result.ownerSubject == credential.ownerSubject else { throw ShareAnalysisError.sessionChanged }
        return result
    }

    private func request(base: String, path: String, method: String) throws -> URLRequest {
        guard let origin = URL(string: base), origin.scheme == "https", origin.host != nil,
              origin.user == nil, origin.password == nil, origin.query == nil, origin.fragment == nil,
              let url = URL(string: base.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/v0/share-extension/" + path) else {
            throw ShareAnalysisError.serviceUnavailable
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: ShareAnalysisNoRedirect())
        } catch let error as URLError {
            switch error.code {
            case .timedOut: throw ShareAnalysisError.timedOut
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                throw ShareAnalysisError.networkUnavailable
            default: throw error
            }
        }
        guard let http = response as? HTTPURLResponse else { throw ShareAnalysisError.serviceUnavailable }
        if http.statusCode == 401 { throw ShareAnalysisError.sessionUnavailable }
        guard data.count <= 1_000_000 else { throw ShareAnalysisError.serviceUnavailable }
        let code = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["code"] as? String
        if http.statusCode == 429, code == "analysis_limit_exceeded" { throw ShareAnalysisError.usageLimit }
        if http.statusCode == 409 {
            if code == "analysis_failed" { throw ShareAnalysisError.analysisFailed }
            if code == "analysis_in_progress" { throw ShareAnalysisError.analysisInProgress }
        }
        guard (200..<300).contains(http.statusCode), data.count <= 1_000_000 else { throw ShareAnalysisError.serviceUnavailable }
        return data
    }
}

private final class ShareAnalysisNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        // Never forward the scoped credential or Privy bearer to a redirect.
        completionHandler(nil)
    }
}
