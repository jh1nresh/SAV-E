import SwiftUI

private enum OnboardingCutoutPalette {
    static let paper = Color(hex: "F7F5F0")
    static let canvas = Color.white
    static let card = Color(hex: "F5F5F7")
    static let field = Color(hex: "EFECE5")
    static let pill = Color(hex: "EBEBEF")
    static let ink = Color(hex: "111111")
    static let muted = Color(hex: "6E6E73")
    static let struck = Color(hex: "8E8E93")
    static let hairline = Color.black.opacity(0.08)
    static let highlightBlush = Color(hex: "FCDDEA")
    static let highlightSage = Color(hex: "E4EFE7")
    static let highlightButter = Color(hex: "F9F0CF")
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

/// Cutout 輕貼紙拼貼風 first-run onboarding on warm-ivory paper (`#F7F5F0`).
/// Personal clue input routes directly into the existing pending-clue capture flow after sign-in.
/// Replay mode (`isReplay == true`) preserves the interactive 3-step example walkthrough from Settings.
struct OnboardingView: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var step: OnboardingStep = .clue
    @State private var wordIndex = 0
    @State private var floatPhase = false
    @State private var showsLanguage = false
    @State private var showsInput = false
    @State private var showsRejection = false
    @State private var clueText = ""
    private let isReplay: Bool
    var onComplete: (String?) -> Void

    private var language: AppLanguage { languageSettings.language }

    init(isReplay: Bool = false, onComplete: @escaping (String?) -> Void) {
        self.isReplay = isReplay
        self.onComplete = onComplete
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 710
            ZStack(alignment: .bottom) {
                OnboardingCutoutPalette.paper
                    .ignoresSafeArea()

                // Subtle layered white cutout horizon wave grounding the bottom dock.
                CutoutHorizonWave()
                    .fill(OnboardingCutoutPalette.canvas)
                    .frame(height: compact ? 156 : 186)
                    .shadow(color: .black.opacity(0.03), radius: 12, y: -4)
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
                            .padding(.top, compact ? 12 : 28)
                            .padding(.bottom, 20)
                            .frame(maxWidth: 480)
                            .frame(maxWidth: .infinity)
                        }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: compact ? 18 : 24) {
                                replayHeading
                                postcard(photoHeight: compact ? 152 : 184)
                                exampleNote
                            }
                            .padding(.horizontal, 24)
                            .padding(.top, compact ? 14 : 22)
                            .padding(.bottom, 20)
                            .frame(maxWidth: 480)
                            .frame(maxWidth: .infinity)
                        }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                actions
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .background(OnboardingCutoutPalette.canvas)
            }
        }
        .preferredColorScheme(.light)
        .environment(\.colorScheme, .light)
        .tint(OnboardingCutoutPalette.ink)
        .task(id: "\(reduceMotion):\(step == .clue)") {
            guard step == .clue else { return }
            if reduceMotion {
                wordIndex = 0
                floatPhase = false
                return
            }
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) {
                floatPhase = true
            }
            let count = OnboardingCutoutWordSwap.pairs(language: language).count
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 2_600_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled, !reduceMotion else { return }
                withAnimation(Animation.spring(duration: 0.32, bounce: 0.16)) {
                    wordIndex = OnboardingCutoutWordSwap.nextIndex(
                        after: wordIndex,
                        count: count,
                        reduceMotion: reduceMotion
                    )
                }
            }
        }
        .sheet(isPresented: $showsLanguage) { languageSheet }
        .sheet(isPresented: $showsInput) { inputSheet }
        .sheet(isPresented: $showsRejection) { rejectionSheet }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            if step != .clue {
                Button { move(to: step == .mapStamp ? .candidate : .clue) } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(text("Back", "返回"))
                .accessibilityIdentifier("onboarding.back")
            } else {
                SaveFirstRunBrandLockup(compact: true)
            }
            Spacer(minLength: 8)
            Button { showsLanguage = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe")
                    if !dynamicType.isAccessibilitySize {
                        Text(language == .english ? "EN" : "繁中")
                    }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(OnboardingCutoutPalette.ink.opacity(0.75))
                .padding(.horizontal, 12)
                .frame(minWidth: 56, minHeight: 34, maxHeight: 34)
                .background(Color.white.opacity(0.88), in: Capsule())
                .overlay(Capsule().stroke(OnboardingCutoutPalette.hairline, lineWidth: 0.5))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(text("Choose language", "選擇語言"))
            .accessibilityIdentifier("onboarding.language")
            if isReplay {
                Button { onComplete(nil) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.88), in: Circle())
                        .overlay(Circle().stroke(OnboardingCutoutPalette.hairline, lineWidth: 0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(text("Close tutorial", "關閉教學"))
                .accessibilityIdentifier("onboarding.close")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(OnboardingCutoutPalette.ink)
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    private func cutoutCollage(compact: Bool) -> some View {
        let stageHeight: CGFloat = compact ? 228 : 268
        let drift: CGFloat = (!reduceMotion && floatPhase) ? 3.5 : 0
        return ZStack {
            // Subtle warm dotted map arc grounding the floating sticker cluster.
            Circle()
                .stroke(
                    OnboardingCutoutPalette.ink.opacity(0.08),
                    style: StrokeStyle(lineWidth: 1.2, dash: [4, 6])
                )
                .frame(width: compact ? 188 : 216, height: compact ? 188 : 216)

            Circle()
                .fill(Color.white.opacity(0.55))
                .frame(width: compact ? 136 : 158, height: compact ? 136 : 158)

            // 1. Top-left: Ramen / Beef Noodle die-cut sticker
            dieCutSticker(asset: "DoodleStickerNoodleColor", size: compact ? 74 : 84, rotation: -9)
                .offset(x: compact ? -76 : -86, y: (compact ? -44 : -50) - drift)

            // 2. Top-right: Coffee cup die-cut sticker
            dieCutSticker(asset: "DoodleStickerCoffeeColor", size: compact ? 72 : 82, rotation: 8)
                .offset(x: compact ? 74 : 84, y: (compact ? -46 : -52) + drift)

            // 3. Bottom-left: Lantern die-cut sticker
            dieCutSticker(asset: "DoodleStickerLanternColor", size: compact ? 66 : 74, rotation: -6)
                .offset(x: compact ? -66 : -76, y: (compact ? 54 : 62) + drift * 0.8)

            // 4. Bottom-right: Roast duck / signature dish die-cut sticker
            dieCutSticker(asset: "DoodleStickerDuckColor", size: compact ? 68 : 76, rotation: 9)
                .offset(x: compact ? 68 : 78, y: (compact ? 52 : 60) - drift * 0.8)

            // 5. Center anchor: Monochrome die-cut Map Pin focal sticker
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white)
                    .frame(width: compact ? 84 : 92, height: compact ? 84 : 92)
                    .shadow(color: .black.opacity(0.11), radius: 14, y: 6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(OnboardingCutoutPalette.hairline, lineWidth: 0.5)
                    )
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(OnboardingCutoutPalette.ink)
                    .frame(width: compact ? 68 : 76, height: compact ? 68 : 76)
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: compact ? 28 : 32, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
            .rotationEffect(.degrees(-3))
            .offset(y: -drift * 0.5)

            // 6. Tactile camera mini-cutout tag tucked at upper center-right
            Image(systemName: "camera.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(OnboardingCutoutPalette.ink)
                .frame(width: 34, height: 34)
                .background(OnboardingCutoutPalette.highlightBlush, in: Circle())
                .padding(4)
                .background(Color.white, in: Circle())
                .overlay(Circle().stroke(OnboardingCutoutPalette.hairline, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
                .rotationEffect(.degrees(12))
                .offset(x: compact ? 16 : 18, y: (compact ? -78 : -88) - drift * 0.6)
        }
        .frame(maxWidth: .infinity)
        .frame(height: stageHeight)
        .accessibilityHidden(true)
    }

    private func dieCutSticker(asset: String, size: CGFloat, rotation: Double) -> some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: size, height: size)
                .overlay(Circle().stroke(OnboardingCutoutPalette.hairline, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.09), radius: 10, y: 5)
            Image(asset)
                .resizable()
                .interpolation(.high)
                .renderingMode(.original)
                .scaledToFit()
                .frame(width: size * 0.70, height: size * 0.70)
        }
        .rotationEffect(.degrees(rotation))
    }

    private var cutoutHeadline: some View {
        let pairs = OnboardingCutoutWordSwap.pairs(language: language)
        let activeIndex = reduceMotion ? 0 : (wordIndex % pairs.count)
        let activePair = pairs[activeIndex]
        let isChinese = language == .traditionalChinese
        let headlineSize: CGFloat = dynamicType.isAccessibilitySize ? 28 : (isChinese ? 34 : 32)
        let swapRowHeight: CGFloat = dynamicType.isAccessibilitySize ? 76 : 50

        return VStack(spacing: 8) {
            Text(text("Save every", "存下你滑過的"))
                .font(.system(size: headlineSize, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(OnboardingCutoutPalette.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("onboarding.title")

            // Fixed-height rotating word-swap container guarantees zero vertical layout shift.
            ZStack {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(activePair.struck)
                        .font(.system(size: headlineSize - 2, weight: .semibold))
                        .foregroundStyle(OnboardingCutoutPalette.struck)
                        .strikethrough(true, color: OnboardingCutoutPalette.ink.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Text(activePair.replacement)
                        .font(.system(size: headlineSize, weight: .bold))
                        .tracking(-0.5)
                        .foregroundStyle(OnboardingCutoutPalette.ink)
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
                            insertion: .opacity.combined(with: .offset(y: 8)),
                            removal: .opacity.combined(with: .offset(y: -8))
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
                .foregroundStyle(OnboardingCutoutPalette.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .accessibilityIdentifier("onboarding.subtitle")
        }
        .frame(maxWidth: .infinity)
    }

    private var replayHeading: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(OnboardingStep.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? OnboardingCutoutPalette.ink : Color.black.opacity(0.12))
                        .frame(width: item == step ? 22 : 6, height: 4)
                }
                Text("0\(step.rawValue + 1) / 03")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(OnboardingCutoutPalette.muted)
                    .padding(.leading, 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text("Step \(step.rawValue + 1) of 3", "第 \(step.rawValue + 1) 步，共 3 步"))
            Text(step.title(language: language))
                .font(.system(size: 30, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(OnboardingCutoutPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
                .accessibilityIdentifier("onboarding.title")
            Text(step.subtitle(language: language))
                .font(.system(size: 15))
                .foregroundStyle(OnboardingCutoutPalette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func postcard(photoHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Image("OnboardingNightCafe")
                .resizable()
                .scaledToFill()
                .frame(height: photoHeight)
                .clipped()
                .overlay(alignment: .topLeading) {
                    Text(text("EXAMPLE", "示範素材"))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(OnboardingCutoutPalette.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.92), in: Capsule())
                        .padding(12)
                }
                .accessibilityLabel(text("Illustrative cafe with a green storefront", "綠色店面的咖啡店示意照"))
            VStack(alignment: .leading, spacing: 10) {
                if step == .clue {
                    Label(text("Source Clue", "來源線索"), systemImage: "link")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(OnboardingCutoutPalette.muted)
                    Text(text("“A little patio.\nSaving this for a slow afternoon.”", "「有小庭院的咖啡店，\n下次想在這裡待一下午。」"))
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(OnboardingCutoutPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    sourceLine
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Hidden Moon Cafe")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(OnboardingCutoutPalette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 5) {
                                Image(systemName: step == .candidate ? "magnifyingglass" : "checkmark.seal.fill")
                                    .accessibilityHidden(true)
                                Text(step == .candidate ? text("Review Candidate", "待確認地點") : text("Map Stamp · Example", "地圖章・範例"))
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(step == .candidate ? OnboardingCutoutPalette.ink : .white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(step == .candidate ? OnboardingCutoutPalette.pill : OnboardingCutoutPalette.ink, in: Capsule())
                            .accessibilityElement(children: .contain)
                        }
                        Spacer(minLength: 0)
                        if step == .mapStamp {
                            SavvyBrandMark(size: 28, framed: false)
                                .accessibilityHidden(true)
                        }
                    }
                    Rectangle().fill(OnboardingCutoutPalette.hairline).frame(height: 0.5)
                    sourceLine
                    Text(step == .candidate
                        ? text("The name matches the post. You decide if it’s the right place.", "店名符合貼文線索。是不是同一間，由你確認。")
                        : text("The place and the post, kept together.", "地點和當初心動的貼文，一起留下。"))
                        .font(.system(size: 14))
                        .foregroundStyle(OnboardingCutoutPalette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
        }
        .background(OnboardingCutoutPalette.canvas)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(OnboardingCutoutPalette.hairline, lineWidth: 0.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.postcard.\(step)")
    }

    private var sourceLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "text.bubble")
            Text("@hidden.moon.cafe")
        }
        .font(.system(size: 12))
        .foregroundStyle(OnboardingCutoutPalette.muted)
        .accessibilityLabel(text("Example source: @hidden.moon.cafe", "範例來源：@hidden.moon.cafe"))
    }

    private var exampleNote: some View {
        Text(step == .clue
            ? text("Let’s try saving one place together.", "一起試存一個地方。")
            : step == .candidate
                ? text("Not the right place? Keep the clue and try again.", "找錯了也沒關係，線索會留下。")
                : text("Just a preview. This example won’t enter your collection.", "這次只是示範，不會加入你的收藏。"))
            .font(.system(size: 13))
            .foregroundStyle(OnboardingCutoutPalette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
    }

    private var primaryButtonTitle: String {
        if step == .clue {
            return text("Start mapping", "開始收藏")
        }
        if step == .mapStamp && isReplay {
            return text("Back to Passport", "返回護照")
        }
        return step.primaryTitle(language: language)
    }

    private var actions: some View {
        VStack(spacing: 6) {
            Button(action: advance) {
                HStack(spacing: 8) {
                    Text(primaryButtonTitle)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(OnboardingPrimaryStyle(reduceMotion: reduceMotion))
            .accessibilityIdentifier("onboarding.primary")
            Group {
                if dynamicType.isAccessibilitySize {
                    VStack(spacing: 0) { secondaryActions }
                } else {
                    HStack(spacing: 20) { secondaryActions }
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(OnboardingCutoutPalette.muted)
            .buttonStyle(OnboardingSecondaryStyle())
        }
        .padding(.bottom, 6)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var secondaryActions: some View {
        if step == .candidate {
            Button(text("Not this place", "不是這個地方")) { showsRejection = true }
                .accessibilityIdentifier("onboarding.reject")
        } else if !isReplay && step == .clue {
            Button(text("I have a post", "我有想存的貼文")) { showsInput = true }
                .accessibilityIdentifier("onboarding.ownClue")
        } else if step == .mapStamp {
            Button(text("Replay", "再看一次")) { move(to: .clue) }
                .accessibilityIdentifier("onboarding.restart")
        }
        Button(isReplay ? text("Close tutorial", "關閉教學") : text("Explore first", "先逛逛")) { onComplete(nil) }
            .accessibilityIdentifier("onboarding.skip")
    }

    private var languageSheet: some View {
        NavigationStack {
            VStack(spacing: 10) {
                ForEach(AppLanguagePreference.allCases) { choice in
                    Button {
                        languageSettings.preference = choice
                        showsLanguage = false
                    } label: {
                        HStack {
                            Text(choice.displayName(language: language))
                            Spacer()
                            if languageSettings.preference == choice { Image(systemName: "checkmark") }
                        }
                        .padding(16)
                        .frame(minHeight: 48)
                        .background(OnboardingCutoutPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .accessibilityIdentifier("onboarding.language.\(choice.rawValue)")
                }
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(OnboardingCutoutPalette.ink)
            .padding(24)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(OnboardingCutoutPalette.canvas)
            .navigationTitle(text("Language", "語言"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button(text("Done", "完成")) { showsLanguage = false }
            } }
        }
        .preferredColorScheme(.light)
        .environment(\.colorScheme, .light)
        .tint(OnboardingCutoutPalette.ink)
        .presentationDetents([.medium, .large])
    }

    private var inputSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(text("What caught your eye?", "哪個地方讓你心動？"))
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(OnboardingCutoutPalette.ink)
                    Text(text("Paste a link, a caption, or a place note. After sign-in, you can review it before anything is saved.", "貼上連結、貼文內容或地點筆記。登入後再檢查線索，由你決定是否保存。"))
                        .font(.system(size: 15))
                        .foregroundStyle(OnboardingCutoutPalette.muted)
                    TextEditor(text: $clueText)
                        .font(.system(size: 16))
                        .foregroundStyle(OnboardingCutoutPalette.ink)
                        .scrollContentBackground(.hidden)
                        .padding(12)
                        .frame(minHeight: 170)
                        .background(OnboardingCutoutPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(OnboardingCutoutPalette.hairline, lineWidth: 0.5))
                        .accessibilityLabel(text("Your place clue", "你的地點線索"))
                        .accessibilityIdentifier("onboarding.clueEditor")
                }
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(OnboardingCutoutPalette.canvas)
            .safeAreaInset(edge: .bottom) {
                Button {
                    guard !isReplay, let clue = Self.clueWorthKeeping(rawClue: clueText, language: language) else { return }
                    onComplete(clue)
                } label: {
                    Text(text("Continue with my clue", "帶著我的線索繼續"))
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(OnboardingPrimaryStyle(reduceMotion: reduceMotion))
                .disabled(Self.clueWorthKeeping(rawClue: clueText, language: language) == nil)
                .accessibilityIdentifier("onboarding.continueClue")
                .padding(24)
                .background(OnboardingCutoutPalette.canvas)
            }
            .navigationTitle(text("Your first place", "你的第一個地點"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button(text("Back", "返回")) { showsInput = false }
                    .accessibilityIdentifier("onboarding.cancelInput")
            } }
        }
        .preferredColorScheme(.light)
        .environment(\.colorScheme, .light)
        .tint(OnboardingCutoutPalette.ink)
    }

    private var rejectionSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Label(text("Keep the clue. Try another match.", "線索留下，再找找。"), systemImage: "text.magnifyingglass")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(OnboardingCutoutPalette.ink)
                Text(text("In Savvy, you can add an address or choose another place. Nothing is saved until you confirm. This walkthrough uses one fictional cafe.", "在 Savvy 裡，你可以補上地址或改選其他地點；確認之前都不會保存。這段教學只用一間虛構咖啡店示範。"))
                    .font(.system(size: 15))
                    .foregroundStyle(OnboardingCutoutPalette.muted)
                Button(text("Back to the example", "回到範例")) { showsRejection = false }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 46)
                    .background(OnboardingCutoutPalette.ink, in: Capsule())
                    .accessibilityIdentifier("onboarding.backToExample")
            }
            .padding(24)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(OnboardingCutoutPalette.canvas)
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.light)
        .environment(\.colorScheme, .light)
        .tint(OnboardingCutoutPalette.ink)
        .presentationDetents([.medium, .large])
    }

    private func advance() {
        switch step {
        case .clue:
            if isReplay {
                move(to: .candidate)
            } else {
                onComplete(nil)
            }
        case .candidate:
            move(to: .mapStamp)
        case .mapStamp:
            if isReplay { onComplete(nil) } else { showsInput = true }
        }
    }

    private func move(to next: OnboardingStep) {
        withAnimation(reduceMotion ? nil : Animation.spring(duration: 0.32, bounce: 0.16)) {
            step = next
        }
    }

    private func text(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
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

enum OnboardingStep: Int, CaseIterable {
    case clue, candidate, mapStamp

    func title(language: AppLanguage) -> String {
        switch self {
        case .clue: return language.localized(english: "Save every spot\non one map.", traditionalChinese: "存下你滑過的\n每一間好店。")
        case .candidate: return language.localized(english: "A little clue.\nA place to remember.", traditionalChinese: "一點線索，\n找到心動的地方。")
        case .mapStamp: return language.localized(english: "From someday\nto your own map.", traditionalChinese: "把「下次想去」，\n留在自己的地圖。")
        }
    }

    func subtitle(language: AppLanguage) -> String {
        switch self {
        case .clue: return language.localized(english: "on one map for Taipei, Shanghai & Beijing", traditionalChinese: "台北・上海・北京一張圖帶走")
        case .candidate: return language.localized(english: "Savvy finds a match. You have the final say.", traditionalChinese: "Savvy 幫你找，你來確認是不是這裡。")
        case .mapStamp: return language.localized(english: "Confirmed places become private Map Stamps.", traditionalChinese: "確認過的地點，才會成為你的私人地圖章。")
        }
    }

    func primaryTitle(language: AppLanguage) -> String {
        switch self {
        case .clue: return language.localized(english: "Start mapping", traditionalChinese: "開始收藏")
        case .candidate: return language.localized(english: "Confirm the example", traditionalChinese: "確認範例地點")
        case .mapStamp: return language.localized(english: "Save my first place", traditionalChinese: "存我的第一個地點")
        }
    }
}

private struct OnboardingPrimaryStyle: ButtonStyle {
    let reduceMotion: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(isEnabled ? Color.white : OnboardingCutoutPalette.muted)
            .padding(.horizontal, 20)
            .background(
                isEnabled ? OnboardingCutoutPalette.ink : OnboardingCutoutPalette.pill,
                in: Capsule()
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1)
            .opacity(configuration.isPressed && isEnabled ? 0.92 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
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
            .foregroundStyle(OnboardingCutoutPalette.ink)
            .accessibilityLabel("Savvy")
            .accessibilityAddTraits(.isHeader)
    }
}
