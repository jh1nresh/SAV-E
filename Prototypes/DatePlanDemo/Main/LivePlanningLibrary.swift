#if SAVVY_MAIN_APP
#if canImport(Darwin)
import Darwin
#endif
import MapKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum LiveCityFilter: String, CaseIterable, Identifiable, Equatable {
    case all
    case taipei
    case shanghai
    case beijing

    var id: String { rawValue }

    func displayName(language: AppLanguage) -> String {
        switch (self, language) {
        case (.all, .english): "All cities"
        case (.all, .traditionalChinese): "全部城市"
        case (.taipei, .english): "Taipei"
        case (.taipei, .traditionalChinese): "台北"
        case (.shanghai, .english): "Shanghai"
        case (.shanghai, .traditionalChinese): "上海"
        case (.beijing, .english): "Beijing"
        case (.beijing, .traditionalChinese): "北京"
        }
    }

    func pillTitle(language: AppLanguage) -> String {
        switch (self, language) {
        case (.all, .english): "City"
        case (.all, .traditionalChinese): "城市"
        default: displayName(language: language)
        }
    }

    var defaultRegion: MKCoordinateRegion? {
        switch self {
        case .all:
            nil
        case .taipei:
            MKCoordinateRegion(center: .init(latitude: 25.04, longitude: 121.54),
                               span: .init(latitudeDelta: 0.07, longitudeDelta: 0.07))
        case .shanghai:
            MKCoordinateRegion(center: .init(latitude: 31.2304, longitude: 121.4737),
                               span: .init(latitudeDelta: 0.08, longitudeDelta: 0.08))
        case .beijing:
            MKCoordinateRegion(center: .init(latitude: 39.9042, longitude: 116.4074),
                               span: .init(latitudeDelta: 0.09, longitudeDelta: 0.09))
        }
    }

    func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
        guard CLLocationCoordinate2DIsValid(coordinate),
              coordinate.latitude.isFinite, coordinate.longitude.isFinite,
              !(abs(coordinate.latitude) < 0.0001 && abs(coordinate.longitude) < 0.0001) else { return false }
        switch self {
        case .all:
            return true
        case .taipei:
            return (24.82...25.32).contains(coordinate.latitude)
                && (121.30...121.85).contains(coordinate.longitude)
        case .shanghai:
            return (30.68...31.88).contains(coordinate.latitude)
                && (120.85...122.15).contains(coordinate.longitude)
        case .beijing:
            return (39.42...41.08).contains(coordinate.latitude)
                && (115.40...117.52).contains(coordinate.longitude)
        }
    }

    static func detect(address: String, coordinate: CLLocationCoordinate2D?) -> LiveCityFilter? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let normalized = trimmed.replacingOccurrences(of: "臺", with: "台")
            let lower = normalized.lowercased()
            if normalized.contains("上海") || lower.contains("shanghai") {
                return .shanghai
            }
            if normalized.contains("北京") || lower.contains("beijing") || lower.contains("peking") {
                return .beijing
            }
            if normalized.contains("台北") || normalized.contains("新北") || normalized.contains("基隆")
                || lower.contains("taipei") || lower.contains("keelung") {
                return .taipei
            }
            if let resolved = SaveAddressLocality.resolve(trimmed) {
                if resolved.metroKey == "taipei" || resolved.cityID.hasPrefix("taipei")
                    || resolved.cityID.hasPrefix("new taipei") {
                    return .taipei
                }
                if resolved.cityID.hasPrefix("shanghai") || resolved.label.contains("上海") {
                    return .shanghai
                }
                if resolved.cityID.hasPrefix("beijing") || resolved.label.contains("北京") {
                    return .beijing
                }
            }
        }
        if let coordinate {
            for candidate in [LiveCityFilter.taipei, .shanghai, .beijing] where candidate.contains(coordinate) {
                return candidate
            }
        }
        return nil
    }

    func matches(address: String, coordinate: CLLocationCoordinate2D?) -> Bool {
        if self == .all { return true }
        return Self.detect(address: address, coordinate: coordinate) == self
    }

    func matches(place: Place) -> Bool {
        let coord: CLLocationCoordinate2D? = place.hasValidCoordinate ? place.coordinate : nil
        return matches(address: place.address, coordinate: coord)
    }
}

/// Crisp monochrome Edits-inspired design tokens for the active Phone Preview shell.
enum EditsPalette {
    static let canvas = Color.white
    static let card = Color(hex: "F5F5F7")
    static let tile = Color(hex: "F3F3F6")
    static let searchField = Color(hex: "F2F2F5")
    static let activePill = Color(hex: "EBEBEF")
    static let ink = Color(hex: "111111")
    static let muted = Color(hex: "66666B")
    static let hairline = Color.black.opacity(0.06)
}

@MainActor
struct LivePlanningLibraryView: View {
    let places: [Place]
    let isLoading: Bool
    let onOpen: (Place) -> Void
    let onCapture: () -> Void
    let reviewCandidates: [PlaceReviewCandidate]
    let reviewBatchIDs: [UUID]?
    let onOpenReview: (UUID) -> Void
    let onClearReviewBatch: () -> Void
    let sharedQuery: Binding<String>?
    let category: PlaceCategory?
    let city: LiveCityFilter
    let status: PlaceStatus?
    let onSelectCategory: ((PlaceCategory?) -> Void)?
    let onSelectStatus: ((PlaceStatus?) -> Void)?
    let onClearCity: (() -> Void)?
    let onClearFilters: (() -> Void)?
    let reviewOnly: Bool
    let isActive: Bool
    let isSearchBarVisible: Bool
    let onDismissSearch: (() -> Void)?
    let bulkActions: LiveReviewBulkActions?
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.liveReviewBulkActions) private var environmentBulkActions
    @State private var query = ""
    @State private var pendingBulkConfirmation: LiveReviewBulkConfirmation?
    @State private var activeBulkOperation: LiveReviewBulkOperationKind?
    @State private var bulkOperationTask: Task<Void, Never>?
    @State private var bulkStatusNotice: String?
    @FocusState private var searchFocused: Bool

    init(places: [Place], isLoading: Bool, onOpen: @escaping (Place) -> Void,
         onCapture: @escaping () -> Void, reviewCandidates: [PlaceReviewCandidate] = [],
         reviewBatchIDs: [UUID]? = nil, onOpenReview: @escaping (UUID) -> Void = { _ in },
         onClearReviewBatch: @escaping () -> Void = {}, sharedQuery: Binding<String>? = nil,
         reviewOnly: Bool = false, isActive: Bool = true, isSearchBarVisible: Bool = true,
         onDismissSearch: (() -> Void)? = nil, category: PlaceCategory? = nil,
         city: LiveCityFilter = .all, status: PlaceStatus? = nil,
         onSelectCategory: ((PlaceCategory?) -> Void)? = nil,
         onSelectStatus: ((PlaceStatus?) -> Void)? = nil,
         onClearCity: (() -> Void)? = nil,
         onClearFilters: (() -> Void)? = nil,
         bulkActions: LiveReviewBulkActions? = nil) {
        self.places = places
        self.isLoading = isLoading
        self.onOpen = onOpen
        self.onCapture = onCapture
        self.reviewCandidates = reviewCandidates
        self.reviewBatchIDs = reviewBatchIDs
        self.onOpenReview = onOpenReview
        self.onClearReviewBatch = onClearReviewBatch
        self.sharedQuery = sharedQuery
        self.category = category
        self.city = city
        self.status = status
        self.onSelectCategory = onSelectCategory
        self.onSelectStatus = onSelectStatus
        self.onClearCity = onClearCity
        self.onClearFilters = onClearFilters
        self.reviewOnly = reviewOnly
        self.isActive = isActive
        self.isSearchBarVisible = isSearchBarVisible
        self.onDismissSearch = onDismissSearch
        self.bulkActions = bulkActions
    }

    private var resolvedBulkActions: LiveReviewBulkActions? { bulkActions ?? environmentBulkActions }

    private var activeQueryBinding: Binding<String> { sharedQuery ?? $query }
    private var searchText: String { activeQueryBinding.wrappedValue }
    private var hasActiveFilters: Bool { city != .all || category != nil || status != nil }
    private var showsSearchField: Bool { reviewOnly || isSearchBarVisible || !searchText.isEmpty }

    private func clearSearch() {
        activeQueryBinding.wrappedValue = ""
        searchFocused = false
        onDismissSearch?()
    }

    private var review: LiveLibraryReviewProjection {
        LiveLibraryReviewProjection(candidates: reviewCandidates, batchIDs: reviewBatchIDs, query: searchText)
    }

    var body: some View {
        let collection = LiveLibraryCollection(places: places, query: searchText, regionID: nil,
                                               category: category, city: city, status: status)
        let pending = review
        VStack(spacing: 12) {
            if showsSearchField {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(EditsPalette.muted)
                        .accessibilityHidden(true)
                    TextField(
                        reviewOnly
                            ? copy("Search name or address", "搜尋名稱或地址")
                            : copy("Search saved places, city, or food…", "搜尋已收藏地點、城市或食物…"),
                        text: activeQueryBinding,
                        prompt: Text(reviewOnly
                                     ? copy("Search name or address", "搜尋名稱或地址")
                                     : copy("Search saved places, city, or food…", "搜尋已收藏地點、城市或食物…"))
                            .foregroundColor(EditsPalette.muted)
                    )
                    .font(.system(size: 14))
                    .foregroundStyle(EditsPalette.ink)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .accessibilityIdentifier("live.library.search")
                    .savvyInputFeedback()
                    if !searchText.isEmpty || onDismissSearch != nil {
                        Button(action: clearSearch) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(EditsPalette.muted)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(copy("Close search", "關閉搜尋"))
                    }
                }
                .padding(.leading, 14).padding(.trailing, 2).frame(height: 44)
                .background(EditsPalette.searchField, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, reviewOnly ? 0 : 16)
            }

            if !reviewOnly, (onSelectCategory != nil || onSelectStatus != nil) {
                savedCategoryTileRow
            }

            if reviewOnly {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if reviewBatchIDs == nil {
                            Text(copy("To review", "待確認"))
                                .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                            Text(copy("Check these clues before adding them to Saved.", "確認這些線索後，才會加入收藏。"))
                                .font(.subheadline).foregroundStyle(EditsPalette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        reviewSection(pending)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
            } else {
                if isLoading {
                    ProgressView(copy("Loading saved places…", "載入收藏…"))
                        .font(.subheadline).padding(.vertical, 16)
                        .frame(maxWidth: .infinity)
                }
                if collection.matches.isEmpty && !isLoading {
                    emptyState.padding(.horizontal, 16)
                    Spacer(minLength: 0)
                } else {
                    editsPhotoGrid(collection)
                }
            }

            if sharedQuery == nil {
                Button(action: onCapture) {
                    Label(dynamicTypeSize.isAccessibilitySize ? copy("Add", "新增") : copy("Add from a post or screenshot", "從貼文或截圖新增"),
                          systemImage: "plus")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 48)
                        .padding(.horizontal, 16)
                        .foregroundStyle(.white).background(EditsPalette.ink, in: Capsule())
                }
                .savvyPressFeedback(prominent: true)
                .accessibilityLabel(copy("Add from a post or screenshot", "從貼文或截圖新增"))
                .accessibilityIdentifier("live.library.add")
            }
        }
        .foregroundStyle(EditsPalette.ink)
        .onChange(of: isActive) { _, active in
            if !active { searchFocused = false }
        }
        .onChange(of: isSearchBarVisible) { _, visible in
            if visible && isActive { searchFocused = true }
            else if !visible { searchFocused = false }
        }
        .onDisappear {
            bulkOperationTask?.cancel()
            bulkOperationTask = nil
            activeBulkOperation = nil
        }
        .confirmationDialog(
            bulkDialogTitle,
            isPresented: Binding(
                get: { pendingBulkConfirmation != nil },
                set: { if !$0 { pendingBulkConfirmation = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let confirmation = pendingBulkConfirmation {
                switch confirmation {
                case .saveReady(let candidates):
                    Button(
                        candidates.count == 1
                            ? copy("Save 1 place", "加入 1 個地點")
                            : copy("Save \(candidates.count) places", "加入 \(candidates.count) 個地點")
                    ) {
                        pendingBulkConfirmation = nil
                        runBulkSaveReady(candidates)
                    }
                    .accessibilityIdentifier("live.review.bulk.confirmSaveReady")
                case .clearAll(let candidates):
                    Button(
                        copy("Clear all (\(candidates.count))", "全部移除 (\(candidates.count))"),
                        role: .destructive
                    ) {
                        pendingBulkConfirmation = nil
                        runBulkClearAll(candidates)
                    }
                    .accessibilityIdentifier("live.review.bulk.confirmClearAll")
                }
            }
            Button(copy("Cancel", "取消"), role: .cancel) {
                pendingBulkConfirmation = nil
            }
        } message: {
            Text(bulkDialogMessage)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.library")
    }

    private func editsPhotoGrid(_ collection: LiveLibraryCollection) -> some View {
        let columns = dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(collection.matches) { entry in
                    editsPhotoCard(entry)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private func editsPhotoCard(_ entry: LiveLibraryCollection.Entry) -> some View {
        let title = entry.place.name.isEmpty ? copy("Untitled saved place", "未命名收藏") : entry.place.name
        let isVisited = entry.place.status == .visited
        let coverSource = LiveSavedPlaceCoverSource.resolve(entry.place)
        let sourceImageLabel: String? = if coverSource.isPostPreview {
            copy("Original post preview", "原文預覽圖片")
        } else if coverSource.isSavedSource {
            copy("Saved source image", "收藏來源圖片")
        } else {
            nil
        }
        let accessibilitySummary = [
            title,
            entry.location.isEmpty ? nil : entry.location,
            sourceImageLabel,
            isVisited ? copy("Visited", "去過") : copy("Want to go", "想去"),
        ].compactMap { $0 }.joined(separator: language.language == .traditionalChinese ? "，" : ", ")
        return Button { onOpen(entry.place) } label: {
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay {
                    LiveSavedPlaceCover(place: entry.place)
                        .clipped()
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.18), .black.opacity(0.68)],
                        startPoint: .center, endPoint: .bottom
                    )
                }
                .overlay(alignment: .topLeading) {
                    if let sourceImageLabel {
                        Label(sourceImageLabel, systemImage: "link")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.56), in: Capsule())
                            .padding(.leading, 8)
                            .padding(.top, 8)
                            .padding(.trailing, 40)
                            .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: isVisited ? "checkmark.circle.fill" : "bookmark.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(.black.opacity(0.42), in: Circle())
                        .padding(8)
                        .accessibilityHidden(true)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                            .multilineTextAlignment(.leading)
                        if !entry.location.isEmpty {
                            Text(entry.location)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.84))
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityLabel(accessibilitySummary)
        .accessibilityIdentifier("live.library.place.\(entry.id.uuidString)")
    }

    private func reviewSection(_ projection: LiveLibraryReviewProjection) -> some View {
        return VStack(alignment: .leading, spacing: 10) {
            if reviewBatchIDs != nil {
                Text(copy("To review", "待確認"))
                    .font(.system(.headline, design: .rounded)).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("live.library.review.heading")
                VStack(alignment: .leading, spacing: 4) {
                    Label(copy("This capture · review before saving", "本次線索 · 確認後才會收藏"), systemImage: "magnifyingglass")
                        .font(.system(.subheadline, design: .rounded)).foregroundStyle(EditsPalette.muted)
                    Button(copy("Show all to review", "顯示全部待確認")) {
                        onClearReviewBatch()
                    }
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .frame(minHeight: 44).foregroundStyle(EditsPalette.ink)
                        .accessibilityIdentifier("live.library.review.showAll")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("live.library.review.batch")
            }
            if let bulkStatusNotice, !bulkStatusNotice.isEmpty {
                Text(bulkStatusNotice)
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(EditsPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityIdentifier("live.review.bulk.status")
            }
            if projection.matches.isEmpty {
                Text(isLoading ? copy("Loading clues…", "載入線索…") : reviewEmptyCopy(projection.emptyState))
                    .font(.system(.subheadline, design: .rounded)).foregroundStyle(EditsPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("live.library.review.empty")
                if projection.emptyState == .noSearchMatches {
                    Button(copy("Clear search", "清除搜尋"), action: clearSearch)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .frame(minHeight: 44).foregroundStyle(EditsPalette.ink)
                        .accessibilityIdentifier("live.library.review.clearSearch")
                }
            } else {
                if reviewOnly, resolvedBulkActions != nil {
                    reviewBulkActionBar(matches: projection.matches)
                }
                if projection.matches.contains(where: \.isUnplacedInbox) {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityIdentifier("saves.unplaced")
                }
                ForEach(projection.matches) { candidate in
                    let id = candidate.id
                    Button { onOpenReview(id) } label: { LiveLibraryReviewRow(candidate: candidate) }
                        .savvyPressFeedback()
                        .disabled(activeBulkOperation != nil)
                        .accessibilityHint(copy("Open this clue to check it before saving", "打開線索，確認後才會收藏"))
                        .accessibilityIdentifier(
                            candidate.isUnplacedInbox
                                ? "saves.unplaced.row.\(id.uuidString)"
                                : "live.library.review.\(id.uuidString)"
                        )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.library.review")
    }

    @ViewBuilder
    private func reviewBulkActionBar(matches: [PlaceReviewCandidate]) -> some View {
        let ready = LiveReviewBulkActionPolicy.readyToSave(in: matches)
        let clearable = LiveReviewBulkActionPolicy.clearable(in: matches)
        let isBusy = activeBulkOperation != nil
        if !clearable.isEmpty {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                if !ready.isEmpty {
                    Button {
                        SaveHaptics.tap()
                        bulkStatusNotice = nil
                        pendingBulkConfirmation = .saveReady(ready)
                    } label: {
                        HStack(spacing: 6) {
                            if activeBulkOperation == .saveReady {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(.white)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .accessibilityHidden(true)
                            }
                            Text(copy("Save ready (\(ready.count))", "全部加入收藏 (\(ready.count))"))
                                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                .lineLimit(1)
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil)
                        .background(EditsPalette.ink, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback(prominent: true)
                    .disabled(isBusy)
                    .opacity(isBusy && activeBulkOperation != .saveReady ? 0.45 : 1)
                    .accessibilityIdentifier("live.review.bulk.saveReady")
                }

                Button {
                    SaveHaptics.tap()
                    bulkStatusNotice = nil
                    pendingBulkConfirmation = .clearAll(clearable)
                } label: {
                    HStack(spacing: 6) {
                        if activeBulkOperation == .clearAll {
                            ProgressView()
                                .controlSize(.small)
                                .tint(EditsPalette.ink)
                        } else {
                            Image(systemName: "trash")
                                .font(.system(size: 13, weight: .semibold))
                                .accessibilityHidden(true)
                        }
                        Text(copy("Clear all", "全部移除"))
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(EditsPalette.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil)
                    .background(EditsPalette.activePill, in: Capsule())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .disabled(isBusy)
                .opacity(isBusy && activeBulkOperation != .clearAll ? 0.45 : 1)
                .accessibilityIdentifier("live.review.bulk.clearAll")

                if !dynamicTypeSize.isAccessibilitySize {
                    Spacer(minLength: 0)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("live.review.bulk.bar")
        }
    }

    private var bulkDialogTitle: String {
        switch pendingBulkConfirmation {
        case .saveReady(let candidates):
            candidates.count == 1
                ? copy("Add 1 ready place to Saved?", "將 1 個已準備好的地點加入收藏？")
                : copy("Add \(candidates.count) ready places to Saved?", "將 \(candidates.count) 個已準備好的地點加入收藏？")
        case .clearAll(let candidates):
            candidates.count == 1
                ? copy("Remove 1 clue from To review?", "從待確認移除 1 筆線索？")
                : copy("Remove all \(candidates.count) clues from To review?", "從待確認移除全部 \(candidates.count) 筆線索？")
        case nil:
            ""
        }
    }

    private var bulkDialogMessage: String {
        switch pendingBulkConfirmation {
        case .saveReady:
            copy("Only clues with verified locations will be added to your Saved places and map.",
                 "只會將已有明確地點的線索加入你的收藏與地圖，其他線索會保留在待確認。")
        case .clearAll:
            copy("These unconfirmed clues will be removed from To review. Your Saved places will not change.",
                 "這些未確認的線索會從待確認移除，已收藏的地點不會受影響。")
        case nil:
            ""
        }
    }

    private func runBulkSaveReady(_ candidates: [PlaceReviewCandidate]) {
        guard activeBulkOperation == nil, let actions = resolvedBulkActions, !candidates.isEmpty else { return }
        activeBulkOperation = .saveReady
        bulkStatusNotice = nil
        bulkOperationTask = Task { @MainActor in
            defer {
                activeBulkOperation = nil
                bulkOperationTask = nil
            }
            let summary = await LiveReviewBulkActionPolicy.executeSaveReady(
                candidates,
                sessionIsCurrent: actions.sessionIsCurrent,
                saveCandidate: actions.saveCandidate
            )
            if summary.hitFreeLimit {
                bulkStatusNotice = copy(
                    summary.succeeded > 0
                        ? "Saved \(summary.succeeded) places. Free \(SAVEProAccessPolicy.freeSavedPlaceLimit)-place limit reached; remaining clues stay in To review."
                        : "Free \(SAVEProAccessPolicy.freeSavedPlaceLimit)-place limit reached. Remaining clues stay in To review.",
                    summary.succeeded > 0
                        ? "已加入 \(summary.succeeded) 個地點。已達免費 \(SAVEProAccessPolicy.freeSavedPlaceLimit) 個上限，其餘線索保留在待確認。"
                        : "已達免費 \(SAVEProAccessPolicy.freeSavedPlaceLimit) 個上限，線索保留在待確認。"
                )
            } else if summary.failed > 0 {
                bulkStatusNotice = copy(
                    "Saved \(summary.succeeded) of \(summary.attempted). \(summary.failed) stayed in To review.",
                    "已加入 \(summary.succeeded)／\(summary.attempted) 個地點，另有 \(summary.failed) 筆保留在待確認。"
                )
            } else if summary.succeeded > 0 {
                bulkStatusNotice = copy(
                    summary.succeeded == 1 ? "Added 1 place to Saved." : "Added \(summary.succeeded) places to Saved.",
                    "已將 \(summary.succeeded) 個地點加入收藏。"
                )
            }
        }
    }

    private func runBulkClearAll(_ candidates: [PlaceReviewCandidate]) {
        guard activeBulkOperation == nil, let actions = resolvedBulkActions, !candidates.isEmpty else { return }
        activeBulkOperation = .clearAll
        bulkStatusNotice = nil
        bulkOperationTask = Task { @MainActor in
            defer {
                activeBulkOperation = nil
                bulkOperationTask = nil
            }
            let summary = await LiveReviewBulkActionPolicy.executeClearAll(
                candidates,
                sessionIsCurrent: actions.sessionIsCurrent,
                rejectCandidate: actions.rejectCandidate
            )
            if summary.failed > 0 {
                bulkStatusNotice = copy(
                    "Removed \(summary.succeeded) of \(summary.attempted). \(summary.failed) couldn't be removed.",
                    "已移除 \(summary.succeeded)／\(summary.attempted) 筆線索，另有 \(summary.failed) 筆未能移除。"
                )
            }
        }
    }

    private func reviewEmptyCopy(_ state: LiveLibraryReviewProjection.EmptyState?) -> String {
        switch state {
        case .nonePending: copy("No clues waiting for review.", "目前沒有待確認的線索。")
        case .batchReviewed: copy("No clues from this capture are waiting for review.", "這次線索目前沒有待確認項目。")
        case .noSearchMatches: copy("No matching clues. Try another name or address.", "沒有符合的線索，試試其他名稱或地址。")
        case nil: ""
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: places.isEmpty ? "tray" : "magnifyingglass")
                .font(.system(.title2, design: .rounded)).foregroundStyle(EditsPalette.muted)
                .accessibilityHidden(true)
            Text(places.isEmpty
                 ? copy("Your collection starts here", "從第一個收藏開始")
                 : copy("No matching saved places", "沒有符合的收藏"))
                .font(.system(.headline, design: .rounded)).foregroundStyle(EditsPalette.ink)
            Text(places.isEmpty
                 ? copy("Add a clue from a post or screenshot, then confirm the place.", "從貼文或截圖加入線索，再確認地點。")
                 : copy("Try another keyword or clear the filters above.", "試試其他關鍵字，或清除上方的篩選條件。"))
                .font(.system(.subheadline, design: .rounded)).foregroundStyle(EditsPalette.muted)
            if !searchText.isEmpty {
                Button(copy("Clear search", "清除搜尋"), action: clearSearch)
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .frame(minHeight: 44).foregroundStyle(EditsPalette.ink)
            }
            if hasActiveFilters, let onClearFilters {
                Button(copy("Clear filters", "清除篩選"), action: onClearFilters)
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .frame(minHeight: 44).foregroundStyle(EditsPalette.ink)
                    .accessibilityIdentifier("live.library.clearFilters")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20).modifier(LiveLibraryCard())
    }


    @ViewBuilder
    private var savedCategoryTileRow: some View {
        let isAllSelected = category == nil && status == nil
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                editsFilterTile(title: copy("All", "全部"),
                                symbol: isAllSelected ? "bookmark.fill" : "bookmark",
                                isSelected: isAllSelected,
                                id: "live.filter.status.all") {
                    onSelectCategory?(nil); onSelectStatus?(nil)
                }
                editsFilterTile(title: copy("Want", "想去"),
                                symbol: status == .wantToGo && category == nil ? "heart.fill" : "heart",
                                isSelected: status == .wantToGo && category == nil,
                                id: "live.filter.status.wantToGo") {
                    onSelectCategory?(nil); onSelectStatus?(.wantToGo)
                }
                editsFilterTile(title: copy("Visited", "去過"),
                                symbol: status == .visited && category == nil ? "checkmark.circle.fill" : "checkmark.circle",
                                isSelected: status == .visited && category == nil,
                                id: "live.filter.status.visited") {
                    onSelectCategory?(nil); onSelectStatus?(.visited)
                }
                ForEach([PlaceCategory.food, .cafe, .bar, .attraction, .shopping], id: \.self) { option in
                    editsFilterTile(title: option.displayName(language: language.language),
                                    symbol: option.iconName,
                                    isSelected: category == option,
                                    id: "live.filter.category.\(option.rawValue)") {
                        onSelectStatus?(nil); onSelectCategory?(option)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.filter.category")
    }

    private func editsFilterTile(title: String, symbol: String, isSelected: Bool, id: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(EditsPalette.ink)
                    .frame(width: 76, height: 52)
                    .background(EditsPalette.tile, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .stroke(EditsPalette.ink, lineWidth: 1.5)
                        }
                    }
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? EditsPalette.ink : EditsPalette.muted)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }
}

/// Ephemeral capture identity survives exact-search presentation, but not dismissal or a new capture.
struct LiveCaptureSession: Equatable {
    let id = UUID()
    let candidateIDs: [UUID]

    func allowsCompletion(current: Self?, startedRouteID: String?, currentRouteID: String?) -> Bool {
        id == current?.id && startedRouteID != nil && startedRouteID == currentRouteID
    }

    @MainActor
    func next(after confirmedID: UUID?, candidates: [PlaceReviewCandidate]) -> PlaceReviewCandidate? {
        LiveCaptureResultSelection.candidates(ids: candidateIDs, from: candidates).first { $0.id != confirmedID }
    }
}

/// Only current capture IDs become cards. This projection never confirms or persists a place.
@MainActor
enum LiveCaptureResultSelection {
    static func candidates(ids: [UUID], from candidates: [PlaceReviewCandidate]) -> [PlaceReviewCandidate] {
        let byID = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }.compactMap { byID[$0] }
            .filter(LiveLibraryReviewProjection.isPending)
    }
}

/// Read-only projection, shared with focused tests. Saved status filters never enter this path.
@MainActor
struct LiveLibraryReviewProjection {
    enum EmptyState: Equatable { case nonePending, batchReviewed, noSearchMatches }
    let eligible: [PlaceReviewCandidate]
    let matches: [PlaceReviewCandidate]
    let emptyState: EmptyState?

    init(candidates: [PlaceReviewCandidate], batchIDs: [UUID]?, query: String) {
        eligible = candidates.filter(Self.isPending).sorted(by: PlaceReviewCandidate.newestFirst)
        let ids = batchIDs.map { Set($0) }
        let scoped = eligible.filter { ids?.contains($0.id) ?? true }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        matches = scoped.filter {
            text.isEmpty || $0.name.localizedStandardContains(text) || $0.address.localizedStandardContains(text)
        }
        if scoped.isEmpty { emptyState = batchIDs == nil ? .nonePending : .batchReviewed }
        else { emptyState = matches.isEmpty ? .noSearchMatches : nil }
    }

    static func isPending(_ candidate: PlaceReviewCandidate) -> Bool {
        ["review", "needs_more_evidence", "source_only"].contains(candidate.status)
            && candidate.replacementCandidateIDs.isEmpty
    }
}

struct LiveReviewBulkActions: Sendable {
    let saveCandidate: @MainActor @Sendable (PlaceReviewCandidate) async throws -> Place
    let rejectCandidate: @MainActor @Sendable (PlaceReviewCandidate) async throws -> Void
    let sessionIsCurrent: @MainActor @Sendable () -> Bool
}

private struct LiveReviewBulkActionsKey: EnvironmentKey {
    static let defaultValue: LiveReviewBulkActions? = nil
}

extension EnvironmentValues {
    var liveReviewBulkActions: LiveReviewBulkActions? {
        get { self[LiveReviewBulkActionsKey.self] }
        set { self[LiveReviewBulkActionsKey.self] = newValue }
    }
}

private enum LiveReviewBulkOperationKind: Equatable {
    case saveReady
    case clearAll
}

private enum LiveReviewBulkConfirmation {
    case saveReady([PlaceReviewCandidate])
    case clearAll([PlaceReviewCandidate])
}

struct LiveReviewBulkExecutionSummary: Equatable, Sendable {
    var attempted: Int
    var succeeded: Int
    var failed: Int
    var hitFreeLimit: Bool
    var stoppedForSessionChange: Bool
}

/// Pure eligibility and sequential batch execution policy for bulk Review actions.
/// Preserves the DESIGN.md boundary: never admits source-only, analysis-pending,
/// unplaced/capped, needs-more-evidence, replaced, blank-name, or unlocated clues
/// into bulk confirmation.
@MainActor
enum LiveReviewBulkActionPolicy {
    static func isReadyToSave(_ candidate: PlaceReviewCandidate) -> Bool {
        guard LiveLibraryReviewProjection.isPending(candidate),
              candidate.status == "review",
              !candidate.isAnalysisPending,
              !candidate.isUnplacedInbox,
              candidate.hasSavableLocation,
              !candidate.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return true
    }

    static func readyToSave(in candidates: [PlaceReviewCandidate]) -> [PlaceReviewCandidate] {
        var seen = Set<UUID>()
        return candidates.filter { candidate in
            guard seen.insert(candidate.id).inserted else { return false }
            return isReadyToSave(candidate)
        }
    }

    static func clearable(in candidates: [PlaceReviewCandidate]) -> [PlaceReviewCandidate] {
        var seen = Set<UUID>()
        return candidates.filter { candidate in
            guard seen.insert(candidate.id).inserted else { return false }
            return LiveLibraryReviewProjection.isPending(candidate)
        }
    }

    static func executeSaveReady(
        _ candidates: [PlaceReviewCandidate],
        sessionIsCurrent: @MainActor () -> Bool,
        saveCandidate: @MainActor (PlaceReviewCandidate) async throws -> Place
    ) async -> LiveReviewBulkExecutionSummary {
        let targets = readyToSave(in: candidates)
        var summary = LiveReviewBulkExecutionSummary(
            attempted: targets.count,
            succeeded: 0,
            failed: 0,
            hitFreeLimit: false,
            stoppedForSessionChange: false
        )
        for candidate in targets {
            if Task.isCancelled || !sessionIsCurrent() {
                summary.stoppedForSessionChange = true
                break
            }
            do {
                _ = try await saveCandidate(candidate)
                summary.succeeded += 1
            } catch SavePlaceLimitError.parkedInUnplacedInbox {
                summary.hitFreeLimit = true
                break
            } catch is CancellationError {
                summary.stoppedForSessionChange = true
                break
            } catch {
                summary.failed += 1
            }
        }
        return summary
    }

    static func executeClearAll(
        _ candidates: [PlaceReviewCandidate],
        sessionIsCurrent: @MainActor () -> Bool,
        rejectCandidate: @MainActor (PlaceReviewCandidate) async throws -> Void
    ) async -> LiveReviewBulkExecutionSummary {
        let targets = clearable(in: candidates)
        var summary = LiveReviewBulkExecutionSummary(
            attempted: targets.count,
            succeeded: 0,
            failed: 0,
            hitFreeLimit: false,
            stoppedForSessionChange: false
        )
        for candidate in targets {
            if Task.isCancelled || !sessionIsCurrent() {
                summary.stoppedForSessionChange = true
                break
            }
            do {
                try await rejectCandidate(candidate)
                summary.succeeded += 1
            } catch is CancellationError {
                summary.stoppedForSessionChange = true
                break
            } catch {
                summary.failed += 1
            }
        }
        return summary
    }
}

@MainActor
enum LiveLibraryReviewState: Equatable {
    case analysisPending, sourceClue, possiblePlace, unplaced

    init(_ candidate: PlaceReviewCandidate) {
        if candidate.isUnplacedInbox { self = .unplaced }
        else if candidate.isAnalysisPending { self = .analysisPending }
        else if candidate.status == "source_only" || !candidate.hasSavableLocation { self = .sourceClue }
        else { self = .possiblePlace }
    }

    var symbol: String {
        switch self {
        case .analysisPending: "clock"
        case .sourceClue: "link"
        case .possiblePlace: "mappin.and.ellipse"
        case .unplaced: "tray"
        }
    }

    @MainActor func title(_ language: AppLanguageSettings) -> String {
        switch self {
        case .analysisPending: language.localized(english: "Analysis pending", traditionalChinese: "分析待完成")
        case .sourceClue: language.localized(english: "Source clue · exact place needed", traditionalChinese: "來源線索 · 尚待找出地點")
        case .possiblePlace: language.localized(english: "Possible place · review before saving", traditionalChinese: "可能的地點 · 確認後才會收藏")
        case .unplaced: language.localized(english: "Unplaced · not on your map yet", traditionalChinese: "暫未放入 · 尚未加入你的地圖")
        }
    }
}

@MainActor
private struct LiveLibraryReviewRow: View {
    let candidate: PlaceReviewCandidate
    @Environment(\.appLanguageSettings) private var language
    private var state: LiveLibraryReviewState { LiveLibraryReviewState(candidate) }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: state.symbol).font(.system(.title3, design: .rounded))
                .foregroundStyle(EditsPalette.ink).frame(width: 44, height: 44)
                .background(EditsPalette.activePill, in: RoundedRectangle(cornerRadius: 14)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(candidate.name.isEmpty ? language.localized(english: "Untitled clue", traditionalChinese: "未命名線索") : candidate.name)
                    .font(.system(.headline, design: .rounded)).foregroundStyle(EditsPalette.ink)
                Text(state.title(language)).font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(EditsPalette.muted)
                if !candidate.address.isEmpty {
                    Text(candidate.address).font(.system(.subheadline, design: .rounded)).foregroundStyle(EditsPalette.muted)
                }
                if let handle = SaveSourceHandle.resolved(candidate.sourceHandle) {
                    Text(handle).font(.system(.caption, design: .rounded)).foregroundStyle(EditsPalette.muted)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
            Image(systemName: "chevron.right").font(.system(.caption, weight: .semibold))
                .foregroundStyle(EditsPalette.muted).padding(.top, 4).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .padding(16).modifier(LiveLibraryCard()).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Privacy-safe shareable profile summary derived strictly from real confirmed saved places.
/// Never exports private notes, exact coordinates, source URLs, account subjects, or auth tokens.
enum LiveProfileShareSummary {
    static func sanitizedName(_ raw: String) -> String {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return String(collapsed.prefix(60))
    }

    static func text(places: [Place], language: AppLanguage) -> String {
        let sorted = places.sorted {
            $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id.uuidString < $1.id.uuidString
        }
        guard !sorted.isEmpty else {
            return language == .english
                ? "Exploring places on Savvy — come share your favorite spots with me!"
                : "我正在 Savvy 整理我的城市地圖與收藏地點，歡迎跟我分享你的口袋名單！"
        }
        let cities = LiveTripCitySummary.build(from: sorted).map { $0.city.displayName(language: language) }
        let visited = sorted.filter { $0.status == .visited }.count
        let highlights = sorted.prefix(5).map { sanitizedName($0.name) }.filter { !$0.isEmpty }
        var lines = [language == .english
            ? "My Savvy Map · \(sorted.count) saved places (\(visited) visited)"
            : "我的 Savvy 地圖 · \(sorted.count) 個已收藏地點（去過 \(visited) 間）"]
        if !cities.isEmpty {
            lines.append((language == .english ? "Cities: " : "城市：") + cities.joined(separator: " · "))
        }
        if !highlights.isEmpty {
            lines.append(language == .english
                ? "Highlights: \(highlights.joined(separator: ", "))"
                : "精選地點：\(highlights.joined(separator: "、"))")
        }
        return lines.joined(separator: "\n")
    }
}

@MainActor
struct LiveCategoryMenuOptions: View {
    let selected: PlaceCategory?
    let onSelect: (PlaceCategory?) -> Void
    @Environment(\.appLanguageSettings) private var language

    var body: some View {
        let allTitle = language.localized(english: "All categories", traditionalChinese: "全部分類")
        Button { onSelect(nil) } label: {
            if selected == nil { Label(allTitle, systemImage: "checkmark") } else { Text(allTitle) }
        }
        ForEach(PlaceCategory.allCases, id: \.self) { option in
            let name = option.displayName(language: language.language)
            Button { onSelect(option) } label: {
                Label(name, systemImage: selected == option ? "checkmark" : option.iconName)
            }
        }
    }
}

@MainActor
struct LiveStatusMenuOptions: View {
    let selected: PlaceStatus?
    let onSelect: (PlaceStatus?) -> Void
    @Environment(\.appLanguageSettings) private var language

    var body: some View {
        let options: [(PlaceStatus?, String, String, String)] = [
            (nil, "All", "全部", ""),
            (.wantToGo, "Want to go", "想去", "bookmark"),
            (.visited, "Visited", "去過", "checkmark.circle"),
        ]
        ForEach(options, id: \.1) { value, en, zh, symbol in
            let title = language.localized(english: en, traditionalChinese: zh)
            Button { onSelect(value) } label: {
                if selected == value { Label(title, systemImage: "checkmark") }
                else if !symbol.isEmpty { Label(title, systemImage: symbol) }
                else { Text(title) }
            }
        }
    }
}

@MainActor
private struct LiveActionRowCard: View {
    let title: String
    let subtitle: String?
    let badge: String?
    let icon: String
    let iconTint: Color
    let iconFill: Color
    let action: () -> Void

    init(title: String, subtitle: String? = nil, badge: String? = nil,
         icon: String, iconTint: Color = EditsPalette.ink, iconFill: Color = EditsPalette.activePill,
         action: @escaping () -> Void) {
        self.title = title; self.subtitle = subtitle; self.badge = badge
        self.icon = icon; self.iconTint = iconTint; self.iconFill = iconFill; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(iconTint)
                    .frame(width: 40, height: 40)
                    .background(iconFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(EditsPalette.ink).lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.caption).foregroundStyle(EditsPalette.muted).lineLimit(1)
                    }
                    if let badge, !badge.isEmpty {
                        Text(badge).font(.caption2.weight(.medium)).foregroundStyle(EditsPalette.ink)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(EditsPalette.muted).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(14).modifier(LiveLibraryCard()).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
    }
}

@MainActor
struct LivePlanningPassportView: View {
    let places: [Place]
    let pendingReviewCount: Int
    let activeTripTitle: String?
    let activeTripShareURL: URL?
    let onOpenReviewInbox: (() -> Void)?
    let onManageTrips: (() -> Void)?
    let onOpenLibrary: () -> Void
    let onOpenAccount: () -> Void
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(places: [Place], pendingReviewCount: Int = 0,
         activeTripTitle: String? = nil, activeTripShareURL: URL? = nil,
         onOpenReviewInbox: (() -> Void)? = nil, onManageTrips: (() -> Void)? = nil,
         onOpenLibrary: @escaping () -> Void, onOpenAccount: @escaping () -> Void) {
        self.places = places; self.pendingReviewCount = pendingReviewCount
        self.activeTripTitle = activeTripTitle; self.activeTripShareURL = activeTripShareURL
        self.onOpenReviewInbox = onOpenReviewInbox; self.onManageTrips = onManageTrips
        self.onOpenLibrary = onOpenLibrary; self.onOpenAccount = onOpenAccount
    }

    var body: some View {
        let visitedCount = places.filter { $0.status == .visited }.count
        let shareSummary = LiveProfileShareSummary.text(places: places, language: language.language)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().fill(SaveBrandUI.soft)
                            Image(systemName: "person.fill").font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(SaveBrandUI.accent)
                        }
                        .frame(width: 52, height: 52)
                        .overlay(Circle().stroke(SaveBrandUI.accent.opacity(0.14), lineWidth: 1))
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(copy("Your place archive", "你的地點檔案")).font(.system(.title3, design: .rounded, weight: .bold))
                                .foregroundStyle(EditsPalette.ink)
                            Text(copy("Saved places, including the ones still on your list.", "已收藏的地方，包含還沒出發的那些。"))
                                .font(.system(.subheadline, design: .rounded)).foregroundStyle(EditsPalette.muted)
                        }
                    }
                    let countLayout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                    countLayout {
                        archiveCount(places.count, title: copy("Saved places", "已收藏"))
                        archiveCount(visitedCount, title: copy("Marked visited", "標記去過"))
                    }
                    HStack(spacing: 10) {
                        ShareLink(item: shareSummary, subject: Text(copy("My Savvy Map", "我的 Savvy 地圖"))) {
                            shareButtonLabel(copy("Share profile", "分享個人檔案"), icon: "square.and.arrow.up", prominent: true)
                        }.buttonStyle(.plain).accessibilityIdentifier("live.passport.shareProfile")
                    }
                    Text(copy("Visited counts reflect your saved status. Private notes are never included when sharing.",
                              "去過數量依收藏標記計算；分享時不會包含你的私人筆記。"))
                        .font(.system(.caption, design: .rounded)).foregroundStyle(EditsPalette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(20).modifier(LiveLibraryCard())

                if pendingReviewCount > 0, let onOpenReviewInbox {
                    LiveActionRowCard(title: copy("To review (\(pendingReviewCount))", "待確認 (\(pendingReviewCount))"),
                                      subtitle: copy("Check imported clues before adding them to Saved", "確認匯入的線索後，才會加入收藏"),
                                      icon: "tray.full", iconTint: SaveBrandUI.accent, iconFill: SaveBrandUI.soft,
                                      action: onOpenReviewInbox)
                        .accessibilityIdentifier("live.passport.review")
                }
                LiveActionRowCard(title: copy("Open saved places", "查看收藏"),
                                  subtitle: copy("Browse every place in your collection", "查看你存下的每個地方"),
                                  icon: "bookmark.fill", action: onOpenLibrary)
                    .accessibilityIdentifier("live.passport.library")
                LiveActionRowCard(title: copy("Account settings", "帳號設定"),
                                  subtitle: copy("Profile, sign out and account controls", "個人資料、登出與帳號管理"),
                                  icon: "person.crop.circle", action: onOpenAccount)
                    .accessibilityIdentifier("live.passport.account")
            }.padding(.vertical, 8)
        }
        .scrollIndicators(.hidden).foregroundStyle(EditsPalette.ink)
        .accessibilityIdentifier("live.passport")
    }

    private func shareButtonLabel(_ title: String, icon: String, prominent: Bool) -> some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 42)
            .foregroundStyle(prominent ? Color.white : EditsPalette.ink)
            .background(prominent ? EditsPalette.ink : EditsPalette.activePill, in: Capsule())
    }

    private func archiveCount(_ count: Int, title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(count, format: .number).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                .foregroundStyle(EditsPalette.ink)
            Text(title).font(.system(.subheadline, design: .rounded)).foregroundStyle(EditsPalette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }
}

struct LiveLibraryCollection {
    struct Region: Identifiable {
        let id: String
        let name: String
    }
    struct Entry: Identifiable {
        let id: UUID
        let place: Place
        let region: Region?
        let location: String

        @MainActor
        private static var localityCache: [String: (region: Region?, location: String)] = [:]

        @MainActor
        init(place: Place) {
            id = place.id
            self.place = place
            let address = place.address.trimmingCharacters(in: .whitespacesAndNewlines)
            if let cached = Self.localityCache[address] {
                region = cached.region
                location = cached.location
                return
            }
            let resolvedRegion: Region?
            let resolvedLocation: String
            let taiwanAddress = address.replacingOccurrences(of: "臺", with: "台")
            if let municipality = Self.taiwanMunicipality(in: taiwanAddress) {
                let label = String(taiwanAddress[municipality])
                resolvedRegion = Region(id: SaveAddressLocality.resolve(label)?.cityID ?? label, name: label)
                resolvedLocation = Self.locationLabel(label, remainder: taiwanAddress[municipality.upperBound...])
            } else if let area = SaveAddressLocality.resolve(address),
               area.metroKey != nil || area.region != nil || area.country != nil
                || area.label.last.map({ "市縣县都".contains($0) }) == true {
                resolvedRegion = Region(id: area.cityID, name: area.label)
                if let city = address.range(of: area.label) {
                    resolvedLocation = Self.locationLabel(area.label, remainder: address[city.upperBound...])
                } else {
                    resolvedLocation = area.label
                }
            } else {
                resolvedRegion = nil
                resolvedLocation = address
            }
            if Self.localityCache.count >= 4_096 { Self.localityCache.removeAll(keepingCapacity: true) }
            Self.localityCache[address] = (resolvedRegion, resolvedLocation)
            region = resolvedRegion
            location = resolvedLocation
        }

        private static let taiwanPrefixRegex = try! NSRegularExpression(pattern: #"^(?:\d{3,6}\s*)?(?:台灣|台湾)?\s*"#)
        private static let taiwanMunicipalityRegex = try! NSRegularExpression(
            pattern: #"^(?:台北市|新北市|基隆市|桃園市|新竹[市縣]|苗栗縣|台中市|彰化縣|南投縣|雲林縣|嘉義[市縣]|台南市|高雄市|屏東縣|宜蘭縣|花蓮縣|台東縣|澎湖縣|金門縣|連江縣)"#
        )
        private static let cjkDistrictRegex = try! NSRegularExpression(pattern: #"^\s*[\p{Han}]{1,5}?[區区鄉乡鎮镇市]"#)

        private static func taiwanMunicipality(in address: String) -> Range<String.Index>? {
            let fullRange = NSRange(address.startIndex..<address.endIndex, in: address)
            let prefixEnd: String.Index
            if let prefixMatch = taiwanPrefixRegex.firstMatch(in: address, range: fullRange),
               let swiftRange = Range(prefixMatch.range, in: address) {
                prefixEnd = swiftRange.upperBound
            } else {
                prefixEnd = address.startIndex
            }
            let remainderRange = NSRange(prefixEnd..<address.endIndex, in: address)
            guard let match = taiwanMunicipalityRegex.firstMatch(in: address, range: remainderRange) else { return nil }
            return Range(match.range, in: address)
        }

        private static func locationLabel(_ city: String, remainder: Substring) -> String {
            let str = String(remainder)
            let range = NSRange(str.startIndex..<str.endIndex, in: str)
            guard let match = cjkDistrictRegex.firstMatch(in: str, range: range),
                  let swiftRange = Range(match.range, in: str) else {
                return city
            }
            return city + " · " + str[swiftRange].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    let regions: [Region]
    let categories: [PlaceCategory]
    let matches: [Entry]

    @MainActor
    init(places: [Place], query: String, regionID: String?, category: PlaceCategory?,
         city: LiveCityFilter = .all, status: PlaceStatus? = nil) {
        let entries = places.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }.map(Entry.init)
        var seen = Set<String>()
        regions = entries.compactMap(\.region).filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let presentCategories = Set(places.map(\.category))
        categories = PlaceCategory.allCases.filter(presentCategories.contains)
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        matches = entries.filter { entry in
            (regionID == nil || entry.region?.id == regionID)
                && city.matches(place: entry.place)
                && (category == nil || entry.place.category == category)
                && (status == nil || entry.place.status == status)
                && (text.isEmpty || entry.place.name.localizedStandardContains(text)
                    || entry.place.address.localizedStandardContains(text)
                    || entry.location.localizedStandardContains(text))
        }
    }
}

private struct LiveLibraryCard: ViewModifier {
    func body(content: Content) -> some View {
        content.background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.5))
    }
}

/// Deterministic city grouping derived purely from the account's real confirmed saved places.
struct LiveTripCitySummary: Identifiable, Equatable {
    let city: LiveCityFilter
    let totalCount: Int
    let visitedCount: Int
    var wantToGoCount: Int { max(0, totalCount - visitedCount) }
    var id: String { city.rawValue }

    static func build(from places: [Place]) -> [Self] {
        var totals: [LiveCityFilter: (total: Int, visited: Int)] = [:]
        for place in places {
            guard let city = LiveCityFilter.detect(address: place.address,
                                                   coordinate: place.hasValidCoordinate ? place.coordinate : nil) else { continue }
            var current = totals[city] ?? (0, 0)
            current.total += 1
            if place.status == .visited { current.visited += 1 }
            totals[city] = current
        }
        return totals.map { Self(city: $0.key, totalCount: $0.value.total, visitedCount: $0.value.visited) }
            .sorted { $0.totalCount != $1.totalCount ? $0.totalCount > $1.totalCount : $0.city.rawValue < $1.city.rawValue }
    }
}

/// Privacy-safe App Clip trip link builder for city collections.
/// Never exports private notes, and shrinks stop count until the encoded URL fits
/// cleanly inside `ShareRoutePayloadLimits`.
enum LiveCityTripShareBuilder {
    static func makeSharedTrip(for city: LiveCityFilter, places: [Place], language: AppLanguage) -> SharedTripData? {
        guard city != .all else { return nil }
        let cityName = city.displayName(language: language)
        let matching = places
            .filter { city.matches(place: $0) && $0.hasValidCoordinate }
            .sorted { $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id.uuidString < $1.id.uuidString }
        guard !matching.isEmpty else { return nil }
        for limit in [20, 12, 8, 5, 3, 1] {
            let stops = matching.prefix(limit).enumerated().map { idx, place in
                SharedTripData.SharedStop(
                    id: place.id.uuidString,
                    name: place.name,
                    address: place.address,
                    lat: place.latitude,
                    lng: place.longitude,
                    time: nil,
                    note: nil,
                    day: 1,
                    order: idx
                )
            }
            let trip = SharedTripData(name: cityName, city: cityName, stops: stops)
            if trip.toURL() != nil { return trip }
        }
        return nil
    }

    static func shareURL(for city: LiveCityFilter, places: [Place], language: AppLanguage) -> URL? {
        makeSharedTrip(for: city, places: places, language: language)?.toURL()
    }
}

/// Tab 1 (`旅程` / Lists): organizes real confirmed saves by city with App Clip trip sharing.
@MainActor
struct LiveTripsHomeView: View {
    let places: [Place]
    let isLoadingPlaces: Bool
    @ObservedObject var outing: LiveOutingModel
    let pendingReviewCount: Int
    let onOpenListOnMap: (UUID) -> Void
    let onOpenCityOnMap: (LiveCityFilter) -> Void
    let onOpenCityInSaved: (LiveCityFilter) -> Void
    let onManageTrips: () -> Void
    let onOpenReviewInbox: () -> Void
    let onCapture: () -> Void
    @Environment(\.appLanguageSettings) private var language

    var body: some View {
        let citySummaries = LiveTripCitySummary.build(from: places)
        let isEmpty = citySummaries.isEmpty && !isLoadingPlaces
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if pendingReviewCount > 0 {
                    LiveActionRowCard(title: copy("To review (\(pendingReviewCount))", "待確認線索 (\(pendingReviewCount))"),
                                      subtitle: copy("Check imported clues before adding to Saved", "確認匯入的線索後才會加入收藏"),
                                      icon: "tray.full.fill",
                                      action: onOpenReviewInbox)
                        .accessibilityIdentifier("live.trips.reviewBanner")
                }
                if isEmpty {
                    emptyState
                } else {
                    cityCollectionsSection(citySummaries)
                }
            }
            .padding(.top, 8).padding(.bottom, 92)
        }
        .scrollIndicators(.hidden).foregroundStyle(EditsPalette.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.trips")
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle().fill(SaveBrandUI.soft)
                Image(systemName: "bookmark.circle.fill").font(.system(size: 26, weight: .medium)).foregroundStyle(SaveBrandUI.accent)
            }.frame(width: 68, height: 68).accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(copy("Organize your place lists", "整理你的地點清單")).font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(EditsPalette.ink)
                Text(copy("Saved places group automatically by city so you can browse or share a trip link.",
                          "確認收藏地點後會自動依城市整理，隨時可瀏覽或分享行程連結。"))
                    .font(.subheadline).foregroundStyle(EditsPalette.muted).multilineTextAlignment(.center).frame(maxWidth: 280)
            }
            Button(action: onCapture) {
                Label(copy("Add clue", "新增線索"), systemImage: "plus")
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 18).frame(minHeight: 44)
                    .foregroundStyle(Color.white).background(EditsPalette.ink, in: Capsule())
            }.buttonStyle(.plain).savvyPressFeedback(prominent: true)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 52).padding(.horizontal, 20)
    }

    private func cityCollectionsSection(_ summaries: [LiveTripCitySummary]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(copy("By city", "城市收藏")).font(.system(.headline, design: .rounded)).accessibilityAddTraits(.isHeader)
            ForEach(summaries) { summary in
                let cityName = summary.city.displayName(language: language.language)
                let tripURL = LiveCityTripShareBuilder.shareURL(for: summary.city, places: places, language: language.language)
                collectionRow(
                    title: cityName,
                    subtitle: copy("\(summary.totalCount) saved · \(summary.wantToGoCount) want to go · \(summary.visitedCount) visited",
                                   "\(summary.totalCount) 間收藏 · 想去 \(summary.wantToGoCount) · 去過 \(summary.visitedCount)"),
                    icon: "building.2.fill", iconTint: EditsPalette.ink, iconFill: EditsPalette.activePill,
                    onPrimary: { onOpenCityOnMap(summary.city) }
                ) {
                    HStack(spacing: 4) {
                        if let tripURL {
                            ShareLink(item: tripURL, subject: Text(cityName)) {
                                trailingCircleIcon("square.and.arrow.up", tint: EditsPalette.ink)
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback()
                            .accessibilityLabel(copy("Share \(cityName) trip", "分享 \(cityName) 行程連結"))
                            .accessibilityIdentifier("live.trips.city.share.\(summary.city.rawValue)")
                        }
                        Button { onOpenCityInSaved(summary.city) } label: {
                            trailingCircleIcon("bookmark", tint: EditsPalette.ink)
                        }
                        .buttonStyle(.plain)
                        .savvyPressFeedback()
                        .accessibilityLabel(copy("View \(cityName) in Saved", "在收藏查看 \(cityName)"))
                    }
                }
                .accessibilityIdentifier("live.trips.city.\(summary.city.rawValue)")
            }
        }
    }

    private func collectionRow<Trailing: View>(
        title: String, subtitle: String, icon: String, iconTint: Color, iconFill: Color,
        onPrimary: @escaping () -> Void, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 10) {
            Button(action: onPrimary) {
                HStack(spacing: 12) {
                    Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(iconTint)
                        .frame(width: 40, height: 40).background(iconFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(EditsPalette.ink).lineLimit(1)
                        Text(subtitle)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(EditsPalette.muted)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).savvyPressFeedback()
            trailing()
        }.padding(.vertical, 10).padding(.leading, 14).padding(.trailing, 8).modifier(LiveLibraryCard())
    }

    private func trailingCircleIcon(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(tint)
            .frame(width: 36, height: 36).background(EditsPalette.activePill, in: Circle())
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }
}

/// Deterministic, strictly grounded Savvy AI query helper (O(n), zero-regex).
/// Answers ONLY from the user's real confirmed `places` array and never fabricates venues.
struct LiveGroundedPlaceAssistant {
    struct Result: Equatable {
        let query: String
        let detectedCity: LiveCityFilter?
        let detectedCategory: PlaceCategory?
        let detectedStatus: PlaceStatus?
        let keywords: [String]
        let matches: [Place]
        let isLinkHandoff: Bool
        let totalSavedCount: Int

        func summary(language: AppLanguage) -> String {
            if isLinkHandoff {
                return language == .english
                    ? "Detected a link. Open Add Clue to extract and review places before saving."
                    : "偵測到貼文或地圖連結，請透過「新增線索」解析並確認後再加入收藏。"
            }
            if totalSavedCount == 0 {
                return language == .english
                    ? "You don’t have any saved places yet. Add a link or screenshot to start."
                    : "你目前還沒有已收藏的地點。先貼上連結或截圖新增第一個線索吧。"
            }
            if matches.isEmpty {
                return language == .english
                    ? "No matches across your \(totalSavedCount) saved places. Try another city, category, or name."
                    : "在你的 \(totalSavedCount) 個已收藏地點中找不到符合項目，試試換個城市、分類或關鍵字。"
            }
            return language == .english
                ? "Found \(matches.count) of your \(totalSavedCount) saved places."
                : "從你的 \(totalSavedCount) 個已收藏地點中找到 \(matches.count) 間符合項目。"
        }
    }

    private struct TokenEntry {
        let text: String
        let isASCII: Bool
        init(_ text: String) {
            self.text = text
            self.isASCII = text.unicodeScalars.allSatisfy(\.isASCII)
        }
    }

    private static func sortedEntries(_ raw: [String]) -> [TokenEntry] {
        raw.sorted { $0.count > $1.count }.map(TokenEntry.init)
    }

    private static let linkIndicators = [
        "http://", "https://", "instagram.com", "threads.net", "threads.com",
        "xiaohongshu.com", "xhslink.com", "maps.app.goo.gl", "maps.apple.com", "tiktok.com"
    ]

    private static let cityTokens: [(LiveCityFilter, [TokenEntry])] = [
        (.taipei, sortedEntries(["台北市", "新北市", "基隆市", "台北", "新北", "基隆", "taipei", "keelung"])),
        (.shanghai, sortedEntries(["上海市", "上海", "shanghai"])),
        (.beijing, sortedEntries(["北京市", "北京", "beijing", "peking"]))
    ]

    private static let categoryTokens: [(PlaceCategory, [TokenEntry])] = [
        (.cafe, sortedEntries(["咖啡廳", "咖啡店", "咖啡館", "下午茶", "甜點店", "烘焙坊", "麵包店", "咖啡", "甜點", "烘焙", "麵包",
                               "coffee shops", "coffee shop", "bakeries", "desserts", "coffees", "cafes", "bakery", "dessert", "coffee", "cafe"])),
        (.food, sortedEntries(["早午餐", "美食", "餐廳", "晚餐", "午餐", "早餐", "拉麵", "火鍋", "小吃", "吃",
                               "restaurants", "restaurant", "dinners", "lunches", "brunch", "dinner", "lunch", "ramen", "foods", "food"])),
        (.bar, sortedEntries(["調酒吧", "酒吧", "微醺", "調酒", "夜生活", "cocktails", "cocktail", "bars", "pubs", "bar", "pub", "wine"])),
        (.attraction, sortedEntries(["美術館", "博物館", "景點", "散步", "展覽", "公園",
                                     "attractions", "attraction", "museums", "museum", "sights", "sight", "parks", "park"])),
        (.shopping, sortedEntries(["選物店", "逛街", "選物", "書店", "購物", "市集",
                                   "bookstores", "bookstore", "shopping", "markets", "market", "shops", "shop"])),
        (.stay, sortedEntries(["住宿", "飯店", "旅館", "民宿", "酒店", "hotels", "hotel", "stays", "stay"]))
    ]

    private static let wantTokens = sortedEntries([
        "還沒去過", "沒有去過", "未去過", "想去", "還沒去", "未去", "口袋名單",
        "want to go", "unvisited", "wishlist", "want"
    ])
    private static let visitedTokens = sortedEntries([
        "已經去過", "已造訪", "去過", "已去", "回訪", "visited", "been"
    ])
    private static let cjkFillers = ["幫我找", "幫我看", "有哪些", "有什麼", "地點", "地方", "推薦", "的"]
    private static let stopWords: Set<String> = [
        "的", "有", "嗎", "推薦", "找", "查", "幫我", "看看", "哪些", "地方", "地點", "店",
        "in", "at", "for", "my", "the", "a", "an", "find", "show", "me",
        "places", "place", "spots", "spot", "favorites", "favorite", "saved", "to", "go"
    ]

    private static func isASCIIWord(_ scalar: UnicodeScalar) -> Bool {
        (scalar.value >= 48 && scalar.value <= 57) || (scalar.value >= 97 && scalar.value <= 122)
    }

    /// Consumes all matching occurrences in `tokens` (longest-first, ASCII word-boundary safe)
    /// so repeated synonyms (e.g. "台北 台北 咖啡 coffee") never leave stray fragments.
    private static func consumeAllMatches(from text: inout String, tokens: [TokenEntry]) -> Bool {
        var matched = false
        for entry in tokens {
            guard !entry.text.isEmpty else { continue }
            var output = ""
            var cursor = text.startIndex
            var entryMatched = false
            while cursor < text.endIndex,
                  let range = text.range(of: entry.text, options: .literal, range: cursor..<text.endIndex) {
                if entry.isASCII {
                    let beforeOK = range.lowerBound == text.startIndex
                        || !isASCIIWord(text.unicodeScalars[text.unicodeScalars.index(before: range.lowerBound)])
                    let afterOK = range.upperBound == text.endIndex
                        || !isASCIIWord(text.unicodeScalars[range.upperBound])
                    if !(beforeOK && afterOK) {
                        output.append(contentsOf: text[cursor..<range.upperBound])
                        cursor = range.upperBound
                        continue
                    }
                }
                output.append(contentsOf: text[cursor..<range.lowerBound])
                output.append(" ")
                cursor = range.upperBound
                entryMatched = true
            }
            if entryMatched {
                output.append(contentsOf: text[cursor..<text.endIndex])
                text = output
                matched = true
            }
        }
        return matched
    }

    static func evaluate(query: String, in places: [Place]) -> Result {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.replacingOccurrences(of: "臺", with: "台").lowercased()
        if linkIndicators.contains(where: { lower.contains($0) }) {
            return Result(query: trimmed, detectedCity: nil, detectedCategory: nil, detectedStatus: nil,
                          keywords: [], matches: [], isLinkHandoff: true, totalSavedCount: places.count)
        }

        var working = lower
        var detectedCity: LiveCityFilter?
        for (city, tokens) in cityTokens where consumeAllMatches(from: &working, tokens: tokens) {
            detectedCity = city; break
        }
        var detectedCategory: PlaceCategory?
        for (category, tokens) in categoryTokens where consumeAllMatches(from: &working, tokens: tokens) {
            detectedCategory = category; break
        }
        let detectedStatus: PlaceStatus? = consumeAllMatches(from: &working, tokens: wantTokens) ? .wantToGo
            : (consumeAllMatches(from: &working, tokens: visitedTokens) ? .visited : nil)

        for filler in cjkFillers { working = working.replacingOccurrences(of: filler, with: " ") }
        let keywords = working
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !stopWords.contains($0) }

        let matched = places
            .filter { place in
                if let city = detectedCity, !city.matches(place: place) { return false }
                if let category = detectedCategory, place.category != category { return false }
                if let status = detectedStatus, place.status != status { return false }
                return keywords.allSatisfy { token in
                    place.name.localizedStandardContains(token)
                        || place.address.localizedStandardContains(token)
                        || (place.note?.localizedStandardContains(token) ?? false)
                }
            }
            .sorted { $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id.uuidString < $1.id.uuidString }

        return Result(query: trimmed, detectedCity: detectedCity, detectedCategory: detectedCategory,
                      detectedStatus: detectedStatus, keywords: keywords, matches: matched,
                      isLinkHandoff: false, totalSavedCount: places.count)
    }
}

/// Grounded driver/taxi card strictly bound to a real saved `Place`.
struct LiveGroundedTaxiCard: Equatable {
    let place: Place
    let localName: String
    let localAddress: String
}

/// Sanitized, strictly grounded reply rendered by `LiveGroundedAssistantSheet`.
struct LiveGroundedAssistantReply: Equatable {
    enum Source: Equatable {
        case gemini
        case backendFallback
        case localFallback
    }

    let query: String
    let answer: String
    let matches: [Place]
    let detectedURL: String?
    let taxiCard: LiveGroundedTaxiCard?
    let groundingPlaces: [LiveAssistantGroundingPlace]
    let source: Source

    init(
        query: String,
        answer: String,
        matches: [Place],
        detectedURL: String?,
        taxiCard: LiveGroundedTaxiCard?,
        groundingPlaces: [LiveAssistantGroundingPlace] = [],
        source: Source
    ) {
        self.query = query
        self.answer = answer
        self.matches = matches
        self.detectedURL = detectedURL
        self.taxiCard = taxiCard
        self.groundingPlaces = groundingPlaces
        self.source = source
    }
}

/// Pure request builder, defense-in-depth sanitizer, and resilient resolver for `POST /v0/assistant/query`.
enum LiveGroundedAssistantClient {
    static let maxQueryLength = 600
    static let maxPlaces = 200
    static let maxReturnedMatches = 12
    static let maxGroundingPlaces = 6

    static func buildRequest(
        query: String,
        places: [Place],
        language: AppLanguage,
        activeCity: LiveCityFilter
    ) -> SaveAssistantQueryRequest? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let boundedQuery = String(trimmed.prefix(maxQueryLength))
        let locale = language == .english ? "en" : "zh-Hant"
        let cityName: String? = activeCity == .all ? nil : activeCity.displayName(language: .english)

        let prioritized = places.sorted { lhs, rhs in
            if activeCity != .all {
                let lMatch = activeCity.matches(place: lhs)
                let rMatch = activeCity.matches(place: rhs)
                if lMatch != rMatch { return lMatch }
            }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        let inputs: [SaveAssistantPlaceInput] = prioritized.lazy.compactMap { place -> SaveAssistantPlaceInput? in
            let cleanName = String(place.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
            guard !cleanName.isEmpty else { return nil }
            let trimmedAddress = place.address.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanAddress = trimmedAddress.isEmpty ? nil : String(trimmedAddress.prefix(240))
            let coord = place.hasValidCoordinate ? place.coordinate : nil
            let detectedCity = LiveCityFilter.detect(address: place.address, coordinate: coord)?.displayName(language: .english)
            let trimmedNote = place.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let cleanNote = trimmedNote.isEmpty ? nil : String(trimmedNote.prefix(240))
            return SaveAssistantPlaceInput(
                id: place.id.uuidString,
                name: cleanName,
                address: cleanAddress,
                city: detectedCity,
                category: place.category.rawValue,
                status: place.status == .visited ? "visited" : "want_to_go",
                note: cleanNote
            )
        }.prefix(maxPlaces).map { $0 }

        return SaveAssistantQueryRequest(
            query: boundedQuery,
            locale: locale,
            city: cityName,
            places: inputs,
            supportsGroundingSources: true
        )
    }

    static func validatedURL(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2_048,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.user == nil, components.password == nil,
              let host = components.host, !host.isEmpty,
              let url = components.url else { return nil }
        return url.absoluteString
    }

    /// Strict public `https://` URL validator for external Google Maps grounding links.
    static func validatedPublicHTTPSURL(_ raw: String?) -> URL? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2_048,
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              components.user == nil, components.password == nil,
              let rawHost = components.host?.lowercased(), !rawHost.isEmpty,
              !rawHost.contains(":"), !rawHost.contains("[") else { return nil }

        let host = rawHost.hasSuffix(".") ? String(rawHost.dropLast()) : rawHost
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }) else { return nil }

        #if canImport(Darwin)
        var ipv4 = in_addr()
        if host.withCString({ inet_aton($0, &ipv4) }) != 0 { return nil }
        #endif

        let blockedTLDs: Set<String> = [
            "localhost", "local", "internal", "lan", "home", "test", "invalid", "arpa", "localdomain"
        ]
        if let tld = labels.last.map(String.init), blockedTLDs.contains(tld) { return nil }
        if host == "localhost" { return nil }

        return components.url
    }

    static func sanitizeGroundingPlaces(
        _ raw: [LiveAssistantGroundingPlace]?
    ) -> [LiveAssistantGroundingPlace] {
        guard let raw, !raw.isEmpty else { return [] }
        var result: [LiveAssistantGroundingPlace] = []
        result.reserveCapacity(min(raw.count, maxGroundingPlaces))
        var seenURIs = Set<String>()
        var seenPlaceIDs = Set<String>()

        for entry in raw {
            let cleanTitle = String(entry.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
            guard !cleanTitle.isEmpty,
                  let validURL = validatedPublicHTTPSURL(entry.uri) else { continue }
            let cleanURI = validURL.absoluteString
            let uriKey = cleanURI.lowercased()
            let trimmedPlaceID = entry.placeId?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanPlaceID: String? = (trimmedPlaceID?.isEmpty == false)
                ? String(trimmedPlaceID!.prefix(200))
                : nil

            if seenURIs.contains(uriKey) { continue }
            if let pidKey = cleanPlaceID?.lowercased(), seenPlaceIDs.contains(pidKey) { continue }

            seenURIs.insert(uriKey)
            if let pidKey = cleanPlaceID?.lowercased() {
                seenPlaceIDs.insert(pidKey)
            }
            result.append(LiveAssistantGroundingPlace(title: cleanTitle, uri: cleanURI, placeId: cleanPlaceID))
            if result.count >= maxGroundingPlaces { break }
        }
        return result
    }

    /// Defense-in-depth grounding: drops any `matchedPlaceId` or `taxiCard.placeId`
    /// not present in the user's real `places` array, deduplicates, and bounds output.
    static func sanitize(
        response: SaveAssistantQueryResponse,
        against places: [Place],
        language: AppLanguage,
        fallback: LiveGroundedPlaceAssistant.Result
    ) -> LiveGroundedAssistantReply {
        let placesByID = Dictionary(
            places.map { ($0.id.uuidString.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var seen = Set<UUID>()
        var groundedMatches: [Place] = []
        groundedMatches.reserveCapacity(min(response.matchedPlaceIds.count, maxReturnedMatches))
        for rawID in response.matchedPlaceIds {
            let key = rawID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let place = placesByID[key], seen.insert(place.id).inserted else { continue }
            groundedMatches.append(place)
            if groundedMatches.count >= maxReturnedMatches { break }
        }

        let groundedTaxiCard: LiveGroundedTaxiCard?
        if let card = response.taxiCard,
           let place = placesByID[card.placeId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] {
            let localName = String(card.localName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
            let localAddress = String(card.localAddress.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240))
            groundedTaxiCard = (!localName.isEmpty && !localAddress.isEmpty)
                ? LiveGroundedTaxiCard(place: place, localName: localName, localAddress: localAddress)
                : nil
        } else {
            groundedTaxiCard = nil
        }

        let cleanURL = validatedURL(response.detectedUrl)
        let cleanGroundingPlaces = sanitizeGroundingPlaces(response.groundingPlaces)
        let trimmedAnswer = String(response.answer.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxQueryLength))
        let cleanAnswer = trimmedAnswer.isEmpty ? fallback.summary(language: language) : trimmedAnswer
        let source: LiveGroundedAssistantReply.Source = response.mode == "gemini" ? .gemini : .backendFallback

        return LiveGroundedAssistantReply(
            query: fallback.query,
            answer: cleanAnswer,
            matches: groundedMatches,
            detectedURL: cleanURL,
            taxiCard: groundedTaxiCard,
            groundingPlaces: cleanGroundingPlaces,
            source: source
        )
    }

    static func fallbackReply(
        from local: LiveGroundedPlaceAssistant.Result,
        language: AppLanguage
    ) -> LiveGroundedAssistantReply {
        LiveGroundedAssistantReply(
            query: local.query,
            answer: local.summary(language: language),
            matches: Array(local.matches.prefix(maxReturnedMatches)),
            detectedURL: local.isLinkHandoff ? local.query : nil,
            taxiCard: nil,
            groundingPlaces: [],
            source: .localFallback
        )
    }

    static func resolve(
        query: String,
        places: [Place],
        language: AppLanguage,
        activeCity: LiveCityFilter,
        remote: (SaveAssistantQueryRequest) async throws -> SaveAssistantQueryResponse
    ) async throws -> LiveGroundedAssistantReply {
        let local = LiveGroundedPlaceAssistant.evaluate(query: query, in: places)
        guard let request = buildRequest(query: query, places: places, language: language, activeCity: activeCity) else {
            return fallbackReply(from: local, language: language)
        }
        do {
            let response = try await remote(request)
            try Task.checkCancellation()
            return sanitize(response: response, against: places, language: language, fallback: local)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return fallbackReply(from: local, language: language)
        }
    }
}

/// Detached far-right AI assistant sheet: calls live `POST /v0/assistant/query` (Gemini)
/// with instant local preview and seamless offline/timeout fallback, strictly grounded in real saved places.
@MainActor
struct LiveGroundedAssistantSheet: View {
    let places: [Place]
    var activeCity: LiveCityFilter = .all
    let onOpenPlace: (Place) -> Void
    let onCapture: (String?) -> Void
    let onClose: () -> Void
    var remoteQuery: @Sendable (SaveAssistantQueryRequest) async throws -> SaveAssistantQueryResponse = { request in
        try await SupabaseService.shared.queryAssistant(request)
    }

    @State private var prompt = ""
    @State private var activeQueryText: String?
    @State private var remoteReply: LiveGroundedAssistantReply?
    @State private var isQuerying = false
    @State private var queryRevision: UInt64 = 0
    @State private var inFlightTask: Task<Void, Never>?
    @State private var copiedTaxiAddress = false
    @State private var copyFeedbackTask: Task<Void, Never>?
    @FocusState private var inputFocused: Bool
    @Environment(\.appLanguageSettings) private var language

    private static let starterPrompts: [(en: String, zh: String)] = [
        ("Taipei want to go", "台北想去"),
        ("Shanghai food", "上海美食"),
        ("Unvisited cafes", "還沒去過的咖啡"),
        ("Taxi card for my next stop", "司機地址卡")
    ]

    var body: some View {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let evaluation = trimmed.isEmpty ? nil : LiveGroundedPlaceAssistant.evaluate(query: trimmed, in: places)
        let activeReply = (remoteReply?.query == trimmed) ? remoteReply : nil
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(EditsPalette.ink)
                                .frame(width: 34, height: 34).background(EditsPalette.activePill, in: Circle())
                            Text(copy("Grounded in your \(places.count) saved places. Never invents venues or saves automatically.",
                                      "僅依據你的 \(places.count) 個已收藏地點回答，不會虛構不存在的店家或自動寫入收藏。"))
                                .font(.caption).foregroundStyle(EditsPalette.muted).fixedSize(horizontal: false, vertical: true)
                        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).modifier(LiveLibraryCard())

                        if trimmed.isEmpty {
                            Text(copy("Quick questions", "快速提問")).font(.caption.weight(.semibold)).foregroundStyle(EditsPalette.muted)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], alignment: .leading, spacing: 8) {
                                ForEach(Self.starterPrompts, id: \.en) { chip in
                                    let label = copy(chip.en, chip.zh)
                                    Button { submitQuery(label) } label: {
                                        Text(label).font(.subheadline.weight(.medium))
                                            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                                            .foregroundStyle(EditsPalette.ink)
                                            .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.5))
                                    }.buttonStyle(.plain).savvyPressFeedback()
                                }
                            }
                            LiveActionRowCard(title: copy("Import a post or screenshot", "匯入貼文連結或截圖"),
                                              subtitle: copy("Extract clues to review before adding to Saved", "解析成待確認線索，確認後才加入收藏"),
                                              icon: "link.badge.plus", action: { onCapture(nil) })
                                .accessibilityIdentifier("live.ai.capture")
                        } else if let evaluation {
                            HStack(alignment: .top, spacing: 8) {
                                Text(activeReply?.answer ?? evaluation.summary(language: language.language))
                                    .font(.subheadline.weight(.semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("live.ai.summary")
                                Spacer(minLength: 4)
                                if isQuerying {
                                    ProgressView()
                                        .controlSize(.small)
                                        .accessibilityIdentifier("live.ai.loading")
                                } else if let source = activeReply?.source {
                                    Text(sourceBadge(for: source))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(EditsPalette.muted)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(EditsPalette.card, in: Capsule())
                                        .accessibilityIdentifier("live.ai.sourceBadge")
                                }
                            }

                            if let taxiCard = activeReply?.taxiCard {
                                driverTaxiCard(taxiCard)
                            }

                            let handoffURL = activeReply?.detectedURL ?? (evaluation.isLinkHandoff ? evaluation.query : nil)
                            if let handoffURL {
                                Button(action: { onCapture(handoffURL) }) {
                                    Label(copy("Open Add Clue to review link", "前往新增線索並確認連結"), systemImage: "plus.circle.fill")
                                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 46)
                                        .foregroundStyle(.white).background(EditsPalette.ink, in: Capsule())
                                }.buttonStyle(.plain).savvyPressFeedback(prominent: true).accessibilityIdentifier("live.ai.handoffCapture")
                            }

                            let displayedMatches = activeReply?.matches ?? evaluation.matches
                            if !displayedMatches.isEmpty {
                                ForEach(displayedMatches) { place in
                                    LiveActionRowCard(title: place.name, subtitle: place.address,
                                                      badge: place.status == .visited ? copy("Visited", "去過") : copy("Want to go", "想去"),
                                                      icon: place.category.iconName) { onOpenPlace(place) }
                                        .accessibilityIdentifier("live.ai.result.\(place.id.uuidString)")
                                }
                            }

                            let groundingPlaces = activeReply?.groundingPlaces ?? []
                            if !groundingPlaces.isEmpty {
                                LiveAssistantGroundingPlacesCard(
                                    places: groundingPlaces,
                                    onCaptureURL: { uri in onCapture(uri) }
                                )
                            }
                        }
                    }.padding(20)
                }.scrollDismissesKeyboard(.interactively)

                HStack(spacing: 8) {
                    Image(systemName: "sparkles").font(.system(size: 15, weight: .medium)).foregroundStyle(EditsPalette.ink).accessibilityHidden(true)
                    TextField(copy("Ask about your saved places or paste a link…", "問你的收藏地點，或貼上連結…"), text: $prompt)
                        .font(.subheadline).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($inputFocused).submitLabel(.search)
                        .onSubmit { submitQuery() }
                        .accessibilityIdentifier("live.ai.input").savvyInputFeedback()
                    if !prompt.isEmpty {
                        Button {
                            cancelPendingQuery()
                            prompt = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(EditsPalette.muted).frame(width: 30, height: 30)
                        }.buttonStyle(.plain).accessibilityLabel(copy("Clear", "清除"))

                        Button { submitQuery() } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(EditsPalette.ink, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isQuerying)
                        .accessibilityLabel(copy("Ask Savvy AI", "詢問 Savvy AI"))
                        .accessibilityIdentifier("live.ai.submit")
                    }
                }
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(EditsPalette.searchField, in: Capsule())
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
            .background(EditsPalette.canvas)
            .navigationTitle(copy("Savvy AI", "Savvy AI 助理")).navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy("Done", "完成"), action: onClose).accessibilityIdentifier("live.ai.close")
                }
            }
        }
        .tint(EditsPalette.ink).foregroundStyle(EditsPalette.ink)
        .onChange(of: prompt) { _, newValue in
            let nextTrimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if nextTrimmed != activeQueryText {
                cancelPendingQuery()
            }
        }
        .onDisappear {
            cancelPendingQuery()
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("live.ai.sheet")
    }

    private func driverTaxiCard(_ card: LiveGroundedTaxiCard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "car.fill")
                    .font(.caption.weight(.semibold))
                Text(copy("TAXI / DRIVER CARD", "司機地址卡"))
                    .font(.caption.weight(.semibold))
                    .tracking(0.6)
                Spacer()
            }
            .foregroundStyle(EditsPalette.muted)

            Text(card.localName)
                .font(.title3.weight(.bold))
                .foregroundStyle(EditsPalette.ink)
                .fixedSize(horizontal: false, vertical: true)

            Text(card.localAddress)
                .font(.body.weight(.medium))
                .foregroundStyle(EditsPalette.ink)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    copyTaxiAddress(card.localAddress)
                } label: {
                    Label(
                        copiedTaxiAddress
                            ? copy("Copied address", "已複製地址")
                            : copy("Copy address", "複製地址"),
                        systemImage: copiedTaxiAddress ? "checkmark" : "doc.on.doc"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .foregroundStyle(.white)
                    .background(EditsPalette.ink, in: Capsule())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback(prominent: true)
                .accessibilityIdentifier("live.ai.taxiCard.copy")

                Button {
                    onOpenPlace(card.place)
                } label: {
                    Text(copy("Open", "查看"))
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 42)
                        .foregroundStyle(EditsPalette.ink)
                        .background(EditsPalette.card, in: Capsule())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .accessibilityIdentifier("live.ai.taxiCard.open")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(EditsPalette.canvas, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(EditsPalette.ink, lineWidth: 1.5)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.ai.taxiCard")
    }

    private func submitQuery(_ overrideText: String? = nil) {
        if let overrideText {
            prompt = overrideText
        }
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        inputFocused = false
        inFlightTask?.cancel()
        queryRevision &+= 1
        let ticket = queryRevision
        activeQueryText = trimmed
        isQuerying = true
        copiedTaxiAddress = false
        remoteReply = nil

        let snapshotPlaces = places
        let snapshotCity = activeCity
        let snapshotLanguage = language.language
        let remote = remoteQuery

        inFlightTask = Task { @MainActor in
            do {
                let resolved = try await LiveGroundedAssistantClient.resolve(
                    query: trimmed,
                    places: snapshotPlaces,
                    language: snapshotLanguage,
                    activeCity: snapshotCity,
                    remote: remote
                )
                guard !Task.isCancelled, queryRevision == ticket else { return }
                remoteReply = resolved
                isQuerying = false
            } catch is CancellationError {
                if queryRevision == ticket { isQuerying = false }
            } catch {
                guard queryRevision == ticket else { return }
                let local = LiveGroundedPlaceAssistant.evaluate(query: trimmed, in: snapshotPlaces)
                remoteReply = LiveGroundedAssistantClient.fallbackReply(from: local, language: snapshotLanguage)
                isQuerying = false
            }
        }
    }

    private func cancelPendingQuery() {
        inFlightTask?.cancel()
        inFlightTask = nil
        queryRevision &+= 1
        activeQueryText = nil
        isQuerying = false
        remoteReply = nil
        copiedTaxiAddress = false
    }

    private func copyTaxiAddress(_ address: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = address
        #endif
        copiedTaxiAddress = true
        copyFeedbackTask?.cancel()
        copyFeedbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            copiedTaxiAddress = false
        }
    }

    private func sourceBadge(for source: LiveGroundedAssistantReply.Source) -> String {
        switch source {
        case .gemini:
            return "Gemini"
        case .backendFallback, .localFallback:
            return copy("On-device", "本機")
        }
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }
}

/// Edits-monochrome compact card list for live Google Maps grounding recommendations
/// returned alongside a Savvy AI answer. Every row has >= 44pt touch targets and hands
/// its validated HTTPS URL to Add Clue on `+` tap (never auto-saving).
@MainActor
struct LiveAssistantGroundingPlacesCard: View {
    let places: [LiveAssistantGroundingPlace]
    let onCaptureURL: (String) -> Void
    @Environment(\.appLanguageSettings) private var language

    var body: some View {
        let validRows: [(place: LiveAssistantGroundingPlace, url: URL)] = LiveGroundedAssistantClient
            .sanitizeGroundingPlaces(places)
            .compactMap { place in
                guard let url = LiveGroundedAssistantClient.validatedPublicHTTPSURL(place.uri) else { return nil }
                return (place, url)
            }
        if !validRows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "map")
                        .font(.caption.weight(.semibold))
                    Text(copy("Live from Google Maps", "Google 地圖即時推薦"))
                        .font(.caption.weight(.semibold))
                    Spacer(minLength: 4)
                    Text("Google Maps")
                        .font(.caption2)
                        .foregroundStyle(EditsPalette.muted)
                }
                .foregroundStyle(EditsPalette.muted)

                Divider()

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(validRows.enumerated()), id: \.element.place.id) { index, row in
                        HStack(spacing: 8) {
                            Link(destination: row.url) {
                                HStack(spacing: 10) {
                                    Image(systemName: "mappin.and.ellipse")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(EditsPalette.ink)
                                        .frame(width: 28, height: 28)
                                        .background(EditsPalette.searchField, in: Circle())
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: row.place.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(EditsPalette.ink)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Text(verbatim: row.url.host ?? "maps.google.com")
                                            .font(.caption2)
                                            .foregroundStyle(EditsPalette.muted)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "arrow.up.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(EditsPalette.muted)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .accessibilityIdentifier("live.ai.groundingPlace.link.\(row.place.id)")

                            Button {
                                onCaptureURL(row.place.uri)
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(EditsPalette.ink, in: Circle())
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback(prominent: true)
                            .accessibilityLabel(copy("Add \(row.place.title) to review", "將 \(row.place.title) 加入待確認線索"))
                            .accessibilityIdentifier("live.ai.groundingPlace.capture.\(row.place.id)")
                        }
                        if index < validRows.count - 1 {
                            Divider()
                                .padding(.vertical, 2)
                        }
                    }
                }

                Text(copy("Source: Google Maps · Tap + to review before saving.", "來源：Google Maps · 點選 + 可先檢視線索再加入收藏。"))
                    .font(.caption2)
                    .foregroundStyle(EditsPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(LiveLibraryCard())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("live.ai.groundingPlaces")
        }
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }
}
#endif
