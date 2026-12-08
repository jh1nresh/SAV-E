import Foundation

struct SavePlanRequest: Equatable {
    var area: String
    var days: Int
    var pace: ItineraryPace
    var arrivalMinutes: Int?
    var departureMinutes: Int?
    var language: AppLanguage
    var usesFlightBuffers: Bool = true
    var anchorPlaceID: UUID? = nil
    var excludedPlaceIDs: Set<UUID> = []
}

/// Turns a Plan composer request into an itinerary draft.
///
/// Selection and day grouping stay on `DeterministicTripPlanner`. This layer
/// only applies travel windows, meal rhythm, lodging check-in/out, and labeled
/// unsaved fills so the Plan tab has one contract.
enum SavePlanDraftBuilder {
    static func draft(
        request: SavePlanRequest,
        savedPlaces: [Place],
        unsavedCandidates: [SaveMapCandidate] = []
    ) -> SaveAIResponse? {
        let inArea = savedPlaces.filter { matches(area: request.area, place: $0) }
        let excluded = inArea.filter { !$0.savedIDs.isDisjoint(with: request.excludedPlaceIDs) }
        let plannable = inArea.filter {
            $0.savedIDs.isDisjoint(with: request.excludedPlaceIDs) && ($0.latitude != 0 || $0.longitude != 0)
        }
        guard !plannable.isEmpty else { return nil }

        guard (1...TripPlanningIntent.maximumDays).contains(request.days) else { return nil }
        let days = request.days
        let query = days == 1
            ? "Plan a day in \(request.area)"
            : "Plan \(days) days in \(request.area)"
        let intent = TripPlanningIntent(
            days: days,
            searchTerms: searchTerms(for: request.area),
            rawMessage: pacePhrase(request.pace, query: query)
        )
        guard var response = DeterministicTripPlanner().plan(
            intent: intent,
            places: plannable,
            outputLanguage: request.language
        ) else { return nil }

        var windows = TripPlanWindows.standard
        windows.arrivalMinutes = request.arrivalMinutes
        windows.departureMinutes = request.departureMinutes
        if !request.usesFlightBuffers {
            windows.airportBufferMinutes = 0
            windows.airportTransferMinutes = 0
        }
        let lodging = plannable.first(where: { $0.category == .stay })
        let scheduler = SaveDayRhythmScheduler()
        var unusedUnsaved = unsavedCandidates.filter { candidate in
            matches(area: request.area, candidate: candidate) && !excluded.contains {
                $0.name.caseInsensitiveCompare(candidate.title) == .orderedSame
                    && abs($0.latitude - candidate.latitude) < 0.001 && abs($0.longitude - candidate.longitude) < 0.001
            }
        }
        // A thin vault must not silently turn a six-day request into one day.
        let plannedDays = (1...days).map { number in
            response.itineraryDays.first(where: { $0.dayNumber == number }) ?? ItineraryDay(
                dayNumber: number,
                label: request.language.localized(
                    english: "Day \(number) · needs more places",
                    traditionalChinese: "第 \(number) 天 · 待補地點",
                    simplifiedChinese: "第 \(number) 天 · 待补地点",
                    japanese: "\(number)日目 · 場所が不足",
                    korean: "\(number)일차 · 장소 추가 필요"
                ),
                stops: []
            )
        }
        let dayCount = days

        let rebuiltDays: [ItineraryDay] = plannedDays.map { day in
            var dayPlaces = day.stops.compactMap { stop -> Place? in
                guard let raw = stop.placeId, let id = UUID(uuidString: raw) else { return nil }
                return plannable.first(where: { $0.id == id })
            }
            if let anchorID = request.anchorPlaceID,
               let anchor = plannable.first(where: { $0.id == anchorID }) {
                dayPlaces.removeAll { $0.id == anchorID }
                if day.dayNumber == 1 { dayPlaces.insert(anchor, at: 0) }
            }
            let result = scheduler.schedule(
                orderedPlaces: dayPlaces,
                unsavedCandidates: unusedUnsaved,
                lodging: lodging,
                dayNumber: day.dayNumber,
                dayCount: dayCount,
                windows: windows,
                outputLanguage: request.language
            )
            let scheduledStops = paceLimitedStops(result.stops, maxStops: request.pace.maxStopsPerDay,
                                                  savedPlaces: plannable, anchorPlaceID: request.anchorPlaceID)
            let usedNames = Set(scheduledStops.map(\.placeName))
            unusedUnsaved.removeAll { $0.category != .stay && usedNames.contains($0.title) }
            let health = DeterministicTripPlanner().tripHealth(
                for: scheduledStops,
                savedPlaces: plannable,
                dayNumber: day.dayNumber,
                maxStopsPerDay: request.pace.maxStopsPerDay,
                outputLanguage: request.language
            )
            let mergedGaps = health.gaps + result.gaps.filter { extra in
                !health.gaps.contains(where: { $0.type == extra.type && $0.dayId == extra.dayId })
            }
            return ItineraryDay(
                dayNumber: day.dayNumber,
                label: day.label,
                stops: scheduledStops,
                health: TripHealth.scored(
                    strengths: health.strengths,
                    warnings: health.warnings,
                    gaps: mergedGaps
                ),
                windowNote: result.windowNote
            )
        }

        let placeIds = rebuiltDays.flatMap(\.stops).compactMap(\.placeId)
        if let anchor = request.anchorPlaceID, !placeIds.contains(anchor.uuidString) { return nil }
        response = SaveAIResponse(
            componentType: .tripItinerary,
            title: request.language.localized(
                english: "\(request.area) · \(days) days",
                traditionalChinese: "\(request.area) · \(days) 天",
                simplifiedChinese: "\(request.area) · \(days) 天",
                japanese: "\(request.area) · \(days)日間",
                korean: "\(request.area) · \(days)일"
            ),
            placeIds: placeIds,
            navigationPlaceId: response.navigationPlaceId,
            transportMode: response.transportMode,
            itineraryDays: rebuiltDays,
            tripHealth: DeterministicTripPlanner().overallTripHealth(
                for: rebuiltDays,
                outputLanguage: request.language
            ),
            messageText: response.messageText,
            mapAction: MapActionData(
                type: .showRoute,
                placeIds: placeIds,
                lat: nil,
                lng: nil,
                span: nil,
                transportMode: response.transportMode
            ),
            aiMessage: planningMessage(request: request, lodging: lodging, outputLanguage: request.language),
            followUpChoices: response.followUpChoices,
            travelLegs: []
        )
        return response
    }

    /// Pick the anchor and saved lodging constraints before ordinary memory and external fills,
    /// then retain the scheduler's chronological order and clocks.
    static func paceLimitedStops(_ stops: [ItineraryStop], maxStops: Int,
                                 savedPlaces: [Place], anchorPlaceID: UUID?) -> [ItineraryStop] {
        let savedIDs = Set(savedPlaces.flatMap { $0.savedIDs })
        let anchorIDs = savedPlaces.first(where: { $0.id == anchorPlaceID })?.savedIDs ?? []
        let lodgingIDs = Set(savedPlaces.filter { $0.category == .stay }.flatMap { $0.savedIDs })
        func priority(_ stop: ItineraryStop) -> Int {
            guard let raw = stop.placeId, let id = UUID(uuidString: raw) else { return 3 }
            if anchorIDs.contains(id) { return 0 }
            if lodgingIDs.contains(id) { return 1 }
            return savedIDs.contains(id) ? 2 : 3
        }
        let chosen = stops.indices.sorted {
            let left = priority(stops[$0]), right = priority(stops[$1])
            return left == right ? $0 < $1 : left < right
        }.prefix(max(0, maxStops))
        let indices = Set(chosen)
        return stops.enumerated().filter { indices.contains($0.offset) }.map(\.element)
    }

    /// Validate travel against the scheduled order; routing must never move a meal or a stay.
    static func checkingTravel(
        _ response: SaveAIResponse,
        savedPlaces: [Place],
        language: AppLanguage,
        routeService: TripRouteServiceProtocol = GoogleTripRouteService()
    ) async -> SaveAIResponse {
        let placesByID = Dictionary(savedPlaces.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        var days: [ItineraryDay] = []
        var legs: [TripTravelLeg] = []
        for day in response.itineraryDays {
            guard !Task.isCancelled else { return response }
            guard day.stops.count > 1 else { days.append(day); continue }
            let routePlaces = day.stops.compactMap { stop -> Place? in
                if let id = stop.placeId { return placesByID[id] }
                guard let candidate = stop.mapCandidate else { return nil }
                return Place(
                    id: stop.id, name: candidate.title, address: candidate.subtitle,
                    latitude: candidate.latitude, longitude: candidate.longitude,
                    category: candidate.category ?? .attraction, status: .wantToGo,
                    sourcePlatform: candidate.sourcePlatform ?? .other, createdAt: candidate.createdAt
                )
            }
            var updated = day
            do {
                guard routePlaces.count == day.stops.count else { throw TripRouteServiceError.invalidResponse }
                let route = try await routeService.fixedOrderDay(routePlaces, mode: response.transportMode)
                guard !Task.isCancelled else { return response }
                guard route.orderedPlaces.map(\.id) == routePlaces.map(\.id),
                      route.legs.count == day.stops.count - 1 else { throw TripRouteServiceError.invalidResponse }
                var stops = day.stops
                for index in 1..<stops.count {
                    let leg = route.legs[index - 1]
                    guard leg.fromPlaceId == stops[index - 1].routingID,
                          leg.toPlaceId == stops[index].routingID,
                          leg.durationMinutes > 0 else { throw TripRouteServiceError.invalidResponse }
                    if let previousStart = TripClock.minutes(fromDisplay: stops[index - 1].time ?? ""),
                       let nextStart = TripClock.minutes(fromDisplay: stops[index].time ?? ""),
                       previousStart + (stops[index - 1].duration ?? 60) + leg.durationMinutes > nextStart {
                        if !stops[index].risks.contains(.tooFarFromPrevious) { stops[index].risks.append(.tooFarFromPrevious) }
                    }
                }
                updated = day.replacingStops(stops)
                legs.append(contentsOf: route.legs)
                if stops.contains(where: { $0.risks.contains(.tooFarFromPrevious) }) {
                    let warning = language.localized(
                        english: "Travel does not fit between some stops. Adjust the order or times before following this draft.",
                        traditionalChinese: "部分站點間的交通時間不足。出發前請調整順序或時段。",
                        simplifiedChinese: "部分站点间的交通时间不足。出发前请调整顺序或时段。",
                        japanese: "一部のスポット間で移動時間が足りません。この案を使う前に順番や時間を調整してください。",
                        korean: "일부 장소 간 이동 시간이 부족합니다. 이 초안을 따르기 전에 순서나 시간을 조정해 주세요."
                    )
                    updated.windowNote = [day.windowNote, warning].compactMap { $0 }.joined(separator: " · ")
                }
            } catch {
                let warning = language.localized(
                    english: "Travel times are unverified. Check the route before following this draft.",
                    traditionalChinese: "交通時間尚未確認。出發前請先檢查路線。",
                    simplifiedChinese: "交通时间尚未核实。出发前请先检查路线。",
                    japanese: "移動時間は未確認です。この案を使う前にルートを確認してください。",
                    korean: "이동 시간이 아직 확인되지 않았습니다. 이 초안을 따르기 전에 경로를 확인해 주세요."
                )
                updated.windowNote = [day.windowNote, warning].compactMap { $0 }.joined(separator: " · ")
            }
            days.append(updated)
        }
        var result = response.replacingItineraryDays(days, tripHealth: response.tripHealth)
        result.travelLegs = legs
        return result
    }

    /// Prefer the actual locality over the US state/country component used by
    /// generic share labels. A coordinate-only stamp can still use its name.
    static func areaLabel(for place: Place) -> String? {
        let parts = place.address.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let locality = (parts.count >= 3 ? Array(parts.dropFirst()) : parts).joined(separator: ", ")
        if let city = SaveSearchIntentParser.namedArea(in: " " + SaveSearchIntentParser.normalize(locality)) { return city }
        let countries = ["us", "usa", "united states", "united states of america"]
        var localParts = parts
        if let last = localParts.last, countries.contains(last.lowercased()) { localParts.removeLast() }
        if localParts.count >= 2, let region = localParts.last,
           region.range(of: #"^[A-Z]{2}(?:\s+\d{5}(?:-\d{4})?)?$"#, options: .regularExpression) != nil {
            return localParts[localParts.count - 2]
        }
        guard let label = SavedPlaceTripRecommender.areaLabel(for: place),
              label.range(of: #"^[A-Z]{2}$"#, options: .regularExpression) == nil else { return nil }
        return label
    }

    static func areas(from places: [Place]) -> [String] {
        var counts: [String: Int] = [:]
        for place in places {
            let label = areaLabel(for: place) ?? place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty { counts[label, default: 0] += 1 }
        }
        return counts.keys.sorted { lhs, rhs in
            if counts[lhs, default: 0] != counts[rhs, default: 0] {
                return counts[lhs, default: 0] > counts[rhs, default: 0]
            }
            return lhs < rhs
        }
    }

    static func matches(area: String, place: Place) -> Bool {
        let label = areaLabel(for: place) ?? place.name
        return !Set(SavePlanConversationConditions.areaAliases(area))
            .isDisjoint(with: SavePlanConversationConditions.areaAliases(label))
    }

    static func matches(area: String, candidate: SaveMapCandidate) -> Bool {
        matches(area: area, text: "\(candidate.title) \(candidate.subtitle)")
    }

    private static func matches(area: String, text: String) -> Bool {
        let needle = area.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        let foldedNeedle = needle.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).replacingOccurrences(of: "臺", with: "台")
        let foldedText = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).replacingOccurrences(of: "臺", with: "台")
        return SavePlanConversationConditions.areaAliases(foldedNeedle).contains { alias in
            if alias.range(of: #"^[a-z .'-]+$"#, options: .regularExpression) != nil {
                return foldedText.range(of: #"\b"# + NSRegularExpression.escapedPattern(for: alias) + #"\b"#, options: .regularExpression) != nil
            }
            return foldedText.contains(alias)
        }
    }

    private static func searchTerms(for area: String) -> [String] {
        SavePlanConversationConditions.areaAliases(area)
    }

    private static func pacePhrase(_ pace: ItineraryPace, query: String) -> String {
        switch pace {
        case .relaxed: return "\(query) relaxed"
        case .packed: return "\(query) packed"
        case .balanced: return query
        }
    }

    private static func planningMessage(
        request: SavePlanRequest,
        lodging: Place?,
        outputLanguage: AppLanguage
    ) -> String {
        var notes = [
            outputLanguage.localized(
                english: "Drafted from your confirmed Map Stamps in \(request.area). Unsaved suggestions stay labeled until you approve them.",
                traditionalChinese: "先用你在\(request.area)已確認的地圖章排出草稿。未存候選會分開標記，核准後才留下。",
                simplifiedChinese: "已根据你在\(request.area)已确认的地图章生成草稿。未保存的建议会单独标出，待你确认后再保留。",
                japanese: "\(request.area)の確認済みマップスタンプから下書きを作成しました。未保存の候補は承認するまでラベル付きで表示されます。",
                korean: "\(request.area)의 확인된 맵 스탬프로 초안을 만들었어요. 저장되지 않은 추천은 승인하기 전까지 별도로 표시됩니다."
            )
        ]
        if request.arrivalMinutes != nil || request.departureMinutes != nil {
            notes.append(outputLanguage.localized(
                english: request.usesFlightBuffers ? "Flight times only shrink the walking day. Savvy does not book tickets." : "Your start and end clocks bound the itinerary; airport transfers are not assumed.",
                traditionalChinese: request.usesFlightBuffers ? "機票時間只用來縮短可走路程；Savvy 不會代訂機票。" : "開始與結束時間只限制可排行程的時段，不會自行假設機場接駁時間。",
                simplifiedChinese: request.usesFlightBuffers ? "航班时间仅用于缩短当天可安排时段；Savvy 不会代订机票。" : "开始与结束时间仅限制可排行程的时段，不会自动假设机场接驳时间。",
                japanese: request.usesFlightBuffers ? "フライト時間は行動可能時間の調整にのみ使用します。Savvy が航空券を予約することはありません。" : "開始・終了時刻は行程の時間枠のみを制限し、空港移動時間は自動で想定しません。",
                korean: request.usesFlightBuffers ? "항공편 시간은 이동 가능한 일정을 조정하는 데만 사용돼요. Savvy는 항공권을 예약하지 않습니다." : "시작 및 종료 시간은 일정 가능 시간만 제한하며, 공항 이동 시간은 자동으로 가정하지 않습니다."
            ))
        }
        if lodging == nil, request.days >= 2 {
            notes.append(outputLanguage.localized(
                english: "No saved stay yet, so lodging is still a gap.",
                traditionalChinese: "還沒有已存住宿，所以住宿仍是缺口。",
                simplifiedChinese: "还没有已保存的住宿，因此住宿仍是空缺。",
                japanese: "保存済みの宿泊先がまだないため、宿泊は未設定のままです。",
                korean: "저장된 숙소가 아직 없어 숙소 일정이 비어 있습니다."
            ))
        }
        return notes.joined(separator: " ")
    }
}
