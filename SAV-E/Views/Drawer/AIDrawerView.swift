import SwiftUI
import MapKit
import CoreLocation

enum MapDetailDrawerItem: Identifiable {
    case savedPlace(Place)
    case reviewCandidate(PlaceReviewCandidate)
    case unsavedCandidate(SaveMapCandidate)
    case socialPlace(Place)

    var id: String {
        switch self {
        case .savedPlace(let place):
            return "saved-\(place.id)"
        case .reviewCandidate(let candidate):
            return "review-\(candidate.id.uuidString)"
        case .unsavedCandidate(let candidate):
            return "unsaved-\(candidate.id)"
        case .socialPlace(let place):
            return "social-\(place.id)"
        }
    }
}

enum DrawerLaunchTarget: Equatable {
    case ask
    case addLink
    case saved
    case review
}

struct DrawerLaunchRequest: Equatable {
    let id: UUID
    let target: DrawerLaunchTarget
    /// Trips P1: a question typed before the drawer opened. When present the
    /// drawer submits it immediately instead of focusing an empty field.
    let initialQuery: String?
    /// A tap focuses the field; resizing the Map card only reveals it.
    let focusesSearch: Bool
    /// Only an explicit Review exact-refine launch may retain its clue link.
    let preservesExactSearchClue: Bool

    init(
        id: UUID = UUID(),
        target: DrawerLaunchTarget,
        initialQuery: String? = nil,
        focusesSearch: Bool = true,
        preservesExactSearchClue: Bool = false
    ) {
        self.id = id
        self.target = target
        self.initialQuery = initialQuery
        self.focusesSearch = focusesSearch
        self.preservesExactSearchClue = preservesExactSearchClue
    }
}

struct MapSearchRequestGate {
    private(set) var currentID: UUID?

    mutating func begin() -> UUID {
        let requestID = UUID()
        currentID = requestID
        return requestID
    }

    mutating func cancel() {
        currentID = nil
    }

    func isCurrent(_ requestID: UUID) -> Bool {
        currentID == requestID
    }
}

struct AIDrawerView: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject var viewModel: AIDrawerViewModel
    @Binding var drawerDetent: PresentationDetent
    @Binding var mapDetailDrawerItem: MapDetailDrawerItem?
    var launchRequest: DrawerLaunchRequest = DrawerLaunchRequest(target: .review)
    var captureTripName: String?
    var reviewCandidates: [PlaceReviewCandidate] = []
    var onSaveGoogleTakeoutImport: ([ImportedPlaceDraft]) async throws -> GoogleTakeoutSaveSummary = { _ in
        GoogleTakeoutSaveSummary(saved: 0, skippedDuplicates: 0, reviewDrafts: 0)
    }
    var onDeletePlace: (Place) async throws -> Void = { _ in }
    var onSaveCandidate: (PlaceReviewCandidate, String?) async throws -> Void = { _, _ in }
    var onRejectCandidate: (PlaceReviewCandidate) async throws -> Void = { _ in }
    var onSaveCandidateAsSourceOnly: (PlaceReviewCandidate) async throws -> Void = { _ in }
    var onInvestigateCandidateMore: (PlaceReviewCandidate) async throws -> Void = { _ in }
    var onSaveMapCandidate: (SaveMapCandidate) async throws -> Void = { _ in }
    var onUpdatePlace: (Place) async throws -> Void = { _ in }
    var onFindRelatedSources: (Place, Bool) async throws -> RelatedPlaceSourcePack = { _, _ in
        throw SupabaseError.notConfigured
    }
    var onImportSharedTextAsReviewCandidates: (String) async throws -> [UUID] = { _ in [] }
    var onOpenReview: () -> Void = {}
    var onAddPlaceToTrip: (Place) -> Void = { _ in }
    var onPlanAroundPlace: (Place) -> Void = { _ in }
    var onSaveTripPlan: ((_ name: String, _ city: String, _ stops: [TripPlanPersistableStop]) async -> Trip?)? = nil
    var onPrepareMapSearch: (String) async -> MapCandidateSearchResult = { _ in .current([]) }
    /// Links exact-place map results to the Review clue they resolve, so
    /// saving one retires the clue from the queue.
    var onBeginExactSearchResolution: (PlaceReviewCandidate) -> Void = { _ in }
    /// `endsExactSearch` is true only for an explicit close. Launch/refine
    /// remounts must keep the Review correction session.
    var onClearMapSearchResults: (_ endsExactSearch: Bool) -> Void = { _ in }
    var collaborativeLists: [SaveCollaborativeList] = []
    var onCreateList: (String, String?) -> SaveCollaborativeList = { title, note in
        SaveCollaborativeList(title: title, note: note)
    }
    var onAddPlaceToList: (Place, UUID) throws -> Void = { _, _ in }
    var onSaveSocialPlace: (Place) async throws -> Void = { _ in }
    var selectedCategories: Set<PlaceCategory> = []
    var onToggleCategory: (PlaceCategory) -> Void = { _ in }
    var selectedIntentFilters: Set<SaveMapDrawerIntent> = []
    var onToggleIntentFilter: (SaveMapDrawerIntent) -> Void = { _ in }
    var filteredPlaces: [Place] = []
    var isRefreshingNearbyFilter = false
    var nearbyFilterNeedsLocation = false
    var onOpenPassport: () -> Void = {}
    var onDismissMapDetailSheet: () -> Void = {}
    var onDismissMapDetail: () -> Void = {}
    /// "Find exact place" promises the map: when the search lands candidate
    /// pins, the host closes this drawer surface so the user sees them.
    var onShowMapCandidatesOnMap: () -> Void = {}
    var onAddReviewClue: ((PlaceReviewCandidate) -> Void)? = nil
    var onFindReviewPlace: ((PlaceReviewCandidate) -> Void)? = nil
    /// Reliable Review map tap focuses that candidate without a new search.
    var onFocusReviewCandidateOnMap: (PlaceReviewCandidate) -> Void = { _ in }
    /// Saved-place detail "View on map" focuses that stamp on the Map tab.
    var onShowPlaceOnMap: (Place) -> Void = { _ in }
    @State private var addSpotStatus: String?
    @State private var candidateActionInFlight: UUID?
    @State private var mapCandidateActionInFlight: String?
    @State private var mapSearchTask: Task<Void, Never>?
    @State private var mapSearchRequestGate = MapSearchRequestGate()

    var body: some View {
        Group {
            if let mapDetailDrawerItem {
                mapDetailDrawer(for: mapDetailDrawerItem)
            } else {
                AtlasPostcardDrawerBackground(colorScheme: colorScheme)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.root")
        .onAppear {
            guard mapDetailDrawerItem == nil else { return }
            applyLaunchRequest(launchRequest)
        }
        .onChange(of: launchRequest) { _, request in
            applyLaunchRequest(request)
        }
    }

    private func mapDetailDrawer(for item: MapDetailDrawerItem) -> some View {
        MapDetailDrawerView(
            item: item,
            detent: $drawerDetent,
            captureTripName: captureTripName,
            editableLists: collaborativeLists.filter(\.canEdit),
            isWorkingReviewCandidateID: candidateActionInFlight,
            isWorkingMapCandidateID: mapCandidateActionInFlight,
            onClose: {
                closeMapDetail()
                onDismissMapDetailSheet()
            },
            onDeletePlace: { place in
                try await onDeletePlace(place)
                viewModel.removePlace(place)
                closeMapDetail()
            },
            onRecommendOrder: { place in
                closeMapDetail()
                viewModel.showFoodPlaceAnalysis(
                    for: place,
                    outputLanguage: languageSettings.language
                )
                withAnimation { drawerDetent = .large }
            },
            onPlanAroundPlace: { place in
                closeMapDetail()
                onPlanAroundPlace(place)
            },
            onFindExactPlaceCandidate: { candidate in
                findExactPlace(for: candidate)
            },
            onAddReviewClue: { candidate in addMoreClue(for: candidate) },
            onFocusReviewCandidateOnMap: { candidate in
                focusKnownReviewCandidateOnMap(candidate)
            },
            onShowPlaceOnMap: onShowPlaceOnMap,
            onSaveCandidate: { candidate, nameOverride in
                performCandidateAction(candidate, successMessage: saveFeedback(for: candidate)) {
                    try await onSaveCandidate(candidate, nameOverride)
                    closeMapDetail()
                }
            },
            onRejectCandidate: { candidate in
                performCandidateAction(
                    candidate,
                    successMessage: languageSettings.localized(english: "Removed from Review.", traditionalChinese: "已從待確認移除。")
                ) {
                    try await onRejectCandidate(candidate)
                    closeMapDetail()
                }
            },
            onSaveCandidateAsSourceOnly: { candidate in
                performCandidateAction(
                    candidate,
                    successMessage: languageSettings.localized(english: "Source kept without creating a Map Stamp.", traditionalChinese: "已保留來源，不會建立地圖章。")
                ) {
                    try await onSaveCandidateAsSourceOnly(candidate)
                    closeMapDetail()
                    openReviewInbox()
                }
            },
            onInvestigateCandidateMore: { candidate in
                performCandidateAction(
                    candidate,
                    successMessage: languageSettings.localized(english: "Review the updated clues.", traditionalChinese: "請確認更新後的線索。")
                ) {
                    try await onInvestigateCandidateMore(candidate)
                    if candidate.captureId != nil { openReviewInbox() }
                    else { addMoreClue(for: candidate) }
                }
            },
            onSaveMapCandidate: { candidate in
                performMapCandidateAction(candidate) {
                    try await onSaveMapCandidate(candidate)
                    closeMapDetail()
                }
            },
            onSaveSocialPlace: { place in
                Task { await saveSocialPlace(place) }
            },
            onUpdatePlace: { place in
                try await onUpdatePlace(place)
            },
            onFindRelatedSources: { place, forceRefresh in
                try await onFindRelatedSources(place, forceRefresh)
            },
            onAddPlaceToTrip: onAddPlaceToTrip,
            onCreateList: createListForPicker,
            onAddPlaceToList: onAddPlaceToList
        )
    }

    private func applyLaunchRequest(_ request: DrawerLaunchRequest) {
        cancelMapSearch()
        onClearMapSearchResults(false)
        mapDetailDrawerItem = nil
        onDismissMapDetail()
        viewModel.returnToCommands()

        switch request.target {
        case .ask, .addLink, .saved:
            withAnimation(SaveTheme.Motion.standardSpring) {
                drawerDetent = .medium
            }
        case .review:
            withAnimation(SaveTheme.Motion.standardSpring) {
                drawerDetent = .large
            }
        }
    }

    private var hasVisibleMapSearchResults: Bool {
        !viewModel.mapCandidates.isEmpty
    }

    private var collapsedDrawerDetent: PresentationDetent {
        dynamicTypeSize.isAccessibilitySize ? .medium : .height(132)
    }

    private func performCandidateAction(
        _ candidate: PlaceReviewCandidate,
        successMessage: String,
        action: @escaping () async throws -> Void
    ) {
        candidateActionInFlight = candidate.id
        Task {
            do {
                try await action()
                addSpotStatus = successMessage
            } catch ReviewCandidateError.sourceAlreadyReviewed {
                openReviewInbox()
                addSpotStatus = languageSettings.localized(
                    english: "This source was already saved or reviewed. No new review was added.",
                    traditionalChinese: "這個來源已收藏或處理過，沒有新增待確認項目。"
                )
            } catch {
                addSpotStatus = error.localizedDescription
            }
            candidateActionInFlight = nil
        }
    }

    private func performMapCandidateAction(
        _ candidate: SaveMapCandidate,
        action: @escaping () async throws -> Void
    ) {
        mapCandidateActionInFlight = candidate.id
        Task {
            do {
                try await action()
                let category = candidate.category?.displayName(language: languageSettings.language) ??
                    languageSettings.localized(english: "place", traditionalChinese: "地點")
                addSpotStatus = languageSettings.localized(
                    english: "Map Stamp saved · +1 \(candidate.category?.displayName.lowercased() ?? "place")",
                    traditionalChinese: "已保存地圖章 · +1 \(category)"
                )
            } catch {
                addSpotStatus = error.localizedDescription
            }
            mapCandidateActionInFlight = nil
        }
    }

    private func saveSocialPlace(_ place: Place) async {
        do {
            try await onSaveSocialPlace(place)
            addSpotStatus = languageSettings.localized(
                english: "Saved \(place.name) to your Savvy.",
                traditionalChinese: "已將「\(place.name)」保存到你的 Savvy。"
            )
            closeMapDetail()
        } catch {
            addSpotStatus = error.localizedDescription
        }
    }

    private func openReviewInbox() {
        mapDetailDrawerItem = nil
        onDismissMapDetail()
        viewModel.returnToCommands()
        withAnimation { drawerDetent = .large }
    }

    private func openReviewCandidateDetail(_ candidate: PlaceReviewCandidate) {
        viewModel.returnToCommands()
        mapDetailDrawerItem = .reviewCandidate(candidate)
        withAnimation(SaveTheme.Motion.standardSpring) {
            drawerDetent = .medium
        }
    }

    private func focusKnownReviewCandidateOnMap(_ candidate: PlaceReviewCandidate) {
        onFocusReviewCandidateOnMap(candidate)
        if candidate.hasReliableCoordinates {
            mapDetailDrawerItem = nil
            onShowMapCandidatesOnMap()
        }
    }

    private func findExactPlace(for candidate: PlaceReviewCandidate) {
        if let onFindReviewPlace {
            onFindReviewPlace(candidate)
            return
        }
        let query = candidate.refinementQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            addMoreClue(for: candidate)
            return
        }
        mapDetailDrawerItem = nil
        viewModel.query = query
        addSpotStatus = languageSettings.localized(
            english: "Finding exact place for \(candidate.name). Review the map match before saving.",
            traditionalChinese: "正在替「\(candidate.name)」找精確地點。保存前請先確認地圖結果。"
        )
        withAnimation { drawerDetent = .medium }
        onBeginExactSearchResolution(candidate)

        startMapSearch { requestID in
            let result = await onPrepareMapSearch(query)
            guard isCurrentMapSearch(requestID) else { return }
            guard case .current(let candidates) = result else { return }
            if candidates.isEmpty {
                viewModel.mapCandidates = []
                addSpotStatus = languageSettings.localized(
                    english: "No exact map match found for \(candidate.name). Add a city, address, or map link as another clue.",
                    traditionalChinese: "找不到「\(candidate.name)」的精確地點。請再補城市、地址或地圖連結作為線索。"
                )
                openReviewCandidateDetail(candidate)
            } else {
                viewModel.mapCandidates = candidates
                addSpotStatus = nil
                // Take the user to the map itself: the camera has focused the
                // candidate pins, so close the drawer instead of covering the
                // map with a results list. Tapping a pin opens its receipt.
                onShowMapCandidatesOnMap()
            }
        }
    }

    private func closeDrawerContent() {
        cancelMapSearch()
        viewModel.reset()
        // Loading and error states have empty `mapCandidates`. Closing the
        // drawer is cancellation and must still end an exact-search session.
        onClearMapSearchResults(true)
        withAnimation { drawerDetent = collapsedDrawerDetent }
    }

    private func closeMapSearchResults() {
        cancelMapSearch()
        viewModel.reset()
        onClearMapSearchResults(true)
        addSpotStatus = nil
        withAnimation { drawerDetent = collapsedDrawerDetent }
    }

    private func closeMapDetail() {
        // Empty Find exact opens this Review detail with no pins. Closing
        // it must end the session so a later saved-stamp tap cannot retire
        // that clue onto an unrelated Map Stamp.
        let shouldEndExactSearch: Bool = {
            guard case .reviewCandidate = mapDetailDrawerItem else { return false }
            return !hasVisibleMapSearchResults
        }()
        mapDetailDrawerItem = nil
        onDismissMapDetail()
        if shouldEndExactSearch {
            onClearMapSearchResults(true)
        }
        withAnimation(SaveTheme.Motion.standardSpring) {
            drawerDetent = collapsedDrawerDetent
        }
    }

    private func startMapSearch(_ operation: @escaping (UUID) async -> Void) {
        mapSearchTask?.cancel()
        let requestID = mapSearchRequestGate.begin()
        mapSearchTask = Task { await operation(requestID) }
    }

    private func isCurrentMapSearch(_ requestID: UUID) -> Bool {
        !Task.isCancelled && mapSearchRequestGate.isCurrent(requestID)
    }

    private func cancelMapSearch() {
        mapSearchTask?.cancel()
        mapSearchTask = nil
        mapSearchRequestGate.cancel()
    }

    private func saveFeedback(for candidate: PlaceReviewCandidate) -> String {
        let category = PlaceCategory.inferred(from: "\(candidate.name) \(candidate.address)")
        return languageSettings.localized(
            english: "Map Stamp saved · +1 \(category.displayName.lowercased()) place",
            traditionalChinese: "已保存地圖章 · +1 \(category.displayName(language: languageSettings.language))"
        )
    }

    private func addMoreClue(for candidate: PlaceReviewCandidate) {
        if let onAddReviewClue {
            onAddReviewClue(candidate)
            return
        }
        mapDetailDrawerItem = nil
        viewModel.returnToCommands()
        viewModel.query = candidate.refinementQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        addSpotStatus = languageSettings.localized(
            english: "Search for this place. Enter a city, address, or map link.",
            traditionalChinese: "搜尋這個地點。請輸入城市、地址或地圖連結。"
        )
        withAnimation { drawerDetent = .medium }
    }

    private func createListForPicker() -> SaveCollaborativeList {
        onCreateList("Trip ideas", "")
    }
}

struct MapDetailDrawerView: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.useSaveBrandDetailStyle) private var useBrandDetailStyle
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let item: MapDetailDrawerItem
    @Binding var detent: PresentationDetent
    let captureTripName: String?
    let editableLists: [SaveCollaborativeList]
    let isWorkingReviewCandidateID: UUID?
    let isWorkingMapCandidateID: String?
    let onClose: () -> Void
    let onOpenInbox: (() -> Void)? = nil
    let onDeletePlace: (Place) async throws -> Void
    let onRecommendOrder: (Place) -> Void
    let onPlanAroundPlace: (Place) -> Void
    let onFindExactPlaceCandidate: (PlaceReviewCandidate) -> Void
    var onAddReviewClue: ((PlaceReviewCandidate) -> Void)? = nil
    var onFocusReviewCandidateOnMap: (PlaceReviewCandidate) -> Void = { _ in }
    var onShowPlaceOnMap: (Place) -> Void = { _ in }
    let onSaveCandidate: (PlaceReviewCandidate, String?) -> Void
    let onRejectCandidate: (PlaceReviewCandidate) -> Void
    let onSaveCandidateAsSourceOnly: (PlaceReviewCandidate) -> Void
    let onInvestigateCandidateMore: (PlaceReviewCandidate) -> Void
    let onSaveMapCandidate: (SaveMapCandidate) -> Void
    let onSaveSocialPlace: (Place) -> Void
    let onUpdatePlace: (Place) async throws -> Void
    let onFindRelatedSources: (Place, Bool) async throws -> RelatedPlaceSourcePack
    let onAddPlaceToTrip: (Place) -> Void
    let onCreateList: () -> SaveCollaborativeList
    let onAddPlaceToList: (Place, UUID) throws -> Void
    @State private var statusMessage: String?

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.height <= 132 {
                SelectedPlaceCapsule(
                    item: item,
                    onExpand: expandDetail,
                    onClose: onClose
                )
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                VStack(spacing: 0) {
                    expandedHeader
                    Divider()
                        .overlay((usesBrandSearchResultStyle || usesBrandCaptureStyle)
                                 ? Color.black.opacity(0.06)
                                 : SaveAtlasPalette.line.opacity(0.28))
                        .padding(.horizontal, 18)
                    expandedContent
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background {
                    if usesBrandSearchResultStyle || usesBrandCaptureStyle {
                        Color.white.ignoresSafeArea()
                    } else {
                        AtlasPostcardDrawerBackground(colorScheme: colorScheme)
                    }
                }
                .preferredColorScheme((usesBrandSearchResultStyle || usesBrandCaptureStyle) ? .light : nil)
                .environment(\.colorScheme, (usesBrandSearchResultStyle || usesBrandCaptureStyle) ? .light : colorScheme)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("place.detail.root")
    }

    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    private var expandedHeader: some View {
        switch item {
        case .savedPlace(let place):
            liftedPostcardHeader(place)
        case .reviewCandidate(let candidate):
            if useBrandDetailStyle { brandCaptureHeader }
            else { reviewPostcardHeader(candidate) }
        case .unsavedCandidate, .socialPlace:
            if usesBrandSearchResultStyle { brandSearchResultHeader }
            else { compactHeader }
        }
    }

    private func liftedPostcardHeader(_ place: Place) -> some View {
        ZStack(alignment: .bottomTrailing) {
            HStack(spacing: 10) {
                SavePostcardPerforatedMedallion(
                    systemName: "star.fill",
                    tint: SaveAtlasPalette.mint,
                    edge: SaveAtlasPalette.forest
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text(languageSettings.localized(
                        english: "Map Stamp · Confirmed",
                        traditionalChinese: "地圖章 · 已確認"
                    ))
                    .font(SaveAtlasType.strong(10))
                    .tracking(0.65)
                    .foregroundStyle(SaveAtlasPalette.forest)

                    Text(place.name)
                        .font(SaveAtlasType.strong(19, relativeTo: .headline))
                        .foregroundStyle(SaveAtlasPalette.forest)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)

                    Text(savedPlaceLocation(place))
                        .font(SaveAtlasType.body(12))
                        .foregroundStyle(SaveAtlasPalette.muted)
                        .lineLimit(1)
                        .accessibilityIdentifier("place.detail.postcardChrome")
                }

                Spacer(minLength: 4)

                shareAction
                    .frame(width: 38, height: 38)

                Button(action: onClose) {
                    SelectedPlaceCapsuleIcon(systemImage: "xmark")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(languageSettings.localized(
                    english: "Close place detail",
                    traditionalChinese: "關閉地點詳情"
                ))
                .accessibilityIdentifier("drawer.place.close")
                .frame(width: 38, height: 38)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 82)
            .background(SaveAtlasPalette.paper.opacity(0.98))
            .padding(5)
            .background {
                SavePostcardScallopedRectangle(depth: 3, pitch: 10)
                    .fill(SaveAtlasPalette.mint.opacity(0.56))
            }
            .overlay {
                SavePostcardScallopedRectangle(depth: 3, pitch: 10)
                    .stroke(
                        SaveAtlasPalette.forest.opacity(0.66),
                        style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5])
                    )
            }

            SavvyBrandMark(size: 72, framed: false)
                .offset(x: -20, y: 31)
        }
        .padding(.horizontal, 14)
        .padding(.top, 9)
        .padding(.bottom, 27)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.saved.liftedPostcard")
    }

    private func reviewPostcardHeader(_ candidate: PlaceReviewCandidate) -> some View {
        let isSkyTicket = candidate.hasSavableLocation
        let fill = isSkyTicket ? SaveAtlasPalette.sky : SaveAtlasPalette.coral
        let edge = isSkyTicket ? SaveAtlasPalette.forest.opacity(0.46) : SaveAtlasPalette.coral

        return ZStack(alignment: .bottomTrailing) {
            HStack(spacing: 10) {
                SavePostcardPerforatedMedallion(
                    systemName: isSkyTicket ? "camera.fill" : "questionmark",
                    tint: isSkyTicket ? SaveAtlasPalette.sky : SaveAtlasPalette.coral.opacity(0.42),
                    edge: edge
                )
                .accessibilityIdentifier("drawer.review.seal")

                VStack(alignment: .leading, spacing: 1) {
                    Text(isSkyTicket
                        ? languageSettings.localized(english: "Review Candidate", traditionalChinese: "待確認地點")
                        : languageSettings.localized(english: "Source Clue", traditionalChinese: "來源線索")
                    )
                    .font(SaveAtlasType.strong(10))
                    .tracking(0.65)
                    .foregroundStyle(isSkyTicket ? SaveAtlasPalette.forest : SaveAtlasPalette.coral)

                    Text(candidate.name)
                        .font(SaveAtlasType.strong(19, relativeTo: .headline))
                        .foregroundStyle(SaveAtlasPalette.forest)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .accessibilityIdentifier("drawer.review.title")

                    Text(reviewHeaderDetail(candidate))
                        .font(SaveAtlasType.body(12))
                        .foregroundStyle(SaveAtlasPalette.muted)
                        .lineLimit(1)
                        .accessibilityIdentifier("drawer.review.sourceLine")
                }

                Spacer(minLength: 4)

                shareAction
                    .frame(width: 38, height: 38)

                Button(action: onClose) {
                    SelectedPlaceCapsuleIcon(systemImage: "xmark")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(languageSettings.localized(
                    english: "Close place detail",
                    traditionalChinese: "關閉地點詳情"
                ))
                .accessibilityIdentifier("drawer.place.close")
                .frame(width: 38, height: 38)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 82)
            .background(SaveAtlasPalette.paper.opacity(0.98))
            .padding(5)
            .background {
                SavePostcardScallopedRectangle(depth: 3, pitch: 10)
                    .fill(fill.opacity(isSkyTicket ? 0.56 : 0.28))
            }
            .overlay {
                SavePostcardScallopedRectangle(depth: 3, pitch: 10)
                    .stroke(
                        edge,
                        style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5])
                    )
            }

            SavvyBrandMark(size: 72, framed: false)
                .offset(x: -20, y: 31)
                .accessibilityIdentifier("drawer.review.memoPeek")
        }
        .padding(.horizontal, 14)
        .padding(.top, 9)
        .padding(.bottom, 27)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(useBrandDetailStyle ? "drawer.review.header" : "drawer.postcard.ticketHeader")
    }

    private func reviewHeaderDetail(_ candidate: PlaceReviewCandidate) -> String {
        let address = candidate.address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.isEmpty { return address }
        if let handle = candidate.sourceHandle, !handle.isEmpty {
            return handle.hasPrefix("@") ? handle : "@\(handle)"
        }
        if let city = candidate.city, !city.isEmpty { return city }
        return languageSettings.localized(english: "Needs your review", traditionalChinese: "需要你確認")
    }

    private func savedPlaceLocation(_ place: Place) -> String {
        let area = place.shareAreaLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !area.isEmpty { return area }
        let address = place.address.trimmingCharacters(in: .whitespacesAndNewlines)
        return address.isEmpty
            ? languageSettings.localized(english: "Saved in your Savvy", traditionalChinese: "已收藏到 Savvy")
            : address
    }

    private var usesBrandCaptureStyle: Bool {
        guard useBrandDetailStyle else { return false }
        if case .reviewCandidate = item { return true }
        return false
    }

    private var brandCaptureHeader: some View {
        HStack {
            Text(languageSettings.localized(english: "Not saved", traditionalChinese: "尚未收藏"))
                .font(.subheadline.weight(.medium)).foregroundStyle(Color(hex: "66666B"))
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(Color(hex: "F2F2F5"), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain).foregroundStyle(Color(hex: "111111"))
            .accessibilityLabel(languageSettings.localized(english: "Close place detail", traditionalChinese: "關閉地點詳情"))
            .accessibilityIdentifier("drawer.place.close")
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capture.place.header")
    }

    private var usesBrandSearchResultStyle: Bool {
        guard useBrandDetailStyle else { return false }
        if case .unsavedCandidate = item { return true }
        return false
    }

    private var scrollsBrandSearchIdentity: Bool {
        usesBrandSearchResultStyle && dynamicTypeSize.isAccessibilitySize
    }

    private var brandSearchResultState: some View {
        Label(languageSettings.localized(english: "Map search result · Not saved", traditionalChinese: "地圖搜尋結果・尚未收藏"), systemImage: "mappin.circle")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color(hex: "66666B"))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("drawer.unsaved.state")
    }

    private var brandSearchResultTitle: some View {
        Text(item.presentation.title)
            .font(.system(.title2, design: .rounded, weight: .bold))
            .foregroundStyle(Color(hex: "111111"))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("drawer.unsaved.title")
    }

    private var brandSearchResultHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if !scrollsBrandSearchIdentity { brandSearchResultState }
                Spacer(minLength: 0)
                SavePlaceShareButton(content: item.shareContent) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 36, height: 36).background(Color(hex: "F2F2F5"), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }.accessibilityLabel(languageSettings.localized(english: "Share \(item.presentation.title)", traditionalChinese: "分享 \(item.presentation.title)"))
                if let onOpenInbox {
                    Button(action: onOpenInbox) {
                        Image(systemName: "tray.full.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 36, height: 36).background(Color(hex: "F2F2F5"), in: Circle())
                            .frame(width: 44, height: 44).contentShape(Circle())
                    }.accessibilityLabel(languageSettings.localized(english: "Open Review", traditionalChinese: "打開待確認"))
                        .accessibilityIdentifier("drawer.openReview")
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 36, height: 36).background(Color(hex: "F2F2F5"), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Circle())
                }.accessibilityLabel(languageSettings.localized(english: "Close place detail", traditionalChinese: "關閉地點詳情"))
                    .accessibilityIdentifier("drawer.place.close")
            }
            if !scrollsBrandSearchIdentity { brandSearchResultTitle }
        }
        .buttonStyle(.plain).foregroundStyle(Color(hex: "111111"))
        .padding(.horizontal, 20).padding(.vertical, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.unsaved.header")
    }

    private var compactHeader: some View {
        HStack(spacing: 9) {
            PostcardDrawerSeal(
                systemImage: item.postcardSystemImage,
                tint: item.postcardTint
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(item.presentation.title)
                    .font(SaveAtlasType.strong(18, relativeTo: .headline))
                    .foregroundStyle(SaveAtlasPalette.forest)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)

                Text(itemEyebrow)
                    .font(SaveAtlasType.display(10))
                    .tracking(0.45)
                    .foregroundStyle(SaveAtlasPalette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .accessibilityIdentifier("place.detail.postcardChrome")
            }
            .frame(maxWidth: .infinity)

            shareAction
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())

            if let onOpenInbox {
                Button(action: onOpenInbox) {
                    SelectedPlaceCapsuleIcon(systemImage: "tray.full.fill")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(languageSettings.localized(english: "Open Review", traditionalChinese: "打開待確認"))
                .accessibilityIdentifier("drawer.openReview")
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }

            Button(action: onClose) {
                SelectedPlaceCapsuleIcon(systemImage: "xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(languageSettings.localized(english: "Close place detail", traditionalChinese: "關閉地點詳情"))
            .accessibilityIdentifier("drawer.place.close")
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 76)
        .background(SaveAtlasPalette.paper.opacity(0.98))
        .padding(5)
        .background {
            SavePostcardScallopedRectangle(depth: 3, pitch: 10)
                .fill(item.postcardTint.opacity(0.58))
        }
        .overlay {
            SavePostcardScallopedRectangle(depth: 3, pitch: 10)
                .stroke(
                    SaveAtlasPalette.forest.opacity(0.58),
                    style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5])
                )
        }
        .padding(.horizontal, 14)
        .padding(.top, 9)
        .padding(.bottom, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.postcard.ticketHeader")
    }


    @ViewBuilder
    private var shareAction: some View {
        SavePlaceShareButton(content: item.shareContent) {
            SelectedPlaceCapsuleIcon(systemImage: "square.and.arrow.up")
        }
        .accessibilityLabel(languageSettings.localized(english: "Share \(item.presentation.title)", traditionalChinese: "分享 \(item.presentation.title)"))
    }

    private func expandDetail() {
        withAnimation(SaveTheme.Motion.standardSpring) {
            detent = .medium
        }
    }

    private var itemEyebrow: String {
        localizedEyebrow(for: item, language: languageSettings.language)
    }

    private var expandedContent: some View {
        ScrollView {
            VStack(spacing: 12) {
                if scrollsBrandSearchIdentity {
                    VStack(alignment: .leading, spacing: 12) {
                        brandSearchResultState
                        brandSearchResultTitle
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                switch item {
                case .savedPlace(let place):
                    SavedMapDetailDrawerContent(
                        place: place,
                        onRecommendOrder: { onRecommendOrder(place) },
                        onPlanAroundPlace: { onPlanAroundPlace(place) },
                        onShowOnMap: { onShowPlaceOnMap(place) },
                        onAddToTrip: { onAddPlaceToTrip(place) },
                        onDeletePlace: {
                            try await onDeletePlace(place)
                        },
                        onUpdatePlace: { updatedPlace in
                            try await onUpdatePlace(updatedPlace)
                        },
                        onFindRelatedSources: { selectedPlace, forceRefresh in
                            try await onFindRelatedSources(selectedPlace, forceRefresh)
                        }
                    )
                    .id(place.id)

                    AddToListPanel(
                        title: languageSettings.localized(english: "Add this Map Stamp to a list", traditionalChinese: "將這個地圖章加入清單"),
                        lists: editableLists,
                        onCreateList: onCreateList,
                        onAddToList: { listID in
                            do {
                                try onAddPlaceToList(place, listID)
                                statusMessage = languageSettings.localized(english: "Added \(place.name) to list.", traditionalChinese: "已將 \(place.name) 加入清單。")
                            } catch {
                                statusMessage = error.localizedDescription
                            }
                        }
                    )

                case .reviewCandidate(let candidate):
                    ReviewCandidateDetailCard(
                        candidate: candidate,
                        captureTripName: captureTripName,
                        isWorking: isWorkingReviewCandidateID != nil,
                        onFindExactPlace: { onFindExactPlaceCandidate(candidate) },
                        onFocusOnMap: { onFocusReviewCandidateOnMap(candidate) },
                        onAddClue: onAddReviewClue.map { action in { action(candidate) } },
                        onSave: { nameOverride in onSaveCandidate(candidate, nameOverride) },
                        onSaveMapCandidate: { resolved in onSaveMapCandidate(resolved) },
                        onReject: { onRejectCandidate(candidate) },
                        onSaveSourceOnly: { onSaveCandidateAsSourceOnly(candidate) },
                        onInvestigateMore: { onInvestigateCandidateMore(candidate) }
                    )
                    .id(candidate.id)

                case .unsavedCandidate(let candidate):
                    UnsavedMapCandidateCard(
                        candidate: candidate,
                        isWorking: isWorkingMapCandidateID != nil,
                        onSave: { onSaveMapCandidate($0) }
                    )
                case .socialPlace(let place):
                    SocialPlaceDetailCard(
                        place: place,
                        onSave: { onSaveSocialPlace(place) }
                    )
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.saveCocoa.opacity(0.78))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, SaveTheme.Spacing.lg)
            .padding(.top, SaveTheme.Spacing.lg)
            .padding(.bottom, 28)
        }
        .accessibilityIdentifier("place.detail.scroll")
    }

}

private struct SelectedPlaceCapsule: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let item: MapDetailDrawerItem
    let onExpand: () -> Void
    let onOpenInbox: (() -> Void)? = nil
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            shareAction
                .frame(width: 44, height: 44)

            Button(action: onExpand) {
                VStack(spacing: 2) {
                    Text(item.presentation.title)
                        .font(SaveAtlasType.strong(17, relativeTo: .headline))
                        .foregroundStyle(SaveAtlasPalette.forest)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .frame(maxWidth: .infinity)

                    Text(itemEyebrow)
                        .font(SaveAtlasType.display(10))
                        .foregroundStyle(SaveAtlasPalette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("place.detail.postcardChrome")

                    Text(itemContextLine)
                        .font(SaveAtlasType.body(10))
                        .foregroundStyle(SaveAtlasPalette.muted.opacity(0.86))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .frame(maxWidth: .infinity)
                }
                .multilineTextAlignment(.center)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(languageSettings.localized(english: "Open \(item.presentation.title) details", traditionalChinese: "打開 \(item.presentation.title) 詳情"))
            .accessibilityHint(languageSettings.localized(english: "Expands the selected place drawer", traditionalChinese: "展開選取的地點抽屜"))

            if let onOpenInbox {
                Button(action: onOpenInbox) {
                    SelectedPlaceCapsuleIcon(systemImage: "tray.full.fill")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(languageSettings.localized(english: "Open Review", traditionalChinese: "打開待確認"))
                .accessibilityIdentifier("drawer.openReview")
                .frame(width: 44, height: 44)
            }

            Button(action: onClose) {
                SelectedPlaceCapsuleIcon(systemImage: "xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(languageSettings.localized(english: "Close selected place", traditionalChinese: "關閉已選地點"))
            .frame(width: 44, height: 44)
        }
        .padding(.horizontal, 10)
        .frame(height: 74)
        .background(
            SaveAtlasPalette.paper.opacity(0.98),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(SaveAtlasPalette.line.opacity(0.32), lineWidth: 1)
        }
        .shadow(color: SaveAtlasPalette.ink.opacity(0.07), radius: 7, y: 3)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onEnded { value in
                    if value.translation.height < -12 {
                        onExpand()
                    }
                }
        )
    }

    @ViewBuilder
    private var shareAction: some View {
        SavePlaceShareButton(content: item.shareContent) {
            SelectedPlaceCapsuleIcon(systemImage: "square.and.arrow.up")
        }
        .accessibilityLabel(languageSettings.localized(english: "Share \(item.presentation.title)", traditionalChinese: "分享 \(item.presentation.title)"))
    }

    private var itemEyebrow: String {
        localizedEyebrow(for: item, language: languageSettings.language)
    }

    private var itemContextLine: String {
        switch item {
        case .savedPlace(let place):
            let memoryState = place.status == .visited
                ? languageSettings.localized(english: "Tried memory", traditionalChinese: "去過的記憶")
                : languageSettings.localized(english: "Saved memory", traditionalChinese: "已保存記憶")
            return [place.category.displayName(language: languageSettings.language), memoryState].joined(separator: " · ")
        case .socialPlace(let place):
            return [
                place.category.displayName(language: languageSettings.language),
                languageSettings.localized(english: "Social signal", traditionalChinese: "社群訊號")
            ].joined(separator: " · ")
        case .reviewCandidate(let candidate):
            if candidate.hasSavableLocation {
                let address = candidate.address.trimmingCharacters(in: .whitespacesAndNewlines)
                return address.isEmpty
                    ? languageSettings.localized(english: "Likely match", traditionalChinese: "可能符合")
                    : address
            }
            if let city = candidate.city, !city.isEmpty { return city }
            return languageSettings.localized(english: "Source clue", traditionalChinese: "來源線索")
        case .unsavedCandidate(let candidate):
            var parts = [
                candidate.category?.displayName(language: languageSettings.language) ?? languageSettings.localized(english: "Place", traditionalChinese: "地點"),
                languageSettings.localized(english: "Map search", traditionalChinese: "地圖搜尋")
            ]
            if let distanceLabel = candidate.distanceLabel {
                parts.append(distanceLabel)
            }
            return parts.joined(separator: " · ")
        }
    }
}

private func localizedEyebrow(for item: MapDetailDrawerItem, language: AppLanguage) -> String {
    switch item {
    case .savedPlace:
        return language.localized(english: "Map Stamp · From your Savvy", traditionalChinese: "地圖章 · 來自你的 Savvy")
    case .reviewCandidate(let candidate):
        return candidate.hasSavableLocation
            ? language.localized(english: "Review Candidate · Check before saving", traditionalChinese: "待確認地點 · 保存前請先檢查")
            : language.localized(english: "Clue · Needs exact place", traditionalChinese: "線索 · 需要精確地點")
    case .unsavedCandidate, .socialPlace:
        return language.localized(english: "Public discovery · Not saved yet", traditionalChinese: "公開探索 · 尚未保存")
    }
}

private struct SelectedPlaceCapsuleIcon: View {
    let systemImage: String
    var fill: Color = SaveAtlasPalette.paper
    var foreground: Color = SaveAtlasPalette.forest

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 15, weight: .bold))
            .foregroundColor(foreground)
            .frame(width: 38, height: 38)
            .background(fill)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(SaveAtlasPalette.line.opacity(0.38), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct PostcardDrawerSeal: View {
    let systemImage: String
    let tint: Color

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(SaveAtlasPalette.forest)
            .frame(width: 42, height: 42)
            .background(tint, in: Circle())
            .overlay {
                Circle()
                    .stroke(
                        SaveAtlasPalette.line.opacity(0.34),
                        style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5])
                    )
                    .padding(2)
            }
            .accessibilityHidden(true)
    }
}

private struct PostcardDetailPaper<Content: View>: View {
    let tint: Color
    let accessibilityIdentifier: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(14)
        .background {
            SavePostcardScallopedRectangle(depth: 3, pitch: 11)
                .fill(SaveAtlasPalette.paper)
        }
        .overlay {
            SavePostcardScallopedRectangle(depth: 3, pitch: 11)
                .stroke(
                    tint.opacity(0.88),
                    style: StrokeStyle(lineWidth: 1.15, dash: [2.5, 2.5])
                )
        }
        .overlay(alignment: .topTrailing) {
            Circle()
                .stroke(tint.opacity(0.56), lineWidth: 1.2)
                .frame(width: 46, height: 46)
                .overlay {
                    Circle()
                        .stroke(tint.opacity(0.32), lineWidth: 1)
                        .frame(width: 34, height: 34)
                }
                .offset(x: -12, y: 10)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .shadow(color: SaveAtlasPalette.ink.opacity(0.055), radius: 5, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

private struct PostcardReceiptSection<Content: View>: View {
    let title: String
    let systemImage: String
    var tint: Color = SaveAtlasPalette.line
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(SaveAtlasType.strong(12))
                Text(title.uppercased())
                    .font(SaveAtlasType.strong(11))
                    .tracking(0.55)
                Spacer(minLength: 0)
            }
            .foregroundStyle(SaveAtlasPalette.forest)

            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background {
            SaveAtlasPalette.paper
                .overlay {
                    VStack(spacing: 18) {
                        ForEach(0..<4, id: \.self) { _ in
                            Rectangle()
                                .fill(SaveAtlasPalette.line.opacity(0.13))
                                .frame(height: 1)
                        }
                    }
                    .padding(.horizontal, 8)
                }
        }
        .overlay {
            Rectangle()
                .stroke(
                    tint.opacity(0.54),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                )
        }
    }
}

private extension MapDetailDrawerItem {
    var postcardSystemImage: String {
        switch self {
        case .savedPlace:
            return "star.fill"
        case .reviewCandidate(let candidate):
            return candidate.hasReliableCoordinates ? "camera.fill" : "magnifyingglass"
        case .unsavedCandidate:
            return "mappin.and.ellipse"
        case .socialPlace:
            return "person.2.fill"
        }
    }

    var postcardTint: Color {
        switch self {
        case .savedPlace:
            return SaveAtlasPalette.mint
        case .reviewCandidate(let candidate):
            return candidate.hasReliableCoordinates
                ? SaveAtlasPalette.sky
                : SaveAtlasPalette.coral.opacity(0.34)
        case .unsavedCandidate:
            return SaveAtlasPalette.lavender
        case .socialPlace:
            return SaveAtlasPalette.honey.opacity(0.72)
        }
    }

    var presentation: SavePlaceDrawerPresentation {
        switch self {
        case .savedPlace(let place):
            return SavePlaceDrawerPresentation(place: place)
        case .reviewCandidate(let candidate):
            return SavePlaceDrawerPresentation(reviewCandidate: candidate)
        case .unsavedCandidate(let candidate):
            return SavePlaceDrawerPresentation(mapCandidate: candidate)
        case .socialPlace(let place):
            return .unsavedMapCandidate(
                title: place.name,
                contextLine: "\(place.category.displayName) · \(place.socialSignal?.displayText ?? "Social signal")",
                trustLine: "Social signal, not saved in your Savvy yet."
            )
        }
    }

    var title: String {
        presentation.title
    }

    var subtitle: String {
        presentation.eyebrow
    }

    var contextLine: String? {
        presentation.contextLine
    }

    var trustLine: String {
        presentation.trustLine
    }

    var shareSubject: String {
        switch self {
        case .savedPlace(let place), .socialPlace(let place):
            return place.shareSubject
        case .reviewCandidate(let candidate):
            return candidate.shareSubject
        case .unsavedCandidate(let candidate):
            return candidate.shareSubject
        }
    }

    var shareURL: URL? {
        switch self {
        case .savedPlace(let place), .socialPlace(let place):
            return place.saveShareURL
        case .reviewCandidate(let candidate):
            return candidate.saveShareURL
        case .unsavedCandidate(let candidate):
            return candidate.saveShareURL
        }
    }

    var shareText: String {
        switch self {
        case .savedPlace(let place), .socialPlace(let place):
            return place.shareText
        case .reviewCandidate(let candidate):
            return candidate.shareText
        case .unsavedCandidate(let candidate):
            return candidate.shareText
        }
    }

    var shareContent: SavePlaceShareContent {
        switch self {
        case .savedPlace(let place), .socialPlace(let place):
            return .place(place)
        case .reviewCandidate(let candidate):
            return .reviewCandidate(candidate)
        case .unsavedCandidate(let candidate):
            return .mapCandidate(candidate)
        }
    }
}

private struct AtlasPostcardDrawerBackground: View {
    let colorScheme: ColorScheme

    var body: some View {
        SaveAtlasPalette.canvas
            .overlay {
                Image("PaperTexture")
                    .resizable(resizingMode: .tile)
                    .opacity(colorScheme == .dark ? 0.02 : 0.045)
            }
            .overlay {
                LinearGradient(
                    colors: [
                        SaveAtlasPalette.paper.opacity(colorScheme == .dark ? 0.40 : 0.86),
                        SaveAtlasPalette.canvas.opacity(0.96)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .overlay {
                Canvas { context, size in
                    let spacing: CGFloat = 18
                    for x in stride(from: CGFloat(9), through: size.width, by: spacing) {
                        for y in stride(from: CGFloat(9), through: size.height, by: spacing) {
                            context.fill(
                                Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)),
                                with: .color(SaveAtlasPalette.line.opacity(0.07))
                            )
                        }
                    }
                }
                .allowsHitTesting(false)
            }
            .overlay(alignment: .top) {
                HStack(spacing: 7) {
                    ForEach(0..<24, id: \.self) { _ in
                        Circle()
                            .fill(SaveAtlasPalette.line.opacity(0.18))
                            .frame(width: 3, height: 3)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            }
            .ignoresSafeArea()
    }
}

private struct SavedMapDetailDrawerContent: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let place: Place
    let onRecommendOrder: () -> Void
    let onPlanAroundPlace: () -> Void
    var onShowOnMap: () -> Void = {}
    let onAddToTrip: () -> Void
    let onDeletePlace: () async throws -> Void
    let onUpdatePlace: (Place) async throws -> Void
    let onFindRelatedSources: (Place, Bool) async throws -> RelatedPlaceSourcePack
    @Environment(\.openURL) private var openURL
    @State private var enrichedPlace: Place?
    @State private var showDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var deleteError: String?
    @State private var isEditingPlace = false
    @State private var isSavingPlaceEdit = false
    @State private var editName = ""
    @State private var editAddress = ""
    @State private var editError: String?
    @State private var isEnrichingBusinessDetails = false
    @State private var localStatus: PlaceStatus?
    @State private var isUpdatingVisitIntent = false
    @State private var visitIntentError: String?

    private var detailPlace: Place {
        var value = place
        if let enrichedPlace, enrichedPlace.id == place.id {
            value = enrichedPlace
        }
        if let localStatus {
            value.status = localStatus
        }
        return value
    }

    private var showsBusinessPhotoCarousel: Bool {
        if isEnrichingBusinessDetails { return true }
        let urls = detailPlace.businessPhotoURLStrings
        if urls.count > 1 { return true }
        if let first = urls.first, let url = URL(string: first) {
            return GooglePlacesPhotoURL.isGooglePlacesPhotoURL(url)
        }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            postcardIdentity

            Button(action: onShowOnMap) {
                Text(languageSettings.localized(english: "View on map", traditionalChinese: "在地圖上查看"))
                    .font(SaveAtlasType.strong(15))
                    .foregroundStyle(SaveAtlasPalette.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.row.showOnMap")

            // Business photo gallery: the postcard corner shows one shot, but
            // enrichment fetches several — surface them all as a swipeable
            // carousel once there is more than the header photo. A single
            // Google photo still needs the large attributed surface.
            if showsBusinessPhotoCarousel {
                PlaceBusinessPhotoCarousel(
                    imageURLs: detailPlace.businessPhotoURLStrings,
                    isSearching: isEnrichingBusinessDetails,
                    googlePlaceId: detailPlace.googlePlaceId
                )
                .accessibilityIdentifier("drawer.saved.photoCarousel")
            }

            FlowLayout(spacing: 8) {
                CategoryPill(category: detailPlace.category, isSelected: true)
                if let rating = detailPlace.googleRating ?? detailPlace.rating {
                    MapDetailChip(icon: "star.fill", text: String(format: "%.1f", rating))
                }
                if let priceRange = detailPlace.priceRange {
                    MapDetailChip(icon: "tag.fill", text: priceRange)
                }
                ForEach(detailPlace.verificationChips(language: languageSettings.language, sourceLabel: detailPlace.sourceConfirmationLabel(language: languageSettings.language)), id: \.text) { chip in
                    MapDetailChip(icon: chip.icon, text: chip.text)
                }
            }

            HStack(spacing: 8) {
                Button(action: onAddToTrip) {
                    Label(
                        languageSettings.localized(english: "Add to Trip", traditionalChinese: "加入行程"),
                        systemImage: "suitcase.rolling.fill"
                    )
                    .font(SaveAtlasType.strong(13))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(SaveAtlasPalette.coral, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(SaveAtlasPalette.ink.opacity(0.18), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("drawer.saved.addToTrip")

                Button(action: onPlanAroundPlace) {
                    Label(
                        languageSettings.localized(english: "Plan around this", traditionalChinese: "用這裡規劃"),
                        systemImage: "point.topleft.down.curvedto.point.bottomright.up"
                    )
                    .font(SaveAtlasType.strong(13))
                    .foregroundStyle(SaveAtlasPalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(SaveAtlasPalette.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(SaveAtlasPalette.line.opacity(0.54), lineWidth: 1.4)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("drawer.saved.planAround")
            }

            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(SaveAtlasPalette.forest)
                Text(detailPlace.sourceConfirmationLabel(language: languageSettings.language))
                Spacer(minLength: 8)
                Text(savedDateLabel)
            }
            .font(SaveAtlasType.body(11))
            .foregroundStyle(SaveAtlasPalette.muted)
            .padding(.vertical, 8)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(SaveAtlasPalette.line.opacity(0.28))
                    .frame(height: 1)
            }

            HStack(spacing: 8) {
                SavePlaceShareButton(content: .place(detailPlace)) {
                    PlaceDetailActionLabel(
                        title: languageSettings.localized(english: "Share", traditionalChinese: "分享"),
                        systemImage: "square.and.arrow.up",
                        fill: SaveAtlasPalette.paper
                    )
                }

                Button {
                    if let providerURL = detailPlace.providerMapDestinationURL {
                        openURL(providerURL)
                    } else {
                        NavigationService.navigate(to: detailPlace.coordinate, name: detailPlace.name)
                    }
                } label: {
                    PlaceDetailActionLabel(
                        title: detailPlace.providerMapDestinationURL == nil
                            ? languageSettings.localized(english: "Maps", traditionalChinese: "地圖")
                            : languageSettings.localized(english: "Amap", traditionalChinese: "高德地圖"),
                        systemImage: "map.fill",
                        fill: SaveAtlasPalette.paper
                    )
                }

                if let sourceURL = detailPlace.primarySourceURL {
                    Button {
                        openURL(sourceURL)
                    } label: {
                        PlaceDetailActionLabel(
                            title: languageSettings.localized(english: "Source", traditionalChinese: "來源"),
                            systemImage: "link",
                            fill: SaveAtlasPalette.paper
                        )
                    }
                }
            }

            // One fact, one home: rating/price live in the chips row, hours in
            // Basic info, the note in "Your saved memory", the source in the
            // confirmation line — the old Memory summary panel repeated all
            // four and is gone.
            PlaceBasicInfoPanel(place: detailPlace)

            if isEditingPlace {
                placeEditor
            }

            HStack(spacing: 12) {
                Button(action: beginPlaceEdit) {
                    Label(languageSettings.text(.edit), systemImage: "pencil")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("drawer.saved.edit")
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Label(languageSettings.localized(english: "Delete", traditionalChinese: "刪除"), systemImage: "trash")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("drawer.saved.delete")
            }
            .font(SaveAtlasType.body(13))
            .buttonStyle(.plain)
            .disabled(isSavingPlaceEdit || isDeleting)

            RelatedPlaceSourcesPanel(
                place: detailPlace,
                discover: onFindRelatedSources
            )

            if let deleteError {
                Text(deleteError)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.red)
            }
            if let editError {
                Text(editError)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.red)
            }
        }
        .padding(14)
        .background {
            SavePostcardScallopedRectangle(depth: 3, pitch: 11)
                .fill(SaveAtlasPalette.paper)
        }
        .overlay {
            SavePostcardScallopedRectangle(depth: 3, pitch: 11)
                .stroke(
                    SaveAtlasPalette.line.opacity(0.46),
                    style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5])
                )
        }
        .shadow(color: SaveAtlasPalette.ink.opacity(0.055), radius: 5, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.saved.postcardBody")
        .onChange(of: place.status) { _, status in
            localStatus = status
        }
        .confirmationDialog(
            languageSettings.localized(english: "Delete \(place.name)?", traditionalChinese: "刪除「\(place.name)」？"),
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(languageSettings.localized(english: "Delete Place", traditionalChinese: "刪除地點"), role: .destructive) {
                Task { await deletePlace() }
            }
            Button(languageSettings.text(.cancel), role: .cancel) {}
        } message: {
            Text(languageSettings.localized(english: "This removes the Map Stamp from Savvy.", traditionalChinese: "這會從 Savvy 移除這個地圖章。"))
        }
        .task(id: place.id) {
            await enrichBusinessDetails()
        }
    }

    private var postcardIdentity: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                SavedPostcardPhoto(
                    imageURLs: detailPlace.businessPhotoURLStrings,
                    isSearching: isEnrichingBusinessDetails
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(languageSettings.localized(
                        english: "TO YOUR Savvy",
                        traditionalChinese: "寄給你的 Savvy"
                    ))
                    .font(SaveAtlasType.strong(10))
                    .tracking(0.75)
                    .foregroundStyle(SaveAtlasPalette.muted)

                    Text(detailPlace.name)
                        .font(SaveAtlasType.strong(20, relativeTo: .headline))
                        .foregroundStyle(SaveAtlasPalette.forest)
                        .lineLimit(2)

                    Text(postcardLocation)
                        .font(SaveAtlasType.body(13))
                        .foregroundStyle(SaveAtlasPalette.ink)
                        .lineLimit(2)

                    Text(detailPlace.category.displayName(language: languageSettings.language))
                        .font(SaveAtlasType.body(12))
                        .foregroundStyle(SaveAtlasPalette.muted)

                    Label(
                        languageSettings.localized(
                            english: "Confirmed Map Stamp",
                            traditionalChinese: "已確認地圖章"
                        ),
                        systemImage: "checkmark.seal.fill"
                    )
                    .font(SaveAtlasType.display(11))
                    .foregroundStyle(SaveAtlasPalette.forest)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 24)
                    .background(SaveAtlasPalette.mint, in: Capsule())
                }

                Spacer(minLength: 0)

                VStack(spacing: 11) {
                    ForEach(0..<4, id: \.self) { _ in
                        Rectangle()
                            .fill(SaveAtlasPalette.line.opacity(0.36))
                            .frame(width: 36, height: 1)
                    }
                }
                .padding(.top, 5)
            }

            SaveVisitIntentChooser(
                status: detailPlace.status,
                language: languageSettings.language,
                isDisabled: isUpdatingVisitIntent || isSavingPlaceEdit
            ) { intent in
                Task { await updateVisitIntent(intent) }
            }

            if let visitIntentError {
                Text(visitIntentError)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.saveError)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(languageSettings.localized(
                    english: "Your saved memory",
                    traditionalChinese: "你的收藏記憶"
                ))
                .font(SaveAtlasType.strong(12))
                .foregroundStyle(SaveAtlasPalette.forest)

                Text(memorySummary)
                    .font(SaveAtlasType.body(13))
                    .foregroundStyle(SaveAtlasPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                VStack(spacing: 18) {
                    ForEach(0..<3, id: \.self) { _ in
                        Rectangle()
                            .fill(SaveAtlasPalette.line.opacity(0.18))
                            .frame(height: 1)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.saved.postalIdentity")
    }

    private var postcardLocation: String {
        let area = detailPlace.shareAreaLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !area.isEmpty { return area }
        let address = detailPlace.address.trimmingCharacters(in: .whitespacesAndNewlines)
        return address.isEmpty
            ? languageSettings.localized(english: "Saved place", traditionalChinese: "已收藏地點")
            : address
    }

    private var savedDateLabel: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: languageSettings.language == .traditionalChinese
            ? "zh_Hant_TW"
            : "en_US_POSIX")
        formatter.setLocalizedDateFormatFromTemplate("MMM d")
        return formatter.string(from: detailPlace.createdAt)
    }

    private var memorySummary: String {
        detailPlace.memorySummary(language: languageSettings.language)
    }

    private func enrichBusinessDetails() async {
        isEnrichingBusinessDetails = true
        defer { isEnrichingBusinessDetails = false }
        guard let updatedPlace = await PlaceBusinessEnricher.enrich(detailPlace) else { return }
        guard place.id == updatedPlace.id else { return }
        enrichedPlace = updatedPlace
        // Persist so enriched photos/hours survive relaunch and sync across
        // devices; previously they lived only in this view's state. Demo and
        // offline sessions simply skip the write.
        try? await SupabaseService.shared.updatePlace(updatedPlace, previous: detailPlace)
    }

    private var placeEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(languageSettings.localized(english: "Place name", traditionalChinese: "地點名稱"), text: $editName)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(SaveAtlasPalette.paper.opacity(0.5))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            TextField(languageSettings.localized(english: "Address", traditionalChinese: "地址"), text: $editAddress)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(SaveAtlasPalette.paper.opacity(0.5))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack(spacing: 8) {
                Button {
                    isEditingPlace = false
                    editError = nil
                } label: {
                    PlaceDetailActionLabel(title: languageSettings.text(.cancel), systemImage: "xmark", fill: SaveAtlasPalette.paper)
                }
                .disabled(isSavingPlaceEdit)

                Button {
                    savePlaceEdit()
                } label: {
                    PlaceDetailActionLabel(
                        title: isSavingPlaceEdit ? languageSettings.text(.saving) : languageSettings.text(.save),
                        systemImage: "checkmark",
                        fill: SaveAtlasPalette.kraft.opacity(0.8)
                    )
                }
                .disabled(isSavingPlaceEdit)
            }
        }
        .padding(10)
        .background(SaveAtlasPalette.paper.opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(SaveAtlasPalette.line.opacity(0.35), lineWidth: 1)
        )
    }

    private func beginPlaceEdit() {
        editName = detailPlace.name
        editAddress = detailPlace.address
        editError = nil
        isEditingPlace = true
    }

    private func updateVisitIntent(_ status: PlaceStatus) async {
        guard status != detailPlace.status else { return }
        let previousStatus = localStatus
        isUpdatingVisitIntent = true
        visitIntentError = nil
        localStatus = status
        defer { isUpdatingVisitIntent = false }

        var updatedPlace = detailPlace
        updatedPlace.status = status
        do {
            try await onUpdatePlace(updatedPlace)
            enrichedPlace = updatedPlace
        } catch {
            localStatus = previousStatus
            visitIntentError = error.localizedDescription
        }
    }

    private func savePlaceEdit() {
        let trimmedName = editName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAddress = editAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            editError = languageSettings.localized(english: "Place name cannot be empty.", traditionalChinese: "地點名稱不能空白。")
            return
        }

        isSavingPlaceEdit = true
        editError = nil

        var updatedPlace = detailPlace
        updatedPlace.name = trimmedName
        updatedPlace.address = trimmedAddress.isEmpty ? detailPlace.address : trimmedAddress

        Task {
            do {
                try await onUpdatePlace(updatedPlace)
                await MainActor.run {
                    enrichedPlace = updatedPlace
                    isEditingPlace = false
                    isSavingPlaceEdit = false
                }
            } catch {
                await MainActor.run {
                    editError = error.localizedDescription
                    isSavingPlaceEdit = false
                }
            }
        }
    }

    private func deletePlace() async {
        guard !isDeleting else { return }
        isDeleting = true
        deleteError = nil
        defer { isDeleting = false }

        do {
            try await onDeletePlace()
        } catch {
            deleteError = error.localizedDescription
        }
    }
}

/// Drawer saved-place postcard (104pt). G2: mark Google session photos
/// only. Own / friend URLs stay unmarked. Sources are
/// `Place.businessPhotoURLStrings` — live enricher Places URLs (Google),
/// in-memory `businessPhotoUrls`, and `sourceImageUrl` (social / import /
/// leftover Google until G9). Persist no longer writes photo URLs.
struct SavedPostcardPhoto: View {
    let imageURLs: [String]
    let isSearching: Bool
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: GooglePlacesPhotoSourceMarkMetrics.gapAbove) {
            photo
            if showsGooglePhoto {
                GooglePlacesPhotoSourceMark(style: .footer)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(postcardAccessibilityLabel)
    }

    private var photoURL: URL? {
        imageURLs.first.flatMap(URL.init(string:))
    }

    private var showsGooglePhoto: Bool {
        GooglePlacesPhotoSourceMarkMetrics.displaysGooglePhoto(
            photoURL,
            availableWidth: 104,
            dynamicType: dynamicTypeSize
        )
    }

    private var postcardAccessibilityLabel: String {
        if showsGooglePhoto {
            return "\(isSearching ? "Finding business photo" : "Saved place photo"), \(GooglePlacesPhotoSourceMarkMetrics.voiceOverLabel(language: languageSettings.language))"
        }
        return isSearching ? "Finding business photo" : "Saved place photo"
    }

    private var photo: some View {
        Group {
            if let url = photoURL,
               !GooglePlacesPhotoURL.isGooglePlacesPhotoURL(url) || showsGooglePhoto {
                CachedAsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .empty:
                        ProgressView()
                            .tint(SaveAtlasPalette.forest)
                    case .failure:
                        fallback
                    @unknown default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: 104, height: 104)
        .background(SaveAtlasPalette.mint.opacity(0.46))
        .clipped()
        .padding(4)
        .background(SaveAtlasPalette.paper)
        .overlay {
            Rectangle()
                .stroke(SaveAtlasPalette.line.opacity(0.52), lineWidth: 1)
        }
        .rotationEffect(.degrees(-1.2))
        .shadow(color: SaveAtlasPalette.ink.opacity(0.06), radius: 3, y: 2)
    }

    private var fallback: some View {
        Rectangle()
            .fill(SaveAtlasPalette.mint.opacity(0.48))
            .overlay {
                Image(systemName: isSearching ? "hourglass" : "photo.on.rectangle.angled")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(SaveAtlasPalette.forest.opacity(0.72))
            }
    }
}

private struct SocialPlaceDetailCard: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let place: Place
    let onSave: () -> Void

    var body: some View {
        PostcardDetailPaper(
            tint: SaveAtlasPalette.honey,
            accessibilityIdentifier: "drawer.social.postcardBody"
        ) {
            PlaceBusinessPhotoCarousel(
                imageURLs: place.businessPhotoURLStrings,
                googlePlaceId: place.googlePlaceId
            )

            HStack(spacing: 8) {
                CategoryPill(category: place.category, isSelected: true)
                if let rating = place.googleRating ?? place.rating {
                    MapDetailChip(icon: "star.fill", text: String(format: "%.1f", rating))
                }
                Spacer(minLength: 0)
            }

            if let signal = place.socialSignal {
                PostcardReceiptSection(
                    title: languageSettings.localized(english: "Social signal", traditionalChinese: "社群訊號"),
                    systemImage: signal.kind.pinSystemImage,
                    tint: SaveAtlasPalette.honey
                ) {
                    Label(signal.displayText, systemImage: signal.kind.pinSystemImage)
                        .font(SaveAtlasType.strong(13))
                        .foregroundStyle(SaveAtlasPalette.ink)
                    Text(signal.detailText)
                        .font(SaveAtlasType.body(12))
                        .foregroundStyle(SaveAtlasPalette.muted)
                }
            }

            PostcardReceiptSection(
                title: languageSettings.localized(english: "Place receipt", traditionalChinese: "地點憑證"),
                systemImage: "mappin.and.ellipse",
                tint: SaveAtlasPalette.honey
            ) {
                VStack(spacing: 8) {
                    UnsavedCandidateInfoRow(
                        title: languageSettings.localized(english: "Category", traditionalChinese: "類別"),
                        value: place.category.displayName(language: languageSettings.language)
                    )
                    UnsavedCandidateInfoRow(
                        title: languageSettings.localized(english: "Address", traditionalChinese: "地址"),
                        value: place.address.isEmpty
                            ? languageSettings.localized(english: "Address not confirmed", traditionalChinese: "地址尚未確認")
                            : place.address
                    )
                    UnsavedCandidateInfoRow(
                        title: languageSettings.localized(english: "Source", traditionalChinese: "來源"),
                        value: place.sourceConfirmationLabel(language: languageSettings.language)
                    )
                }

                Text(place.memorySummary(language: languageSettings.language))
                    .font(SaveAtlasType.body(12))
                    .foregroundStyle(SaveAtlasPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: onSave) {
                Label(languageSettings.localized(english: "Save to my Savvy", traditionalChinese: "保存到我的 Savvy"), systemImage: "plus.circle.fill")
                    .font(SaveAtlasType.strong(14))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(SaveAtlasPalette.coral)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(SaveAtlasPalette.ink.opacity(0.18), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("drawer.social.primaryAction")
        }
    }
}

private struct MapDetailChip: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption2.weight(.bold))
            Text(text)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundColor(.saveCocoa)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(SaveAtlasPalette.paper.opacity(0.38))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(SaveAtlasPalette.line.opacity(0.30), lineWidth: 1))
    }
}

private struct AddToListPanel: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let title: String
    let lists: [SaveCollaborativeList]
    let onCreateList: () -> SaveCollaborativeList
    let onAddToList: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: "person.2.wave.2.fill")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.saveInk)
                Spacer()
            }

            if lists.isEmpty {
                Button(action: {
                    let list = onCreateList()
                    onAddToList(list.id)
                }) {
                    Label(languageSettings.localized(english: "Create list and add", traditionalChinese: "建立清單並加入"), systemImage: "plus")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.saveInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(SaveAtlasPalette.kraft.opacity(0.72))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(SaveAtlasPalette.line, lineWidth: 1.4)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    ForEach(lists) { list in
                        Button(list.title) {
                            onAddToList(list.id)
                        }
                    }
                    Divider()
                    Button(languageSettings.localized(english: "New list", traditionalChinese: "新清單")) {
                        let list = onCreateList()
                        onAddToList(list.id)
                    }
                } label: {
                    Label(languageSettings.localized(english: "Choose list", traditionalChinese: "選擇清單"), systemImage: "list.bullet.rectangle")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.saveInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(SaveAtlasPalette.kraft.opacity(0.72))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(SaveAtlasPalette.line, lineWidth: 1.4)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
        }
        .padding(12)
        .background(SaveAtlasPalette.canvas.opacity(0.32))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(SaveAtlasPalette.line.opacity(0.26), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct ReviewCandidateDetailCard: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.useSaveBrandDetailStyle) private var useBrandDetailStyle
    var candidate: PlaceReviewCandidate
    var captureTripName: String?
    var isWorking: Bool
    var onFindExactPlace: () -> Void
    var onFocusOnMap: (() -> Void)? = nil
    var onAddClue: (() -> Void)? = nil
    var onSave: (String?) -> Void
    var onSaveMapCandidate: ((SaveMapCandidate) -> Void)? = nil
    var onReject: () -> Void
    var onSaveSourceOnly: () -> Void
    var onInvestigateMore: () -> Void
    @State private var displayNameDraft: String
    @State private var inlineMatches: [PlaceProviderMatch] = []
    @State private var isResolvingInline = false
    @State private var didAttemptInlineResolve = false

    init(
        candidate: PlaceReviewCandidate,
        captureTripName: String?,
        isWorking: Bool,
        onFindExactPlace: @escaping () -> Void,
        onFocusOnMap: (() -> Void)? = nil,
        onAddClue: (() -> Void)? = nil,
        onSave: @escaping (String?) -> Void,
        onSaveMapCandidate: ((SaveMapCandidate) -> Void)? = nil,
        onReject: @escaping () -> Void,
        onSaveSourceOnly: @escaping () -> Void,
        onInvestigateMore: @escaping () -> Void
    ) {
        self.candidate = candidate
        self.captureTripName = captureTripName
        self.isWorking = isWorking
        self.onFindExactPlace = onFindExactPlace
        self.onFocusOnMap = onFocusOnMap
        self.onAddClue = onAddClue
        self.onSave = onSave
        self.onSaveMapCandidate = onSaveMapCandidate
        self.onReject = onReject
        self.onSaveSourceOnly = onSaveSourceOnly
        self.onInvestigateMore = onInvestigateMore
        _displayNameDraft = State(initialValue: candidate.name)
    }

    @ViewBuilder
    var body: some View {
        if useBrandDetailStyle { capturePlaceCard }
        else { legacyReviewCard }
    }

    private var capturePlaceCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: candidate.category?.iconName ?? "mappin.and.ellipse")
                .font(.system(size: 28, weight: .semibold)).foregroundStyle(Color(hex: "111111"))
                .frame(width: 72, height: 72)
                .background(Color(hex: "F2F2F5"), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityHidden(true)
            Text(candidate.name).font(.system(.title, design: .rounded, weight: .bold))
                .foregroundStyle(Color(hex: "111111"))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("capture.place.title")
            Text(presentationContextLine).font(.body).foregroundStyle(Color(hex: "66666B"))
                .fixedSize(horizontal: false, vertical: true)
            if let summary = ReviewSourceReceiptPresentation(candidate: candidate).summary {
                Text(summary).font(.subheadline).foregroundStyle(Color(hex: "66666B"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let source = ReviewSourceReceiptPresentation(candidate: candidate).sourceURL,
               source.user == nil, source.password == nil, source.host != nil {
                Link(languageSettings.localized(english: "View source", traditionalChinese: "查看來源"), destination: source)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color(hex: "111111"))
                    .tint(Color(hex: "111111"))
                    .frame(minHeight: 44)
            }
            if !primaryAction.confirmsMapStamp {
                if isResolvingInline {
                    HStack(spacing: 10) {
                        ProgressView().tint(Color(hex: "111111"))
                        Text(languageSettings.localized(english: "Matching place…", traditionalChinese: "正在比對確切地點…"))
                            .font(.subheadline)
                            .foregroundStyle(Color(hex: "66666B"))
                    }
                    .padding(.vertical, 6)
                } else if !inlineMatches.isEmpty, let onSaveMapCandidate {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(languageSettings.localized(english: "Confirm exact place", traditionalChinese: "點一下直接確認收藏"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(hex: "66666B"))
                        ForEach(inlineMatches.prefix(3), id: \.id) { match in
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(match.name)
                                        .font(.headline)
                                        .foregroundStyle(Color(hex: "111111"))
                                        .lineLimit(2)
                                    if !match.address.isEmpty {
                                        Text(match.address)
                                            .font(.caption)
                                            .foregroundStyle(Color(hex: "66666B"))
                                            .lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 8)
                                Button {
                                    onSaveMapCandidate(mapCandidate(from: match))
                                } label: {
                                    Text(languageSettings.localized(english: "Save", traditionalChinese: "收藏"))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.white)
                                        .padding(.horizontal, 16)
                                        .frame(minHeight: 38)
                                        .background(Color(hex: "111111"), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(isWorking)
                            }
                            .padding(14)
                            .background(Color(hex: "F2F2F5"), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                } else {
                    Text(languageSettings.localized(english: "Which place did you mean? Choose its exact location before saving.",
                                                    traditionalChinese: "找不到直接對應的分店，可手動搜尋確切地點。"))
                        .font(.body).foregroundStyle(Color(hex: "66666B"))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if primaryAction.confirmsMapStamp || inlineMatches.isEmpty || onSaveMapCandidate == nil {
                Button(action: primaryAction.confirmsMapStamp ? performPrimaryAction : onFindExactPlace) {
                    HStack(spacing: 8) {
                        if isWorking { ProgressView().tint(.white) }
                        Text(primaryAction.confirmsMapStamp
                             ? languageSettings.localized(english: "Save", traditionalChinese: "收藏")
                             : languageSettings.localized(english: "Find this place", traditionalChinese: "搜尋其他地點"))
                    }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(Color.white)
                    .background(Color(hex: "111111"), in: Capsule())
                }
                .buttonStyle(.plain).disabled(isWorking)
                .accessibilityIdentifier("capture.place.save")
            } else {
                Button(action: onFindExactPlace) {
                    Text(languageSettings.localized(english: "Search another place", traditionalChinese: "搜尋其他地點"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(hex: "111111"))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color(hex: "F2F2F5"), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isWorking)
                .accessibilityIdentifier("capture.place.change")
            }
            if primaryAction.confirmsMapStamp {
                Button(action: onFindExactPlace) {
                    Text(languageSettings.localized(english: "Choose another place", traditionalChinese: "改選其他地點"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(hex: "111111"))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color(hex: "F2F2F5"), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isWorking)
                .accessibilityIdentifier("capture.place.change")
            }
        }
        .foregroundStyle(Color(hex: "111111"))
        .preferredColorScheme(.light)
        .task(id: candidate.id) {
            await resolveInlineCandidatesIfNeeded()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capture.place.card")
    }

    private func resolveInlineCandidatesIfNeeded() async {
        guard !primaryAction.confirmsMapStamp,
              !didAttemptInlineResolve,
              onSaveMapCandidate != nil else { return }
        let query = [candidate.name, candidate.address]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !query.isEmpty else { return }
        didAttemptInlineResolve = true
        isResolvingInline = true
        defer { isResolvingInline = false }
        if let matches = try? await PlaceResolverService.shared.searchPlace(query: query, near: nil) {
            inlineMatches = Array(matches.prefix(3))
        }
    }

    private func mapCandidate(from match: PlaceProviderMatch) -> SaveMapCandidate {
        let providerPlatform: SourcePlatform = switch match.provider {
        case .amap: .amap
        case .appleMaps: .appleMaps
        case .googlePlaces: .googleMaps
        case .baidu: .baidu
        }
        return SaveMapCandidate(
            id: "\(match.provider.rawValue):\(match.id)",
            title: match.name,
            subtitle: match.address,
            latitude: match.latitude,
            longitude: match.longitude,
            category: PlaceCategory.from(googleTypes: match.types) ?? candidate.category,
            rating: match.rating,
            reviewCount: match.reviewCount,
            sourceURL: ReviewSourceReceiptPresentation(candidate: candidate).sourceURL?.absoluteString,
            sourcePlatform: providerPlatform,
            evidence: candidate.evidence + ["Resolved via \(match.provider.rawValue)"]
        )
    }

    private var legacyReviewCard: some View {
        PostcardDetailPaper(
            tint: candidate.hasSavableLocation ? SaveAtlasPalette.sky : SaveAtlasPalette.coral,
            accessibilityIdentifier: "drawer.review.postcardBody"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                ReviewCandidateContextHero(
                    candidate: candidate,
                    captureTripName: captureTripName,
                    eyebrow: presentationEyebrow,
                    title: presentation.title,
                    contextLine: presentationContextLine,
                    // Reliable coordinates focus this candidate. Source-only
                    // or missing coords still run Find exact place.
                    onOpenOnMap: {
                        if candidate.hasReliableCoordinates {
                            (onFocusOnMap ?? onFindExactPlace)()
                        } else {
                            onFindExactPlace()
                        }
                    }
                )

                Text(languageSettings.localized(english: candidate.reviewNextStep.english,
                    traditionalChinese: candidate.reviewNextStep.traditionalChinese))
                    .font(SaveAtlasType.body(13))
                    .foregroundStyle(SaveAtlasPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("drawer.review.missingClue")

                VStack(alignment: .leading, spacing: 10) {
                    CandidateActionButton(
                        title: primaryActionTitle,
                        systemImage: primaryAction.systemImage,
                        fill: SaveAtlasPalette.coral,
                        foreground: .white,
                        disabled: isWorking,
                        action: performPrimaryAction
                    )
                    .accessibilityIdentifier("drawer.review.primaryAction")

                    if primaryAction.confirmsMapStamp {
                        CandidateActionButton(
                            title: languageSettings.localized(english: "Choose another place", traditionalChinese: "改選其他地點"),
                            systemImage: "location.magnifyingglass", fill: SaveAtlasPalette.paper,
                            disabled: isWorking, action: onFindExactPlace)
                            .accessibilityIdentifier("drawer.review.changePlace")
                    } else if let onAddClue {
                        CandidateActionButton(
                            title: languageSettings.localized(english: "Search for this place", traditionalChinese: "搜尋這個地點"),
                            systemImage: "location.magnifyingglass", fill: SaveAtlasPalette.paper,
                            disabled: isWorking, action: onAddClue)
                            .accessibilityIdentifier("drawer.review.addClue")
                    }

                    Button(role: .destructive, action: onReject) {
                        Label(languageSettings.localized(english: "Not this place", traditionalChinese: "不是這間"), systemImage: "xmark")
                            .font(SaveAtlasType.strong(14))
                            .foregroundStyle(SaveAtlasPalette.ink)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(SaveAtlasPalette.paper, in: RoundedRectangle(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(SaveAtlasPalette.line.opacity(0.42), lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking)
                    .accessibilityIdentifier("drawer.review.reject")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("drawer.review.firstViewport")

                VStack(alignment: .leading, spacing: 12) {
                    ReviewCandidateNextStepPanel(candidate: candidate)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(languageSettings.localized(english: "Place name", traditionalChinese: "地點名稱"))
                            .font(SaveAtlasType.strong(10))
                            .tracking(0.45)
                            .foregroundStyle(SaveAtlasPalette.muted)
                        TextField(candidate.name, text: $displayNameDraft)
                            .textFieldStyle(.plain)
                            .font(SaveAtlasType.body(15))
                            .foregroundStyle(SaveAtlasPalette.ink)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .background(SaveAtlasPalette.paper)
                            .overlay(
                                Rectangle()
                                    .stroke(SaveAtlasPalette.line.opacity(0.42), lineWidth: 1)
                            )
                    }

                    CandidateActionButton(
                        title: candidate.captureId == nil
                            ? languageSettings.localized(english: "Investigate", traditionalChinese: "繼續調查")
                            : languageSettings.localized(english: "Reanalyze source", traditionalChinese: "重新解析來源"),
                        systemImage: "sparkle.magnifyingglass",
                        fill: SaveAtlasPalette.paper,
                        disabled: isWorking,
                        action: onInvestigateMore
                    )
                    .accessibilityIdentifier("drawer.review.reanalyze")

                    Menu {
                        Button(action: onSaveSourceOnly) {
                            Label(languageSettings.localized(english: "Keep source only", traditionalChinese: "只留來源"), systemImage: "tray.and.arrow.down")
                        }
                    } label: {
                        Label(languageSettings.localized(english: "More review actions", traditionalChinese: "更多確認動作"), systemImage: "ellipsis.circle")
                            .font(SaveAtlasType.strong(12))
                            .foregroundStyle(SaveAtlasPalette.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(SaveAtlasPalette.paper)
                            .overlay(
                                Rectangle()
                                    .stroke(SaveAtlasPalette.line.opacity(0.42), lineWidth: 1)
                            )
                    }
                    .disabled(isWorking)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("drawer.review.belowFold")
            }
        }
        .opacity(isWorking ? 0.65 : 1)
    }

    private var presentation: SavePlaceDrawerPresentation {
        SavePlaceDrawerPresentation(reviewCandidate: candidate)
    }

    private var primaryAction: SavePlaceActionResolution {
        SavePlaceActionResolution(candidate: candidate)
    }

    private var primaryActionTitle: String {
        if primaryAction.confirmsMapStamp {
            return languageSettings.localized(english: "Confirm and save", traditionalChinese: "確認並儲存")
        }
        return primaryAction.kind.displayName(language: languageSettings.language)
    }

    private var presentationEyebrow: String {
        if candidate.status == "source_only" {
            return languageSettings.localized(english: "Source-only clue · Not on your map", traditionalChinese: "只留來源的線索 · 不會出現在地圖")
        }
        return candidate.hasSavableLocation
            ? languageSettings.localized(english: "Review Candidate · Check before saving", traditionalChinese: "待確認地點 · 保存前請先檢查")
            : languageSettings.localized(english: "Clue · Needs exact place", traditionalChinese: "線索 · 需要精確地點")
    }

    private var presentationContextLine: String {
        if candidate.hasSavableLocation {
            let address = candidate.address.trimmingCharacters(in: .whitespacesAndNewlines)
            return address.isEmpty
                ? languageSettings.localized(english: "Likely match", traditionalChinese: "可能符合")
                : address
        }
        if let city = candidate.city, !city.isEmpty { return city }
        return languageSettings.localized(english: "Source clue", traditionalChinese: "來源線索")
    }

    private func performPrimaryAction() {
        if primaryAction.confirmsMapStamp {
            onSave(nameOverride)
        } else {
            onFindExactPlace()
        }
    }

    private var nameOverride: String? {
        let trimmed = displayNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let original = candidate.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != original else { return nil }
        return trimmed
    }
}

struct ReviewSourceReceiptPresentation: Equatable {
    let sourceURL: URL?
    let sourcePlatform: SourcePlatform
    let domain: String?
    let handle: String?
    let summary: String?

    init(candidate: PlaceReviewCandidate) {
        let sourceURL = Self.evidenceValue(after: ["Source URL:"], in: candidate.evidence)
            .flatMap(Self.firstURL(in:))
        self.sourceURL = sourceURL
        sourcePlatform = SourcePlatform.from(urlString: sourceURL?.absoluteString)
        if let host = sourceURL?.host()?.lowercased() {
            domain = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        } else {
            domain = nil
        }
        handle = Self.normalizedHandle(Self.evidenceValue(
            after: ["Creator handle:", "Source handle:"],
            in: candidate.evidence
        ))
        summary = Self.summary(for: candidate)
    }

    private static func firstURL(in line: String) -> URL? {
        line
            .split(whereSeparator: \.isWhitespace)
            .compactMap { rawToken -> URL? in
                let token = rawToken.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[]{}.,;\"'"))
                guard token.hasPrefix("http://") || token.hasPrefix("https://") else { return nil }
                return URL(string: token)
            }
            .first
    }

    private static func evidenceValue(after prefixes: [String], in evidence: [String]) -> String? {
        for line in evidence.flatMap({ $0.components(separatedBy: .newlines) }) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let prefix = prefixes.first(where: {
                trimmed.range(of: $0, options: [.anchored, .caseInsensitive]) != nil
            }) {
                let value = String(trimmed.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { return value }
            }
        }
        return nil
    }

    private static func normalizedHandle(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.hasPrefix("@") ? trimmed : "@\(trimmed)"
    }

    private static func summary(for candidate: PlaceReviewCandidate) -> String? {
        let preferredPrefixes = [
            "Caption:", "Post caption:", "Caption snippet:", "Source text:", "Source title:"
        ]
        return evidenceValue(after: preferredPrefixes, in: candidate.evidence).map(limited)
    }

    private static func limited(_ value: String) -> String {
        guard value.count > 150 else { return value }
        return "\(value.prefix(147))…"
    }
}

private struct ReviewCandidateContextHero: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let candidate: PlaceReviewCandidate
    let captureTripName: String?
    let eyebrow: String
    let title: String
    let contextLine: String
    var onOpenOnMap: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let captureTripName = normalizedCaptureTripName {
                Text(languageSettings.localized(
                    english: "Collecting for \(captureTripName)",
                    traditionalChinese: "為「\(captureTripName)」收集"
                ))
                .font(SaveAtlasType.strong(10))
                .tracking(0.45)
                .foregroundStyle(SaveAtlasPalette.forest)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(SaveAtlasPalette.kraft.opacity(0.58), in: Capsule())
            }

            Text(eyebrow)
                .font(SaveAtlasType.strong(10))
                .tracking(0.55)
                .foregroundStyle(SaveAtlasPalette.muted)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)

            Text(title)
                .font(SaveAtlasType.strong(20, relativeTo: .headline))
                .foregroundStyle(SaveAtlasPalette.forest)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)

            Text(contextLine)
                .font(SaveAtlasType.body(12))
                .foregroundStyle(SaveAtlasPalette.muted)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)

            sourceReceiptCanvas

            if let onOpenOnMap, coordinate != nil {
                Button(action: onOpenOnMap) {
                    Text(languageSettings.localized(
                        english: "Open on the map",
                        traditionalChinese: "在地圖上打開"
                    ))
                    .font(SaveAtlasType.strong(12))
                    .foregroundStyle(SaveAtlasPalette.forest)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(SaveAtlasPalette.paper)
                    .overlay {
                        Rectangle()
                            .stroke(SaveAtlasPalette.line.opacity(0.42), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("drawer.review.heroMap")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SaveAtlasPalette.paper)
        .overlay {
            Rectangle()
                .stroke(SaveAtlasPalette.line.opacity(0.28), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.review.contextHero")
        .accessibilityLabel(accessibilityLabel)
    }

    private var sourceReceiptCanvas: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(sourcePlatformLabel, systemImage: sourcePlatformSymbol)
                .font(SaveAtlasType.strong(11))
                .foregroundStyle(SaveAtlasPalette.forest)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(SaveAtlasPalette.sky.opacity(0.62), in: Capsule())

            if let handle = sourceReceipt.handle {
                Text(languageSettings.localized(
                    english: "Source account \(handle)",
                    traditionalChinese: "來源帳號 \(handle)"
                ))
                .font(SaveAtlasType.strong(15, relativeTo: .headline))
                .foregroundStyle(SaveAtlasPalette.ink)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            } else if let domain = sourceReceipt.domain {
                Text(domain)
                    .font(SaveAtlasType.strong(15, relativeTo: .headline))
                    .foregroundStyle(SaveAtlasPalette.ink)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            }

            Text(sourceReceipt.summary ?? languageSettings.localized(
                english: "Source preserved. Add an address, map link, or clearer caption to identify the exact place.",
                traditionalChinese: "來源已保留。補上地址、地圖連結或更清楚的貼文說明，才能找到精確地點。"
            ))
            .font(SaveAtlasType.body(12))
            .foregroundStyle(SaveAtlasPalette.muted)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(SaveAtlasPalette.canvas.opacity(0.72))
        .overlay {
            Rectangle()
                .stroke(SaveAtlasPalette.line.opacity(0.22), lineWidth: 1)
        }
    }

    private var sourceReceipt: ReviewSourceReceiptPresentation {
        ReviewSourceReceiptPresentation(candidate: candidate)
    }

    private var sourcePlatformLabel: String {
        switch sourceReceipt.sourcePlatform {
        case .instagram:
            return "Instagram"
        case .threads:
            return "Threads"
        case .xiaohongshu:
            return languageSettings.localized(english: "Xiaohongshu", traditionalChinese: "小紅書")
        case .douyin:
            return languageSettings.localized(english: "Douyin", traditionalChinese: "抖音")
        case .dianping:
            return languageSettings.localized(english: "Dianping", traditionalChinese: "大眾點評")
        case .meituan:
            return languageSettings.localized(english: "Meituan", traditionalChinese: "美團")
        case .taobaoInstantCommerce:
            return languageSettings.localized(english: "Taobao Instant Commerce", traditionalChinese: "淘寶閃購")
        case .googleMaps:
            return "Google Maps"
        case .appleMaps:
            return languageSettings.localized(english: "Apple Maps", traditionalChinese: "Apple 地圖")
        case .amap:
            return languageSettings.localized(english: "Amap", traditionalChinese: "高德地圖")
        case .baidu:
            return languageSettings.localized(english: "Baidu Maps", traditionalChinese: "百度地圖")
        case .other:
            return languageSettings.localized(english: "Web source", traditionalChinese: "網頁來源")
        }
    }

    private var sourcePlatformSymbol: String {
        switch sourceReceipt.sourcePlatform {
        case .instagram: return "camera.fill"
        case .threads: return "text.bubble.fill"
        case .xiaohongshu: return "book.closed.fill"
        case .douyin: return "music.note"
        case .dianping, .meituan, .taobaoInstantCommerce: return "fork.knife"
        case .googleMaps, .appleMaps, .amap, .baidu: return "map.fill"
        case .other: return "link"
        }
    }

    private var coordinate: CLLocationCoordinate2D? {
        guard candidate.hasReliableCoordinates,
              let latitude = candidate.latitude,
              let longitude = candidate.longitude,
              (-90...90).contains(latitude),
              (-180...180).contains(longitude)
        else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    private var normalizedCaptureTripName: String? {
        guard let captureTripName else { return nil }
        let trimmed = captureTripName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var accessibilityLabel: String {
        var parts = [eyebrow, title, contextLine, sourcePlatformLabel]
        if let handle = sourceReceipt.handle {
            parts.append(handle)
        } else if let domain = sourceReceipt.domain {
            parts.append(domain)
        }
        if let summary = sourceReceipt.summary {
            parts.append(summary)
        }
        if let normalizedCaptureTripName {
            parts.append(languageSettings.localized(
                english: "Collecting for trip \(normalizedCaptureTripName)",
                traditionalChinese: "正在為行程「\(normalizedCaptureTripName)」收集"
            ))
        }
        return parts.joined(separator: ", ")
    }
}

private struct ReviewCandidateNextStepPanel: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.openURL) private var openURL
    var candidate: PlaceReviewCandidate

    var body: some View {
        PostcardReceiptSection(
            title: languageSettings.localized(english: "Next step", traditionalChinese: "下一步"),
            systemImage: candidate.hasReliableCoordinates || candidate.hasProviderMap ? "checkmark.seal.fill" : "sparkle.magnifyingglass",
            tint: candidate.hasReliableCoordinates || candidate.hasProviderMap ? SaveAtlasPalette.sky : SaveAtlasPalette.coral
        ) {
            Text(nextStepText)
                .font(SaveAtlasType.strong(13))
                .foregroundStyle(SaveAtlasPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(summaryText)
                .font(SaveAtlasType.body(12))
                .foregroundStyle(SaveAtlasPalette.muted)
                .fixedSize(horizontal: false, vertical: true)

            if let actionURL {
                Button {
                    openURL(actionURL)
                } label: {
                    Label(actionTitle, systemImage: candidate.hasProviderMap ? "map.fill" : "link")
                        .font(SaveAtlasType.strong(11))
                        .foregroundStyle(SaveAtlasPalette.forest)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(SaveAtlasPalette.sky.opacity(0.52))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(SaveAtlasPalette.forest.opacity(0.32), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(languageSettings.localized(english: "Open review candidate source", traditionalChinese: "打開待確認地點來源"))
            }
        }
    }

    private var nextStepText: String {
        if candidate.isAnalysisPending {
            return languageSettings.localized(english: "Source saved; analysis pending", traditionalChinese: "來源已保存，分析待完成")
        }
        if candidate.hasReliableCoordinates {
            return languageSettings.localized(
                english: "Check the name/address. If it is correct, tap Confirm and save.",
                traditionalChinese: "確認名稱和地址正確後，點「確認並儲存」。"
            )
        }
        if candidate.hasProviderMap {
            return languageSettings.localized(
                english: "Open the exact Amap place to verify it, then confirm to save this Map Stamp.",
                traditionalChinese: "先開啟精確的高德地點確認，正確後即可確認並保存這個地圖章。"
            )
        }
        return languageSettings.localized(
            english: "Tap Find exact place. If no match appears, add one more clue.",
            traditionalChinese: "先點「找精確地點」。找不到時，再補一個線索。"
        )
    }

    private var summaryText: String {
        if candidate.isAnalysisPending {
            return languageSettings.localized(
                english: "The original source is preserved. Use Reanalyze source later; no place has been saved to your map.",
                traditionalChinese: "原始來源已保留，稍後可點「重新解析來源」；尚未存入任何地圖地點。"
            )
        }
        if candidate.hasReliableCoordinates {
            let address = candidate.address.trimmingCharacters(in: .whitespacesAndNewlines)
            if !address.isEmpty {
                return languageSettings.localized(
                    english: "Savvy found \(candidate.name) at \(address).",
                    traditionalChinese: "Savvy 找到「\(candidate.name)」：\(address)。"
                )
            }
            return languageSettings.localized(
                english: "Savvy found a likely map match for \(candidate.name).",
                traditionalChinese: "Savvy 找到「\(candidate.name)」的可能地圖結果。"
            )
        }
        if candidate.hasProviderMap {
            return languageSettings.localized(
                english: "The exact Amap location is ready to save without being mislabeled as an Apple Map pin.",
                traditionalChinese: "精確高德位置已可保存；Savvy 不會把它錯標成 Apple 地圖座標。"
            )
        }

        if let failure = candidate.sourceFailureReason {
            return languageSettings.localized(english: failure.englishMessage, traditionalChinese: failure.traditionalChineseMessage)
        }
        let missing = candidate.missingInfo
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(2)
            .joined(separator: "、")
        if !missing.isEmpty {
            return languageSettings.localized(
                english: "Still missing: \(missing).",
                traditionalChinese: "還缺：\(missing)。"
            )
        }
        return languageSettings.localized(
            english: "Savvy saved the source clue, but still needs an exact place before saving.",
            traditionalChinese: "Savvy 已保存來源線索，但保存前仍需要精確地點。"
        )
    }

    private var sourceURL: URL? {
        candidate.evidence.compactMap(Self.firstURL(in:)).first
    }

    private var actionURL: URL? {
        candidate.providerMapURL ?? sourceURL
    }

    private var actionTitle: String {
        if candidate.hasProviderMap {
            return languageSettings.localized(english: "Open in Amap", traditionalChinese: "用高德地圖開啟")
        }
        return languageSettings.localized(english: "Open source", traditionalChinese: "打開來源")
    }

    private static func firstURL(in line: String) -> URL? {
        line
            .split(whereSeparator: \.isWhitespace)
            .compactMap { rawToken -> URL? in
                let token = rawToken.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[]{}.,;\"'"))
                if token.hasPrefix("http://") || token.hasPrefix("https://") {
                    return URL(string: token)
                }
                return nil
            }
            .first
    }
}

private struct UnsavedMapCandidateCard: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.useSaveBrandDetailStyle) private var useBrandDetailStyle
    var candidate: SaveMapCandidate
    var isWorking: Bool
    var onSave: (SaveMapCandidate) -> Void
    @State private var enrichedCandidate: SaveMapCandidate?
    @State private var isEnrichingPhoto = false

    /// The candidate this card renders: prefers the freshly enriched Google
    /// Places details (photos, rating, hours, address), otherwise whatever the
    /// tap carried. Enrichment happens here because the map's selection-bound
    /// enrichment dies the moment the detail surface clears the selection.
    private var displayCandidate: SaveMapCandidate {
        if let enrichedCandidate, enrichedCandidate.id == candidate.id {
            return enrichedCandidate
        }
        return candidate
    }

    private var displayPhotoURLStrings: [String] {
        displayCandidate.businessPhotoURLStrings
    }

    var body: some View {
        Group {
            if useBrandDetailStyle { brandContent }
            else { legacyContent }
        }
        .opacity(isWorking ? 0.65 : 1)
        .task(id: candidate.id) { await enrichCandidatePhotos() }
    }

    private var legacyContent: some View {
        PostcardDetailPaper(
            tint: SaveAtlasPalette.lavender,
            accessibilityIdentifier: "drawer.unsaved.postcardBody"
        ) {
            HStack(alignment: .top, spacing: 8) {
                UnsavedCandidateFact(title: languageSettings.localized(english: "Rating", traditionalChinese: "評分"), value: ratingText)
                UnsavedCandidateFact(title: languageSettings.localized(english: "Reviews", traditionalChinese: "評論"), value: reviewText ?? "—")
                UnsavedCandidateFact(
                    title: languageSettings.localized(english: "Distance", traditionalChinese: "距離"),
                    value: displayCandidate.distanceLabel ?? languageSettings.localized(english: "On map", traditionalChinese: "在地圖上"),
                    valueColor: displayCandidate.distanceLabel == nil ? .saveCocoa.opacity(0.68) : .saveInk
                )
            }
            .padding(.vertical, 2)

            PlaceBusinessPhotoCarousel(
                imageURLs: displayPhotoURLStrings,
                isSearching: isEnrichingPhoto,
                googlePlaceId: UUID(uuidString: displayCandidate.id) == nil ? displayCandidate.id : nil
            )

            PostcardReceiptSection(
                title: languageSettings.localized(english: "Place receipt", traditionalChinese: "地點憑證"),
                systemImage: "info.circle.fill",
                tint: SaveAtlasPalette.lavender
            ) {
                VStack(spacing: 8) {
                    UnsavedCandidateInfoRow(title: languageSettings.localized(english: "Rating", traditionalChinese: "評分"), value: ratingText)
                    if let reviewText {
                        UnsavedCandidateInfoRow(
                            title: languageSettings.localized(english: "Reviews", traditionalChinese: "評論"),
                            value: languageSettings.localized(english: "\(reviewText) reviews", traditionalChinese: "\(reviewText) 則評論")
                        )
                    }
                    if let hoursText {
                        UnsavedCandidateInfoRow(title: languageSettings.localized(english: "Hours", traditionalChinese: "營業時間"), value: hoursText)
                    }
                    if let distanceLabel = displayCandidate.distanceLabel {
                        UnsavedCandidateInfoRow(title: languageSettings.localized(english: "Distance", traditionalChinese: "距離"), value: distanceLabel)
                    }
                    UnsavedCandidateInfoRow(title: languageSettings.localized(english: "Category", traditionalChinese: "類別"), value: categoryText)
                    UnsavedCandidateInfoRow(title: languageSettings.localized(english: "Address", traditionalChinese: "地址"), value: displayCandidate.subtitle)
                    UnsavedCandidateInfoRow(title: languageSettings.localized(english: "State", traditionalChinese: "狀態"), value: unsavedStateText)
                    UnsavedCandidateInfoRow(title: languageSettings.localized(english: "Source", traditionalChinese: "來源"), value: sourceSummary)
                }
            }

            PostcardReceiptSection(
                title: languageSettings.localized(english: "Quick take", traditionalChinese: "快速判斷"),
                systemImage: "text.alignleft",
                tint: SaveAtlasPalette.lavender
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    UnsavedCandidateQuickLine(text: quickTakeSummary)
                    if let ratingSummary {
                        UnsavedCandidateQuickLine(text: ratingSummary)
                    }
                }
            }

            HStack(spacing: 8) {
                CandidateActionButton(
                    title: isWorking
                        ? languageSettings.localized(english: "Saving", traditionalChinese: "保存中")
                        : SaveSearchPrimaryAction.savePlace.displayName(language: languageSettings.language),
                    systemImage: presentation.primaryActionSystemImage,
                    fill: SaveAtlasPalette.coral,
                    foreground: .white,
                    disabled: isWorking,
                    action: { onSave(displayCandidate) }
                )
                .accessibilityIdentifier("drawer.unsaved.primaryAction")

                if let sourceURL = candidate.sourceURL, let url = URL(string: sourceURL) {
                    Link(destination: url) {
                        CandidateActionLabel(
                            title: languageSettings.localized(english: "Maps", traditionalChinese: "地圖"),
                            systemImage: "map",
                            fill: SaveAtlasPalette.paper
                        )
                    }
                }
            }
        }
    }

    private var brandContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            PlaceBusinessPhotoCarousel(imageURLs: displayPhotoURLStrings, isSearching: isEnrichingPhoto,
                googlePlaceId: UUID(uuidString: displayCandidate.id) == nil ? displayCandidate.id : nil)
            VStack(alignment: .leading, spacing: 16) {
                brandInfo("mappin.and.ellipse", languageSettings.localized(english: "Address", traditionalChinese: "地址"),
                    displayCandidate.subtitle.isEmpty ? languageSettings.localized(english: "Address unavailable", traditionalChinese: "尚無地址") : displayCandidate.subtitle)
                brandInfo("square.grid.2x2", languageSettings.localized(english: "Category", traditionalChinese: "分類"), categoryText)
                if let ratingSummary { brandInfo("star", languageSettings.localized(english: "Rating", traditionalChinese: "評分"), ratingSummary) }
                if let hoursText { brandInfo("clock", languageSettings.localized(english: "Hours", traditionalChinese: "營業時間"), hoursText) }
                if let distance = displayCandidate.distanceLabel { brandInfo("location", languageSettings.localized(english: "Distance", traditionalChinese: "距離"), distance) }
                brandInfo("map", languageSettings.localized(english: "Source", traditionalChinese: "來源"), sourceSummary)
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: "F2F2F5"), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Button { onSave(displayCandidate) } label: {
                HStack {
                    if isWorking { ProgressView().tint(.white) }
                    Text(isWorking ? languageSettings.localized(english: "Saving…", traditionalChinese: "收藏中…")
                        : SaveSearchPrimaryAction.savePlace.displayName(language: languageSettings.language))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.headline).foregroundStyle(Color.white)
                .padding(16).frame(maxWidth: .infinity, minHeight: 54)
                .background(Color(hex: "111111"), in: Capsule()).contentShape(Capsule())
            }.savvyPressFeedback(prominent: true).disabled(isWorking).accessibilityIdentifier("drawer.unsaved.primaryAction")
            if let sourceURL = candidate.sourceURL, let url = URL(string: sourceURL) {
                Link(destination: url) {
                    Label(languageSettings.localized(english: "Open map source", traditionalChinese: "開啟地圖來源"), systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }.foregroundStyle(Color(hex: "111111")).tint(Color(hex: "111111"))
            }
        }
        .foregroundStyle(Color(hex: "111111"))
        .preferredColorScheme(.light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.unsaved.brandBody")
    }

    private func brandInfo(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).frame(width: 24).foregroundStyle(Color(hex: "111111")).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption).foregroundStyle(Color(hex: "66666B"))
                Text(value).font(.body).foregroundStyle(Color(hex: "111111")).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }

    /// Fire-and-forget full enrichment (photos, rating, hours, address) so
    /// unsaved candidates show business details everywhere. Never blocks the
    /// card; the carousel shows its "Finding business photo" placeholder until
    /// details arrive, and stays graceful on failure (we simply keep whatever
    /// the candidate already had).
    private func enrichCandidatePhotos() async {
        // Clear any details carried over from a previously reused card so
        // candidate B never keeps showing candidate A's enriched details.
        enrichedCandidate = nil
        isEnrichingPhoto = true
        defer { isEnrichingPhoto = false }
        guard let updated = await PlaceBusinessEnricher.enrichedCandidate(candidate) else { return }
        // The .task is cancelled when candidate.id changes, so this guards against
        // writing a stale result after the card was reused.
        guard !Task.isCancelled else { return }
        enrichedCandidate = updated
    }

    private var ratingText: String {
        guard let rating = displayCandidate.rating else { return "—" }
        return String(format: "%.1f", rating)
    }

    private var reviewText: String? {
        displayCandidate.reviewCount.map {
            NumberFormatter.localizedString(from: NSNumber(value: $0), number: .decimal)
        }
    }

    private var hoursText: String? {
        displayCandidate.evidence.compactMap { evidence -> String? in
            guard let range = evidence.range(of: "Hours:", options: [.caseInsensitive]) else { return nil }
            let value = evidence[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }.first
    }

    private var quickTakeSummary: String {
        var parts = [
            categoryText,
            languageSettings.localized(english: "unsaved map result", traditionalChinese: "未保存的地圖結果")
        ]
        if let distanceLabel = displayCandidate.distanceLabel {
            parts.append(distanceLabel)
        }
        return parts.joined(separator: " · ")
    }

    private var ratingSummary: String? {
        guard ratingText != "—" || reviewText != nil else { return nil }
        var parts: [String] = []
        if ratingText != "—" {
            parts.append(languageSettings.localized(english: "Rating \(ratingText)", traditionalChinese: "評分 \(ratingText)"))
        }
        if let reviewText {
            parts.append(languageSettings.localized(english: "\(reviewText) reviews", traditionalChinese: "\(reviewText) 則評論"))
        }
        return parts.joined(separator: " · ")
    }

    private var sourceSummary: String {
        if candidate.evidence.contains(where: { $0.localizedCaseInsensitiveCompare("Apple Maps POI") == .orderedSame }) {
            return languageSettings.localized(english: "Selected from Apple Maps · Map search", traditionalChinese: "從 Apple 地圖選取 · 地圖搜尋")
        }
        if let searchQuery = displayCandidate.evidence.compactMap({ line -> String? in
            guard let range = line.range(of: "Search:", options: [.caseInsensitive]) else {
                return nil
            }
            let value = line[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }).first {
            return languageSettings.localized(english: "Map search · \(searchQuery)", traditionalChinese: "地圖搜尋 · \(searchQuery)")
        }
        return languageSettings.localized(english: "Map search", traditionalChinese: "地圖搜尋")
    }

    private var presentation: SavePlaceDrawerPresentation {
        SavePlaceDrawerPresentation(mapCandidate: candidate)
    }

    private var categoryText: String {
        displayCandidate.category?.displayName(language: languageSettings.language) ?? languageSettings.localized(english: "Place", traditionalChinese: "地點")
    }

    private var unsavedStateText: String {
        languageSettings.localized(english: "Public discovery · Not saved yet", traditionalChinese: "公開探索 · 尚未保存")
    }
}

private struct UnsavedCandidateInfoRow: View {
    var title: String
    var value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundColor(.saveCocoa.opacity(0.72))
                .frame(width: 58, alignment: .leading)

            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundColor(.saveInk)
                .lineLimit(2)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct UnsavedCandidateQuickLine: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(Color.saveCocoa.opacity(0.64))
                .frame(width: 4, height: 4)
                .padding(.top, 7)

            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundColor(.saveInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct UnsavedCandidateFact: View {
    var title: String
    var value: String
    var valueColor: Color = .saveInk

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.saveCocoa.opacity(0.70))
                .lineLimit(1)

            Text(value)
                .font(.caption.weight(.bold))
                .foregroundColor(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension PlaceCategory {
    var outlineIconName: String {
        switch self {
        case .food: return "fork.knife"
        case .cafe: return "cup.and.saucer"
        case .bar: return "wineglass"
        case .attraction: return "star"
        case .stay: return "bed.double"
        case .shopping: return "bag"
        }
    }
}

private struct CandidateActionButton: View {
    var title: String
    var systemImage: String
    var fill: Color = SaveAtlasPalette.paper
    var foreground: Color = .saveInk
    var disabled: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            CandidateActionLabel(
                title: title,
                systemImage: systemImage,
                fill: fill,
                foreground: foreground
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

private struct CandidateActionLabel: View {
    var title: String
    var systemImage: String
    var fill: Color = SaveAtlasPalette.paper
    var foreground: Color = .saveInk

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.bold))
            .foregroundColor(foreground)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(fill)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(SaveAtlasPalette.line, lineWidth: 1.4)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

