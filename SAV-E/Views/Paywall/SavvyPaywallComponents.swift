import SwiftUI
import UIKit

// MARK: - Editorial v2 Palette

enum SavvyPaywallEditorialColors {
    /// Warm coral accent matching Savvy's Sakura Editorial identity (adaptive Light + Dark).
    static let coral = Color(light: "F26B7E", dark: "FF7B8E")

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

    static func tileBorder(_ scheme: ColorScheme) -> Color {
        SaveBrandUI.ink.opacity(scheme == .dark ? 0.14 : 0.08)
    }
}

// MARK: - Real Photo Loader (Asset Catalog + BundledVenuePhotos)

enum SavvyPaywallPhotoAsset {
    case catalog(String)
    case bundledVenue(String)

    @MainActor
    func makeImage() -> Image {
        switch self {
        case .catalog(let name):
            return Image(name)
        case .bundledVenue(let filename):
            if let uiImage = Self.loadBundledUIImage(filename: filename) {
                return Image(uiImage: uiImage)
            }
            return Image("OnboardingNightCafe")
        }
    }

    private static func loadBundledUIImage(filename: String) -> UIImage? {
        if let url = Bundle.main.url(
            forResource: filename,
            withExtension: nil,
            subdirectory: "BundledVenuePhotos"
        ), let image = UIImage(contentsOfFile: url.path) {
            return image
        }
        let stem = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        if !ext.isEmpty,
           let url = Bundle.main.url(forResource: stem, withExtension: ext),
           let image = UIImage(contentsOfFile: url.path) {
            return image
        }
        return nil
    }
}

// MARK: - Full-Bleed Angled Multi-Photo Gallery Wall Hero

/// Edge-to-edge editorial Gallery Wall hero using real Savvy venue photography,
/// bleeding into the top safe area and dissolving seamlessly into `SaveBrandUI.canvas`.
struct SavvyPaywallEditorialHero: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme

    let width: CGFloat
    let height: CGFloat
    let isPurchased: Bool

    var body: some View {
        Color.clear
            .frame(width: width, height: height)
            .overlay(alignment: .bottom) {
                ZStack(alignment: .bottom) {
                    // Soft atmospheric photo backdrop strictly bounded to viewport width
                    SavvyPaywallPhotoAsset.bundledVenue("fubon-museum.jpg")
                        .makeImage()
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: height)
                        .scaleEffect(1.08)
                        .blur(radius: 16)
                        .overlay(
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(colorScheme == .dark ? 0.50 : 0.24),
                                    Color.black.opacity(colorScheme == .dark ? 0.34 : 0.08),
                                    .clear
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .clipped()

                    // Angled 3-photo editorial gallery spread — rendered immediately at full opacity
                    HStack(alignment: .center, spacing: -18) {
                        editorialPrint(
                            asset: .bundledVenue("mei-36.jpg"),
                            width: 112,
                            height: 142,
                            rotation: -6.5,
                            yOffset: 14
                        )
                        .zIndex(1)

                        editorialPrint(
                            asset: .catalog("OnboardingNightCafe"),
                            width: 140,
                            height: 172,
                            rotation: 0,
                            yOffset: -2,
                            badge: isPurchased
                                ? languageSettings.localized(english: "Savvy Pro", traditionalChinese: "Savvy Pro")
                                : languageSettings.localized(english: "Zero-Ad", traditionalChinese: "無業配共識")
                        )
                        .zIndex(3)

                        editorialPrint(
                            asset: .bundledVenue("raohe-pepper-bun.jpg"),
                            width: 112,
                            height: 142,
                            rotation: 6.5,
                            yOffset: 16
                        )
                        .zIndex(2)
                    }
                    .padding(.bottom, 34)

                    // Tall multi-stop feathered gradient dissolving smoothly into canvas
                    LinearGradient(
                        stops: [
                            .init(color: SaveBrandUI.canvas.opacity(0.0), location: 0.0),
                            .init(color: SaveBrandUI.canvas.opacity(0.0), location: 0.44),
                            .init(color: SaveBrandUI.canvas.opacity(0.42), location: 0.68),
                            .init(color: SaveBrandUI.canvas.opacity(0.88), location: 0.87),
                            .init(color: SaveBrandUI.canvas, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(width: width, height: height)
                    .allowsHitTesting(false)
                }
                .frame(width: width, height: height, alignment: .bottom)
            }
            .clipped()
            .accessibilityHidden(true)
    }

    private func editorialPrint(
        asset: SavvyPaywallPhotoAsset,
        width: CGFloat,
        height: CGFloat,
        rotation: Double,
        yOffset: CGFloat,
        badge: String? = nil
    ) -> some View {
        let matColor = colorScheme == .dark
            ? Color.white.opacity(0.86)
            : Color.white.opacity(0.96)

        return ZStack(alignment: .bottomLeading) {
            asset.makeImage()
                .resizable()
                .scaledToFill()
                .frame(width: width, height: height)
                .clipped()

            if let badge {
                HStack(spacing: 4) {
                    Image(systemName: isPurchased ? "checkmark.seal.fill" : "checkmark.shield.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(SavvyPaywallEditorialColors.consensusForeground(colorScheme))
                    Text(badge)
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule().stroke(Color.white.opacity(0.35), lineWidth: 0.8)
                )
                .padding(8)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(3.5)
        .background(
            RoundedRectangle(cornerRadius: 19.5, style: .continuous)
                .fill(matColor)
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.44 : 0.20),
            radius: 16,
            y: 8
        )
        .rotationEffect(.degrees(rotation))
        .offset(y: yOffset)
    }
}

// MARK: - Floating Frosted Close Control

/// Always-visible 44×44 frosted glass close button floating in the top-right safe area.
struct SavvyPaywallFloatingCloseButton: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isDismissDisabled: Bool
    let onClose: () -> Void

    var body: some View {
        Button(action: onClose) {
            buttonChrome
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDismissDisabled)
        .opacity(isDismissDisabled ? 0.35 : 1)
        .accessibilityIdentifier("savvyPaywall.close")
        .accessibilityLabel(languageSettings.localized(english: "Close", traditionalChinese: "關閉"))
        .frame(minWidth: SaveLayout.minTap, minHeight: SaveLayout.minTap)
    }

    @ViewBuilder
    private var buttonChrome: some View {
        let icon = Image(systemName: "xmark")
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(Color.white)
            .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
            .frame(width: SaveLayout.minTap, height: SaveLayout.minTap)

        if #available(iOS 26.0, *), !reduceTransparency {
            icon
                .background(Color.black.opacity(0.18), in: Circle())
                .glassEffect(.regular.interactive(!reduceMotion), in: Circle())
        } else {
            icon
                .background(.ultraThinMaterial, in: Circle())
                .overlay(
                    Circle().stroke(Color.white.opacity(0.28), lineWidth: 0.9)
                )
        }
    }
}

// MARK: - Borderless Editorial Value List

/// Three clean, borderless single-line value statements directly on the canvas.
struct SavvyPaywallEditorialBenefits: View {
    @Environment(\.appLanguageSettings) private var languageSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            benefitRow(
                symbol: "infinity",
                text: languageSettings.localized(
                    english: "Unlimited saved places & private collections (\(SAVEProAccessPolicy.freeSavedPlaceLimit)+)",
                    traditionalChinese: "無限收藏地點與私人清單（突破 \(SAVEProAccessPolicy.freeSavedPlaceLimit) 上限）"
                )
            )
            benefitRow(
                symbol: "checkmark.shield.fill",
                text: languageSettings.localized(
                    english: "Zero-ad consensus & multi-spot IG, Threads, XHS import",
                    traditionalChinese: "無業配共識與 IG・Threads・小紅書多地點匯入"
                )
            )
            benefitRow(
                symbol: "photo.on.rectangle.angled",
                text: languageSettings.localized(
                    english: "Synced Gallery Wall, 2D Map & Walk across devices",
                    traditionalChinese: "跨裝置同步照片牆、2D 地圖與散步紀錄"
                )
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func benefitRow(symbol: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(SavvyPaywallEditorialColors.coral)
                .frame(width: 18, alignment: .center)
                .accessibilityHidden(true)

            Text(text)
                .font(.system(.subheadline, design: .rounded, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(SaveBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Side-by-Side 2-Column Plan Tile

/// Compact, equal-height editorial subscription tile designed for a 2-column side-by-side layout.
struct SavvyPaywallPlanTile: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme

    let plan: SavvyPaywallPlan
    let isSelected: Bool
    let isDisabled: Bool
    let onSelect: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let selectedStroke = SavvyPaywallEditorialColors.coral

        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                // Row 1: Plan name + selection check
                HStack(alignment: .center, spacing: 6) {
                    Text(planTitle)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 4)

                    selectionIndicator
                }

                // Row 2: Dynamic StoreKit price
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(plan.displayPrice)
                        .font(.system(.title2, design: .rounded, weight: .black))
                        .monospacedDigit()
                        .foregroundStyle(SaveBrandUI.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Text(shortPeriodSuffix)
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(SaveBrandUI.muted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                // Row 3: Monthly equivalent / flexibility + dynamic Save XX% pill
                HStack(alignment: .center, spacing: 6) {
                    if let monthlyEquivalent = plan.monthlyEquivalentPrice {
                        Text(languageSettings.localized(
                            english: "\(monthlyEquivalent)/mo",
                            traditionalChinese: "約 \(monthlyEquivalent)/月"
                        ))
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(SaveBrandUI.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    } else {
                        Text(languageSettings.localized(
                            english: "Billed monthly",
                            traditionalChinese: "按月計費"
                        ))
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(SaveBrandUI.muted)
                        .lineLimit(1)
                    }

                    Spacer(minLength: 2)

                    if let savingsPercent = plan.savingsPercent {
                        Text(languageSettings.localized(
                            english: "Save \(savingsPercent)%",
                            traditionalChinese: "省 \(savingsPercent)%"
                        ))
                        .font(.system(.caption2, design: .rounded, weight: .black))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(SavvyPaywallEditorialColors.coral))
                    }
                }

                Spacer(minLength: 2)

                // Row 4: Trial tag or cancel-anytime whisper
                if let trialDays = plan.freeTrialDays, trialDays > 0 {
                    Text(languageSettings.localized(
                        english: "\(trialDays)-day free trial",
                        traditionalChinese: "含 \(trialDays) 天免費試用"
                    ))
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(SavvyPaywallEditorialColors.coral)
                    .lineLimit(1)
                } else {
                    Text(languageSettings.localized(
                        english: "Cancel anytime",
                        traditionalChinese: "可隨時取消"
                    ))
                    .font(.system(.caption2, design: .rounded, weight: .medium))
                    .foregroundStyle(SaveBrandUI.muted)
                    .lineLimit(1)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                shape.fill(
                    isSelected
                        ? SaveBrandUI.surface
                        : SaveBrandUI.surface.opacity(colorScheme == .dark ? 0.58 : 0.68)
                )
            )
            .overlay(
                shape.stroke(
                    isSelected ? selectedStroke : SavvyPaywallEditorialColors.tileBorder(colorScheme),
                    lineWidth: isSelected ? 2 : 1
                )
            )
            .shadow(
                color: isSelected
                    ? selectedStroke.opacity(colorScheme == .dark ? 0.22 : 0.16)
                    : Color.black.opacity(colorScheme == .dark ? 0.18 : 0.04),
                radius: isSelected ? 12 : 6,
                y: isSelected ? 4 : 2
            )
            .contentShape(Rectangle())
        }
        .savvyPressFeedback()
        .disabled(isDisabled)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("savvyPaywall.plan.\(plan.id)")
    }

    private var selectionIndicator: some View {
        ZStack {
            if isSelected {
                Circle()
                    .fill(SavvyPaywallEditorialColors.coral)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(Color.white)
            } else {
                Circle()
                    .stroke(SaveBrandUI.muted.opacity(0.42), lineWidth: 1.6)
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }

    private var planTitle: String {
        if plan.isAnnual {
            return languageSettings.localized(english: "Annual", traditionalChinese: "年費")
        }
        return languageSettings.localized(english: "Monthly", traditionalChinese: "月費")
    }

    private var shortPeriodSuffix: String {
        switch plan.renewalPeriodUnit {
        case .year:
            return languageSettings.localized(english: "/yr", traditionalChinese: "/年")
        case .month:
            return languageSettings.localized(english: "/mo", traditionalChinese: "/月")
        case .week:
            return languageSettings.localized(english: "/wk", traditionalChinese: "/週")
        case .day:
            return languageSettings.localized(english: "/day", traditionalChinese: "/天")
        }
    }
}

// MARK: - Trial Reassurance Strip & Renewal Disclosure

enum SavvyPaywallRenewalCopy {
    static func trialTimeline(for trialDays: Int, language: AppLanguage) -> String? {
        guard let reminderDay = SavvyPaywallPlan.trialReminderDay(for: trialDays) else {
            return nil
        }
        return language.localized(
            english: "Today: Full access · Day \(reminderDay): Reminder · Day \(trialDays): Renews",
            traditionalChinese: "今天：立即解鎖 · 第 \(reminderDay) 天：提醒 · 第 \(trialDays) 天：續訂"
        )
    }

    static func disclosure(for plan: SavvyPaywallPlan, language: AppLanguage) -> String {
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
            return language.localized(
                english: "Free for \(trialDays) days, then \(plan.displayPrice)/\(englishPeriod). Auto-renews; cancel anytime in Settings.",
                traditionalChinese: "免費試用 \(trialDays) 天，之後每 \(zhPeriod) \(plan.displayPrice)。自動續訂，可隨時於「設定」取消。"
            )
        }
        return language.localized(
            english: "Auto-renews at \(plan.displayPrice)/\(englishPeriod) unless cancelled 24h before renewal in Settings.",
            traditionalChinese: "每 \(zhPeriod)以 \(plan.displayPrice) 自動續訂，除非於到期前 24 小時在「設定」取消。"
        )
    }
}

/// Whisper-clean, borderless 1-line trial reassurance strip (zero card chrome).
struct SavvyPaywallTrialReassuranceStrip: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let trialDays: Int

    var body: some View {
        if let timeline = SavvyPaywallRenewalCopy.trialTimeline(
            for: trialDays,
            language: languageSettings.language
        ) {
            HStack(spacing: 5) {
                Image(systemName: "bell.badge")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(SavvyPaywallEditorialColors.coral)
                    .accessibilityHidden(true)

                Text(timeline)
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(SaveBrandUI.ink.opacity(0.84))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("savvyPaywall.trialTimeline")
        }
    }
}

// MARK: - Inline Status / Error Banner

struct SavvyPaywallStatusBanner: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme

    let banner: SavvyPaywallViewModel.StatusBanner

    var body: some View {
        let errorAccent = colorScheme == .dark ? Color(hex: "FF9B95") : Color(hex: "C9343B")
        let accentColor: Color = {
            switch banner.kind {
            case .info:
                return colorScheme == .dark ? SaveBrandUI.accent : SaveBrandUI.brand
            case .warning:
                return SavvyPaywallEditorialColors.coral
            case .error:
                return errorAccent
            }
        }()
        let fillColor: Color = banner.kind == .error
            ? errorAccent.opacity(colorScheme == .dark ? 0.16 : 0.10)
            : SaveBrandUI.surface.opacity(colorScheme == .dark ? 0.72 : 0.86)

        HStack(alignment: .top, spacing: SaveSpace.xs) {
            Image(systemName: iconName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(accentColor)
                .padding(.top, 1)
                .accessibilityHidden(true)

            Text(banner.localized(for: languageSettings.language))
                .font(.system(.caption, design: .rounded, weight: .medium))
                .foregroundStyle(banner.kind == .error ? errorAccent : SaveBrandUI.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(fillColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(accentColor.opacity(0.26), lineWidth: 1)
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

// MARK: - Purchased Editorial Confirmation

/// Borderless editorial celebration state once Savvy Pro is confirmed by StoreKit + backend.
struct SavvyPaywallPurchasedSection: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .center, spacing: SaveSpace.md) {
            ZStack {
                Circle()
                    .fill(SavvyPaywallEditorialColors.consensusBackground(colorScheme))
                    .frame(width: 76, height: 76)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(SavvyPaywallEditorialColors.consensusForeground(colorScheme))
            }
            .scaleEffect(revealed ? 1 : 0.78)
            .opacity(revealed ? 1 : 0.01)

            VStack(spacing: 6) {
                Text("SAVVY PRO")
                    .font(.system(.caption, design: .rounded, weight: .black))
                    .tracking(1.6)
                    .foregroundStyle(SavvyPaywallEditorialColors.coral)

                Text(languageSettings.localized(
                    english: "Savvy Pro is active",
                    traditionalChinese: "Savvy Pro 已開通"
                ))
                .font(.system(.title, design: .rounded, weight: .black))
                .foregroundStyle(SaveBrandUI.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                Text(languageSettings.localized(
                    english: "Your Gallery Wall, Map, and Walk now hold unlimited saved places.",
                    traditionalChinese: "你的照片牆、地圖與散步紀錄現在可無限收藏地點。"
                ))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(SaveBrandUI.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: onDone) {
                Text(languageSettings.localized(english: "Done", traditionalChinese: "完成"))
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(SaveBrandUI.actionInk)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(SaveBrandUI.brand, in: Capsule())
                    .contentShape(Capsule())
            }
            .savvyPressFeedback(prominent: true)
            .accessibilityIdentifier("savvyPaywall.purchasedDone")
            .padding(.top, SaveSpace.xs)
        }
        .frame(maxWidth: .infinity)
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

// MARK: - Whisper-Clean App Store Legal Footer

struct SavvyPaywallLegalFooter: View {
    @Environment(\.appLanguageSettings) private var languageSettings

    let isRestoring: Bool
    let isDisabled: Bool
    let onRestore: () -> Void

    var body: some View {
        HStack(spacing: SaveSpace.sm) {
            Button(action: onRestore) {
                HStack(spacing: 5) {
                    if isRestoring {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(SaveBrandUI.muted)
                    }
                    Text(languageSettings.localized(
                        english: "Restore",
                        traditionalChinese: "恢復購買"
                    ))
                }
                .font(.system(.caption, design: .rounded, weight: .medium))
                .foregroundStyle(SaveBrandUI.muted.opacity(0.9))
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isDisabled || isRestoring)
            .accessibilityIdentifier("savvyPaywall.restore")

            footerDot

            if let termsURL = URL(string: SAVEProAccessPolicy.Legal.termsURL) {
                Link(destination: termsURL) {
                    Text(languageSettings.localized(english: "Terms", traditionalChinese: "使用條款"))
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(SaveBrandUI.muted.opacity(0.9))
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("savvyPaywall.terms")
            }

            footerDot

            if let privacyURL = URL(string: SAVEProAccessPolicy.Legal.privacyURL) {
                Link(destination: privacyURL) {
                    Text(languageSettings.localized(english: "Privacy", traditionalChinese: "隱私政策"))
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(SaveBrandUI.muted.opacity(0.9))
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("savvyPaywall.privacy")
            }
        }
        .tint(SaveBrandUI.muted)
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
