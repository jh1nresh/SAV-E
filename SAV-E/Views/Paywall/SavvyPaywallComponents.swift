import SwiftUI

// MARK: - Edits Monochrome Light Tokens

enum SavvyPaywallEdits {
    static let canvas = Color.white
    static let surface = Color(hex: "F2F2F5")
    static let ink = Color(hex: "111111")
    static let muted = Color(hex: "6E6E73")
    static let hairline = Color(hex: "E5E5EA")
    static let brandBlush = Color(hex: "FADCE8")
    static let brandIndigo = Color(hex: "4946C7")
    static let destructive = Color(hex: "C5221F")

    static let pressAnimation = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.16)
    static let enterAnimation = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.22)
}

struct SavvyPaywallPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.90 : 1)
            .animation(reduceMotion ? nil : SavvyPaywallEdits.pressAnimation, value: configuration.isPressed)
    }
}

// MARK: - Top Bar

/// Sticky header pairing the authentic blush-pink + indigo `Savvy` wordmark badge + `PRO` tag
/// with an always-visible 44×44 monochrome close button (`savvyPaywall.close`).
struct SavvyPaywallTopBar: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isDismissDisabled: Bool
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image("SavvyWordmark")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(SavvyPaywallEdits.brandIndigo)
                        .frame(height: 16)
                        .accessibilityLabel("Savvy")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(SavvyPaywallEdits.brandBlush, in: Capsule())

                SavvyPaywallProBadge()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Savvy Pro")

            Spacer(minLength: 8)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(SavvyPaywallEdits.ink)
                    .frame(width: 44, height: 44)
                    .background(SavvyPaywallEdits.surface, in: Circle())
                    .overlay(Circle().stroke(SavvyPaywallEdits.hairline, lineWidth: 0.5))
                    .contentShape(Circle())
            }
            .buttonStyle(SavvyPaywallPressStyle(reduceMotion: reduceMotion))
            .disabled(isDismissDisabled)
            .opacity(isDismissDisabled ? 0.35 : 1)
            .accessibilityIdentifier("savvyPaywall.close")
            .accessibilityLabel(languageSettings.localized(english: "Close", traditionalChinese: "關閉"))
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(SavvyPaywallEdits.canvas)
    }
}

/// Crisp monochrome `PRO` pill paired with the brand wordmark badge.
struct SavvyPaywallProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.system(size: 11, weight: .bold))
            .tracking(0.8)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(Color.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(SavvyPaywallEdits.ink, in: Capsule())
            .accessibilityHidden(true)
    }
}

// MARK: - Monochrome Die-Cut Gallery Hero Vignette

/// Clean Edits monochrome gallery card featuring real bundled Taipei die-cut photo stickers.
struct SavvyPaywallHeroVignette: View {
    @Environment(\.appLanguageSettings) private var languageSettings

    let limitBadgeText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(languageSettings.localized(
                        english: "Unlimited Gallery & Map",
                        traditionalChinese: "無限照片牆與地圖"
                    ))
                    .font(.system(size: 17, weight: .bold))
                    .tracking(-0.2)
                    .foregroundStyle(SavvyPaywallEdits.ink)
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 5) {
                        sourceChip("IG")
                        sourceChip("Threads")
                        sourceChip(languageSettings.localized(english: "XHS", traditionalChinese: "小紅書"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ZStack {
                    SavvyCutoutPhotoSticker(
                        filename: "din-tai-fung-xinyi.jpg",
                        fallbackSymbol: "fork.knife",
                        diameter: 46,
                        rimWidth: 3,
                        rotationDegrees: -8
                    )
                    .offset(x: -24, y: 6)

                    SavvyCutoutPhotoSticker(
                        filename: "fubon-museum.jpg",
                        fallbackSymbol: "building.columns.fill",
                        diameter: 46,
                        rimWidth: 3,
                        rotationDegrees: 8
                    )
                    .offset(x: 24, y: 6)

                    SavvyCutoutPhotoSticker(
                        filename: "yong-kang.jpg",
                        fallbackSymbol: "mappin.and.ellipse",
                        diameter: 52,
                        rimWidth: 3.5,
                        rotationDegrees: -2
                    )
                    .offset(y: -4)
                }
                .frame(width: 102, height: 68)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(SavvyPaywallEdits.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(SavvyPaywallEdits.hairline, lineWidth: 0.5)
            )

            if let limitBadgeText {
                HStack(spacing: 6) {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text(limitBadgeText)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(SavvyPaywallEdits.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(SavvyPaywallEdits.surface, in: Capsule())
                .overlay(Capsule().stroke(SavvyPaywallEdits.hairline, lineWidth: 0.5))
                .accessibilityIdentifier("savvyPaywall.limitBadge")
            }
        }
        .accessibilityHidden(limitBadgeText == nil)
    }

    private func sourceChip(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(SavvyPaywallEdits.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(SavvyPaywallEdits.canvas, in: Capsule())
            .overlay(Capsule().stroke(SavvyPaywallEdits.hairline, lineWidth: 0.5))
    }
}

// MARK: - Truthful Value Props + Free vs Pro Comparison

struct SavvyPaywallValueCard: View {
    @Environment(\.appLanguageSettings) private var languageSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            valueRow(
                symbol: "infinity",
                title: languageSettings.localized(
                    english: "Unlimited saved places beyond \(SAVEProAccessPolicy.freeSavedPlaceLimit)",
                    traditionalChinese: "突破 \(SAVEProAccessPolicy.freeSavedPlaceLimit) 個上限，無限收藏地點"
                )
            )

            valueRow(
                symbol: "checkmark.shield.fill",
                title: languageSettings.localized(
                    english: "Ad-free consensus + original IG, Threads & XHS links kept together",
                    traditionalChinese: "無業配共識與 IG、Threads、小紅書原連結完整保存"
                )
            )

            valueRow(
                symbol: "photo.on.rectangle.angled",
                title: languageSettings.localized(
                    english: "Private Gallery Wall, Map & Walk synced to your account",
                    traditionalChinese: "專屬私人照片牆、地圖與散步紀錄隨帳號同步"
                )
            )

            Divider()
                .overlay(SavvyPaywallEdits.hairline)

            tierComparisonStrip
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            SavvyPaywallEdits.surface,
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(SavvyPaywallEdits.hairline, lineWidth: 0.5)
        )
    }

    private func valueRow(symbol: String, title: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SavvyPaywallEdits.ink)
                .frame(width: 28, height: 28)
                .background(SavvyPaywallEdits.canvas, in: Circle())
                .overlay(Circle().stroke(SavvyPaywallEdits.hairline, lineWidth: 0.5))
                .accessibilityHidden(true)

            Text(title)
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(SavvyPaywallEdits.ink)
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
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(highlighted ? SavvyPaywallEdits.ink : SavvyPaywallEdits.muted)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 12, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(highlighted ? SavvyPaywallEdits.ink : SavvyPaywallEdits.muted)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            highlighted ? SavvyPaywallEdits.canvas : SavvyPaywallEdits.canvas.opacity(0.6),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    highlighted ? SavvyPaywallEdits.ink.opacity(0.25) : SavvyPaywallEdits.hairline,
                    lineWidth: highlighted ? 1 : 0.5
                )
        )
    }
}

// MARK: - Plan Card

/// Edits monochrome subscription card driven dynamically by `SavvyPaywallPlan`.
struct SavvyPaywallPlanCard: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let plan: SavvyPaywallPlan
    let isSelected: Bool
    let isDisabled: Bool
    let onSelect: () -> Void

    private var hasEyebrowBadges: Bool {
        plan.isBestValue || plan.savingsPercent != nil
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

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

                HStack(alignment: .center, spacing: 10) {
                    radioIndicator

                    Text(planTitle)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(SavvyPaywallEdits.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 8)

                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(plan.displayPrice)
                            .font(.system(size: 19, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(SavvyPaywallEdits.ink)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(shortPeriodSuffix)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(SavvyPaywallEdits.muted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                if (plan.freeTrialDays ?? 0) > 0 || plan.monthlyEquivalentPrice != nil {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let trialDays = plan.freeTrialDays, trialDays > 0 {
                            Text(languageSettings.localized(
                                english: "\(trialDays)-day free trial included",
                                traditionalChinese: "含 \(trialDays) 天免費試用"
                            ))
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(SavvyPaywallEdits.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.88)
                        }

                        Spacer(minLength: 4)

                        if let monthlyEquivalent = plan.monthlyEquivalentPrice {
                            Text(languageSettings.localized(
                                english: "\(monthlyEquivalent)/mo",
                                traditionalChinese: "約 \(monthlyEquivalent)/月"
                            ))
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(SavvyPaywallEdits.muted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .padding(.leading, 32)
                }

                Text(renewalDisclosure)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(SavvyPaywallEdits.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 32)
                    .accessibilityIdentifier("savvyPaywall.renewal.\(plan.id)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                shape.fill(isSelected ? SavvyPaywallEdits.canvas : SavvyPaywallEdits.surface)
            )
            .overlay(
                shape.stroke(
                    isSelected ? SavvyPaywallEdits.ink : SavvyPaywallEdits.hairline,
                    lineWidth: isSelected ? 1.5 : 0.5
                )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(SavvyPaywallPressStyle(reduceMotion: reduceMotion))
        .disabled(isDisabled)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("savvyPaywall.plan.\(plan.id)")
    }

    private var radioIndicator: some View {
        ZStack {
            if isSelected {
                Circle()
                    .fill(SavvyPaywallEdits.ink)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.white)
            } else {
                Circle()
                    .stroke(SavvyPaywallEdits.muted.opacity(0.45), lineWidth: 1.5)
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }

    private var bestValueBadge: some View {
        Text(languageSettings.localized(english: "Best value", traditionalChinese: "最划算"))
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(Color.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(SavvyPaywallEdits.ink, in: Capsule())
    }

    private func savingsBadge(percent: Int) -> some View {
        Text(languageSettings.localized(
            english: "Save \(percent)%",
            traditionalChinese: "省 \(percent)%"
        ))
        .font(.system(size: 11, weight: .semibold))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(SavvyPaywallEdits.brandIndigo)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(SavvyPaywallEdits.brandBlush, in: Capsule())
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

    let banner: SavvyPaywallViewModel.StatusBanner

    var body: some View {
        let isError = banner.kind == .error
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: iconName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isError ? SavvyPaywallEdits.destructive : SavvyPaywallEdits.ink)
                .padding(.top, 1)
                .accessibilityHidden(true)

            Text(banner.localized(for: languageSettings.language))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isError ? SavvyPaywallEdits.destructive : SavvyPaywallEdits.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            SavvyPaywallEdits.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    isError ? SavvyPaywallEdits.destructive.opacity(0.35) : SavvyPaywallEdits.hairline,
                    lineWidth: 0.75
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

struct SavvyPaywallPurchasedCard: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(SavvyPaywallEdits.ink)
                .frame(width: 84, height: 84)
                .background(SavvyPaywallEdits.canvas, in: Circle())
                .overlay(Circle().stroke(SavvyPaywallEdits.hairline, lineWidth: 0.75))
                .scaleEffect(revealed ? 1 : 0.95)
                .opacity(revealed ? 1 : 0)

            VStack(spacing: 6) {
                SavvyPaywallProBadge()

                Text(languageSettings.localized(
                    english: "Savvy Pro is active",
                    traditionalChinese: "Savvy Pro 已開通"
                ))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(SavvyPaywallEdits.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                Text(languageSettings.localized(
                    english: "Your Gallery Wall, Map, and Walk now hold unlimited saved places.",
                    traditionalChinese: "你的照片牆、地圖與散步紀錄現在可無限收藏地點。"
                ))
                .font(.system(size: 14))
                .foregroundStyle(SavvyPaywallEdits.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: onDone) {
                Text(languageSettings.localized(english: "Done", traditionalChinese: "完成"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(SavvyPaywallEdits.ink, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(SavvyPaywallPressStyle(reduceMotion: reduceMotion))
            .accessibilityIdentifier("savvyPaywall.purchasedDone")
            .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(
            SavvyPaywallEdits.surface,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(SavvyPaywallEdits.hairline, lineWidth: 0.5)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("savvyPaywall.purchased")
        .onAppear {
            if reduceMotion {
                revealed = true
            } else {
                withAnimation(SavvyPaywallEdits.enterAnimation) {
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
        VStack(spacing: 6) {
            Text(languageSettings.localized(
                english: "Payment is charged to your Apple Account. Subscriptions renew automatically unless cancelled at least 24 hours before the current period ends. Manage or cancel anytime in Settings.",
                traditionalChinese: "款項將由你的 Apple 帳號扣款。除非在目前週期結束前至少 24 小時取消，否則訂閱會自動續訂。你可隨時在「設定」中管理或取消。"
            ))
            .font(.system(size: 11))
            .foregroundStyle(SavvyPaywallEdits.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button(action: onRestore) {
                    HStack(spacing: 6) {
                        if isRestoring {
                            ProgressView()
                                .controlSize(.small)
                                .tint(SavvyPaywallEdits.muted)
                        }
                        Text(languageSettings.localized(
                            english: "Restore Purchases",
                            traditionalChinese: "恢復購買"
                        ))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SavvyPaywallEdits.muted)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isDisabled || isRestoring)
                .accessibilityIdentifier("savvyPaywall.restore")

                footerDot

                if let termsURL = URL(string: SAVEProAccessPolicy.Legal.termsURL) {
                    Link(destination: termsURL) {
                        Text(languageSettings.localized(english: "Terms", traditionalChinese: "使用條款"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(SavvyPaywallEdits.muted)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("savvyPaywall.terms")
                }

                footerDot

                if let privacyURL = URL(string: SAVEProAccessPolicy.Legal.privacyURL) {
                    Link(destination: privacyURL) {
                        Text(languageSettings.localized(english: "Privacy", traditionalChinese: "隱私政策"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(SavvyPaywallEdits.muted)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("savvyPaywall.privacy")
                }
            }
            .tint(SavvyPaywallEdits.muted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("savvyPaywall.legal")
    }

    private var footerDot: some View {
        Text("·")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(SavvyPaywallEdits.muted.opacity(0.45))
            .accessibilityHidden(true)
    }
}
