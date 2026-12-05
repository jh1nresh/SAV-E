import Foundation
import Observation
import StoreKit

// MARK: - Language

/// Bilingual language selection for the App Clip onboarding & paywall surfaces.
nonisolated enum SavvyClipLanguage: String, CaseIterable, Equatable, Sendable {
    case english = "en"
    case traditionalChinese = "zh-Hant"

    func localized(english: String, traditionalChinese: String) -> String {
        switch self {
        case .english: return english
        case .traditionalChinese: return traditionalChinese
        }
    }

    var toggled: SavvyClipLanguage {
        self == .english ? .traditionalChinese : .english
    }

    var toggleBadgeLabel: String {
        self == .english ? "繁中" : "EN"
    }

    var toggleAccessibilityLabel: String {
        self == .english ? "Switch to Traditional Chinese" : "切換成英文"
    }

    static func parse(_ raw: String) -> SavvyClipLanguage? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized == "en" || normalized.hasPrefix("en-") || normalized.hasPrefix("en_") {
            return .english
        }
        if normalized.hasPrefix("zh-hant")
            || normalized.hasPrefix("zh_hant")
            || normalized.hasPrefix("zh-tw")
            || normalized.hasPrefix("zh_tw")
            || normalized.hasPrefix("zh-hk")
            || normalized.hasPrefix("zh_hk") {
            return .traditionalChinese
        }
        return nil
    }

    static func resolved(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> SavvyClipLanguage {
        if let qaLanguage = SavvyClipQALaunchMode.requestedLanguage(arguments: arguments) {
            return qaLanguage
        }
        for preferred in preferredLanguages {
            if let parsed = parse(preferred) {
                return parsed
            }
        }
        return .english
    }
}

// MARK: - Commercial Policy Snapshot

/// Immutable commercial policy values consumed by Clip onboarding and paywall models.
///
/// In the `SAVEClip` target, `SavvyClipPolicyConfig.live` populates these directly from
/// `SAVEProAccessPolicy`. Keeping this pure value struct in `SavvyClipPaywallModels.swift`
/// lets `SAVETests` compile and test Clip models cleanly without target-coupling hacks.
nonisolated struct SavvyClipPolicyConfig: Equatable, Sendable {
    let freeSavedPlaceLimit: Int
    let annualProductID: String
    let monthlyProductID: String
    let purchasingIsAvailable: Bool
    let showsAutomaticLaunchPaywall: Bool
    let termsURL: String
    let privacyURL: String
    let manageSubscriptionsURL: String

    var allProductIDs: [String] {
        [annualProductID, monthlyProductID]
    }

    static let `default` = SavvyClipPolicyConfig(
        freeSavedPlaceLimit: 500,
        annualProductID: "savvy.pro.annual",
        monthlyProductID: "savvy.pro.monthly",
        purchasingIsAvailable: false,
        showsAutomaticLaunchPaywall: false,
        termsURL: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/",
        privacyURL: "https://savvy.jeezlabs.io/privacy",
        manageSubscriptionsURL: "https://apps.apple.com/account/subscriptions"
    )
}

// MARK: - Clip Onboarding Steps

/// 3-step proof-first App Clip onboarding matching Savvy's current product narrative:
/// Social Save (IG / Threads / XHS) -> Zero-Ad Consensus & Confirm -> Private Gallery Wall & Walk.
nonisolated enum SavvyClipOnboardingStep: Int, CaseIterable, Equatable, Sendable, Identifiable {
    case saveFromSocial = 0
    case zeroAdConsensus = 1
    case galleryAndWalk = 2

    var id: Int { rawValue }

    static var totalSteps: Int { allCases.count }

    var stepNumber: Int { rawValue + 1 }

    var stepCounterText: String {
        "\(stepNumber) / \(Self.totalSteps)"
    }

    var next: SavvyClipOnboardingStep? {
        SavvyClipOnboardingStep(rawValue: rawValue + 1)
    }

    var previous: SavvyClipOnboardingStep? {
        SavvyClipOnboardingStep(rawValue: rawValue - 1)
    }

    var accessibilityKey: String {
        switch self {
        case .saveFromSocial: return "saveFromSocial"
        case .zeroAdConsensus: return "zeroAdConsensus"
        case .galleryAndWalk: return "galleryAndWalk"
        }
    }

    func eyebrow(language: SavvyClipLanguage) -> String {
        switch self {
        case .saveFromSocial:
            return language.localized(english: "SAVE FROM ANY POST", traditionalChinese: "社群貼文一秒存")
        case .zeroAdConsensus:
            return language.localized(english: "ZERO-AD CONSENSUS", traditionalChinese: "無業配真實評價")
        case .galleryAndWalk:
            return language.localized(english: "GALLERY WALL & WALK", traditionalChinese: "私人相片牆與散步地圖")
        }
    }

    func title(language: SavvyClipLanguage) -> String {
        switch self {
        case .saveFromSocial:
            return language.localized(
                english: "Drop a post, keep the real spot",
                traditionalChinese: "丟進一則貼文，留下真實好店"
            )
        case .zeroAdConsensus:
            return language.localized(
                english: "See honest consensus before you confirm",
                traditionalChinese: "先看無業配共識，再由你確認"
            )
        case .galleryAndWalk:
            return language.localized(
                english: "Collect your private Gallery Wall & Walk",
                traditionalChinese: "收進私人相片牆與你的散步足跡"
            )
        }
    }

    func subtitle(language: SavvyClipLanguage) -> String {
        switch self {
        case .saveFromSocial:
            return language.localized(
                english: "Share links from Instagram, Threads, or Xiaohongshu. Savvy extracts each place clue and keeps your original post attached.",
                traditionalChinese: "把 IG、Threads 或小紅書分享給 Savvy，自動整理地點線索，並完整保留原始貼文來源。"
            )
        case .zeroAdConsensus:
            return language.localized(
                english: "Promo fluff is filtered out so you see balanced highlights and honest caveats—nothing enters your map until you confirm.",
                traditionalChinese: "自動過濾業配，同時呈現真實亮點與誠實提醒；未經你確認前，絕不會隨意寫入你的地圖。"
            )
        case .galleryAndWalk:
            let limit = SavvyClipPolicyConfig.default.freeSavedPlaceLimit
            return language.localized(
                english: "Browse saved places on your framed Gallery Wall, 2D city map, and daily walk—free up to \(limit) places, no account needed to preview.",
                traditionalChinese: "用相片牆、城市地圖與散步路線回味每個收藏；免費版即可收藏 \(limit) 個地點，現在就能直接預覽。"
            )
        }
    }

    func primaryCTATitle(language: SavvyClipLanguage) -> String {
        switch self {
        case .saveFromSocial:
            return language.localized(english: "See how consensus works", traditionalChinese: "看看無業配共識")
        case .zeroAdConsensus:
            return language.localized(english: "Preview your Gallery Wall", traditionalChinese: "預覽私人相片牆")
        case .galleryAndWalk:
            return language.localized(english: "Start exploring", traditionalChinese: "開始體驗")
        }
    }

    static func shouldShowProPreview(
        step: SavvyClipOnboardingStep,
        showsProPreviewOption: Bool,
        hasPaywallHandler: Bool
    ) -> Bool {
        step == .galleryAndWalk && showsProPreviewOption && hasPaywallHandler
    }

    static func shouldShowGetFullAppBanner(
        step: SavvyClipOnboardingStep,
        isFullAppInstalled: Bool
    ) -> Bool {
        step == .galleryAndWalk && !isFullAppInstalled
    }
}

// MARK: - Paywall Trigger, Tier & Outcomes

nonisolated enum SavvyClipPaywallTrigger: Equatable, Sendable {
    case onboardingOffer
    case clipPreview
    case savedPlaceLimit(currentCount: Int)
}

nonisolated enum SavvyClipTier: String, Equatable, Sendable {
    case free
    case pro
}

nonisolated enum SavvyClipPurchaseOutcome: Equatable, Sendable {
    case success
    case userCancelled
    case pending
    case failed(String)
    case unavailable
}

nonisolated enum SavvyClipPaywallLoadError: LocalizedError, Equatable, Sendable {
    case storeUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .storeUnavailable(let message):
            return message
        }
    }
}

// MARK: - Dynamic Subscription Plan Model

/// Display-ready subscription option derived dynamically from StoreKit 2 `Product`.
///
/// Prices, monthly equivalents, savings percentages, and introductory trial lengths are
/// computed from StoreKit `Decimal` values and format styles — never hardcoded in UI.
nonisolated struct SavvyClipPaywallPlan: Identifiable, Equatable, Sendable {
    enum RenewalUnit: Equatable, Sendable {
        case day
        case week
        case month
        case year
    }

    let id: String
    let isAnnual: Bool
    let displayPrice: String
    let monthlyEquivalentPrice: String?
    let savingsPercent: Int?
    let freeTrialDays: Int?
    let renewalPeriodCount: Int
    let renewalPeriodUnit: RenewalUnit
    let isBestValue: Bool

    static func monthlyEquivalentDecimal(annualPrice: Decimal) -> Decimal? {
        guard !annualPrice.isNaN, annualPrice > 0 else { return nil }
        var raw = annualPrice / Decimal(12)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &raw, 2, .plain)
        guard rounded > 0 else { return nil }
        return rounded
    }

    static func formattedMonthlyEquivalent(
        annualPrice: Decimal,
        formatStyle: Decimal.FormatStyle.Currency
    ) -> String? {
        guard let monthly = monthlyEquivalentDecimal(annualPrice: annualPrice) else {
            return nil
        }
        return monthly.formatted(formatStyle)
    }

    static func savingsPercent(annualPrice: Decimal, monthlyPrice: Decimal) -> Int? {
        guard !annualPrice.isNaN, !monthlyPrice.isNaN,
              annualPrice > 0, monthlyPrice > 0 else {
            return nil
        }
        let annualizedMonthly = monthlyPrice * Decimal(12)
        guard annualizedMonthly > annualPrice else { return nil }

        var rawPercent = ((annualizedMonthly - annualPrice) / annualizedMonthly) * Decimal(100)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &rawPercent, 0, .plain)
        let percent = NSDecimalNumber(decimal: rounded).intValue
        guard percent > 0, percent < 100 else { return nil }
        return percent
    }

    static func freeTrialDays(periodCount: Int, unit: RenewalUnit) -> Int? {
        guard periodCount > 0 else { return nil }
        switch unit {
        case .day: return periodCount
        case .week: return periodCount * 7
        case .month: return periodCount * 30
        case .year: return periodCount * 365
        }
    }

    static func sortAnnualFirst(
        _ plans: [SavvyClipPaywallPlan],
        annualProductID: String = SavvyClipPolicyConfig.default.annualProductID
    ) -> [SavvyClipPaywallPlan] {
        plans.enumerated()
            .sorted { lhs, rhs in
                let lhsAnnual = lhs.element.isAnnual || lhs.element.id == annualProductID
                let rhsAnnual = rhs.element.isAnnual || rhs.element.id == annualProductID
                if lhsAnnual != rhsAnnual {
                    return lhsAnnual
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    static func make(
        id: String,
        price: Decimal,
        displayPrice: String,
        formatStyle: Decimal.FormatStyle.Currency,
        renewalPeriodCount: Int,
        renewalPeriodUnit: RenewalUnit,
        freeTrialDays: Int?,
        monthlyReferencePrice: Decimal?,
        annualProductID: String = SavvyClipPolicyConfig.default.annualProductID
    ) -> SavvyClipPaywallPlan {
        let isAnnual = id == annualProductID
            || (renewalPeriodUnit == .year && renewalPeriodCount == 1)
        let monthlyEquivalent = isAnnual
            ? formattedMonthlyEquivalent(annualPrice: price, formatStyle: formatStyle)
            : nil
        let savings = isAnnual
            ? monthlyReferencePrice.flatMap { savingsPercent(annualPrice: price, monthlyPrice: $0) }
            : nil

        return SavvyClipPaywallPlan(
            id: id,
            isAnnual: isAnnual,
            displayPrice: displayPrice,
            monthlyEquivalentPrice: monthlyEquivalent,
            savingsPercent: savings,
            freeTrialDays: freeTrialDays,
            renewalPeriodCount: max(renewalPeriodCount, 1),
            renewalPeriodUnit: renewalPeriodUnit,
            isBestValue: isAnnual
        )
    }

    static func from(
        products: [Product],
        policy: SavvyClipPolicyConfig = .default
    ) -> [SavvyClipPaywallPlan] {
        let monthlyReference = products.first { product in
            if product.id == policy.monthlyProductID { return true }
            if let period = product.subscription?.subscriptionPeriod {
                return period.unit == .month && period.value == 1
            }
            return false
        }?.price

        let plans = products.map { product -> SavvyClipPaywallPlan in
            let subscriptionPeriod = product.subscription?.subscriptionPeriod
            let periodUnit: RenewalUnit
            let periodCount: Int

            if let subscriptionPeriod {
                periodCount = max(subscriptionPeriod.value, 1)
                periodUnit = Self.renewalUnit(from: subscriptionPeriod.unit)
            } else if product.id == policy.annualProductID {
                periodCount = 1
                periodUnit = .year
            } else {
                periodCount = 1
                periodUnit = .month
            }

            let introTrialDays: Int?
            if let intro = product.subscription?.introductoryOffer,
               intro.paymentMode == .freeTrial {
                let introUnit = Self.renewalUnit(from: intro.period.unit)
                introTrialDays = freeTrialDays(
                    periodCount: intro.period.value * max(intro.periodCount, 1),
                    unit: introUnit
                )
            } else {
                introTrialDays = nil
            }

            return SavvyClipPaywallPlan.make(
                id: product.id,
                price: product.price,
                displayPrice: product.displayPrice,
                formatStyle: product.priceFormatStyle,
                renewalPeriodCount: periodCount,
                renewalPeriodUnit: periodUnit,
                freeTrialDays: introTrialDays,
                monthlyReferencePrice: monthlyReference,
                annualProductID: policy.annualProductID
            )
        }

        return sortAnnualFirst(plans, annualProductID: policy.annualProductID)
    }

    private static func renewalUnit(from unit: Product.SubscriptionPeriod.Unit) -> RenewalUnit {
        switch unit {
        case .day: return .day
        case .week: return .week
        case .month: return .month
        case .year: return .year
        @unknown default: return .month
        }
    }
}

// MARK: - Store Client Protocol & DEBUG Preview Client

@MainActor
protocol SavvyClipPaywallStoreClient {
    var currentTier: SavvyClipTier { get }
    var isPurchasingAvailable: Bool { get }
    func loadPlans() async throws -> [SavvyClipPaywallPlan]
    func purchase(productID: String) async -> SavvyClipPurchaseOutcome
    func restorePurchases() async -> SavvyClipPurchaseOutcome
}

#if DEBUG
/// Deterministic QA & SwiftUI Preview client supporting every paywall lifecycle state.
@MainActor
enum SavvyClipPaywallPreviewClient: SavvyClipPaywallStoreClient, Equatable {
    case loaded
    case loading
    case unavailable
    case purchased

    var currentTier: SavvyClipTier {
        self == .purchased ? .pro : .free
    }

    var isPurchasingAvailable: Bool {
        self != .unavailable
    }

    func loadPlans() async throws -> [SavvyClipPaywallPlan] {
        switch self {
        case .loaded, .purchased:
            return Self.samplePlans()
        case .loading:
            try await Task.sleep(for: .seconds(600))
            return Self.samplePlans()
        case .unavailable:
            throw SavvyClipPaywallLoadError.storeUnavailable("Plans are unavailable right now.")
        }
    }

    func purchase(productID: String) async -> SavvyClipPurchaseOutcome {
        switch self {
        case .loaded, .purchased: return .success
        case .loading: return .pending
        case .unavailable: return .unavailable
        }
    }

    func restorePurchases() async -> SavvyClipPurchaseOutcome {
        switch self {
        case .loaded, .purchased: return .success
        case .loading: return .pending
        case .unavailable: return .unavailable
        }
    }

    static func samplePlans(
        currencyCode: String = "USD",
        locale: Locale = Locale(identifier: "en_US"),
        policy: SavvyClipPolicyConfig = .default
    ) -> [SavvyClipPaywallPlan] {
        let annualPrice = Decimal(sign: .plus, exponent: -2, significand: 3999)
        let monthlyPrice = Decimal(sign: .plus, exponent: -2, significand: 699)
        let formatStyle = Decimal.FormatStyle.Currency(code: currencyCode, locale: locale)

        let annual = SavvyClipPaywallPlan.make(
            id: policy.annualProductID,
            price: annualPrice,
            displayPrice: annualPrice.formatted(formatStyle),
            formatStyle: formatStyle,
            renewalPeriodCount: 1,
            renewalPeriodUnit: .year,
            freeTrialDays: 3,
            monthlyReferencePrice: monthlyPrice,
            annualProductID: policy.annualProductID
        )
        let monthly = SavvyClipPaywallPlan.make(
            id: policy.monthlyProductID,
            price: monthlyPrice,
            displayPrice: monthlyPrice.formatted(formatStyle),
            formatStyle: formatStyle,
            renewalPeriodCount: 1,
            renewalPeriodUnit: .month,
            freeTrialDays: nil,
            monthlyReferencePrice: monthlyPrice,
            annualProductID: policy.annualProductID
        )
        return SavvyClipPaywallPlan.sortAnnualFirst([annual, monthly], annualProductID: policy.annualProductID)
    }
}
#endif

// MARK: - Observable Paywall ViewModel

@MainActor
@Observable
final class SavvyClipPaywallViewModel {
    enum State: Equatable {
        case loading
        case loaded(plans: [SavvyClipPaywallPlan], selectedPlanID: String)
        case purchasing(plans: [SavvyClipPaywallPlan], selectedPlanID: String)
        case purchased
        case unavailable(String)
    }

    enum BannerKind: Equatable {
        case info
        case warning
        case error
    }

    struct StatusBanner: Equatable {
        let kind: BannerKind
        let english: String
        let traditionalChinese: String

        func localized(for language: SavvyClipLanguage) -> String {
            language.localized(english: english, traditionalChinese: traditionalChinese)
        }
    }

    let trigger: SavvyClipPaywallTrigger
    let policy: SavvyClipPolicyConfig
    private let client: any SavvyClipPaywallStoreClient
    private let hasPresetPreviewState: Bool

    private(set) var state: State
    private(set) var statusBanner: StatusBanner?
    private(set) var isRestoring = false

    init(
        trigger: SavvyClipPaywallTrigger,
        client: any SavvyClipPaywallStoreClient,
        policy: SavvyClipPolicyConfig = .default,
        previewState: State? = nil
    ) {
        self.trigger = trigger
        self.client = client
        self.policy = policy
        if let previewState {
            self.state = previewState
            self.hasPresetPreviewState = true
        } else {
            self.state = .loading
            self.hasPresetPreviewState = false
        }
    }

    // MARK: - Derived State

    var plans: [SavvyClipPaywallPlan] {
        switch state {
        case .loaded(let plans, _), .purchasing(let plans, _):
            return plans
        case .loading, .purchased, .unavailable:
            return []
        }
    }

    var selectedPlanID: String? {
        switch state {
        case .loaded(_, let id), .purchasing(_, let id):
            return id
        case .loading, .purchased, .unavailable:
            return nil
        }
    }

    var selectedPlan: SavvyClipPaywallPlan? {
        guard let selectedPlanID else { return nil }
        return plans.first(where: { $0.id == selectedPlanID })
    }

    var isPurchasing: Bool {
        if case .purchasing = state { return true }
        return false
    }

    var isDismissDisabled: Bool {
        isPurchasing
    }

    var isPurchasingAvailable: Bool {
        client.isPurchasingAvailable
    }

    // MARK: - Trigger-Aware Bilingual Copy

    func headline(language: SavvyClipLanguage) -> String {
        language.localized(
            english: "Save every place you love",
            traditionalChinese: "想去的地方，全部存下"
        )
    }

    func subtitle(language: SavvyClipLanguage) -> String {
        let limit = policy.freeSavedPlaceLimit
        switch trigger {
        case .onboardingOffer:
            return language.localized(
                english: "Start free with \(limit) saved places, or unlock unlimited places in Savvy Pro from day one.",
                traditionalChinese: "免費版可收藏 \(limit) 個地點；升級 Savvy Pro 即可從第一天起無限收藏。"
            )
        case .clipPreview:
            return language.localized(
                english: "Free includes \(limit) saved places. Upgrade to Savvy Pro for an unlimited Gallery Wall and map.",
                traditionalChinese: "免費版可收藏 \(limit) 個地點，升級 Savvy Pro 即可無限擴充你的相片牆與地圖。"
            )
        case .savedPlaceLimit(let currentCount):
            let displayCount = currentCount > 0 ? currentCount : limit
            return language.localized(
                english: "You've saved \(displayCount) places. Keep going without limits.",
                traditionalChinese: "已存 \(displayCount) 個地點，升級後繼續無限收藏。"
            )
        }
    }

    func limitBadgeText(language: SavvyClipLanguage) -> String? {
        guard case .savedPlaceLimit(let currentCount) = trigger else { return nil }
        let limit = policy.freeSavedPlaceLimit
        let displayCount = currentCount > 0 ? currentCount : limit
        return language.localized(
            english: "\(displayCount) / \(limit) free places",
            traditionalChinese: "已使用 \(displayCount) / \(limit) 個免費名額"
        )
    }

    func primaryCTATitle(language: SavvyClipLanguage) -> String {
        if let trialDays = selectedPlan?.freeTrialDays, trialDays > 0 {
            return language.localized(
                english: "Start \(trialDays)-day free trial",
                traditionalChinese: "開始 \(trialDays) 天免費試用"
            )
        }
        return language.localized(english: "Continue", traditionalChinese: "繼續")
    }

    func continueFreeTitle(language: SavvyClipLanguage) -> String {
        let limit = policy.freeSavedPlaceLimit
        return language.localized(
            english: "Continue with Free · \(limit) places",
            traditionalChinese: "繼續使用免費版・\(limit) 個地點"
        )
    }

    // MARK: - Lifecycle Actions

    func loadIfNeeded() async {
        guard !hasPresetPreviewState else { return }
        switch state {
        case .loaded, .purchasing, .purchased:
            return
        case .loading, .unavailable:
            await load()
        }
    }

    func load() async {
        guard !isPurchasing else { return }
        if client.currentTier == .pro {
            statusBanner = nil
            state = .purchased
            return
        }

        statusBanner = nil
        state = .loading

        do {
            let fetched = try await client.loadPlans()
            guard !Task.isCancelled else { return }

            if client.currentTier == .pro {
                state = .purchased
                return
            }

            let sorted = SavvyClipPaywallPlan.sortAnnualFirst(fetched, annualProductID: policy.annualProductID)
            guard let defaultPlan = sorted.first(where: { $0.id == policy.annualProductID })
                ?? sorted.first(where: \.isAnnual)
                ?? sorted.first else {
                state = .unavailable("Plans are unavailable right now.")
                return
            }

            state = .loaded(plans: sorted, selectedPlanID: defaultPlan.id)
        } catch is CancellationError {
            return
        } catch {
            let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            state = .unavailable(message.isEmpty ? "Plans are unavailable right now." : message)
        }
    }

    func retry() async {
        guard !isPurchasing, state != .purchased else { return }
        await load()
    }

    func selectPlan(_ planID: String) {
        guard case .loaded(let plans, let currentID) = state,
              plans.contains(where: { $0.id == planID }) else {
            return
        }
        if currentID != planID {
            state = .loaded(plans: plans, selectedPlanID: planID)
            statusBanner = nil
        }
    }

    @discardableResult
    func purchaseSelected() async -> Bool {
        guard case .loaded(let plans, let selectedPlanID) = state, !isRestoring else {
            return false
        }
        guard client.isPurchasingAvailable else {
            statusBanner = purchasingUnavailableBanner
            return false
        }

        statusBanner = nil
        state = .purchasing(plans: plans, selectedPlanID: selectedPlanID)

        let outcome = await client.purchase(productID: selectedPlanID)
        switch outcome {
        case .success:
            statusBanner = nil
            state = .purchased
            return true
        case .userCancelled:
            statusBanner = nil
            state = .loaded(plans: plans, selectedPlanID: selectedPlanID)
            return false
        case .pending:
            statusBanner = StatusBanner(
                kind: .info,
                english: "Waiting for approval. Savvy Pro will unlock once confirmed.",
                traditionalChinese: "等待核准中。核准後將自動開通 Savvy Pro。"
            )
            state = .loaded(plans: plans, selectedPlanID: selectedPlanID)
            return false
        case .failed(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = trimmed.isEmpty ? "Purchase could not be completed." : trimmed
            statusBanner = StatusBanner(
                kind: .error,
                english: fallback,
                traditionalChinese: fallback
            )
            state = .loaded(plans: plans, selectedPlanID: selectedPlanID)
            return false
        case .unavailable:
            statusBanner = purchasingUnavailableBanner
            state = .loaded(plans: plans, selectedPlanID: selectedPlanID)
            return false
        }
    }

    @discardableResult
    func restorePurchases() async -> Bool {
        guard !isPurchasing, !isRestoring, state != .purchased else { return false }
        guard client.isPurchasingAvailable else {
            statusBanner = StatusBanner(
                kind: .info,
                english: "Nothing to restore yet. Purchases are not open in this build.",
                traditionalChinese: "目前沒有可恢復的購買，此版本尚未開放訂閱購買。"
            )
            return false
        }

        isRestoring = true
        statusBanner = nil
        defer { isRestoring = false }

        let outcome = await client.restorePurchases()
        switch outcome {
        case .success:
            statusBanner = nil
            state = .purchased
            return true
        case .failed(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = trimmed.isEmpty ? "Restore could not be completed. Please try again." : trimmed
            statusBanner = StatusBanner(
                kind: .error,
                english: fallback,
                traditionalChinese: fallback
            )
            return false
        case .unavailable:
            statusBanner = StatusBanner(
                kind: .info,
                english: "Nothing to restore yet.",
                traditionalChinese: "目前沒有可恢復的購買。"
            )
            return false
        case .pending:
            statusBanner = StatusBanner(
                kind: .info,
                english: "Waiting for approval. Savvy Pro will unlock once confirmed.",
                traditionalChinese: "等待核准中。核准後將自動開通 Savvy Pro。"
            )
            return false
        case .userCancelled:
            statusBanner = nil
            return false
        }
    }

    private var purchasingUnavailableBanner: StatusBanner {
        let limit = policy.freeSavedPlaceLimit
        return StatusBanner(
            kind: .warning,
            english: "Savvy Pro isn't available for purchase yet. Your \(limit) free places are ready to use.",
            traditionalChinese: "Savvy Pro 尚未開放購買，你可以先免費收藏 \(limit) 個地點。"
        )
    }
}

// MARK: - QA Launch Argument Parser

/// Pure `#if DEBUG`-oriented QA launch mode resolver for `SAV-EClipApp`.
///
/// Returns `nil` when no `--qa-clip-*` argument is present so standard shared-link
/// invocations and existing `--uitest-clip-screen` screenshot tests are never intercepted.
nonisolated enum SavvyClipQALaunchMode: Equatable, Sendable {
    enum PreviewPaywallState: String, Equatable, Sendable {
        case loaded
        case loading
        case unavailable
        case purchased
    }

    case onboarding(flow: Bool, language: SavvyClipLanguage)
    case paywall(
        trigger: SavvyClipPaywallTrigger,
        previewState: PreviewPaywallState,
        language: SavvyClipLanguage
    )

    static func requestedLanguage(arguments: [String]) -> SavvyClipLanguage? {
        for (index, arg) in arguments.enumerated() {
            if arg.hasPrefix("--qa-lang=") {
                let raw = String(arg.dropFirst("--qa-lang=".count))
                return SavvyClipLanguage.parse(raw)
            }
            if arg == "--qa-lang", arguments.indices.contains(index + 1) {
                return SavvyClipLanguage.parse(arguments[index + 1])
            }
        }
        return nil
    }

    static func requestedPaywallState(arguments: [String]) -> PreviewPaywallState {
        for (index, arg) in arguments.enumerated() {
            if arg.hasPrefix("--qa-clip-paywall-state=") {
                let raw = String(arg.dropFirst("--qa-clip-paywall-state=".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                if let parsed = PreviewPaywallState(rawValue: raw) {
                    return parsed
                }
            }
            if arg == "--qa-clip-paywall-state", arguments.indices.contains(index + 1) {
                let raw = arguments[index + 1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if let parsed = PreviewPaywallState(rawValue: raw) {
                    return parsed
                }
            }
        }
        return .loaded
    }

    static func resolve(
        arguments: [String],
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> SavvyClipQALaunchMode? {
        let language = SavvyClipLanguage.resolved(
            arguments: arguments,
            preferredLanguages: preferredLanguages
        )
        let paywallState = requestedPaywallState(arguments: arguments)

        if arguments.contains("--qa-clip-onboarding-flow") {
            return .onboarding(flow: true, language: language)
        }
        if arguments.contains("--qa-clip-onboarding") {
            return .onboarding(flow: false, language: language)
        }
        if arguments.contains("--qa-clip-paywall-limit") {
            return .paywall(
                trigger: .savedPlaceLimit(currentCount: SavvyClipPolicyConfig.default.freeSavedPlaceLimit),
                previewState: paywallState,
                language: language
            )
        }
        if arguments.contains("--qa-clip-paywall-onboarding") {
            return .paywall(
                trigger: .onboardingOffer,
                previewState: paywallState,
                language: language
            )
        }
        if arguments.contains("--qa-clip-paywall") {
            return .paywall(
                trigger: .clipPreview,
                previewState: paywallState,
                language: language
            )
        }
        return nil
    }
}
