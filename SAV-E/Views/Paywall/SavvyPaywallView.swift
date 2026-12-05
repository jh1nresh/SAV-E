import SwiftUI

/// Edits Monochrome Light Savvy Pro paywall (`#FFFFFF` / `#F2F2F5` / `#111111`).
///
/// Honors commercial truth: Free = `SAVEProAccessPolicy.freeSavedPlaceLimit` saved places; Pro = Unlimited saved places.
/// Never auto-presents at launch, never grants Pro locally without StoreKit + backend
/// confirmation, and never hardcodes storefront pricing in production UI.
struct SavvyPaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguageSettings) private var languageSettings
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
            SavvyPaywallEdits.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                SavvyPaywallTopBar(
                    isDismissDisabled: viewModel.isDismissDisabled,
                    onClose: dismissPaywall
                )

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if case .purchased = viewModel.state {
                            SavvyPaywallPurchasedCard(onDone: dismissPaywall)
                                .padding(.top, 12)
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
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .padding(.bottom, 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    stickyBottomDock
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("savvyPaywall.scroll")
        }
        .preferredColorScheme(.light)
        .foregroundStyle(SavvyPaywallEdits.ink)
        .tint(SavvyPaywallEdits.ink)
        .presentationBackground(SavvyPaywallEdits.canvas)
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
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(SavvyPaywallEdits.canvas)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(SavvyPaywallEdits.hairline)
                .frame(height: 0.5)
        }
    }

    // MARK: - Sections

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(viewModel.headline(language: languageSettings.language))
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(SavvyPaywallEdits.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("savvyPaywall.headline")

            Text(viewModel.subtitle(language: languageSettings.language))
                .font(.system(size: 14, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(SavvyPaywallEdits.muted)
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
                            withAnimation(reduceMotion ? nil : SavvyPaywallEdits.pressAnimation) {
                                viewModel.selectPlan(plan.id)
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
        HStack(spacing: 12) {
            ProgressView()
                .tint(SavvyPaywallEdits.ink)
            Text(languageSettings.localized(
                english: "Loading subscription options…",
                traditionalChinese: "正在載入訂閱方案…"
            ))
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(SavvyPaywallEdits.muted)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(
            SavvyPaywallEdits.surface,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SavvyPaywallEdits.hairline, lineWidth: 0.5)
        )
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

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(SavvyPaywallEdits.ink)
                Text(languageSettings.localized(
                    english: headingEnglish,
                    traditionalChinese: "目前無法載入訂閱方案"
                ))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(SavvyPaywallEdits.ink)
            }

            Text(languageSettings.localized(
                english: englishBody,
                traditionalChinese: "請檢查網路連線後再試一次，或先使用免費版（\(SAVEProAccessPolicy.freeSavedPlaceLimit) 個地點）。"
            ))
            .font(.system(size: 13))
            .monospacedDigit()
            .foregroundStyle(SavvyPaywallEdits.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            SavvyPaywallEdits.surface,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SavvyPaywallEdits.hairline, lineWidth: 0.5)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("savvyPaywall.unavailable")
    }

    private var retryButton: some View {
        Button {
            SaveHaptics.tap()
            Task { await viewModel.retry() }
        } label: {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                Text(languageSettings.localized(english: "Try again", traditionalChinese: "再試一次"))
                    .font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(SavvyPaywallEdits.ink, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(SavvyPaywallPressStyle(reduceMotion: reduceMotion))
        .accessibilityIdentifier("savvyPaywall.retry")
    }

    private var primaryCTAButton: some View {
        Button(action: handlePurchase) {
            HStack(spacing: 8) {
                Spacer(minLength: 0)

                if viewModel.isPurchasing {
                    ProgressView()
                        .tint(Color.white)
                    Text(languageSettings.localized(
                        english: "Confirming…",
                        traditionalChinese: "確認中…"
                    ))
                    .font(.system(size: 16, weight: .semibold))
                } else {
                    Text(viewModel.primaryCTATitle(language: languageSettings.language))
                        .font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                        .accessibilityHidden(true)
                }

                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(SavvyPaywallEdits.ink, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(SavvyPaywallPressStyle(reduceMotion: reduceMotion))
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
            .font(.system(size: 13, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.9)
            .foregroundStyle(SavvyPaywallEdits.muted)
            .frame(maxWidth: .infinity, minHeight: 44)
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
