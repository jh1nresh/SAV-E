import SwiftUI

// MARK: - Semantic Accents (Current Savvy Palette)

enum SavvyPaywallColors {
    static let galleryNight = Color(red: 0.06, green: 0.09, blue: 0.18)
    static let frameBrass = Color(hex: "F0C457")
    static let frameCobalt = Color(hex: "386BD6")
    static let frameCrimson = Color(hex: "D6382E")

    static func consensusForeground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.72, green: 0.96, blue: 0.80)
            : Color(red: 0.09, green: 0.44, blue: 0.27)
    }

    static func consensusBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.10, green: 0.28, blue: 0.20)
            : Color(red: 0.87, green: 0.96, blue: 0.91)
    }

    static func cardBorder(_ scheme: ColorScheme) -> Color {
        SaveBrandUI.ink.opacity(scheme == .dark ? 0.14 : 0.06)
    }

    static func cardShadow(_ scheme: ColorScheme) -> Color {
        Color.black.opacity(scheme == .dark ? 0.26 : 0.075)
    }
}

// MARK: - Top Bar

/// Sticky header pairing the tinted `SavvyWordmark` + `PRO` capsule seal with an
/// always-visible 44×44 Liquid Glass close button (`savvyPaywall.close`).
struct SavvyPaywallTopBar: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isDismissDisabled: Bool
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: SaveSpace.sm) {
            HStack(spacing: SaveSpace.xs) {
                Image("SavvyWordmark")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(SaveBrandUI.brand)
                    .frame(height: 22)
                    .accessibilityLabel("Savvy")

                SavvyPaywallProBadge()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Savvy Pro")

            Spacer(minLength: SaveSpace.xs)

            Button(action: onClose) {
                closeButtonChrome
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(isDismissDisabled)
            .opacity(isDismissDisabled ? 0.35 : 1)
            .accessibilityIdentifier("savvyPaywall.close")
            .accessibilityLabel(languageSettings.localized(english: "Close", traditionalChinese: "關閉"))
            .frame(minWidth: SaveLayout.minTap, minHeight: SaveLayout.minTap)
        }
        .padding(.horizontal, SaveLayout.screenMargin)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background(SaveBrandUI.canvas)
    }

    @ViewBuilder
    private var closeButtonChrome: some View {
        let icon = Image(systemName: "xmark")
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(SaveBrandUI.ink)
            .frame(width: SaveLayout.minTap, height: SaveLayout.minTap)

        if #available(iOS 26.0, *), !reduceTransparency {
            icon
                .glassEffect(.regular.interactive(!reduceMotion), in: Circle())
        } else {
            icon
                .background(SaveBrandUI.soft, in: Circle())
                .overlay(
                    Circle().stroke(SaveBrandUI.ink.opacity(0.08), lineWidth: 1)
                )
        }
    }
}

/// Crisp `PRO` capsule seal paired with the brand wordmark.
struct SavvyPaywallProBadge: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text("PRO")
            .font(.system(.caption2, design: .rounded, weight: .black))
            .tracking(1.1)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(
                Capsule().fill(SaveBrandUI.soft)
            )
            .overlay(
                Capsule().stroke(
                    (colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand).opacity(0.32),
                    lineWidth: 1
                )
            )
            .accessibilityHidden(true)
    }
}

// MARK: - Editorial Gallery & Consensus Hero Vignette

/// Compact layered Private Gallery Wall + Zero-Ad Consensus hero stage matching current Savvy.
struct SavvyPaywallHeroVignette: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme

    let limitBadgeText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(SavvyPaywallColors.galleryNight)
                    .overlay(
                        RadialGradient(
                            colors: [
                                SaveBrandUI.brand.opacity(0.46),
                                SaveBrandUI.brand.opacity(0.10),
                                .clear
                            ],
                            center: .topTrailing,
                            startRadius: 10,
                            endRadius: 190
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.10), lineWidth: 1)
                    )

                HStack(alignment: .center, spacing: SaveSpace.sm) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text(languageSettings.localized(
                                english: "ZERO-AD CONSENSUS",
                                traditionalChinese: "無業配共識"
                            ))
                            .font(.system(.caption2, design: .rounded, weight: .bold))
                            .tracking(0.4)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(Color(red: 0.72, green: 0.96, blue: 0.80))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(Color(red: 0.10, green: 0.28, blue: 0.20).opacity(0.95))
                        )
                        .overlay(
                            Capsule().stroke(Color(red: 0.45, green: 0.85, blue: 0.62).opacity(0.45), lineWidth: 0.9)
                        )

                        Text(languageSettings.localized(
                            english: "Unlimited Gallery & Map",
                            traditionalChinese: "無限照片牆與地圖"
                        ))
                        .font(.system(.headline, design: .rounded, weight: .black))
                        .foregroundStyle(Color(hex: "F1EAFD"))
                        .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 5) {
                            sourceChip("IG")
                            sourceChip("Threads")
                            sourceChip(languageSettings.localized(english: "XHS", traditionalChinese: "小紅書"))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    ZStack {
                        miniGalleryFrame(
                            symbol: "fork.knife",
                            trim: SavvyPaywallColors.frameCobalt,
                            tint: Color(hex: "2B4888")
                        )
                        .rotationEffect(.degrees(-9))
                        .offset(x: -22, y: 8)

                        miniGalleryFrame(
                            symbol: "cup.and.saucer.fill",
                            trim: SavvyPaywallColors.frameBrass,
                            tint: Color(hex: "6D4E1D")
                        )
                        .rotationEffect(.degrees(8))
                        .offset(x: 20, y: 6)

                        miniGalleryFrame(
                            symbol: "mappin.and.ellipse",
                            trim: SavvyPaywallColors.frameCrimson,
                            tint: Color(hex: "592434")
                        )
                        .scaleEffect(1.04)
                        .offset(x: 0, y: -4)

                        HStack(spacing: 3) {
                            Image(systemName: "infinity")
                                .font(.system(size: 10, weight: .black))
                            Text("PRO")
                                .font(.system(size: 9.5, weight: .black, design: .rounded))
                                .tracking(0.6)
                        }
                        .foregroundStyle(Color(hex: "231835"))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(Color(hex: "FCDDEA")))
                        .shadow(color: .black.opacity(0.32), radius: 6, y: 2)
                        .offset(x: 14, y: 26)
                    }
                    .frame(width: 102, height: 78)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
            }
            .shadow(color: SavvyPaywallColors.cardShadow(colorScheme), radius: 14, y: 5)

            if let limitBadgeText {
                HStack(spacing: 6) {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(limitBadgeText)
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(Capsule().fill(SaveBrandUI.soft))
                .overlay(
                    Capsule().stroke(SaveBrandUI.brand.opacity(0.24), lineWidth: 1)
                )
                .padding(.top, SaveSpace.xs)
                .accessibilityIdentifier("savvyPaywall.limitBadge")
            }
        }
        .accessibilityHidden(limitBadgeText == nil)
    }

    private func sourceChip(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(Color(hex: "C8BCDB"))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(Color.white.opacity(0.10)))
    }

    private func miniGalleryFrame(symbol: String, trim: Color, tint: Color) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [tint, SavvyPaywallColors.galleryNight.opacity(0.95)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: 46, height: 56)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color(hex: "FFFAFD").opacity(0.92))
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(trim, lineWidth: 2.5)
            )
            .shadow(color: .black.opacity(0.36), radius: 6, y: 3)
    }
}

// MARK: - Truthful Value Props + Free vs Pro Comparison

/// Compact 3 truthful SF Rounded value rows + Free (50) vs Pro (Unlimited) comparison.
struct SavvyPaywallValueCard: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            valueRow(
                symbol: "infinity",
                iconForeground: colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand,
                iconBackground: SaveBrandUI.soft,
                title: languageSettings.localized(
                    english: "Unlimited saved places beyond \(SAVEProAccessPolicy.freeSavedPlaceLimit)",
                    traditionalChinese: "突破 \(SAVEProAccessPolicy.freeSavedPlaceLimit) 個上限，無限收藏地點"
                )
            )

            valueRow(
                symbol: "checkmark.shield.fill",
                iconForeground: SavvyPaywallColors.consensusForeground(colorScheme),
                iconBackground: SavvyPaywallColors.consensusBackground(colorScheme),
                title: languageSettings.localized(
                    english: "Ad-free consensus + original IG, Threads & XHS links kept together",
                    traditionalChinese: "無業配共識與 IG、Threads、小紅書原連結完整保存"
                )
            )

            valueRow(
                symbol: "photo.on.rectangle.angled",
                iconForeground: colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand,
                iconBackground: SaveBrandUI.soft,
                title: languageSettings.localized(
                    english: "Private Gallery Wall, Map & Walk synced to your account",
                    traditionalChinese: "專屬私人照片牆、地圖與散步紀錄隨帳號同步"
                )
            )

            Divider()
                .overlay(SaveBrandUI.ink.opacity(0.08))

            tierComparisonStrip
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(SaveBrandUI.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(SavvyPaywallColors.cardBorder(colorScheme), lineWidth: 1)
        )
        .shadow(color: SavvyPaywallColors.cardShadow(colorScheme), radius: 14, y: 5)
    }

    private func valueRow(
        symbol: String,
        iconForeground: Color,
        iconBackground: Color,
        title: String
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(iconForeground)
                .frame(width: 28, height: 28)
                .background(iconBackground, in: Circle())
                .accessibilityHidden(true)

            Text(title)
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(SaveBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var tierComparisonStrip: some View {
        HStack(spacing: 8) {
            tierPill(
                label: languageSettings.localized(english: "Free", traditionalChinese: "免費版"),
                value: languageSettings.localized(
                    english: "\(SAVEProAccessPolicy.freeSavedPlaceLimit) places",
                    traditionalChinese: "\(SAVEProAccessPolicy.freeSavedPlaceLimit) 個地點"
                ),
                highlighted: false
            )

            tierPill(
                label: "Savvy Pro",
                value: languageSettings.localized(english: "Unlimited", traditionalChinese: "無限收藏"),
                highlighted: true
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("savvyPaywall.comparison")
    }

    private func tierPill(label: String, value: String, highlighted: Bool) -> some View {
        let fill: Color = highlighted
            ? SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.24 : 0.10)
            : SaveBrandUI.soft.opacity(colorScheme == .dark ? 0.55 : 0.65)
        let border: Color = highlighted
            ? SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.55 : 0.28)
            : SaveBrandUI.ink.opacity(0.06)

        return HStack(spacing: 6) {
            Text(label)
                .font(.system(.caption, design: .rounded, weight: .bold))
                .foregroundStyle(highlighted ? (colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand) : SaveBrandUI.muted)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(.caption, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(highlighted ? SaveBrandUI.ink : SaveBrandUI.muted)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(fill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(border, lineWidth: 1)
        )
    }
}

// MARK: - Plan Card

/// Modern `SaveBrandUI` subscription card driven dynamically by `SavvyPaywallPlan`.
///
/// Badges occupy a dedicated single-line eyebrow row above the title/price row so
/// titles, pills, and localized prices never wrap or truncate in EN or zh-Hant.
struct SavvyPaywallPlanCard: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme

    let plan: SavvyPaywallPlan
    let isSelected: Bool
    let isDisabled: Bool
    let onSelect: () -> Void

    private var hasEyebrowBadges: Bool {
        plan.isBestValue || plan.savingsPercent != nil
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                if hasEyebrowBadges {
                    HStack(spacing: 6) {
                        if plan.isBestValue {
                            bestValueBadge
                        }
                        if let savingsPercent = plan.savingsPercent {
                            savingsBadge(percent: savingsPercent)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 32)
                }

                // Title + price on one crisp non-wrapping row
                HStack(alignment: .center, spacing: 10) {
                    radioIndicator

                    Text(planTitle)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 8)

                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(plan.displayPrice)
                            .font(.system(.title3, design: .rounded, weight: .black))
                            .monospacedDigit()
                            .foregroundStyle(SaveBrandUI.ink)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(shortPeriodSuffix)
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(SaveBrandUI.muted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                // Optional trial callout + monthly equivalent on dedicated clean row
                if (plan.freeTrialDays ?? 0) > 0 || plan.monthlyEquivalentPrice != nil {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let trialDays = plan.freeTrialDays, trialDays > 0 {
                            HStack(spacing: 4) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10, weight: .bold))
                                Text(languageSettings.localized(
                                    english: "\(trialDays)-day free trial included",
                                    traditionalChinese: "含 \(trialDays) 天免費試用"
                                ))
                                .font(.system(.caption, design: .rounded, weight: .bold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.88)
                            }
                            .foregroundStyle(colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand)
                        }

                        Spacer(minLength: 4)

                        if let monthlyEquivalent = plan.monthlyEquivalentPrice {
                            Text(languageSettings.localized(
                                english: "\(monthlyEquivalent)/mo",
                                traditionalChinese: "約 \(monthlyEquivalent)/月"
                            ))
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(SaveBrandUI.muted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .padding(.leading, 32)
                }

                Text(renewalDisclosure)
                    .font(.system(.caption, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(SaveBrandUI.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 32)
                    .accessibilityIdentifier("savvyPaywall.renewal.\(plan.id)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                shape.fill(SaveBrandUI.surface)
                    .overlay {
                        if isSelected {
                            shape.fill(SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.14 : 0.045))
                        }
                    }
            )
            .overlay(
                shape.stroke(
                    isSelected ? SaveBrandUI.brand : SavvyPaywallColors.cardBorder(colorScheme),
                    lineWidth: isSelected ? 2 : 1
                )
            )
            .shadow(
                color: isSelected
                    ? SaveBrandUI.brand.opacity(colorScheme == .dark ? 0.22 : 0.14)
                    : SavvyPaywallColors.cardShadow(colorScheme),
                radius: isSelected ? 14 : 10,
                y: 4
            )
            .contentShape(Rectangle())
        }
        .savvyPressFeedback()
        .disabled(isDisabled)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("savvyPaywall.plan.\(plan.id)")
    }

    private var radioIndicator: some View {
        ZStack {
            if isSelected {
                Circle()
                    .fill(SaveBrandUI.brand)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(SaveBrandUI.actionInk)
            } else {
                Circle()
                    .stroke(SaveBrandUI.muted.opacity(0.45), lineWidth: 1.8)
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }

    private var bestValueBadge: some View {
        Text(languageSettings.localized(english: "Best value", traditionalChinese: "最划算"))
            .font(.system(.caption2, design: .rounded, weight: .bold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(SaveBrandUI.soft))
    }

    private func savingsBadge(percent: Int) -> some View {
        Text(languageSettings.localized(
            english: "Save \(percent)%",
            traditionalChinese: "省 \(percent)%"
        ))
        .font(.system(.caption2, design: .rounded, weight: .bold))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(SavvyPaywallColors.consensusForeground(colorScheme))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(SavvyPaywallColors.consensusBackground(colorScheme)))
    }

    private var planTitle: String {
        if plan.isAnnual {
            return languageSettings.localized(english: "Annual", traditionalChinese: "年費方案")
        }
        return languageSettings.localized(english: "Monthly", traditionalChinese: "月費方案")
    }

    private var shortPeriodSuffix: String {
        switch plan.renewalPeriodUnit {
        case .year:
            return languageSettings.localized(english: "/ yr", traditionalChinese: "/ 年")
        case .month:
            return languageSettings.localized(english: "/ mo", traditionalChinese: "/ 月")
        case .week:
            return languageSettings.localized(english: "/ wk", traditionalChinese: "/ 週")
        case .day:
            return languageSettings.localized(english: "/ day", traditionalChinese: "/ 天")
        }
    }

    private var renewalDisclosure: String {
        let count = plan.renewalPeriodCount
        let englishUnit: String
        let zhUnit: String
        switch plan.renewalPeriodUnit {
        case .day:
            englishUnit = count == 1 ? "day" : "days"
            zhUnit = "天"
        case .week:
            englishUnit = count == 1 ? "week" : "weeks"
            zhUnit = "週"
        case .month:
            englishUnit = count == 1 ? "month" : "months"
            zhUnit = "個月"
        case .year:
            englishUnit = count == 1 ? "year" : "years"
            zhUnit = "年"
        }

        let englishPeriod = count == 1 ? englishUnit : "\(count) \(englishUnit)"
        let zhPeriod = "\(count) \(zhUnit)"

        if let trialDays = plan.freeTrialDays, trialDays > 0 {
            return languageSettings.localized(
                english: "Free for \(trialDays) days, then \(plan.displayPrice) per \(englishPeriod). Auto-renews; cancel anytime.",
                traditionalChinese: "免費試用 \(trialDays) 天，之後每 \(zhPeriod) \(plan.displayPrice)。自動續訂，可隨時取消。"
            )
        }
        return languageSettings.localized(
            english: "Auto-renews at \(plan.displayPrice) per \(englishPeriod). Cancel anytime.",
            traditionalChinese: "每 \(zhPeriod)以 \(plan.displayPrice) 自動續訂，可隨時取消。"
        )
    }
}

// MARK: - Inline Status / Error Banner

struct SavvyPaywallStatusBanner: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme

    let banner: SavvyPaywallViewModel.StatusBanner

    var body: some View {
        let errorAccent = colorScheme == .dark ? Color(hex: "FF9B95") : SavvyPaywallColors.frameCrimson
        let accentColor: Color = {
            switch banner.kind {
            case .info:
                return colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand
            case .warning:
                return colorScheme == .dark ? SavvyPaywallColors.frameBrass : SaveBrandUI.brand
            case .error:
                return errorAccent
            }
        }()
        let textColor: Color = banner.kind == .error ? errorAccent : SaveBrandUI.ink
        let fillColor: Color = banner.kind == .error
            ? SavvyPaywallColors.frameCrimson.opacity(colorScheme == .dark ? 0.22 : 0.10)
            : SaveBrandUI.soft.opacity(colorScheme == .dark ? 0.72 : 0.82)

        HStack(alignment: .top, spacing: SaveSpace.xs) {
            Image(systemName: iconName)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(accentColor)
                .padding(.top, 1)
                .accessibilityHidden(true)

            Text(banner.localized(for: languageSettings.language))
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .foregroundStyle(textColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(fillColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    (banner.kind == .error ? errorAccent : SaveBrandUI.brand).opacity(0.28),
                    lineWidth: 1
                )
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("savvyPaywall.statusBanner")
    }

    private var iconName: String {
        switch banner.kind {
        case .info:
            return "clock.fill"
        case .warning:
            return "info.circle.fill"
        case .error:
            return "exclamationmark.triangle.fill"
        }
    }
}

// MARK: - Purchased State Card

/// Celebratory brand confirmation card shown once Savvy Pro is confirmed by StoreKit + backend.
struct SavvyPaywallPurchasedCard: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    let onDone: () -> Void

    var body: some View {
        VStack(spacing: SaveSpace.md) {
            ZStack {
                Circle()
                    .fill(SavvyPaywallColors.consensusBackground(colorScheme))
                    .frame(width: 96, height: 96)

                Circle()
                    .stroke(SavvyPaywallColors.consensusForeground(colorScheme).opacity(0.32), lineWidth: 2)
                    .frame(width: 96, height: 96)

                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 46, weight: .bold))
                    .foregroundStyle(SavvyPaywallColors.consensusForeground(colorScheme))
            }
            .scaleEffect(revealed ? 1 : 0.78)
            .opacity(revealed ? 1 : 0.01)

            VStack(spacing: SaveSpace.xs) {
                SavvyPaywallProBadge()

                Text(languageSettings.localized(
                    english: "Savvy Pro is active",
                    traditionalChinese: "Savvy Pro 已開通"
                ))
                .font(.system(.title2, design: .rounded, weight: .black))
                .foregroundStyle(SaveBrandUI.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                Text(languageSettings.localized(
                    english: "Your Gallery Wall, Map, and Walk now hold unlimited saved places.",
                    traditionalChinese: "你的照片牆、地圖與散步紀錄現在可無限收藏地點。"
                ))
                .font(.system(.body, design: .rounded))
                .foregroundStyle(SaveBrandUI.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: onDone) {
                HStack(spacing: SaveSpace.xs) {
                    Spacer(minLength: 0)
                    Text(languageSettings.localized(english: "Done", traditionalChinese: "完成"))
                        .font(.system(.headline, design: .rounded, weight: .bold))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(SaveBrandUI.actionInk)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(SaveBrandUI.action, in: Capsule())
                .contentShape(Capsule())
            }
            .savvyPressFeedback(prominent: true)
            .accessibilityIdentifier("savvyPaywall.purchasedDone")
            .padding(.top, SaveSpace.xs)
        }
        .padding(SaveSpace.lg)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(SaveBrandUI.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(SavvyPaywallColors.cardBorder(colorScheme), lineWidth: 1)
        )
        .shadow(color: SavvyPaywallColors.cardShadow(colorScheme), radius: 18, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("savvyPaywall.purchased")
        .onAppear {
            if reduceMotion {
                revealed = true
            } else {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
                    revealed = true
                }
            }
        }
    }
}

// MARK: - App Store Review Legal Footer

struct SavvyPaywallLegalFooter: View {
    @Environment(\.appLanguageSettings) private var languageSettings

    let isRestoring: Bool
    let isDisabled: Bool
    let onRestore: () -> Void

    var body: some View {
        VStack(spacing: SaveSpace.xs) {
            Text(languageSettings.localized(
                english: "Payment is charged to your Apple Account. Subscriptions renew automatically unless cancelled at least 24 hours before the current period ends. Manage or cancel anytime in Settings.",
                traditionalChinese: "款項將由你的 Apple 帳號扣款。除非在目前週期結束前至少 24 小時取消，否則訂閱會自動續訂。你可隨時在「設定」中管理或取消。"
            ))
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(SaveBrandUI.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: SaveSpace.sm) {
                Button(action: onRestore) {
                    HStack(spacing: 6) {
                        if isRestoring {
                            ProgressView()
                                .controlSize(.small)
                                .tint(SaveBrandUI.muted)
                        }
                        Text(languageSettings.localized(
                            english: "Restore Purchases",
                            traditionalChinese: "恢復購買"
                        ))
                    }
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(SaveBrandUI.muted)
                    .frame(minHeight: SaveLayout.minTap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isDisabled || isRestoring)
                .accessibilityIdentifier("savvyPaywall.restore")

                footerDot

                if let termsURL = URL(string: SAVEProAccessPolicy.Legal.termsURL) {
                    Link(destination: termsURL) {
                        Text(languageSettings.localized(english: "Terms", traditionalChinese: "使用條款"))
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(SaveBrandUI.muted)
                            .frame(minHeight: SaveLayout.minTap)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("savvyPaywall.terms")
                }

                footerDot

                if let privacyURL = URL(string: SAVEProAccessPolicy.Legal.privacyURL) {
                    Link(destination: privacyURL) {
                        Text(languageSettings.localized(english: "Privacy", traditionalChinese: "隱私政策"))
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(SaveBrandUI.muted)
                            .frame(minHeight: SaveLayout.minTap)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("savvyPaywall.privacy")
                }
            }
            .tint(SaveBrandUI.muted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("savvyPaywall.legal")
    }

    private var footerDot: some View {
        Text("·")
            .font(.system(.caption, design: .rounded, weight: .bold))
            .foregroundStyle(SaveBrandUI.muted.opacity(0.45))
            .accessibilityHidden(true)
    }
}
