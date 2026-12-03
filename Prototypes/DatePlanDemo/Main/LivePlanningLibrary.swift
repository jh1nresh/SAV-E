#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import MapKit
import SwiftUI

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
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var query = ""

    init(places: [Place], isLoading: Bool, onOpen: @escaping (Place) -> Void,
         onCapture: @escaping () -> Void, reviewCandidates: [PlaceReviewCandidate] = [],
         reviewBatchIDs: [UUID]? = nil, onOpenReview: @escaping (UUID) -> Void = { _ in },
         onClearReviewBatch: @escaping () -> Void = {}, sharedQuery: Binding<String>? = nil,
         reviewOnly: Bool = false, category: PlaceCategory? = nil,
         city: LiveCityFilter = .all, status: PlaceStatus? = nil,
         onSelectCategory: ((PlaceCategory?) -> Void)? = nil,
         onSelectStatus: ((PlaceStatus?) -> Void)? = nil,
         onClearCity: (() -> Void)? = nil,
         onClearFilters: (() -> Void)? = nil) {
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
    }

    private var activeQueryBinding: Binding<String> {
        sharedQuery ?? $query
    }

    private var searchText: String { activeQueryBinding.wrappedValue }
    private var hasActiveFilters: Bool { city != .all || category != nil || status != nil }

    private func clearSearch() {
        activeQueryBinding.wrappedValue = ""
    }

    private var review: LiveLibraryReviewProjection {
        LiveLibraryReviewProjection(candidates: reviewCandidates, batchIDs: reviewBatchIDs, query: searchText)
    }

    var body: some View {
        let collection = LiveLibraryCollection(places: places, query: searchText, regionID: nil,
                                               category: category, city: city, status: status)
        let pending = review
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(DateTheme.muted)
                    .accessibilityHidden(true)
                TextField(
                    reviewOnly
                        ? copy("Search name or address", "搜尋名稱或地址")
                        : copy("Search saved places, city, or food…", "搜尋已收藏地點、城市或食物…"),
                    text: activeQueryBinding,
                    prompt: Text(reviewOnly
                                 ? copy("Search name or address", "搜尋名稱或地址")
                                 : copy("Search saved places, city, or food…", "搜尋已收藏地點、城市或食物…"))
                        .foregroundColor(DateTheme.muted)
                )
                .font(.system(.subheadline, design: .rounded))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("live.library.search")
                .savvyInputFeedback()
                if !searchText.isEmpty {
                    Button(action: clearSearch) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(DateTheme.muted)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback()
                    .accessibilityLabel(copy("Clear search", "清除搜尋"))
                }
            }
            .padding(.leading, 16).padding(.trailing, 4).frame(minHeight: 46)
            .background(DateTheme.surface, in: Capsule())
            .overlay(Capsule().stroke(DateTheme.ink.opacity(0.08), lineWidth: 1))

            if !reviewOnly, (onSelectCategory != nil || onSelectStatus != nil || city != .all) {
                savedFilterBar
            }

            VStack(alignment: .leading, spacing: 12) {
                if reviewOnly {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if reviewBatchIDs == nil {
                                Text(copy("To review", "待確認"))
                                    .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                                Text(copy("Check these clues before adding them to Saved.", "確認這些線索後，才會加入收藏。"))
                                    .font(.subheadline).foregroundStyle(DateTheme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            reviewSection(pending)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                if isLoading {
                    ProgressView(copy("Loading saved places…", "載入收藏…"))
                        .font(.system(.subheadline, design: .rounded)).padding(.vertical, 16)
                        .frame(maxWidth: .infinity)
                }
                if collection.matches.isEmpty && !isLoading {
                    emptyState
                } else {
                    gallery(collection)
                }
                }
            }.padding(.bottom, 8)

            if sharedQuery == nil {
                Button(action: onCapture) {
                    Label(dynamicTypeSize.isAccessibilitySize ? copy("Add", "新增") : copy("Add from a post or screenshot", "從貼文或截圖新增"),
                          systemImage: "plus")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 52)
                        .padding(.horizontal, 16).padding(.vertical, 4)
                        .foregroundStyle(DateTheme.actionInk).background(DateTheme.action, in: Capsule())
                }
                .savvyPressFeedback(prominent: true)
                .accessibilityLabel(copy("Add from a post or screenshot", "從貼文或截圖新增"))
                .accessibilityIdentifier("live.library.add")
            }
        }
        .foregroundStyle(DateTheme.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.library")
    }

    private func gallery(_ collection: LiveLibraryCollection) -> some View {
        let entries = Dictionary(collection.matches.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let items = collection.matches.map { entry -> SavedGalleryItem in
            let source = LiveSavedPlaceCoverSource.resolve(entry.place)
            let bundled: LiveBundledBusinessPhoto?
            if case .business(.bundled(let local)) = source { bundled = local }
            else { bundled = nil }
            return SavedGalleryItem(
                id: entry.id,
                title: entry.place.name.isEmpty ? copy("Untitled saved place", "未命名收藏") : entry.place.name,
                regionName: entry.region?.name,
                location: entry.location,
                symbol: entry.place.category.iconName, photoURL: source.url,
                aspectRatio: bundled?.aspectRatio ?? 1.08,
                photoCredit: bundled?.credit, photoSource: bundled?.original,
                markedVisited: entry.place.status == .visited,
                photoKindLabel: source.isSavedSource ? copy("Saved source image", "收藏來源圖片")
                    : source.isPostPreview ? copy("Original post preview image", "原文預覽圖片") : nil)
        }
        return SavedGalleryWall(items: items,
            palette: SavedGalleryPalette(canvas: SaveBrandUI.canvas, surface: SaveBrandUI.surface,
                                         ink: SaveBrandUI.ink, muted: SaveBrandUI.muted,
                                         accent: SaveBrandUI.accent, pink: SaveBrandUI.soft),
            drawsBackdrop: false, chinese: copy("en", "zh") == "zh",
            onOpen: { id in
                // Resolve against the current account's collection before opening.
                if let entry = entries[id] { onOpen(entry.place) }
            }, photo: { item in
                if let entry = entries[item.id] { LiveSavedPlaceCover(place: entry.place) }
            })
    }

    private func reviewSection(_ projection: LiveLibraryReviewProjection) -> some View {
        return VStack(alignment: .leading, spacing: 10) {
            if reviewBatchIDs != nil {
                Text(copy("To review", "待確認"))
                    .font(.system(.headline, design: .rounded)).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("live.library.review.heading")
                VStack(alignment: .leading, spacing: 4) {
                    Label(copy("This capture · review before saving", "本次線索 · 確認後才會收藏"), systemImage: "magnifyingglass")
                        .font(.system(.subheadline, design: .rounded)).foregroundStyle(DateTheme.muted)
                    Button(copy("Show all to review", "顯示全部待確認")) {
                        onClearReviewBatch()
                    }
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .frame(minHeight: 44).foregroundStyle(DateTheme.blue)
                        .accessibilityIdentifier("live.library.review.showAll")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("live.library.review.batch")
            }
            if projection.matches.isEmpty {
                Text(isLoading ? copy("Loading clues…", "載入線索…") : reviewEmptyCopy(projection.emptyState))
                    .font(.system(.subheadline, design: .rounded)).foregroundStyle(DateTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("live.library.review.empty")
                if projection.emptyState == .noSearchMatches {
                    Button(copy("Clear search", "清除搜尋"), action: clearSearch)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .frame(minHeight: 44).foregroundStyle(DateTheme.blue)
                        .accessibilityIdentifier("live.library.review.clearSearch")
                }
            } else {
                ForEach(projection.matches) { candidate in
                    let id = candidate.id
                    Button { onOpenReview(id) } label: { LiveLibraryReviewRow(candidate: candidate) }
                        .savvyPressFeedback()
                        .accessibilityHint(copy("Open this clue to check it before saving", "打開線索，確認後才會收藏"))
                        .accessibilityIdentifier("live.library.review.\(id.uuidString)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.library.review")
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
                .font(.system(.title2, design: .rounded)).foregroundStyle(DateTheme.muted)
                .accessibilityHidden(true)
            Text(places.isEmpty
                 ? copy("Your collection starts here", "從第一個收藏開始")
                 : copy("No matching saved places", "沒有符合的收藏"))
                .font(.system(.headline, design: .rounded))
            Text(places.isEmpty
                 ? copy("Add a clue from a post or screenshot, then confirm the place.", "從貼文或截圖加入線索，再確認地點。")
                 : copy("Try another keyword or clear the filters above.", "試試其他關鍵字，或清除上方的篩選條件。"))
                .font(.system(.subheadline, design: .rounded)).foregroundStyle(DateTheme.muted)
            if !searchText.isEmpty {
                Button(copy("Clear search", "清除搜尋"), action: clearSearch)
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .frame(minHeight: 44).foregroundStyle(DateTheme.blue)
            }
            if hasActiveFilters, let onClearFilters {
                Button(copy("Clear filters", "清除篩選"), action: onClearFilters)
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .frame(minHeight: 44).foregroundStyle(DateTheme.blue)
                    .accessibilityIdentifier("live.library.clearFilters")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20).modifier(LiveLibraryCard())
    }


    @ViewBuilder
    private var savedFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if city != .all {
                    Button { onClearCity?() } label: {
                        HStack(spacing: 4) {
                            Text(city.displayName(language: language.language))
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .foregroundStyle(DateTheme.ink)
                        .background(SaveBrandUI.darkTabFill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(copy("Clear city filter", "清除城市篩選"))
                }
                if let onSelectCategory {
                    Menu {
                        Button { onSelectCategory(nil) } label: {
                            if category == nil {
                                Label(copy("All categories", "全部分類"), systemImage: "checkmark")
                            } else {
                                Text(copy("All categories", "全部分類"))
                            }
                        }
                        ForEach(PlaceCategory.allCases, id: \.self) { option in
                            Button { onSelectCategory(option) } label: {
                                if category == option {
                                    Label(option.displayName(language: language.language), systemImage: "checkmark")
                                } else {
                                    Label(option.displayName(language: language.language), systemImage: option.iconName)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: category?.iconName ?? "square.grid.2x2")
                                .font(.caption2.weight(.semibold))
                            Text(category?.displayName(language: language.language) ?? copy("Category", "分類"))
                                .font(.caption.weight(.semibold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .foregroundStyle(DateTheme.ink)
                        .background(category != nil ? SaveBrandUI.darkTabFill : DateTheme.surface, in: Capsule())
                        .overlay(Capsule().stroke(DateTheme.ink.opacity(0.08), lineWidth: 1))
                    }
                    .accessibilityIdentifier("live.filter.category")
                }
                if let onSelectStatus {
                    savedStatusChip(title: copy("All", "全部"), isSelected: status == nil, id: "live.filter.status.all") { onSelectStatus(nil) }
                    savedStatusChip(title: copy("Want to go", "想去"), isSelected: status == .wantToGo, id: "live.filter.status.wantToGo") { onSelectStatus(.wantToGo) }
                    savedStatusChip(title: copy("Visited", "去過"), isSelected: status == .visited, id: "live.filter.status.visited") { onSelectStatus(.visited) }
                }
                if hasActiveFilters, let onClearFilters {
                    Button(copy("Reset", "清除"), action: onClearFilters)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DateTheme.muted)
                        .padding(.horizontal, 8).frame(minHeight: 34)
                        .accessibilityIdentifier("live.library.clearFilters")
                }
            }
        }
    }

    private func savedStatusChip(title: String, isSelected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12).frame(minHeight: 34)
                .foregroundStyle(isSelected ? DateTheme.ink : DateTheme.muted)
                .background(isSelected ? SaveBrandUI.darkTabFill : DateTheme.surface, in: Capsule())
                .overlay(Capsule().stroke(DateTheme.ink.opacity(isSelected ? 0.16 : 0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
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
                .foregroundStyle(DateTheme.blue).frame(width: 44, height: 44)
                .background(DateTheme.soft, in: RoundedRectangle(cornerRadius: 14)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(candidate.name.isEmpty ? language.localized(english: "Untitled clue", traditionalChinese: "未命名線索") : candidate.name)
                    .font(.system(.headline, design: .rounded))
                Text(state.title(language)).font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(DateTheme.blue)
                if !candidate.address.isEmpty {
                    Text(candidate.address).font(.system(.subheadline, design: .rounded)).foregroundStyle(DateTheme.muted)
                }
                if let handle = SaveSourceHandle.resolved(candidate.sourceHandle) {
                    Text(handle).font(.system(.caption, design: .rounded)).foregroundStyle(DateTheme.muted)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
            Image(systemName: "chevron.right").font(.system(.caption, weight: .semibold))
                .foregroundStyle(DateTheme.muted).padding(.top, 4).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .padding(16).modifier(LiveLibraryCard()).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Privacy-safe shareable profile summary derived strictly from real confirmed saved places.
/// Never exports private personal notes, exact coordinates, account subjects, or auth tokens.
enum LiveProfileShareSummary {
    static func text(places: [Place], language: AppLanguage) -> String {
        let sorted = places.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        let cities = LiveTripCitySummary.build(from: sorted).map { $0.city.displayName(language: language) }
        let visited = sorted.filter { $0.status == .visited }.count
        let highlights = sorted.prefix(5).compactMap { place -> String? in
            let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
        if sorted.isEmpty {
            return language == .english
                ? "Exploring places on Savvy — come share your favorite spots with me!"
                : "我正在 Savvy 整理我的城市地圖與收藏地點，歡迎跟我分享你的口袋名單！"
        }
        var lines: [String] = []
        if language == .english {
            lines.append("My Savvy Map · \(sorted.count) saved places (\(visited) visited)")
            if !cities.isEmpty {
                lines.append("Cities: \(cities.joined(separator: " · "))")
            }
            if !highlights.isEmpty {
                lines.append("Highlights: \(highlights.joined(separator: ", "))")
            }
        } else {
            lines.append("我的 Savvy 地圖 · \(sorted.count) 個已收藏地點（去過 \(visited) 間）")
            if !cities.isEmpty {
                lines.append("城市：\(cities.joined(separator: " · "))")
            }
            if !highlights.isEmpty {
                lines.append("精選地點：\(highlights.joined(separator: "、"))")
            }
        }
        return lines.joined(separator: "\n")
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
         onOpenReviewInbox: (() -> Void)? = nil,
         onManageTrips: (() -> Void)? = nil,
         onOpenLibrary: @escaping () -> Void, onOpenAccount: @escaping () -> Void) {
        self.places = places
        self.pendingReviewCount = pendingReviewCount
        self.activeTripTitle = activeTripTitle
        self.activeTripShareURL = activeTripShareURL
        self.onOpenReviewInbox = onOpenReviewInbox
        self.onManageTrips = onManageTrips
        self.onOpenLibrary = onOpenLibrary
        self.onOpenAccount = onOpenAccount
    }

    private var visitedCount: Int { places.filter { $0.status == .visited }.count }
    private var shareSummary: String { LiveProfileShareSummary.text(places: places, language: language.language) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().fill(SaveBrandUI.soft)
                            Image(systemName: "person.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(SaveBrandUI.accent)
                        }
                        .frame(width: 52, height: 52)
                        .overlay(Circle().stroke(SaveBrandUI.accent.opacity(0.14), lineWidth: 1))
                        .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(copy("Your place archive", "你的地點檔案"))
                                .font(.system(.title3, design: .rounded, weight: .bold))
                            Text(copy("Saved places, including the ones still on your list.", "已收藏的地方，包含還沒出發的那些。"))
                                .font(.system(.subheadline, design: .rounded)).foregroundStyle(DateTheme.muted)
                        }
                    }

                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 16) { counts }
                    } else {
                        HStack(alignment: .top, spacing: 16) { counts }
                    }

                    HStack(spacing: 10) {
                        ShareLink(item: shareSummary,
                                  subject: Text(copy("My Savvy Map", "我的 Savvy 地圖"))) {
                            Label(copy("Share profile", "分享個人檔案"), systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(DateTheme.actionInk)
                                .background(DateTheme.action, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("live.passport.shareProfile")

                        if let activeTripShareURL {
                            ShareLink(item: activeTripShareURL,
                                      subject: Text(activeTripTitle ?? copy("Savvy Trip", "Savvy 共同旅程"))) {
                                Label(copy("Share trip", "分享旅程"), systemImage: "link")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(DateTheme.ink)
                                    .background(DateTheme.soft, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("live.passport.shareTrip")
                        } else if let onManageTrips {
                            Button(action: onManageTrips) {
                                Label(copy("Share trip", "分享旅程"), systemImage: "person.2")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(DateTheme.ink)
                                    .background(DateTheme.soft, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback()
                            .accessibilityIdentifier("live.passport.shareTrip")
                        }
                    }

                    Text(copy("Visited counts reflect your saved status. Private notes are never included when sharing.",
                              "去過數量依收藏標記計算；分享時不會包含你的私人筆記。"))
                        .font(.system(.caption, design: .rounded)).foregroundStyle(DateTheme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(20).modifier(LiveLibraryCard())

                if pendingReviewCount > 0, let onOpenReviewInbox {
                    archiveLink(title: copy("To review (\(pendingReviewCount))", "待確認 (\(pendingReviewCount))"),
                                detail: copy("Check imported clues before adding them to Saved", "確認匯入的線索後，才會加入收藏"),
                                icon: "tray.full", action: onOpenReviewInbox)
                        .accessibilityIdentifier("live.passport.review")
                }
                if let onManageTrips {
                    archiveLink(title: copy("Shared trips & invites", "共同旅程與邀請連結"),
                                detail: activeTripTitle.map { copy("Active: \($0)", "目前清單：\($0)") }
                                    ?? copy("Create a trip list or share an invite link with friends", "建立共同旅程清單或產生朋友邀請連結"),
                                icon: "suitcase.fill", action: onManageTrips)
                        .accessibilityIdentifier("live.passport.trips")
                }
                archiveLink(title: copy("Open saved places", "查看收藏"),
                            detail: copy("Browse every place in your collection", "查看你存下的每個地方"),
                            icon: "bookmark.fill", action: onOpenLibrary)
                    .accessibilityIdentifier("live.passport.library")
                archiveLink(title: copy("Account settings", "帳號設定"),
                            detail: copy("Profile, sign out and account controls", "個人資料、登出與帳號管理"),
                            icon: "person.crop.circle", action: onOpenAccount)
                    .accessibilityIdentifier("live.passport.account")
            }.padding(.vertical, 8)
        }
        .scrollIndicators(.hidden).foregroundStyle(DateTheme.ink)
        .accessibilityIdentifier("live.passport")
    }

    @ViewBuilder private var counts: some View {
        archiveCount(places.count, title: copy("Saved places", "已收藏"))
        archiveCount(visitedCount, title: copy("Marked visited", "標記去過"))
    }

    private func archiveCount(_ count: Int, title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(count, format: .number).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
            Text(title).font(.system(.subheadline, design: .rounded)).foregroundStyle(DateTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func archiveLink(title: String, detail: String, icon: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(.title3, design: .rounded))
                    .foregroundStyle(DateTheme.blue).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(.headline, design: .rounded))
                    Text(detail).font(.system(.subheadline, design: .rounded)).foregroundStyle(DateTheme.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(.caption, weight: .semibold))
                    .foregroundStyle(DateTheme.muted).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(16).modifier(LiveLibraryCard()).contentShape(Rectangle())
        }.savvyPressFeedback()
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
            if Self.localityCache.count >= 2_000 { Self.localityCache.removeAll(keepingCapacity: true) }
            Self.localityCache[address] = (resolvedRegion, resolvedLocation)
            region = resolvedRegion
            location = resolvedLocation
        }

        private static func taiwanMunicipality(in address: String) -> Range<String.Index>? {
            let prefix = address.range(of: #"^(?:\d{3,6}\s*)?(?:台灣|台湾)?\s*"#,
                                       options: .regularExpression)
            let remainder = address[(prefix?.upperBound ?? address.startIndex)...]
            return remainder.range(
                of: #"^(?:台北市|新北市|基隆市|桃園市|新竹[市縣]|苗栗縣|台中市|彰化縣|南投縣|雲林縣|嘉義[市縣]|台南市|高雄市|屏東縣|宜蘭縣|花蓮縣|台東縣|澎湖縣|金門縣|連江縣)"#,
                options: .regularExpression
            )
        }

        private static func locationLabel(_ city: String, remainder: Substring) -> String {
            guard let district = remainder.range(of: #"^\s*[\p{Han}]{1,5}?[區区鄉乡鎮镇市]"#,
                                                  options: .regularExpression) else { return city }
            return city + " · " + remainder[district].trimmingCharacters(in: .whitespacesAndNewlines)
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
        content.background(DateTheme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(DateTheme.ink.opacity(0.06)))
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
        let cities: [LiveCityFilter] = [.taipei, .shanghai, .beijing]
        return cities.compactMap { city in
            let matching = places.filter { city.matches(place: $0) }
            guard !matching.isEmpty else { return nil }
            let visited = matching.filter { $0.status == .visited }.count
            return Self(city: city, totalCount: matching.count, visitedCount: visited)
        }
        .sorted { lhs, rhs in
            if lhs.totalCount != rhs.totalCount { return lhs.totalCount > rhs.totalCount }
            return lhs.city.rawValue < rhs.city.rawValue
        }
    }
}

/// Tab 1 (`旅程` / Trips): calm Edits-inspired project & city collection surface.
/// Shows only real collaborative lists and real city groupings from confirmed saves.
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
        let isCompletelyEmpty = outing.lists.isEmpty && citySummaries.isEmpty && !outing.isLoading && !isLoadingPlaces
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if pendingReviewCount > 0 {
                    Button(action: onOpenReviewInbox) {
                        HStack(spacing: 12) {
                            Image(systemName: "tray.full.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(SaveBrandUI.accent)
                                .frame(width: 38, height: 38)
                                .background(SaveBrandUI.soft, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(copy("To review (\(pendingReviewCount))", "待確認線索 (\(pendingReviewCount))"))
                                    .font(.subheadline.weight(.semibold))
                                Text(copy("Check imported clues before adding to Saved", "確認匯入的線索後才會加入收藏"))
                                    .font(.caption).foregroundStyle(DateTheme.muted)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold)).foregroundStyle(DateTheme.muted)
                        }
                        .padding(14)
                        .modifier(LiveLibraryCard())
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback()
                    .accessibilityIdentifier("live.trips.reviewBanner")
                }

                if isCompletelyEmpty {
                    emptyState
                } else {
                    if !citySummaries.isEmpty {
                        cityCollectionsSection(citySummaries)
                    }
                    sharedTripsSection
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 92)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(DateTheme.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.trips")
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle().fill(SaveBrandUI.soft)
                Image(systemName: "bookmark.circle.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(SaveBrandUI.accent)
            }
            .frame(width: 68, height: 68)
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(copy("Organize your place lists", "整理你的地點清單"))
                    .font(.system(.title3, design: .rounded, weight: .bold))
                Text(copy("Saved places group automatically by city, or you can create or join a shared list.",
                          "確認收藏地點後會自動依城市整理，也可以建立或加入共同清單。"))
                    .font(.subheadline)
                    .foregroundStyle(DateTheme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
            }

            HStack(spacing: 10) {
                Button(action: onCapture) {
                    Label(copy("Add clue", "新增線索"), systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18).frame(minHeight: 44)
                        .foregroundStyle(DateTheme.actionInk)
                        .background(DateTheme.action, in: Capsule())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback(prominent: true)

                Button(action: onManageTrips) {
                    Label(copy("Shared lists", "共同清單"), systemImage: "person.2")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .foregroundStyle(DateTheme.ink)
                        .background(DateTheme.surface, in: Capsule())
                        .overlay(Capsule().stroke(DateTheme.ink.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .accessibilityIdentifier("live.trips.new")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .padding(.horizontal, 20)
    }

    private var sharedTripsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(copy("Shared lists", "共同清單"))
                    .font(.system(.headline, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onManageTrips) {
                    Label(copy("New / Join", "新增・加入"), systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .foregroundStyle(DateTheme.ink)
                        .background(DateTheme.surface, in: Capsule())
                        .overlay(Capsule().stroke(DateTheme.ink.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .accessibilityIdentifier("live.trips.manage")
            }

            if outing.isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(copy("Loading shared lists…", "讀取共同清單…"))
                        .font(.subheadline).foregroundStyle(DateTheme.muted)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(LiveLibraryCard())
            } else if outing.lists.isEmpty {
                Button(action: onManageTrips) {
                    HStack(spacing: 14) {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(SaveBrandUI.accent)
                            .frame(width: 44, height: 44)
                            .background(SaveBrandUI.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(copy("Share a place list", "建立或加入共同清單"))
                                .font(.subheadline.weight(.semibold))
                            Text(copy("Collect places with friends or join with an invite code", "和朋友整理同份地點清單，或輸入邀請碼"))
                                .font(.caption).foregroundStyle(DateTheme.muted)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold)).foregroundStyle(DateTheme.muted)
                    }
                    .padding(16)
                    .modifier(LiveLibraryCard())
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .accessibilityIdentifier("live.trips.createCard")
            } else {
                VStack(spacing: 10) {
                    ForEach(outing.lists) { list in
                        let isSelected = outing.selectedListID == list.id
                        HStack(spacing: 12) {
                            Button { onOpenListOnMap(list.id) } label: {
                                HStack(spacing: 14) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(isSelected ? DateTheme.action : SaveBrandUI.soft)
                                        Image(systemName: "map.fill")
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundStyle(isSelected ? DateTheme.actionInk : SaveBrandUI.accent)
                                    }
                                    .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(list.title)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        Text(copy("\(list.itemCount) places", "\(list.itemCount) 個地點"))
                                            .font(.caption).foregroundStyle(DateTheme.muted)
                                    }
                                    Spacer(minLength: 4)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback()

                            if isSelected, let shareURL = outing.shareURL {
                                ShareLink(item: shareURL, subject: Text(list.title)) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(DateTheme.ink)
                                        .frame(width: 40, height: 40)
                                        .background(DateTheme.soft, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(copy("Share \(list.title)", "分享 \(list.title)"))
                            } else {
                                Button(action: onManageTrips) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(DateTheme.muted)
                                        .frame(width: 40, height: 40)
                                        .background(DateTheme.soft.opacity(0.7), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(copy("Share or manage \(list.title)", "分享或管理 \(list.title)"))
                            }
                        }
                        .padding(14)
                        .modifier(LiveLibraryCard())
                        .accessibilityIdentifier("live.trips.list.\(list.id.uuidString)")
                    }
                }
            }
        }
    }

    private func cityCollectionsSection(_ summaries: [LiveTripCitySummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(copy("By city", "城市收藏"))
                .font(.system(.headline, design: .rounded))
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 10) {
                ForEach(summaries) { summary in
                    HStack(spacing: 14) {
                        Button { onOpenCityOnMap(summary.city) } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(DateTheme.soft)
                                    Image(systemName: "building.2.fill")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(DateTheme.blue)
                                }
                                .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(summary.city.displayName(language: language.language))
                                        .font(.subheadline.weight(.semibold))
                                    Text(copy("\(summary.totalCount) saved · \(summary.wantToGoCount) want to go · \(summary.visitedCount) visited",
                                              "\(summary.totalCount) 間收藏 · 想去 \(summary.wantToGoCount) · 去過 \(summary.visitedCount)"))
                                        .font(.caption).foregroundStyle(DateTheme.muted)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .savvyPressFeedback()

                        Button { onOpenCityInSaved(summary.city) } label: {
                            Image(systemName: "bookmark")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(DateTheme.muted)
                                .frame(width: 40, height: 40)
                                .background(DateTheme.soft.opacity(0.7), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(copy("View \(summary.city.displayName(language: language.language)) in Saved",
                                                 "在收藏查看 \(summary.city.displayName(language: language.language))"))
                    }
                    .padding(14)
                    .modifier(LiveLibraryCard())
                    .accessibilityIdentifier("live.trips.city.\(summary.city.rawValue)")
                }
            }
        }
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }
}

/// Deterministic, strictly grounded Savvy AI query helper.
/// Answers ONLY from the user's real confirmed `places` array and never fabricates venues
/// or silently confirms links/saves.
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

    private static let linkIndicators = [
        "http://", "https://", "instagram.com", "threads.net", "threads.com",
        "xiaohongshu.com", "xhslink.com", "maps.app.goo.gl", "maps.apple.com", "tiktok.com"
    ]

    private static let cityTokens: [(LiveCityFilter, [String])] = [
        (.taipei, ["台北市", "新北市", "基隆市", "台北", "臺北", "新北", "基隆", "taipei", "keelung"]),
        (.shanghai, ["上海市", "上海", "shanghai"]),
        (.beijing, ["北京市", "北京", "beijing", "peking"])
    ]

    private static let categoryTokens: [(PlaceCategory, [String])] = [
        (.cafe, ["咖啡廳", "咖啡店", "咖啡館", "下午茶", "甜點店", "烘焙坊", "麵包店", "咖啡", "甜點", "烘焙", "麵包",
                 "coffee shops", "coffee shop", "bakeries", "desserts", "coffees", "cafes", "bakery", "dessert", "coffee", "cafe"]),
        (.food, ["早午餐", "美食", "餐廳", "晚餐", "午餐", "早餐", "拉麵", "火鍋", "小吃", "吃",
                 "restaurants", "restaurant", "dinners", "lunches", "brunch", "dinner", "lunch", "ramen", "foods", "food"]),
        (.bar, ["調酒吧", "酒吧", "微醺", "調酒", "夜生活", "cocktails", "cocktail", "bars", "pubs", "bar", "pub", "wine"]),
        (.attraction, ["美術館", "博物館", "景點", "散步", "展覽", "公園",
                       "attractions", "attraction", "museums", "museum", "sights", "sight", "parks", "park"]),
        (.shopping, ["選物店", "逛街", "選物", "書店", "購物", "市集",
                     "bookstores", "bookstore", "shopping", "markets", "market", "shops", "shop"]),
        (.stay, ["住宿", "飯店", "旅館", "民宿", "酒店", "hotels", "hotel", "stays", "stay"])
    ]

    private static let wantTokens = [
        "還沒去過", "沒有去過", "未去過", "想去", "還沒去", "未去", "口袋名單",
        "want to go", "unvisited", "wishlist", "want"
    ]
    private static let visitedTokens = [
        "已經去過", "已造訪", "去過", "已去", "回訪",
        "visited", "been"
    ]

    private static func consumeMatch(from text: inout String, tokens: [String]) -> Bool {
        let sortedTokens = tokens.sorted { $0.count > $1.count }
        for token in sortedTokens {
            let isASCII = token.unicodeScalars.allSatisfy(\.isASCII)
            if isASCII {
                let pattern = "\\b" + NSRegularExpression.escapedPattern(for: token) + "\\b"
                if let range = text.range(of: pattern, options: .regularExpression) {
                    text.replaceSubrange(range, with: " ")
                    return true
                }
            } else if let range = text.range(of: token) {
                text.replaceSubrange(range, with: " ")
                return true
            }
        }
        return false
    }

    static func evaluate(query: String, in places: [Place]) -> Result {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.replacingOccurrences(of: "臺", with: "台")
        let lower = normalized.lowercased()

        if linkIndicators.contains(where: { lower.contains($0) }) {
            return Result(query: trimmed, detectedCity: nil, detectedCategory: nil, detectedStatus: nil,
                          keywords: [], matches: [], isLinkHandoff: true, totalSavedCount: places.count)
        }

        var working = lower
        var detectedCity: LiveCityFilter?
        for (city, tokens) in cityTokens {
            if consumeMatch(from: &working, tokens: tokens) {
                detectedCity = city
                break
            }
        }

        var detectedCategory: PlaceCategory?
        for (category, tokens) in categoryTokens {
            if consumeMatch(from: &working, tokens: tokens) {
                detectedCategory = category
                break
            }
        }

        var detectedStatus: PlaceStatus?
        if consumeMatch(from: &working, tokens: wantTokens) {
            detectedStatus = .wantToGo
        } else if consumeMatch(from: &working, tokens: visitedTokens) {
            detectedStatus = .visited
        }

        // Remove common Chinese/English filler words so structured queries & starter prompts match cleanly.
        let stopWords: Set<String> = [
            "的", "有", "嗎", "推薦", "找", "查", "幫我", "看看", "哪些", "地方", "地點", "店",
            "in", "at", "for", "my", "the", "a", "an", "find", "show", "me",
            "places", "place", "spots", "spot", "favorites", "favorite", "saved", "to", "go"
        ]
        for filler in ["幫我找", "幫我看", "有哪些", "有什麼", "地點", "地方", "推薦", "的"] {
            working = working.replacingOccurrences(of: filler, with: " ")
        }
        let keywords = working
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !stopWords.contains($0) }

        let sorted = places.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }

        let matched = sorted.filter { place in
            if let city = detectedCity, !city.matches(place: place) { return false }
            if let category = detectedCategory, place.category != category { return false }
            if let status = detectedStatus, place.status != status { return false }
            for token in keywords {
                let inName = place.name.localizedStandardContains(token)
                let inAddress = place.address.localizedStandardContains(token)
                let inNote = place.note?.localizedStandardContains(token) ?? false
                if !(inName || inAddress || inNote) { return false }
            }
            return true
        }

        return Result(
            query: trimmed,
            detectedCity: detectedCity,
            detectedCategory: detectedCategory,
            detectedStatus: detectedStatus,
            keywords: keywords,
            matches: matched,
            isLinkHandoff: false,
            totalSavedCount: places.count
        )
    }
}

/// Detached far-right AI assistant sheet: strictly grounded in the user's real saved places.
@MainActor
struct LiveGroundedAssistantSheet: View {
    let places: [Place]
    let onOpenPlace: (Place) -> Void
    let onCapture: () -> Void
    let onClose: () -> Void
    @State private var prompt = ""
    @FocusState private var inputFocused: Bool
    @Environment(\.appLanguageSettings) private var language

    private var starterPrompts: [(en: String, zh: String)] {
        [
            ("Taipei want to go", "台北想去"),
            ("Shanghai food", "上海美食"),
            ("Unvisited cafes", "還沒去過的咖啡"),
            ("Visited favorites", "去過的地點")
        ]
    }

    var body: some View {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let evaluation = trimmed.isEmpty ? nil : LiveGroundedPlaceAssistant.evaluate(query: trimmed, in: places)
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(SaveBrandUI.accent)
                                .frame(width: 34, height: 34)
                                .background(SaveBrandUI.soft, in: Circle())
                            Text(copy("Grounded in your \(places.count) saved places. Never invents venues or saves automatically.",
                                      "僅依據你的 \(places.count) 個已收藏地點回答，不會虛構不存在的店家或自動寫入收藏。"))
                                .font(.caption)
                                .foregroundStyle(DateTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .modifier(LiveLibraryCard())

                        if trimmed.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(copy("Quick questions", "快速提問"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(DateTheme.muted)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], alignment: .leading, spacing: 8) {
                                    ForEach(starterPrompts, id: \.en) { chip in
                                        let label = copy(chip.en, chip.zh)
                                        Button {
                                            prompt = label
                                        } label: {
                                            Text(label)
                                                .font(.subheadline.weight(.medium))
                                                .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                                                .foregroundStyle(DateTheme.ink)
                                                .background(DateTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(DateTheme.ink.opacity(0.08)))
                                        }
                                        .buttonStyle(.plain)
                                        .savvyPressFeedback()
                                    }
                                }
                            }

                            Button(action: onCapture) {
                                HStack(spacing: 12) {
                                    Image(systemName: "link.badge.plus")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(DateTheme.blue)
                                        .frame(width: 40, height: 40)
                                        .background(DateTheme.soft, in: Circle())
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(copy("Import a post or screenshot", "匯入貼文連結或截圖"))
                                            .font(.subheadline.weight(.semibold))
                                        Text(copy("Extract clues to review before adding to Saved", "解析成待確認線索，確認後才加入收藏"))
                                            .font(.caption).foregroundStyle(DateTheme.muted)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold)).foregroundStyle(DateTheme.muted)
                                }
                                .padding(14)
                                .modifier(LiveLibraryCard())
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback()
                            .accessibilityIdentifier("live.ai.capture")
                        } else if let evaluation {
                            Text(evaluation.summary(language: language.language))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DateTheme.ink)
                                .accessibilityIdentifier("live.ai.summary")

                            if evaluation.isLinkHandoff {
                                Button(action: onCapture) {
                                    Label(copy("Open Add Clue to review link", "前往新增線索並確認連結"), systemImage: "plus.circle.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                        .foregroundStyle(DateTheme.actionInk)
                                        .background(DateTheme.action, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .savvyPressFeedback(prominent: true)
                                .accessibilityIdentifier("live.ai.handoffCapture")
                            } else {
                                VStack(spacing: 10) {
                                    ForEach(evaluation.matches) { place in
                                        Button { onOpenPlace(place) } label: {
                                            HStack(spacing: 12) {
                                                Image(systemName: place.category.iconName)
                                                    .font(.system(size: 17, weight: .semibold))
                                                    .foregroundStyle(DateTheme.blue)
                                                    .frame(width: 42, height: 42)
                                                    .background(DateTheme.soft, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(place.name)
                                                        .font(.subheadline.weight(.semibold))
                                                        .lineLimit(1)
                                                    if !place.address.isEmpty {
                                                        Text(place.address)
                                                            .font(.caption)
                                                            .foregroundStyle(DateTheme.muted)
                                                            .lineLimit(1)
                                                    }
                                                    Text(place.status == .visited
                                                         ? copy("Visited", "去過")
                                                         : copy("Want to go", "想去"))
                                                        .font(.caption2.weight(.medium))
                                                        .foregroundStyle(DateTheme.blue)
                                                }
                                                Spacer(minLength: 4)
                                                Image(systemName: "chevron.right")
                                                    .font(.caption.weight(.semibold)).foregroundStyle(DateTheme.muted)
                                            }
                                            .padding(14)
                                            .modifier(LiveLibraryCard())
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .savvyPressFeedback()
                                        .accessibilityIdentifier("live.ai.result.\(place.id.uuidString)")
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                }
                .scrollDismissesKeyboard(.interactively)

                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(SaveBrandUI.accent)
                        .accessibilityHidden(true)
                    TextField(copy("Ask about your saved places or paste a link…", "問你的收藏地點，或貼上連結…"),
                              text: $prompt)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($inputFocused)
                        .submitLabel(.search)
                        .accessibilityIdentifier("live.ai.input")
                        .savvyInputFeedback()
                    if !prompt.isEmpty {
                        Button { prompt = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(DateTheme.muted)
                                .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(copy("Clear", "清除"))
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .background(DateTheme.surface, in: Capsule())
                .overlay(Capsule().stroke(DateTheme.ink.opacity(0.08), lineWidth: 1))
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .navigationTitle(copy("Savvy AI", "Savvy AI 助理"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy("Done", "完成"), action: onClose)
                        .accessibilityIdentifier("live.ai.close")
                }
            }
        }
        .tint(DateTheme.blue)
        .foregroundStyle(DateTheme.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.ai.sheet")
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }
}
#endif
