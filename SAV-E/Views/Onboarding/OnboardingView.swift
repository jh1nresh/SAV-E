import SwiftUI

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

/// One local example, from source clue to confirmed Map Stamp in Savvy's
/// adaptive `SaveBrandUI` design system. Personal input takes a separate route
/// into the existing pending-clue capture flow after sign-in.
struct OnboardingView: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicType

    @State private var step: OnboardingStep = .clue
    @State private var showsLanguage = false
    @State private var showsInput = false
    @State private var showsRejection = false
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
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 710
            VStack(spacing: 0) {
                topBar
                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? SaveSpace.sm : SaveSpace.md) {
                        heading(compact: compact)
                        postcard(
                            photoHeight: step == .clue
                                ? (compact ? 148 : 176)
                                : (compact ? 132 : 156)
                        )
                        exampleNote
                        if showsProPreviewCard {
                            proPreviewCard
                        }
                    }
                    .padding(.horizontal, SaveLayout.screenMargin)
                    .padding(.top, compact ? SaveSpace.tight : SaveSpace.xs)
                    .padding(.bottom, SaveSpace.md)
                    .frame(maxWidth: 480)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                actions
                    .padding(.horizontal, SaveLayout.screenMargin)
                    .padding(.top, SaveSpace.sm)
                    .background(
                        SaveBrandUI.canvas
                            .overlay(alignment: .top) {
                                Rectangle()
                                    .fill(SaveBrandUI.ink.opacity(colorScheme == .dark ? 0.12 : 0.06))
                                    .frame(height: 1)
                            }
                    )
            }
            .background(canvasBackdrop.ignoresSafeArea())
            .foregroundStyle(SaveBrandUI.ink)
        }
        .sheet(isPresented: $showsLanguage) { languageSheet }
        .sheet(isPresented: $showsInput) { inputSheet }
        .sheet(isPresented: $showsRejection) { rejectionSheet }
    }

    private var canvasBackdrop: some View {
        ZStack(alignment: .top) {
            SaveBrandUI.canvas
            RadialGradient(
                colors: [
                    SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.22 : 0.08),
                    Color.clear,
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )
            .allowsHitTesting(false)
        }
    }

    private var showsProPreviewCard: Bool {
        Self.shouldShowProPreview(
            step: step,
            showsProPreviewOption: showsProPreviewOption,
            isReplay: isReplay,
            hasPaywallHandler: onRequestPaywall != nil
        )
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

    private var galleryNightFill: Color {
        Color(red: 0.06, green: 0.09, blue: 0.18)
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: SaveSpace.sm) {
            if let previous = step.previous {
                Button {
                    SaveHaptics.select()
                    move(to: previous)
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
                .accessibilityIdentifier("onboarding.back")
            } else {
                if dynamicType.isAccessibilitySize {
                    Text("Savvy")
                        .font(.system(.title3, design: .rounded, weight: .black))
                        .foregroundStyle(SaveBrandUI.brand)
                } else {
                    SaveFirstRunBrandLockup(compact: true)
                }
            }

            Spacer(minLength: SaveSpace.xs)

            Button {
                SaveHaptics.tap()
                showsLanguage = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 14, weight: .semibold))
                        .accessibilityHidden(true)
                    if !dynamicType.isAccessibilitySize {
                        Text(language == .english ? "EN" : "繁中")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                    }
                }
                .foregroundStyle(SaveBrandUI.ink)
                .padding(.horizontal, 14)
                .frame(minWidth: SaveLayout.minTap, minHeight: SaveLayout.minTap)
                .modifier(OnboardingGlassModifier(shape: Capsule()))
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
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .frame(width: SaveLayout.minTap, height: SaveLayout.minTap)
                        .modifier(OnboardingGlassModifier(shape: Circle()))
                        .contentShape(Circle())
                }
                .savvyPressFeedback()
                .accessibilityLabel(text("Close tutorial", "關閉教學"))
                .accessibilityIdentifier("onboarding.close")
            }
        }
        .padding(.horizontal, SaveLayout.screenMargin)
        .padding(.top, SaveSpace.xs)
        .padding(.bottom, SaveSpace.tight)
    }

    // MARK: - Heading & Step Rail

    private func heading(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: SaveSpace.xs) {
            HStack(spacing: SaveSpace.xs) {
                ForEach(OnboardingStep.allCases, id: \.self) { item in
                    Capsule()
                        .fill(
                            item == step
                                ? SaveBrandUI.brand
                                : item.rawValue < step.rawValue
                                    ? SaveBrandUI.brand.opacity(0.45)
                                    : SaveBrandUI.ink.opacity(0.14)
                        )
                        .frame(width: item == step ? 28 : 10, height: 5)
                }
                Text(step.stepCounterText)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(SaveBrandUI.muted)
                    .padding(.leading, SaveSpace.tight)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                text("Step \(step.stepNumber) of 3", "第 \(step.stepNumber) 步，共 3 步")
            )

            Text(step.title(language: language))
                .font(
                    compact
                        ? .system(.title2, design: .rounded, weight: .black)
                        : .system(.title, design: .rounded, weight: .black)
                )
                .foregroundStyle(SaveBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(1)
                .accessibilityIdentifier("onboarding.title")

            Text(step.subtitle(language: language))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(SaveBrandUI.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Proof-First Editorial Card

    private func postcard(photoHeight: CGFloat) -> some View {
        let cardShape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let isConfirmed = step == .mapStamp

        return VStack(alignment: .leading, spacing: 0) {
            Image("OnboardingNightCafe")
                .resizable()
                .scaledToFill()
                .frame(height: photoHeight)
                .clipped()
                .overlay(alignment: .topLeading) {
                    Text(text("EXAMPLE", "示範素材"))
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .tracking(language == .english ? 0.6 : 1)
                        .foregroundStyle(SaveBrandUI.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(SaveBrandUI.surface.opacity(0.92), in: Capsule())
                        .overlay(Capsule().stroke(SaveBrandUI.ink.opacity(0.10), lineWidth: 1))
                        .padding(SaveSpace.sm)
                }
                .overlay(alignment: .bottomLeading) {
                    if step == .clue {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10, weight: .bold))
                            Text(text("IG · Threads · XHS", "IG・Threads・小紅書"))
                                .font(.system(.caption2, design: .rounded, weight: .semibold))
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(galleryNightFill.opacity(0.78), in: Capsule())
                        .padding(SaveSpace.sm)
                        .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isConfirmed {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(SaveBrandUI.actionInk)
                            Text(text("Stamped", "已收藏"))
                                .font(.system(.caption, design: .rounded, weight: .bold))
                                .foregroundStyle(SaveBrandUI.actionInk)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(SaveBrandUI.brand, in: Capsule())
                        .shadow(color: SaveBrandUI.brand.opacity(0.35), radius: 10, y: 4)
                        .padding(SaveSpace.sm)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .scale(scale: 1.25).combined(with: .opacity)
                        )
                        .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel(
                    text("Illustrative cafe with a green storefront", "綠色店面的咖啡店示意照")
                )

            VStack(alignment: .leading, spacing: 10) {
                if step == .clue {
                    HStack(spacing: SaveSpace.xs) {
                        HStack(spacing: 6) {
                            Image(systemName: "link")
                                .font(.system(size: 11, weight: .bold))
                                .accessibilityHidden(true)
                            Text(text("Source Clue", "來源線索"))
                        }
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.brand)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(SaveBrandUI.soft, in: Capsule())

                        Spacer()

                        Circle()
                            .fill(SaveBrandUI.brand)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                    }

                    Text(
                        text(
                            "“A little patio.\nSaving this for a slow afternoon.”",
                            "「有小庭院的咖啡店，\n下次想在這裡待一下午。」"
                        )
                    )
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .foregroundStyle(SaveBrandUI.ink)
                    .fixedSize(horizontal: false, vertical: true)

                    sourceLine
                } else {
                    VStack(alignment: .leading, spacing: SaveSpace.xs) {
                        Text("Hidden Moon Cafe")
                            .font(.system(.title3, design: .rounded, weight: .bold))
                            .foregroundStyle(SaveBrandUI.ink)
                            .fixedSize(horizontal: false, vertical: true)

                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: SaveSpace.xs) {
                                candidateOrStampBadge
                                zeroAdConsensusChip
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                candidateOrStampBadge
                                zeroAdConsensusChip
                            }
                        }
                    }

                    Rectangle()
                        .fill(SaveBrandUI.ink.opacity(colorScheme == .dark ? 0.12 : 0.08))
                        .frame(height: 1)

                    sourceLine

                    Text(
                        step == .candidate
                            ? text("The name matches the post. You decide if it’s the right place.", "店名符合貼文線索。是不是同一間，由你確認。")
                            : text("The place and the post, kept together.", "地點和當初心動的貼文，一起留下。")
                    )
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(SaveBrandUI.muted)
                    .fixedSize(horizontal: false, vertical: true)

                    if isConfirmed {
                        galleryAndMapPreviewStrip
                    }
                }
            }
            .padding(14)
        }
        .background(SaveBrandUI.surface)
        .clipShape(cardShape)
        .overlay {
            if step == .clue {
                cardShape.stroke(
                    SaveBrandUI.brand.opacity(0.45),
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [6, 5])
                )
            } else if isConfirmed {
                cardShape.stroke(SaveBrandUI.brand, lineWidth: 2)
            } else {
                cardShape.stroke(
                    SaveBrandUI.ink.opacity(colorScheme == .dark ? 0.14 : 0.08),
                    lineWidth: 1.2
                )
            }
        }
        .shadow(
            color: isConfirmed
                ? SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.28 : 0.14)
                : Color.black.opacity(colorScheme == .dark ? 0.28 : 0.075),
            radius: 18,
            x: 0,
            y: 6
        )
        .rotationEffect(.degrees(reduceMotion || step != .clue ? 0 : -1.2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.postcard.\(step)")
    }

    private var candidateOrStampBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: step == .candidate ? "magnifyingglass" : "checkmark.seal.fill")
                .font(.system(size: 11, weight: .bold))
                .accessibilityHidden(true)
            Text(step == .candidate ? text("Review Candidate", "待確認地點") : text("Map Stamp · Example", "地圖章・範例"))
        }
        .font(.system(.caption, design: .rounded, weight: .bold))
        .foregroundStyle(step == .candidate ? SaveBrandUI.brand : SaveBrandUI.actionInk)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule().fill(step == .candidate ? SaveBrandUI.soft : SaveBrandUI.brand)
        )
        .accessibilityElement(children: .contain)
    }

    private var zeroAdConsensusChip: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 10, weight: .bold))
                .accessibilityHidden(true)
            Text(text("Zero-Ad Consensus", "無業配共識"))
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(emeraldInk)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(emeraldFill))
        .overlay(Capsule().strokeBorder(emeraldInk.opacity(0.24), lineWidth: 0.8))
    }

    private var galleryAndMapPreviewStrip: some View {
        HStack(spacing: SaveSpace.sm) {
            HStack(spacing: 5) {
                Circle().fill(Color(red: 0.94, green: 0.77, blue: 0.34)).frame(width: 7, height: 7)
                Circle().fill(Color(red: 0.22, green: 0.42, blue: 0.84)).frame(width: 7, height: 7)
                Circle().fill(Color(red: 0.84, green: 0.22, blue: 0.18)).frame(width: 7, height: 7)
            }
            .accessibilityHidden(true)

            Text(text("Gallery Wall · 2D Map · Your Walk", "私人相片牆・地圖・你的散步"))
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 0)

            Image(systemName: "map.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(red: 0.72, green: 0.96, blue: 0.80))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(galleryNightFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }

    private var sourceLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "text.bubble")
                .font(.system(size: 12, weight: .semibold))
                .accessibilityHidden(true)
            Text("@hidden.moon.cafe")
        }
        .font(.system(.caption, design: .rounded, weight: .medium))
        .foregroundStyle(SaveBrandUI.muted)
        .accessibilityLabel(text("Example source: @hidden.moon.cafe", "範例來源：@hidden.moon.cafe"))
    }

    private var exampleNote: some View {
        HStack(alignment: .center, spacing: SaveSpace.xs) {
            SavvyBrandMark(size: 30, framed: false)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(
                step == .clue
                    ? text("Let’s try saving one place together.", "一起試存一個地方。")
                    : step == .candidate
                        ? text("Not the right place? Keep the clue and try again.", "找錯了也沒關係，線索會留下。")
                        : text("Just a preview. This example won’t enter your collection.", "這次只是示範，不會加入你的收藏。")
            )
            .font(.system(.subheadline, design: .rounded))
            .foregroundStyle(SaveBrandUI.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 2)
    }

    private var proPreviewCard: some View {
        let freeLimit = SAVEProAccessPolicy.freeSavedPlaceLimit
        let labelText = text(
            "Free: \(freeLimit) places · See Savvy Pro",
            "免費版：\(freeLimit) 個地點・看看 Savvy Pro"
        )
        return Button {
            SaveHaptics.tap()
            onRequestPaywall?()
        } label: {
            HStack(spacing: SaveSpace.sm) {
                Text("PRO")
                    .font(.system(.caption2, design: .rounded, weight: .black))
                    .tracking(0.6)
                    .foregroundStyle(SaveBrandUI.actionInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(SaveBrandUI.brand, in: Capsule())
                    .accessibilityHidden(true)

                Text(labelText)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(SaveBrandUI.ink)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: SaveSpace.xs)

                Image(systemName: "arrow.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(SaveBrandUI.brand)
                    .frame(width: 28, height: 28)
                    .background(SaveBrandUI.soft, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, SaveSpace.md)
            .padding(.vertical, SaveSpace.sm)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(
                SaveBrandUI.surface,
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(SaveBrandUI.brand.opacity(0.24), lineWidth: 1.2)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.05), radius: 10, y: 4)
            .contentShape(Rectangle())
        }
        .savvyPressFeedback()
        .accessibilityLabel(labelText)
        .accessibilityIdentifier("onboarding.viewPro")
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
                .frame(maxWidth: .infinity, minHeight: dynamicType.isAccessibilitySize ? 52 : 54)
                .background(SaveBrandUI.action, in: Capsule())
                .shadow(
                    color: SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.32 : 0.22),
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
                    HStack(spacing: SaveSpace.md) { secondaryActions }
                }
            }
            .font(.system(.subheadline, design: .rounded, weight: .semibold))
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
        } else if step == .mapStamp {
            Button(text("Replay", "再看一次")) {
                SaveHaptics.select()
                move(to: .clue)
            }
            .accessibilityIdentifier("onboarding.restart")
        }

        Button(isReplay ? text("Close tutorial", "關閉教學") : text("Explore first", "先逛逛")) {
            SaveHaptics.tap()
            onComplete(nil)
        }
        .accessibilityIdentifier("onboarding.skip")
    }

    // MARK: - Brand Sheets (Adaptive Light & Dark)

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

                ForEach(AppLanguagePreference.allCases) { choice in
                    let selected = languageSettings.preference == choice
                    Button {
                        SaveHaptics.select()
                        languageSettings.preference = choice
                        showsLanguage = false
                    } label: {
                        HStack(spacing: SaveSpace.sm) {
                            Text(choice.displayName(language: language))
                                .font(.system(.headline, design: .rounded, weight: .semibold))
                                .foregroundStyle(SaveBrandUI.ink)
                            Spacer(minLength: SaveSpace.xs)
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(selected ? SaveBrandUI.brand : SaveBrandUI.muted.opacity(0.45))
                                .accessibilityHidden(true)
                        }
                        .padding(SaveSpace.md)
                        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                        .background(
                            SaveBrandUI.surface,
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(
                                    selected
                                        ? SaveBrandUI.brand
                                        : SaveBrandUI.ink.opacity(colorScheme == .dark ? 0.12 : 0.06),
                                    lineWidth: selected ? 2 : 1
                                )
                        )
                        .contentShape(Rectangle())
                    }
                    .savvyPressFeedback()
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("onboarding.language.\(choice.rawValue)")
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
                        SaveBrandUI.surface,
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(SaveBrandUI.brand.opacity(0.28), lineWidth: 1.5)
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
                onComplete(clue)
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
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(SaveBrandUI.brand)
                        .frame(width: 40, height: 40)
                        .background(SaveBrandUI.soft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)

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
                .padding(SaveSpace.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    SaveBrandUI.surface,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(SaveBrandUI.ink.opacity(colorScheme == .dark ? 0.12 : 0.06), lineWidth: 1)
                )

                Button {
                    SaveHaptics.tap()
                    showsRejection = false
                } label: {
                    Text(text("Back to the example", "回到範例"))
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(SaveBrandUI.soft, in: Capsule())
                        .overlay(Capsule().stroke(SaveBrandUI.brand.opacity(0.25), lineWidth: 1))
                        .contentShape(Capsule())
                }
                .savvyPressFeedback()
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
            } else {
                SaveHaptics.tap()
            }
            move(to: next)
        case .openOwnClueInput:
            SaveHaptics.tap()
            showsInput = true
        case .completeReplay:
            SaveHaptics.tap()
            onComplete(nil)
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
                english: "Some places deserve\na little more than a like.",
                traditionalChinese: "想去的地方，\n不只按個喜歡。"
            )
        case .candidate:
            return language.localized(
                english: "A little clue.\nA place to remember.",
                traditionalChinese: "一點線索，\n找到心動的地方。"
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
                english: "Start with an IG, Threads, or XHS post, a link, or a quick note.",
                traditionalChinese: "從 IG、Threads、小紅書貼文，或隨手筆記開始。"
            )
        case .candidate:
            return language.localized(
                english: "Savvy checks real consensus and finds a match. You have the final say.",
                traditionalChinese: "Savvy 整理真實共識並幫你找地點，最後由你確認。"
            )
        case .mapStamp:
            return language.localized(
                english: "Confirmed places become private Map Stamps on your gallery wall and map.",
                traditionalChinese: "確認過的地點，才會成為私人相片牆與地圖上的地圖章。"
            )
        }
    }

    func primaryTitle(language: AppLanguage, isReplay: Bool = false) -> String {
        switch self {
        case .clue:
            return language.localized(english: "Try this example", traditionalChinese: "用這個範例試試")
        case .candidate:
            return language.localized(english: "Confirm the example", traditionalChinese: "確認範例地點")
        case .mapStamp:
            if isReplay {
                return language.localized(english: "Back to Passport", traditionalChinese: "返回護照")
            }
            return language.localized(english: "Save my first place", traditionalChinese: "存我的第一個地點")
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

    var body: some View {
        Image("SavvyWordmark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(height: compact ? 24 : 30)
            .foregroundStyle(SaveBrandUI.brand)
            .accessibilityLabel("Savvy")
            .accessibilityAddTraits(.isHeader)
    }
}
