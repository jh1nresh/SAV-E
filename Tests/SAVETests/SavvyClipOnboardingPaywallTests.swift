import Foundation
import XCTest
@testable import SAVE

final class SavvyClipOnboardingPaywallTests: XCTestCase {
    // MARK: - Commercial Policy Parity

    func testClipPolicyMatchesAuthoritativeSAVEProAccessPolicy() {
        let clipPolicy = SavvyClipPolicyConfig.default
        XCTAssertEqual(clipPolicy.freeSavedPlaceLimit, SAVEProAccessPolicy.freeSavedPlaceLimit)
        XCTAssertEqual(clipPolicy.freeSavedPlaceLimit, 500)
        XCTAssertEqual(clipPolicy.annualProductID, SAVEProAccessPolicy.ProductID.annual)
        XCTAssertEqual(clipPolicy.monthlyProductID, SAVEProAccessPolicy.ProductID.monthly)
        XCTAssertEqual(clipPolicy.allProductIDs, SAVEProAccessPolicy.ProductID.all)
        XCTAssertEqual(clipPolicy.purchasingIsAvailable, SAVEProAccessPolicy.purchasingIsAvailable)
        XCTAssertFalse(clipPolicy.showsAutomaticLaunchPaywall)
        XCTAssertEqual(clipPolicy.termsURL, SAVEProAccessPolicy.Legal.termsURL)
        XCTAssertEqual(clipPolicy.privacyURL, SAVEProAccessPolicy.Legal.privacyURL)
        XCTAssertEqual(clipPolicy.manageSubscriptionsURL, SAVEProAccessPolicy.Legal.manageSubscriptionsURL)
    }

    // MARK: - Language Resolution

    func testLanguageResolutionHonorsQAArgAndLocaleFallback() {
        XCTAssertEqual(
            SavvyClipLanguage.resolved(arguments: ["--qa-lang=zh-Hant"], preferredLanguages: ["en-US"]),
            .traditionalChinese
        )
        XCTAssertEqual(
            SavvyClipLanguage.resolved(arguments: ["--qa-lang", "en"], preferredLanguages: ["zh-Hant-TW"]),
            .english
        )
        XCTAssertEqual(
            SavvyClipLanguage.resolved(arguments: [], preferredLanguages: ["zh-Hant-TW"]),
            .traditionalChinese
        )
        XCTAssertEqual(
            SavvyClipLanguage.resolved(arguments: [], preferredLanguages: ["zh_HK"]),
            .traditionalChinese
        )
        XCTAssertEqual(
            SavvyClipLanguage.resolved(arguments: [], preferredLanguages: ["fr-FR"]),
            .english
        )
        XCTAssertEqual(SavvyClipLanguage.english.toggled, .traditionalChinese)
        XCTAssertEqual(SavvyClipLanguage.traditionalChinese.toggled, .english)
    }

    // MARK: - Clip Onboarding Steps & Visibility Invariants

    func testOnboardingStepOrderNavigationAndCounters() {
        XCTAssertEqual(SavvyClipOnboardingStep.totalSteps, 3)
        XCTAssertEqual(
            SavvyClipOnboardingStep.allCases,
            [.saveFromSocial, .zeroAdConsensus, .galleryAndWalk]
        )

        XCTAssertNil(SavvyClipOnboardingStep.saveFromSocial.previous)
        XCTAssertEqual(SavvyClipOnboardingStep.saveFromSocial.next, .zeroAdConsensus)
        XCTAssertEqual(SavvyClipOnboardingStep.saveFromSocial.stepCounterText, "1 / 3")

        XCTAssertEqual(SavvyClipOnboardingStep.zeroAdConsensus.previous, .saveFromSocial)
        XCTAssertEqual(SavvyClipOnboardingStep.zeroAdConsensus.next, .galleryAndWalk)
        XCTAssertEqual(SavvyClipOnboardingStep.zeroAdConsensus.stepCounterText, "2 / 3")

        XCTAssertEqual(SavvyClipOnboardingStep.galleryAndWalk.previous, .zeroAdConsensus)
        XCTAssertNil(SavvyClipOnboardingStep.galleryAndWalk.next)
        XCTAssertEqual(SavvyClipOnboardingStep.galleryAndWalk.stepCounterText, "3 / 3")
    }

    func testOnboardingBilingualCopyIsNonEmptyAndTruthful() {
        for step in SavvyClipOnboardingStep.allCases {
            for language in SavvyClipLanguage.allCases {
                let eyebrow = step.eyebrow(language: language)
                let title = step.title(language: language)
                let subtitle = step.subtitle(language: language)
                let cta = step.primaryCTATitle(language: language)

                XCTAssertFalse(eyebrow.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                XCTAssertFalse(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                XCTAssertFalse(subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                XCTAssertFalse(cta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }

        let limitText = "\(SAVEProAccessPolicy.freeSavedPlaceLimit)"
        XCTAssertTrue(SavvyClipOnboardingStep.galleryAndWalk.subtitle(language: .english).contains(limitText))
        XCTAssertTrue(SavvyClipOnboardingStep.galleryAndWalk.subtitle(language: .traditionalChinese).contains(limitText))
    }

    func testOnboardingProPreviewAndFullAppBannerVisibilityMatrix() {
        XCTAssertFalse(SavvyClipOnboardingStep.shouldShowProPreview(
            step: .saveFromSocial,
            showsProPreviewOption: true,
            hasPaywallHandler: true
        ))
        XCTAssertFalse(SavvyClipOnboardingStep.shouldShowProPreview(
            step: .zeroAdConsensus,
            showsProPreviewOption: true,
            hasPaywallHandler: true
        ))
        XCTAssertTrue(SavvyClipOnboardingStep.shouldShowProPreview(
            step: .galleryAndWalk,
            showsProPreviewOption: true,
            hasPaywallHandler: true
        ))
        XCTAssertFalse(SavvyClipOnboardingStep.shouldShowProPreview(
            step: .galleryAndWalk,
            showsProPreviewOption: false,
            hasPaywallHandler: true
        ))
        XCTAssertFalse(SavvyClipOnboardingStep.shouldShowProPreview(
            step: .galleryAndWalk,
            showsProPreviewOption: true,
            hasPaywallHandler: false
        ))

        XCTAssertFalse(SavvyClipOnboardingStep.shouldShowGetFullAppBanner(
            step: .saveFromSocial,
            isFullAppInstalled: false
        ))
        XCTAssertFalse(SavvyClipOnboardingStep.shouldShowGetFullAppBanner(
            step: .zeroAdConsensus,
            isFullAppInstalled: false
        ))
        XCTAssertTrue(SavvyClipOnboardingStep.shouldShowGetFullAppBanner(
            step: .galleryAndWalk,
            isFullAppInstalled: false
        ))
        XCTAssertFalse(SavvyClipOnboardingStep.shouldShowGetFullAppBanner(
            step: .galleryAndWalk,
            isFullAppInstalled: true
        ))
    }

    // MARK: - Paywall Plan Pricing Math

    func testMonthlyEquivalentRoundingAndFormatting() {
        let annual = Decimal(string: "39.99")!
        XCTAssertEqual(SavvyClipPaywallPlan.monthlyEquivalentDecimal(annualPrice: annual), Decimal(string: "3.33")!)

        let style = Decimal.FormatStyle.Currency(code: "USD", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(
            SavvyClipPaywallPlan.formattedMonthlyEquivalent(annualPrice: annual, formatStyle: style),
            Decimal(string: "3.33")!.formatted(style)
        )

        XCTAssertNil(SavvyClipPaywallPlan.monthlyEquivalentDecimal(annualPrice: 0))
        XCTAssertNil(SavvyClipPaywallPlan.monthlyEquivalentDecimal(annualPrice: -10))
        XCTAssertNil(SavvyClipPaywallPlan.monthlyEquivalentDecimal(annualPrice: .nan))
        XCTAssertNil(SavvyClipPaywallPlan.monthlyEquivalentDecimal(annualPrice: Decimal(string: "0.01")!))
    }

    func testSavingsPercentAndEdgeCases() {
        let annual = Decimal(string: "39.99")!
        let monthly = Decimal(string: "6.99")!
        XCTAssertEqual(SavvyClipPaywallPlan.savingsPercent(annualPrice: annual, monthlyPrice: monthly), 52)

        XCTAssertNil(SavvyClipPaywallPlan.savingsPercent(annualPrice: 0, monthlyPrice: monthly))
        XCTAssertNil(SavvyClipPaywallPlan.savingsPercent(annualPrice: annual, monthlyPrice: 0))
        XCTAssertNil(SavvyClipPaywallPlan.savingsPercent(annualPrice: -1, monthlyPrice: monthly))
        XCTAssertNil(SavvyClipPaywallPlan.savingsPercent(annualPrice: .nan, monthlyPrice: monthly))
        XCTAssertNil(SavvyClipPaywallPlan.savingsPercent(annualPrice: monthly * 12, monthlyPrice: monthly))
        XCTAssertNil(SavvyClipPaywallPlan.savingsPercent(annualPrice: monthly * 13, monthlyPrice: monthly))
        XCTAssertNil(SavvyClipPaywallPlan.savingsPercent(
            annualPrice: Decimal(string: "119.80")!,
            monthlyPrice: Decimal(string: "10.00")!
        ))
    }

    func testFreeTrialDaysAndAnnualFirstSorting() {
        XCTAssertEqual(SavvyClipPaywallPlan.freeTrialDays(periodCount: 3, unit: .day), 3)
        XCTAssertEqual(SavvyClipPaywallPlan.freeTrialDays(periodCount: 2, unit: .week), 14)
        XCTAssertEqual(SavvyClipPaywallPlan.freeTrialDays(periodCount: 1, unit: .month), 30)
        XCTAssertEqual(SavvyClipPaywallPlan.freeTrialDays(periodCount: 1, unit: .year), 365)
        XCTAssertNil(SavvyClipPaywallPlan.freeTrialDays(periodCount: 0, unit: .day))

        let monthly = SavvyClipPaywallPlan(
            id: SavvyClipPolicyConfig.default.monthlyProductID,
            isAnnual: false,
            displayPrice: "$6.99",
            monthlyEquivalentPrice: nil,
            savingsPercent: nil,
            freeTrialDays: nil,
            renewalPeriodCount: 1,
            renewalPeriodUnit: .month,
            isBestValue: false
        )
        let annual = SavvyClipPaywallPlan(
            id: SavvyClipPolicyConfig.default.annualProductID,
            isAnnual: true,
            displayPrice: "$39.99",
            monthlyEquivalentPrice: "$3.33",
            savingsPercent: 52,
            freeTrialDays: 3,
            renewalPeriodCount: 1,
            renewalPeriodUnit: .year,
            isBestValue: true
        )

        let sorted = SavvyClipPaywallPlan.sortAnnualFirst([monthly, annual])
        XCTAssertEqual(sorted.map(\.id), [annual.id, monthly.id])
    }

    // MARK: - Paywall ViewModel State Machine

    @MainActor
    func testViewModelLoadsAnnualPreselectedAndHandlesPlanSelection() async {
        let client = MockClipStoreClient(plans: SavvyClipPaywallPreviewClient.samplePlans())
        let vm = SavvyClipPaywallViewModel(trigger: .clipPreview, client: client)

        XCTAssertEqual(vm.state, .loading)
        await vm.loadIfNeeded()

        XCTAssertEqual(vm.plans.count, 2)
        XCTAssertEqual(vm.selectedPlanID, SavvyClipPolicyConfig.default.annualProductID)
        XCTAssertEqual(vm.primaryCTATitle(language: .english), "Start 3-day free trial")
        XCTAssertEqual(vm.primaryCTATitle(language: .traditionalChinese), "開始 3 天免費試用")

        vm.selectPlan(SavvyClipPolicyConfig.default.monthlyProductID)
        XCTAssertEqual(vm.selectedPlanID, SavvyClipPolicyConfig.default.monthlyProductID)
        XCTAssertEqual(vm.primaryCTATitle(language: .english), "Continue")
        XCTAssertEqual(vm.primaryCTATitle(language: .traditionalChinese), "繼續")
    }

    @MainActor
    func testViewModelPurchaseOutcomesAndDismissLock() async {
        let client = MockClipStoreClient(plans: SavvyClipPaywallPreviewClient.samplePlans())
        let vm = SavvyClipPaywallViewModel(trigger: .onboardingOffer, client: client)
        await vm.load()

        client.purchaseOutcome = .userCancelled
        let cancelled = await vm.purchaseSelected()
        XCTAssertFalse(cancelled)
        XCTAssertNil(vm.statusBanner)
        XCTAssertFalse(vm.isDismissDisabled)

        client.purchaseOutcome = .pending
        let pending = await vm.purchaseSelected()
        XCTAssertFalse(pending)
        XCTAssertEqual(vm.statusBanner?.kind, .info)

        client.purchaseOutcome = .failed("Network interrupted")
        let failed = await vm.purchaseSelected()
        XCTAssertFalse(failed)
        XCTAssertEqual(vm.statusBanner?.kind, .error)

        client.purchaseOutcome = .success
        let succeeded = await vm.purchaseSelected()
        XCTAssertTrue(succeeded)
        XCTAssertEqual(vm.state, .purchased)
        XCTAssertFalse(vm.isDismissDisabled)
    }

    @MainActor
    func testViewModelRespectsPurchasingUnavailableGuardAndRetryRecovery() async {
        let client = MockClipStoreClient(plans: SavvyClipPaywallPreviewClient.samplePlans())
        client.isPurchasingAvailable = false
        let vm = SavvyClipPaywallViewModel(
            trigger: .savedPlaceLimit(currentCount: SAVEProAccessPolicy.freeSavedPlaceLimit),
            client: client
        )
        await vm.load()

        let blocked = await vm.purchaseSelected()
        XCTAssertFalse(blocked)
        XCTAssertEqual(vm.statusBanner?.kind, .warning)
        XCTAssertEqual(client.purchaseCallCount, 0)

        let restoreBlocked = await vm.restorePurchases()
        XCTAssertFalse(restoreBlocked)
        XCTAssertEqual(vm.statusBanner?.kind, .info)

        client.shouldFailLoad = true
        await vm.load()
        if case .unavailable = vm.state {
            // expected
        } else {
            XCTFail("Expected unavailable state on load failure")
        }

        client.shouldFailLoad = false
        await vm.retry()
        if case .loaded(let plans, _) = vm.state {
            XCTAssertEqual(plans.count, 2)
        } else {
            XCTFail("Expected retry to recover to loaded state")
        }
    }

    @MainActor
    func testViewModelShortCircuitsWhenAlreadyProAndHandlesRestoreSuccess() async {
        let proClient = MockClipStoreClient(plans: SavvyClipPaywallPreviewClient.samplePlans())
        proClient.currentTier = .pro
        let proVM = SavvyClipPaywallViewModel(trigger: .clipPreview, client: proClient)
        await proVM.load()
        XCTAssertEqual(proVM.state, .purchased)

        let restoreClient = MockClipStoreClient(plans: SavvyClipPaywallPreviewClient.samplePlans())
        restoreClient.restoreOutcome = .success
        let restoreVM = SavvyClipPaywallViewModel(trigger: .clipPreview, client: restoreClient)
        await restoreVM.load()
        let restored = await restoreVM.restorePurchases()
        XCTAssertTrue(restored)
        XCTAssertEqual(restoreVM.state, .purchased)
    }

    @MainActor
    func testTriggerAwareCopyReferencesFreeLimitAndNoForbiddenTerms() {
        let limit = SAVEProAccessPolicy.freeSavedPlaceLimit
        let limitText = "\(limit)"
        let client = MockClipStoreClient(plans: [])
        let triggers: [SavvyClipPaywallTrigger] = [
            .onboardingOffer,
            .clipPreview,
            .savedPlaceLimit(currentCount: limit),
        ]

        for trigger in triggers {
            let vm = SavvyClipPaywallViewModel(trigger: trigger, client: client)
            for lang in SavvyClipLanguage.allCases {
                let text = [
                    vm.headline(language: lang),
                    vm.subtitle(language: lang),
                    vm.continueFreeTitle(language: lang),
                    vm.limitBadgeText(language: lang) ?? "",
                ].joined(separator: " ")

                XCTAssertTrue(text.contains(limitText), "Trigger \(trigger) (\(lang)) should state \(limit) free places")
                XCTAssertFalse(text.localizedCaseInsensitiveContains("AI quota"))
                XCTAssertFalse(text.localizedCaseInsensitiveContains("AI assist"))
                XCTAssertFalse(text.localizedCaseInsensitiveContains("trip planning"))
            }
        }

        let limitVM = SavvyClipPaywallViewModel(trigger: .savedPlaceLimit(currentCount: limit), client: client)
        XCTAssertEqual(limitVM.limitBadgeText(language: .english), "\(limit) / \(limit) free places")
        XCTAssertEqual(limitVM.limitBadgeText(language: .traditionalChinese), "已使用 \(limit) / \(limit) 個免費名額")
    }

    #if DEBUG
    @MainActor
    func testPreviewClientCoversAllLifecycleStates() async throws {
        let loadedPlans = try await SavvyClipPaywallPreviewClient.loaded.loadPlans()
        XCTAssertEqual(loadedPlans.count, 2)
        XCTAssertEqual(loadedPlans.first?.isAnnual, true)
        XCTAssertEqual(loadedPlans.first?.freeTrialDays, 3)
        XCTAssertEqual(loadedPlans.first?.savingsPercent, 52)
        XCTAssertEqual(SavvyClipPaywallPreviewClient.purchased.currentTier, .pro)
        XCTAssertFalse(SavvyClipPaywallPreviewClient.unavailable.isPurchasingAvailable)

        do {
            _ = try await SavvyClipPaywallPreviewClient.unavailable.loadPlans()
            XCTFail("Unavailable preview client should throw")
        } catch is SavvyClipPaywallLoadError {
            // expected
        }
    }
    #endif

    // MARK: - QA Launch Arguments

    func testQALaunchModeParsingAndNonInterferenceWithNormalClipLaunch() {
        XCTAssertNil(SavvyClipQALaunchMode.resolve(arguments: ["--uitest-clip-screen", "place-sender"]))
        XCTAssertNil(SavvyClipQALaunchMode.resolve(arguments: []))

        XCTAssertEqual(
            SavvyClipQALaunchMode.resolve(arguments: ["--qa-clip-onboarding", "--qa-lang=en"]),
            .onboarding(flow: false, language: .english)
        )
        XCTAssertEqual(
            SavvyClipQALaunchMode.resolve(arguments: ["--qa-clip-onboarding-flow", "--qa-lang=zh-Hant"]),
            .onboarding(flow: true, language: .traditionalChinese)
        )
        XCTAssertEqual(
            SavvyClipQALaunchMode.resolve(arguments: ["--qa-clip-paywall", "--qa-clip-paywall-state=loading", "--qa-lang=en"]),
            .paywall(trigger: .clipPreview, previewState: .loading, language: .english)
        )
        XCTAssertEqual(
            SavvyClipQALaunchMode.resolve(arguments: ["--qa-clip-paywall-limit", "--qa-clip-paywall-state=unavailable", "--qa-lang=zh-Hant"]),
            .paywall(
                trigger: .savedPlaceLimit(currentCount: SAVEProAccessPolicy.freeSavedPlaceLimit),
                previewState: .unavailable,
                language: .traditionalChinese
            )
        )
        XCTAssertEqual(
            SavvyClipQALaunchMode.resolve(arguments: ["--qa-clip-paywall-onboarding", "--qa-clip-paywall-state=purchased", "--qa-lang=en"]),
            .paywall(trigger: .onboardingOffer, previewState: .purchased, language: .english)
        )
    }

    // MARK: - Design System & Commercial Truth Source Guardrails

    func testClipOnboardingAndPaywallFollowCurrentBrandUIAndNoForbiddenCopy() throws {
        let files = [
            "SAV-EClip/SavvyClipBrandTheme.swift",
            "SAV-EClip/SavvyClipPaywallModels.swift",
            "SAV-EClip/SavvyClipOnboardingView.swift",
            "SAV-EClip/SavvyClipPaywallView.swift",
        ]

        var combined = ""
        for relative in files {
            let content = try source(at: relative)
            combined += "\n" + content

            // Zero Ink Notebook or retired Atlas/Doodle design tokens
            XCTAssertFalse(content.contains("SaveInkPalette"), "\(relative) must not reference SaveInkPalette")
            XCTAssertFalse(content.contains("SaveInkType"), "\(relative) must not reference SaveInkType")
            XCTAssertFalse(content.contains("SaveInkRough"), "\(relative) must not reference SaveInkRough")
            XCTAssertFalse(content.contains("SaveInkStampMark"), "\(relative) must not reference SaveInkStampMark")
            XCTAssertFalse(content.contains("SaveAtlasPalette"), "\(relative) must not reference SaveAtlasPalette")
            XCTAssertFalse(content.contains("SaveDoodle"), "\(relative) must not reference SaveDoodle")

            // Must stay adaptive Light + Dark (never force light mode)
            XCTAssertFalse(content.contains(".preferredColorScheme(.light)"), "\(relative) must support Light and Dark mode")

            // Never hardcode storefront prices in UI or models
            XCTAssertFalse(content.contains("$6.99"), "\(relative) must not hardcode $6.99")
            XCTAssertFalse(content.contains("$39.99"), "\(relative) must not hardcode $39.99")

            // Never mention AI quota / assists or trip planning
            XCTAssertFalse(content.localizedCaseInsensitiveContains("AI quota"), "\(relative) must not mention AI quota")
            XCTAssertFalse(content.localizedCaseInsensitiveContains("AI assist"), "\(relative) must not mention AI assist")
            XCTAssertFalse(content.localizedCaseInsensitiveContains("trip planning"), "\(relative) must not mention trip planning")
        }

        // Verify current SaveBrandUI exact hex tokens & SKOverlay handoff are present
        XCTAssertTrue(combined.contains("FDEBF2"))
        XCTAssertTrue(combined.contains("FFFAFD"))
        XCTAssertTrue(combined.contains("4F43B9"))
        XCTAssertTrue(combined.contains("231835"))
        XCTAssertTrue(combined.contains("8481F5"))
        XCTAssertTrue(combined.contains("177045"))
        XCTAssertTrue(combined.contains("DEF5E8"))
        XCTAssertTrue(combined.contains("SKOverlay.AppClipConfiguration(position: .bottom)"))
        XCTAssertTrue(combined.contains("SAVEProAccessPolicy"))
    }

    // MARK: - Helpers

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(at relativePath: String) throws -> String {
        try String(contentsOf: repositoryRoot.appendingPathComponent(relativePath), encoding: .utf8)
    }
}

@MainActor
private final class MockClipStoreClient: SavvyClipPaywallStoreClient {
    var currentTier: SavvyClipTier = .free
    var isPurchasingAvailable: Bool = true
    var plans: [SavvyClipPaywallPlan]
    var shouldFailLoad = false
    var purchaseOutcome: SavvyClipPurchaseOutcome = .success
    var restoreOutcome: SavvyClipPurchaseOutcome = .unavailable
    private(set) var purchaseCallCount = 0

    init(plans: [SavvyClipPaywallPlan]) {
        self.plans = plans
    }

    func loadPlans() async throws -> [SavvyClipPaywallPlan] {
        if shouldFailLoad {
            throw SavvyClipPaywallLoadError.storeUnavailable("Store offline")
        }
        return plans
    }

    func purchase(productID: String) async -> SavvyClipPurchaseOutcome {
        purchaseCallCount += 1
        return purchaseOutcome
    }

    func restorePurchases() async -> SavvyClipPurchaseOutcome {
        restoreOutcome
    }
}
