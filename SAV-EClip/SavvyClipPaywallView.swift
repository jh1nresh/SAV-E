import StoreKit
import SwiftUI

// MARK: - Live Policy & StoreKit 2 Bridge (SAVEClip target)

extension SavvyClipPolicyConfig {
    /// Live commercial policy sourced directly from `SAV-EShared/SAVEProAccessPolicy.swift`
    /// without mutating any policy flag.
    static var live: SavvyClipPolicyConfig {
        SavvyClipPolicyConfig(
            freeSavedPlaceLimit: SAVEProAccessPolicy.freeSavedPlaceLimit,
            annualProductID: SAVEProAccessPolicy.ProductID.annual,
            monthlyProductID: SAVEProAccessPolicy.ProductID.monthly,
            purchasingIsAvailable: SAVEProAccessPolicy.purchasingIsAvailable,
            showsAutomaticLaunchPaywall: SAVEProAccessPolicy.showsAutomaticLaunchPaywall,
            termsURL: SAVEProAccessPolicy.Legal.termsURL,
            privacyURL: SAVEProAccessPolicy.Legal.privacyURL,
            manageSubscriptionsURL: SAVEProAccessPolicy.Legal.manageSubscriptionsURL
        )
    }
}

/// Live StoreKit 2 client for `SAVEClip`.
///
/// Fetches dynamic storefront prices directly from `Product.products(for:)` and honors
/// `SAVEProAccessPolicy.purchasingIsAvailable`. Never hardcodes storefront pricing and
/// never grants Pro locally without verified StoreKit confirmation.
@MainActor
final class LiveSavvyClipPaywallStoreClient: SavvyClipPaywallStoreClient {
    private let policy: SavvyClipPolicyConfig
    private var loadedProducts: [Product] = []

    init(policy: SavvyClipPolicyConfig = .live) {
        self.policy = policy
    }

    var currentTier: SavvyClipTier {
        let cached = SavePlaceLimitHandoff.makeDefaults()
            .string(forKey: SavePlaceLimitHandoff.cachedTierKey)
        return cached == SaveProTier.pro.rawValue ? .pro : .free
    }

    var isPurchasingAvailable: Bool {
        policy.purchasingIsAvailable
    }

    func loadPlans() async throws -> [SavvyClipPaywallPlan] {
        do {
            let products = try await Product.products(for: policy.allProductIDs)
            loadedProducts = products
            let plans = SavvyClipPaywallPlan.from(products: products, policy: policy)
            if plans.isEmpty {
                throw SavvyClipPaywallLoadError.storeUnavailable("Plans are unavailable right now.")
            }
            return plans
        } catch let error as SavvyClipPaywallLoadError {
            throw error
        } catch {
            throw SavvyClipPaywallLoadError.storeUnavailable("Could not load subscription options.")
        }
    }

    func purchase(productID: String) async -> SavvyClipPurchaseOutcome {
        guard isPurchasingAvailable else { return .unavailable }
        guard policy.allProductIDs.contains(productID),
              let product = loadedProducts.first(where: { $0.id == productID }) else {
            return .unavailable
        }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    return .failed("Apple could not verify this purchase. Please try Restore Purchases.")
                }
                await transaction.finish()
                return .success
            case .userCancelled:
                return .userCancelled
            case .pending:
                return .pending
            @unknown default:
                return .failed("Unrecognized purchase result.")
            }
        } catch {
            return .failed("Purchase could not be completed.")
        }
    }

    func restorePurchases() async -> SavvyClipPurchaseOutcome {
        guard isPurchasingAvailable else { return .unavailable }
        do {
            try await AppStore.sync()
            let now = Date()
            for await result in Transaction.currentEntitlements {
                if case .verified(let transaction) = result,
                   policy.allProductIDs.contains(transaction.productID),
                   transaction.revocationDate == nil,
                   (transaction.expirationDate.map { $0 > now } ?? true) {
                    return .success
                }
            }
            return .failed("No active Savvy Pro subscription was found for this Apple account.")
        } catch {
            return .failed("Restore could not be completed. Please try again.")
        }
    }
}

// MARK: - App Clip Paywall View

/// Cohesive App Clip Savvy Pro paywall in Savvy's current `SavvyClipBrandUI` visual system
/// (adaptive Light + Dark, SF Pro Rounded, Liquid Glass controls, Zero-Ad Emerald accents).
///
/// Honors commercial truth: Free = `SavvyClipPolicyConfig.default.freeSavedPlaceLimit` saved places, Pro = Unlimited saved places.
/// Never hardcodes storefront pricing, stays strictly truthful to saved-place limits, and offers
/// an App Clip-native `SKOverlay` full-app install handoff.
struct SavvyClipPaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var viewModel: SavvyClipPaywallViewModel
    @State private var language: SavvyClipLanguage
    @State private var presentsAppOverlay = false

    private let isFullAppInstalled: Bool
    private let onDismiss: (() -> Void)?
    private let onPurchaseSuccess: (() -> Void)?

    init(
        trigger: SavvyClipPaywallTrigger = .clipPreview,
        initialLanguage: SavvyClipLanguage = SavvyClipLanguage.resolved(),
        storeClient: (any SavvyClipPaywallStoreClient)? = nil,
        isFullAppInstalled: Bool = ClipFullApp.isInstalled,
        onDismiss: (() -> Void)? = nil,
        onPurchaseSuccess: (() -> Void)? = nil
    ) {
        let policy = SavvyClipPolicyConfig.live
        _viewModel = State(
            initialValue: SavvyClipPaywallViewModel(
                trigger: trigger,
                client: storeClient ?? LiveSavvyClipPaywallStoreClient(policy: policy),
                policy: policy
            )
        )
        _language = State(initialValue: initialLanguage)
        self.isFullAppInstalled = isFullAppInstalled
        self.onDismiss = onDismiss
        self.onPurchaseSuccess = onPurchaseSuccess
    }

    var body: some View {
        ZStack {
            SavvyClipBrandUI.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if case .purchased = viewModel.state {
                            purchasedCard
                                .padding(.top, 8)
                        } else {
                            heroVignette

                            headerSection

                            valuePropsCard

                            offerSection

                            if let banner = viewModel.statusBanner {
                                statusBannerView(banner)
                            }

                            if !isFullAppInstalled {
                                fullAppInstallCard
                            }

                            legalFooter
                                .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 480)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomActionDock
            }
        }
        .foregroundStyle(SavvyClipBrandUI.ink)
        .background {
            SavvyClipAppOverlayHost(isPresented: $presentsAppOverlay)
        }
        .interactiveDismissDisabled(viewModel.isDismissDisabled)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clipPaywall.root")
        .task {
            await viewModel.loadIfNeeded()
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 10) {
            SavvyClipWordmarkView(showsProBadge: true)

            Spacer(minLength: 8)

            Button(action: dismissPaywall) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(SavvyClipBrandUI.ink)
                    .frame(width: SavvyClipBrandLayout.minTap, height: SavvyClipBrandLayout.minTap)
                    .savvyClipGlassControl(in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isDismissDisabled)
            .opacity(viewModel.isDismissDisabled ? 0.35 : 1)
            .accessibilityIdentifier("clipPaywall.close")
            .accessibilityLabel(language.localized(english: "Close", traditionalChinese: "關閉"))
        }
        .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    // MARK: - Editorial Hero Vignette

    private var heroVignette: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    SavvyClipZeroAdPill(language: language)

                    Text(language.localized(
                        english: "Unlimited Gallery & Map",
                        traditionalChinese: "無限相片牆與城市地圖"
                    ))
                    .font(SavvyClipBrandType.headline)
                    .foregroundStyle(SavvyClipBrandUI.ink)
                    .fixedSize(horizontal: false, vertical: true)

                    Text(language.localized(
                        english: "Keep every place, source link, and walk memory together.",
                        traditionalChinese: "把每個地點、原始貼文與散步記憶收在同一座相片牆。"
                    ))
                    .font(SavvyClipBrandType.caption2)
                    .foregroundStyle(SavvyClipBrandUI.muted)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Layered illuminated gallery frames + ∞ Pro seal
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(SavvyClipBrandUI.galleryNight)
                        .frame(width: 74, height: 70)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(SavvyClipBrandUI.stampBrass, lineWidth: 2)
                        )
                        .rotationEffect(.degrees(-6))
                        .offset(x: -5, y: 2)

                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [SavvyClipBrandUI.brand, SavvyClipBrandUI.darkTabFill],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 68, height: 64)
                        .overlay {
                            VStack(spacing: 1) {
                                Text("∞")
                                    .font(.system(size: 24, weight: .black, design: .rounded))
                                    .foregroundStyle(SavvyClipBrandUI.actionInk)
                                Text(language.localized(english: "PLACES", traditionalChinese: "無限收藏"))
                                    .font(.system(size: 8, weight: .black, design: .rounded))
                                    .tracking(0.6)
                                    .foregroundStyle(SavvyClipBrandUI.actionInk.opacity(0.92))
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                        )
                        .rotationEffect(.degrees(5))
                        .offset(x: 6, y: -2)
                }
                .frame(width: 86, height: 76)
                .accessibilityHidden(true)
            }

            if let limitBadge = viewModel.limitBadgeText(language: language) {
                HStack(spacing: 6) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(SavvyClipBrandUI.brand)
                    Text(limitBadge)
                        .font(SavvyClipBrandType.caption)
                        .monospacedDigit()
                        .foregroundStyle(SavvyClipBrandUI.brand)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(SavvyClipBrandUI.soft, in: Capsule())
                .accessibilityIdentifier("clipPaywall.limitBadge")
            }
        }
        .padding(14)
        .savvyClipCard(cornerRadius: 20)
    }

    // MARK: - Header & Value Props

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(viewModel.headline(language: language))
                .font(.system(.title, design: .rounded, weight: .black))
                .foregroundStyle(SavvyClipBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("clipPaywall.headline")

            Text(viewModel.subtitle(language: language))
                .font(SavvyClipBrandType.subheadline)
                .monospacedDigit()
                .foregroundStyle(SavvyClipBrandUI.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("clipPaywall.subtitle")
        }
    }

    private var valuePropsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            valueRow(
                symbol: "infinity",
                tint: SavvyClipBrandUI.brand,
                fill: SavvyClipBrandUI.soft,
                title: language.localized(
                    english: "Unlimited saved places beyond \(viewModel.policy.freeSavedPlaceLimit)",
                    traditionalChinese: "突破 \(viewModel.policy.freeSavedPlaceLimit) 個上限，無限收藏地點"
                )
            )

            valueRow(
                symbol: "checkmark.shield.fill",
                tint: SavvyClipBrandUI.consensusInk,
                fill: SavvyClipBrandUI.consensusSurface,
                title: language.localized(
                    english: "Ad-free consensus & original IG / Threads / XHS links kept together",
                    traditionalChinese: "無業配共識與 IG / Threads / 小紅書原始來源一起保存"
                )
            )

            valueRow(
                symbol: "photo.on.rectangle.angled",
                tint: SavvyClipBrandUI.brand,
                fill: SavvyClipBrandUI.soft,
                title: language.localized(
                    english: "Private Gallery Wall, Map & Your Walk synced to your account",
                    traditionalChinese: "私人相片牆、地圖與散步足跡，隨帳號同步保存"
                )
            )

            Divider()
                .overlay(SavvyClipBrandUI.ink.opacity(0.08))
                .padding(.vertical, 1)

            tierComparisonStrip
        }
        .padding(14)
        .savvyClipCard(cornerRadius: 20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clipPaywall.values")
    }

    private func valueRow(symbol: String, tint: Color, fill: Color, title: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(fill, in: Circle())
                .accessibilityHidden(true)

            Text(title)
                .font(SavvyClipBrandType.caption)
                .monospacedDigit()
                .foregroundStyle(SavvyClipBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var tierComparisonStrip: some View {
        HStack(spacing: 8) {
            tierPill(
                label: language.localized(english: "Free", traditionalChinese: "免費版"),
                value: language.localized(
                    english: "\(viewModel.policy.freeSavedPlaceLimit) places",
                    traditionalChinese: "\(viewModel.policy.freeSavedPlaceLimit) 個地點"
                ),
                highlighted: false
            )

            tierPill(
                label: "Savvy Pro",
                value: language.localized(english: "Unlimited", traditionalChinese: "無限收藏"),
                highlighted: true
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("clipPaywall.comparison")
    }

    private func tierPill(label: String, value: String, highlighted: Bool) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(SavvyClipBrandType.caption2)
                .foregroundStyle(highlighted ? SavvyClipBrandUI.brand : SavvyClipBrandUI.muted)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(SavvyClipBrandType.subheadlineSemibold)
                .monospacedDigit()
                .foregroundStyle(SavvyClipBrandUI.ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(
            highlighted ? SavvyClipBrandUI.soft : SavvyClipBrandUI.canvas.opacity(0.65),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    highlighted ? SavvyClipBrandUI.brand.opacity(0.45) : SavvyClipBrandUI.ink.opacity(0.06),
                    lineWidth: 1
                )
        )
    }

    // MARK: - Offer States & Sticky Bottom Action Dock

    @ViewBuilder
    private var offerSection: some View {
        switch viewModel.state {
        case .loading:
            loadingCard

        case .unavailable(let message):
            unavailableCard(message: message)

        case .loaded(let plans, let selectedPlanID),
             .purchasing(let plans, let selectedPlanID):
            VStack(spacing: 10) {
                ForEach(plans) { plan in
                    planCard(
                        plan: plan,
                        isSelected: plan.id == selectedPlanID,
                        isDisabled: viewModel.isPurchasing || viewModel.isRestoring
                    )
                }
            }

        case .purchased:
            EmptyView()
        }
    }

    @ViewBuilder
    private var bottomActionDock: some View {
        switch viewModel.state {
        case .loaded, .purchasing:
            VStack(spacing: 4) {
                SavvyClipPrimaryCTAButton(
                    title: viewModel.isPurchasing
                        ? language.localized(english: "Confirming…", traditionalChinese: "確認中…")
                        : viewModel.primaryCTATitle(language: language),
                    isLoading: viewModel.isPurchasing,
                    isDisabled: viewModel.isRestoring,
                    trailingSymbol: "arrow.right",
                    action: handlePurchase
                )
                .accessibilityIdentifier("clipPaywall.cta")

                continueFreeButton
            }
            .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .background {
                SavvyClipBrandUI.canvas
                    .ignoresSafeArea(edges: .bottom)
            }
            .overlay(alignment: .top) {
                dockTopHairline
            }

        case .unavailable:
            VStack(spacing: 4) {
                SavvyClipPrimaryCTAButton(
                    title: language.localized(english: "Try again", traditionalChinese: "再試一次"),
                    trailingSymbol: "arrow.clockwise"
                ) {
                    SavvyClipHaptics.tap()
                    Task { await viewModel.retry() }
                }
                .accessibilityIdentifier("clipPaywall.retry")

                continueFreeButton
            }
            .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .background {
                SavvyClipBrandUI.canvas
                    .ignoresSafeArea(edges: .bottom)
            }
            .overlay(alignment: .top) {
                dockTopHairline
            }

        case .loading:
            VStack(spacing: 0) {
                continueFreeButton
            }
            .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .background {
                SavvyClipBrandUI.canvas
                    .ignoresSafeArea(edges: .bottom)
            }
            .overlay(alignment: .top) {
                dockTopHairline
            }

        case .purchased:
            EmptyView()
        }
    }

    private var dockTopHairline: some View {
        Rectangle()
            .fill(SavvyClipBrandUI.ink.opacity(0.07))
            .frame(height: 1)
    }

    private var loadingCard: some View {
        HStack(spacing: 12) {
            ProgressView()
                .tint(SavvyClipBrandUI.brand)
            Text(language.localized(
                english: "Loading subscription options…",
                traditionalChinese: "正在載入訂閱方案…"
            ))
            .font(SavvyClipBrandType.subheadline)
            .foregroundStyle(SavvyClipBrandUI.muted)
            Spacer(minLength: 0)
        }
        .padding(18)
        .savvyClipCard(cornerRadius: SavvyClipBrandLayout.planRadius)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("clipPaywall.loading")
    }

    private func unavailableCard(message: String) -> some View {
        let headingEn = "Plans are unavailable right now"
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDuplicate = trimmed.isEmpty
            || trimmed.caseInsensitiveCompare(headingEn) == .orderedSame
            || trimmed.caseInsensitiveCompare("\(headingEn).") == .orderedSame
        let bodyEn = isDuplicate
            ? "Check your connection and try again, or continue with Free (\(viewModel.policy.freeSavedPlaceLimit) places)."
            : trimmed

        return VStack(alignment: .leading, spacing: 6) {
            Text(language.localized(
                english: headingEn,
                traditionalChinese: "目前無法載入訂閱方案"
            ))
            .font(SavvyClipBrandType.headline)
            .foregroundStyle(SavvyClipBrandUI.ink)

            Text(language.localized(
                english: bodyEn,
                traditionalChinese: "請檢查網路連線後再試一次。你仍可免費收藏 \(viewModel.policy.freeSavedPlaceLimit) 個地點。"
            ))
            .font(SavvyClipBrandType.subheadline)
            .foregroundStyle(SavvyClipBrandUI.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .savvyClipCard(cornerRadius: SavvyClipBrandLayout.planRadius)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("clipPaywall.unavailable")
    }

    private func planCard(
        plan: SavvyClipPaywallPlan,
        isSelected: Bool,
        isDisabled: Bool
    ) -> some View {
        let hasBadges = plan.isBestValue || plan.savingsPercent != nil

        return Button {
            SavvyClipHaptics.select()
            if reduceMotion {
                viewModel.selectPlan(plan.id)
            } else {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                    viewModel.selectPlan(plan.id)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if hasBadges {
                    HStack(spacing: 6) {
                        if plan.isBestValue {
                            Text(language.localized(english: "Best value", traditionalChinese: "最划算"))
                                .font(SavvyClipBrandType.caption2)
                                .foregroundStyle(SavvyClipBrandUI.brand)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(SavvyClipBrandUI.soft, in: Capsule())
                        }

                        if let savingsPercent = plan.savingsPercent {
                            Text(language.localized(
                                english: "Save \(savingsPercent)%",
                                traditionalChinese: "省 \(savingsPercent)%"
                            ))
                            .font(SavvyClipBrandType.caption2)
                            .monospacedDigit()
                            .foregroundStyle(SavvyClipBrandUI.consensusInk)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(SavvyClipBrandUI.consensusSurface, in: Capsule())
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 32)
                }

                HStack(alignment: .center, spacing: 10) {
                    ZStack {
                        if isSelected {
                            Circle()
                                .fill(SavvyClipBrandUI.brand)
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .black))
                                .foregroundStyle(SavvyClipBrandUI.actionInk)
                        } else {
                            Circle()
                                .strokeBorder(SavvyClipBrandUI.ink.opacity(0.24), lineWidth: 1.8)
                        }
                    }
                    .frame(width: 22, height: 22)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(planTitle(plan))
                            .font(SavvyClipBrandType.headline)
                            .foregroundStyle(SavvyClipBrandUI.ink)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if let trialDays = plan.freeTrialDays, trialDays > 0 {
                            Text(language.localized(
                                english: "\(trialDays)-day free trial included",
                                traditionalChinese: "含 \(trialDays) 天免費試用"
                            ))
                            .font(SavvyClipBrandType.caption2)
                            .monospacedDigit()
                            .foregroundStyle(SavvyClipBrandUI.brand)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        }
                    }
                    .layoutPriority(1)

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(plan.displayPrice)
                                .font(SavvyClipBrandType.title3)
                                .monospacedDigit()
                                .foregroundStyle(SavvyClipBrandUI.ink)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Text(shortPeriodSuffix(plan))
                                .font(SavvyClipBrandType.caption2)
                                .foregroundStyle(SavvyClipBrandUI.muted)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        if let monthlyEquivalent = plan.monthlyEquivalentPrice {
                            Text(language.localized(
                                english: "\(monthlyEquivalent)/mo",
                                traditionalChinese: "約 \(monthlyEquivalent)/月"
                            ))
                            .font(SavvyClipBrandType.caption2)
                            .monospacedDigit()
                            .foregroundStyle(SavvyClipBrandUI.muted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }

                Text(renewalDisclosure(plan))
                    .font(SavvyClipBrandType.caption2)
                    .monospacedDigit()
                    .foregroundStyle(SavvyClipBrandUI.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 32)
                    .accessibilityIdentifier("clipPaywall.renewal.\(plan.id)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .savvyClipCard(cornerRadius: SavvyClipBrandLayout.planRadius, isSelected: isSelected)
            .contentShape(RoundedRectangle(cornerRadius: SavvyClipBrandLayout.planRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("clipPaywall.plan.\(plan.id)")
    }

    private var continueFreeButton: some View {
        Button(action: dismissPaywall) {
            Text(viewModel.continueFreeTitle(language: language))
                .font(SavvyClipBrandType.subheadlineSemibold)
                .monospacedDigit()
                .foregroundStyle(SavvyClipBrandUI.muted)
                .frame(maxWidth: .infinity, minHeight: SavvyClipBrandLayout.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isDismissDisabled)
        .opacity(viewModel.isDismissDisabled ? 0.35 : 1)
        .accessibilityIdentifier("clipPaywall.continueFree")
    }

    // MARK: - Status Banner, Full-App Handoff & Purchased State

    private func statusBannerView(_ banner: SavvyClipPaywallViewModel.StatusBanner) -> some View {
        let fg: Color
        let bg: Color
        let icon: String
        switch banner.kind {
        case .info:
            fg = SavvyClipBrandUI.brand
            bg = SavvyClipBrandUI.soft
            icon = "clock.fill"
        case .warning:
            fg = SavvyClipBrandUI.warningInk
            bg = SavvyClipBrandUI.warningSurface
            icon = "info.circle.fill"
        case .error:
            fg = SavvyClipBrandUI.errorInk
            bg = SavvyClipBrandUI.errorSurface
            icon = "exclamationmark.triangle.fill"
        }

        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(fg)
                .padding(.top, 2)
                .accessibilityHidden(true)

            Text(banner.localized(for: language))
                .font(SavvyClipBrandType.caption)
                .foregroundStyle(fg)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(bg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("clipPaywall.statusBanner")
    }

    private var fullAppInstallCard: some View {
        Button {
            SavvyClipHaptics.tap()
            presentsAppOverlay = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(SavvyClipBrandUI.brand)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(language.localized(
                        english: "Get the Full Savvy App",
                        traditionalChinese: "下載完整版 Savvy App"
                    ))
                    .font(SavvyClipBrandType.subheadlineSemibold)
                    .foregroundStyle(SavvyClipBrandUI.ink)

                    Text(language.localized(
                        english: "Sync your places and Pro membership across devices.",
                        traditionalChinese: "完整同步你的地點收藏與 Savvy Pro 會員資格。"
                    ))
                    .font(SavvyClipBrandType.caption2)
                    .foregroundStyle(SavvyClipBrandUI.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(language.localized(english: "Install", traditionalChinese: "下載"))
                    .font(SavvyClipBrandType.caption)
                    .foregroundStyle(SavvyClipBrandUI.actionInk)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(SavvyClipBrandUI.brand, in: Capsule())
            }
            .padding(14)
            .frame(minHeight: SavvyClipBrandLayout.minTap)
            .background(SavvyClipBrandUI.soft.opacity(colorScheme == .dark ? 0.72 : 0.8), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(SavvyClipBrandUI.brand.opacity(0.22), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("clipPaywall.getFullApp")
    }

    private var purchasedCard: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(SavvyClipBrandUI.soft)
                    .frame(width: 86, height: 86)
                Circle()
                    .fill(SavvyClipBrandUI.brand)
                    .frame(width: 64, height: 64)
                Image(systemName: "checkmark")
                    .font(.system(size: 28, weight: .black, design: .rounded))
                    .foregroundStyle(SavvyClipBrandUI.actionInk)
            }
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(language.localized(
                    english: "Savvy Pro is active",
                    traditionalChinese: "Savvy Pro 已開通"
                ))
                .font(SavvyClipBrandType.title)
                .foregroundStyle(SavvyClipBrandUI.ink)
                .multilineTextAlignment(.center)

                Text(language.localized(
                    english: "Your private Gallery Wall and map now hold unlimited saved places.",
                    traditionalChinese: "你的私人相片牆與城市地圖現在可以無限收藏地點。"
                ))
                .font(SavvyClipBrandType.body)
                .foregroundStyle(SavvyClipBrandUI.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }

            if !isFullAppInstalled {
                fullAppInstallCard
            }

            SavvyClipPrimaryCTAButton(
                title: language.localized(english: "Done", traditionalChinese: "完成"),
                trailingSymbol: "checkmark",
                action: dismissPaywall
            )
            .accessibilityIdentifier("clipPaywall.purchasedDone")
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .savvyClipCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clipPaywall.purchased")
    }

    // MARK: - Legal Footer

    private var legalFooter: some View {
        VStack(spacing: 8) {
            Text(language.localized(
                english: "Payment is charged to your Apple Account. Subscriptions renew automatically unless cancelled at least 24 hours before the current period ends. Manage or cancel anytime in Settings.",
                traditionalChinese: "款項將由你的 Apple 帳號扣款。除非在目前週期結束前至少 24 小時取消，否則訂閱會自動續訂。你可隨時在「設定」中管理或取消。"
            ))
            .font(SavvyClipBrandType.caption2)
            .foregroundStyle(SavvyClipBrandUI.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button(action: handleRestore) {
                    HStack(spacing: 6) {
                        if viewModel.isRestoring {
                            ProgressView()
                                .controlSize(.small)
                                .tint(SavvyClipBrandUI.muted)
                        }
                        Text(language.localized(
                            english: "Restore Purchases",
                            traditionalChinese: "恢復購買"
                        ))
                    }
                    .font(SavvyClipBrandType.caption)
                    .foregroundStyle(SavvyClipBrandUI.muted)
                    .frame(minHeight: SavvyClipBrandLayout.minTap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isPurchasing || viewModel.isRestoring)
                .accessibilityIdentifier("clipPaywall.restore")

                footerDot

                if let termsURL = URL(string: viewModel.policy.termsURL) {
                    Link(destination: termsURL) {
                        Text(language.localized(english: "Terms", traditionalChinese: "使用條款"))
                            .font(SavvyClipBrandType.caption)
                            .foregroundStyle(SavvyClipBrandUI.muted)
                            .frame(minHeight: SavvyClipBrandLayout.minTap)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("clipPaywall.terms")
                }

                footerDot

                if let privacyURL = URL(string: viewModel.policy.privacyURL) {
                    Link(destination: privacyURL) {
                        Text(language.localized(english: "Privacy", traditionalChinese: "隱私政策"))
                            .font(SavvyClipBrandType.caption)
                            .foregroundStyle(SavvyClipBrandUI.muted)
                            .frame(minHeight: SavvyClipBrandLayout.minTap)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("clipPaywall.privacy")
                }
            }
            .tint(SavvyClipBrandUI.muted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clipPaywall.legal")
    }

    private var footerDot: some View {
        Text("·")
            .font(SavvyClipBrandType.caption)
            .foregroundStyle(SavvyClipBrandUI.muted.opacity(0.6))
            .accessibilityHidden(true)
    }

    // MARK: - Helpers & Actions

    private func planTitle(_ plan: SavvyClipPaywallPlan) -> String {
        plan.isAnnual
            ? language.localized(english: "Annual", traditionalChinese: "年費方案")
            : language.localized(english: "Monthly", traditionalChinese: "月費方案")
    }

    private func shortPeriodSuffix(_ plan: SavvyClipPaywallPlan) -> String {
        switch plan.renewalPeriodUnit {
        case .year: return language.localized(english: "/ yr", traditionalChinese: "/ 年")
        case .month: return language.localized(english: "/ mo", traditionalChinese: "/ 月")
        case .week: return language.localized(english: "/ wk", traditionalChinese: "/ 週")
        case .day: return language.localized(english: "/ day", traditionalChinese: "/ 天")
        }
    }

    private func renewalDisclosure(_ plan: SavvyClipPaywallPlan) -> String {
        let count = plan.renewalPeriodCount
        let englishUnit: String
        let zhUnit: String
        switch plan.renewalPeriodUnit {
        case .day:
            englishUnit = count == 1 ? "day" : "days"
            zhUnit = "天"
        case .week:
            englishUnit = count == 1 ? "week" : "weeks"
            zhUnit = "週"
        case .month:
            englishUnit = count == 1 ? "month" : "months"
            zhUnit = "個月"
        case .year:
            englishUnit = count == 1 ? "year" : "years"
            zhUnit = "年"
        }

        let englishPeriod = count == 1 ? englishUnit : "\(count) \(englishUnit)"
        let zhPeriod = "\(count) \(zhUnit)"

        if let trialDays = plan.freeTrialDays, trialDays > 0 {
            return language.localized(
                english: "Free for \(trialDays) days, then \(plan.displayPrice) per \(englishPeriod). Auto-renews; cancel anytime.",
                traditionalChinese: "免費試用 \(trialDays) 天，之後每 \(zhPeriod) \(plan.displayPrice)。自動續訂，可隨時取消。"
            )
        }
        return language.localized(
            english: "Auto-renews at \(plan.displayPrice) per \(englishPeriod). Cancel anytime.",
            traditionalChinese: "每 \(zhPeriod)以 \(plan.displayPrice) 自動續訂，可隨時取消。"
        )
    }

    private func dismissPaywall() {
        guard !viewModel.isDismissDisabled else { return }
        SavvyClipHaptics.tap()
        onDismiss?()
        dismiss()
    }

    private func handlePurchase() {
        SavvyClipHaptics.tap()
        Task {
            let succeeded = await viewModel.purchaseSelected()
            if succeeded {
                SavvyClipHaptics.stamp()
                onPurchaseSuccess?()
            } else if viewModel.statusBanner?.kind == .error {
                SavvyClipHaptics.warning()
            }
        }
    }

    private func handleRestore() {
        SavvyClipHaptics.tap()
        Task {
            let restored = await viewModel.restorePurchases()
            if restored {
                SavvyClipHaptics.stamp()
                onPurchaseSuccess?()
            } else if viewModel.statusBanner?.kind == .error {
                SavvyClipHaptics.warning()
            }
        }
    }
}

// MARK: - DEBUG QA Host View (for SAV-EClipApp.swift wiring)

#if DEBUG
/// Lightweight QA host wired by `SAV-EClipApp.swift` when `--qa-clip-*` arguments are passed.
struct SavvyClipQALaunchView: View {
    let mode: SavvyClipQALaunchMode
    @State private var showsPaywallFromOnboarding = false
    @State private var dismissedToClipContent = false

    var body: some View {
        if dismissedToClipContent {
            ClipContentView()
        } else {
            switch mode {
            case .onboarding(let flow, let language):
                SavvyClipOnboardingView(
                    initialLanguage: language,
                    showsProPreviewOption: true,
                    isFullAppInstalled: false,
                    onRequestPaywall: {
                        showsPaywallFromOnboarding = true
                    },
                    onDismiss: {
                        if flow {
                            dismissedToClipContent = true
                        }
                    }
                )
                .fullScreenCover(isPresented: $showsPaywallFromOnboarding) {
                    SavvyClipPaywallView(
                        trigger: .onboardingOffer,
                        initialLanguage: language,
                        storeClient: SavvyClipPaywallPreviewClient.loaded,
                        isFullAppInstalled: false,
                        onDismiss: {
                            showsPaywallFromOnboarding = false
                        },
                        onPurchaseSuccess: {
                            showsPaywallFromOnboarding = false
                        }
                    )
                }

            case .paywall(let trigger, let previewState, let language):
                SavvyClipPaywallView(
                    trigger: trigger,
                    initialLanguage: language,
                    storeClient: previewClient(for: previewState),
                    isFullAppInstalled: false,
                    onDismiss: {
                        dismissedToClipContent = true
                    },
                    onPurchaseSuccess: {
                        dismissedToClipContent = true
                    }
                )
            }
        }
    }

    private func previewClient(for state: SavvyClipQALaunchMode.PreviewPaywallState) -> SavvyClipPaywallPreviewClient {
        switch state {
        case .loaded: return .loaded
        case .loading: return .loading
        case .unavailable: return .unavailable
        case .purchased: return .purchased
        }
    }
}

#Preview("Clip Paywall · EN Light") {
    SavvyClipPaywallView(
        trigger: .clipPreview,
        initialLanguage: .english,
        storeClient: SavvyClipPaywallPreviewClient.loaded,
        isFullAppInstalled: false
    )
}

#Preview("Clip Paywall · Free-Place Limit (Dark)") {
    SavvyClipPaywallView(
        trigger: .savedPlaceLimit(currentCount: SavvyClipPolicyConfig.default.freeSavedPlaceLimit),
        initialLanguage: .traditionalChinese,
        storeClient: SavvyClipPaywallPreviewClient.loaded,
        isFullAppInstalled: false
    )
    .preferredColorScheme(.dark)
}

#Preview("Clip Paywall · Purchased") {
    SavvyClipPaywallView(
        trigger: .clipPreview,
        initialLanguage: .english,
        storeClient: SavvyClipPaywallPreviewClient.purchased,
        isFullAppInstalled: false
    )
}
#endif
