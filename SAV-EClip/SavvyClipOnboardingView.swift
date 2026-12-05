import SwiftUI

/// Fast, proof-first App Clip onboarding in Savvy's current `SavvyClipBrandUI`
/// visual system (adaptive Sakura Blush / Indigo in Light, Deep Plum / Lavender in Dark).
///
/// Honors App Clip's instant-value principle: 1-tap dismissible (`Skip`) at every step,
/// zero forced sign-in, voluntary Step-3 Savvy Pro preview, and native `SKOverlay` full-app handoff.
struct SavvyClipOnboardingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var step: SavvyClipOnboardingStep = .saveFromSocial
    @State private var language: SavvyClipLanguage
    @State private var presentsAppOverlay = false

    private let showsProPreviewOption: Bool
    private let isFullAppInstalled: Bool
    private let policy: SavvyClipPolicyConfig
    private let onRequestPaywall: (() -> Void)?
    private let onDismiss: () -> Void

    init(
        initialLanguage: SavvyClipLanguage = SavvyClipLanguage.resolved(),
        showsProPreviewOption: Bool = true,
        isFullAppInstalled: Bool = ClipFullApp.isInstalled,
        onRequestPaywall: (() -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        _language = State(initialValue: initialLanguage)
        self.showsProPreviewOption = showsProPreviewOption
        self.isFullAppInstalled = isFullAppInstalled
        self.policy = .live
        self.onRequestPaywall = onRequestPaywall
        self.onDismiss = onDismiss
    }

    var body: some View {
        ZStack {
            SavvyClipBrandUI.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar

                stepProgressHeader
                    .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
                    .padding(.top, 6)
                    .padding(.bottom, 10)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        heroCard
                            .id(step)
                            .transition(
                                reduceMotion
                                    ? .opacity
                                    : .asymmetric(
                                        insertion: .opacity.combined(with: .scale(scale: 0.97)),
                                        removal: .opacity
                                    )
                            )

                        copySection

                        if showsProPreviewCard {
                            proPreviewCard
                        }

                        if showsGetFullAppBanner {
                            fullAppHandoffCard
                        }
                    }
                    .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 480)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomActionDock
            }
        }
        .foregroundStyle(SavvyClipBrandUI.ink)
        .background {
            SavvyClipAppOverlayHost(isPresented: $presentsAppOverlay)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clipOnboarding.root")
    }

    private var showsProPreviewCard: Bool {
        SavvyClipOnboardingStep.shouldShowProPreview(
            step: step,
            showsProPreviewOption: showsProPreviewOption,
            hasPaywallHandler: onRequestPaywall != nil
        )
    }

    private var showsGetFullAppBanner: Bool {
        SavvyClipOnboardingStep.shouldShowGetFullAppBanner(
            step: step,
            isFullAppInstalled: isFullAppInstalled
        )
    }

    // MARK: - Top Bar & Step Progress

    private var topBar: some View {
        HStack(spacing: 10) {
            if let previous = step.previous {
                Button {
                    SavvyClipHaptics.select()
                    move(to: previous)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(SavvyClipBrandUI.ink)
                        .frame(width: SavvyClipBrandLayout.minTap, height: SavvyClipBrandLayout.minTap)
                        .savvyClipGlassControl(in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("clipOnboarding.back")
                .accessibilityLabel(language.localized(english: "Back", traditionalChinese: "返回"))
            } else {
                SavvyClipWordmarkView()
            }

            Spacer(minLength: 8)

            Button {
                SavvyClipHaptics.select()
                language = language.toggled
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe")
                        .font(.system(size: 13, weight: .semibold))
                    Text(language.toggleBadgeLabel)
                        .font(SavvyClipBrandType.caption)
                }
                .foregroundStyle(SavvyClipBrandUI.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: SavvyClipBrandLayout.minTap)
                .savvyClipGlassControl(in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("clipOnboarding.language")
            .accessibilityLabel(language.toggleAccessibilityLabel)

            Button {
                SavvyClipHaptics.tap()
                onDismiss()
            } label: {
                Text(language.localized(english: "Skip", traditionalChinese: "略過"))
                    .font(SavvyClipBrandType.subheadlineSemibold)
                    .foregroundStyle(SavvyClipBrandUI.muted)
                    .padding(.horizontal, 10)
                    .frame(minWidth: SavvyClipBrandLayout.minTap, minHeight: SavvyClipBrandLayout.minTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("clipOnboarding.skip")
        }
        .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private var stepProgressHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(SavvyClipOnboardingStep.allCases) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? SavvyClipBrandUI.brand : SavvyClipBrandUI.soft)
                        .frame(height: 5)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)

            Text(step.stepCounterText)
                .font(SavvyClipBrandType.caption)
                .monospacedDigit()
                .foregroundStyle(SavvyClipBrandUI.muted)
                .accessibilityIdentifier("clipOnboarding.stepCounter")
        }
    }

    // MARK: - Editorial Hero Cards

    @ViewBuilder
    private var heroCard: some View {
        Group {
            switch step {
            case .saveFromSocial:
                socialClueHeroCard
            case .zeroAdConsensus:
                zeroAdConsensusHeroCard
            case .galleryAndWalk:
                galleryWallHeroCard
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clipOnboarding.card.\(step.accessibilityKey)")
    }

    /// Step 1: Social clue card showing IG / Threads / Xiaohongshu link capture.
    private var socialClueHeroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                sourceChip(title: "Instagram", symbol: "camera.aperture")
                sourceChip(title: "Threads", symbol: "at")
                sourceChip(
                    title: language.localized(english: "Xiaohongshu", traditionalChinese: "小紅書"),
                    symbol: "book.pages"
                )
                Spacer(minLength: 0)
            }

            // Rich midnight editorial scene (zero bitmap bundle cost)
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: SavvyClipBrandLayout.innerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                SavvyClipBrandUI.galleryNight,
                                Color(red: 0.16, green: 0.13, blue: 0.30),
                                Color(red: 0.31, green: 0.23, blue: 0.44),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(height: dynamicTypeSize.isAccessibilitySize ? 140 : 168)
                    .overlay(alignment: .topTrailing) {
                        Circle()
                            .fill(SavvyClipBrandUI.stampBrass.opacity(0.24))
                            .frame(width: 96, height: 96)
                            .blur(radius: 16)
                            .offset(x: 16, y: -16)
                            .accessibilityHidden(true)
                    }
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(SavvyClipBrandUI.stampBrass)
                            Text("Hidden Moon Cafe")
                                .font(.system(.headline, design: .rounded, weight: .bold))
                                .foregroundStyle(.white)
                            Text(language.localized(
                                english: "Da'an · Late-night Pour Over",
                                traditionalChinese: "大安區 · 深夜手沖咖啡"
                            ))
                            .font(SavvyClipBrandType.caption2)
                            .foregroundStyle(.white.opacity(0.78))
                        }
                        .padding(14)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: SavvyClipBrandLayout.innerRadius, style: .continuous))

                Text(language.localized(english: "EXAMPLE", traditionalChinese: "示範素材"))
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(12)
            }

            // Dashed unconfirmed Source Clue frame
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(SavvyClipBrandUI.brand)
                    Text(language.localized(
                        english: "Source Clue · @hidden.moon.cafe",
                        traditionalChinese: "來源線索・@hidden.moon.cafe"
                    ))
                    .font(SavvyClipBrandType.caption)
                    .foregroundStyle(SavvyClipBrandUI.brand)
                }

                Text(language.localized(
                    english: "“Tucked down an alley off Da'an Road—calm counter seats and floral Ethiopian pour-overs until midnight.”",
                    traditionalChinese: "「大安路靜巷裡的深夜手沖吧台，花香淺焙與安靜座位，開到午夜。」"
                ))
                .font(SavvyClipBrandType.subheadline)
                .foregroundStyle(SavvyClipBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SavvyClipBrandUI.soft.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        SavvyClipBrandUI.brand.opacity(0.45),
                        style: StrokeStyle(lineWidth: 1.4, dash: [5, 4])
                    )
            )
        }
        .padding(18)
        .savvyClipCard()
    }

    /// Step 2: Zero-Ad Consensus + explicit user confirmation card.
    private var zeroAdConsensusHeroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Hidden Moon Cafe")
                        .font(SavvyClipBrandType.title3)
                        .foregroundStyle(SavvyClipBrandUI.ink)
                    Text(language.localized(
                        english: "Da'an, Taipei · Cafe",
                        traditionalChinese: "台北大安區・咖啡廳"
                    ))
                    .font(SavvyClipBrandType.caption)
                    .foregroundStyle(SavvyClipBrandUI.muted)
                }
                Spacer(minLength: 6)
                SavvyClipZeroAdPill(language: language)
            }

            VStack(alignment: .leading, spacing: 8) {
                consensusSnippetRow(
                    symbol: "hand.thumbsup.fill",
                    tint: SavvyClipBrandUI.consensusInk,
                    fill: SavvyClipBrandUI.consensusSurface.opacity(colorScheme == .dark ? 0.65 : 0.75),
                    eyebrow: language.localized(english: "Real highlights", traditionalChinese: "真實亮點"),
                    detail: language.localized(
                        english: "Consistent hand-drip beans; calm lighting after 9 PM across 6 independent posts.",
                        traditionalChinese: "跨 6 則真實貼文一致好評：淺焙手沖穩定、晚上九點後特別安靜。"
                    )
                )

                consensusSnippetRow(
                    symbol: "exclamationmark.bubble.fill",
                    tint: SavvyClipBrandUI.warningInk,
                    fill: SavvyClipBrandUI.warningSurface,
                    eyebrow: language.localized(english: "Honest caveats", traditionalChinese: "誠實提醒"),
                    detail: language.localized(
                        english: "Only 10 counter seats and no reservations on Friday nights.",
                        traditionalChinese: "吧台僅 10 個座位，週五晚間無法訂位。"
                    )
                )
            }

            HStack(spacing: 8) {
                Image(systemName: "person.badge.shield.checkmark.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(SavvyClipBrandUI.brand)
                Text(language.localized(
                    english: "Review candidate · You decide before anything saves",
                    traditionalChinese: "待確認地點・由你親自確認才收進地圖"
                ))
                .font(SavvyClipBrandType.caption)
                .foregroundStyle(SavvyClipBrandUI.muted)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)
        }
        .padding(18)
        .savvyClipCard()
    }

    /// Step 3: Private Gallery Wall + 2D Map + Your Walk framed showcase.
    private var galleryWallHeroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(SavvyClipBrandUI.brand)
                    Text(language.localized(
                        english: "Confirmed · Private Gallery Wall",
                        traditionalChinese: "已確認・私人相片牆"
                    ))
                    .font(SavvyClipBrandType.caption)
                    .foregroundStyle(SavvyClipBrandUI.brand)
                }
                Spacer(minLength: 6)
                Text(language.localized(english: "Map · Walk", traditionalChinese: "地圖・散步"))
                    .font(SavvyClipBrandType.caption2)
                    .foregroundStyle(SavvyClipBrandUI.muted)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(SavvyClipBrandUI.soft, in: Capsule())
            }

            // Mini illuminated midnight Gallery Wall (matches SavedGalleryWall & SavvyMoseyHomeView)
            HStack(spacing: 10) {
                miniGalleryTile(
                    title: "Hidden Moon",
                    area: language.localized(english: "Da'an", traditionalChinese: "大安"),
                    symbol: "cup.and.saucer.fill",
                    frameColor: SavvyClipBrandUI.stampBrass,
                    rotation: -2
                )
                miniGalleryTile(
                    title: "Onibus",
                    area: language.localized(english: "Nakameguro", traditionalChinese: "中目黑"),
                    symbol: "leaf.fill",
                    frameColor: SavvyClipBrandUI.stampCobalt,
                    rotation: 1.5
                )
                miniGalleryTile(
                    title: "Kagari",
                    area: language.localized(english: "Ginza", traditionalChinese: "銀座"),
                    symbol: "fork.knife",
                    frameColor: SavvyClipBrandUI.stampCrimson,
                    rotation: -1
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(SavvyClipBrandUI.galleryNight, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            HStack(spacing: 10) {
                miniFeaturePill(
                    symbol: "map.fill",
                    label: language.localized(english: "City Map", traditionalChinese: "城市地圖")
                )
                miniFeaturePill(
                    symbol: "shoeprints.fill",
                    label: language.localized(english: "Your Walk", traditionalChinese: "散步足跡")
                )
                miniFeaturePill(
                    symbol: "lock.fill",
                    label: language.localized(english: "Private", traditionalChinese: "私人收藏")
                )
            }
        }
        .padding(18)
        .savvyClipCard()
    }

    // MARK: - Copy & Step-3 Handoff Cards

    private var copySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(step.eyebrow(language: language))
                .font(SavvyClipBrandType.caption2)
                .tracking(1.0)
                .foregroundStyle(SavvyClipBrandUI.brand)

            Text(step.title(language: language))
                .font(SavvyClipBrandType.title)
                .foregroundStyle(SavvyClipBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            Text(step.subtitle(language: language))
                .font(SavvyClipBrandType.body)
                .monospacedDigit()
                .foregroundStyle(SavvyClipBrandUI.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var proPreviewCard: some View {
        Button {
            SavvyClipHaptics.tap()
            onRequestPaywall?()
        } label: {
            HStack(spacing: 12) {
                SavvyClipProBadge()

                VStack(alignment: .leading, spacing: 2) {
                    Text(language.localized(
                        english: "Free: \(policy.freeSavedPlaceLimit) places · See Savvy Pro",
                        traditionalChinese: "免費版 \(policy.freeSavedPlaceLimit) 個地點・查看 Savvy Pro"
                    ))
                    .font(SavvyClipBrandType.subheadlineSemibold)
                    .monospacedDigit()
                    .foregroundStyle(SavvyClipBrandUI.ink)

                    Text(language.localized(
                        english: "Unlock unlimited saved places whenever you're ready",
                        traditionalChinese: "需要更多空間時，隨時升級無限收藏"
                    ))
                    .font(SavvyClipBrandType.caption2)
                    .foregroundStyle(SavvyClipBrandUI.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(SavvyClipBrandUI.brand)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(minHeight: SavvyClipBrandLayout.minTap)
            .savvyClipCard(cornerRadius: 18)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("clipOnboarding.viewPro")
    }

    private var fullAppHandoffCard: some View {
        Button {
            SavvyClipHaptics.tap()
            presentsAppOverlay = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(SavvyClipBrandUI.brand)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(language.localized(
                        english: "Get the Full Savvy App",
                        traditionalChinese: "取得完整版 Savvy App"
                    ))
                    .font(SavvyClipBrandType.subheadlineSemibold)
                    .foregroundStyle(SavvyClipBrandUI.ink)

                    Text(language.localized(
                        english: "Keep your places synced across your private Gallery Wall and map.",
                        traditionalChinese: "完整同步你的私人相片牆、地圖與散步紀錄。"
                    ))
                    .font(SavvyClipBrandType.caption2)
                    .foregroundStyle(SavvyClipBrandUI.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(language.localized(english: "Get", traditionalChinese: "取得"))
                    .font(SavvyClipBrandType.caption)
                    .foregroundStyle(SavvyClipBrandUI.brand)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(SavvyClipBrandUI.soft, in: Capsule())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: SavvyClipBrandLayout.minTap)
            .background(SavvyClipBrandUI.soft.opacity(0.65), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(SavvyClipBrandUI.ink.opacity(0.08), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("clipOnboarding.getFullApp")
    }

    // MARK: - Bottom Action Dock

    private var bottomActionDock: some View {
        VStack(spacing: 8) {
            SavvyClipPrimaryCTAButton(
                title: step.primaryCTATitle(language: language),
                trailingSymbol: step.next == nil ? "checkmark" : "arrow.right"
            ) {
                if let next = step.next {
                    SavvyClipHaptics.select()
                    move(to: next)
                } else {
                    SavvyClipHaptics.stamp()
                    onDismiss()
                }
            }
            .accessibilityIdentifier("clipOnboarding.primary")

            Text(language.localized(
                english: "Instant App Clip preview · No sign-in required",
                traditionalChinese: "輕巧 App Clip 即開即看・無須登入"
            ))
            .font(SavvyClipBrandType.caption2)
            .foregroundStyle(SavvyClipBrandUI.muted)
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background {
            SavvyClipBrandUI.canvas
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(SavvyClipBrandUI.ink.opacity(0.07))
                .frame(height: 1)
        }
    }

    // MARK: - Small Visual Builders

    private func sourceChip(title: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
            Text(title)
                .font(SavvyClipBrandType.caption2)
                .lineLimit(1)
        }
        .foregroundStyle(SavvyClipBrandUI.ink)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(SavvyClipBrandUI.soft, in: Capsule())
    }

    private func consensusSnippetRow(
        symbol: String,
        tint: Color,
        fill: Color,
        eyebrow: String,
        detail: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(tint)
                Text(eyebrow)
                    .font(SavvyClipBrandType.caption2)
                    .foregroundStyle(tint)
            }
            Text(detail)
                .font(SavvyClipBrandType.subheadline)
                .foregroundStyle(SavvyClipBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func miniGalleryTile(
        title: String,
        area: String,
        symbol: String,
        frameColor: Color,
        rotation: Double
    ) -> some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(SavvyClipBrandUI.galleryFrame)
                    .frame(height: 68)
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(frameColor)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(frameColor, lineWidth: 2.2)
            )

            VStack(spacing: 1) {
                Text(title)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(area)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .rotationEffect(.degrees(reduceMotion ? 0 : rotation))
    }

    private func miniFeaturePill(symbol: String, label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(SavvyClipBrandUI.brand)
            Text(label)
                .font(SavvyClipBrandType.caption2)
                .foregroundStyle(SavvyClipBrandUI.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(SavvyClipBrandUI.soft, in: Capsule())
    }

    private func move(to target: SavvyClipOnboardingStep) {
        if reduceMotion {
            step = target
        } else {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
                step = target
            }
        }
    }
}

#if DEBUG
#Preview("Clip Onboarding · EN Light") {
    SavvyClipOnboardingView(
        initialLanguage: .english,
        showsProPreviewOption: true,
        isFullAppInstalled: false,
        onRequestPaywall: {},
        onDismiss: {}
    )
}

#Preview("Clip Onboarding · zh-Hant Dark") {
    SavvyClipOnboardingView(
        initialLanguage: .traditionalChinese,
        showsProPreviewOption: true,
        isFullAppInstalled: false,
        onRequestPaywall: {},
        onDismiss: {}
    )
    .preferredColorScheme(.dark)
}
#endif
