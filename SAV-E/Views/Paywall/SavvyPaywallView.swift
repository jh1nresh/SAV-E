import SwiftUI

/// Modern adaptive Light + Dark `SaveBrandUI` Savvy Pro paywall.
///
/// Honors commercial truth: Free = `SAVEProAccessPolicy.freeSavedPlaceLimit` saved places; Pro = Unlimited saved places.
/// Never auto-presents at launch, never grants Pro locally without StoreKit + backend
/// confirmation, and never hardcodes storefront pricing in production UI.
struct SavvyPaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var viewModel: SavvyPaywallViewModel

    private let onDismiss: (() -> Void)?
    private let onPurchaseSuccess: (() -> Void)?

    init(
        trigger: SavvyPaywallTrigger,
        storeClient: (any SavvyPaywallStoreClient)? = nil,
        onDismiss: (() -> Void)? = nil,
        onPurchaseSuccess: (() -> Void)? = nil
    ) {
        _viewModel = State(
            initialValue: SavvyPaywallViewModel(
                trigger: trigger,
                client: storeClient
            )
        )
        self.onDismiss = onDismiss
        self.onPurchaseSuccess = onPurchaseSuccess
    }

    var body: some View {
        ZStack {
            SaveBrandUI.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                SavvyPaywallTopBar(
                    isDismissDisabled: viewModel.isDismissDisabled,
                    onClose: dismissPaywall
                )

                ScrollView {
                    VStack(alignment: .leading, spacing: SaveSpace.sm) {
                        if case .purchased = viewModel.state {
                            SavvyPaywallPurchasedCard(onDone: dismissPaywall)
                                .padding(.top, SaveSpace.sm)
                        } else {
                            SavvyPaywallHeroVignette(
                                limitBadgeText: viewModel.limitBadgeText(language: languageSettings.language)
                            )

                            headerSection

                            SavvyPaywallValueCard()

                            offerSection

                            if let banner = viewModel.statusBanner {
                                SavvyPaywallStatusBanner(banner: banner)
                            }

                            SavvyPaywallLegalFooter(
                                isRestoring: viewModel.isRestoring,
                                isDisabled: viewModel.isPurchasing,
                                onRestore: handleRestore
                            )
                            .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, SaveLayout.screenMargin)
                    .padding(.top, 4)
                    .padding(.bottom, SaveSpace.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    stickyBottomDock
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("savvyPaywall.scroll")
        }
        .foregroundStyle(SaveBrandUI.ink)
        .presentationBackground(SaveBrandUI.canvas)
        .interactiveDismissDisabled(viewModel.isDismissDisabled)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("savvyPaywall.root")
        .task {
            await viewModel.loadIfNeeded()
        }
    }

    // MARK: - Sticky Bottom Action Dock

    @ViewBuilder
    private var stickyBottomDock: some View {
        switch viewModel.state {
        case .loaded, .purchasing:
            dockContainer {
                primaryCTAButton
                continueFreeButton
            }

        case .unavailable:
            dockContainer {
                retryButton
                continueFreeButton
            }

        case .loading:
            dockContainer {
                continueFreeButton
            }

        case .purchased:
            EmptyView()
        }
    }

    private func dockContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 4) {
            content()
        }
        .padding(.horizontal, SaveLayout.screenMargin)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(SaveBrandUI.canvas)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(SaveBrandUI.ink.opacity(colorScheme == .dark ? 0.14 : 0.07))
                .frame(height: 1)
        }
    }

    // MARK: - Sections

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(viewModel.headline(language: languageSettings.language))
                .font(.system(.title, design: .rounded, weight: .black))
                .foregroundStyle(SaveBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("savvyPaywall.headline")

            Text(viewModel.subtitle(language: languageSettings.language))
                .font(.system(.subheadline, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(SaveBrandUI.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("savvyPaywall.subtitle")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var offerSection: some View {
        switch viewModel.state {
        case .loading:
            loadingSection

        case .unavailable(let message):
            unavailableSection(message: message)

        case .loaded(let plans, let selectedPlanID),
             .purchasing(let plans, let selectedPlanID):
            VStack(spacing: 10) {
                ForEach(plans) { plan in
                    SavvyPaywallPlanCard(
                        plan: plan,
                        isSelected: plan.id == selectedPlanID,
                        isDisabled: viewModel.isPurchasing || viewModel.isRestoring,
                        onSelect: {
                            SaveHaptics.select()
                            if reduceMotion {
                                viewModel.selectPlan(plan.id)
                            } else {
                                withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
                                    viewModel.selectPlan(plan.id)
                                }
                            }
                        }
                    )
                }
            }

        case .purchased:
            EmptyView()
        }
    }

    private var loadingSection: some View {
        HStack(spacing: SaveSpace.sm) {
            ProgressView()
                .tint(SaveBrandUI.brand)
            Text(languageSettings.localized(
                english: "Loading subscription options…",
                traditionalChinese: "正在載入訂閱方案…"
            ))
            .font(.system(.subheadline, design: .rounded, weight: .medium))
            .foregroundStyle(SaveBrandUI.muted)
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(SaveBrandUI.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(SavvyPaywallColors.cardBorder(colorScheme), lineWidth: 1)
        )
        .shadow(color: SavvyPaywallColors.cardShadow(colorScheme), radius: 12, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("savvyPaywall.loading")
    }

    private func unavailableSection(message: String) -> some View {
        let headingEnglish = "Plans are unavailable right now"
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDuplicateHeading = trimmed.isEmpty
            || trimmed.caseInsensitiveCompare(headingEnglish) == .orderedSame
            || trimmed.caseInsensitiveCompare("\(headingEnglish).") == .orderedSame

        let englishBody = isDuplicateHeading
            ? "Check your connection and try again, or continue with Free (\(SAVEProAccessPolicy.freeSavedPlaceLimit) places)."
            : "\(trimmed) Check your connection or continue with Free (\(SAVEProAccessPolicy.freeSavedPlaceLimit) places)."

        return VStack(alignment: .leading, spacing: SaveSpace.xs) {
            HStack(spacing: SaveSpace.xs) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand)
                Text(languageSettings.localized(
                    english: headingEnglish,
                    traditionalChinese: "目前無法載入訂閱方案"
                ))
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(SaveBrandUI.ink)
            }

            Text(languageSettings.localized(
                english: englishBody,
                traditionalChinese: "請檢查網路連線後再試一次，或先使用免費版（\(SAVEProAccessPolicy.freeSavedPlaceLimit) 個地點）。"
            ))
            .font(.system(.subheadline, design: .rounded))
            .foregroundStyle(SaveBrandUI.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(SaveSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(SaveBrandUI.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(SavvyPaywallColors.cardBorder(colorScheme), lineWidth: 1)
        )
        .shadow(color: SavvyPaywallColors.cardShadow(colorScheme), radius: 12, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("savvyPaywall.unavailable")
    }

    private var retryButton: some View {
        Button {
            SaveHaptics.tap()
            Task { await viewModel.retry() }
        } label: {
            HStack(spacing: SaveSpace.xs) {
                Spacer(minLength: 0)
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .bold))
                Text(languageSettings.localized(english: "Try again", traditionalChinese: "再試一次"))
                    .font(.system(.headline, design: .rounded, weight: .bold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(SaveBrandUI.actionInk)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(SaveBrandUI.action, in: Capsule())
            .contentShape(Capsule())
        }
        .savvyPressFeedback(prominent: true)
        .accessibilityIdentifier("savvyPaywall.retry")
    }

    private var primaryCTAButton: some View {
        let arrowCircleFill = colorScheme == .dark
            ? SaveBrandUI.actionInk.opacity(0.14)
            : Color.white.opacity(0.16)

        return Button(action: handlePurchase) {
            HStack(spacing: SaveSpace.sm) {
                Spacer(minLength: 0)

                if viewModel.isPurchasing {
                    ProgressView()
                        .tint(SaveBrandUI.actionInk)
                    Text(languageSettings.localized(
                        english: "Confirming…",
                        traditionalChinese: "確認中…"
                    ))
                    .font(.system(.headline, design: .rounded, weight: .bold))
                } else {
                    Text(viewModel.primaryCTATitle(language: languageSettings.language))
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                if !viewModel.isPurchasing {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .black))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(arrowCircleFill))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(SaveBrandUI.actionInk)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(SaveBrandUI.action, in: Capsule())
            .shadow(
                color: SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.30 : 0.28),
                radius: 14,
                y: 6
            )
            .contentShape(Capsule())
        }
        .savvyPressFeedback(prominent: true)
        .disabled(viewModel.isPurchasing || viewModel.isRestoring)
        .opacity(viewModel.isRestoring ? 0.6 : 1)
        .accessibilityIdentifier("savvyPaywall.cta")
    }

    private var continueFreeButton: some View {
        Button(action: dismissPaywall) {
            Text(languageSettings.localized(
                english: "Continue with Free · \(SAVEProAccessPolicy.freeSavedPlaceLimit) places",
                traditionalChinese: "繼續使用免費版・\(SAVEProAccessPolicy.freeSavedPlaceLimit) 個地點"
            ))
            .font(.system(.subheadline, design: .rounded, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.9)
            .foregroundStyle(SaveBrandUI.muted)
            .frame(maxWidth: .infinity, minHeight: SaveLayout.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isDismissDisabled)
        .opacity(viewModel.isDismissDisabled ? 0.35 : 1)
        .accessibilityIdentifier("savvyPaywall.continueFree")
    }

    // MARK: - Actions

    private func dismissPaywall() {
        guard !viewModel.isDismissDisabled else { return }
        SaveHaptics.tap()
        onDismiss?()
        dismiss()
    }

    private func handlePurchase() {
        SaveHaptics.tap()
        Task {
            let succeeded = await viewModel.purchaseSelected()
            if succeeded {
                SaveHaptics.stamp()
                onPurchaseSuccess?()
            } else if viewModel.statusBanner?.kind == .error {
                SaveHaptics.warning()
            }
        }
    }

    private func handleRestore() {
        SaveHaptics.tap()
        Task {
            let restored = await viewModel.restorePurchases()
            if restored {
                SaveHaptics.stamp()
                onPurchaseSuccess?()
            } else if viewModel.statusBanner?.kind == .error {
                SaveHaptics.warning()
            }
        }
    }
}

#if DEBUG
#Preview("Paywall · Passport (Light)") {
    SavvyPaywallView(
        trigger: .passport,
        storeClient: SavvyPaywallPreviewClient.loaded
    )
    .environment(\.colorScheme, .light)
}

#Preview("Paywall · Passport (Dark)") {
    SavvyPaywallView(
        trigger: .passport,
        storeClient: SavvyPaywallPreviewClient.loaded
    )
    .environment(\.colorScheme, .dark)
}

#Preview("Paywall · Free-Place Limit") {
    SavvyPaywallView(
        trigger: .savedPlaceLimit(currentCount: SAVEProAccessPolicy.freeSavedPlaceLimit),
        storeClient: SavvyPaywallPreviewClient.loaded
    )
}

#Preview("Paywall · Onboarding (繁體中文)") {
    let settings = AppLanguageSettings()
    settings.language = .traditionalChinese
    return SavvyPaywallView(
        trigger: .onboardingOffer,
        storeClient: SavvyPaywallPreviewClient.loaded
    )
    .environment(\.appLanguageSettings, settings)
}

#Preview("Paywall · Loading") {
    SavvyPaywallView(
        trigger: .passport,
        storeClient: SavvyPaywallPreviewClient.loading
    )
}

#Preview("Paywall · Unavailable") {
    SavvyPaywallView(
        trigger: .passport,
        storeClient: SavvyPaywallPreviewClient.unavailable
    )
}

#Preview("Paywall · Purchased") {
    SavvyPaywallView(
        trigger: .passport,
        storeClient: SavvyPaywallPreviewClient.purchased
    )
}
#endif
