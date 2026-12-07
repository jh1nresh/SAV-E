import SwiftUI
import UIKit

// MARK: - Visual Style Adaptation

enum ConsensusCardStyle {
    /// Native rounded card used in `LivePlaceDetail`, `LivePublicDiscoveryDetail`, and `AIDrawerView`.
    case liveCard
    /// Crisp ink-notebook card used in `SaveInkPlaceScreen` (Release InkNotebook root).
    case inkNotebook
}

// MARK: - Compact Saved Card Indicator Pill

/// Lightweight badge shown on Saved cards when unbiased cross-platform insights exist.
struct ConsensusIndicatorPill: View {
    let resolved: ResolvedPlaceConsensus
    let chinese: Bool
    var isDarkSurface: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 9, weight: .bold))
            Text(resolved.compactBadgeLabel(chinese: chinese))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(isDarkSurface ? Color(red: 0.72, green: 0.96, blue: 0.80) : Color(red: 0.10, green: 0.45, blue: 0.28))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule().fill(
                isDarkSurface
                    ? Color(red: 0.10, green: 0.28, blue: 0.20).opacity(0.92)
                    : Color(red: 0.88, green: 0.96, blue: 0.91)
            )
        )
        .overlay(
            Capsule().strokeBorder(
                isDarkSurface
                    ? Color(red: 0.45, green: 0.85, blue: 0.62).opacity(0.45)
                    : Color(red: 0.14, green: 0.50, blue: 0.32).opacity(0.28),
                lineWidth: 0.8
            )
        )
        .accessibilityLabel(resolved.compactBadgeLabel(chinese: chinese))
    }
}

// MARK: - Main "別人怎麼說" Unbiased Consensus Section

/// Displays zero-ad cross-platform social consensus (balanced Highlights + Honest Caveats),
/// attributed creator/platform links (never rehosted full text/images), and — for `CN_MAINLAND`
/// places — a compact 進大陸安心條 + one-tap full-screen 中文打車卡 (Taxi Card).
@MainActor
struct UnbiasedConsensusSection: View {
    let resolved: ResolvedPlaceConsensus
    var style: ConsensusCardStyle = .liveCard
    var clientSurface: PlaceTrustFeedbackSurface? = nil

    @ObservedObject private var consensusStore = CanonicalSocialConsensusStore.shared
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.openURL) private var openURL
    @State private var showAllSources = false
    @State private var showTaxiCard = false
    @State private var recentlyRecordedFeedback = false
    @State private var refreshStatus: PlaceReviewRefreshStatus?
    @State private var copiedDishID: String?

    private var liveResolved: ResolvedPlaceConsensus {
        consensusStore.resolvedPlace(bySavvyID: resolved.place.savvyPlaceId) ?? resolved
    }

    private var effectiveSurface: PlaceTrustFeedbackSurface {
        clientSurface ?? (style == .inkNotebook ? .iosSaved : .iosMap)
    }

    private var feedbackChips: [PlaceTrustFeedbackSignal] {
        var chips: [PlaceTrustFeedbackSignal] = [.helpfulConsensus, .suspectedAdShill, .placeClosed]
        if liveResolved.place.isMainlandChina {
            chips.append(contentsOf: [.foreignCardOk, .foreignCardFailed])
        }
        return chips
    }

    private var isChinese: Bool { language.language == .traditionalChinese }
    private var consensus: CanonicalSocialConsensus { liveResolved.consensus }
    private var verifiedSources: [PlaceSocialSource] { liveResolved.verifiedSources }
    private var displaySummaryText: String { consensus.displaySummary(chinese: isChinese) }
    private var displayHighlightsList: [String] { consensus.displayHighlights(chinese: isChinese) }
    private var displayCaveatsList: [String] { consensus.displayCaveats(chinese: isChinese) }
    private var mustOrderDishes: [CanonicalMustOrderDish] { consensus.validMustOrder }
    private var isRefreshingReviews: Bool {
        consensusStore.refreshingPlaceIDs.contains(liveResolved.place.savvyPlaceId)
    }

    private var primaryInk: Color {
        style == .inkNotebook ? SaveInkPalette.ink : Color.primary
    }

    private var secondaryInk: Color {
        style == .inkNotebook ? SaveInkPalette.inkSub : Color.secondary
    }

    private var surfaceFill: Color {
        style == .inkNotebook ? SaveInkPalette.card : Color(.secondarySystemBackground)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader

            if !isChinese && consensus.hasEnglishConsensus {
                englishDistillationNote
            }

            if !displaySummaryText.isEmpty {
                Text(displaySummaryText)
                    .font(.subheadline)
                    .foregroundStyle(primaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !mustOrderDishes.isEmpty {
                mustOrderBlock
            }

            if !displayHighlightsList.isEmpty {
                bulletBlock(
                    title: copy("Real highlights", "真實亮點"),
                    icon: "hand.thumbsup.fill",
                    headerTint: Color(red: 0.10, green: 0.48, blue: 0.30),
                    dotTint: Color(red: 0.14, green: 0.58, blue: 0.36),
                    fill: Color(red: 0.14, green: 0.58, blue: 0.36).opacity(0.08),
                    items: displayHighlightsList,
                    identifier: "savvy.consensus.highlights"
                )
            }

            if !displayCaveatsList.isEmpty {
                bulletBlock(
                    title: copy("Honest watch-outs", "避雷提醒"),
                    icon: "exclamationmark.triangle.fill",
                    headerTint: Color(red: 0.72, green: 0.38, blue: 0.06),
                    dotTint: Color(red: 0.84, green: 0.48, blue: 0.10),
                    fill: Color(red: 0.88, green: 0.54, blue: 0.12).opacity(0.10),
                    items: displayCaveatsList,
                    identifier: "savvy.consensus.caveats"
                )
            }

            if let chinaKit = liveResolved.chinaKit {
                InboundChinaSurvivalStrip(
                    place: liveResolved.place,
                    kit: chinaKit,
                    isChinese: isChinese,
                    style: style,
                    onOpenTaxiCard: { showTaxiCard = true }
                )
            }

            liveRefreshRow

            if !verifiedSources.isEmpty {
                sourcesBlock
            }

            feedbackStrip

            transparencyFooter
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("savvy.consensus.section")
        .onChange(of: resolved.place.savvyPlaceId) { _, _ in
            refreshStatus = nil
            copiedDishID = nil
        }
        .fullScreenCover(isPresented: $showTaxiCard) {
            if let chinaKit = liveResolved.chinaKit {
                ChinaTaxiCardSheet(
                    place: liveResolved.place,
                    kit: chinaKit,
                    isChinese: isChinese,
                    onClose: { showTaxiCard = false }
                )
            }
        }
    }

    @ViewBuilder
    private var cardBackground: some View {
        if style == .inkNotebook {
            SaveInkRoughRoundedRect(cornerRadius: 18, seed: SaveInkSeed.of(liveResolved.place.savvyPlaceId))
                .fill(SaveInkPalette.card)
                .overlay(
                    SaveInkRoughRoundedRect(cornerRadius: 18, seed: SaveInkSeed.of(liveResolved.place.savvyPlaceId))
                        .stroke(SaveInkPalette.ink, lineWidth: 1.8)
                )
        } else {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(surfaceFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        }
    }

    private var sectionHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(copy("What people say", "別人怎麼說"))
                    .font(.headline)
                    .foregroundStyle(primaryInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                zeroAdPill
            }

            HStack(spacing: 6) {
                Text(consensusMetaLine)
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
                if consensus.antiAdBadge.quarantinedCount > 0 {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(secondaryInk)
                    Text(copy(
                        "\(consensus.antiAdBadge.quarantinedCount) promo filtered",
                        "已過濾 \(consensus.antiAdBadge.quarantinedCount) 則業配"
                    ))
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
                }
            }
        }
    }

    private var zeroAdPill: some View {
        let badgeText = isChinese ? consensus.antiAdBadge.labelZh : consensus.antiAdBadge.labelEn
        return HStack(spacing: 4) {
            Image(systemName: "checkmark.shield.fill")
                .font(.caption2.weight(.bold))
            Text(badgeText.isEmpty ? copy("Zero paid ads", "無業配共識") : badgeText)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(Color(red: 0.09, green: 0.44, blue: 0.27))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Color(red: 0.87, green: 0.96, blue: 0.91), in: Capsule())
        .accessibilityIdentifier("savvy.consensus.zeroAdBadge")
    }

    private var consensusMetaLine: String {
        let sourceCount = liveResolved.effectiveSourceCount
        let creatorCount = liveResolved.effectiveCreatorCount
        if isChinese {
            if sourceCount == 0 {
                return "尚無 2025–2026 公開分享 · 可即時查詢"
            }
            if creatorCount > 1 {
                return "無業配共識 · \(sourceCount) 則跨平台分享 · \(creatorCount) 位創作者"
            }
            return "無業配共識 · \(sourceCount) 則跨平台分享"
        } else {
            if sourceCount == 0 {
                return "No cached 2025–2026 posts yet · check live below"
            }
            let postLabel = sourceCount == 1 ? "1 post" : "\(sourceCount) posts"
            if creatorCount > 1 {
                return "Ad-free consensus · \(postLabel) · \(creatorCount) creators"
            }
            return "Ad-free consensus · \(postLabel)"
        }
    }

    private var englishDistillationNote: some View {
        let regionScope: String
        switch liveResolved.place.regionJurisdiction {
        case .tw:
            regionScope = "Taiwan"
        case .cnMainland:
            regionScope = "China"
        case .hkMo:
            regionScope = "Hong Kong & Macau"
        case .global:
            let cityLabel = liveResolved.place.formattedCityName
            regionScope = cityLabel.isEmpty ? "local" : cityLabel
        }
        let prefix = regionScope == "local" ? "local 2025–2026" : "local 2025–2026 \(regionScope)"
        return HStack(alignment: .top, spacing: 6) {
            Image(systemName: "sparkles")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(secondaryInk)
                .padding(.top, 1)
            Text("Distilled from \(prefix) social posts · zero paid ads.")
                .font(.caption2)
                .foregroundStyle(secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("savvy.consensus.englishNote")
    }

    private var mustOrderBlock: some View {
        let isEnglishCity = liveResolved.place.isEnglishSpeakingCity
        let copyHint: String? = isChinese ? nil : (
            liveResolved.place.regionJurisdiction == .global
                ? (isEnglishCity ? "· Tap to copy" : "· Tap to copy local name")
                : "· Tap to copy Chinese"
        )
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label(copy("Point & Order", "必點招牌"), systemImage: "fork.knife")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(primaryInk)
                if let copyHint {
                    Text(copyHint).font(.caption2).foregroundStyle(secondaryInk)
                }
            }

            ConsensusChipFlowLayout(spacing: 7, rowSpacing: 7) {
                ForEach(Array(mustOrderDishes.prefix(8))) { dish in
                    let isCopied = copiedDishID == dish.id
                    Button {
                        UIPasteboard.general.string = dish.copyableMenuName(isEnglishSpeakingCity: isEnglishCity)
                        copiedDishID = dish.id
                    } label: {
                        HStack(spacing: 5) {
                            Text(dish.displayLabel(chinese: isChinese, isEnglishSpeakingCity: isEnglishCity))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(primaryInk)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            if isCopied {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Color(red: 0.09, green: 0.44, blue: 0.27))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(style == .inkNotebook ? SaveInkPalette.paper : Color.primary.opacity(0.055))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    isCopied
                                        ? Color(red: 0.14, green: 0.50, blue: 0.32).opacity(0.45)
                                        : (style == .inkNotebook ? SaveInkPalette.ink.opacity(0.28) : Color.primary.opacity(0.12)),
                                    lineWidth: 0.9
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("savvy.consensus.mustOrder.\(dish.id)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("savvy.consensus.mustOrder")
    }

    private var liveRefreshRow: some View {
        let placeID = liveResolved.place.savvyPlaceId
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                guard !isRefreshingReviews else { return }
                refreshStatus = nil
                Task { refreshStatus = await consensusStore.refreshPlaceReviews(savvyPlaceID: placeID) }
            } label: {
                HStack(spacing: 7) {
                    if isRefreshingReviews {
                        ProgressView().controlSize(.small).tint(primaryInk)
                        Text(copy("Checking 2025–2026 posts…", "正在查 2025–2026 最新評價…"))
                    } else {
                        Image(systemName: "arrow.clockwise").font(.caption.weight(.bold))
                        Text(copy("Fetch 2025–2026 reviews", "即時查 2025–2026 大家怎麼說"))
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(primaryInk)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(style == .inkNotebook ? SaveInkPalette.paper : Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(style == .inkNotebook ? SaveInkPalette.ink.opacity(0.35) : Color.primary.opacity(0.14), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .disabled(isRefreshingReviews)
            .accessibilityIdentifier("savvy.consensus.refreshButton")

            if let status = refreshStatus {
                let presentation = refreshStatusPresentation(for: status)
                Text(presentation.message)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(presentation.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("savvy.consensus.refreshStatus")
            }
        }
    }

    private func refreshStatusPresentation(for status: PlaceReviewRefreshStatus) -> (message: String, color: Color) {
        let green = Color(red: 0.09, green: 0.44, blue: 0.27)
        let amber = Color(red: 0.72, green: 0.38, blue: 0.06)
        switch status {
        case .updated(let added) where added > 0:
            return (copy("Updated · +\(added) new 2025–2026 \(added == 1 ? "review" : "reviews")", "已更新 · 新增 \(added) 則 2025–2026 公開評價"), green)
        case .updated:
            return (copy("Updated with fresh 2025–2026 consensus", "已更新最新 2025–2026 口碑共識"), green)
        case .cached24h:
            return (copy("Already refreshed in the last 24h — up to date", "24 小時內已更新過，目前為最新口碑"), secondaryInk)
        case .noneFound:
            return (copy("No newer 2025–2026 public reviews found yet", "目前尚未找到更新的 2025–2026 公開討論"), secondaryInk)
        case .rateLimited:
            return (copy("Too many live checks right now — try again shortly", "即時查詢太頻繁，請稍後再試"), amber)
        case .failed:
            return (copy("Live review check unavailable — try again later", "暫時無法連線即時查詢，請稍後再試"), amber)
        }
    }

    private func bulletBlock(
        title: String,
        icon: String,
        headerTint: Color,
        dotTint: Color,
        fill: Color,
        items: [String],
        identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(headerTint)

            ForEach(Array(items.prefix(4).enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(dotTint)
                        .frame(width: 5, height: 5)
                        .padding(.top, 6)
                    Text(item)
                        .font(.subheadline)
                        .foregroundStyle(primaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill))
        .accessibilityIdentifier(identifier)
    }

    private var sourcesBlock: some View {
        let visibleSources = showAllSources ? verifiedSources : Array(verifiedSources.prefix(3))
        return VStack(alignment: .leading, spacing: 10) {
            Text(copy("Attributed public sources", "跨平台公開來源"))
                .font(.caption.weight(.bold))
                .foregroundStyle(secondaryInk)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(verifiedSources) { source in
                        if let url = source.externalURL {
                            Button {
                                openURL(url)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: source.platformSymbol)
                                        .font(.caption2.weight(.semibold))
                                    Text(source.attributionHandleLabel)
                                        .font(.caption.weight(.semibold))
                                    Text("· \(source.platformDisplayName)")
                                        .font(.caption2)
                                        .foregroundStyle(secondaryInk)
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(secondaryInk)
                                }
                                .foregroundStyle(primaryInk)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule().fill(Color.primary.opacity(0.06))
                                )
                                .overlay(
                                    Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("savvy.consensus.sourcePill.\(source.linkId)")
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(visibleSources) { source in
                    if let url = source.externalURL {
                        Button {
                            openURL(url)
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(source.attributionHandleLabel)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(primaryInk)
                                        Text(source.platformDisplayName)
                                            .font(.caption2)
                                            .foregroundStyle(secondaryInk)
                                        if source.trustTier == "verified_viral" {
                                            Text(copy("Popular", "熱門討論"))
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    Text(source.evidenceQuote)
                                        .font(.caption)
                                        .foregroundStyle(secondaryInk)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "arrow.up.right.square")
                                    .font(.caption)
                                    .foregroundStyle(secondaryInk)
                                    .padding(.top, 2)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if verifiedSources.count > 3 {
                Button {
                    showAllSources.toggle()
                } label: {
                    Label(
                        showAllSources
                            ? copy("Show fewer sources", "收合部分來源")
                            : copy("Show all \(verifiedSources.count) sources", "查看全部 \(verifiedSources.count) 則來源"),
                        systemImage: showAllSources ? "chevron.up" : "chevron.down"
                    )
                    .font(.caption.weight(.semibold))
                    .frame(minHeight: 36)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
        }
    }

    private var feedbackStrip: some View {
        let placeID = liveResolved.place.savvyPlaceId
        let anySubmitted = recentlyRecordedFeedback
            || feedbackChips.contains { consensusStore.hasSubmittedFeedback(savvyPlaceId: placeID, signal: $0) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(copy("Report reality", "回報實況"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(secondaryInk)
                if anySubmitted {
                    Spacer(minLength: 4)
                    Text(copy("Recorded, thank you ✓", "已記錄，感謝回饋 ✓"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color(red: 0.09, green: 0.44, blue: 0.27))
                        .accessibilityIdentifier("savvy.consensus.feedbackConfirmation")
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(feedbackChips) { signal in
                        let submitted = consensusStore.hasSubmittedFeedback(savvyPlaceId: placeID, signal: signal)
                        Button {
                            guard !submitted else { return }
                            recentlyRecordedFeedback = true
                            Task {
                                await consensusStore.submitFeedback(
                                    savvyPlaceId: placeID,
                                    signal: signal,
                                    surface: effectiveSurface,
                                    socialLinkId: verifiedSources.first?.linkId
                                )
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(signal.chipTitle(chinese: isChinese))
                                    .font(.caption2.weight(.semibold))
                                if submitted {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                            }
                            .foregroundStyle(
                                submitted
                                    ? Color(red: 0.09, green: 0.44, blue: 0.27)
                                    : primaryInk
                            )
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(
                                    submitted
                                        ? Color(red: 0.87, green: 0.96, blue: 0.91)
                                        : Color.primary.opacity(0.055)
                                )
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    submitted
                                        ? Color(red: 0.14, green: 0.50, blue: 0.32).opacity(0.35)
                                        : Color.primary.opacity(0.11),
                                    lineWidth: 0.8
                                )
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(submitted)
                        .accessibilityIdentifier("savvy.consensus.feedback.\(signal.rawValue)")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("savvy.consensus.feedbackStrip")
    }

    private var transparencyFooter: some View {
        Text(copy(
            "Filtered to remove sponsored posts & ads. Facts are attributed to public posts — tap any source to read the original.",
            "已自動排除業配與廣告貼文；僅整理公開來源之客觀重點與提醒，點擊來源可前往原文。"
        ))
        .font(.caption2)
        .foregroundStyle(secondaryInk)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }
}

// MARK: - Wrapping Chip Layout (Point & Order)

private struct ConsensusChipFlowLayout: Layout {
    var spacing: CGFloat = 7
    var rowSpacing: CGFloat = 7

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if currentX > 0 && currentX + spacing + size.width > maxWidth {
                currentY += rowHeight + rowSpacing
                currentX = 0
                rowHeight = 0
            }
            if currentX > 0 {
                currentX += spacing
            }
            currentX += size.width
            rowHeight = max(rowHeight, size.height)
            totalWidth = max(totalWidth, currentX)
        }

        return CGSize(
            width: maxWidth.isFinite ? maxWidth : totalWidth,
            height: currentY + rowHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if currentX > bounds.minX && (currentX - bounds.minX) + spacing + size.width > maxWidth {
                currentY += rowHeight + rowSpacing
                currentX = bounds.minX
                rowHeight = 0
            }
            if currentX > bounds.minX {
                currentX += spacing
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: min(size.width, maxWidth), height: size.height)
            )
            currentX += size.width
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Inbound China Survival Strip ("進大陸安心條")

@MainActor
struct InboundChinaSurvivalStrip: View {
    let place: CanonicalPlaceRecord
    let kit: InboundChinaKit
    let isChinese: Bool
    let style: ConsensusCardStyle
    let onOpenTaxiCard: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "airplane.arrival")
                    .font(.caption.weight(.bold))
                Text(isChinese ? "進大陸安心條" : "Mainland China essentials")
                    .font(.caption.weight(.bold))
                Spacer()
                Text(place.formattedCityName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(Color(red: 0.14, green: 0.34, blue: 0.62))

            VStack(alignment: .leading, spacing: 6) {
                if kit.hasVerifiedMetroExit {
                    Label(
                        (isChinese ? "地鐵出口：" : "Metro: ") + kit.nearestMetroExit,
                        systemImage: "tram.fill"
                    )
                    .font(.caption)
                }

                if !kit.verifiedPayments.isEmpty {
                    let labels = kit.verifiedPayments.map { kit.displayPaymentLabel($0, chinese: isChinese) }
                    Label(
                        (isChinese ? "支付：" : "Pay: ") + labels.joined(separator: " · "),
                        systemImage: "creditcard.fill"
                    )
                    .font(.caption)
                } else {
                    Label(
                        isChinese ? "支付：外卡支援度待現場確認" : "Pay: foreign card support unverified",
                        systemImage: "creditcard"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                if let ordering = kit.displayOrderingMode(chinese: isChinese) {
                    Label(
                        (isChinese ? "點餐：" : "Order: ") + ordering,
                        systemImage: "qrcode"
                    )
                    .font(.caption)
                }

                if let friction = kit.displayBookingFriction(chinese: isChinese) {
                    Label(
                        (isChinese ? "排隊／預約：" : "Booking: ") + friction,
                        systemImage: "clock.badge.checkmark"
                    )
                    .font(.caption)
                }
            }
            .foregroundStyle(style == .inkNotebook ? SaveInkPalette.ink : .primary)

            HStack(spacing: 8) {
                Button(action: onOpenTaxiCard) {
                    Label(
                        isChinese ? "中文打車卡" : "Chinese Taxi Card",
                        systemImage: "car.fill"
                    )
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .foregroundStyle(.white)
                    .background(Color(red: 0.13, green: 0.36, blue: 0.68), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("savvy.china.taxiCardButton")

                if let amapURL = kit.validAmapURL {
                    Button {
                        openURL(amapURL)
                    } label: {
                        Label(isChinese ? "高德" : "Amap", systemImage: "map.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 40)
                            .foregroundStyle(Color(red: 0.13, green: 0.36, blue: 0.68))
                            .background(Color(red: 0.13, green: 0.36, blue: 0.68).opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("savvy.china.amapButton")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(red: 0.13, green: 0.36, blue: 0.68).opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(red: 0.13, green: 0.36, blue: 0.68).opacity(0.22), lineWidth: 1)
        )
        .accessibilityIdentifier("savvy.china.survivalStrip")
    }
}

// MARK: - Full-Screen Driver-Readable 中文打車卡 (Taxi Card)

@MainActor
struct ChinaTaxiCardSheet: View {
    let place: CanonicalPlaceRecord
    let kit: InboundChinaKit
    let isChinese: Bool
    let onClose: () -> Void

    @State private var copiedAddress = false

    private var driverAddressText: String {
        if kit.hasVerifiedTaxiCard {
            return kit.zhTaxiCard
        }
        if let addr = place.address?.trimmingCharacters(in: .whitespacesAndNewlines), !addr.isEmpty {
            return addr
        }
        return place.simplifiedChineseName
    }

    var body: some View {
        ZStack {
            Color(red: 0.99, green: 0.98, blue: 0.94).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Label(isChinese ? "中文打車卡 · 出示給司機看" : "Taxi Card · Show to Driver", systemImage: "car.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(red: 0.13, green: 0.36, blue: 0.68))
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color.black.opacity(0.45))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("savvy.china.taxiCardClose")
                }

                Spacer(minLength: 8)

                VStack(alignment: .leading, spacing: 14) {
                    Text("师傅，您好！请带我去这个地址：")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.black.opacity(0.65))

                    Text(place.simplifiedChineseName)
                        .font(.system(size: 38, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.black)
                        .minimumScaleFactor(0.65)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(driverAddressText)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.88))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)

                    if kit.hasVerifiedMetroExit {
                        HStack(spacing: 8) {
                            Image(systemName: "tram.fill")
                            Text("附近地铁：\(kit.nearestMetroExit)")
                        }
                        .font(.headline)
                        .foregroundStyle(Color(red: 0.13, green: 0.36, blue: 0.68))
                        .padding(.top, 6)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.14), lineWidth: 2)
                )

                Spacer(minLength: 8)

                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = "\(place.simplifiedChineseName) \(driverAddressText)"
                        copiedAddress = true
                    } label: {
                        Label(
                            copiedAddress
                                ? (isChinese ? "已複製中文地址" : "Address copied")
                                : (isChinese ? "複製中文地址" : "Copy Chinese address"),
                            systemImage: copiedAddress ? "checkmark" : "doc.on.doc"
                        )
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(.white)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button(action: onClose) {
                        Text(isChinese ? "關閉" : "Done")
                            .font(.body.weight(.semibold))
                            .padding(.horizontal, 22)
                            .frame(minHeight: 52)
                            .foregroundStyle(Color.black)
                            .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("savvy.china.taxiCardSheet")
    }
}
