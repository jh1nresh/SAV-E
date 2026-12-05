import Foundation
import XCTest
@testable import SAVE

@MainActor
final class SavvyOnboardingTests: XCTestCase {
    // MARK: - Step Transitions

    func testStepOrderingAndNavigationLinks() {
        XCTAssertEqual(OnboardingStep.allCases, [.clue, .candidate, .mapStamp])

        XCTAssertEqual(OnboardingStep.clue.stepNumber, 1)
        XCTAssertEqual(OnboardingStep.clue.stepCounterText, "01 / 03")
        XCTAssertNil(OnboardingStep.clue.previous)
        XCTAssertEqual(OnboardingStep.clue.next, .candidate)

        XCTAssertEqual(OnboardingStep.candidate.stepNumber, 2)
        XCTAssertEqual(OnboardingStep.candidate.stepCounterText, "02 / 03")
        XCTAssertEqual(OnboardingStep.candidate.previous, .clue)
        XCTAssertEqual(OnboardingStep.candidate.next, .mapStamp)

        XCTAssertEqual(OnboardingStep.mapStamp.stepNumber, 3)
        XCTAssertEqual(OnboardingStep.mapStamp.stepCounterText, "03 / 03")
        XCTAssertEqual(OnboardingStep.mapStamp.previous, .candidate)
        XCTAssertNil(OnboardingStep.mapStamp.next)
    }

    func testPrimaryActionOutcomesForFirstRunAndReplay() {
        XCTAssertEqual(
            OnboardingView.primaryActionOutcome(for: .clue, isReplay: false),
            .advance(.candidate)
        )
        XCTAssertEqual(
            OnboardingView.primaryActionOutcome(for: .candidate, isReplay: false),
            .advance(.mapStamp)
        )
        XCTAssertEqual(
            OnboardingView.primaryActionOutcome(for: .mapStamp, isReplay: false),
            .openOwnClueInput
        )

        XCTAssertEqual(
            OnboardingView.primaryActionOutcome(for: .clue, isReplay: true),
            .advance(.candidate)
        )
        XCTAssertEqual(
            OnboardingView.primaryActionOutcome(for: .candidate, isReplay: true),
            .advance(.mapStamp)
        )
        XCTAssertEqual(
            OnboardingView.primaryActionOutcome(for: .mapStamp, isReplay: true),
            .completeReplay
        )
    }

    func testBilingualStepCopyAndReplayPrimaryTitles() {
        XCTAssertEqual(OnboardingStep.clue.primaryTitle(language: .english), "Try this example")
        XCTAssertEqual(OnboardingStep.clue.primaryTitle(language: .traditionalChinese), "用這個範例試試")

        XCTAssertEqual(OnboardingStep.candidate.primaryTitle(language: .english), "Confirm the example")
        XCTAssertEqual(OnboardingStep.candidate.primaryTitle(language: .traditionalChinese), "確認範例地點")

        XCTAssertEqual(OnboardingStep.mapStamp.primaryTitle(language: .english), "Save my first place")
        XCTAssertEqual(OnboardingStep.mapStamp.primaryTitle(language: .traditionalChinese), "存我的第一個地點")

        XCTAssertEqual(
            OnboardingStep.mapStamp.primaryTitle(language: .english, isReplay: true),
            "Back to Passport"
        )
        XCTAssertEqual(
            OnboardingStep.mapStamp.primaryTitle(language: .traditionalChinese, isReplay: true),
            "返回護照"
        )

        for step in OnboardingStep.allCases {
            for language in AppLanguage.allCases {
                XCTAssertFalse(step.title(language: language).isEmpty)
                XCTAssertFalse(step.subtitle(language: language).isEmpty)
            }
        }
    }

    // MARK: - Clue Validation & Filtering Invariants

    func testEmptyAndWhitespaceCluesAreRejected() {
        let blanks = ["", " ", "   ", "\n", "\t\r\n   \t"]
        for raw in blanks {
            for language in AppLanguage.allCases {
                XCTAssertNil(
                    OnboardingView.clueWorthKeeping(rawClue: raw, language: language),
                    "Blank input \(raw.debugDescription) must be rejected for \(language)"
                )
            }
        }
    }

    func testSampleCluesAreExcludedAcrossLanguagesAndWhitespace() {
        for sampleLang in AppLanguage.allCases {
            let sample = OnboardingView.sampleClue(language: sampleLang)
            XCTAssertFalse(sample.isEmpty)
            for activeLang in AppLanguage.allCases {
                XCTAssertNil(
                    OnboardingView.clueWorthKeeping(rawClue: sample, language: activeLang),
                    "Exact \(sampleLang) sample must be excluded when UI is \(activeLang)"
                )
                XCTAssertNil(
                    OnboardingView.clueWorthKeeping(rawClue: " \n\t\(sample) \r\n", language: activeLang),
                    "Padded \(sampleLang) sample must be excluded when UI is \(activeLang)"
                )
            }
        }
    }

    func testRealAndMultilingualCluesAreTrimmedAndKept() {
        let cases: [(raw: String, expected: String, language: AppLanguage)] = [
            ("  A quiet cafe in Taipei\n", "A quiet cafe in Taipei", .english),
            ("  興波咖啡 華山旗艦店  ", "興波咖啡 華山旗艦店", .traditionalChinese),
            ("\nhttps://www.instagram.com/reel/ABC123/\t", "https://www.instagram.com/reel/ABC123/", .english),
            ("  ブルーボトルコーヒー 清澄白河 ☕️ ", "ブルーボトルコーヒー 清澄白河 ☕️", .traditionalChinese),
            (
                " " + OnboardingView.sampleClue(language: .english) + " (Da'an) ",
                OnboardingView.sampleClue(language: .english) + " (Da'an)",
                .english
            ),
            (
                OnboardingView.sampleClue(language: .traditionalChinese) + " 大安區",
                OnboardingView.sampleClue(language: .traditionalChinese) + " 大安區",
                .traditionalChinese
            ),
        ]

        for entry in cases {
            XCTAssertEqual(
                OnboardingView.clueWorthKeeping(rawClue: entry.raw, language: entry.language),
                entry.expected
            )
        }
    }

    // MARK: - Pro Preview Visibility Rules

    func testProPreviewOnlyAppearsOnStep3FirstRunWhenEnabledWithHandler() {
        XCTAssertTrue(
            OnboardingView.shouldShowProPreview(
                step: .mapStamp,
                showsProPreviewOption: true,
                isReplay: false,
                hasPaywallHandler: true
            )
        )

        // Hidden on earlier steps
        XCTAssertFalse(
            OnboardingView.shouldShowProPreview(
                step: .clue,
                showsProPreviewOption: true,
                isReplay: false,
                hasPaywallHandler: true
            )
        )
        XCTAssertFalse(
            OnboardingView.shouldShowProPreview(
                step: .candidate,
                showsProPreviewOption: true,
                isReplay: false,
                hasPaywallHandler: true
            )
        )

        // Hidden when feature option is off
        XCTAssertFalse(
            OnboardingView.shouldShowProPreview(
                step: .mapStamp,
                showsProPreviewOption: false,
                isReplay: false,
                hasPaywallHandler: true
            )
        )

        // Hidden during replay
        XCTAssertFalse(
            OnboardingView.shouldShowProPreview(
                step: .mapStamp,
                showsProPreviewOption: true,
                isReplay: true,
                hasPaywallHandler: true
            )
        )

        // Hidden when paywall handler is nil
        XCTAssertFalse(
            OnboardingView.shouldShowProPreview(
                step: .mapStamp,
                showsProPreviewOption: true,
                isReplay: false,
                hasPaywallHandler: false
            )
        )
    }

    // MARK: - Initializer Compatibility & Current Brand Guardrails

    func testInitializerSupportsLegacyAndProPreviewCallSites() {
        _ = OnboardingView { _ in }
        _ = OnboardingView(isReplay: true) { _ in }
        _ = OnboardingView(
            isReplay: false,
            showsProPreviewOption: true,
            onRequestPaywall: {},
            onComplete: { _ in }
        )
    }

    func testOnboardingUsesSaveBrandUIAdaptiveThemeAndObeysCommercialTruth() throws {
        let source = try onboardingSource()

        // Current SaveBrandUI full-bleed editorial system + SF Rounded + Liquid Glass + real photography + v3 hooks
        XCTAssertTrue(source.contains("SaveBrandUI"))
        XCTAssertTrue(source.contains("design: .rounded"))
        XCTAssertTrue(source.contains("glassEffect"))
        XCTAssertTrue(source.contains("SavvyWordmark"))
        XCTAssertTrue(source.contains("SavvyBrandMark"))
        XCTAssertTrue(source.contains("BundledVenuePhotos"))
        XCTAssertTrue(source.contains("onboarding.wordSwap"))
        XCTAssertTrue(source.contains("onboarding.shareCue"))
        XCTAssertTrue(source.contains("onboarding.starterCount"))
        XCTAssertTrue(source.contains("onboarding.viewPro"))
        XCTAssertTrue(source.contains("SavvyOnboardingStarterStore"))

        // Adaptive Light + Dark: never force light mode; zero Ink Notebook / Atlas / Doodle / fake dark banners
        let forbiddenStyles = [
            ".preferredColorScheme(.light)",
            "SaveInkPalette",
            "SaveInkType",
            "SaveInkRough",
            "SaveInkStampMark",
            "SaveInkLanguageSheet",
            "SaveAtlasPalette",
            "SaveAtlasType",
            "SaveDoodle",
            "galleryNightFill",
            "dash: [6, 5]",
        ]
        for token in forbiddenStyles {
            XCTAssertFalse(source.contains(token), "OnboardingView must not use retired token \(token)")
        }

        // Commercial guardrails: no hardcoded prices, no AI quota/assist, no trip planning
        let forbiddenCopy = ["$6.99", "$39.99", "AI quota", "AI assist", "次數", "trip planning", "Trip planning"]
        for token in forbiddenCopy {
            XCTAssertFalse(source.contains(token), "OnboardingView must not contain \(token)")
        }
    }

    // MARK: - v3 Starter Wall Selection, Persistence & QA Step Hook

    func testStarterSpotToggleAndBilingualCounterLabels() {
        let spots = OnboardingStarterSpot.taipeiStarters
        XCTAssertEqual(spots.count, 3)

        var selected: [String] = []
        XCTAssertEqual(
            OnboardingStarterSpot.counterLabel(savedCount: selected.count, totalCount: 3, language: .english),
            "Tap spots to save"
        )
        XCTAssertEqual(
            OnboardingStarterSpot.counterLabel(savedCount: selected.count, totalCount: 3, language: .traditionalChinese),
            "點擊照片直接收藏"
        )

        selected = OnboardingStarterSpot.toggle(spots[0].id, in: selected)
        XCTAssertEqual(selected, [spots[0].id])
        XCTAssertEqual(
            OnboardingStarterSpot.counterLabel(savedCount: selected.count, totalCount: 3, language: .english),
            "1/3 saved"
        )
        XCTAssertEqual(
            OnboardingStarterSpot.counterLabel(savedCount: selected.count, totalCount: 3, language: .traditionalChinese),
            "已收藏 1/3"
        )

        selected = OnboardingStarterSpot.toggle(spots[1].id, in: selected)
        selected = OnboardingStarterSpot.toggle(spots[2].id, in: selected)
        XCTAssertEqual(selected.count, 3)
        XCTAssertEqual(
            OnboardingStarterSpot.counterLabel(savedCount: selected.count, totalCount: 3, language: .english),
            "3 saved"
        )
        XCTAssertEqual(
            OnboardingStarterSpot.counterLabel(savedCount: selected.count, totalCount: 3, language: .traditionalChinese),
            "已收藏 3 間"
        )

        // Tapping an already-saved spot removes it
        selected = OnboardingStarterSpot.toggle(spots[1].id, in: selected)
        XCTAssertEqual(selected, [spots[0].id, spots[2].id])
    }

    func testStarterStorePersistsDeduplicatesAndClears() throws {
        let suiteName = "SavvyOnboardingStarterStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(SavvyOnboardingStarterStore.load(userDefaults: defaults), [])

        SavvyOnboardingStarterStore.save(
            spotIDs: ["starter.hidden-moon-cafe", "starter.raohe-pepper-bun", "starter.hidden-moon-cafe"],
            userDefaults: defaults
        )
        XCTAssertEqual(
            SavvyOnboardingStarterStore.load(userDefaults: defaults),
            ["starter.hidden-moon-cafe", "starter.raohe-pepper-bun"]
        )

        SavvyOnboardingStarterStore.save(spotIDs: [], userDefaults: defaults)
        XCTAssertEqual(SavvyOnboardingStarterStore.load(userDefaults: defaults), [])

        SavvyOnboardingStarterStore.save(spotIDs: ["starter.fubon-art-museum"], userDefaults: defaults)
        SavvyOnboardingStarterStore.clear(userDefaults: defaults)
        XCTAssertEqual(SavvyOnboardingStarterStore.load(userDefaults: defaults), [])
    }

    func testQAStepLaunchArgumentResolution() {
        XCTAssertEqual(OnboardingView.resolvedInitialStep(arguments: []), .clue)
        XCTAssertEqual(OnboardingView.resolvedInitialStep(arguments: ["--qa-onboarding-step=1"]), .clue)
        XCTAssertEqual(OnboardingView.resolvedInitialStep(arguments: ["--qa-onboarding-step=2"]), .candidate)
        XCTAssertEqual(OnboardingView.resolvedInitialStep(arguments: ["--qa-onboarding-step=3"]), .mapStamp)
        XCTAssertEqual(OnboardingView.resolvedInitialStep(arguments: ["--qa-onboarding-step=invalid"]), .clue)
    }

    private func onboardingSource() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = root.appendingPathComponent("SAV-E/Views/Onboarding/OnboardingView.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }
}
