import Foundation

struct TripDestinationScope {
    let destination: String
    private let normalizedDestination: String

    init?(query: String? = nil, places: [Place]) {
        let destination = query.flatMap(Self.destinationHint(from:)) ?? Self.destinationHint(from: places)
        guard let destination else { return nil }
        self.destination = destination
        self.normalizedDestination = Self.normalize(destination)
    }

    func contains(place: Place) -> Bool {
        matches(text: "\(place.name) \(place.address) \(place.category.rawValue)")
    }

    func contains(reviewCandidate: PlaceReviewCandidate) -> Bool {
        let text = ([reviewCandidate.name, reviewCandidate.address, reviewCandidate.city].compactMap { $0 } + reviewCandidate.evidence)
            .joined(separator: " ")
        return matches(text: text)
    }

    func contains(mapCandidate: SaveMapCandidate) -> Bool {
        matches(text: "\(mapCandidate.title) \(mapCandidate.subtitle)")
    }

    static func destinationHint(from query: String) -> String? {
        let normalized = normalize(query)
        let padded = " \(normalized) "
        return knownDestinations.first { item in
            item.needles.contains { needle in
                let normalizedNeedle = normalize(needle)
                return padded.contains(" \(normalizedNeedle) ") || normalized.contains(normalizedNeedle)
            }
        }?.destination
    }

    static func destinationHint(from places: [Place]) -> String? {
        let joinedAddresses = places.map(\.address).joined(separator: " ")
        return destinationHint(from: joinedAddresses)
    }

    static func normalizeID(_ text: String) -> String {
        normalize(text)
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" }
    }

    private func matches(text: String) -> Bool {
        let normalized = Self.normalize(text)
        if normalized.contains(normalizedDestination) {
            return true
        }
        return Self.knownDestinations
            .first { $0.destination == destination }?
            .needles
            .map(Self.normalize)
            .contains { normalized.contains($0) } == true
    }

    private static func normalize(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .widthInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
    }

    private static let knownDestinations: [(destination: String, needles: [String])] = [
        ("台北", ["台北", "臺北", "taipei"]),
        ("台南", ["台南", "臺南", "tainan"]),
        ("高雄", ["高雄", "kaohsiung"]),
        ("東京", ["東京", "tokyo"]),
        ("首爾", ["首爾", "seoul"]),
        ("Los Angeles", ["los angeles", " la ", "hollywood", "santa monica", "malibu", "beverly hills", "playa vista"]),
        ("Anaheim", ["anaheim", "disneyland"]),
        ("Orange County", ["orange county", "costa mesa", "newport beach", "westminster"]),
        ("Irvine", ["irvine"])
    ]
}

struct TripGapSuggestionEngine {
    func suggestions(
        for gaps: [TripGap],
        days: [ItineraryDay],
        savedPlaces: [Place],
        reviewCandidates: [PlaceReviewCandidate],
        mapCandidates: [SaveMapCandidate],
        outputLanguage: AppLanguage
    ) -> [GapSuggestion] {
        let usedPlaceIDs = Set(days.flatMap(\.stops).compactMap(\.placeId))
        let anchorPlaces = savedPlaces.filter { usedPlaceIDs.contains($0.id.uuidString) }
        let destinationScope = TripDestinationScope(places: anchorPlaces)

        return gaps.compactMap { gap -> GapSuggestion? in
            let categories = preferredCategories(for: gap.type)
            let savedOptions = savedPlaces
                .filter { categories.contains($0.category) && !usedPlaceIDs.contains($0.id.uuidString) }
                .filter { destinationScope?.contains(place: $0) ?? true }
                .prefix(3)
                .map { place in
                    GapSuggestionOption(
                        id: "saved-\(place.id.uuidString)-\(gap.id)",
                        title: place.name,
                        subtitle: nonEmpty(place.address),
                        source: .confirmedSaved,
                        placeId: place.id.uuidString,
                        reviewCandidateId: nil,
                        mapCandidateId: nil,
                        reason: outputLanguage.localized(
                            english: "Confirmed saved Map Stamp fits this gap.",
                            traditionalChinese: "已確認地圖章，適合補這個缺口。",
                            simplifiedChinese: "已确认地图章，适合补上这个空缺。",
                            japanese: "確認済みのマップスタンプがこの空き時間にぴったりです。",
                            korean: "확인된 맵 스탬프가 이 빈 일정에 잘 맞아요."
                        ),
                        confidence: place.latitude != 0 || place.longitude != 0 ? .high : .medium,
                        action: .addToPlan
                    )
                }

            let reviewOptions = reviewCandidates
                .filter { candidate in
                    categories.contains(PlaceCategory.inferred(from: ([candidate.name, candidate.address] + candidate.evidence).joined(separator: " ")))
                }
                .filter { destinationScope?.contains(reviewCandidate: $0) ?? true }
                .prefix(3)
                .map { candidate in
                    let hasCoordinates = candidate.hasReliableCoordinates
                    return GapSuggestionOption(
                        id: "review-\(candidate.id.uuidString)-\(gap.id)",
                        title: candidate.name,
                        subtitle: nonEmpty(candidate.address),
                        source: hasCoordinates ? .reviewCandidate : .sourceClue,
                        placeId: nil,
                        reviewCandidateId: candidate.id.uuidString,
                        mapCandidateId: nil,
                        reason: hasCoordinates
                            ? outputLanguage.localized(
                                english: "Review Candidate has map evidence but still needs confirmation.",
                                traditionalChinese: "待確認候選已有地圖證據，但仍要你確認。",
                                simplifiedChinese: "待确认地点已有地图证据，但仍需你确认。",
                                japanese: "確認待ちの場所には地図の根拠がありますが、まだあなたの確認が必要です。",
                                korean: "확인 대기 장소에 지도 근거가 있지만 아직 확인이 필요해요."
                            )
                            : outputLanguage.localized(
                                english: "Source clue needs recovery before it can become a stop.",
                                traditionalChinese: "來源線索要先查證，不能直接變成行程點。",
                                simplifiedChinese: "来源线索需先查证，不能直接变成行程点。",
                                japanese: "元の手がかりは確認してからでないとスポットに追加できません。",
                                korean: "출처 단서는 먼저 확인해야 일정에 넣을 수 있어요."
                            ),
                        confidence: hasCoordinates ? .medium : .low,
                        action: hasCoordinates ? .reviewThenAdd : .resolveThenAdd
                    )
                }

            let externalOptions = mapCandidates
                .filter { candidate in
                    guard let category = candidate.category else { return false }
                    return categories.contains(category)
                }
                .filter { destinationScope?.contains(mapCandidate: $0) ?? true }
                .prefix(3)
                .map { candidate in
                    GapSuggestionOption(
                        id: "external-\(candidate.id)-\(gap.id)",
                        title: candidate.title,
                        subtitle: nonEmpty(candidate.subtitle),
                        source: .externalSuggestion,
                        placeId: nil,
                        reviewCandidateId: nil,
                        mapCandidateId: candidate.id,
                        reason: outputLanguage.localized(
                            english: "Public map candidate; approve before adding, and it will not be saved automatically.",
                            traditionalChinese: "公開地圖候選；加入前要先批准，而且不會自動存進記憶。",
                            simplifiedChinese: "公开地图候选；加入前需先批准，且不会自动存入记忆。",
                            japanese: "公開地図の候補です。追加前に承認が必要で、自動では保存されません。",
                            korean: "공개 지도 후보예요. 추가 전 승인이 필요하며 자동으로 저장되지 않아요."
                        ),
                        confidence: candidate.latitude != 0 || candidate.longitude != 0 ? .medium : .low,
                        action: .addExternalWithApproval
                    )
                }

            let options: [GapSuggestionOption] = Array(savedOptions) + Array(reviewOptions) + Array(externalOptions)
            guard !options.isEmpty else { return nil }
            return GapSuggestion(
                id: "gap-suggestion-\(gap.id)",
                gapId: gap.id,
                dayId: gap.dayId,
                message: gap.message,
                options: options,
                requiresUserApproval: options.contains { $0.source == .externalSuggestion || $0.source == .reviewCandidate || $0.source == .sourceClue }
            )
        }
    }

    private func preferredCategories(for type: TripGap.GapType) -> Set<PlaceCategory> {
        switch type {
        case .missingBreakfast:
            return [.food, .cafe]
        case .missingLunch:
            return [.food]
        case .missingDinner:
            return [.food, .bar]
        case .missingCoffeeBreak:
            return [.cafe]
        case .missingAfternoonActivity:
            return [.attraction, .shopping]
        case .missingEveningPlan:
            return [.bar, .food, .attraction]
        case .needsAreaCluster:
            return Set(PlaceCategory.allCases)
        case .needsRainBackup:
            return [.attraction, .shopping, .cafe]
        case .needsHoursCheck:
            return Set(PlaceCategory.allCases)
        case .missingLodging:
            return [.stay]
        }
    }

    private func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
