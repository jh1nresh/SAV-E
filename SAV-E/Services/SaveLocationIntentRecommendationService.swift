import CoreLocation
import Foundation

struct SaveLocationIntentRecommendationService {
    private let parser: SaveSearchIntentParser

    init(parser: SaveSearchIntentParser = SaveSearchIntentParser()) {
        self.parser = parser
    }

    func requiresCurrentLocation(for query: String) -> Bool {
        guard let intent = parser.parse(query) else { return false }
        return intent.mustMatchLocation
    }

    func recommendationSearchResponse(
        for query: String,
        places: [Place],
        reviewCandidates: [PlaceReviewCandidate] = [],
        mapCandidates: [SaveMapCandidate] = [],
        preferences: [SaveMemoryPreference] = [],
        currentLocation: CLLocation?,
        outputLanguage: AppLanguage = .english
    ) -> SaveSearchResponse? {
        guard let intent = parser.parse(query) else {
            return nil
        }
        return recommendationSearchResponse(
            for: query,
            intent: intent,
            places: places,
            reviewCandidates: reviewCandidates,
            mapCandidates: mapCandidates,
            preferences: preferences,
            currentLocation: currentLocation,
            outputLanguage: outputLanguage
        )
    }

    func recommendationSearchResponse(
        for query: String,
        intent initialIntent: SaveSearchIntent,
        places: [Place],
        reviewCandidates: [PlaceReviewCandidate] = [],
        mapCandidates: [SaveMapCandidate] = [],
        preferences: [SaveMemoryPreference] = [],
        currentLocation: CLLocation?,
        outputLanguage: AppLanguage = .english
    ) -> SaveSearchResponse? {
        guard initialIntent.kind == .categoryRecommendation || initialIntent.kind == .craving || initialIntent.mustMatchLocation else {
            return nil
        }
        var intent = initialIntent
        guard intent.sourceScope != .publicOnly else { return nil }
        let tasteProfile = SaveTasteProfile(places: places, preferences: preferences, query: query)
        if intent.requiredCategories.isEmpty, let frequentCategory = tasteProfile.mostSavedCategory {
            intent = intent.withRequiredCategory(frequentCategory)
        }

        if let unsupportedCategoryLabel = intent.unsupportedCategoryLabel {
            return emptyResponse(
                query: query,
                title: outputLanguage.localized(
                    english: "Unsupported category",
                    traditionalChinese: "尚未支援的類別",
                    simplifiedChinese: "暂不支持的类别",
                    japanese: "未対応のカテゴリ",
                    korean: "지원하지 않는 카테고리"
                ),
                message: outputLanguage.localized(
                    english: "Savvy doesn't have a \(unsupportedCategoryLabel) category yet, so I won't map this to food or cafe by accident. You can search saved names/notes, or ask to search public nearby places.",
                    traditionalChinese: "Savvy 還沒有「\(unsupportedCategoryLabel)」這個類別，所以我不會誤判成餐廳或咖啡廳。你可以搜尋已保存名稱/筆記，或另外搜尋附近公開地點。",
                    simplifiedChinese: "Savvy 还没有“\(unsupportedCategoryLabel)”这个类别，所以我不会误判成餐厅或咖啡馆。你可以搜索已保存名称/笔记，或另外搜索附近公开地点。",
                    japanese: "Savvy にはまだ「\(unsupportedCategoryLabel)」カテゴリがないため、誤って飲食店やカフェとして扱いません。保存済みの名前・メモを検索するか、近くの公開スポット検索をお試しください。",
                    korean: "Savvy에는 아직 ‘\(unsupportedCategoryLabel)’ 카테고리가 없어 음식점이나 카페로 잘못 분류하지 않을게요. 저장된 이름/메모를 검색하거나 주변 공개 장소 검색을 요청해 보세요."
                ),
                outputLanguage: outputLanguage
            )
        }

        guard !intent.requiredCategories.isEmpty else { return nil }
        let localizedCategory = localizedCategoryLabel(for: intent, outputLanguage: outputLanguage)

        if intent.mustMatchLocation, currentLocation == nil {
            return emptyResponse(
                query: query,
                title: outputLanguage.localized(
                    english: "Location needed",
                    traditionalChinese: "需要位置",
                    simplifiedChinese: "需要位置",
                    japanese: "位置情報が必要です",
                    korean: "위치 정보 필요"
                ),
                message: outputLanguage.localized(
                    english: "I need your current location before I can answer nearby requests. Or ask for saved \(categoryLabel(for: intent)) anywhere.",
                    traditionalChinese: "我需要目前位置才能回答附近推薦。你也可以改問不限定附近的已保存\(localizedCategoryLabel(for: intent))。",
                    simplifiedChinese: "我需要当前位置才能回答附近推荐。你也可以改问不限定附近的已保存\(localizedCategory)。",
                    japanese: "近くのおすすめに答えるには現在地が必要です。エリアを限らず保存済みの\(localizedCategory)を尋ねることもできます。",
                    korean: "주변 추천을 하려면 현재 위치가 필요해요. 아니면 지역 제한 없이 저장된 \(localizedCategory)을(를) 물어보셔도 돼요."
                ),
                outputLanguage: outputLanguage
            )
        }

        let categoryMatches = places.filter { place in
            intent.requiredCategories.contains(place.category) &&
                (!intent.requiresSpecificEvidenceMatch || intent.matchesSpecificEvidence(in: specificEvidenceText(for: place)))
        }
        let rankedCategoryMatches = rank(categoryMatches, for: intent, currentLocation: currentLocation, tasteProfile: tasteProfile)
        let categoryReviewCandidates = reviewCandidates.filter { candidate in
            intent.requiredCategories.contains(inferredCategory(for: candidate)) &&
                (!intent.requiresSpecificEvidenceMatch || intent.matchesSpecificEvidence(in: specificEvidenceText(for: candidate)))
        }
        let reviewMatches = rankReviewCandidates(
            categoryReviewCandidates,
            currentLocation: currentLocation
        )
        let mapMatches = rankMapCandidates(
            mapCandidates.filter { candidate in
                intent.requiredCategories.contains(inferredCategory(for: candidate)) &&
                    (!intent.requiresSpecificEvidenceMatch || intent.matchesSpecificEvidence(in: specificEvidenceText(for: candidate)))
            }
        )

        if intent.mustMatchLocation,
           case .currentLocation(let radiusMeters) = intent.locationMode,
           let currentLocation {
            let nearby = rankedCategoryMatches.filter {
                distanceMeters(from: currentLocation, to: $0) <= radiusMeters
            }
            let far = rankedCategoryMatches.filter {
                distanceMeters(from: currentLocation, to: $0) > radiusMeters
            }
            let nearbyReviewMatches = rankReviewCandidates(
                categoryReviewCandidates.filter { candidate in
                    guard let distance = distanceMeters(from: currentLocation, to: candidate) else {
                        return false
                    }
                    return distance <= radiusMeters
                },
                currentLocation: currentLocation
            )

            guard !nearby.isEmpty else {
                let farContext = far.isEmpty
                    ? ""
                    : outputLanguage.localized(
                        english: " You do have saved \(categoryLabel(for: intent)) places, but the closest one is outside the nearby radius.",
                        traditionalChinese: " 你有已保存\(localizedCategoryLabel(for: intent))，但最近的也超出目前附近範圍。",
                        simplifiedChinese: " 你有已保存的\(localizedCategory)，但最近的也超出当前附近范围。",
                        japanese: " 保存済みの\(localizedCategory)はありますが、一番近い場所でも現在の周辺エリア外です。",
                        korean: " 저장된 \(localizedCategory) 장소가 있지만 가장 가까운 곳도 현재 주변 범위를 벗어나 있어요."
                    )
                return sectionedResponse(
                    query: query,
                    message: outputLanguage.localized(
                        english: "I do not see a saved nearby \(categoryLabel(for: intent)) in your Savvy. I did not recommend generic cafes or other categories because you asked for \(categoryLabel(for: intent)).\(farContext)",
                        traditionalChinese: "你的 Savvy 裡附近沒有\(localizedCategoryLabel(for: intent))。你問的是\(localizedCategoryLabel(for: intent))，所以我不會拿泛用咖啡廳或其他類別亂推。\(farContext)",
                        simplifiedChinese: "你的 Savvy 里附近没有已保存的\(localizedCategory)。你问的是\(localizedCategory)，所以我不会拿普通咖啡馆或其他类别凑数。\(farContext)",
                        japanese: "あなたの Savvy には近くに保存済みの\(localizedCategory)がありません。\(localizedCategory)を探しているため、一般的なカフェや別カテゴリはおすすめしていません。\(farContext)",
                        korean: "Savvy에 주변으로 저장된 \(localizedCategory)이(가) 없어요. \(localizedCategory)을(를) 찾으셨기 때문에 일반 카페나 다른 카테고리를 대신 추천하지 않았어요.\(farContext)"
                    ),
                    nearby: [],
                    far: far,
                    reviewCandidates: nearbyReviewMatches,
                    mapCandidates: mapMatches,
                    intent: intent,
                    currentLocation: currentLocation,
                    tasteProfile: tasteProfile,
                    outputLanguage: outputLanguage,
                    showFallbackAction: true
                )
            }

            return sectionedResponse(
                query: query,
                message: outputLanguage.localized(
                    english: "Found \(nearby.count) saved nearby \(categoryLabel(for: intent)) place\(nearby.count == 1 ? "" : "s") from your Savvy.",
                    traditionalChinese: "從你的 Savvy 找到 \(nearby.count) 個附近已保存\(localizedCategoryLabel(for: intent))。",
                    simplifiedChinese: "从你的 Savvy 中找到 \(nearby.count) 个附近已保存的\(localizedCategory)。",
                    japanese: "あなたの Savvy から近くの保存済み\(localizedCategory)を \(nearby.count) 件見つけました。",
                    korean: "Savvy에서 주변에 저장된 \(localizedCategory) \(nearby.count)곳을 찾았어요."
                ),
                nearby: nearby,
                far: far,
                reviewCandidates: nearbyReviewMatches,
                mapCandidates: mapMatches,
                intent: intent,
                currentLocation: currentLocation,
                tasteProfile: tasteProfile,
                outputLanguage: outputLanguage,
                showFallbackAction: false
            )
        }

        guard !rankedCategoryMatches.isEmpty else {
            if !reviewMatches.isEmpty || !mapMatches.isEmpty {
                return sectionedResponse(
                    query: query,
                    message: outputLanguage.localized(
                        english: "Your Savvy does not have saved \(categoryLabel(for: intent)) places yet. Review candidates and public discovery stay separate until you choose what to save.",
                        traditionalChinese: "你的 Savvy 還沒有已保存\(localizedCategoryLabel(for: intent))。待確認地點和公開探索會分開，等你決定要不要保存。",
                        simplifiedChinese: "你的 Savvy 还没有已保存的\(localizedCategory)。待确认地点和公开探索会分开显示，由你决定是否保存。",
                        japanese: "あなたの Savvy にはまだ保存済みの\(localizedCategory)がありません。確認待ちの場所と公開スポットは分けて表示されるので、保存するものを選んでください。",
                        korean: "Savvy에 아직 저장된 \(localizedCategory) 장소가 없어요. 확인 대기 장소와 공개 추천은 따로 표시되니 원하는 곳만 저장하세요."
                    ),
                    nearby: [],
                    far: [],
                    reviewCandidates: reviewMatches,
                    mapCandidates: mapMatches,
                    intent: intent,
                    currentLocation: currentLocation,
                    tasteProfile: tasteProfile,
                    outputLanguage: outputLanguage,
                    showFallbackAction: mapMatches.isEmpty
                )
            }
            return emptyResponse(
                query: query,
                title: outputLanguage.localized(
                    english: "No saved \(categoryLabel(for: intent))",
                    traditionalChinese: "沒有已保存\(localizedCategoryLabel(for: intent))",
                    simplifiedChinese: "暂无已保存\(localizedCategory)",
                    japanese: "保存済みの\(localizedCategory)はありません",
                    korean: "저장된 \(localizedCategory) 없음"
                ),
                message: outputLanguage.localized(
                    english: "Your Savvy does not have saved \(categoryLabel(for: intent)) places yet.",
                    traditionalChinese: "你的 Savvy 還沒有已保存\(localizedCategoryLabel(for: intent))。",
                    simplifiedChinese: "你的 Savvy 还没有已保存的\(localizedCategory)。",
                    japanese: "あなたの Savvy にはまだ保存済みの\(localizedCategory)がありません。",
                    korean: "Savvy에 아직 저장된 \(localizedCategory) 장소가 없어요."
                ),
                outputLanguage: outputLanguage,
                showFallbackAction: true
            )
        }

        return sectionedResponse(
            query: query,
            message: outputLanguage.localized(
                english: "Showing saved \(categoryLabel(for: intent)) places from your Savvy.",
                traditionalChinese: "顯示你 Savvy 裡已保存的\(localizedCategoryLabel(for: intent))。",
                simplifiedChinese: "正在显示你 Savvy 中已保存的\(localizedCategory)。",
                japanese: "あなたの Savvy に保存済みの\(localizedCategory)を表示しています。",
                korean: "Savvy에 저장된 \(localizedCategory) 장소를 보여드리고 있어요."
            ),
            nearby: rankedCategoryMatches,
            far: [],
            reviewCandidates: reviewMatches,
            mapCandidates: mapMatches,
            intent: intent,
            currentLocation: currentLocation,
            tasteProfile: tasteProfile,
            outputLanguage: outputLanguage,
            showFallbackAction: false
        )
    }

    func recommendationResponse(
        for query: String,
        places: [Place],
        reviewCandidates: [PlaceReviewCandidate] = [],
        mapCandidates: [SaveMapCandidate] = [],
        preferences: [SaveMemoryPreference] = [],
        currentLocation: CLLocation?
    ) -> SaveAIResponse? {
        let outputLanguage = inferredOutputLanguage(for: query)
        guard let response = recommendationSearchResponse(
            for: query,
            places: places,
            reviewCandidates: reviewCandidates,
            mapCandidates: mapCandidates,
            preferences: preferences,
            currentLocation: currentLocation,
            outputLanguage: outputLanguage
        ) else {
            return nil
        }
        let ids = response.fromYourSave.results.map { rawPlaceId(from: $0.id) }.compactMap { $0 }
        return SaveAIResponse(
            componentType: ids.isEmpty ? .message : .placeList,
            title: response.fromYourSave.title,
            placeIds: ids,
            navigationPlaceId: nil,
            transportMode: .walking,
            itineraryDays: [],
            messageText: response.fromYourSave.emptyMessage,
            mapAction: ids.isEmpty ? nil : MapActionData(type: .filterPins, placeIds: ids, lat: nil, lng: nil, span: nil),
            aiMessage: response.fromYourSave.subtitle
        )
    }

    private func rank(_ places: [Place], for intent: SaveSearchIntent, currentLocation: CLLocation?, tasteProfile: SaveTasteProfile) -> [Place] {
        places.sorted { lhs, rhs in
            let lhsNeedleScore = evidenceScore(lhs, needles: intent.categoryNeedles)
            let rhsNeedleScore = evidenceScore(rhs, needles: intent.categoryNeedles)
            if lhsNeedleScore != rhsNeedleScore { return lhsNeedleScore > rhsNeedleScore }

            let lhsTasteScore = tasteProfile.rankingSignals(for: lhs).score
            let rhsTasteScore = tasteProfile.rankingSignals(for: rhs).score
            if lhsTasteScore != rhsTasteScore { return lhsTasteScore > rhsTasteScore }

            if let currentLocation {
                return distanceMeters(from: currentLocation, to: lhs) < distanceMeters(from: currentLocation, to: rhs)
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private func rankReviewCandidates(_ candidates: [PlaceReviewCandidate], currentLocation: CLLocation?) -> [PlaceReviewCandidate] {
        candidates.sorted { lhs, rhs in
            if let currentLocation,
               let lhsDistance = distanceMeters(from: currentLocation, to: lhs),
               let rhsDistance = distanceMeters(from: currentLocation, to: rhs),
               lhsDistance != rhsDistance {
                return lhsDistance < rhsDistance
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private func rankMapCandidates(_ candidates: [SaveMapCandidate]) -> [SaveMapCandidate] {
        candidates.sorted { lhs, rhs in
            let lhsQuality = mapCandidateQualityScore(lhs)
            let rhsQuality = mapCandidateQualityScore(rhs)
            if lhsQuality != rhsQuality { return lhsQuality > rhsQuality }

            return lhs.createdAt > rhs.createdAt
        }
    }

    private func mapCandidateQualityScore(_ candidate: SaveMapCandidate) -> Int {
        var score = 0
        if let rating = candidate.rating {
            score += Int((rating * 10).rounded())
            if rating >= 4.5 { score += 20 }
            else if rating >= 4.0 { score += 10 }
            else if rating < 3.8 { score -= 30 }
        }
        if let reviewCount = candidate.reviewCount {
            score += min(reviewCount / 25, 20)
        }
        if let distance = candidate.distanceMeters {
            score -= min(Int(distance / 500), 8)
        }
        return score
    }

    private func evidenceScore(_ place: Place, needles: [String]) -> Int {
        guard !needles.isEmpty else { return 0 }
        let haystack = SaveSearchIntentParser.normalize(
            [
                place.name,
                place.address,
                place.note ?? "",
                place.extractedDishes?.joined(separator: " ") ?? ""
            ].joined(separator: " ")
        )
        return needles.reduce(0) { score, needle in
            haystack.contains(needle) ? score + 1 : score
        }
    }

    private func specificEvidenceText(for place: Place) -> String {
        [
            place.name,
            place.note ?? "",
            place.extractedDishes?.joined(separator: " ") ?? "",
            place.recommender ?? ""
        ]
        .joined(separator: " ")
    }

    private func specificEvidenceText(for candidate: PlaceReviewCandidate) -> String {
        ([candidate.name, candidate.address, candidate.city ?? ""] + candidate.evidence)
            .joined(separator: " ")
    }

    private func specificEvidenceText(for candidate: SaveMapCandidate) -> String {
        let evidence = candidate.evidence.filter { line in
            line.trimmingCharacters(in: .whitespacesAndNewlines)
                .range(of: "search:", options: [.caseInsensitive, .anchored]) == nil
        }
        return ([candidate.title, candidate.subtitle] + evidence)
            .joined(separator: " ")
    }

    private func distanceMeters(from currentLocation: CLLocation, to place: Place) -> CLLocationDistance {
        currentLocation.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude))
    }

    private func distanceMeters(from currentLocation: CLLocation, to candidate: PlaceReviewCandidate) -> CLLocationDistance? {
        guard let latitude = candidate.latitude, let longitude = candidate.longitude else { return nil }
        return currentLocation.distance(from: CLLocation(latitude: latitude, longitude: longitude))
    }

    private func sectionedResponse(
        query: String,
        message: String,
        nearby: [Place],
        far: [Place],
        reviewCandidates: [PlaceReviewCandidate],
        mapCandidates: [SaveMapCandidate],
        intent: SaveSearchIntent,
        currentLocation: CLLocation?,
        tasteProfile: SaveTasteProfile,
        outputLanguage: AppLanguage,
        showFallbackAction: Bool
    ) -> SaveSearchResponse {
        let mapResults = searchResults(for: mapCandidates)
        let canSearchNearby = showFallbackAction && mapResults.isEmpty
        let nearbyResults = searchResults(for: nearby, intent: intent, currentLocation: currentLocation, isNearby: true, tasteProfile: tasteProfile, outputLanguage: outputLanguage)
        let reviewResults = searchResults(for: reviewCandidates, currentLocation: currentLocation)
        let farResults = searchResults(for: Array(far.prefix(5)), intent: intent, currentLocation: currentLocation, isNearby: false, tasteProfile: tasteProfile, outputLanguage: outputLanguage)
        let nearbySection = SaveSearchSection(
                id: "from-your-save-nearby",
                label: "FROM YOUR Savvy",
                title: outputLanguage.localized(
                    english: "From your Savvy nearby",
                    traditionalChinese: "來自 Savvy 的附近記憶",
                    simplifiedChinese: "来自 Savvy 的附近记忆",
                    japanese: "近くの Savvy 記憶から",
                    korean: "주변 내 Savvy 기억에서"
                ),
                subtitle: message,
                results: nearbyResults,
                emptyMessage: nearby.isEmpty ? message : nil,
                showsNearbySearchAction: false
        )

        var additional: [SaveSearchSection] = []
        if !reviewResults.isEmpty {
            additional.append(SaveSearchSection(
                id: "review-candidates",
                label: "REVIEW CANDIDATES",
                title: outputLanguage.localized(
                    english: "Waiting in Review Nest",
                    traditionalChinese: "待確認清單裡的可能地點",
                    simplifiedChinese: "待确认列表里的可能地点",
                    japanese: "確認待ちの場所候補",
                    korean: "확인 대기 목록의 후보 장소"
                ),
                subtitle: outputLanguage.localized(
                    english: "Possible matches from your Review queue. Confirm one before it becomes a Map Stamp.",
                    traditionalChinese: "這些來自待確認清單；確認後才會變成地圖章。",
                    simplifiedChinese: "这些来自待确认列表；确认后才会成为地图章。",
                    japanese: "確認待ちリストからの候補です。確定するとマップスタンプになります。",
                    korean: "확인 대기 목록에서 찾은 후보예요. 확인해야 맵 스탬프가 됩니다."
                ),
                results: reviewResults,
                emptyMessage: nil
            ))
        }

        if !far.isEmpty {
            additional.append(SaveSearchSection(
                id: "saved-but-not-nearby",
                label: "SAVED, FAR",
                title: outputLanguage.localized(
                    english: "Saved but not nearby",
                    traditionalChinese: "已保存但不在附近",
                    simplifiedChinese: "已保存但不在附近",
                    japanese: "保存済み（周辺エリア外）",
                    korean: "저장되었지만 주변 범위 밖"
                ),
                subtitle: outputLanguage.localized(
                    english: "Same category, outside the current nearby radius. Not used as a primary recommendation.",
                    traditionalChinese: "同類別，但超出目前附近範圍；不會當成主要推薦。",
                    simplifiedChinese: "同一类别，但超出当前附近范围；不会作为主要推荐。",
                    japanese: "同じカテゴリですが現在の周辺エリア外のため、主な候補には含めていません。",
                    korean: "같은 카테고리지만 현재 주변 범위 밖에 있어 주요 추천에는 포함되지 않았어요."
                ),
                results: farResults,
                emptyMessage: nil
            ))
        }

        let localizedCategory = localizedCategoryLabel(for: intent, outputLanguage: outputLanguage)
        return SaveSearchResponse(
            query: query,
            assistantMessage: assistantMessage(
                categoryLabel: localizedCategory,
                savedResults: nearbyResults,
                reviewResults: reviewResults,
                unsavedResults: mapResults,
                outputLanguage: outputLanguage,
                fallbackAvailable: canSearchNearby
            ),
            fromYourSave: nearbySection,
            additionalSections: additional,
            newRecommendations: SaveSearchSection(
                id: "nearby-unsaved-candidates",
                label: "PUBLIC DISCOVERY",
                title: outputLanguage.localized(
                    english: "Public nearby options",
                    traditionalChinese: "附近公開探索",
                    simplifiedChinese: "附近公开探索",
                    japanese: "近くの公開スポット",
                    korean: "주변 공개 추천"
                ),
                subtitle: outputLanguage.localized(
                    english: "Public discovery stays separate until you explicitly save one.",
                    traditionalChinese: "公開探索會分開顯示；只有你手動保存後才會進 Savvy 記憶。",
                    simplifiedChinese: "公开探索会分开显示；只有你手动保存后才会进入 Savvy 记忆。",
                    japanese: "公開スポットは分けて表示され、手動で保存するまで Savvy 記憶には入りません。",
                    korean: "공개 추천은 따로 표시되며 직접 저장하기 전에는 Savvy 기억에 추가되지 않아요."
                ),
                results: mapResults,
                emptyMessage: canSearchNearby ? outputLanguage.localized(
                    english: "Search public nearby options only if you want places outside your Savvy memory.",
                    traditionalChinese: "如果想看 Savvy 記憶以外的附近地點，可以搜尋公開探索。",
                    simplifiedChinese: "如果想看 Savvy 记忆以外的附近地点，可以搜索公开探索。",
                    japanese: "Savvy 記憶以外の周辺スポットも探したい場合は、公開スポットを検索してください。",
                    korean: "Savvy 기억 밖의 주변 장소도 보고 싶다면 공개 추천을 검색해 보세요."
                ) : nil,
                showsNearbySearchAction: canSearchNearby
            ),
            followUpChoices: followUpChoices(
                categoryLabel: localizedCategory,
                hasSavedResults: !nearbyResults.isEmpty || !farResults.isEmpty,
                hasPublicResults: !mapResults.isEmpty,
                outputLanguage: outputLanguage
            )
        )
    }

    private func emptyResponse(query: String, title: String, message: String, outputLanguage: AppLanguage, showFallbackAction: Bool = false) -> SaveSearchResponse {
        SaveSearchResponse(
            query: query,
            assistantMessage: message,
            fromYourSave: SaveSearchSection(
                id: "from-your-save-nearby",
                label: "FROM YOUR Savvy",
                title: title,
                subtitle: message,
                results: [],
                emptyMessage: message
            ),
            newRecommendations: SaveSearchSection(
                id: "nearby-unsaved-candidates",
                label: "PUBLIC DISCOVERY",
                title: outputLanguage.localized(
                    english: "Public nearby options",
                    traditionalChinese: "附近公開探索",
                    simplifiedChinese: "附近公开探索",
                    japanese: "近くの公開スポット",
                    korean: "주변 공개 추천"
                ),
                subtitle: outputLanguage.localized(
                    english: "Public discovery is explicit fallback only.",
                    traditionalChinese: "公開探索只會作為明確 fallback。",
                    simplifiedChinese: "公开探索仅作为显式备选。",
                    japanese: "公開スポットは明示的な代替候補としてのみ表示されます。",
                    korean: "공개 추천은 명시적인 대안으로만 표시됩니다."
                ),
                results: [],
                emptyMessage: showFallbackAction ? outputLanguage.localized(
                    english: "Search public nearby options only if you want places outside your Savvy memory.",
                    traditionalChinese: "如果想看 Savvy 記憶以外的附近地點，可以搜尋公開探索。",
                    simplifiedChinese: "如果想看 Savvy 记忆以外的附近地点，可以搜索公开探索。",
                    japanese: "Savvy 記憶以外の周辺スポットも探したい場合は、公開スポットを検索してください。",
                    korean: "Savvy 기억 밖의 주변 장소도 보고 싶다면 공개 추천을 검색해 보세요."
                ) : nil,
                showsNearbySearchAction: showFallbackAction
            ),
            followUpChoices: followUpChoices(
                categoryLabel: title,
                hasSavedResults: false,
                hasPublicResults: false,
                outputLanguage: outputLanguage
            )
        )
    }

    private func followUpChoices(
        categoryLabel: String,
        hasSavedResults: Bool,
        hasPublicResults: Bool,
        outputLanguage: AppLanguage
    ) -> [SaveSearchFollowUpChoice] {
        guard hasSavedResults || hasPublicResults else { return [] }

        switch outputLanguage {
        case .traditionalChinese:
            return [
                SaveSearchFollowUpChoice(
                    id: "narrow-budget",
                    label: "預算低一點",
                    prompt: "幫我縮小：預算低一點的\(categoryLabel)。",
                    systemImage: "dollarsign.circle"
                ),
                SaveSearchFollowUpChoice(
                    id: "narrow-sit-down",
                    label: "適合坐一下",
                    prompt: "幫我比較：哪個\(categoryLabel)比較適合坐一下？",
                    systemImage: "chair.lounge"
                ),
                SaveSearchFollowUpChoice(
                    id: "narrow-takeout",
                    label: "快速外帶",
                    prompt: "幫我比較：哪個\(categoryLabel)比較適合快速外帶？",
                    systemImage: "takeoutbag.and.cup.and.straw"
                ),
                SaveSearchFollowUpChoice(
                    id: "save-one",
                    label: "挑一個保存",
                    prompt: "我想保存其中一家，先看最推薦的\(categoryLabel)。",
                    systemImage: "bookmark.badge.plus"
                )
            ]
        case .simplifiedChinese:
            return [
                SaveSearchFollowUpChoice(
                    id: "narrow-budget",
                    label: "预算低一点",
                    prompt: "帮我筛选：预算更低一些的\(categoryLabel)。",
                    systemImage: "dollarsign.circle"
                ),
                SaveSearchFollowUpChoice(
                    id: "narrow-sit-down",
                    label: "适合坐坐",
                    prompt: "帮我比较：哪家\(categoryLabel)更适合坐下来待一会儿？",
                    systemImage: "chair.lounge"
                ),
                SaveSearchFollowUpChoice(
                    id: "narrow-takeout",
                    label: "快速外带",
                    prompt: "帮我比较：哪家\(categoryLabel)更适合快速外带？",
                    systemImage: "takeoutbag.and.cup.and.straw"
                ),
                SaveSearchFollowUpChoice(
                    id: "save-one",
                    label: "挑一个保存",
                    prompt: "我想保存其中一家，先看最推荐的\(categoryLabel)。",
                    systemImage: "bookmark.badge.plus"
                )
            ]
        case .japanese:
            return [
                SaveSearchFollowUpChoice(
                    id: "narrow-budget",
                    label: "予算控えめ",
                    prompt: "予算控えめの\(categoryLabel)に絞り込んで。",
                    systemImage: "dollarsign.circle"
                ),
                SaveSearchFollowUpChoice(
                    id: "narrow-sit-down",
                    label: "ゆっくり座れる",
                    prompt: "ゆっくり座れる\(categoryLabel)はどれか比較して。",
                    systemImage: "chair.lounge"
                ),
                SaveSearchFollowUpChoice(
                    id: "narrow-takeout",
                    label: "テイクアウト向け",
                    prompt: "さっとテイクアウトしやすい\(categoryLabel)はどれか比較して。",
                    systemImage: "takeoutbag.and.cup.and.straw"
                ),
                SaveSearchFollowUpChoice(
                    id: "save-one",
                    label: "保存先を選ぶ",
                    prompt: "まず1件保存したいので、一番おすすめの\(categoryLabel)を教えて。",
                    systemImage: "bookmark.badge.plus"
                )
            ]
        case .korean:
            return [
                SaveSearchFollowUpChoice(
                    id: "narrow-budget",
                    label: "가성비 좋은 곳",
                    prompt: "부담 없는 가격대의 \(categoryLabel) 후보로 좁혀 줘.",
                    systemImage: "dollarsign.circle"
                ),
                SaveSearchFollowUpChoice(
                    id: "narrow-sit-down",
                    label: "앉아서 머물기",
                    prompt: "앉아서 편하게 머물기 좋은 \(categoryLabel)은 어디인지 비교해 줘.",
                    systemImage: "chair.lounge"
                ),
                SaveSearchFollowUpChoice(
                    id: "narrow-takeout",
                    label: "빠른 포장",
                    prompt: "빠르게 포장하기 좋은 \(categoryLabel)은 어디인지 비교해 줘.",
                    systemImage: "takeoutbag.and.cup.and.straw"
                ),
                SaveSearchFollowUpChoice(
                    id: "save-one",
                    label: "저장할 곳 고르기",
                    prompt: "먼저 하나 저장하고 싶어. 가장 추천하는 \(categoryLabel)을 골라 줘.",
                    systemImage: "bookmark.badge.plus"
                )
            ]
        case .english:
            return [
                SaveSearchFollowUpChoice(
                    id: "narrow-budget",
                    label: "Lower budget",
                    prompt: "Narrow this to lower-budget \(categoryLabel) options.",
                    systemImage: "dollarsign.circle"
                ),
                SaveSearchFollowUpChoice(
                    id: "narrow-sit-down",
                    label: "Sit-down",
                    prompt: "Compare which \(categoryLabel) option is best for sitting down.",
                    systemImage: "chair.lounge"
                ),
                SaveSearchFollowUpChoice(
                    id: "narrow-takeout",
                    label: "Quick takeout",
                    prompt: "Compare which \(categoryLabel) option is best for quick takeout.",
                    systemImage: "takeoutbag.and.cup.and.straw"
                ),
                SaveSearchFollowUpChoice(
                    id: "save-one",
                    label: "Pick to save",
                    prompt: "Help me pick one \(categoryLabel) option to save first.",
                    systemImage: "bookmark.badge.plus"
                )
            ]
        }
    }

    private func searchResults(
        for places: [Place],
        intent: SaveSearchIntent,
        currentLocation: CLLocation?,
        isNearby: Bool,
        tasteProfile: SaveTasteProfile,
        outputLanguage: AppLanguage
    ) -> [SaveSearchResult] {
        places.map { place in
            let reasons = reasons(for: place, intent: intent, currentLocation: currentLocation, isNearby: isNearby, tasteProfile: tasteProfile, outputLanguage: outputLanguage)
            return SaveSearchResult(
                id: "place-\(place.id.uuidString)",
                objectType: place.status == .visited ? .triedMemory : .savedPlace,
                userState: place.status == .visited ? .visited : .wantToGo,
                title: place.name,
                subtitle: place.address,
                statusLabel: place.status.memoryCardLabel,
                sourceURL: place.sourceUrl,
                sourcePlatform: place.sourcePlatform,
                category: place.category,
                cityOrArea: nil,
                latitude: place.latitude,
                longitude: place.longitude,
                rating: place.googleRating ?? place.rating,
                reviewCount: nil,
                confidence: nil,
                missingInfo: [],
                evidence: reasons,
                recoveryQueries: [],
                createdAt: place.createdAt,
                canRunRecovery: false,
                isRecommendationShell: false,
                primaryAction: SavePlaceActionResolution(place: place).kind
            )
        }
    }

    private func searchResults(
        for candidates: [PlaceReviewCandidate],
        currentLocation: CLLocation?
    ) -> [SaveSearchResult] {
        candidates.map { candidate in
            let category = inferredCategory(for: candidate)
            return SaveSearchResult(
                id: "review-candidate-\(candidate.id.uuidString)",
                objectType: candidate.hasSavableLocation ? .pendingCandidate : .sourceOnlyClue,
                userState: candidate.hasSavableLocation ? .waitingReview : .sourceOnly,
                title: candidate.name,
                subtitle: candidate.address.isEmpty ? (candidate.city ?? "Needs address confirmation") : candidate.address,
                statusLabel: candidate.hasSavableLocation ? "Review Candidate" : "Clue · needs exact place",
                sourceURL: nil,
                sourcePlatform: nil,
                category: category,
                cityOrArea: candidate.city,
                latitude: candidate.latitude,
                longitude: candidate.longitude,
                rating: nil,
                reviewCount: nil,
                confidence: candidate.confidence,
                missingInfo: candidate.missingInfo,
                evidence: candidateEvidence(candidate, currentLocation: currentLocation),
                recoveryQueries: candidate.hasSavableLocation ? [] : [candidate.refinementQuery].filter { !$0.isEmpty },
                createdAt: candidate.createdAt,
                canRunRecovery: !candidate.hasSavableLocation,
                isRecommendationShell: false,
                primaryAction: candidate.hasSavableLocation ? .confirmMapStamp : .runRecovery,
                distanceMeters: currentLocation.flatMap { distanceMeters(from: $0, to: candidate) }
            )
        }
    }

    private func searchResults(for candidates: [SaveMapCandidate]) -> [SaveSearchResult] {
        candidates.map { candidate in
            SaveSearchResult(
                id: "map-candidate-\(candidate.id)",
                objectType: .mapVisibleUnsavedPlace,
                userState: .unsaved,
                title: candidate.title,
                subtitle: candidate.subtitle,
                statusLabel: "Nearby unsaved candidate",
                sourceURL: candidate.sourceURL,
                sourcePlatform: candidate.sourcePlatform,
                category: inferredCategory(for: candidate),
                cityOrArea: nil,
                latitude: candidate.latitude,
                longitude: candidate.longitude,
                rating: candidate.rating,
                reviewCount: candidate.reviewCount,
                confidence: nil,
                missingInfo: [],
                evidence: candidate.evidence,
                recoveryQueries: [],
                createdAt: candidate.createdAt,
                canRunRecovery: false,
                isRecommendationShell: false,
                primaryAction: .savePlace,
                distanceMeters: candidate.distanceMeters,
                photoURL: candidate.photoURL,
                businessPhotoURLs: candidate.businessPhotoURLs
            )
        }
    }

    private func candidateEvidence(_ candidate: PlaceReviewCandidate, currentLocation: CLLocation?) -> [String] {
        var evidence = candidate.evidence.isEmpty ? ["Waiting in Review"] : candidate.evidence
        if let currentLocation, let distance = distanceMeters(from: currentLocation, to: candidate) {
            evidence.append("\(distanceLabel(distance)) away")
        }
        return evidence
    }

    private func inferredCategory(for candidate: PlaceReviewCandidate) -> PlaceCategory {
        PlaceCategory.inferred(from: ([candidate.name, candidate.address, candidate.city ?? ""] + candidate.evidence).joined(separator: " "))
    }

    private func inferredCategory(for candidate: SaveMapCandidate) -> PlaceCategory {
        candidate.category ?? PlaceCategory.inferred(from: ([candidate.title, candidate.subtitle] + candidate.evidence).joined(separator: " "))
    }

    private func assistantMessage(
        categoryLabel: String,
        savedResults: [SaveSearchResult],
        reviewResults: [SaveSearchResult],
        unsavedResults: [SaveSearchResult],
        outputLanguage: AppLanguage,
        fallbackAvailable: Bool
    ) -> String {
        if let top = savedResults.first {
            let reason = reasonLine(
                for: top,
                fallback: outputLanguage.localized(
                    english: "It is already a Saved Map Stamp in your place memory.",
                    traditionalChinese: "它已經是 Savvy 裡的地圖章",
                    simplifiedChinese: "它已经是 Savvy 里的地图章",
                    japanese: "すでに Savvy にある保存済みマップスタンプです",
                    korean: "이미 Savvy에 저장된 맵 스탬프입니다"
                ),
                outputLanguage: outputLanguage
            )
            let supporting = supportingSummary(reviewResults: reviewResults, unsavedResults: [], outputLanguage: outputLanguage)
            return agentAnswer(
                lead: outputLanguage.localized(
                    english: "I’d start with \(top.title) because it is already in your Savvy memory, not a random Google result.",
                    traditionalChinese: "我會先推 \(top.title)，因為它已經在你的 Savvy 記憶裡，不是隨機 Google 結果。",
                    simplifiedChinese: "我会先推荐 \(top.title)，因为它已经在你的 Savvy 记忆里，不是随机 Google 结果。",
                    japanese: "まずは \(top.title) をおすすめします。ランダムな検索結果ではなく、あなたの Savvy 記憶にある場所です。",
                    korean: "무작위 Google 결과가 아니라 이미 Savvy 기억에 저장된 \(top.title)부터 추천할게요."
                ),
                reason: reason,
                caveat: outputLanguage.localized(
                    english: "\(supporting)Public discovery stays separate below. If you want, tell me budget, cuisine, or quick vs sit-down and I’ll narrow it.",
                    traditionalChinese: "\(supporting)公開探索會分開列在下面。你可以再補預算、想坐一下或外帶，我再幫你縮小。",
                    simplifiedChinese: "\(supporting)公开探索会分开列在下面。你可以补充预算、想坐下还是外带，我再帮你筛选。",
                    japanese: "\(supporting)公開スポットは下に分けて表示しています。予算やジャンル、ゆっくり座るかテイクアウトか教えていただければ絞り込みます。",
                    korean: "\(supporting)공개 추천은 아래에 따로 표시돼요. 예산, 분위기, 포장 여부를 알려 주시면 더 좁혀 드릴게요."
                )
            )
        }

        if let top = reviewResults.first {
            let reason = reasonLine(
                for: top,
                fallback: outputLanguage.localized(
                    english: "It is waiting in Review, so Savvy has a clue but still needs confirmation.",
                    traditionalChinese: "它還在待確認清單裡，需要確認後才會變成地圖章",
                    simplifiedChinese: "它还在待确认列表里，需要确认后才会成为地图章",
                    japanese: "確認待ちリストにあるため、確定するとマップスタンプになります",
                    korean: "확인 대기 목록에 있어 확인을 거쳐야 맵 스탬프가 됩니다"
                ),
                outputLanguage: outputLanguage
            )
            return agentAnswer(
                lead: outputLanguage.localized(
                    english: "I would not promote an unconfirmed place as a saved recommendation; start by reviewing \(top.title).",
                    traditionalChinese: "我不會直接亂推未確認地點；可以先看 \(top.title)。",
                    simplifiedChinese: "我不会直接推荐未确认地点；可以先查看 \(top.title)。",
                    japanese: "未確認の場所はそのままおすすめしません。まずは \(top.title) を確認してみてください。",
                    korean: "아직 확인되지 않은 장소는 저장된 추천으로 바로 올리지 않아요. 먼저 \(top.title)부터 확인해 보세요."
                ),
                reason: reason,
                caveat: outputLanguage.localized(
                    english: "Confirm it into a Map Stamp, or add a clue before trusting it as the recommendation.",
                    traditionalChinese: "先確認成地圖章，或再補一個線索後再信任它。",
                    simplifiedChinese: "先确认为地图章，或补充一条线索后再将其作为推荐。",
                    japanese: "マップスタンプとして確定するか、手がかりを追加してから参考にしてください。",
                    korean: "맵 스탬프로 확인하거나 단서를 추가한 뒤 추천으로 활용해 주세요."
                )
            )
        }

        if !unsavedResults.isEmpty {
            let top = unsavedResults[0]
            let topReason = reasonLine(
                for: top,
                fallback: outputLanguage.localized(
                    english: "it has the strongest public quality signals in this result set",
                    traditionalChinese: "它在這批公開結果裡的公開品質訊號最強",
                    simplifiedChinese: "它在这批公开结果里的综合口碑信号最强",
                    japanese: "この公開候補の中で最も評価シグナルが高いためです",
                    korean: "이 공개 결과 중 가장 좋은 평가 신호를 가지고 있기 때문이에요"
                ),
                outputLanguage: outputLanguage
            )
            return agentAnswer(
                lead: outputLanguage.localized(
                    english: "I do not see a saved nearby \(categoryLabel) in your Savvy yet.",
                    traditionalChinese: "你的 Savvy 記憶裡還沒有附近已保存\(categoryLabel)。",
                    simplifiedChinese: "你的 Savvy 记忆里还没有附近已保存的\(categoryLabel)。",
                    japanese: "あなたの Savvy 記憶にはまだ近くに保存済みの\(categoryLabel)がありません。",
                    korean: "Savvy 기억에 아직 주변에 저장된 \(categoryLabel)이(가) 없어요."
                ),
                reason: outputLanguage.localized(
                    english: "I found \(unsavedResults.count) public nearby option\(unsavedResults.count == 1 ? "" : "s") below; the first one to inspect is \(top.title) because \(topReason)",
                    traditionalChinese: "下面找到 \(unsavedResults.count) 個附近公開選項；如果要先看一家，我會先看 \(top.title)，原因是 \(topReason)",
                    simplifiedChinese: "下面找到 \(unsavedResults.count) 个附近公开选项；如果要先看一家，建议先看 \(top.title)，原因是 \(topReason)",
                    japanese: "下に近くの公開候補が \(unsavedResults.count) 件あります。まず見るなら \(top.title) です（理由：\(topReason)）",
                    korean: "아래에 주변 공개 후보 \(unsavedResults.count)곳을 찾았어요. 먼저 살펴볼 곳은 \(top.title)이며, 이유는 \(topReason)입니다"
                ),
                caveat: outputLanguage.localized(
                    english: "Pick one to save if it looks right, or tell me budget, vibe, or quick vs sit-down and I’ll narrow the list.",
                    traditionalChinese: "你可以挑一個保存，或補預算、氛圍、想外帶還是坐一下，我再幫你縮小清單。",
                    simplifiedChinese: "你可以挑一个保存，或补充预算、氛围、想外带还是坐下，我再帮你筛选清单。",
                    japanese: "気に入ったものがあれば保存してください。予算・雰囲気・テイクアウトか座るかを教えていただければ絞り込みます。",
                    korean: "마음에 드는 곳을 골라 저장하거나 예산, 분위기, 포장 여부를 알려 주시면 목록을 좁혀 드릴게요."
                )
            )
        }

        var parts: [String] = []
        if !savedResults.isEmpty {
            parts.append(outputLanguage.localized(
                english: "\(savedResults.count) saved Map Stamp\(savedResults.count == 1 ? "" : "s")",
                traditionalChinese: "\(savedResults.count) 個已保存地圖章",
                simplifiedChinese: "\(savedResults.count) 个已保存地图章",
                japanese: "保存済みマップスタンプ \(savedResults.count) 件",
                korean: "저장된 맵 스탬프 \(savedResults.count)개"
            ))
        }
        if !reviewResults.isEmpty {
            parts.append(outputLanguage.localized(
                english: "\(reviewResults.count) Review candidate\(reviewResults.count == 1 ? "" : "s")",
                traditionalChinese: "\(reviewResults.count) 個待確認地點",
                simplifiedChinese: "\(reviewResults.count) 个待确认地点",
                japanese: "確認待ちの場所 \(reviewResults.count) 件",
                korean: "확인 대기 장소 \(reviewResults.count)곳"
            ))
        }
        if !unsavedResults.isEmpty {
            parts.append(outputLanguage.localized(
                english: "\(unsavedResults.count) unsaved nearby option\(unsavedResults.count == 1 ? "" : "s")",
                traditionalChinese: "\(unsavedResults.count) 個附近公開選項",
                simplifiedChinese: "\(unsavedResults.count) 个附近公开选项",
                japanese: "近くの未保存候補 \(unsavedResults.count) 件",
                korean: "주변 미저장 후보 \(unsavedResults.count)곳"
            ))
        }
        if parts.isEmpty {
            return fallbackAvailable
                ? outputLanguage.localized(
                    english: "I do not see a saved nearby \(categoryLabel) in your memory yet. I can search public discovery next, and those places stay unsaved until you choose one.",
                    traditionalChinese: "我目前沒有看到附近已保存\(categoryLabel)。可以接著搜尋公開探索；這些地點會維持未保存，直到你選擇保存。",
                    simplifiedChinese: "我目前没有看到附近已保存的\(categoryLabel)。接下来可以搜索公开探索；这些地点会保持未保存状态，直到你主动选择保存。",
                    japanese: "近くに保存済みの\(categoryLabel)はまだ見つかりません。次に公開スポットを検索できますが、あなたが選ぶまで保存はされません。",
                    korean: "주변에 저장된 \(categoryLabel)을(를) 아직 찾지 못했어요. 다음으로 공개 추천을 검색할 수 있으며, 직접 선택하기 전까지는 저장되지 않아요."
                )
                : outputLanguage.localized(
                    english: "I do not see a Saved nearby \(categoryLabel) yet.",
                    traditionalChinese: "我目前沒有看到附近已保存\(categoryLabel)。",
                    simplifiedChinese: "我目前没有看到附近已保存的\(categoryLabel)。",
                    japanese: "近くに保存済みの\(categoryLabel)はまだ見つかりません。",
                    korean: "주변에 저장된 \(categoryLabel)을(를) 아직 찾지 못했어요."
                )
        }
        let joinedList: String
        switch outputLanguage {
        case .english, .korean:
            joinedList = parts.joined(separator: ", ")
        case .traditionalChinese, .simplifiedChinese, .japanese:
            joinedList = parts.joined(separator: "、")
        }
        return outputLanguage.localized(
            english: "I did not find a saved nearby \(categoryLabel) in your memory yet. I found \(joinedList); Review candidates and public discovery stay separate so you can choose what to save.",
            traditionalChinese: "我目前沒有找到附近已保存\(categoryLabel)。我找到 \(joinedList)；待確認地點和公開探索會分開，讓你自己決定要不要保存。",
            simplifiedChinese: "我目前没有找到附近已保存的\(categoryLabel)。找到了 \(joinedList)；待确认地点和公开探索会分开显示，方便你自己决定是否保存。",
            japanese: "近くに保存済みの\(categoryLabel)は見つかりませんでした。\(joinedList)があります。確認待ちの場所と公開スポットは分けて表示されるので、保存するものを選べます。",
            korean: "주변에 저장된 \(categoryLabel)을(를) 찾지 못했어요. \(joinedList)이(가) 있으며, 확인 대기 장소와 공개 추천은 따로 표시되어 직접 저장할 곳을 고를 수 있어요."
        )
    }

    private func agentAnswer(lead: String, reason: String, caveat: String) -> String {
        "\(lead) \(reason). \(caveat)"
    }

    private func supportingSummary(reviewResults: [SaveSearchResult], unsavedResults: [SaveSearchResult], outputLanguage: AppLanguage) -> String {
        var parts: [String] = []
        if !reviewResults.isEmpty {
            parts.append(outputLanguage.localized(
                english: "\(reviewResults.count) Review candidate\(reviewResults.count == 1 ? "" : "s")",
                traditionalChinese: "\(reviewResults.count) 個待確認地點",
                simplifiedChinese: "\(reviewResults.count) 个待确认地点",
                japanese: "確認待ちの場所 \(reviewResults.count) 件",
                korean: "확인 대기 장소 \(reviewResults.count)곳"
            ))
        }
        if !unsavedResults.isEmpty {
            parts.append(outputLanguage.localized(
                english: "\(unsavedResults.count) unsaved nearby option\(unsavedResults.count == 1 ? "" : "s")",
                traditionalChinese: "\(unsavedResults.count) 個附近公開選項",
                simplifiedChinese: "\(unsavedResults.count) 个附近公开选项",
                japanese: "近くの未保存候補 \(unsavedResults.count) 件",
                korean: "주변 미저장 후보 \(unsavedResults.count)곳"
            ))
        }
        guard !parts.isEmpty else { return "" }
        let joinedList: String
        switch outputLanguage {
        case .english, .korean:
            joinedList = parts.joined(separator: ", ")
        case .traditionalChinese, .simplifiedChinese, .japanese:
            joinedList = parts.joined(separator: "、")
        }
        return outputLanguage.localized(
            english: "I also found \(joinedList); they stay separate. ",
            traditionalChinese: "我也找到 \(joinedList)；它們會分開顯示。",
            simplifiedChinese: "我还找到 \(joinedList)；它们会分开显示。",
            japanese: "ほかに \(joinedList)も見つかりましたが、分けて表示しています。",
            korean: "\(joinedList)도 찾았으며 별도로 표시해 두었어요. "
        )
    }

    private func reasonLine(for result: SaveSearchResult, fallback: String, outputLanguage: AppLanguage) -> String {
        var reasons: [String] = []
        switch result.objectType {
        case .savedPlace, .triedMemory:
            reasons.append(outputLanguage.localized(
                english: "Saved Map Stamp",
                traditionalChinese: "已保存地圖章",
                simplifiedChinese: "已保存地图章",
                japanese: "保存済みマップスタンプ",
                korean: "저장된 맵 스탬프"
            ))
        case .pendingCandidate, .sourceOnlyClue:
            reasons.append(outputLanguage.localized(
                english: "Review Candidate",
                traditionalChinese: "待確認地點",
                simplifiedChinese: "待确认地点",
                japanese: "確認待ちの場所",
                korean: "확인 대기 장소"
            ))
        case .mapVisibleUnsavedPlace, .newRecommendation:
            reasons.append(outputLanguage.localized(
                english: "unsaved public result",
                traditionalChinese: "未保存公開結果",
                simplifiedChinese: "未保存公开结果",
                japanese: "未保存の公開結果",
                korean: "미저장 공개 결과"
            ))
        case .review:
            reasons.append(outputLanguage.localized(
                english: "private review",
                traditionalChinese: "私人評價",
                simplifiedChinese: "私密评价",
                japanese: "非公開レビュー",
                korean: "비공개 리뷰"
            ))
        case .tripStop:
            reasons.append(outputLanguage.localized(
                english: "trip stop",
                traditionalChinese: "行程站點",
                simplifiedChinese: "行程站点",
                japanese: "行程スポット",
                korean: "일정 장소"
            ))
        }
        if let distanceLabel = result.distanceLabel {
            reasons.append(distanceLabel)
        }
        if let rating = result.rating {
            reasons.append(outputLanguage.localized(
                english: String(format: "%.1f rating", rating),
                traditionalChinese: String(format: "評分 %.1f", rating),
                simplifiedChinese: String(format: "评分 %.1f", rating),
                japanese: String(format: "評価 %.1f", rating),
                korean: String(format: "평점 %.1f", rating)
            ))
        }
        if let reviewCount = result.reviewCount {
            reasons.append(outputLanguage.localized(
                english: "\(reviewCount) reviews",
                traditionalChinese: "\(reviewCount) 則評論",
                simplifiedChinese: "\(reviewCount) 条评价",
                japanese: "レビュー \(reviewCount) 件",
                korean: "리뷰 \(reviewCount)개"
            ))
        }
        reasons.append(contentsOf: result.evidence.prefix(2))
        let cleaned = unique(reasons
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty })
        return cleaned.isEmpty ? fallback : cleaned.joined(separator: " · ")
    }

    private func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    private func reasons(for place: Place, intent: SaveSearchIntent, currentLocation: CLLocation?, isNearby: Bool, tasteProfile: SaveTasteProfile, outputLanguage: AppLanguage) -> [String] {
        let localizedCategoryName = categoryDisplayName(place.category, outputLanguage: outputLanguage)
        var values = [outputLanguage.localized(
            english: "\(place.category.displayName) Map Stamp",
            traditionalChinese: "\(localizedCategoryName)地圖章",
            simplifiedChinese: "\(localizedCategoryName)地图章",
            japanese: "\(localizedCategoryName)のマップスタンプ",
            korean: "\(localizedCategoryName) 맵 스탬프"
        )]
        let signals = tasteProfile.rankingSignals(for: place)
        if !intent.categoryNeedles.isEmpty, evidenceScore(place, needles: intent.categoryNeedles) > 0 {
            let matchedTerms = intent.categoryNeedles.prefix(2).joined(separator: " / ")
            values.append(outputLanguage.localized(
                english: "Saved evidence matches \(matchedTerms)",
                traditionalChinese: "已保存線索符合 \(matchedTerms)",
                simplifiedChinese: "已保存线索匹配 \(matchedTerms)",
                japanese: "保存済みの手がかりが \(matchedTerms) に一致",
                korean: "저장된 단서가 \(matchedTerms)와(과) 일치"
            ))
        }
        if signals.isPositiveVisited {
            values.append(outputLanguage.localized(
                english: "Visited place you rated well",
                traditionalChinese: "你去過且評價不錯",
                simplifiedChinese: "你去过且评价不错",
                japanese: "訪問済みで高評価の場所",
                korean: "방문했고 좋은 평가를 남긴 곳"
            ))
        } else if signals.hasVisitedTasteMatch {
            values.append(outputLanguage.localized(
                english: "Taste match from places you visited",
                traditionalChinese: "符合你去過地點的偏好",
                simplifiedChinese: "符合你去过地点的偏好",
                japanese: "訪問済みの場所の好みに一致",
                korean: "방문했던 장소들의 취향과 일치"
            ))
        }
        if let highRating = signals.highRating {
            values.append(outputLanguage.localized(
                english: String(format: "High rating %.1f", highRating),
                traditionalChinese: String(format: "高評分 %.1f", highRating),
                simplifiedChinese: String(format: "高评分 %.1f", highRating),
                japanese: String(format: "高評価 %.1f", highRating),
                korean: String(format: "높은 평점 %.1f", highRating)
            ))
        }
        if !signals.matchingPreferredTerms.isEmpty {
            let preferredTerms = signals.matchingPreferredTerms.prefix(2).joined(separator: " / ")
            values.append(outputLanguage.localized(
                english: "Taste tags match \(preferredTerms)",
                traditionalChinese: "偏好標籤符合 \(preferredTerms)",
                simplifiedChinese: "偏好标签匹配 \(preferredTerms)",
                japanese: "好みのタグが \(preferredTerms) に一致",
                korean: "선호 태그가 \(preferredTerms)와(과) 일치"
            ))
        }
        if let priceRange = signals.preferredPriceRange {
            values.append(outputLanguage.localized(
                english: "Price matches places you liked (\(priceRange))",
                traditionalChinese: "價位符合你喜歡的地點（\(priceRange)）",
                simplifiedChinese: "价位符合你喜欢的地点（\(priceRange)）",
                japanese: "お気に入りの場所と価格帯が一致（\(priceRange)）",
                korean: "좋아했던 장소와 가격대 일치(\(priceRange))"
            ))
        }
        if signals.frequentCategoryCount >= SaveTasteProfile.frequentCategoryThreshold {
            values.append(outputLanguage.localized(
                english: "Category matches places you often save",
                traditionalChinese: "符合你常保存的類別",
                simplifiedChinese: "符合你常保存的类别",
                japanese: "よく保存するカテゴリに一致",
                korean: "자주 저장하는 카테고리와 일치"
            ))
        }
        if let currentLocation {
            let meters = distanceMeters(from: currentLocation, to: place)
            values.append(outputLanguage.localized(
                english: isNearby ? "\(distanceLabel(meters)) away" : "\(distanceLabel(meters)) away, outside nearby radius",
                traditionalChinese: isNearby ? "距離 \(distanceLabel(meters))" : "距離 \(distanceLabel(meters))，超出附近範圍",
                simplifiedChinese: isNearby ? "距离 \(distanceLabel(meters))" : "距离 \(distanceLabel(meters))，超出附近范围",
                japanese: isNearby ? "現在地から \(distanceLabel(meters))" : "現在地から \(distanceLabel(meters))（周辺エリア外）",
                korean: isNearby ? "거리 \(distanceLabel(meters))" : "거리 \(distanceLabel(meters)) (주변 범위 밖)"
            ))
        }
        if place.sourceUrl != nil {
            values.append(outputLanguage.localized(
                english: "Has source receipt",
                traditionalChinese: "有來源憑證",
                simplifiedChinese: "有来源凭证",
                japanese: "元情報の根拠あり",
                korean: "출처 근거 있음"
            ))
        }
        return values
    }

    private func distanceLabel(_ meters: CLLocationDistance) -> String {
        if meters >= 1_000 {
            return String(format: "%.1f km", meters / 1_000)
        }
        return "\(Int(meters.rounded())) m"
    }

    private func categoryLabel(for intent: SaveSearchIntent) -> String {
        intent.recommendationLabel
    }

    private func localizedCategoryLabel(for intent: SaveSearchIntent) -> String {
        intent.localizedRecommendationLabel
    }

    private func localizedCategoryLabel(for intent: SaveSearchIntent, outputLanguage: AppLanguage) -> String {
        switch outputLanguage {
        case .english:
            return intent.recommendationLabel
        case .traditionalChinese:
            return intent.localizedRecommendationLabel
        case .simplifiedChinese, .japanese, .korean:
            if let entry = SaveSearchIntentLexicon.entry(matchingNeedles: intent.categoryNeedles) {
                switch entry.id {
                case "milk-tea":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "奶茶 / 珍珠奶茶",
                        japanese: "タピオカ・ミルクティー",
                        korean: "밀크티 / 버블티"
                    )
                case "quiet-cafe":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "安静咖啡馆",
                        japanese: "静かなカフェ",
                        korean: "조용한 카페"
                    )
                case "coffee":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "咖啡馆",
                        japanese: "カフェ",
                        korean: "카페"
                    )
                case "hot-pot":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "火锅",
                        japanese: "鍋・しゃぶしゃぶ",
                        korean: "훠궈 / 샤브샤브"
                    )
                case "japanese":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "日式餐厅",
                        japanese: "和食・日本料理",
                        korean: "일식당"
                    )
                case "korean":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "韩式餐厅",
                        japanese: "韓国料理",
                        korean: "한식당"
                    )
                case "thai":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "泰式餐厅",
                        japanese: "タイ料理",
                        korean: "태국 음식점"
                    )
                case "chinese":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "中式餐厅",
                        japanese: "中華料理",
                        korean: "중식당"
                    )
                case "brunch":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "早午餐",
                        japanese: "ブランチ",
                        korean: "브런치"
                    )
                case "dessert":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "甜点",
                        japanese: "スイーツ",
                        korean: "디저트"
                    )
                case "food":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "餐厅",
                        japanese: "レストラン",
                        korean: "음식점"
                    )
                case "bar":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "酒吧",
                        japanese: "バー",
                        korean: "바"
                    )
                case "attraction":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "景点",
                        japanese: "観光スポット",
                        korean: "명소"
                    )
                case "stay":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "住宿",
                        japanese: "宿泊先",
                        korean: "숙소"
                    )
                case "shopping":
                    return outputLanguage.localized(
                        english: entry.recommendationLabel,
                        traditionalChinese: entry.localizedRecommendationLabel,
                        simplifiedChinese: "购物地点",
                        japanese: "ショッピング",
                        korean: "쇼핑 장소"
                    )
                default:
                    break
                }
            }
            guard let category = intent.requiredCategories.first else {
                return outputLanguage.localized(
                    english: "place",
                    traditionalChinese: "地點",
                    simplifiedChinese: "地点",
                    japanese: "場所",
                    korean: "장소"
                )
            }
            return category.displayName(language: outputLanguage)
        }
    }

    private func categoryDisplayName(_ category: PlaceCategory, outputLanguage: AppLanguage) -> String {
        category.displayName(language: outputLanguage)
    }

    private func inferredOutputLanguage(for query: String) -> AppLanguage {
        for scalar in query.unicodeScalars {
            let value = scalar.value
            if (0xAC00...0xD7AF).contains(value) || (0x1100...0x11FF).contains(value) || (0x3130...0x318F).contains(value) {
                return .korean
            }
            if (0x3040...0x30FF).contains(value) {
                return .japanese
            }
        }
        return query.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(Int(scalar.value))
        } ? .traditionalChinese : .english
    }

    private func rawPlaceId(from resultId: String) -> String? {
        guard resultId.hasPrefix("place-") else { return nil }
        return String(resultId.dropFirst("place-".count))
    }
}

private struct SaveTasteProfile {
    static let frequentCategoryThreshold = 3

    private let preferredTerms: Set<String>
    private let preferredPriceRanges: Set<String>
    private let savedCategoryCounts: [PlaceCategory: Int]
    private let activePreferences: [SaveMemoryPreference]

    init(places: [Place], preferences: [SaveMemoryPreference], query: String) {
        let positiveVisited = places.filter(Self.isPositiveVisitedPlace)
        preferredTerms = Set(positiveVisited.flatMap(Self.tagLikeTasteTerms))
        preferredPriceRanges = Set(positiveVisited.compactMap { Self.clean($0.priceRange) })
        savedCategoryCounts = Dictionary(grouping: places, by: \.category)
            .mapValues { $0.count }
        let normalizedQuery = SaveSearchIntentParser.normalize(query)
        activePreferences = preferences.filter { preference in
            guard preference.isActiveForRanking else { return false }
            let context = SaveSearchIntentParser.normalize(preference.context)
            return context == "general" || normalizedQuery.contains(context)
        }
    }

    func rankingSignals(for place: Place) -> SaveTasteRankingSignals {
        let priceRange = Self.clean(place.priceRange)
        return SaveTasteRankingSignals(
            isPositiveVisited: Self.isPositiveVisitedPlace(place),
            highRating: Self.highRating(for: place),
            matchingPreferredTerms: matchingPreferredTerms(for: place).sorted(),
            preferredPriceRange: priceRange.flatMap { preferredPriceRanges.contains($0) ? $0 : nil },
            frequentCategoryCount: savedCategoryCounts[place.category] ?? 0,
            explicitPreferenceScore: explicitPreferenceScore(for: place)
        )
    }

    var mostSavedCategory: PlaceCategory? {
        savedCategoryCounts
            .filter { $0.value >= 2 }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key.rawValue < rhs.key.rawValue
            }
            .first?
            .key
    }

    private func matchingPreferredTerms(for place: Place) -> Set<String> {
        Set(Self.tagLikeTasteTerms(for: place)).intersection(preferredTerms)
    }

    private func explicitPreferenceScore(for place: Place) -> Int {
        let searchable = SaveSearchIntentParser.normalize([
            place.name,
            place.category.rawValue,
            place.note ?? "",
            place.extractedDishes?.joined(separator: " ") ?? "",
            place.priceRange ?? "",
            place.recommender ?? ""
        ].joined(separator: " "))

        return activePreferences.reduce(into: 0) { score, preference in
            let value = SaveSearchIntentParser.normalize(preference.normalizedValue)
            guard !value.isEmpty, searchable.contains(value) else { return }
            switch preference.polarity {
            case .like: score += 6
            case .dislike: score -= 8
            case .constraint: score += 4
            }
        }
    }

    private static func isPositiveVisitedPlace(_ place: Place) -> Bool {
        guard place.status == .visited else { return false }
        let rating = place.rating ?? place.googleRating
        return rating == nil || rating.map { $0 >= 4.0 } == true
    }

    private static func highRating(for place: Place) -> Double? {
        guard let rating = place.rating ?? place.googleRating, rating >= 4.0 else {
            return nil
        }
        return rating
    }

    private static func tagLikeTasteTerms(for place: Place) -> [String] {
        let text = [
            place.note ?? "",
            place.extractedDishes?.joined(separator: " ") ?? "",
            place.recommender ?? ""
        ]
        .joined(separator: " ")

        return SaveSearchIntentParser.normalize(text)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count >= 3 && !genericTasteTerms.contains($0) }
    }

    private static let genericTasteTerms: Set<String> = [
        "restaurant", "restaurants", "food", "cafe", "coffee", "place", "places",
        "saved", "memory", "liked", "loved", "recommend", "recommended",
        "los", "angeles", "irvine", "california", "taipei", "tokyo"
    ]

    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

private struct SaveTasteRankingSignals {
    let isPositiveVisited: Bool
    let highRating: Double?
    let matchingPreferredTerms: [String]
    let preferredPriceRange: String?
    let frequentCategoryCount: Int
    let explicitPreferenceScore: Int

    var hasVisitedTasteMatch: Bool {
        isPositiveVisited || !matchingPreferredTerms.isEmpty || preferredPriceRange != nil
    }

    var score: Int {
        var value = 0
        if isPositiveVisited {
            value += 6
        }
        if let highRating {
            value += ratingScore(highRating)
        }
        value += min(matchingPreferredTerms.count, 4) * 2
        if preferredPriceRange != nil {
            value += 2
        }
        if frequentCategoryCount >= SaveTasteProfile.frequentCategoryThreshold {
            value += min(frequentCategoryCount, 3)
        }
        value += explicitPreferenceScore
        return value
    }

    private func ratingScore(_ rating: Double) -> Int {
        if rating >= 4.8 { return 4 }
        if rating >= 4.5 { return 3 }
        return 2
    }
}

private extension SaveSearchIntent {
    func withRequiredCategory(_ category: PlaceCategory) -> SaveSearchIntent {
        SaveSearchIntent(
            rawText: rawText,
            normalizedText: normalizedText,
            kind: kind,
            requiredCategories: [category],
            optionalCategories: optionalCategories,
            locationMode: locationMode,
            sourceScope: sourceScope,
            mustMatchCategory: false,
            mustMatchLocation: mustMatchLocation,
            confidence: confidence,
            unsupportedCategoryLabel: unsupportedCategoryLabel,
            categoryNeedles: categoryNeedles
        )
    }
}
