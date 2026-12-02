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
        self.onClearFilters = onClearFilters
        self.reviewOnly = reviewOnly
    }

    private var searchText: String { sharedQuery?.wrappedValue ?? query }
    private var hasActiveFilters: Bool { city != .all || category != nil || status != nil }

    private func clearSearch() {
        if let sharedQuery { sharedQuery.wrappedValue = "" }
        else { query = "" }
    }

    private var review: LiveLibraryReviewProjection {
        LiveLibraryReviewProjection(candidates: reviewCandidates, batchIDs: reviewBatchIDs, query: searchText)
    }

    var body: some View {
        let collection = LiveLibraryCollection(places: places, query: searchText, regionID: nil,
                                               category: category, city: city, status: status)
        let pending = review
        VStack(spacing: 12) {
            if sharedQuery == nil {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(DateTheme.muted)
                    TextField(copy("Search name or address", "搜尋名稱或地址"), text: $query,
                              prompt: Text(copy("Search name or address", "搜尋名稱或地址"))
                        .foregroundColor(DateTheme.muted))
                        .font(.system(.body, design: .rounded))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.search).accessibilityIdentifier("live.library.search")
                        .savvyInputFeedback()
                    if !query.isEmpty {
                        Button(action: clearSearch) {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(DateTheme.muted)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .savvyPressFeedback().accessibilityLabel(copy("Clear search", "清除搜尋"))
                    }
                }
                .padding(.leading, 16).padding(.trailing, 4).frame(minHeight: 52)
                .modifier(LiveLibraryCard())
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
                 : copy("Try another search, or tap Saved to choose a category.", "試試其他搜尋，或點下方收藏切換分類。"))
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

@MainActor
struct LivePlanningPassportView: View {
    let places: [Place]
    let pendingReviewCount: Int
    let onOpenReviewInbox: (() -> Void)?
    let onOpenLibrary: () -> Void
    let onOpenAccount: () -> Void
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(places: [Place], pendingReviewCount: Int = 0, onOpenReviewInbox: (() -> Void)? = nil,
         onOpenLibrary: @escaping () -> Void, onOpenAccount: @escaping () -> Void) {
        self.places = places
        self.pendingReviewCount = pendingReviewCount
        self.onOpenReviewInbox = onOpenReviewInbox
        self.onOpenLibrary = onOpenLibrary
        self.onOpenAccount = onOpenAccount
    }

    private var visitedCount: Int { places.filter { $0.status == .visited }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: "book.closed")
                        .font(.system(.largeTitle, design: .rounded)).foregroundStyle(DateTheme.blue)
                        .accessibilityHidden(true)
                    Text(copy("Your place archive", "你的地點檔案"))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                    Text(copy("Saved places, including the ones still on your list.", "已收藏的地方，包含還沒出發的那些。"))
                        .font(.system(.body, design: .rounded)).foregroundStyle(DateTheme.muted)
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 16) { counts }
                    } else {
                        HStack(alignment: .top, spacing: 16) { counts }
                    }
                    Text(copy("Visited counts reflect your saved status. Location is not verified here.",
                              "去過數量依收藏中的標記計算，未在此驗證到訪位置。"))
                        .font(.system(.caption, design: .rounded)).foregroundStyle(DateTheme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(20).modifier(LiveLibraryCard())

                if pendingReviewCount > 0, let onOpenReviewInbox {
                    archiveLink(title: copy("To review (\(pendingReviewCount))", "待確認 (\(pendingReviewCount))"),
                                detail: copy("Check imported clues before adding them to Saved", "確認匯入的線索後，才會加入收藏"),
                                icon: "tray.full", action: onOpenReviewInbox)
                        .accessibilityIdentifier("live.passport.review")
                }
                archiveLink(title: copy("Open saved places", "查看收藏"),
                            detail: copy("Browse every place in your collection", "查看你存下的每個地方"),
                            icon: "tray", action: onOpenLibrary)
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
#endif
