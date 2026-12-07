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
                Color.white.ignoresSafeArea()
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

    private func createListForPicker(_ title: String) -> SaveCollaborativeList {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return onCreateList(trimmed.isEmpty ? "Trip ideas" : trimmed, "")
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
    let onCreateList: (String) -> SaveCollaborativeList
    let onAddPlaceToList: (Place, UUID) throws -> Void
    @State private var statusMessage: String?

    var body: some View {
        Group {
            if case .savedPlace(let place) = item {
#if SAVVY_MAIN_APP
                LivePlaceDetail(
                    pin: LiveMapPlace.savedDetail(place),
                    isSaving: false,
                    saveError: nil,
                    onSave: nil,
                    onShowOnMap: place.isMapKitMappable ? { onShowPlaceOnMap(place) } : nil,
                    onDirections: {
                        if let providerURL = place.providerMapDestinationURL {
                            UIApplication.shared.open(providerURL)
                        } else {
                            NavigationService.navigate(to: place.coordinate, name: place.name)
                        }
                    },
                    onAddToOuting: nil,
                    canAddToOuting: false,
                    onClose: onClose,
                    onChangeVisitStatus: { status in
                        var updated = place
                        updated.status = status
                        Task { try? await onUpdatePlace(updated) }
                    },
                    onUpdatePlace: { updated in
                        try await onUpdatePlace(updated)
                    },
                    onDeletePlace: {
                        try await onDeletePlace(place)
                    },
                    editableLists: editableLists,
                    onCreateList: onCreateList,
                    onAddPlaceToList: { listID in
                        try onAddPlaceToList(place, listID)
                    }
                )
                .id(place.id)
#else
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(place.name)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color(hex: "111111"))
                        Spacer()
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(width: 36, height: 36)
                                .background(Color(hex: "F2F2F5"), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color(hex: "111111"))
                        .accessibilityIdentifier("drawer.place.close")
                    }
                    if !place.address.isEmpty {
                        Text(place.address)
                            .font(.subheadline)
                            .foregroundStyle(Color(hex: "66666B"))
                    }
                    Spacer()
                }
                .padding(20)
                .background(Color.white.ignoresSafeArea())
#endif
            } else {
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
                                .overlay(Color.black.opacity(0.06))
                                .padding(.horizontal, 18)
                            expandedContent
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .background(Color.white.ignoresSafeArea())
                        .preferredColorScheme(.light)
                        .environment(\.colorScheme, .light)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("place.detail.root")
    }

    @ViewBuilder
    private var expandedHeader: some View {
        switch item {
        case .savedPlace:
            EmptyView()
        case .reviewCandidate:
            brandCaptureHeader
        case .unsavedCandidate, .socialPlace:
            brandSearchResultHeader
        }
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

    private var isSearchResultItem: Bool {
        switch item {
        case .unsavedCandidate, .socialPlace: return true
        case .savedPlace, .reviewCandidate: return false
        }
    }

    private var scrollsBrandSearchIdentity: Bool {
        isSearchResultItem && dynamicTypeSize.isAccessibilitySize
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

    private func expandDetail() {
        withAnimation(SaveTheme.Motion.standardSpring) {
            detent = .medium
        }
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
                case .savedPlace:
                    EmptyView()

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
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color(hex: "111111"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .frame(maxWidth: .infinity)

                    Text(itemEyebrow)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color(hex: "66666B"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .frame(maxWidth: .infinity)

                    Text(itemContextLine)
                        .font(.caption2)
                        .foregroundStyle(Color(hex: "66666B"))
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
            Color.white,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.08), radius: 7, y: 3)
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
    var fill: Color = Color(hex: "F2F2F5")
    var foreground: Color = Color(hex: "111111")

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: 36, height: 36)
            .background(fill, in: Circle())
    }
}

private extension MapDetailDrawerItem {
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

private struct SocialPlaceDetailCard: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let place: Place
    let onSave: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PlaceBusinessPhotoCarousel(
                imageURLs: place.businessPhotoURLStrings,
                googlePlaceId: place.googlePlaceId
            )

            VStack(alignment: .leading, spacing: 12) {
                detailRow(
                    languageSettings.localized(english: "Category", traditionalChinese: "分類"),
                    place.category.displayName(language: languageSettings.language)
                )
                detailRow(
                    languageSettings.localized(english: "Address", traditionalChinese: "地址"),
                    place.address.isEmpty
                        ? languageSettings.localized(english: "Address unavailable", traditionalChinese: "尚無地址")
                        : place.address
                )
                if let signal = place.socialSignal {
                    detailRow(
                        languageSettings.localized(english: "Social signal", traditionalChinese: "社群訊號"),
                        signal.displayText
                    )
                }
                detailRow(
                    languageSettings.localized(english: "Source", traditionalChinese: "來源"),
                    place.sourceConfirmationLabel(language: languageSettings.language)
                )
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: "F2F2F5"), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            Button(action: onSave) {
                Label(
                    languageSettings.localized(english: "Save", traditionalChinese: "收藏"),
                    systemImage: "bookmark"
                )
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color(hex: "111111"), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("drawer.social.primaryAction")
        }
        .foregroundStyle(Color(hex: "111111"))
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(hex: "66666B"))
            Text(value)
                .font(.subheadline)
                .foregroundStyle(Color(hex: "111111"))
                .fixedSize(horizontal: false, vertical: true)
        }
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

    var body: some View {
        capturePlaceCard
            .opacity(isWorking ? 0.65 : 1)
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
            if candidate.hasReliableCoordinates {
                Button {
                    (onFocusOnMap ?? onFindExactPlace)()
                } label: {
                    Text(languageSettings.localized(english: "View on map", traditionalChinese: "在地圖上查看"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(hex: "111111"))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color(hex: "F2F2F5"), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isWorking)
            } else if !primaryAction.confirmsMapStamp {
                Button(action: onInvestigateMore) {
                    Text(languageSettings.localized(english: "Investigate", traditionalChinese: "繼續調查"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(hex: "111111"))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color(hex: "F2F2F5"), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isWorking)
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
        brandContent
            .opacity(isWorking ? 0.65 : 1)
            .task(id: candidate.id) { await enrichCandidatePhotos() }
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
