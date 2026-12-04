import SwiftUI

/// One resizable drawer surface for the Map tab.
///
/// Search rests above the tab bar. All three stops resize the same paper
/// surface for search results and place details. Expanding never
/// presents a second layer. The embedded drawer intentionally doesn't use
/// sheet presentation modifiers because those can abort SwiftUI's presentation
/// coordinator when attached to an in-tree view.

struct SaveMapSearchContent: View {
    @ObservedObject var mapViewModel: MapViewModel
    let initialQuery: String
    let focusesSearch: Bool
    let preservesExactSearchClue: Bool
    let onClose: () -> Void
    let onOpenPlace: (Place) -> Void
    let onOpenCandidate: (SaveMapCandidate) -> Void
    @Environment(\.appLanguageSettings) private var languageSettings
    @State private var query = ""
    @State private var submittedQuery = ""
    @State private var searchRequestID = UUID()
    @FocusState private var isFocused: Bool

    private var savedResults: [Place] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return mapViewModel.filteredPlaces.filter {
            text.isEmpty
                || SaveSearchTextMatch.matchesSavedPlace($0.name, query: text)
                || SaveSearchTextMatch.matchesSavedPlace($0.address, query: text)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                TextField(localized("Search places", "搜尋地點"), text: $query)
                    .font(SaveAtlasType.body(17))
                    .focused($isFocused)
                    .submitLabel(.search)
                    .onSubmit(submit)
                    .accessibilityIdentifier("map.search.input")
                Button(action: submit) {
                    Image(systemName: "arrow.right").frame(width: 44, height: 44)
                }
                .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(localized("Search map", "搜尋地圖"))
                .accessibilityIdentifier("map.search.submit")
                Button {
                    isFocused = false
                    onClose()
                } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }
                .accessibilityLabel(localized("Close search", "關閉搜尋"))
                .accessibilityIdentifier("map.search.close")
            }
            .foregroundStyle(SaveAtlasPalette.forest)
            .padding(.leading, 12)
            .background(SaveAtlasPalette.canvas, in: Capsule())
            .padding(.horizontal, 16)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(localized("Your Map Stamps", "你的地圖章"))
                            .font(SaveAtlasType.strong(15))
                        Spacer()
                        Menu {
                            ForEach(SaveMapDrawerIntent.allCases) { intent in
                                Button {
                                    mapViewModel.toggleIntentFilter(intent)
                                } label: {
                                    Label(intent.chipLabel(language: languageSettings.language), systemImage: mapViewModel.selectedIntentFilters.contains(intent) ? "checkmark" : intent.systemImage)
                                }
                            }
                            Divider()
                            ForEach(PlaceCategory.allCases, id: \.self) { category in
                                Button {
                                    mapViewModel.toggleCategory(category)
                                } label: {
                                    Label(category.displayName(language: languageSettings.language), systemImage: mapViewModel.selectedCategories.contains(category) ? "checkmark" : "circle")
                                }
                            }
                        } label: {
                            Label(localized("Filters", "篩選"), systemImage: "line.3.horizontal.decrease")
                                .font(SaveAtlasType.body(14))
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("map.search.filters")
                    }
                    ForEach(savedResults) { place in
                        Button {
                            isFocused = false
                            onOpenPlace(place)
                        } label: {
                            resultRow(place.name, detail: place.address, state: localized("Saved", "已存"), tint: SaveAtlasPalette.mint)
                        }
                        .accessibilityIdentifier("map.search.saved.\(place.id.uuidString)")
                    }
                    if savedResults.isEmpty {
                        Text(localized("No saved places match.", "沒有符合的已存地點。"))
                            .font(SaveAtlasType.body(14))
                            .foregroundStyle(SaveAtlasPalette.muted)
                    }
                    if !submittedQuery.isEmpty && submittedQuery == query.trimmingCharacters(in: .whitespacesAndNewlines) {
                        Text(localized("Map results · Not saved", "地圖結果 · 尚未儲存"))
                            .font(SaveAtlasType.strong(15))
                            .padding(.top, 12)
                        if mapViewModel.isLoadingMapCandidates {
                            ProgressView().frame(maxWidth: .infinity).padding()
                        } else if mapViewModel.mapCandidates.isEmpty {
                            Text(
                                mapViewModel.mapSearchNeedsLocationHint
                                    ? localized(
                                        "Locate yourself or add a city to search this area.",
                                        "請先定位或加上城市，才能搜尋這個區域。"
                                    )
                                    : localized("No map results. Try a place name and city.", "沒有地圖結果，試試地點名稱加城市。")
                            )
                                .font(SaveAtlasType.body(14))
                                .foregroundStyle(SaveAtlasPalette.muted)
                        } else {
                            ForEach(mapViewModel.mapCandidates) { candidate in
                                Button {
                                    isFocused = false
                                    onOpenCandidate(candidate)
                                } label: {
                                    resultRow(candidate.title, detail: candidate.subtitle, state: localized("Not saved", "未儲存"), tint: SaveAtlasPalette.sky)
                                }
                                .accessibilityIdentifier("map.search.candidate.\(candidate.id)")
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(SaveAtlasPalette.forest)
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            // Clip only the scrolling rows, leaving the live editor outside
            // the mask. The enclosing panel supplies the rounded paper.
            .clipShape(UnevenRoundedRectangle(
                bottomLeadingRadius: 32,
                bottomTrailingRadius: 32,
                style: .continuous
            ))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map.search.root")
        .onAppear {
            query = initialQuery
            submittedQuery = initialQuery
            isFocused = focusesSearch
        }
        .task(id: searchRequestID) {
            guard !submittedQuery.isEmpty else { return }
            await mapViewModel.searchMapPlaces(
                submittedQuery,
                preservesExactSearchClue: preservesExactSearchClue
            )
        }
    }

    private func submit() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isFocused = false
        submittedQuery = text
        searchRequestID = UUID()
    }

    private func resultRow(_ title: String, detail: String, state: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "mappin")
                .frame(width: 36, height: 36)
                .background(tint, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(SaveAtlasType.strong(17))
                Text(detail).font(SaveAtlasType.body(13)).foregroundStyle(SaveAtlasPalette.muted)
                Text(state).font(SaveAtlasType.body(11)).foregroundStyle(SaveAtlasPalette.muted)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func localized(_ english: String, _ chinese: String) -> String {
        languageSettings.localized(english: english, traditionalChinese: chinese)
    }
}

enum SaveDoodleMapPeekOpen {
    enum Outcome: Equatable {
        case openStamp(UUID)
        case resolvedStamp(UUID)
        case stayOnSearch
    }

    @MainActor
    static func perform(
        place: Place,
        mapViewModel: MapViewModel,
        isExactSearchSessionActive: Bool,
        exactSearchClueID: UUID?,
        restoreResolution: () -> Void,
        isCurrentRequest: () -> Bool
    ) async -> Outcome {
        guard isCurrentRequest() else { return .stayOnSearch }
        restoreResolution()
        let shouldResolve = isExactSearchSessionActive
            || mapViewModel.hasActiveExactSearchResolution
            || exactSearchClueID != nil
        guard shouldResolve else { return .openStamp(place.id) }
        restoreResolution()
        if let exactSearchClueID,
           let activeID = mapViewModel.activeExactSearchClueID,
           activeID != exactSearchClueID {
            return .stayOnSearch
        }
        let resolved = await mapViewModel.chooseSavedStampFromExactSearch(place)
        guard isCurrentRequest() else { return .stayOnSearch }
        if let resolved {
            return .resolvedStamp(resolved.id)
        }
        return .stayOnSearch
    }
}
