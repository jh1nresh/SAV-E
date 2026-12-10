import SwiftUI

struct SaveSearchResultsComponent: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let response: SaveSearchResponse
    var onSelectResult: (SaveSearchResult) -> Void = { _ in }
    var onSelectFollowUpChoice: (SaveSearchFollowUpChoice) -> Void = { _ in }
    var onSearchNearby: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let assistantMessage = response.assistantMessage?.trimmingCharacters(in: .whitespacesAndNewlines),
               !assistantMessage.isEmpty {
                SaveSearchAssistantMessage(text: assistantMessage)
            }

            if !response.followUpChoices.isEmpty {
                SaveSearchFollowUpChoiceGrid(
                    choices: response.followUpChoices,
                    onSelect: onSelectFollowUpChoice
                )
            }

            if hasAssistantAnswer {
                ForEach(primaryAnswerSections) { section in
                    sectionView(section)
                }
                ForEach(contextSections) { section in
                    sectionView(section, isVisuallySecondary: true)
                }
            } else {
                ForEach(renderedSections) { section in
                    sectionView(section)
                }
            }
        }
    }

    private var renderedSections: [SaveSearchSection] {
        ([response.fromYourSave] + response.additionalSections + [response.newRecommendations])
            .filter { !$0.results.isEmpty || $0.emptyMessage != nil || $0.showsNearbySearchAction }
    }

    private var primaryAnswerSections: [SaveSearchSection] {
        response.primaryAnswerDisplaySections
    }

    private var contextSections: [SaveSearchSection] {
        response.contextDisplaySections
    }

    private var hasAssistantAnswer: Bool {
        response.assistantMessage?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    @ViewBuilder
    private func sectionView(_ section: SaveSearchSection, isVisuallySecondary: Bool = false) -> some View {
        let label = sectionLabel(for: section)
        let isPublicSection = section.id.contains("public") ||
            section.id.contains("recommendation") ||
            section.label == "PUBLIC DISCOVERY"
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.saveInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(isPublicSection ? SaveAtlasPalette.kraft.opacity(0.5) : SaveAtlasPalette.mint.opacity(0.72))
                    .overlay(Capsule().stroke(SaveAtlasPalette.line, lineWidth: 1))
                    .clipShape(Capsule())

                Spacer(minLength: 0)

                Text("\(section.results.count)")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.saveInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(SaveAtlasPalette.kraft.opacity(0.58))
                    .overlay(Capsule().stroke(SaveAtlasPalette.line, lineWidth: 1))
                    .clipShape(Capsule())
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(section.title)
                    .font(.headline.weight(.bold))
                    .foregroundColor(.saveInk)
                Text(section.subtitle)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.saveMutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if section.results.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    Text(section.emptyMessage ?? languageSettings.localized(
                        english: "No results yet.",
                        traditionalChinese: "目前沒有結果。",
                        simplifiedChinese: "目前还没有结果。",
                        japanese: "まだ結果がありません。",
                        korean: "아직 결과가 없어요."
                    ))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.saveCocoa)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if section.showsNearbySearchAction {
                        Button(action: onSearchNearby) {
                            Label(
                                languageSettings.localized(
                                    english: "Search nearby unsaved candidates",
                                    traditionalChinese: "搜尋附近未保存地點",
                                    simplifiedChinese: "搜索附近未保存地点",
                                    japanese: "周辺の未保存スポットを検索",
                                    korean: "주변 미저장 장소 검색"
                                ),
                                systemImage: "location.magnifyingglass"
                            )
                                .saveSearchActionPill(isPrimary: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .background(SaveAtlasPalette.paper.opacity(0.50))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(SaveAtlasPalette.line, lineWidth: 1.2)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 8) {
                    ForEach(section.results) { result in
                        SaveSearchResultNotebookRow(result: result, onSelectResult: onSelectResult)
                    }
                }
            }
        }
        .padding(14)
        .background(SaveAtlasPalette.paper.opacity(isVisuallySecondary ? 0.54 : 0.72))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    SaveAtlasPalette.line.opacity(isVisuallySecondary ? 0.78 : 1),
                    lineWidth: isVisuallySecondary ? 1.4 : 2
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func sectionLabel(for section: SaveSearchSection) -> String {
        if let label = section.label {
            switch label {
            case "FROM YOUR Savvy":
                return languageSettings.localized(
                    english: label,
                    traditionalChinese: "來自你的 Savvy",
                    simplifiedChinese: "来自你的 Savvy",
                    japanese: "あなたの Savvy から",
                    korean: "내 Savvy에서"
                )
            case "PUBLIC DISCOVERY":
                return languageSettings.localized(
                    english: label,
                    traditionalChinese: "公開探索",
                    simplifiedChinese: "公开探索",
                    japanese: "公開スポット",
                    korean: "공개 탐색"
                )
            case "REVIEW CANDIDATES":
                return languageSettings.localized(
                    english: label,
                    traditionalChinese: "待確認",
                    simplifiedChinese: "待确认",
                    japanese: "確認待ち",
                    korean: "확인 대기"
                )
            case "SAVED, FAR":
                return languageSettings.localized(
                    english: label,
                    traditionalChinese: "已保存但較遠",
                    simplifiedChinese: "已保存但较远",
                    japanese: "保存済み・少し遠め",
                    korean: "저장됨 · 멀리 있음"
                )
            default:
                return label
            }
        }

        if section.id.hasPrefix("from-your-save") {
            return languageSettings.localized(
                english: "FROM YOUR Savvy",
                traditionalChinese: "來自你的 Savvy",
                simplifiedChinese: "来自你的 Savvy",
                japanese: "あなたの Savvy から",
                korean: "내 Savvy에서"
            )
        }
        return languageSettings.localized(
            english: "PUBLIC DISCOVERY",
            traditionalChinese: "公開探索",
            simplifiedChinese: "公开探索",
            japanese: "公開スポット",
            korean: "공개 탐색"
        )
    }
}

struct SaveSearchFollowUpChoiceGrid: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    var title: String? = nil
    let choices: [SaveSearchFollowUpChoice]
    var onSelect: (SaveSearchFollowUpChoice) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: "square.grid.2x2")
                    .font(.caption.weight(.bold))
                Text((title ?? languageSettings.localized(
                    english: "Narrow with one tap",
                    traditionalChinese: "點一下繼續縮小",
                    simplifiedChinese: "点一下继续筛选",
                    japanese: "タップで絞り込む",
                    korean: "한 번에 좁히기"
                )).uppercased())
                    .font(SaveAtlasType.display(11))
                    .tracking(1.0)
                Spacer(minLength: 0)
            }
            .foregroundColor(SaveAtlasPalette.muted)

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(choices) { choice in
                    Button {
                        onSelect(choice)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: choice.systemImage)
                                .font(.caption.weight(.bold))
                                .frame(width: 18, height: 18)
                            Text(choice.label)
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.76)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .foregroundColor(SaveAtlasPalette.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        // Spec P2: kraft chips on an Atlas paper panel replace
                        // the honey-yellow notebook chips.
                        .background(SaveAtlasPalette.kraft.opacity(0.55))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(SaveAtlasPalette.line.opacity(0.62), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.label)
                }
            }
        }
        .padding(12)
        .background(SaveAtlasPalette.paper)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(SaveAtlasPalette.line.opacity(0.4), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct SaveSearchAssistantMessage: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles")
                .font(.subheadline.weight(.bold))
                .foregroundColor(.saveInk)
                .frame(width: 34, height: 34)
                .background(SaveAtlasPalette.kraft.opacity(0.8))
                .clipShape(Circle())
                .overlay(Circle().stroke(SaveAtlasPalette.line, lineWidth: 1.1))

            VStack(alignment: .leading, spacing: 4) {
                Text(languageSettings.localized(
                    english: "Savvy answer",
                    traditionalChinese: "Savvy 回答",
                    simplifiedChinese: "Savvy 回答",
                    japanese: "Savvy の回答",
                    korean: "Savvy 답변"
                ))
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.saveCocoa)
                    .textCase(.uppercase)

                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.saveInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(SaveAtlasPalette.paper.opacity(0.72))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(SaveAtlasPalette.line.opacity(0.9), lineWidth: 1.2)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct SaveSearchResultNotebookRow: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let result: SaveSearchResult
    var onSelectResult: (SaveSearchResult) -> Void

    @State private var rowWidth: CGFloat = GooglePlacesPhotoSourceMarkMetrics.typicalContainerWidth

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button {
                onSelectResult(result)
            } label: {
                VStack(alignment: .leading, spacing: GooglePlacesPhotoSourceMarkMetrics.gapAbove) {
                    HStack(alignment: .top, spacing: 10) {
                        resultThumbnail

                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.saveInk)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(result.subtitle)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.saveMutedText)
                                .lineLimit(2)
                        }

                        Spacer(minLength: 0)
                        Image(systemName: canOpenDetails ? "chevron.right" : "circle.dotted")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.saveCocoa.opacity(0.8))
                    }

                    if showsGooglePhoto {
                        GooglePlacesPhotoSourceMark(style: .footer)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(!canOpenDetails)
            .accessibilityLabel(drawerRowAccessibilityLabel)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    SaveSearchStateChip(text: result.objectType.displayName(language: languageSettings.language), fill: typeFill)
                    SaveSearchStateChip(text: result.userState.displayName(language: languageSettings.language), fill: result.userState == .unsaved ? SaveAtlasPalette.paper : SaveAtlasPalette.mint)
                    if let category = result.category {
                        SaveSearchStateChip(text: category.displayName(language: languageSettings.language), fill: SaveAtlasPalette.paper)
                    }
                }

                if hasPlaceMetadata {
                    HStack(spacing: 6) {
                        if let ratingLabel {
                            SaveSearchStateChip(text: ratingLabel, fill: SaveAtlasPalette.honey)
                        }
                        if let reviewsLabel {
                            SaveSearchStateChip(text: reviewsLabel, fill: SaveAtlasPalette.paper)
                        }
                        if let distanceLabel = result.distanceLabel {
                            SaveSearchStateChip(text: distanceLabel, fill: SaveAtlasPalette.kraft)
                        }
                    }
                }
            }

            if let compactReason {
                Label(compactReason, systemImage: compactReasonIcon)
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.saveCocoa)
                    .lineLimit(1)
            }
        }
        .readingGooglePhotoContainerWidth($rowWidth)
        .padding(12)
        .background(SaveAtlasPalette.canvas.opacity(0.9))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SaveAtlasPalette.line.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var resultPhotoURL: URL? {
        result.businessPhotoURLStrings.first.flatMap(URL.init(string:))
    }

    private var showsGooglePhoto: Bool {
        GooglePlacesPhotoSourceMarkMetrics.displaysGooglePhoto(
            resultPhotoURL,
            availableWidth: rowWidth,
            dynamicType: dynamicTypeSize
        )
    }

    private var drawerRowAccessibilityLabel: String {
        if showsGooglePhoto {
            return "\(result.title), \(GooglePlacesPhotoSourceMarkMetrics.voiceOverLabel(language: languageSettings.language))"
        }
        return result.title
    }

    @ViewBuilder
    private var resultThumbnail: some View {
        if result.objectType == .mapVisibleUnsavedPlace,
           let url = resultPhotoURL,
           !GooglePlacesPhotoURL.isGooglePlacesPhotoURL(url) || showsGooglePhoto {
            CachedAsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    fallbackIcon
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(SaveAtlasPalette.line, lineWidth: 1)
            )
        } else {
            fallbackIcon
        }
    }

    private var fallbackIcon: some View {
        Image(systemName: iconName)
            .font(.subheadline.weight(.bold))
            .foregroundColor(.saveInk)
            .frame(width: 36, height: 36)
            .background(iconFill)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(SaveAtlasPalette.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var compactReason: String? {
        if let placeMetadataSummary {
            return placeMetadataSummary
        }
        if result.objectType == .pendingCandidate {
            return languageSettings.localized(
                english: "Review before saving",
                traditionalChinese: "保存前請先確認",
                simplifiedChinese: "保存前请先确认",
                japanese: "保存前に確認してください",
                korean: "저장 전에 확인하세요"
            )
        }
        if result.objectType == .sourceOnlyClue {
            if result.sourcePlatform == .xiaohongshu {
                return languageSettings.localized(
                    english: "Needs caption, screenshot, or map link",
                    traditionalChinese: "需要 caption、截圖或地圖連結",
                    simplifiedChinese: "需要文案、截图或地图链接",
                    japanese: "キャプション・スクショ・地図リンクが必要です",
                    korean: "캡션, 스크린샷 또는 지도 링크가 필요해요"
                )
            }
            return languageSettings.localized(
                english: "Needs exact place",
                traditionalChinese: "需要精確地點",
                simplifiedChinese: "需要精确地点",
                japanese: "正確な場所が必要です",
                korean: "정확한 장소가 필요해요"
            )
        }
        if result.objectType == .mapVisibleUnsavedPlace {
            return languageSettings.localized(
                english: "Public result, not saved yet",
                traditionalChinese: "公開結果，尚未保存",
                simplifiedChinese: "公开结果，尚未保存",
                japanese: "公開結果・未保存",
                korean: "공개 결과 · 아직 저장되지 않음"
            )
        }
        return nil
    }

    private var hasPlaceMetadata: Bool {
        ratingLabel != nil || reviewsLabel != nil || result.distanceLabel != nil
    }

    private var ratingLabel: String? {
        result.rating.map { String(format: "★ %.1f", $0) }
    }

    private var reviewsLabel: String? {
        guard let reviewCount = result.reviewCount else { return nil }
        let compactCount = reviewCount >= 1_000
            ? String(format: "%.1fk", Double(reviewCount) / 1_000)
            : "\(reviewCount)"
        return languageSettings.localized(
            english: "\(compactCount) reviews",
            traditionalChinese: "\(compactCount) 則評論",
            simplifiedChinese: "\(compactCount) 条评论",
            japanese: "\(compactCount) 件の口コミ",
            korean: "리뷰 \(compactCount)개"
        )
    }

    private var placeMetadataSummary: String? {
        let parts = [ratingLabel, reviewsLabel].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var compactReasonIcon: String {
        switch result.objectType {
        case .pendingCandidate: return "checklist.unchecked"
        case .sourceOnlyClue: return "sparkle.magnifyingglass"
        case .mapVisibleUnsavedPlace, .newRecommendation: return "location.magnifyingglass"
        default: return "location"
        }
    }

    private var canOpenDetails: Bool {
        result.objectType == .savedPlace ||
            result.objectType == .triedMemory ||
            result.objectType == .pendingCandidate ||
            result.objectType == .sourceOnlyClue ||
            result.objectType == .mapVisibleUnsavedPlace
    }

    private var iconName: String {
        switch result.objectType {
        case .savedPlace: return "map.fill"
        case .pendingCandidate: return "checklist.unchecked"
        case .sourceOnlyClue: return "link"
        case .triedMemory: return "checkmark.seal.fill"
        case .review: return "text.bubble.fill"
        case .tripStop: return "route.fill"
        case .mapVisibleUnsavedPlace: return "mappin.and.ellipse"
        case .newRecommendation: return "sparkle.magnifyingglass"
        }
    }

    private var iconFill: Color {
        switch result.objectType {
        case .savedPlace, .triedMemory: return SaveAtlasPalette.mint
        case .pendingCandidate, .sourceOnlyClue: return SaveAtlasPalette.kraft
        case .review: return SaveAtlasPalette.kraft
        case .mapVisibleUnsavedPlace: return SaveAtlasPalette.paper
        case .tripStop: return SaveAtlasPalette.paper
        case .newRecommendation: return SaveAtlasPalette.paper
        }
    }

    private var typeFill: Color {
        switch result.objectType {
        case .savedPlace, .triedMemory: return SaveAtlasPalette.mint
        case .pendingCandidate, .sourceOnlyClue: return SaveAtlasPalette.kraft
        case .mapVisibleUnsavedPlace, .newRecommendation: return SaveAtlasPalette.paper
        case .review: return SaveAtlasPalette.kraft
        case .tripStop: return SaveAtlasPalette.paper
        }
    }
}

private struct SaveSearchStateChip: View {
    let text: String
    let fill: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundColor(.saveInk)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(fill.opacity(0.82))
            .overlay(Capsule().stroke(SaveAtlasPalette.line, lineWidth: 1.1))
            .clipShape(Capsule())
    }
}

private extension View {
    func saveSearchActionPill(isPrimary: Bool) -> some View {
        font(.caption2.weight(.bold))
            .foregroundColor(.saveInk)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(isPrimary ? SaveAtlasPalette.kraft.opacity(0.75) : SaveAtlasPalette.paper)
            .overlay(Capsule().stroke(SaveAtlasPalette.line, lineWidth: 1.1))
            .clipShape(Capsule())
    }
}
