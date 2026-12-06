import Foundation

// MARK: - Language

/// Bilingual language selection for the App Clip instant shared place & handoff sheet.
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

/// Immutable commercial policy values referenced by the App Clip handoff.
///
/// In the `SAVEClip` target, `SavvyClipPolicyConfig.live` populates these directly from
/// `SAVEProAccessPolicy`. Keeping this pure value struct in `SavvyClipPaywallModels.swift`
/// lets `SAVETests` compile and verify policy parity cleanly without target coupling.
nonisolated struct SavvyClipPolicyConfig: Equatable, Sendable {
    let freeSavedPlaceLimit: Int
    let freeTrialDays: Int
    let showsAutomaticLaunchPaywall: Bool
    let termsURL: String
    let privacyURL: String

    static let `default` = SavvyClipPolicyConfig(
        freeSavedPlaceLimit: 100,
        freeTrialDays: 7,
        showsAutomaticLaunchPaywall: false,
        termsURL: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/",
        privacyURL: "https://savvy.jeezlabs.io/privacy"
    )
}

// MARK: - Instant Shared Place Model (0-Step Apple HIG App Clip)

/// Single-task shared place presented immediately when launching the App Clip —
/// zero onboarding wizard, zero login wall, 1-tap save to Savvy.
nonisolated struct SavvyClipSharedPlacePreview: Equatable, Sendable {
    let id: String
    let name: String
    let sharerName: String
    let heroImageName: String
    let englishDistrictCategory: String
    let traditionalChineseDistrictCategory: String
    let englishConsensusSummary: String
    let traditionalChineseConsensusSummary: String
    let englishFriendNote: String
    let traditionalChineseFriendNote: String
    let latitude: Double
    let longitude: Double

    func sharerPillText(language: SavvyClipLanguage) -> String {
        language.localized(
            english: "\(sharerName) shared with you",
            traditionalChinese: "\(sharerName) 分享給你"
        )
    }

    func districtCategory(language: SavvyClipLanguage) -> String {
        language.localized(
            english: englishDistrictCategory,
            traditionalChinese: traditionalChineseDistrictCategory
        )
    }

    func consensusBadgeText(language: SavvyClipLanguage) -> String {
        language.localized(
            english: "Zero-Ad Consensus · \(englishConsensusSummary)",
            traditionalChinese: "無業配共識 · \(traditionalChineseConsensusSummary)"
        )
    }

    func friendNote(language: SavvyClipLanguage) -> String {
        language.localized(
            english: englishFriendNote,
            traditionalChinese: traditionalChineseFriendNote
        )
    }

    func appleMapsURL() -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [
            URLQueryItem(name: "q", value: name),
            URLQueryItem(name: "ll", value: "\(latitude),\(longitude)"),
        ]
        return components?.url
    }

    static let featured = SavvyClipSharedPlacePreview(
        id: "hidden-moon-cafe",
        name: "Hidden Moon Café",
        sharerName: "Maya",
        heroImageName: "ClipHeroCafe",
        englishDistrictCategory: "Da'an · Late-night Pour-over",
        traditionalChineseDistrictCategory: "大安區 · 深夜手沖咖啡",
        englishConsensusSummary: "Quiet alley pour-over",
        traditionalChineseConsensusSummary: "靜巷深夜手沖",
        englishFriendNote: "“Quiet seats & floral pour-over past midnight.”",
        traditionalChineseFriendNote: "「大安路靜巷裡的深夜手沖，花香淺焙開到午夜。」",
        latitude: 25.0338,
        longitude: 121.5469
    )
}

// MARK: - Instant Save & Compact Post-Save Handoff State Machine

/// Pure state machine for the 0-step App Clip flow:
/// `.ready` (instant shared place) -> `tapSave()` -> `.saved` + compact half-sheet handoff
/// -> `requestAppStoreOverlay()` -> native `SKOverlay.AppClipConfiguration(position: .bottom)`.
nonisolated struct SavvyClipInstantSaveState: Equatable, Sendable {
    enum SavePhase: Equatable, Sendable {
        case ready
        case saved
    }

    private(set) var phase: SavePhase
    private(set) var showsHandoffSheet: Bool
    private(set) var presentsAppStoreOverlay: Bool

    init(initiallyShowsHandoffSheet: Bool = false) {
        if initiallyShowsHandoffSheet {
            self.phase = .saved
            self.showsHandoffSheet = true
        } else {
            self.phase = .ready
            self.showsHandoffSheet = false
        }
        self.presentsAppStoreOverlay = false
    }

    var isSaved: Bool {
        phase == .saved
    }

    mutating func tapSave() {
        phase = .saved
        showsHandoffSheet = true
    }

    mutating func dismissHandoffSheet() {
        showsHandoffSheet = false
        presentsAppStoreOverlay = false
    }

    mutating func requestAppStoreOverlay() {
        presentsAppStoreOverlay = true
    }

    mutating func dismissAppStoreOverlay() {
        presentsAppStoreOverlay = false
    }
}

// MARK: - Bilingual Copy Helpers

nonisolated enum SavvyClipInstantCopy {
    static func microContext(language: SavvyClipLanguage) -> String {
        language.localized(
            english: "1-tap save to your map · No sign-in needed",
            traditionalChinese: "一鍵收進你的地圖 · 無須登入"
        )
    }

    static func primarySaveButton(isSaved: Bool, language: SavvyClipLanguage) -> String {
        if isSaved {
            return language.localized(
                english: "Saved · Get Full Savvy",
                traditionalChinese: "已收進清單 · 取得完整版"
            )
        }
        return language.localized(
            english: "Save to Savvy",
            traditionalChinese: "一鍵存進 Savvy"
        )
    }

    static func openInAppleMaps(language: SavvyClipLanguage) -> String {
        language.localized(
            english: "Open in Apple Maps",
            traditionalChinese: "在蘋果地圖開啟"
        )
    }
}

nonisolated enum SavvyClipHandoffCopy {
    static func savedPill(language: SavvyClipLanguage) -> String {
        language.localized(
            english: "Saved for your Savvy wall",
            traditionalChinese: "已幫你收好這家店"
        )
    }

    static func headline(language: SavvyClipLanguage) -> String {
        language.localized(
            english: "Keep it in Savvy",
            traditionalChinese: "把這家店帶進完整版 Savvy"
        )
    }

    static func valueLine(
        policy: SavvyClipPolicyConfig = .default,
        language: SavvyClipLanguage
    ) -> String {
        let days = policy.freeTrialDays
        return language.localized(
            english: "Install the full app to build your Gallery Wall, 2D Map & try Savvy Pro free for \(days) days.",
            traditionalChinese: "下載完整版即可整理私人相片牆、地圖，並享 \(days) 天 Savvy Pro 免費試用。"
        )
    }

    static func getAppCTA(language: SavvyClipLanguage) -> String {
        language.localized(
            english: "Get Savvy on the App Store",
            traditionalChinese: "前往 App Store 取得完整版"
        )
    }

    static func doneButton(language: SavvyClipLanguage) -> String {
        language.localized(
            english: "Done",
            traditionalChinese: "先逛一下"
        )
    }
}

// MARK: - QA Launch Argument Parser

/// Pure `#if DEBUG`-oriented QA launch mode resolver for `SAV-EClipApp`.
///
/// Returns `nil` when no `--qa-clip-*` argument is present so standard shared-link
/// invocations and existing `--uitest-clip-screen` screenshot tests are never intercepted.
nonisolated enum SavvyClipQALaunchMode: Equatable, Sendable {
    case instantPlace(showsHandoffSheet: Bool, language: SavvyClipLanguage)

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

    static func resolve(
        arguments: [String],
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> SavvyClipQALaunchMode? {
        let language = SavvyClipLanguage.resolved(
            arguments: arguments,
            preferredLanguages: preferredLanguages
        )

        if arguments.contains("--qa-clip-paywall-limit")
            || arguments.contains("--qa-clip-paywall-onboarding")
            || arguments.contains("--qa-clip-paywall") {
            return .instantPlace(showsHandoffSheet: true, language: language)
        }
        if arguments.contains("--qa-clip-onboarding-flow")
            || arguments.contains("--qa-clip-onboarding") {
            return .instantPlace(showsHandoffSheet: false, language: language)
        }
        return nil
    }
}
