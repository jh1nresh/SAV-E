import SwiftUI
import UIKit

/// Unified Cutout Editorial + Edits Monochrome tokens shared between Onboarding and Sign-In.
enum SavvyCutoutEditorialPalette {
    static let paper = Color(hex: "F7F5F0")
    static let canvas = Color.white
    static let surface = Color(hex: "F2F2F5")
    static let pill = Color(hex: "EBEBEF")
    static let ink = Color(hex: "111111")
    static let muted = Color(hex: "6E6E73")
    static let struck = Color(hex: "8E8E93")
    static let hairline = Color(hex: "E5E5EA")
    static let brandBlush = Color(hex: "FADCE8")
    static let brandIndigo = Color(hex: "4946C7")

    static let pressAnimation = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.16)
    static let enterAnimation = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.22)
}

/// Loads real bundled venue photography (`BundledVenuePhotos/*.jpg`) into a tactile
/// die-cut photo sticker with crisp white rim and subtle elevation (zero idle bobbing).
struct SavvyCutoutPhotoSticker: View {
    let filename: String
    let fallbackSymbol: String
    let diameter: CGFloat
    var rimWidth: CGFloat = 4.5
    var rotationDegrees: Double = 0

    var body: some View {
        Group {
            if let image = Self.loadBundledPhoto(named: filename) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    SavvyCutoutEditorialPalette.surface
                    Image(systemName: fallbackSymbol)
                        .font(.system(size: diameter * 0.34, weight: .semibold))
                        .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .clipped()
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white, lineWidth: rimWidth))
        .shadow(color: Color.black.opacity(0.11), radius: 10, y: 4)
        .rotationEffect(.degrees(rotationDegrees))
        .accessibilityHidden(true)
    }

    private static func loadBundledPhoto(named filename: String) -> UIImage? {
        guard let url = Bundle.main.url(
            forResource: filename,
            withExtension: nil,
            subdirectory: "BundledVenuePhotos"
        ) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

/// Deterministic rotating copy model for the Cutout onboarding headline.
/// Fixed pair cadence prevents layout shift and freezes on index 0 under Reduce Motion.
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
                Pair(struck: "截圖", replacement: "好店", highlightHex: "FADCE8"),
                Pair(struck: "連結", replacement: "地圖", highlightHex: "E4EFE7"),
                Pair(struck: "貼文", replacement: "旅程", highlightHex: "F9F0CF"),
            ]
        case .english:
            return [
                Pair(struck: "screenshot", replacement: "spot", highlightHex: "FADCE8"),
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

/// Cutout Editorial first-run onboarding on warm gallery ivory (`#F7F5F0`).
/// Personal clue input routes directly into the existing pending-clue capture flow after sign-in.
/// Replay mode (`isReplay == true`) preserves the interactive 3-step example walkthrough from Settings.
struct OnboardingView: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType

    @State private var step: OnboardingStep = .clue
    @State private var wordIndex = 0
    @State private var collageAppeared = false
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
            ZStack(alignment: .bottom) {
                SavvyCutoutEditorialPalette.paper
                    .ignoresSafeArea()

                // Layered white cutout horizon wave grounding the bottom CTA dock.
                CutoutHorizonWave()
                    .fill(SavvyCutoutEditorialPalette.canvas)
                    .frame(height: compact ? 154 : 182)
                    .shadow(color: Color.black.opacity(0.03), radius: 12, y: -4)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                VStack(spacing: 0) {
                    topBar

                    if step == .clue {
                        ScrollView {
                            VStack(spacing: compact ? 22 : 30) {
                                cutoutCollage(compact: compact)
                                cutoutHeadline
                            }
                            .padding(.horizontal, 24)
                            .padding(.top, compact ? 10 : 24)
                            .padding(.bottom, 20)
                            .frame(maxWidth: 480)
                            .frame(maxWidth: .infinity)
                        }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: compact ? 18 : 22) {
                                replayHeading
                                replayExampleCard(photoHeight: compact ? 148 : 172)
                                if showsProPreviewCard {
                                    proPreviewRow
                                }
                            }
                            .padding(.horizontal, 24)
                            .padding(.top, compact ? 10 : 18)
                            .padding(.bottom, 20)
                            .frame(maxWidth: 480)
                            .frame(maxWidth: .infinity)
                        }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                    }

                    actions(compact: compact)
                        .padding(.horizontal, 24)
                        .padding(.top, 10)
                        .padding(.bottom, compact ? 12 : 18)
                }
            }
            .foregroundStyle(SavvyCutoutEditorialPalette.ink)
            .tint(SavvyCutoutEditorialPalette.ink)
        }
        .preferredColorScheme(.light)
        .onAppear {
            if reduceMotion {
                collageAppeared = true
            } else {
                withAnimation(SavvyCutoutEditorialPalette.enterAnimation) {
                    collageAppeared = true
                }
            }
        }
        .task(id: "\(reduceMotion):\(language.rawValue):\(step.rawValue)") {
            guard step == .clue else { return }
            let pairs = OnboardingCutoutWordSwap.pairs(language: language)
            if reduceMotion {
                wordIndex = 0
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.6))
                guard !Task.isCancelled else { break }
                withAnimation(SavvyCutoutEditorialPalette.enterAnimation) {
                    wordIndex = OnboardingCutoutWordSwap.nextIndex(
                        after: wordIndex,
                        count: pairs.count,
                        reduceMotion: false
                    )
                }
            }
        }
        .sheet(isPresented: $showsLanguage) { languageSheet }
        .sheet(isPresented: $showsInput) { inputSheet }
        .sheet(isPresented: $showsRejection) { rejectionSheet }
    }

    private var showsProPreviewCard: Bool {
        Self.shouldShowProPreview(
            step: step,
            showsProPreviewOption: showsProPreviewOption,
            isReplay: isReplay,
            hasPaywallHandler: onRequestPaywall != nil
        )
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 10) {
            if let previous = step.previous {
                Button {
                    SaveHaptics.select()
                    move(to: previous)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                        .frame(width: 44, height: 44)
                        .background(SavvyCutoutEditorialPalette.canvas, in: Circle())
                        .overlay(Circle().stroke(SavvyCutoutEditorialPalette.hairline, lineWidth: 0.75))
                        .contentShape(Circle())
                }
                .buttonStyle(OnboardingPressButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel(text("Back", "返回"))
                .accessibilityIdentifier("onboarding.back")
            } else {
                SaveFirstRunBrandLockup(compact: true)
            }

            Spacer(minLength: 8)

            Button {
                SaveHaptics.tap()
                showsLanguage = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 13, weight: .semibold))
                        .accessibilityHidden(true)
                    if !dynamicType.isAccessibilitySize {
                        Text(language == .english ? "EN" : "繁中")
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
                .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                .padding(.horizontal, 13)
                .frame(minWidth: 44, minHeight: 40)
                .background(SavvyCutoutEditorialPalette.canvas, in: Capsule())
                .overlay(Capsule().stroke(SavvyCutoutEditorialPalette.hairline, lineWidth: 0.75))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(OnboardingPressButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel(text("Choose language", "選擇語言"))
            .accessibilityIdentifier("onboarding.language")

            if isReplay {
                Button {
                    SaveHaptics.tap()
                    onComplete(nil)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                        .frame(width: 44, height: 44)
                        .background(SavvyCutoutEditorialPalette.canvas, in: Circle())
                        .overlay(Circle().stroke(SavvyCutoutEditorialPalette.hairline, lineWidth: 0.75))
                        .contentShape(Circle())
                }
                .buttonStyle(OnboardingPressButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel(text("Close tutorial", "關閉教學"))
                .accessibilityIdentifier("onboarding.close")
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    // MARK: - Cutout Photo Sticker Collage

    private func cutoutCollage(compact: Bool) -> some View {
        let stageHeight: CGFloat = compact ? 228 : 268
        let stickerSize: CGFloat = compact ? 74 : 84
        let pinSize: CGFloat = compact ? 76 : 86

        return ZStack {
            // Subtle dashed orbital ring tying the 4 city food/landmark photo stickers together.
            Circle()
                .strokeBorder(
                    SavvyCutoutEditorialPalette.ink.opacity(0.11),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 6])
                )
                .frame(width: compact ? 186 : 216, height: compact ? 186 : 216)

            // Soft gallery paper aura behind the central Savvy pin tile.
            Circle()
                .fill(Color.white.opacity(0.72))
                .frame(width: compact ? 124 : 144, height: compact ? 124 : 144)

            // Top-left: Din Tai Fung Xinyi (Taipei classic food)
            SavvyCutoutPhotoSticker(
                filename: "din-tai-fung-xinyi.jpg",
                fallbackSymbol: "fork.knife",
                diameter: stickerSize,
                rimWidth: 4.5,
                rotationDegrees: -7
            )
            .offset(x: compact ? -80 : -92, y: compact ? -48 : -56)

            // Top-right: Fubon Art Museum (Taipei architecture)
            SavvyCutoutPhotoSticker(
                filename: "fubon-museum.jpg",
                fallbackSymbol: "building.columns.fill",
                diameter: stickerSize,
                rimWidth: 4.5,
                rotationDegrees: 6
            )
            .offset(x: compact ? 82 : 94, y: compact ? -42 : -50)

            // Bottom-left: Raohe night market pepper bun
            SavvyCutoutPhotoSticker(
                filename: "raohe-pepper-bun.jpg",
                fallbackSymbol: "flame.fill",
                diameter: stickerSize - 4,
                rimWidth: 4.5,
                rotationDegrees: -5
            )
            .offset(x: compact ? -72 : -84, y: compact ? 54 : 62)

            // Bottom-right: Yongkang beef noodles / cafe district
            SavvyCutoutPhotoSticker(
                filename: "yong-kang.jpg",
                fallbackSymbol: "cup.and.saucer.fill",
                diameter: stickerSize - 2,
                rimWidth: 4.5,
                rotationDegrees: 5
            )
            .offset(x: compact ? 74 : 86, y: compact ? 52 : 60)

            // Top-center subtle blush capture micro-badge
            Image(systemName: "camera.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(SavvyCutoutEditorialPalette.brandIndigo)
                .frame(width: 34, height: 34)
                .background(SavvyCutoutEditorialPalette.brandBlush, in: Circle())
                .overlay(Circle().stroke(Color.white, lineWidth: 3.5))
                .shadow(color: Color.black.opacity(0.08), radius: 6, y: 2)
                .offset(x: compact ? 12 : 14, y: compact ? -86 : -98)

            // Center focal die-cut Savvy Map Pin tile
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(SavvyCutoutEditorialPalette.ink)
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: compact ? 30 : 34, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: pinSize, height: pinSize)
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white, lineWidth: 5)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 14, y: 6)
            .rotationEffect(.degrees(-4))
        }
        .frame(maxWidth: .infinity)
        .frame(height: stageHeight)
        .scaleEffect(collageAppeared ? 1 : 0.95)
        .opacity(collageAppeared ? 1 : 0)
        .accessibilityHidden(true)
    }

    // MARK: - Zero-CLS Strikethrough Word-Swap Headline

    private var cutoutHeadline: some View {
        let pairs = OnboardingCutoutWordSwap.pairs(language: language)
        let activeIndex = reduceMotion ? 0 : (wordIndex % max(pairs.count, 1))
        let activePair = pairs[activeIndex]
        let isChinese = language == .traditionalChinese
        let headlineSize: CGFloat = isChinese ? 32 : 30
        let swapRowHeight: CGFloat = dynamicType.isAccessibilitySize ? 62 : 48

        return VStack(spacing: 8) {
            Text(text("Save the", "存下你滑過的"))
                .font(.system(size: headlineSize, weight: .bold))
                .tracking(-0.5)
                .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("onboarding.title")

            // Fixed-height word-swap container guarantees zero vertical layout shift.
            ZStack {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(activePair.struck)
                        .font(.system(size: headlineSize - 2, weight: .semibold))
                        .foregroundStyle(SavvyCutoutEditorialPalette.struck)
                        .strikethrough(true, color: SavvyCutoutEditorialPalette.ink.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Text(activePair.replacement)
                        .font(.system(size: headlineSize, weight: .bold))
                        .tracking(-0.5)
                        .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 3)
                        .background(
                            Color(hex: activePair.highlightHex),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .id("\(language.rawValue):\(activeIndex)")
                .transition(
                    reduceMotion
                        ? .identity
                        : .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.95)).combined(with: .offset(y: 6)),
                            removal: .opacity.combined(with: .offset(y: -6))
                        )
                )
            }
            .frame(maxWidth: .infinity)
            .frame(height: swapRowHeight)
            .clipped()
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                isChinese
                    ? "從\(activePair.struck)變成\(activePair.replacement)"
                    : "Turn \(activePair.struck) into \(activePair.replacement)"
            )
            .accessibilityIdentifier("onboarding.wordSwap")

            Text(text("on one map for Taipei, Shanghai & Beijing", "台北・上海・北京一張圖帶走"))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(SavvyCutoutEditorialPalette.muted)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .accessibilityIdentifier("onboarding.subtitle")
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Replay Walkthrough (Settings)

    private var replayHeading: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(OnboardingStep.allCases, id: \.self) { item in
                    Capsule()
                        .fill(
                            item.rawValue <= step.rawValue
                                ? SavvyCutoutEditorialPalette.ink
                                : SavvyCutoutEditorialPalette.ink.opacity(0.14)
                        )
                        .frame(width: item == step ? 22 : 6, height: 4)
                }
                Text(step.stepCounterText)
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(SavvyCutoutEditorialPalette.muted)
                    .padding(.leading, 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text("Step \(step.stepNumber) of 3", "第 \(step.stepNumber) 步，共 3 步"))

            Text(step.title(language: language))
                .font(.system(size: 28, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("onboarding.title")

            Text(step.subtitle(language: language))
                .font(.system(size: 15))
                .foregroundStyle(SavvyCutoutEditorialPalette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func replayExampleCard(photoHeight: CGFloat) -> some View {
        let isConfirmed = step == .mapStamp
        return VStack(alignment: .leading, spacing: 12) {
            if let image = Bundle.main.url(
                forResource: "din-tai-fung-xinyi.jpg",
                withExtension: nil,
                subdirectory: "BundledVenuePhotos"
            ).flatMap({ UIImage(contentsOfFile: $0.path) }) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: photoHeight)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            HStack(spacing: 8) {
                Label(
                    isConfirmed
                        ? text("Confirmed Map Stamp", "已確認地圖章")
                        : text("Review Candidate", "待確認線索"),
                    systemImage: isConfirmed ? "checkmark.circle.fill" : "clock"
                )
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isConfirmed ? Color.white : SavvyCutoutEditorialPalette.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    isConfirmed ? SavvyCutoutEditorialPalette.ink : SavvyCutoutEditorialPalette.surface,
                    in: Capsule()
                )
                Spacer(minLength: 0)
            }

            Text(text("Hidden Moon Cafe · Example", "月影咖啡・示範地點"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(SavvyCutoutEditorialPalette.ink)

            Text(text("Only places you confirm are saved to your private map.", "只有你親自確認過的地點，才會存入私人地圖。"))
                .font(.system(size: 13))
                .foregroundStyle(SavvyCutoutEditorialPalette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(SavvyCutoutEditorialPalette.canvas, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(SavvyCutoutEditorialPalette.hairline, lineWidth: 0.75)
        )
    }

    private var proPreviewRow: some View {
        Button {
            SaveHaptics.tap()
            onRequestPaywall?()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "infinity")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                    .frame(width: 30, height: 30)
                    .background(SavvyCutoutEditorialPalette.surface, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Savvy Pro")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                    Text(text(
                        "Free includes \(SAVEProAccessPolicy.freeSavedPlaceLimit) places · View Pro plans",
                        "免費版可存 \(SAVEProAccessPolicy.freeSavedPlaceLimit) 個地點・查看 Pro 方案"
                    ))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(SavvyCutoutEditorialPalette.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SavvyCutoutEditorialPalette.muted)
            }
            .padding(14)
            .background(SavvyCutoutEditorialPalette.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(SavvyCutoutEditorialPalette.hairline, lineWidth: 0.75)
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(OnboardingPressButtonStyle(reduceMotion: reduceMotion))
        .accessibilityIdentifier("onboarding.viewPro")
    }

    // MARK: - Actions

    private func actions(compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 10) {
            Button {
                SaveHaptics.tap()
                handlePrimaryAction()
            } label: {
                HStack(spacing: 8) {
                    Text(primaryButtonLabel)
                    if step == .clue && !isReplay {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(OnboardingPrimaryStyle(reduceMotion: reduceMotion))
            .accessibilityIdentifier("onboarding.primary")

            if step == .clue && !isReplay {
                HStack(spacing: 20) {
                    Button {
                        SaveHaptics.tap()
                        showsInput = true
                    } label: {
                        Text(text("I have a post to save", "我有想存的貼文"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(SavvyCutoutEditorialPalette.muted)
                    }
                    .buttonStyle(OnboardingSecondaryStyle())
                    .accessibilityIdentifier("onboarding.pasteClue")

                    if showsProPreviewOption, let onRequestPaywall {
                        Button {
                            SaveHaptics.tap()
                            onRequestPaywall()
                        } label: {
                            Text("Savvy Pro")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(SavvyCutoutEditorialPalette.muted)
                        }
                        .buttonStyle(OnboardingSecondaryStyle())
                        .accessibilityIdentifier("onboarding.viewPro")
                    }

                    Button {
                        SaveHaptics.tap()
                        onComplete(nil)
                    } label: {
                        Text(text("Skip for now", "先逛逛"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(SavvyCutoutEditorialPalette.muted)
                    }
                    .buttonStyle(OnboardingSecondaryStyle())
                    .accessibilityIdentifier("onboarding.skip")
                }
            } else if isReplay {
                Button {
                    SaveHaptics.tap()
                    onComplete(nil)
                } label: {
                    Text(text("Close", "關閉"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(SavvyCutoutEditorialPalette.muted)
                }
                .buttonStyle(OnboardingSecondaryStyle())
                .accessibilityIdentifier("onboarding.skip")
            }
        }
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
    }

    private var primaryButtonLabel: String {
        if step == .clue && !isReplay {
            return text("Start mapping", "開始收藏")
        }
        return step.primaryTitle(language: language, isReplay: isReplay)
    }

    private func handlePrimaryAction() {
        if !isReplay && step == .clue {
            onComplete(nil)
            return
        }
        switch Self.primaryActionOutcome(for: step, isReplay: isReplay) {
        case .advance(let nextStep):
            move(to: nextStep)
        case .openOwnClueInput:
            showsInput = true
        case .completeReplay:
            onComplete(nil)
        }
    }

    private func move(to next: OnboardingStep) {
        withAnimation(reduceMotion ? nil : SavvyCutoutEditorialPalette.enterAnimation) {
            step = next
        }
    }

    // MARK: - Sheets

    private var languageSheet: some View {
        NavigationStack {
            List {
                ForEach(AppLanguage.allCases, id: \.self) { option in
                    Button {
                        languageSettings.language = option
                        showsLanguage = false
                    } label: {
                        HStack {
                            Text(option == .english ? "English" : "繁體中文")
                                .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                            Spacer()
                            if language == option {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(SavvyCutoutEditorialPalette.ink)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(text("Language", "語言"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(text("Done", "完成")) { showsLanguage = false }
                }
            }
        }
        .preferredColorScheme(.light)
        .presentationDetents([.medium])
    }

    private var inputSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(text("Paste a link or spot name", "貼上貼文連結或店名"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(SavvyCutoutEditorialPalette.ink)

                Text(text(
                    "We’ll queue it safely as a Review Candidate once you sign in.",
                    "登入後會放進待確認清單，不會自動亂存。"
                ))
                .font(.system(size: 14))
                .foregroundStyle(SavvyCutoutEditorialPalette.muted)

                TextField(
                    text("https://www.threads.com/… or spot name", "貼上 IG、Threads 連結或店名"),
                    text: $clueText,
                    axis: .vertical
                )
                .font(.system(size: 15))
                .lineLimit(3...6)
                .padding(14)
                .background(SavvyCutoutEditorialPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(SavvyCutoutEditorialPalette.hairline, lineWidth: 0.75)
                )
                .accessibilityIdentifier("onboarding.inputField")

                Spacer(minLength: 0)

                Button {
                    if let valid = Self.clueWorthKeeping(rawClue: clueText, language: language) {
                        showsInput = false
                        onComplete(valid)
                    } else {
                        showsRejection = true
                    }
                } label: {
                    Text(text("Continue", "繼續"))
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(OnboardingPrimaryStyle(reduceMotion: reduceMotion))
                .disabled(clueText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("onboarding.inputSubmit")
            }
            .padding(20)
            .background(SavvyCutoutEditorialPalette.canvas)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(text("Cancel", "取消")) { showsInput = false }
                }
            }
        }
        .preferredColorScheme(.light)
        .presentationDetents([.medium])
    }

    private var rejectionSheet: some View {
        VStack(spacing: 14) {
            Text(text("Try your own link or place name", "請貼上你想存的真實連結或店名"))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(SavvyCutoutEditorialPalette.ink)
            Text(text("Demo examples aren’t saved to your account.", "示範範例不會存入你的帳號。"))
                .font(.system(size: 14))
                .foregroundStyle(SavvyCutoutEditorialPalette.muted)
            Button(text("Got it", "知道了")) { showsRejection = false }
                .buttonStyle(OnboardingPrimaryStyle(reduceMotion: reduceMotion))
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .padding(24)
        .preferredColorScheme(.light)
        .presentationDetents([.height(220)])
    }

    private func text(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }

    // MARK: - Pure Testable Helpers

    enum PrimaryActionOutcome: Equatable, Sendable {
        case advance(OnboardingStep)
        case openOwnClueInput
        case completeReplay
    }

    static func primaryActionOutcome(
        for step: OnboardingStep,
        isReplay: Bool
    ) -> PrimaryActionOutcome {
        if let next = step.next {
            return .advance(next)
        }
        return isReplay ? .completeReplay : .openOwnClueInput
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

nonisolated private struct CutoutHorizonWave: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + 26))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + 18),
            control1: CGPoint(x: rect.width * 0.32, y: rect.minY - 8),
            control2: CGPoint(x: rect.width * 0.68, y: rect.minY + 46)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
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
            return language.localized(english: "Save the spots\nyou scroll past.", traditionalChinese: "存下你滑過的\n每一間好店。")
        case .candidate:
            return language.localized(english: "A little clue.\nA place to remember.", traditionalChinese: "一點線索，\n找到心動的地方。")
        case .mapStamp:
            return language.localized(english: "From someday\nto your own map.", traditionalChinese: "把「下次想去」，\n留在自己的地圖。")
        }
    }

    func subtitle(language: AppLanguage) -> String {
        switch self {
        case .clue:
            return language.localized(english: "on one map for Taipei, Shanghai & Beijing", traditionalChinese: "台北・上海・北京一張圖帶走")
        case .candidate:
            return language.localized(english: "Savvy finds a match. You have the final say.", traditionalChinese: "Savvy 幫你找，你來確認是不是這裡。")
        case .mapStamp:
            return language.localized(english: "Confirmed places become private Map Stamps.", traditionalChinese: "確認過的地點，才會成為你的私人地圖章。")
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

private struct OnboardingPrimaryStyle: ButtonStyle {
    let reduceMotion: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(isEnabled ? Color.white : SavvyCutoutEditorialPalette.muted)
            .padding(.horizontal, 20)
            .background(
                isEnabled ? SavvyCutoutEditorialPalette.ink : SavvyCutoutEditorialPalette.pill,
                in: Capsule()
            )
            .scaleEffect(configuration.isPressed && isEnabled && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed && isEnabled ? 0.92 : 1)
            .animation(reduceMotion ? nil : SavvyCutoutEditorialPalette.pressAnimation, value: configuration.isPressed)
    }
}

private struct OnboardingPressButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : SavvyCutoutEditorialPalette.pressAnimation, value: configuration.isPressed)
    }
}

private struct OnboardingSecondaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minHeight: 44)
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
            .frame(height: compact ? 22 : 28)
            .foregroundStyle(SavvyCutoutEditorialPalette.ink)
            .accessibilityLabel("Savvy")
            .accessibilityAddTraits(.isHeader)
    }
}
