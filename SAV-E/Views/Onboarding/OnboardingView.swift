import SwiftUI
import UIKit

/// Deterministic rotating copy model retained for `OnboardingSampleClueTests` compatibility.
nonisolated enum OnboardingCutoutWordSwap {
    struct Pair: Equatable, Sendable {
        let struck: String
        let replacement: String
        let highlightHex: String
    }

    static func pairs(language: AppLanguage) -> [Pair] {
        switch language {
        case .traditionalChinese:
            return [
                Pair(struck: "截圖", replacement: "好店", highlightHex: "FCDDEA"),
                Pair(struck: "連結", replacement: "地圖", highlightHex: "E4EFE7"),
                Pair(struck: "貼文", replacement: "旅程", highlightHex: "F9F0CF"),
            ]
        case .english:
            return [
                Pair(struck: "screenshot", replacement: "spot", highlightHex: "FCDDEA"),
                Pair(struck: "link", replacement: "café", highlightHex: "E4EFE7"),
                Pair(struck: "post", replacement: "trip", highlightHex: "F9F0CF"),
            ]
        }
    }

    static func nextIndex(after current: Int, count: Int, reduceMotion: Bool) -> Int {
        guard count > 0 else { return 0 }
        if reduceMotion { return 0 }
        return (current + 1) % count
    }
}

/// Personalization Step 1: where the user discovers places most often.
enum OnboardingSocialSource: String, CaseIterable, Identifiable, Equatable, Sendable {
    case instagram
    case threads
    case xiaohongshu
    case maps

    var id: String { rawValue }

    func chipLabel(language: AppLanguage) -> String {
        switch self {
        case .instagram: return "Instagram"
        case .threads: return "Threads"
        case .xiaohongshu: return "小紅書"
        case .maps: return language.localized(english: "Maps", traditionalChinese: "地圖")
        }
    }

    func shareCueShortLabel(language: AppLanguage) -> String {
        switch self {
        case .instagram: return "IG"
        case .threads: return "Threads"
        case .xiaohongshu: return "小紅書"
        case .maps: return language.localized(english: "Maps", traditionalChinese: "地圖")
        }
    }

    func step1Subtitle(language: AppLanguage) -> String {
        switch self {
        case .instagram:
            return language.localized(
                english: "Share any IG Reel or post to Savvy — keep the link right beside the spot.",
                traditionalChinese: "看到心動的 IG 貼文或 Reels，一按分享存進 Savvy，原連結一起留著。"
            )
        case .threads:
            return language.localized(
                english: "Share any Threads pick to Savvy — no more great spots buried in screenshots.",
                traditionalChinese: "刷到 Threads 網友口袋名單，一按分享存進 Savvy，不再埋沒在相簿裡。"
            )
        case .xiaohongshu:
            return language.localized(
                english: "Share any 小紅書 guide to Savvy — turn saved posts into real spots on your map.",
                traditionalChinese: "看到小紅書探店筆記，一按分享存進 Savvy，把珍藏變成地圖上的真店。"
            )
        case .maps:
            return language.localized(
                english: "Bring scattered Maps pins into Savvy — paired with real stories and zero-ad notes.",
                traditionalChinese: "把散落在地圖裡的星號收進 Savvy，配上真實口碑與無業配筆記。"
            )
        }
    }

    func step3Eyebrow(language: AppLanguage) -> String {
        switch self {
        case .instagram:
            return language.localized(english: "YOUR INSTAGRAM STARTER WALL", traditionalChinese: "你的 IG 專屬初始相片牆")
        case .threads:
            return language.localized(english: "YOUR THREADS STARTER WALL", traditionalChinese: "你的 THREADS 專屬初始相片牆")
        case .xiaohongshu:
            return language.localized(english: "YOUR 小紅書 STARTER WALL", traditionalChinese: "你的小紅書專屬初始相片牆")
        case .maps:
            return language.localized(english: "YOUR MAPS STARTER WALL", traditionalChinese: "你的地圖專屬初始相片牆")
        }
    }

    func sourceNoun(language: AppLanguage) -> String {
        switch self {
        case .instagram: return "IG"
        case .threads: return "Threads"
        case .xiaohongshu: return "小紅書"
        case .maps: return language.localized(english: "Maps", traditionalChinese: "地圖")
        }
    }
}

/// Personalization Step 2: emotional pain-point resonance for saved-spot backlog.
enum OnboardingBacklogTier: String, CaseIterable, Identifiable, Equatable, Sendable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var pillLabel: String {
        switch self {
        case .small: return "< 20"
        case .medium: return "20–100"
        case .large: return "100+"
        }
    }

    func step2Headline(language: AppLanguage) -> String {
        switch self {
        case .small:
            return language.localized(
                english: "Keep your next 20 spots off messy screenshots.",
                traditionalChinese: "別讓這 20 間口袋名單埋在相簿裡。"
            )
        case .medium:
            return language.localized(
                english: "Rescue 60+ spots before they get forgotten.",
                traditionalChinese: "把這 60+ 間差點被遺忘的好店救回地圖。"
            )
        case .large:
            return language.localized(
                english: "Turn 100+ buried saves into a weekend map.",
                traditionalChinese: "讓 100+ 則埋沒的珍藏，變成這週末的地圖。"
            )
        }
    }

    func step3Subtitle(source: OnboardingSocialSource, language: AppLanguage) -> String {
        let noun = source.sourceNoun(language: language)
        switch self {
        case .small:
            return language.localized(
                english: "Rescued from screenshots — ready to keep your next 20 \(noun) saves organized.",
                traditionalChinese: "已收錄無業配真店，隨時接住你接下來的 20 間 \(noun) 口袋名單。"
            )
        case .medium:
            return language.localized(
                english: "Rescued from screenshots — ready to bring in your 60+ \(noun) saves.",
                traditionalChinese: "已收錄無業配真店，隨時把你 60+ 則 \(noun) 珍藏一鍵匯入。"
            )
        case .large:
            return language.localized(
                english: "Rescued from screenshots — ready to turn your 100+ \(noun) saves into a weekend map.",
                traditionalChinese: "已收錄無業配真店，準備把你 100+ 則 \(noun) 珍藏變成這週末的地圖。"
            )
        }
    }
}

/// Interactive Taipei starter places shown on Onboarding Step 3 so users
/// experience a tactile first-save moment before sign-in.
struct OnboardingStarterSpot: Identifiable, Equatable, Sendable {
    let id: String
    let englishName: String
    let chineseName: String
    let bundledFileName: String?
    let assetName: String?

    func displayName(language: AppLanguage) -> String {
        language.localized(english: englishName, traditionalChinese: chineseName)
    }

    static let taipeiStarters: [OnboardingStarterSpot] = [
        OnboardingStarterSpot(
            id: "starter.raohe-pepper-bun",
            englishName: "Raohe Market",
            chineseName: "饒河夜市",
            bundledFileName: "raohe-pepper-bun.jpg",
            assetName: nil
        ),
        OnboardingStarterSpot(
            id: "starter.hidden-moon-cafe",
            englishName: "Hidden Moon",
            chineseName: "隱月咖啡",
            bundledFileName: nil,
            assetName: "OnboardingNightCafe"
        ),
        OnboardingStarterSpot(
            id: "starter.fubon-art-museum",
            englishName: "Fubon Art",
            chineseName: "富邦美術館",
            bundledFileName: "fubon-museum.jpg",
            assetName: nil
        ),
    ]

    static let defaultSelectedIDs: [String] = ["starter.hidden-moon-cafe"]

    static func toggle(_ spotID: String, in selectedIDs: [String]) -> [String] {
        if let index = selectedIDs.firstIndex(of: spotID) {
            var updated = selectedIDs
            updated.remove(at: index)
            return updated
        }
        return selectedIDs + [spotID]
    }

    static func counterLabel(savedCount: Int, totalCount: Int, language: AppLanguage) -> String {
        guard savedCount > 0 else {
            return language.localized(
                english: "Tap spots to save",
                traditionalChinese: "點擊照片直接收藏"
            )
        }
        if savedCount >= totalCount {
            return language.localized(
                english: "\(savedCount) saved",
                traditionalChinese: "已收藏 \(savedCount) 間"
            )
        }
        return language.localized(
            english: "\(savedCount)/\(totalCount) saved",
            traditionalChinese: "已收藏 \(savedCount)/\(totalCount)"
        )
    }
}

/// Editorial full-bleed 3-step onboarding in Savvy's adaptive `SaveBrandUI`
/// visual system. One local example walks from social post to Zero-Ad Consensus
/// to a private Gallery Wall & Map Stamp; personal input routes cleanly into
/// the pending-clue handoff after sign-in.
struct OnboardingView: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicType

    @State private var step: OnboardingStep
    @State private var selectedSource: OnboardingSocialSource = .instagram
    @State private var selectedBacklog: OnboardingBacklogTier = .medium
    @State private var selectedStarterIDs: [String] = OnboardingStarterSpot.defaultSelectedIDs
    @State private var wordSwapIndex = 0
    @State private var showsLanguage = false
    @State private var showsInput = false
    @State private var showsRejection = false
    @State private var showsOneLineIntro: Bool
    @State private var clueText = ""

    private let isReplay: Bool
    private let showsProPreviewOption: Bool
    private let onRequestPaywall: (() -> Void)?
    private let onComplete: (String?) -> Void

    private var language: AppLanguage { languageSettings.language }

    init(
        isReplay: Bool = false,
        showsProPreviewOption: Bool = false,
        onRequestPaywall: (() -> Void)? = nil,
        onComplete: @escaping (String?) -> Void
    ) {
        self.isReplay = isReplay
        self.showsProPreviewOption = showsProPreviewOption
        self.onRequestPaywall = onRequestPaywall
        self.onComplete = onComplete
#if DEBUG
        let initialStep = Self.resolvedInitialStep(arguments: ProcessInfo.processInfo.arguments)
#else
        let initialStep: OnboardingStep = .clue
#endif
        _step = State(initialValue: initialStep)
        _showsOneLineIntro = State(
            initialValue: Self.shouldShowOneLineIntro(
                isReplay: isReplay,
                initialStep: initialStep,
                reduceMotion: UIAccessibility.isReduceMotionEnabled,
                arguments: ProcessInfo.processInfo.arguments
            )
        )
    }

    static func shouldShowOneLineIntro(
        isReplay: Bool,
        initialStep: OnboardingStep,
        reduceMotion: Bool,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Bool {
        _ = isReplay
        guard !reduceMotion, initialStep == .clue else { return false }
        if arguments.contains("--uitest-skip-opening") { return false }
        if arguments.contains(where: { $0.hasPrefix("--uitest-") })
            && !arguments.contains("--uitest-show-onboarding-intro") {
            return false
        }
        return true
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 710
            let topInset = proxy.safeAreaInsets.top
            let heroFraction: CGFloat = step == .candidate
                ? (compact ? 0.40 : 0.43)
                : (compact ? 0.45 : 0.49)
            let heroHeight: CGFloat = dynamicType.isAccessibilitySize
                ? 196
                : min(max(proxy.size.height * heroFraction, 270), 430)

            ZStack(alignment: .top) {
                SaveBrandUI.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        editorialHero(
                            width: proxy.size.width,
                            height: heroHeight + topInset,
                            topInset: topInset
                        )
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("onboarding.postcard.\(step)")

                        editorialCopyBlock(compact: compact)
                            .padding(.horizontal, SaveLayout.screenMargin)
                            .padding(.top, compact ? SaveSpace.xs : SaveSpace.sm)
                            .padding(.bottom, SaveSpace.md)
                            .frame(maxWidth: 480, alignment: .leading)
                            .frame(maxWidth: .infinity)
                    }
                    .frame(width: proxy.size.width)
                }
                .ignoresSafeArea(edges: .top)
                .scrollIndicators(.hidden)

                floatingTopChrome
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                actions
                    .padding(.horizontal, SaveLayout.screenMargin)
                    .padding(.top, SaveSpace.xs)
                    .background(
                        LinearGradient(
                            stops: [
                                .init(color: SaveBrandUI.canvas.opacity(0), location: 0),
                                .init(color: SaveBrandUI.canvas.opacity(0.92), location: 0.22),
                                .init(color: SaveBrandUI.canvas, location: 0.45),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea(edges: .bottom)
                    )
            }
            .foregroundStyle(SaveBrandUI.ink)
            .overlay {
                if showsOneLineIntro && !reduceMotion {
                    ZStack(alignment: .bottomTrailing) {
                        SavvyOneLineOpeningView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        Text(languageSettings.localized(english: "Tap to skip", traditionalChinese: "輕點略過"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(hex: "6E6E73"))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color(hex: "F2F2F5"), in: Capsule())
                            .padding(.trailing, 20)
                            .padding(.bottom, max(20, proxy.safeAreaInsets.bottom + 8))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.25)) {
                            showsOneLineIntro = false
                        }
                    }
                    .transition(.opacity)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(languageSettings.localized(english: "Skip intro animation", traditionalChinese: "略過開場動畫"))
                    .accessibilityIdentifier("onboarding.oneLineIntro")
                }
            }
            .task(id: showsOneLineIntro) {
                guard showsOneLineIntro else { return }
                if reduceMotion {
                    showsOneLineIntro = false
                    return
                }
                let holdMillis = Int((SavvyOneLineOpeningView.drawDuration + 0.35) * 1000)
                try? await Task.sleep(for: .milliseconds(holdMillis))
                guard !Task.isCancelled, showsOneLineIntro else { return }
                withAnimation(.easeOut(duration: 0.42)) {
                    showsOneLineIntro = false
                }
            }
        }
        .task(id: "\(language.rawValue)-\(reduceMotion)") {
            wordSwapIndex = 0
            guard !reduceMotion else { return }
            let pairs = OnboardingCutoutWordSwap.pairs(language: language)
            guard pairs.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.4))
                guard !Task.isCancelled else { break }
                withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                    wordSwapIndex = OnboardingCutoutWordSwap.nextIndex(
                        after: wordSwapIndex,
                        count: pairs.count,
                        reduceMotion: reduceMotion
                    )
                }
            }
        }
        .sheet(isPresented: $showsLanguage) { languageSheet }
        .sheet(isPresented: $showsInput) { inputSheet }
        .sheet(isPresented: $showsRejection) { rejectionSheet }
    }

    private var coralAccent: Color {
        colorScheme == .dark
            ? Color(hex: "FF7B8E")
            : Color(hex: "F26B7E")
    }

    private var emeraldInk: Color {
        colorScheme == .dark
            ? Color(red: 0.72, green: 0.96, blue: 0.80)
            : Color(red: 0.09, green: 0.44, blue: 0.27)
    }

    private var emeraldFill: Color {
        colorScheme == .dark
            ? Color(red: 0.10, green: 0.28, blue: 0.20)
            : Color(red: 0.87, green: 0.96, blue: 0.91)
    }

    // MARK: - Floating Frosted Top Chrome

    private var floatingTopChrome: some View {
        HStack(spacing: SaveSpace.xs) {
            if let previous = step.previous {
                Button {
                    SaveHaptics.select()
                    move(to: previous)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: SaveLayout.minTap, height: SaveLayout.minTap)
                        .modifier(OnboardingHeroGlassModifier(shape: Circle()))
                        .contentShape(Circle())
                }
                .savvyPressFeedback()
                .accessibilityLabel(text("Back", "返回"))
                .accessibilityIdentifier("onboarding.back")
            } else {
                SaveFirstRunBrandLockup(compact: true, onDarkPhoto: true)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 38)
                    .modifier(OnboardingHeroGlassModifier(shape: Capsule()))
            }

            Spacer(minLength: SaveSpace.xs)

            stepPillIndicator

            Button {
                SaveHaptics.tap()
                showsLanguage = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe")
                        .font(.system(size: 13, weight: .semibold))
                        .accessibilityHidden(true)
                    if !dynamicType.isAccessibilitySize {
                        Text(language == .english ? "EN" : "繁中")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                    }
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 13)
                .frame(minWidth: SaveLayout.minTap, minHeight: SaveLayout.minTap)
                .modifier(OnboardingHeroGlassModifier(shape: Capsule()))
                .contentShape(Capsule())
            }
            .savvyPressFeedback()
            .accessibilityLabel(text("Choose language", "選擇語言"))
            .accessibilityIdentifier("onboarding.language")

            if isReplay {
                Button {
                    SaveHaptics.tap()
                    onComplete(nil)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: SaveLayout.minTap, height: SaveLayout.minTap)
                        .modifier(OnboardingHeroGlassModifier(shape: Circle()))
                        .contentShape(Circle())
                }
                .savvyPressFeedback()
                .accessibilityLabel(text("Close tutorial", "關閉教學"))
                .accessibilityIdentifier("onboarding.close")
            }
        }
        .padding(.horizontal, SaveLayout.screenMargin)
        .padding(.top, SaveSpace.xs)
    }

    private var stepPillIndicator: some View {
        HStack(spacing: 5) {
            ForEach(OnboardingStep.allCases, id: \.self) { item in
                Capsule()
                    .fill(item == step ? Color.white : Color.white.opacity(0.42))
                    .frame(width: item == step ? 18 : 6, height: 5)
            }
            Text(step.stepCounterText)
                .font(.system(.caption2, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.92))
                .padding(.leading, 3)
        }
        .padding(.horizontal, 11)
        .frame(height: 32)
        .modifier(OnboardingHeroGlassModifier(shape: Capsule()))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            text("Step \(step.stepNumber) of 3", "第 \(step.stepNumber) 步，共 3 步")
        )
    }

    // MARK: - Full-Bleed Editorial Hero

    private func editorialHero(width: CGFloat, height: CGFloat, topInset: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .frame(width: width, height: height)
                .overlay {
                    heroPhotographyStage(width: width, height: height, topInset: topInset)
                }
                .clipped()

            // Top contrast scrim for floating chrome legibility over bright imagery
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.42),
                        Color.black.opacity(0.14),
                        Color.clear,
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: topInset + 96)
                Spacer(minLength: 0)
            }
            .allowsHitTesting(false)

            // Multi-stop feathered dissolve seamlessly into canvas
            LinearGradient(
                stops: [
                    .init(color: SaveBrandUI.canvas.opacity(0), location: 0.0),
                    .init(color: SaveBrandUI.canvas.opacity(0.06), location: 0.42),
                    .init(color: SaveBrandUI.canvas.opacity(0.55), location: 0.74),
                    .init(color: SaveBrandUI.canvas.opacity(0.92), location: 0.91),
                    .init(color: SaveBrandUI.canvas, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: height * 0.54)
            .allowsHitTesting(false)

            heroFloatingProductOverlay
                .padding(.horizontal, SaveLayout.screenMargin)
                .padding(.bottom, SaveSpace.md)
                .frame(maxWidth: 480)
        }
        .frame(width: width, height: height)
        .clipped()
    }

    @ViewBuilder
    private func heroPhotographyStage(width: CGFloat, height: CGFloat, topInset: CGFloat) -> some View {
        switch step {
        case .clue:
            Image("OnboardingNightCafe")
                .resizable()
                .scaledToFill()
                .frame(width: width, height: height)
                .clipped()
                .transition(.opacity)
                .accessibilityLabel(
                    text("Warm dusk boutique cafe facade", "溫暖黃昏的精品咖啡店門面")
                )

        case .candidate:
            OnboardingBundledPhoto(fileName: "fu-hang-soy-milk.jpg")
                .frame(width: width, height: height)
                .clipped()
                .transition(.opacity)
                .accessibilityLabel(
                    text("Warm local breakfast table in Taipei", "台北在地早餐桌面實景")
                )

        case .mapStamp:
            galleryWallSpreadHero(width: width, height: height, topInset: topInset)
                .transition(.opacity)
        }
    }

    private func galleryWallSpreadHero(width: CGFloat, height: CGFloat, topInset: CGFloat) -> some View {
        ZStack {
            // Soft atmospheric backdrop from warm storefront photo
            OnboardingBundledPhoto(fileName: "mei-36.jpg")
                .frame(width: width, height: height)
                .blur(radius: 26)
                .scaleEffect(1.12)
                .overlay(
                    (colorScheme == .dark ? SaveBrandUI.canvas.opacity(0.55) : SaveBrandUI.ink.opacity(0.24))
                )
                .clipped()
                .accessibilityHidden(true)

            // Editorial 3-photo interactive Gallery Wall spread with crisp museum mats
            HStack(spacing: -12) {
                interactiveStarterFrame(
                    spot: OnboardingStarterSpot.taipeiStarters[0],
                    width: 118,
                    height: 156,
                    angle: reduceMotion ? 0 : -6.5,
                    offsetY: 16,
                    labelAlignment: .bottomLeading
                )

                interactiveStarterFrame(
                    spot: OnboardingStarterSpot.taipeiStarters[1],
                    width: 150,
                    height: 194,
                    angle: reduceMotion ? 0 : 1.0,
                    offsetY: -8,
                    labelAlignment: .bottom
                )
                .zIndex(2)

                interactiveStarterFrame(
                    spot: OnboardingStarterSpot.taipeiStarters[2],
                    width: 118,
                    height: 156,
                    angle: reduceMotion ? 0 : 6.5,
                    offsetY: 20,
                    labelAlignment: .bottomTrailing
                )
            }
            .padding(.top, topInset + 16)
            .padding(.bottom, 56)
        }
        .frame(width: width, height: height)
        .clipped()
    }

    private func interactiveStarterFrame(
        spot: OnboardingStarterSpot,
        width: CGFloat,
        height: CGFloat,
        angle: Double,
        offsetY: CGFloat,
        labelAlignment: Alignment
    ) -> some View {
        let isSaved = selectedStarterIDs.contains(spot.id)
        let innerRadius: CGFloat = spot.assetName != nil ? 15 : 13
        let outerRadius: CGFloat = spot.assetName != nil ? 20 : 17
        let spotName = spot.displayName(language: language)

        return Button {
            toggleStarterSpot(spot.id)
        } label: {
            ZStack(alignment: labelAlignment) {
                Group {
                    if let assetName = spot.assetName {
                        Image(assetName)
                            .resizable()
                            .scaledToFill()
                    } else if let fileName = spot.bundledFileName {
                        OnboardingBundledPhoto(fileName: fileName)
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.72)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                Text(spotName)
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: innerRadius, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Image(systemName: isSaved ? "checkmark" : "plus")
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(Color.white)
                    .frame(width: 26, height: 26)
                    .background(
                        isSaved ? coralAccent : Color.black.opacity(0.48),
                        in: Circle()
                    )
                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1.5))
                    .shadow(color: (isSaved ? coralAccent : Color.black).opacity(0.32), radius: 6, y: 2)
                    .padding(7)
            }
            .padding(5)
            .background(Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: outerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                    .stroke(isSaved ? coralAccent : Color.clear, lineWidth: 2.2)
            )
            .shadow(color: Color.black.opacity(isSaved ? 0.30 : 0.22), radius: 16, y: 10)
            .scaleEffect(isSaved && !reduceMotion ? 1.03 : 1.0)
            .rotationEffect(.degrees(angle))
            .offset(y: offsetY)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            isSaved
                ? text("\(spotName), saved", "\(spotName)，已收藏")
                : text("Save \(spotName)", "收藏 \(spotName)")
        )
        .accessibilityAddTraits(isSaved ? .isSelected : [])
        .accessibilityIdentifier("onboarding.starter.\(spot.id)")
    }

    // MARK: - Floating Liquid Glass Product Overlays

    @ViewBuilder
    private var heroFloatingProductOverlay: some View {
        switch step {
        case .clue:
            floatingSocialClueOverlay
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        case .candidate:
            floatingConsensusPinOverlay
                .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
        case .mapStamp:
            floatingMapStampOverlay
                .transition(reduceMotion ? .opacity : .scale(scale: 1.14).combined(with: .opacity))
        }
    }

    private var floatingSocialClueOverlay: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Dynamic Day-0 Share Extension habit cue driven by selected social source
            HStack(spacing: 5) {
                Text(selectedSource.shareCueShortLabel(language: language))
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .foregroundStyle(SaveBrandUI.ink)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(SaveBrandUI.soft.opacity(0.96), in: Capsule())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(SaveBrandUI.muted)
                    .accessibilityHidden(true)

                HStack(spacing: 3) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 9, weight: .bold))
                    Text(text("Share", "分享"))
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(coralAccent, in: Capsule())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(SaveBrandUI.muted)
                    .accessibilityHidden(true)

                Text("Savvy")
                    .font(.system(.caption2, design: .rounded, weight: .black))
                    .foregroundStyle(SaveBrandUI.actionInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(SaveBrandUI.brand, in: Capsule())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)

                Text(text("EXAMPLE", "示範素材"))
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(SaveBrandUI.muted.opacity(0.85))
                    .lineLimit(1)
            }
            .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.82), value: selectedSource)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                text(
                    "Share from \(selectedSource.chipLabel(language: .english)) to Savvy",
                    "從 \(selectedSource.chipLabel(language: .traditionalChinese)) 按分享就能存進 Savvy"
                )
            )
            .accessibilityIdentifier("onboarding.shareCue")

            Text(
                text(
                    "“A little patio. Saving this for a slow afternoon.”",
                    "「有小庭院的咖啡店，下次想在這裡待一下午。」"
                )
            )
            .font(.system(.subheadline, design: .rounded, weight: .semibold))
            .foregroundStyle(SaveBrandUI.ink)
            .fixedSize(horizontal: false, vertical: true)

            // 1-row personalized source selector
            HStack(spacing: 6) {
                ForEach(OnboardingSocialSource.allCases) { source in
                    let isSelected = selectedSource == source
                    Button {
                        SaveHaptics.select()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)) {
                            selectedSource = source
                        }
                    } label: {
                        Text(source.chipLabel(language: language))
                            .font(.system(.caption2, design: .rounded, weight: isSelected ? .bold : .semibold))
                            .foregroundStyle(isSelected ? SaveBrandUI.actionInk : SaveBrandUI.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .padding(.horizontal, 8)
                            .frame(minHeight: 36)
                            .frame(maxWidth: .infinity)
                            .background(
                                isSelected
                                    ? SaveBrandUI.brand
                                    : SaveBrandUI.surface.opacity(colorScheme == .dark ? 0.35 : 0.72),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    isSelected ? Color.clear : SaveBrandUI.ink.opacity(colorScheme == .dark ? 0.16 : 0.10),
                                    lineWidth: 0.8
                                )
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("onboarding.source.\(source.rawValue)")
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.65), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.12), radius: 18, y: 8)
    }

    private var floatingConsensusPinOverlay: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                Image("OnboardingNightCafe")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 52, height: 52)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.white, lineWidth: 2.5))
                    .shadow(color: Color.black.opacity(0.20), radius: 8, y: 4)

                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(SaveBrandUI.brand, Color.white)
                    .offset(x: 3, y: 3)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text("Hidden Moon Cafe")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    zeroAdBadge
                }

                HStack(spacing: 6) {
                    Text(step == .candidate ? text("Review Candidate", "待確認地點") : text("Map Stamp · Example", "地圖章・範例"))
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.brand)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(SaveBrandUI.soft.opacity(0.9), in: Capsule())

                    Text(text("Quiet patio · 15m brunch wait", "安靜庭院・週末約等 15 分"))
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(SaveBrandUI.muted)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.65), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.12), radius: 18, y: 8)
    }

    private var floatingMapStampOverlay: some View {
        let savedCount = selectedStarterIDs.count
        let totalCount = OnboardingStarterSpot.taipeiStarters.count
        let counterText = OnboardingStarterSpot.counterLabel(
            savedCount: savedCount,
            totalCount: totalCount,
            language: language
        )
        return HStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(SaveBrandUI.actionInk)
                .frame(width: 34, height: 34)
                .background(SaveBrandUI.brand, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Hidden Moon Cafe")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(SaveBrandUI.ink)
                    .lineLimit(1)

                Text(text("Tap any spot to save", "點照片加入收藏"))
                    .font(.system(.caption2, design: .rounded, weight: .medium))
                    .foregroundStyle(SaveBrandUI.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                if savedCount > 0 {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10, weight: .bold))
                        .accessibilityHidden(true)
                }
                Text(counterText)
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(
                savedCount >= totalCount
                    ? emeraldInk
                    : (savedCount > 0 ? Color.white : SaveBrandUI.ink)
            )
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                (savedCount >= totalCount
                    ? emeraldFill
                    : (savedCount > 0 ? Color(hex: "D94B62") : SaveBrandUI.soft)),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(
                    savedCount >= totalCount ? emeraldInk.opacity(0.28) : Color.clear,
                    lineWidth: 0.8
                )
            )
            .accessibilityIdentifier("onboarding.starterCount")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(colorScheme == .dark ? 0.22 : 0.7), lineWidth: 1)
        )
        .shadow(color: SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.30 : 0.16), radius: 16, y: 8)
    }

    private var zeroAdBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 10, weight: .bold))
                .accessibilityHidden(true)
            Text(text("Zero-Ad", "無業配"))
                .font(.system(.caption2, design: .rounded, weight: .bold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(emeraldInk)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(emeraldFill.opacity(0.95), in: Capsule())
    }

    // MARK: - Borderless Editorial Copy

    private func editorialCopyBlock(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? SaveSpace.xs : 10) {
            if step == .candidate {
                backlogSelectorBlock
            } else {
                wordSwapEyebrow
            }

            Text(resolvedStepHeadline)
                .font(
                    compact
                        ? .system(.title2, design: .rounded, weight: .black)
                        : .system(.title, design: .rounded, weight: .black)
                )
                .foregroundStyle(SaveBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(1)
                .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: selectedBacklog)
                .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: selectedStarterIDs.count)
                .accessibilityIdentifier("onboarding.title")

            Text(resolvedStepSubtitle)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(SaveBrandUI.muted)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: selectedSource)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: selectedBacklog)
        }
    }

    private var backlogSelectorBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                text(
                    "How many saved spots are buried in your phone?",
                    "你手機裡積了多少「以後要去」的截圖或珍藏？"
                )
            )
            .font(.system(.caption, design: .rounded, weight: .bold))
            .foregroundStyle(SaveBrandUI.muted)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                ForEach(OnboardingBacklogTier.allCases) { tier in
                    let isSelected = selectedBacklog == tier
                    Button {
                        SaveHaptics.select()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)) {
                            selectedBacklog = tier
                        }
                    } label: {
                        Text(tier.pillLabel)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? SaveBrandUI.actionInk : SaveBrandUI.ink)
                            .frame(maxWidth: .infinity, minHeight: SaveLayout.minTap)
                            .background(
                                isSelected ? SaveBrandUI.brand : SaveBrandUI.surface,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    isSelected
                                        ? Color.clear
                                        : SaveBrandUI.ink.opacity(colorScheme == .dark ? 0.14 : 0.08),
                                    lineWidth: 1
                                )
                            )
                            .shadow(
                                color: isSelected
                                    ? SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.28 : 0.18)
                                    : Color.black.opacity(colorScheme == .dark ? 0.16 : 0.04),
                                radius: 8,
                                y: 3
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("onboarding.backlog.\(tier.rawValue)")
                }
            }
        }
        .padding(.bottom, 2)
    }

    private var resolvedStepHeadline: String {
        switch step {
        case .clue:
            return step.title(language: language)
        case .candidate:
            return selectedBacklog.step2Headline(language: language)
        case .mapStamp:
            return Self.step3Headline(savedCount: selectedStarterIDs.count, language: language)
        }
    }

    private var resolvedStepSubtitle: String {
        switch step {
        case .clue:
            return selectedSource.step1Subtitle(language: language)
        case .candidate:
            return step.subtitle(language: language)
        case .mapStamp:
            return selectedBacklog.step3Subtitle(source: selectedSource, language: language)
        }
    }

    private var wordSwapEyebrow: some View {
        let pairs = OnboardingCutoutWordSwap.pairs(language: language)
        let active = pairs.indices.contains(wordSwapIndex) ? pairs[wordSwapIndex] : pairs[0]
        return HStack(spacing: 6) {
            if step == .clue {
                Text(active.struck)
                    .strikethrough(true, color: coralAccent)
                    .foregroundStyle(SaveBrandUI.muted)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(coralAccent)
                    .accessibilityHidden(true)
                Text(active.replacement)
                    .foregroundStyle(SaveBrandUI.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(
                        (colorScheme == .dark ? SaveBrandUI.soft : Color(hex: active.highlightHex)),
                        in: Capsule()
                    )
            } else if step == .candidate {
                Text(text("ZERO-AD CONSENSUS", "真實口碑・零業配"))
                    .tracking(language == .english ? 0.8 : 1.2)
                    .foregroundStyle(emeraldInk)
            } else {
                Text(selectedSource.step3Eyebrow(language: language))
                    .tracking(language == .english ? 0.8 : 1.2)
                    .foregroundStyle(coralAccent)
            }
        }
        .font(.system(.caption, design: .rounded, weight: .bold))
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.84), value: wordSwapIndex)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("onboarding.wordSwap")
    }

    // MARK: - Bottom Action Dock

    private var primaryButtonTitle: String {
        step.primaryTitle(language: language, isReplay: isReplay)
    }

    private var actions: some View {
        VStack(spacing: SaveSpace.tight) {
            Button(action: advance) {
                HStack(spacing: SaveSpace.sm) {
                    Text(primaryButtonTitle)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.center)

                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(
                            (colorScheme == .dark ? SaveBrandUI.ink.opacity(0.12) : Color.white.opacity(0.16)),
                            in: Circle()
                        )
                        .accessibilityHidden(true)
                }
                .foregroundStyle(SaveBrandUI.actionInk)
                .padding(.horizontal, SaveSpace.md)
                .frame(maxWidth: .infinity, minHeight: dynamicType.isAccessibilitySize ? 50 : 54)
                .background(SaveBrandUI.action, in: Capsule())
                .shadow(
                    color: SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.30 : 0.22),
                    radius: 14,
                    y: 6
                )
                .contentShape(Capsule())
            }
            .savvyPressFeedback(prominent: true)
            .accessibilityLabel(primaryButtonTitle)
            .accessibilityIdentifier("onboarding.primary")

            Group {
                if dynamicType.isAccessibilitySize {
                    VStack(spacing: 0) { secondaryActions }
                } else {
                    HStack(spacing: SaveSpace.lg) { secondaryActions }
                }
            }
            .font(.system(.footnote, design: .rounded, weight: .semibold))
            .foregroundStyle(SaveBrandUI.muted)
            .buttonStyle(OnboardingSecondaryActionStyle())
        }
        .padding(.bottom, SaveSpace.tight)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var secondaryActions: some View {
        if step == .candidate {
            Button(text("Not this place", "不是這個地方")) {
                SaveHaptics.tap()
                showsRejection = true
            }
            .accessibilityIdentifier("onboarding.reject")
        } else if !isReplay && step == .clue {
            Button(text("I have a post", "我有想存的貼文")) {
                SaveHaptics.tap()
                showsInput = true
            }
            .accessibilityIdentifier("onboarding.ownClue")
        }

        Button(skipActionTitle) {
            SaveHaptics.tap()
            finishOnboarding(with: nil)
        }
        .accessibilityIdentifier("onboarding.skip")
    }

    private var skipActionTitle: String {
        if isReplay {
            return text("Close tutorial", "關閉教學")
        }
        if step == .mapStamp && !selectedStarterIDs.isEmpty {
            return text(
                "Explore with \(selectedStarterIDs.count) saved",
                "帶著 \(selectedStarterIDs.count) 間開始逛"
            )
        }
        return text("Explore first", "先逛逛")
    }

    // MARK: - Adaptive Brand Sheets

    private var languageSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SaveSpace.md) {
                HStack(alignment: .top, spacing: SaveSpace.sm) {
                    Text(languageSettings.text(.chooseLanguage))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: SaveSpace.xs)
                    Button {
                        SaveHaptics.tap()
                        showsLanguage = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(SaveBrandUI.ink)
                            .frame(width: SaveLayout.minTap, height: SaveLayout.minTap)
                            .modifier(OnboardingGlassModifier(shape: Circle()))
                            .contentShape(Circle())
                    }
                    .savvyPressFeedback()
                    .accessibilityLabel(text("Close", "關閉"))
                    .accessibilityIdentifier("onboarding.language.close")
                }

                Text(languageSettings.text(.languageDescription))
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(SaveBrandUI.muted)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 0) {
                    ForEach(Array(AppLanguagePreference.allCases.enumerated()), id: \.element.id) { index, choice in
                        let selected = languageSettings.preference == choice
                        Button {
                            SaveHaptics.select()
                            languageSettings.preference = choice
                            showsLanguage = false
                        } label: {
                            HStack(spacing: SaveSpace.sm) {
                                Text(choice.displayName(language: language))
                                    .font(.system(.headline, design: .rounded, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? SaveBrandUI.brand : SaveBrandUI.ink)
                                Spacer(minLength: SaveSpace.xs)
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(selected ? SaveBrandUI.brand : SaveBrandUI.muted.opacity(0.4))
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, 16)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .savvyPressFeedback()
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("onboarding.language.\(choice.rawValue)")

                        if index < AppLanguagePreference.allCases.count - 1 {
                            Divider().overlay(SaveBrandUI.ink.opacity(0.08))
                        }
                    }
                }
            }
            .padding(.horizontal, SaveLayout.screenMargin)
            .padding(.top, SaveSpace.lg)
            .padding(.bottom, SaveSpace.xl)
        }
        .background(SaveBrandUI.canvas.ignoresSafeArea())
        .foregroundStyle(SaveBrandUI.ink)
        .presentationDetents([.medium, .large])
    }

    private var inputSheet: some View {
        let validClue = Self.clueWorthKeeping(rawClue: clueText, language: language)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: SaveSpace.sm) {
                Button {
                    SaveHaptics.tap()
                    showsInput = false
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .frame(width: SaveLayout.minTap, height: SaveLayout.minTap)
                        .modifier(OnboardingGlassModifier(shape: Circle()))
                        .contentShape(Circle())
                }
                .savvyPressFeedback()
                .accessibilityLabel(text("Back", "返回"))
                .accessibilityIdentifier("onboarding.cancelInput")

                Text(text("Your first place", "你的第一個地點"))
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(SaveBrandUI.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, SaveLayout.screenMargin)
            .padding(.top, SaveSpace.md)
            .padding(.bottom, SaveSpace.sm)

            ScrollView {
                VStack(alignment: .leading, spacing: SaveSpace.md) {
                    Text(text("What caught your eye?", "哪個地方讓你心動？"))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(
                        text(
                            "Paste a link, a caption, or a place note. After sign-in, you can review it before anything is saved.",
                            "貼上連結、貼文內容或地點筆記。登入後再檢查線索，由你決定是否保存。"
                        )
                    )
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(SaveBrandUI.muted)
                    .fixedSize(horizontal: false, vertical: true)

                    ZStack(alignment: .topLeading) {
                        if clueText.isEmpty {
                            Text(
                                text(
                                    "e.g. a link, cafe name, or neighborhood note…",
                                    "例如：貼文連結、店名，或巷口筆記…"
                                )
                            )
                            .font(.system(.body, design: .rounded))
                            .foregroundStyle(SaveBrandUI.muted.opacity(0.65))
                            .padding(.horizontal, 17)
                            .padding(.vertical, 20)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }

                        TextEditor(text: $clueText)
                            .font(.system(.body, design: .rounded))
                            .foregroundStyle(SaveBrandUI.ink)
                            .scrollContentBackground(.hidden)
                            .padding(SaveSpace.sm)
                            .frame(minHeight: 172)
                            .savvyInputFeedback()
                            .accessibilityLabel(text("Your place clue", "你的地點線索"))
                            .accessibilityIdentifier("onboarding.clueEditor")
                    }
                    .background(
                        SaveBrandUI.soft.opacity(colorScheme == .dark ? 0.55 : 0.45),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(SaveBrandUI.brand.opacity(0.24), lineWidth: 1.2)
                    )
                }
                .padding(.horizontal, SaveLayout.screenMargin)
                .padding(.vertical, SaveSpace.md)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                guard !isReplay, let clue = validClue else { return }
                SaveHaptics.stamp()
                finishOnboarding(with: clue)
            } label: {
                Text(text("Continue with my clue", "帶著我的線索繼續"))
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(SaveBrandUI.actionInk)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(SaveBrandUI.action, in: Capsule())
                    .opacity(validClue == nil ? 0.45 : 1)
                    .contentShape(Capsule())
            }
            .savvyPressFeedback(prominent: true)
            .disabled(validClue == nil)
            .accessibilityIdentifier("onboarding.continueClue")
            .padding(.horizontal, SaveLayout.screenMargin)
            .padding(.vertical, SaveSpace.md)
            .background(SaveBrandUI.canvas)
        }
        .background(SaveBrandUI.canvas.ignoresSafeArea())
        .foregroundStyle(SaveBrandUI.ink)
    }

    private var rejectionSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SaveSpace.lg) {
                HStack(alignment: .top, spacing: SaveSpace.sm) {
                    Text(text("Keep the clue. Try another match.", "線索留下，再找找。"))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: SaveSpace.xs)
                    Button {
                        SaveHaptics.tap()
                        showsRejection = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(SaveBrandUI.ink)
                            .frame(width: SaveLayout.minTap, height: SaveLayout.minTap)
                            .modifier(OnboardingGlassModifier(shape: Circle()))
                            .contentShape(Circle())
                    }
                    .savvyPressFeedback()
                    .accessibilityLabel(text("Close", "關閉"))
                    .accessibilityIdentifier("onboarding.reject.close")
                }

                HStack(alignment: .top, spacing: SaveSpace.sm) {
                    SavvyBrandMark(size: 32, framed: false)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Text(
                        text(
                            "In Savvy, you can add an address or choose another place. Nothing is saved until you confirm. This walkthrough uses one fictional cafe.",
                            "在 Savvy 裡，你可以補上地址或改選其他地點；確認之前都不會保存。這段教學只用一間虛構咖啡店示範。"
                        )
                    )
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(SaveBrandUI.muted)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    SaveHaptics.tap()
                    showsRejection = false
                } label: {
                    Text(text("Back to the example", "回到範例"))
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.actionInk)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(SaveBrandUI.action, in: Capsule())
                        .contentShape(Capsule())
                }
                .savvyPressFeedback(prominent: true)
                .accessibilityIdentifier("onboarding.backToExample")
            }
            .padding(.horizontal, SaveLayout.screenMargin)
            .padding(.top, SaveSpace.lg)
            .padding(.bottom, SaveSpace.xl)
        }
        .background(SaveBrandUI.canvas.ignoresSafeArea())
        .foregroundStyle(SaveBrandUI.ink)
        .presentationDetents([.medium, .large])
    }

    // MARK: - Navigation & Helpers

    private func advance() {
        switch Self.primaryActionOutcome(for: step, isReplay: isReplay) {
        case .advance(let next):
            if next == .mapStamp {
                SaveHaptics.stamp()
                if !isReplay {
                    SavvyOnboardingStarterStore.save(spotIDs: selectedStarterIDs)
                }
            } else {
                SaveHaptics.tap()
            }
            move(to: next)
        case .openOwnClueInput:
            SaveHaptics.tap()
            if !isReplay {
                SavvyOnboardingStarterStore.save(spotIDs: selectedStarterIDs)
            }
            showsInput = true
        case .completeReplay:
            SaveHaptics.tap()
            onComplete(nil)
        }
    }

    private func toggleStarterSpot(_ spotID: String) {
        let updated = OnboardingStarterSpot.toggle(spotID, in: selectedStarterIDs)
        let added = updated.count > selectedStarterIDs.count
        if added {
            SaveHaptics.stamp()
        } else {
            SaveHaptics.select()
        }
        withAnimation(reduceMotion ? nil : SaveTheme.Motion.stampSpring) {
            selectedStarterIDs = updated
        }
        if !isReplay {
            SavvyOnboardingStarterStore.save(spotIDs: updated)
        }
    }

    private func finishOnboarding(with clue: String?) {
        if !isReplay {
            SavvyOnboardingStarterStore.save(spotIDs: selectedStarterIDs)
        }
        onComplete(clue)
    }

    static func resolvedInitialStep(arguments: [String]) -> OnboardingStep {
        guard let raw = arguments.first(where: { $0.hasPrefix("--qa-onboarding-step=") }) else {
            return .clue
        }
        switch raw.dropFirst("--qa-onboarding-step=".count) {
        case "2": return .candidate
        case "3": return .mapStamp
        default: return .clue
        }
    }

    private func move(to next: OnboardingStep) {
        let animation: Animation? = reduceMotion
            ? nil
            : (next == .mapStamp
                ? SaveTheme.Motion.stampSpring
                : .spring(response: 0.36, dampingFraction: 0.80))
        withAnimation(animation) {
            step = next
        }
    }

    private func text(_ english: String, _ chinese: String) -> String {
        languageSettings.localized(english: english, traditionalChinese: chinese)
    }

    // MARK: - Pure Testable Logic

    enum PrimaryActionOutcome: Equatable, Sendable {
        case advance(OnboardingStep)
        case openOwnClueInput
        case completeReplay
    }

    static func primaryActionOutcome(
        for step: OnboardingStep,
        isReplay: Bool
    ) -> PrimaryActionOutcome {
        switch step {
        case .clue:
            return .advance(.candidate)
        case .candidate:
            return .advance(.mapStamp)
        case .mapStamp:
            return isReplay ? .completeReplay : .openOwnClueInput
        }
    }

    static func step3Headline(savedCount: Int, language: AppLanguage) -> String {
        guard savedCount > 0 else {
            return language.localized(
                english: "Your first wall is ready.",
                traditionalChinese: "你的第一座相片牆好了。"
            )
        }
        return language.localized(
            english: "\(savedCount) ad-free \(savedCount == 1 ? "spot" : "spots") ready.",
            traditionalChinese: "\(savedCount) 間無業配真店已就位。"
        )
    }

    static func shouldShowProPreview(
        step: OnboardingStep,
        showsProPreviewOption: Bool,
        isReplay: Bool,
        hasPaywallHandler: Bool
    ) -> Bool {
        step == .mapStamp && showsProPreviewOption && !isReplay && hasPaywallHandler
    }

    // Keep old sample literals excluded from the real-input handoff in either language.
    static func clueWorthKeeping(rawClue: String, language: AppLanguage) -> String? {
        let clue = rawClue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clue.isEmpty else { return nil }
        let samples = AppLanguage.allCases.map { sampleClue(language: $0) }
        return samples.contains(clue) ? nil : clue
    }

    static func sampleClue(language: AppLanguage) -> String {
        language.localized(
            english: "IG Reel: quiet cafe with a tiny patio near the station, tagged @hidden.moon.cafe",
            traditionalChinese: "IG Reels：捷運站旁有小庭院的安靜咖啡店，標記 @hidden.moon.cafe"
        )
    }
}

enum OnboardingStep: Int, CaseIterable, Equatable, Sendable {
    case clue, candidate, mapStamp

    var stepNumber: Int { rawValue + 1 }

    var stepCounterText: String {
        "0\(stepNumber) / 0\(Self.allCases.count)"
    }

    var next: OnboardingStep? {
        switch self {
        case .clue: return .candidate
        case .candidate: return .mapStamp
        case .mapStamp: return nil
        }
    }

    var previous: OnboardingStep? {
        switch self {
        case .clue: return nil
        case .candidate: return .clue
        case .mapStamp: return .candidate
        }
    }

    func title(language: AppLanguage) -> String {
        switch self {
        case .clue:
            return language.localized(
                english: "Some places deserve\nmore than a like.",
                traditionalChinese: "想去的地方，\n不只按個喜歡。"
            )
        case .candidate:
            return language.localized(
                english: "Real consensus.\nYou have the final say.",
                traditionalChinese: "真實口碑，\n最後由你確認。"
            )
        case .mapStamp:
            return language.localized(
                english: "From someday\nto your own map.",
                traditionalChinese: "把「下次想去」，\n留在自己的地圖。"
            )
        }
    }

    func subtitle(language: AppLanguage) -> String {
        switch self {
        case .clue:
            return language.localized(
                english: "Share an IG, Threads, or XHS post and keep the original link beside the spot.",
                traditionalChinese: "分享 IG、Threads 或小紅書貼文，原連結與地點一起留著。"
            )
        case .candidate:
            return language.localized(
                english: "Savvy surfaces ad-free highlights and honest caveats before you save.",
                traditionalChinese: "Savvy 幫你整理無業配亮點與老實提醒，確認後才加入收藏。"
            )
        case .mapStamp:
            return language.localized(
                english: "Every confirmed spot joins your private gallery wall, map, and walk.",
                traditionalChinese: "每個確認的地點，都會成為私人相片牆、地圖與散步紀錄。"
            )
        }
    }

    func primaryTitle(language: AppLanguage, isReplay: Bool = false) -> String {
        switch self {
        case .clue:
            return language.localized(english: "Try this example", traditionalChinese: "用這個範例試試")
        case .candidate:
            return language.localized(english: "Confirm & build my wall", traditionalChinese: "確認並生成我的地圖牆")
        case .mapStamp:
            if isReplay {
                return language.localized(english: "Back to Passport", traditionalChinese: "返回護照")
            }
            return language.localized(english: "Save my first place", traditionalChinese: "存我的第一個地點")
        }
    }
}

private struct OnboardingBundledPhoto: View {
    let fileName: String

    var body: some View {
        if let url = Bundle.main.url(forResource: fileName, withExtension: nil, subdirectory: "BundledVenuePhotos"),
           let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            Image("OnboardingNightCafe")
                .resizable()
                .scaledToFill()
        }
    }
}

private struct OnboardingHeroGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular.interactive(!reduceMotion), in: shape)
        } else {
            content
                .background(Color.black.opacity(0.36), in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.28), lineWidth: 1))
        }
    }
}

private struct OnboardingGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular.interactive(!reduceMotion), in: shape)
        } else {
            content
                .background(SaveBrandUI.soft, in: shape)
                .overlay(shape.stroke(SaveBrandUI.ink.opacity(0.08), lineWidth: 1))
        }
    }
}

private struct OnboardingSecondaryActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, SaveSpace.xs)
            .frame(minHeight: SaveLayout.minTap)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

struct SaveFirstRunBrandLockup: View {
    var compact = false
    var onDarkPhoto = false

    var body: some View {
        Image("SavvyWordmark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(height: compact ? 20 : 28)
            .foregroundStyle(onDarkPhoto ? Color.white : SaveBrandUI.brand)
            .accessibilityLabel("Savvy")
            .accessibilityAddTraits(.isHeader)
    }
}
