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
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    TextField(localized(
                        "Search places",
                        "搜尋地點",
                        "搜索地点",
                        "場所を検索",
                        "장소 검색"
                    ), text: $query)
                        .font(SaveAtlasType.body(17))
                        .focused($isFocused)
                        .submitLabel(.search)
                        .onSubmit(submit)
                        .accessibilityIdentifier("map.search.input")
                    if !query.isEmpty {
                        Button(action: clearQueryForRetry) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(SaveAtlasPalette.muted)
                                .frame(width: 36, height: 44)
                        }
                        .accessibilityLabel(localized(
                            "Clear search",
                            "清除搜尋",
                            "清除搜索",
                            "検索をクリア",
                            "검색어 지우기"
                        ))
                        .accessibilityIdentifier("map.search.clear")
                    }
                    Button(action: submit) {
                        Image(systemName: "arrow.right").frame(width: 44, height: 44)
                    }
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel(localized(
                        "Search map",
                        "搜尋地圖",
                        "搜索地图",
                        "マップを検索",
                        "지도 검색"
                    ))
                    .accessibilityIdentifier("map.search.submit")
                }
                .foregroundStyle(SaveAtlasPalette.forest)
                .padding(.leading, 12)
                .background(SaveAtlasPalette.canvas, in: Capsule())

                Button {
                    isFocused = false
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(SaveAtlasPalette.forest)
                        .frame(width: 44, height: 44)
                        .background(SaveAtlasPalette.canvas, in: Circle())
                }
                .accessibilityLabel(localized(
                    "Close search",
                    "關閉搜尋",
                    "关闭搜索",
                    "検索を閉じる",
                    "검색 닫기"
                ))
                .accessibilityIdentifier("map.search.close")
            }
            .padding(.top, 16)
            .padding(.horizontal, 16)

            if preservesExactSearchClue {
                HStack(spacing: 8) {
                    Text(localized(
                        "Not the right match? Search the exact place name.",
                        "結果不對？輸入正確店名重新搜尋。",
                        "结果不对？输入正确店名重新搜索。",
                        "違う場所ですか？正確な店名で再検索できます。",
                        "원하는 장소가 아닌가요? 정확한 장소 이름으로 다시 검색해 보세요."
                    ))
                        .font(SaveAtlasType.body(12.5))
                        .foregroundStyle(SaveAtlasPalette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if !query.isEmpty {
                        Button(action: clearQueryForRetry) {
                            Text(localized(
                                "Clear & retype",
                                "清除重搜",
                                "清除重搜",
                                "クリアして再入力",
                                "지우고 다시 검색"
                            ))
                                .font(SaveAtlasType.strong(12.5))
                                .foregroundStyle(SaveAtlasPalette.forest)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(SaveAtlasPalette.canvas, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("map.search.clearAndRetype")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(localized(
                            "Your Map Stamps",
                            "你的地圖章",
                            "你的地图章",
                            "あなたのマップスタンプ",
                            "내 맵 스탬프"
                        ))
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
                            Label(localized(
                                "Filters",
                                "篩選",
                                "筛选",
                                "フィルター",
                                "필터"
                            ), systemImage: "slider.horizontal.3")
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
                            resultRow(place.name, detail: place.address, state: localized(
                                "Saved",
                                "已存",
                                "已存",
                                "保存済み",
                                "저장됨"
                            ), tint: SaveAtlasPalette.mint)
                        }
                        .accessibilityIdentifier("map.search.saved.\(place.id.uuidString)")
                    }
                    if savedResults.isEmpty {
                        Text(localized(
                            "No saved places match.",
                            "沒有符合的已存地點。",
                            "没有匹配的已存地点。",
                            "一致する保存済みの場所がありません。",
                            "일치하는 저장된 장소가 없습니다."
                        ))
                            .font(SaveAtlasType.body(14))
                            .foregroundStyle(SaveAtlasPalette.muted)
                    }
                    if !submittedQuery.isEmpty && submittedQuery == query.trimmingCharacters(in: .whitespacesAndNewlines) {
                        Text(localized(
                            "Map results · Not saved",
                            "地圖結果 · 尚未儲存",
                            "地图结果 · 尚未保存",
                            "マップの結果 · 未保存",
                            "지도 결과 · 미저장"
                        ))
                            .font(SaveAtlasType.strong(15))
                            .padding(.top, 12)
                        if mapViewModel.isLoadingMapCandidates {
                            ProgressView().frame(maxWidth: .infinity).padding()
                        } else if mapViewModel.mapCandidates.isEmpty {
                            Text(
                                mapViewModel.mapSearchNeedsLocationHint
                                    ? localized(
                                        "Locate yourself or add a city to search this area.",
                                        "請先定位或加上城市，才能搜尋這個區域。",
                                        "请先定位或加上城市，才能搜索这个区域。",
                                        "このエリアを検索するには、現在地を取得するか都市名を追加してください。",
                                        "이 지역을 검색하려면 현재 위치를 확인하거나 도시 이름을 추가해 주세요."
                                    )
                                    : localized(
                                        "No map results. Try a place name and city.",
                                        "沒有地圖結果，試試地點名稱加城市。",
                                        "没有地图结果，试试地点名称加城市。",
                                        "マップの結果が見つかりません。場所名と都市名を入れてみてください。",
                                        "지도 검색 결과가 없습니다. 장소 이름과 도시를 함께 입력해 보세요."
                                    )
                            )
                                .font(SaveAtlasType.body(14))
                                .foregroundStyle(SaveAtlasPalette.muted)
                        } else {
                            let savedIndex = mapViewModel.savedPlaceLookupIndex
                            ForEach(mapViewModel.mapCandidates) { candidate in
                                let existingPlace = savedIndex.firstMatch(for: candidate.asMatchingPlace())
                                Button {
                                    isFocused = false
                                    if let existingPlace {
                                        onOpenPlace(existingPlace)
                                    } else {
                                        onOpenCandidate(candidate)
                                    }
                                } label: {
                                    if existingPlace != nil {
                                        resultRow(candidate.title, detail: candidate.subtitle, state: localized(
                                            "Saved",
                                            "已收藏",
                                            "已收藏",
                                            "保存済み",
                                            "저장됨"
                                        ), tint: SaveAtlasPalette.mint)
                                    } else {
                                        resultRow(candidate.title, detail: candidate.subtitle, state: localized(
                                            "Not saved",
                                            "未儲存",
                                            "未保存",
                                            "未保存",
                                            "미저장"
                                        ), tint: SaveAtlasPalette.sky)
                                    }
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

    private func clearQueryForRetry() {
        query = ""
        submittedQuery = ""
        searchRequestID = UUID()
        mapViewModel.clearMapSearchResults(preservesExactSearchClue: preservesExactSearchClue)
        isFocused = true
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

    private func localized(
        _ english: String,
        _ traditionalChinese: String,
        _ simplifiedChinese: String,
        _ japanese: String,
        _ korean: String
    ) -> String {
        languageSettings.localized(
            english: english,
            traditionalChinese: traditionalChinese,
            simplifiedChinese: simplifiedChinese,
            japanese: japanese,
            korean: korean
        )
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
