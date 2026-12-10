import Observation
import XCTest
@testable import SAVE

final class AppLanguageSettingsTests: XCTestCase {
    @MainActor
    func testSystemLanguageUsesPreferenceOrderAndSupportedFallback() {
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["en-US", "zh-Hant-TW"]), .english)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["zh-Hant-TW", "en-US"]), .traditionalChinese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["zh-TW"]), .traditionalChinese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["zh-HK"]), .traditionalChinese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["zh-Hant"]), .traditionalChinese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["zh-Hans"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["zh-Hans-CN", "en-US"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["zh-CN"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["zh-SG"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["ja-JP", "en-GB", "zh-Hant"]), .japanese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["ja"]), .japanese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["ko-KR", "en-US"]), .korean)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["ko"]), .korean)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["fr-FR", "en-GB", "zh-Hant"]), .english)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["fr-FR", "zh-TW", "en"]), .traditionalChinese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["fr-FR", "zh-CN", "en"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["fr-FR", "ko-KR", "en"]), .korean)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage(["fr-FR"]), .english)
        XCTAssertEqual(AppLanguageSettings.resolveSystemLanguage([]), .english)
    }

    @MainActor
    func testDefaultFollowsSystemWithoutPersistingAnOverride() {
        let suite = "AppLanguageSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var preferred = ["en-US", "zh-Hant"]
        let settings = AppLanguageSettings(userDefaults: defaults, preferredLanguages: { preferred })
        XCTAssertEqual(settings.preference, .system)
        XCTAssertEqual(settings.language, .english)
        XCTAssertNil(defaults.string(forKey: "save.appLanguage"))
        let invalidated = expectation(description: "system language invalidates UI consumers")
        withObservationTracking { _ = settings.text(.language) } onChange: { invalidated.fulfill() }
        preferred = ["zh-Hant-TW", "en-US"]
        settings.refreshSystemLanguage()
        wait(for: [invalidated], timeout: 1)
        XCTAssertEqual(settings.language, .traditionalChinese)
        XCTAssertEqual(settings.locale.identifier, "zh-Hant")
        XCTAssertNil(defaults.string(forKey: "save.appLanguage"))

        preferred = ["zh-Hans-CN"]
        settings.refreshSystemLanguage()
        XCTAssertEqual(settings.language, .simplifiedChinese)
        XCTAssertEqual(settings.locale.identifier, "zh-Hans")

        preferred = ["ja-JP"]
        settings.refreshSystemLanguage()
        XCTAssertEqual(settings.language, .japanese)
        XCTAssertEqual(settings.locale.identifier, "ja")

        preferred = ["ko-KR"]
        settings.refreshSystemLanguage()
        XCTAssertEqual(settings.language, .korean)
        XCTAssertEqual(settings.locale.identifier, "ko")
    }

    @MainActor
    func testManualChoicePersistsAndCanReturnToSystem() {
        let suite = "AppLanguageSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var preferred = ["zh-Hant"]
        let settings = AppLanguageSettings(userDefaults: defaults, preferredLanguages: { preferred })

        for language in AppLanguage.allCases {
            settings.language = language
            XCTAssertEqual(settings.language, language)
            XCTAssertEqual(settings.preference.rawValue, language.rawValue)
            settings.refreshSystemLanguage()
            XCTAssertEqual(settings.language, language)
            let reloaded = AppLanguageSettings(userDefaults: defaults, preferredLanguages: { preferred })
            XCTAssertEqual(reloaded.language, language)
            XCTAssertEqual(reloaded.preference.rawValue, language.rawValue)
        }

        settings.preference = .system
        XCTAssertEqual(settings.language, .traditionalChinese)
        preferred = ["ja-JP"]
        settings.refreshSystemLanguage()
        XCTAssertEqual(settings.language, .japanese)
        XCTAssertEqual(AppLanguageSettings(userDefaults: defaults, preferredLanguages: { ["zh-Hant"] }).preference, .system)
    }

    @MainActor
    func testExistingManualChoicesAndInvalidPreferences() {
        let suite = "AppLanguageSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for preference in AppLanguagePreference.allCases where preference != .system {
            defaults.set(preference.rawValue, forKey: "save.appLanguage")
            XCTAssertEqual(AppLanguageSettings(userDefaults: defaults).preference, preference)
        }
        defaults.set("unknown", forKey: "save.appLanguage")
        XCTAssertEqual(AppLanguageSettings(userDefaults: defaults).preference, .system)
    }

    @MainActor
    func testAllFiveLanguagesHaveDisplayNamesFollowIOSAndServiceInstructions() {
        XCTAssertEqual(AppLanguage.allCases, [.english, .traditionalChinese, .simplifiedChinese, .japanese, .korean])
        XCTAssertEqual(AppLanguagePreference.allCases, [.system, .english, .traditionalChinese, .simplifiedChinese, .japanese, .korean])

        XCTAssertEqual(AppLanguage.english.displayName, "English")
        XCTAssertEqual(AppLanguage.traditionalChinese.displayName, "繁體中文")
        XCTAssertEqual(AppLanguage.simplifiedChinese.displayName, "简体中文")
        XCTAssertEqual(AppLanguage.japanese.displayName, "日本語")
        XCTAssertEqual(AppLanguage.korean.displayName, "한국어")

        for language in AppLanguage.allCases {
            let followIOS = AppLanguagePreference.system.displayName(language: language)
            XCTAssertFalse(followIOS.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if language != .english {
                XCTAssertNotEqual(followIOS, "Follow iOS", "Follow iOS must be localized for \(language)")
            }
            XCTAssertFalse(language.serviceOutputInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }

        XCTAssertTrue(AppLanguage.traditionalChinese.serviceOutputInstruction.contains("Map Stamp into natural Traditional Chinese"))
        XCTAssertTrue(AppLanguage.simplifiedChinese.serviceOutputInstruction.contains("Simplified Chinese"))
        XCTAssertTrue(AppLanguage.japanese.serviceOutputInstruction.contains("Japanese"))
        XCTAssertTrue(AppLanguage.korean.serviceOutputInstruction.contains("Korean"))
    }

    @MainActor
    func testAllSaveTextKeysAreNonEmptyAndLocalizedAcrossAllFiveLanguages() {
        let languageNeutralKeys: Set<SaveTextKey> = [.appName, .ok]
        for key in SaveTextKey.allCases {
            let english = SaveText.text(key, language: .english)
            XCTAssertFalse(english.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty English for \(key)")
            for language in AppLanguage.allCases {
                let value = SaveText.text(key, language: language)
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty \(language) for \(key)")
                if language != .english && !languageNeutralKeys.contains(key) {
                    XCTAssertNotEqual(value, english, "\(key) should not silently fall back to English for \(language)")
                }
            }
        }
    }

    @MainActor
    func testCountHelpersAreLocalizedAcrossAllFiveLanguages() {
        let suite = "AppLanguageSettingsTests.Counts.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppLanguageSettings(userDefaults: defaults)

        for language in AppLanguage.allCases {
            settings.language = language
            for count in [1, 3] {
                XCTAssertTrue(settings.memoWaitingText(count).contains("\(count)"))
                XCTAssertTrue(settings.savedCountText(count).contains("\(count)"))
                XCTAssertTrue(settings.visitedCountText(count).contains("\(count)"))
                XCTAssertTrue(settings.proofBackedCountText(count).contains("\(count)"))
                XCTAssertTrue(settings.cityCountText(count).contains("\(count)"))
                XCTAssertTrue(settings.waitingPlaceText(count).contains("\(count)"))
            }
            if language != .english {
                XCTAssertNotEqual(settings.savedCountText(2), "2 Map Stamps")
                XCTAssertNotEqual(settings.visitedCountText(2), "2 visited places")
                XCTAssertNotEqual(settings.cityCountText(2), "2 city stamps")
            }
        }
    }

    @MainActor
    func testSharedLabelsDoNotFallBackToEnglishAcrossAllNonEnglishLanguages() {
        XCTAssertEqual(PlaceCategory.cafe.displayName(language: .traditionalChinese), "咖啡")
        XCTAssertEqual(PlaceStatus.wantToGo.memoryCardLabel(language: .traditionalChinese), "地圖章")
        XCTAssertEqual(PlaceVisibility.publicGuide.displayName(language: .traditionalChinese), "分享推薦")
        XCTAssertEqual(SaveSocialLens.trending.title(language: .traditionalChinese), "熱門")
        XCTAssertEqual(SaveSearchObjectType.mapVisibleUnsavedPlace.displayName(language: .traditionalChinese), "尚未保存")
        XCTAssertEqual(SaveSearchUserState.sourceOnly.displayName(language: .traditionalChinese), "還需要線索")

        for language in AppLanguage.allCases where language != .english {
            XCTAssertNotEqual(PlaceCategory.cafe.displayName(language: language), "Cafe")
            XCTAssertNotEqual(PlaceStatus.wantToGo.memoryCardLabel(language: language), "Map Stamp")
            XCTAssertNotEqual(PlaceVisibility.publicGuide.displayName(language: language), "Share recommendation")
            XCTAssertNotEqual(SaveSocialLens.trending.title(language: language), "Trending")
            XCTAssertNotEqual(SaveSearchObjectType.mapVisibleUnsavedPlace.displayName(language: language), "Not saved yet")
            XCTAssertNotEqual(SaveSearchUserState.sourceOnly.displayName(language: language), "Needs one more clue")
        }
    }

    @MainActor
    func testEnglishSharedLabelsStayStable() {
        XCTAssertEqual(PlaceCategory.cafe.displayName(language: .english), "Cafe")
        XCTAssertEqual(PlaceStatus.wantToGo.memoryCardLabel(language: .english), "Map Stamp")
        XCTAssertEqual(PlaceVisibility.publicGuide.displayName(language: .english), "Share recommendation")
        XCTAssertEqual(SaveSocialLens.trending.title(language: .english), "Trending")
        XCTAssertEqual(SaveSearchObjectType.mapVisibleUnsavedPlace.displayName(language: .english), "Not saved yet")
        XCTAssertEqual(SaveSearchUserState.sourceOnly.displayName(language: .english), "Needs one more clue")
    }

    @MainActor
    func testCommunityRecommendationUsesPlaceFactsInsteadOfPrivateNote() {
        var place = recommendationPlace()
        place.note = "Private note: surprise birthday dinner"

        XCTAssertEqual(place.originRecommendationSummary, place.address)
    }

    @MainActor
    func testCommunityRecommendationHasSavvyOwnedSignalCopy() {
        let signal = recommendationPlace().socialSignal

        XCTAssertEqual(signal?.kind, .communityRecommendation)
        XCTAssertEqual(signal?.displayText, "Shared by Mina")
        XCTAssertEqual(signal?.kind.pinSystemImage, "person.crop.circle.badge.checkmark")
    }

    @MainActor
    func testMVPDrawerEntryCopyDoesNotPromoteTripPlanning() {
        XCTAssertEqual(
            SaveText.text(.askPlaceholder, language: .english),
            "Paste a link or ask about saved places..."
        )
        XCTAssertEqual(
            SaveText.text(.askPlaceholder, language: .traditionalChinese),
            "貼上連結，或問你收藏的地點..."
        )

        let englishSuggestions = SaveMVPDrawerEntryCopy.suggestions(language: .english)
        XCTAssertEqual(englishSuggestions, [
            "Paste a place link",
            "Search saved places",
            "Find boba from my saved places",
            "Review clues",
            "Open my map",
            "Share a place"
        ])
        XCTAssertFalse(englishSuggestions.contains { suggestion in
            suggestion.localizedCaseInsensitiveContains("plan") ||
                suggestion.localizedCaseInsensitiveContains("trip") ||
                suggestion.localizedCaseInsensitiveContains("itinerary")
        })

        let chineseSuggestions = SaveMVPDrawerEntryCopy.suggestions(language: .traditionalChinese)
        XCTAssertEqual(chineseSuggestions, [
            "貼上地點連結",
            "搜尋已保存地點",
            "從已保存地點找珍奶",
            "確認線索",
            "打開我的地圖",
            "分享一個地點"
        ])
        XCTAssertFalse(chineseSuggestions.contains { $0.contains("行程") || $0.contains("規劃") })

        for language in AppLanguage.allCases {
            let suggestions = SaveMVPDrawerEntryCopy.suggestions(language: language)
            XCTAssertEqual(suggestions.count, 6, "Expected 6 suggestions for \(language)")
            for item in suggestions {
                XCTAssertFalse(item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if language != .english {
                XCTAssertNotEqual(suggestions, englishSuggestions)
            }
            let note = SaveMVPDrawerEntryCopy.focusNote(language: language)
            XCTAssertFalse(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }

        XCTAssertTrue(SaveMVPDrawerEntryCopy.focusNote(language: .english).contains("place-memory loop"))
        XCTAssertTrue(SaveMVPDrawerEntryCopy.focusNote(language: .traditionalChinese).contains("地點記憶流程"))
    }

    @MainActor
    func testLanguageSettingsTracksObservationForEnvironmentConsumers() {
        let suiteName = "AppLanguageSettingsTests.\(UUID().uuidString)"
        let userDefaults = UserDefaults(suiteName: suiteName)!
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        let settings = AppLanguageSettings(userDefaults: userDefaults)
        settings.language = .english

        let invalidated = expectation(description: "language settings observation invalidated")
        withObservationTracking {
            _ = settings.text(.language)
        } onChange: {
            invalidated.fulfill()
        }

        settings.language = .traditionalChinese
        wait(for: [invalidated], timeout: 1)
        XCTAssertEqual(settings.text(.language), "語言")
        XCTAssertEqual(userDefaults.string(forKey: "save.appLanguage"), AppLanguage.traditionalChinese.rawValue)
    }

    @MainActor
    func testCityLabelsShareExtensionLanguageAndConsensusHelpersCoverAllFiveLanguages() {
        XCTAssertEqual(SaveHomeSearch.cityLabel(for: "losAngeles", language: .english), "Los Angeles")
        XCTAssertEqual(SaveHomeSearch.cityLabel(for: "losAngeles", language: .traditionalChinese), "洛杉磯")
        XCTAssertEqual(SaveHomeSearch.cityLabel(for: "losAngeles", language: .simplifiedChinese), "洛杉矶")
        XCTAssertEqual(SaveHomeSearch.cityLabel(for: "losAngeles", language: .japanese), "ロサンゼルス")
        XCTAssertEqual(SaveHomeSearch.cityLabel(for: "losAngeles", language: .korean), "로스앤젤레스")
        XCTAssertEqual(SaveHomeSearch.cityLabel(for: "seoul", language: .simplifiedChinese), "首尔")
        XCTAssertEqual(SaveHomeSearch.cityLabel(for: "seoul", language: .japanese), "ソウル")
        XCTAssertEqual(SaveHomeSearch.cityLabel(for: "seoul", language: .korean), "서울")

        XCTAssertEqual(ShareExtensionLanguage.current(preferredLanguages: ["zh-Hans-CN"]), .simplifiedChinese)
        XCTAssertEqual(ShareExtensionLanguage.current(preferredLanguages: ["zh-Hant-TW"]), .traditionalChinese)
        XCTAssertEqual(ShareExtensionLanguage.current(preferredLanguages: ["ja-JP"]), .japanese)
        XCTAssertEqual(ShareExtensionLanguage.current(preferredLanguages: ["ko-KR"]), .korean)
        XCTAssertEqual(ShareExtensionLanguage.current(preferredLanguages: ["fr-FR"]), .english)

        let kit = InboundChinaKit(
            zhTaxiCard: "上海市黄浦区",
            nearestMetroExit: "南京东路 2 号口",
            paymentSupport: ["alipay_foreign_card", "cash_cny"],
            orderingMode: "qr_table_order",
            bookingFriction: "walk_in_ok",
            amapMapUrl: nil
        )
        for language in AppLanguage.allCases {
            XCTAssertFalse(kit.displayPaymentLabel("alipay_foreign_card", language: language).isEmpty)
            XCTAssertNotNil(kit.displayOrderingMode(language: language))
            XCTAssertNotNil(kit.displayBookingFriction(language: language))
            for signal in PlaceTrustFeedbackSignal.allCases {
                let title = signal.chipTitle(language: language)
                XCTAssertFalse(title.isEmpty)
                if language != .english {
                    XCTAssertNotEqual(title, signal.chipTitle(language: .english))
                }
            }
        }
        XCTAssertEqual(kit.displayPaymentLabel("alipay_foreign_card", language: .simplifiedChinese), "支付宝外卡")
        XCTAssertEqual(kit.displayPaymentLabel("alipay_foreign_card", language: .japanese), "Alipay（海外カード）")
        XCTAssertEqual(kit.displayPaymentLabel("alipay_foreign_card", language: .korean), "알리페이(해외 카드)")
    }

    @MainActor
    private func recommendationPlace() -> Place {
        Place(
            id: UUID(uuidString: "7B095461-6957-4C5B-9F43-0C6D9A2F459A")!,
            name: "Koffee Mameya",
            address: "Shibuya City, Tokyo",
            latitude: 35.665,
            longitude: 139.710,
            category: .cafe,
            status: .wantToGo,
            note: nil,
            sourceUrl: "https://www.instagram.com/p/example/?utm_source=test",
            sourcePlatform: .instagram,
            priceRange: "$$",
            recommender: "Mina",
            googleRating: 4.6,
            createdAt: Date(timeIntervalSince1970: 1_721_865_600),
            visibility: .publicGuide,
            socialSignal: PlaceSocialSignal(
                kind: .communityRecommendation,
                lens: .forYou,
                friendNames: [],
                friendCount: 0,
                saveCount: 0,
                trendingRank: nil,
                categoryRank: nil,
                sourceLabel: "Mina",
                referrerId: "user-2",
                referralCode: nil
            )
        )
    }
}
