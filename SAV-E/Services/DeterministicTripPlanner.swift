import CoreLocation
import Foundation

enum ItineraryPace: String, Hashable {
    case relaxed
    case balanced
    case packed

    var maxStopsPerDay: Int {
        switch self {
        case .relaxed: return 3
        case .balanced: return 5
        case .packed: return 6
        }
    }
}

struct ItineraryConstraints: Hashable {
    var pace: ItineraryPace
    var transportMode: SaveAIResponse.TransportMode?
    var requestedStartTime: String?
    var requestedEndTime: String?

    static let balanced = ItineraryConstraints(
        pace: .balanced,
        transportMode: nil,
        requestedStartTime: nil,
        requestedEndTime: nil
    )
}

struct ItineraryPlannedStop: Hashable {
    let place: Place
    let time: String
    let duration: Int
    let note: String
}

struct ItineraryConstraintPlanner {
    func constraints(from message: String) -> ItineraryConstraints {
        let normalized = message.lowercased()
        var constraints = ItineraryConstraints.balanced

        if containsAny(normalized, ["relaxed", "easy pace", "slow", "slower", "not too packed", "不要太趕", "轻松", "輕鬆", "放鬆"]) {
            constraints.pace = .relaxed
        } else if containsAny(normalized, ["packed", "busy", "fit in", "as much as possible", "多排", "排滿", "排满"]) {
            constraints.pace = .packed
        }

        if containsAny(normalized, ["walk", "walking", "on foot", "步行", "走路"]) {
            constraints.transportMode = .walking
        } else if containsAny(normalized, ["transit", "subway", "metro", "train", "bus", "public transport", "大眾運輸", "大众运输", "捷運", "地鐵", "地铁", "公車", "公交"]) {
            constraints.transportMode = .transit
        } else if containsAny(normalized, ["drive", "driving", "car", "開車", "开车"]) {
            constraints.transportMode = .driving
        }

        constraints.requestedStartTime = firstTime(in: normalized, afterAnyOf: ["start at", "start around", "starting at", "starting around", "begin at", "begin around", "after", "from", "開始", "开始", "出發", "出发"])
        constraints.requestedEndTime = firstTime(in: normalized, afterAnyOf: ["end by", "finish by", "back by", "until", "結束", "结束", "回到"])
        return constraints
    }

    func schedule(
        _ places: [Place],
        constraints: ItineraryConstraints,
        outputLanguage: AppLanguage
    ) -> [ItineraryPlannedStop] {
        var foodCount = 0
        return places.enumerated().map { index, place in
            let previous = index > 0 ? places[index - 1] : nil
            var slot = timeSlot(for: place, index: index, count: places.count, foodCount: foodCount, outputLanguage: outputLanguage)
            if index == 0, let requestedStartTime = constraints.requestedStartTime {
                slot.time = requestedStartTime
                slot.note = slot.note + " " + outputLanguage.localized(
                    english: "Start time adjusted to your requested window.",
                    traditionalChinese: "已依照你指定的開始時間調整。",
                    simplifiedChinese: "已按你指定的开始时间调整。",
                    japanese: "指定された開始時刻に合わせて調整しました。",
                    korean: "요청하신 시작 시간에 맞춰 조정했어요."
                )
            }
            if place.category == .food { foodCount += 1 }
            return ItineraryPlannedStop(
                place: place,
                time: slot.time,
                duration: slot.duration,
                note: note(for: place, previous: previous, defaultNote: slot.note, constraints: constraints, outputLanguage: outputLanguage)
            )
        }
    }

    private func timeSlot(
        for place: Place,
        index: Int,
        count: Int,
        foodCount: Int,
        outputLanguage: AppLanguage
    ) -> (time: String, duration: Int, note: String) {
        switch place.category {
        case .cafe:
            return index <= 1
                ? ("9:00 AM", 60, outputLanguage.localized(
                    english: "Good morning or coffee stop.",
                    traditionalChinese: "適合早上開始或中途喝杯咖啡。",
                    simplifiedChinese: "适合早上开场或中途喝杯咖啡。",
                    japanese: "朝のスタートやコーヒー休憩にぴったりです。",
                    korean: "아침 시작이나 커피 휴식으로 좋아요."
                ))
                : ("2:30 PM", 45, outputLanguage.localized(
                    english: "Good reset stop between bigger plans.",
                    traditionalChinese: "適合放在兩個主要行程之間休息。",
                    simplifiedChinese: "适合安排在两个主要行程之间小憩。",
                    japanese: "大きな予定の合間のリフレッシュに最適です。",
                    korean: "큰 일정 사이에 쉬어가기 좋아요."
                ))
        case .food:
            if foodCount == 0, index < max(2, count - 1) {
                return ("12:30 PM", 90, outputLanguage.localized(
                    english: "Meal slot based on saved food memory.",
                    traditionalChinese: "依照你存過的美食記憶安排成午餐。",
                    simplifiedChinese: "根据你保存的美食记忆安排为午餐。",
                    japanese: "保存したグルメ記憶をもとにランチに配置しました。",
                    korean: "저장된 맛집 기억을 바탕으로 점심 일정에 배치했어요."
                ))
            }
            if foodCount <= 1 {
                return ("6:30 PM", 105, outputLanguage.localized(
                    english: "Dinner slot based on saved food memory.",
                    traditionalChinese: "依照你存過的美食記憶安排成晚餐。",
                    simplifiedChinese: "根据你保存的美食记忆安排为晚餐。",
                    japanese: "保存したグルメ記憶をもとにディナーに配置しました。",
                    korean: "저장된 맛집 기억을 바탕으로 저녁 일정에 배치했어요."
                ))
            }
            // A third food stop on the same day is a light bite, not a second
            // dinner stacked onto 6:30 PM.
            return ("3:00 PM", 45, outputLanguage.localized(
                english: "Light afternoon bite between bigger plans.",
                traditionalChinese: "安排成兩個主要行程之間的下午小食。",
                simplifiedChinese: "安排为两个主要行程之间的下午茶点。",
                japanese: "予定の合間の軽い午後のおやつに配置しました。",
                korean: "일정 사이에 가볍게 즐기는 오후 간식으로 배치했어요."
            ))
        case .bar:
            return ("8:30 PM", 90, outputLanguage.localized(
                english: "Evening stop.",
                traditionalChinese: "適合放在晚上收尾。",
                simplifiedChinese: "适合放在晚上收尾。",
                japanese: "夜の締めくくりにぴったりのスポットです。",
                korean: "저녁 마무리로 좋은 장소예요."
            ))
        case .attraction:
            return index <= 1
                ? ("10:30 AM", 90, outputLanguage.localized(
                    english: "Anchor activity.",
                    traditionalChinese: "可以當作這天的主要行程。",
                    simplifiedChinese: "可作为当天的主要行程。",
                    japanese: "この日のメインアクティビティです。",
                    korean: "하루의 핵심 일정이에요."
                ))
                : ("3:30 PM", 90, outputLanguage.localized(
                    english: "Afternoon activity.",
                    traditionalChinese: "適合排在下午的活動。",
                    simplifiedChinese: "适合安排在下午的活动。",
                    japanese: "午後にぴったりのアクティビティです。",
                    korean: "오후에 즐기기 좋은 활동이에요."
                ))
        case .shopping:
            return ("3:00 PM", 75, outputLanguage.localized(
                english: "Flexible afternoon stop.",
                traditionalChinese: "適合排成彈性的下午停留點。",
                simplifiedChinese: "适合作为灵活的下午停留点。",
                japanese: "午後の柔軟な立ち寄りスポットです。",
                korean: "오후에 여유롭게 들르기 좋아요."
            ))
        case .stay:
            return index == 0
                ? ("9:30 AM", 30, outputLanguage.localized(
                    english: "Start from this stay or base.",
                    traditionalChinese: "可以從住宿或集合點開始。",
                    simplifiedChinese: "可以从住宿或集合点出发。",
                    japanese: "この宿泊先や拠点からスタートできます。",
                    korean: "이 숙소나 거점에서 출발할 수 있어요."
                ))
                : ("4:00 PM", 30, outputLanguage.localized(
                    english: "Check-in or reset stop.",
                    traditionalChinese: "適合作為入住或休息點。",
                    simplifiedChinese: "适合作为入住或休整点。",
                    japanese: "チェックインや休憩のタイミングに最適です。",
                    korean: "체크인이나 휴식 타임으로 좋아요."
                ))
        }
    }

    private func note(
        for place: Place,
        previous: Place?,
        defaultNote: String,
        constraints: ItineraryConstraints,
        outputLanguage: AppLanguage
    ) -> String {
        var note = defaultNote
        if let transportMode = constraints.transportMode, previous != nil {
            switch transportMode {
            case .walking:
                note += " " + outputLanguage.localized(
                    english: "Planned with walking in mind; verify sidewalks and exact route.",
                    traditionalChinese: "已優先考慮步行；出發前請確認實際路線。",
                    simplifiedChinese: "已优先考虑步行；出发前请确认实际路线。",
                    japanese: "徒歩移動を想定しています。出発前に実際のルートをご確認ください。",
                    korean: "도보 이동을 기준으로 구성했어요. 출발 전에 실제 경로를 확인해 주세요."
                )
            case .transit:
                note += " " + outputLanguage.localized(
                    english: "Planned with public transit in mind; check live schedules before leaving.",
                    traditionalChinese: "已優先考慮大眾運輸；出發前請確認即時班次。",
                    simplifiedChinese: "已优先考虑公共交通；出发前请查看实时班次。",
                    japanese: "公共交通機関を想定しています。出発前に最新の運行時刻をご確認ください。",
                    korean: "대중교통 이동을 기준으로 구성했어요. 출발 전에 실시간 시간표를 확인해 주세요."
                )
            case .driving:
                note += " " + outputLanguage.localized(
                    english: "Planned with driving in mind; check parking and traffic before committing.",
                    traditionalChinese: "已優先考慮開車；出發前請確認停車與路況。",
                    simplifiedChinese: "已优先考虑自驾；出发前请确认停车和路况。",
                    japanese: "車移動を想定しています。確定前に駐車場や交通状況をご確認ください。",
                    korean: "차량 이동을 기준으로 구성했어요. 확정 전에 주차와 교통 상황을 확인해 주세요."
                )
            }
        }
        guard let previous else { return note }
        let kilometers = distance(from: previous, to: place) / 1_000
        if kilometers >= 80 {
            return note + " " + outputLanguage.localized(
                english: "Far from the previous stop; check driving or transit before committing.",
                traditionalChinese: "跟上一站距離較遠，出發前先確認開車或大眾運輸時間。",
                simplifiedChinese: "距离上一站较远，出发前请先确认自驾或公共交通时间。",
                japanese: "前のスポットから離れています。確定前に車や公共交通の所要時間をご確認ください。",
                korean: "이전 장소와 거리가 꽤 멀어요. 확정 전에 차량 또는 대중교통 시간을 확인해 주세요."
            )
        }
        if kilometers >= 25 {
            return note + " " + outputLanguage.localized(
                english: "Build in extra travel time from the previous stop.",
                traditionalChinese: "跟上一站有一段距離，記得預留交通時間。",
                simplifiedChinese: "距离上一站有一段路程，记得预留交通时间。",
                japanese: "前のスポットから少し距離があるため、移動時間に余裕を持たせてください。",
                korean: "이전 장소와 거리가 있으니 이동 시간을 넉넉히 잡아 주세요."
            )
        }
        return note
    }

    private func distance(from lhs: Place, to rhs: Place) -> Double {
        let dLat = lhs.latitude - rhs.latitude
        let dLon = lhs.longitude - rhs.longitude
        return sqrt(dLat * dLat + dLon * dLon) * 111_000
    }

    private func containsAny(_ text: String, _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }

    private func firstTime(in text: String, afterAnyOf prefixes: [String]) -> String? {
        for prefix in prefixes where text.contains(prefix) {
            guard let prefixRange = text.range(of: prefix) else { continue }
            let suffix = String(text[prefixRange.upperBound...])
            if let time = parseFirstTime(in: suffix) { return time }
        }
        return nil
    }

    private func parseFirstTime(in text: String) -> String? {
        let pattern = #"(\d{1,2})(?::(\d{2}))?\s*(am|pm)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
              let hourRange = Range(match.range(at: 1), in: text),
              let hourValue = Int(text[hourRange]) else {
            return nil
        }
        let minuteValue: String
        if match.range(at: 2).location != NSNotFound,
           let minuteRange = Range(match.range(at: 2), in: text) {
            minuteValue = String(text[minuteRange])
        } else {
            minuteValue = "00"
        }
        let meridiem: String
        if match.range(at: 3).location != NSNotFound,
           let meridiemRange = Range(match.range(at: 3), in: text) {
            meridiem = String(text[meridiemRange]).uppercased()
        } else {
            meridiem = hourValue >= 8 && hourValue <= 11 ? "AM" : "PM"
        }
        let displayHour = hourValue > 12 ? hourValue - 12 : hourValue
        return "\(displayHour):\(minuteValue) \(meridiem)"
    }
}

struct DeterministicTripPlanner {
    private static let nearbyAnchorDistanceThresholdMeters: CLLocationDistance = 25_000

    private struct Candidate {
        let place: Place
        let score: Int
    }


    func plan(for message: String, places: [Place], outputLanguage: AppLanguage = .english) -> SaveAIResponse? {
        guard isItineraryRequest(message), !places.isEmpty else { return nil }
        return plan(
            intent: deterministicIntent(from: message),
            places: places,
            outputLanguage: outputLanguage
        )
    }

    /// Plans from an already-extracted intent.
    ///
    /// This is the real entry point; the string overload just runs the
    /// deterministic extractor first. Selection, routing, and scheduling stay
    /// here and stay deterministic, so a plan can only ever contain places the
    /// user actually saved — whoever filled the intent.
    func plan(
        intent: TripPlanningIntent,
        places: [Place],
        outputLanguage: AppLanguage = .english
    ) -> SaveAIResponse? {
        guard !places.isEmpty else { return nil }

        let constraintPlanner = ItineraryConstraintPlanner()
        let constraints = constraintPlanner.constraints(from: intent.rawMessage)
        let days = intent.resolvedDays(
            availablePlaceCount: places.count,
            maxStopsPerDay: constraints.pace.maxStopsPerDay
        )
        let selectedPlaces = selectedPlaces(
            for: intent,
            places: places,
            days: days,
            maxStopsPerDay: constraints.pace.maxStopsPerDay
        )
        guard !selectedPlaces.isEmpty else { return nil }

        let orderedPlaces = nearestNeighborOrder(selectedPlaces)
        let groupedPlaces = groups(orderedPlaces, requestedDays: days)
        return response(
            intent: intent,
            constraints: constraints,
            constraintPlanner: constraintPlanner,
            selectedPlaces: selectedPlaces,
            groupedPlaces: groupedPlaces,
            routeOrderPlaces: orderedPlaces,
            travelLegs: [],
            outputLanguage: outputLanguage
        )
    }

    /// The deterministic plan with per-day stop order optimized by a real
    /// routing engine (Google Routes API) and live travel legs attached.
    ///
    /// Selection, day grouping, and scheduling stay deterministic. Routing can
    /// only reorder stops *within* a day (first/last fixed) and decorate legs;
    /// any routing failure — no key, offline, quota, transit mode — leaves that
    /// day exactly as the deterministic planner drew it.
    func routeEnhancedPlan(
        intent: TripPlanningIntent,
        places: [Place],
        outputLanguage: AppLanguage = .english,
        routeService: TripRouteServiceProtocol
    ) async -> SaveAIResponse? {
        guard !places.isEmpty else { return nil }

        let constraintPlanner = ItineraryConstraintPlanner()
        let constraints = constraintPlanner.constraints(from: intent.rawMessage)
        let days = intent.resolvedDays(
            availablePlaceCount: places.count,
            maxStopsPerDay: constraints.pace.maxStopsPerDay
        )
        let selectedPlaces = selectedPlaces(
            for: intent,
            places: places,
            days: days,
            maxStopsPerDay: constraints.pace.maxStopsPerDay
        )
        guard !selectedPlaces.isEmpty else { return nil }

        let orderedPlaces = nearestNeighborOrder(selectedPlaces)
        var groupedPlaces = groups(orderedPlaces, requestedDays: days)
        let mode = constraints.transportMode ?? (selectedPlaces.count > 3 ? .driving : .walking)
        var travelLegs: [TripTravelLeg] = []
        for index in groupedPlaces.indices where groupedPlaces[index].count >= 2 {
            guard let dayPlan = try? await routeService.optimizedDay(groupedPlaces[index], mode: mode),
                  Set(dayPlan.orderedPlaces.map(\.id)) == Set(groupedPlaces[index].map(\.id)) else {
                continue
            }
            groupedPlaces[index] = dayPlan.orderedPlaces
            travelLegs.append(contentsOf: dayPlan.legs)
        }

        return response(
            intent: intent,
            constraints: constraints,
            constraintPlanner: constraintPlanner,
            selectedPlaces: selectedPlaces,
            groupedPlaces: groupedPlaces,
            routeOrderPlaces: travelLegs.isEmpty ? orderedPlaces : groupedPlaces.flatMap { $0 },
            travelLegs: travelLegs,
            outputLanguage: outputLanguage
        )
    }

    private func response(
        intent: TripPlanningIntent,
        constraints: ItineraryConstraints,
        constraintPlanner: ItineraryConstraintPlanner,
        selectedPlaces: [Place],
        groupedPlaces: [[Place]],
        routeOrderPlaces: [Place],
        travelLegs: [TripTravelLeg],
        outputLanguage: AppLanguage
    ) -> SaveAIResponse {
        let itineraryDays = groupedPlaces.enumerated().map { index, places in
            let scheduled = constraintPlanner.schedule(
                places,
                constraints: constraints,
                outputLanguage: outputLanguage
            )
            let stops = scheduled.map { item in
                ItineraryStop(
                    id: UUID(),
                    placeId: item.place.id.uuidString,
                    placeState: .confirmedMapStamp,
                    placeName: item.place.name,
                    time: item.time,
                    duration: item.duration,
                    note: item.note,
                    sourceSummary: outputLanguage.localized(
                        english: "Confirmed Map Stamp from your Savvy memory.",
                        traditionalChinese: "來自你的 Savvy 記憶，已確認為地圖章。",
                        simplifiedChinese: "来自你的 Savvy 记忆，已确认为地图章。",
                        japanese: "あなたの Savvy 記憶にある確認済みマップスタンプです。",
                        korean: "Savvy 기억에 저장된 확인 완료 맵 스탬프입니다."
                    ),
                    risks: [.hoursUnknown, .bookingUnknown]
                )
            }
            return ItineraryDay(
                dayNumber: index + 1,
                label: dayLabel(index + 1, outputLanguage: outputLanguage),
                stops: stops,
                health: tripHealth(
                    for: stops,
                    savedPlaces: places,
                    dayNumber: index + 1,
                    maxStopsPerDay: constraints.pace.maxStopsPerDay,
                    outputLanguage: outputLanguage
                )
            )
        }
        let health = overallTripHealth(for: itineraryDays, outputLanguage: outputLanguage)

        let placeIds = routeOrderPlaces.map { $0.id.uuidString }
        let transportMode = constraints.transportMode ?? (selectedPlaces.count > 3 ? .driving : .walking)
        return SaveAIResponse(
            componentType: .tripItinerary,
            title: title(for: intent.rawMessage, dayCount: itineraryDays.count, outputLanguage: outputLanguage),
            placeIds: placeIds,
            navigationPlaceId: nil,
            transportMode: transportMode,
            itineraryDays: itineraryDays,
            tripHealth: health,
            messageText: nil,
            mapAction: MapActionData(
                type: .showRoute,
                placeIds: placeIds,
                lat: nil,
                lng: nil,
                span: nil,
                transportMode: transportMode
            ),
            aiMessage: planningMessage(for: intent.rawMessage, selectedPlaces: selectedPlaces, outputLanguage: outputLanguage),
            // When we sized the trip ourselves, the same choices that used to
            // block the plan now ride along with it as one-tap reshapes.
            followUpChoices: intent.days == nil
                ? clarificationChoices(for: intent.rawMessage, outputLanguage: outputLanguage)
                : [],
            travelLegs: travelLegs
        )
    }

    func isItineraryRequest(_ message: String) -> Bool {
        let normalized = message.lowercased()
        let keywords = [
            "plan", "itinerary", "trip", "route", "schedule", "organize",
            "weekend", "行程", "規劃", "规划", "旅程", "路線", "路线", "安排",
            "怎麼排", "怎么排", "half day", "half-day", "半日", "半天"
        ]
        return keywords.contains { normalized.contains($0) }
    }

    // MARK: - Intent

    private func requestedDayCount(from message: String) -> Int? {
        let normalized = message.lowercased()
        let patterns = [
            #"(\d+)\s*[- ]?\s*days?"#,
            #"(\d+)\s*[- ]?\s*day"#,
            #"(\d+)\s*[天日]"#
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: normalized),
               let value = Int(normalized[range]) {
                return max(1, min(value, 7))
            }
        }

        if normalized.contains("half day") || normalized.contains("half-day") || normalized.contains("半日") || normalized.contains("半天") {
            return 1
        }

        let englishDayCounts: [(String, Int)] = [
            ("one day", 1), ("single day", 1), ("a day", 1), ("day trip", 1), ("two days", 2), ("three days", 3),
            ("four days", 4), ("five days", 5), ("six days", 6), ("seven days", 7)
        ]
        if let count = englishDayCounts.first(where: { normalized.contains($0.0) })?.1 {
            return count
        }

        if normalized.contains("weekend") {
            return 2
        }
        if normalized.contains(" day") {
            return 1
        }

        let chineseDayCounts: [(String, Int)] = [
            ("一天", 1), ("一日", 1),
            ("兩天", 2), ("两天", 2), ("二天", 2), ("二日", 2),
            ("三天", 3), ("三日", 3),
            ("四天", 4), ("四日", 4),
            ("五天", 5), ("五日", 5),
            ("六天", 6), ("六日", 6),
            ("七天", 7), ("七日", 7)
        ]
        if let count = chineseDayCounts.first(where: { normalized.contains($0.0) })?.1 {
            return count
        }

        return nil
    }

    private func clarificationChoices(for message: String, outputLanguage: AppLanguage) -> [SaveSearchFollowUpChoice] {
        let hint = TripDestinationScope.destinationHint(from: message)
        switch outputLanguage {
        case .traditionalChinese:
            let destination = hint ?? "這趟"
            return [
                SaveSearchFollowUpChoice(
                    id: "trip-one-day",
                    label: "\(destination) 1 天",
                    prompt: "規劃\(destination) 1 天輕鬆行程",
                    systemImage: "sun.max"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-three-days",
                    label: "\(destination) 3 天",
                    prompt: "規劃\(destination) 3 天吃喝加景點",
                    systemImage: "calendar"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-weekend",
                    label: "週末輕鬆",
                    prompt: "規劃\(destination)週末輕鬆行程",
                    systemImage: "sparkles"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-food-activity",
                    label: "吃喝 + 景點",
                    prompt: "規劃\(destination) 2 天吃喝加景點行程",
                    systemImage: "fork.knife.circle"
                )
            ]
        case .simplifiedChinese:
            let destination = hint ?? "这趟"
            return [
                SaveSearchFollowUpChoice(
                    id: "trip-one-day",
                    label: "\(destination) 1 天",
                    prompt: "规划\(destination) 1 天轻松行程",
                    systemImage: "sun.max"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-three-days",
                    label: "\(destination) 3 天",
                    prompt: "规划\(destination) 3 天美食加景点",
                    systemImage: "calendar"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-weekend",
                    label: "周末轻松",
                    prompt: "规划\(destination)周末轻松行程",
                    systemImage: "sparkles"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-food-activity",
                    label: "美食 + 景点",
                    prompt: "规划\(destination) 2 天美食加景点行程",
                    systemImage: "fork.knife.circle"
                )
            ]
        case .japanese:
            let destinationPrefix = hint.map { "\($0) " } ?? ""
            let promptPrefix = hint.map { "\($0)の" } ?? ""
            return [
                SaveSearchFollowUpChoice(
                    id: "trip-one-day",
                    label: "\(destinationPrefix)1日",
                    prompt: "\(promptPrefix)ゆったり1日プランを作成して",
                    systemImage: "sun.max"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-three-days",
                    label: "\(destinationPrefix)3日間",
                    prompt: "\(promptPrefix)グルメと観光の3日間プランを作成して",
                    systemImage: "calendar"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-weekend",
                    label: "週末ゆったり",
                    prompt: "\(promptPrefix)ゆったり週末プランを作成して",
                    systemImage: "sparkles"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-food-activity",
                    label: "グルメ + 観光",
                    prompt: "\(promptPrefix)グルメと観光の2日間プランを作成して",
                    systemImage: "fork.knife.circle"
                )
            ]
        case .korean:
            let destinationPrefix = hint.map { "\($0) " } ?? ""
            return [
                SaveSearchFollowUpChoice(
                    id: "trip-one-day",
                    label: "\(destinationPrefix)1일",
                    prompt: "\(destinationPrefix)여유로운 1일 일정 짜줘",
                    systemImage: "sun.max"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-three-days",
                    label: "\(destinationPrefix)3일",
                    prompt: "\(destinationPrefix)맛집과 명소 3일 일정 짜줘",
                    systemImage: "calendar"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-weekend",
                    label: "주말 여유롭게",
                    prompt: "\(destinationPrefix)여유로운 주말 일정 짜줘",
                    systemImage: "sparkles"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-food-activity",
                    label: "맛집 + 명소",
                    prompt: "\(destinationPrefix)맛집과 명소 2일 일정 짜줘",
                    systemImage: "fork.knife.circle"
                )
            ]
        case .english:
            let destinationSuffix = hint.map { " \($0)" } ?? ""
            return [
                SaveSearchFollowUpChoice(
                    id: "trip-one-day",
                    label: "1 day",
                    prompt: "Plan a relaxed 1 day\(destinationSuffix) itinerary.",
                    systemImage: "sun.max"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-three-days",
                    label: "3 days",
                    prompt: "Plan a 3 day\(destinationSuffix) itinerary with food and activities.",
                    systemImage: "calendar"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-weekend",
                    label: "Weekend",
                    prompt: "Plan a relaxed weekend\(destinationSuffix) itinerary.",
                    systemImage: "sparkles"
                ),
                SaveSearchFollowUpChoice(
                    id: "trip-food-activity",
                    label: "Food + sights",
                    prompt: "Plan a 2 day\(destinationSuffix) itinerary with food and sights.",
                    systemImage: "fork.knife.circle"
                )
            ]
        }
    }

    // MARK: - Selection

    /// Fills the intent from wording alone — the floor an LLM extractor
    /// improves on, and the fallback when one is unavailable or times out.
    func deterministicIntent(from message: String) -> TripPlanningIntent {
        TripPlanningIntent(
            days: requestedDayCount(from: message),
            searchTerms: tokens(from: normalize(message)),
            rawMessage: message
        )
    }

    private func selectedPlaces(
        for intent: TripPlanningIntent,
        places: [Place],
        days: Int,
        maxStopsPerDay: Int = 5
    ) -> [Place] {
        let candidates = places.map { Candidate(place: $0, score: relevanceScore(for: $0, intent: intent)) }
        let positive = candidates.filter { $0.score > 0 }
        // A named place or region that matches nothing must refuse rather than
        // plan somewhere else. Only a request with no specific ask may fall
        // through to "plan from everything".
        if positive.isEmpty, intent.hasSpecificRequest {
            return []
        }
        let maxStops = max(3, days * maxStopsPerDay)

        if !positive.isEmpty {
            return savedMemoryPlanAnchoredByPositiveMatches(
                positive: positive,
                allCandidates: candidates,
                days: days,
                maxStops: maxStops
            )
        }

        return reasonableSelection(
            from: candidates,
            days: days,
            maxStops: maxStops
        )
    }

    private func savedMemoryPlanAnchoredByPositiveMatches(
        positive: [Candidate],
        allCandidates: [Candidate],
        days: Int,
        maxStops: Int
    ) -> [Place] {
        let anchors = positive
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.place.createdAt > rhs.place.createdAt
            }
        guard let primaryAnchor = anchors.first?.place else { return [] }

        let anchorIDs = Set(anchors.map(\.place.id))
        let nearbySaved = allCandidates
            .filter { !anchorIDs.contains($0.place.id) }
            .filter { distance(from: primaryAnchor, to: $0.place) <= Self.nearbyAnchorDistanceThresholdMeters }
            .sorted { lhs, rhs in
                let leftDistance = distance(from: primaryAnchor, to: lhs.place)
                let rightDistance = distance(from: primaryAnchor, to: rhs.place)
                if leftDistance != rightDistance { return leftDistance < rightDistance }
                return lhs.place.createdAt > rhs.place.createdAt
            }

        return reasonableSelection(
            from: anchors + nearbySaved,
            days: days,
            maxStops: maxStops
        )
    }

    private func reasonableSelection(
        from candidates: [Candidate],
        days: Int,
        maxStops: Int
    ) -> [Place] {
        let ranked = rankedCandidates(candidates)
        let activities = ranked.filter { isActivity($0.place) }

        // A day realistically holds one lunch + one dinner, one cafe, and one
        // bar. Without these caps a food-heavy vault turned every slot into a
        // meal; extra saved food stays in the vault for another trip.
        var remainingMealBudget: [PlaceCategory: Int] = [
            .food: 2 * days,
            .cafe: 1 * days,
            .bar: 1 * days,
        ]
        var selected: [Candidate] = []
        var selectedIDs = Set<UUID>()

        func take(_ candidate: Candidate) {
            guard !selectedIDs.contains(candidate.place.id) else { return }
            if let budget = remainingMealBudget[candidate.place.category] {
                guard budget > 0 else { return }
                remainingMealBudget[candidate.place.category] = budget - 1
            }
            selected.append(candidate)
            selectedIDs.insert(candidate.place.id)
        }

        // Roughly half of each day goes to non-meal activities when the vault
        // has them, instead of one token attraction for the whole trip.
        let targetActivityCount = min(activities.count, max(days, maxStops / 2))
        for candidate in activities where selected.count < targetActivityCount {
            take(candidate)
        }
        for candidate in ranked where selected.count < maxStops {
            take(candidate)
        }

        return rankedCandidates(selected).map(\.place)
    }

    private func rankedCandidates(_ candidates: [Candidate]) -> [Candidate] {
        candidates.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.place.createdAt > rhs.place.createdAt
        }
    }

    private func isActivity(_ place: Place) -> Bool {
        place.category == .attraction || place.category == .shopping
    }

    private func hasSpecificPlanningConstraint(_ message: String) -> Bool {
        !tokens(from: normalize(message)).isEmpty
    }

    private func relevanceScore(for place: Place, intent: TripPlanningIntent) -> Int {
        let normalized = normalize(intent.rawMessage)
        let searchable = normalize("\(place.name) \(place.address) \(place.category.rawValue) \(place.category.displayName)")
        let tokens = intent.searchTerms
        var score = 0

        let normalizedName = normalize(place.name)
        if !normalizedName.isEmpty, normalized.contains(normalizedName) {
            score += 8
        }

        for token in tokens where searchable.contains(token) {
            score += place.name.lowercased().contains(token) ? 5 : 3
        }

        score += locationAliasScore(for: searchable, tokens: tokens)

        if categoryAliases(for: place.category).contains(where: { normalized.contains($0) }) {
            score += 4
        }

        if place.status == .visited {
            score -= 1
        }

        return score
    }

    private func tokens(from normalized: String) -> [String] {
        let stopWords: Set<String> = [
            "plan", "itinerary", "trip", "route", "schedule", "organize", "show",
            "my", "the", "a", "an", "to", "for", "from", "with", "and", "or",
            "day", "days", "weekend", "places", "spots", "saved",
            // Number words `requestedDayCount` already consumed. Leaving them
            // in makes "plan one day" search for a place called "one".
            "one", "two", "three", "four", "five", "six", "seven",
            "single", "half", "next", "this", "relaxed", "easy", "slow", "pace"
        ]

        // CJK quick prompts have no word boundaries. Remove the complete
        // planning phrases before splitting, so the destination stays a term.
        let planningPhrases = ["用已存地點", "已存地點", "輕鬆的一天", "輕鬆逛一天", "輕鬆", "一天"]
        let destinationText = planningPhrases.reduce(Self.strippingProductVocabulary(normalized)) {
            $0.replacingOccurrences(of: $1, with: " ")
        }
        return destinationText
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { token in
                let shortLocationTokens: Set<String> = ["la", "oc", "ny", "sf", "sd"]
                // The 3-character floor exists to drop Latin noise, but CJK
                // place names are routinely two characters — 加州, 台北, 東京,
                // 京都. Holding them to the Latin floor silently discarded the
                // region the user named, so "規劃加州 5天行程" planned some
                // other city instead of asking which anchor they meant.
                let minimumLength = Self.isCJK(token) ? 2 : 3
                return (token.count >= minimumLength || shortLocationTokens.contains(token))
                    && !stopWords.contains(token)
                    && Int(token) == nil
            }
    }

    static func isCJK(_ token: String) -> Bool {
        token.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) ||   // CJK Unified Ideographs
            (0x3400...0x4DBF).contains(scalar.value) ||   // Extension A
            (0x3040...0x30FF).contains(scalar.value)      // Hiragana / Katakana
        }
    }

    /// Savvy's own nouns, removed before tokenizing.
    ///
    /// Every token that survives tokenizing is treated as a filter a place must
    /// match, so "plan a day from my Map Stamps" — the vocabulary this app
    /// taught the user — scored `stamps` as a place name, matched nothing, and
    /// refused to plan at all. Stripping happens on the normalized string
    /// rather than the token list because CJK text has no word separators:
    /// "從我的地圖章規劃一天" tokenizes as a single run, so a stop-word set
    /// could never catch it.
    static let productVocabulary: [String] = [
        "map stamps", "map stamp", "mapstamps", "mapstamp",
        "stamps", "stamp", "sav-e", "save", "savee",
        "memories", "memory", "clues", "clue", "vault",
        "地圖章", "地圖", "收藏", "記憶", "線索", "行程", "規劃", "安排",
    ]

    static func strippingProductVocabulary(_ normalized: String) -> String {
        productVocabulary.reduce(normalized) { text, noun in
            text.replacingOccurrences(of: noun, with: " ")
        }
    }

    private func normalize(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "臺", with: "台")
    }

    private func locationAliasScore(for searchable: String, tokens: [String]) -> Int {
        let aliases: [String: [String]] = [
            "la": ["los angeles"],
            "oc": ["orange county", "irvine", "anaheim", "costa mesa", "newport beach", "westminster"],
            "ny": ["new york"],
            "sf": ["san francisco"],
            "sd": ["san diego"]
        ]

        return tokens.reduce(0) { score, token in
            guard let expansions = aliases[token],
                  expansions.contains(where: { searchable.contains($0) }) else {
                return score
            }
            return score + 4
        }
    }

    private func categoryAliases(for category: PlaceCategory) -> [String] {
        switch category {
        case .food: return ["food", "restaurant", "restaurants", "eat", "eats", "lunch", "dinner", "美食", "餐廳"]
        case .cafe: return ["cafe", "coffee", "breakfast", "brunch", "咖啡"]
        case .bar: return ["bar", "drink", "drinks", "night", "cocktail", "酒吧"]
        case .attraction: return ["attraction", "attractions", "sight", "sights", "museum", "park", "景點"]
        case .stay: return ["stay", "hotel", "hotels", "resort", "住宿", "飯店"]
        case .shopping: return ["shopping", "shop", "shops", "market", "mall", "購物"]
        }
    }

    // MARK: - Grouping and ordering

    private func nearestNeighborOrder(_ places: [Place]) -> [Place] {
        guard places.count > 1 else { return places }

        var remaining = places
        let startIndex = remaining.indices.min { lhs, rhs in
            let left = remaining[lhs]
            let right = remaining[rhs]
            if left.longitude != right.longitude { return left.longitude < right.longitude }
            return left.latitude > right.latitude
        } ?? remaining.startIndex

        var ordered = [remaining.remove(at: startIndex)]
        while let current = ordered.last, !remaining.isEmpty {
            let nextIndex = remaining.indices.min { lhs, rhs in
                distance(from: current, to: remaining[lhs]) < distance(from: current, to: remaining[rhs])
            } ?? remaining.startIndex
            ordered.append(remaining.remove(at: nextIndex))
        }
        return ordered
    }

    private func groups(_ places: [Place], requestedDays: Int) -> [[Place]] {
        let dayCount = max(1, min(requestedDays, places.count))
        let baseSize = places.count / dayCount
        let remainder = places.count % dayCount
        let targetSizes = (0..<dayCount).map { baseSize + ($0 < remainder ? 1 : 0) }
        let dailyCaps: [(category: PlaceCategory, cap: Int)] = [
            (.food, 2), (.cafe, 1), (.bar, 1),
        ]
        var days = Array(repeating: [Place](), count: dayCount)
        var assignedIDs = Set<UUID>()

        func count(_ category: PlaceCategory, in day: [Place]) -> Int {
            day.filter { $0.category == category }.count
        }

        // Selection already caps meals across the whole trip. Distributing
        // those categories first guarantees that geographic ordering cannot
        // concentrate the entire allowance into one day.
        for (category, cap) in dailyCaps {
            for place in places where place.category == category {
                guard let dayIndex = days.indices
                    .filter({ days[$0].count < targetSizes[$0] && count(category, in: days[$0]) < cap })
                    .min(by: { lhs, rhs in
                        let leftCategoryCount = count(category, in: days[lhs])
                        let rightCategoryCount = count(category, in: days[rhs])
                        if leftCategoryCount != rightCategoryCount {
                            return leftCategoryCount < rightCategoryCount
                        }
                        if days[lhs].count != days[rhs].count {
                            return days[lhs].count < days[rhs].count
                        }
                        return lhs < rhs
                    }) else {
                    assertionFailure("Trip-wide meal caps must fit into daily caps")
                    continue
                }
                days[dayIndex].append(place)
                assignedIDs.insert(place.id)
            }
        }

        for place in places where !assignedIDs.contains(place.id) {
            guard let dayIndex = days.indices
                .filter({ days[$0].count < targetSizes[$0] })
                .min(by: { lhs, rhs in
                    let leftActivities = days[lhs].filter(isActivity).count
                    let rightActivities = days[rhs].filter(isActivity).count
                    if leftActivities != rightActivities { return leftActivities < rightActivities }
                    if days[lhs].count != days[rhs].count { return days[lhs].count < days[rhs].count }
                    return lhs < rhs
                }) else {
                assertionFailure("Balanced day targets must fit every selected place")
                continue
            }
            days[dayIndex].append(place)
        }

        return days.map(nearestNeighborOrder)
    }

    private func distance(from lhs: Place, to rhs: Place) -> CLLocationDistance {
        CLLocation(latitude: lhs.latitude, longitude: lhs.longitude)
            .distance(from: CLLocation(latitude: rhs.latitude, longitude: rhs.longitude))
    }

    private func dayLabel(_ dayNumber: Int, outputLanguage: AppLanguage) -> String {
        outputLanguage.localized(
            english: "Day \(dayNumber)",
            traditionalChinese: "第 \(dayNumber) 天",
            simplifiedChinese: "第 \(dayNumber) 天",
            japanese: "\(dayNumber)日目",
            korean: "\(dayNumber)일차"
        )
    }

    private func title(for message: String, dayCount: Int, outputLanguage: AppLanguage) -> String {
        if dayCount == 1 {
            return outputLanguage.localized(
                english: "Savvy Day Plan",
                traditionalChinese: "Savvy 一日行程",
                simplifiedChinese: "Savvy 一日行程",
                japanese: "Savvy 1日プラン",
                korean: "Savvy 하루 일정"
            )
        }
        return outputLanguage.localized(
            english: "Savvy \(dayCount)-Day Plan",
            traditionalChinese: "Savvy \(dayCount) 天行程",
            simplifiedChinese: "Savvy \(dayCount) 天行程",
            japanese: "Savvy \(dayCount)日間プラン",
            korean: "Savvy \(dayCount)일 일정"
        )
    }

    private func planningMessage(for message: String, selectedPlaces: [Place], outputLanguage: AppLanguage) -> String {
        var notes = [
            outputLanguage.localized(
                english: "I drafted this from your saved Map Stamps first.",
                traditionalChinese: "我先用你已確認的地圖章排出一版行程。",
                simplifiedChinese: "我先用你已确认的地图章排出一版行程。",
                japanese: "まず保存済みのマップスタンプから下書きを作成しました。",
                korean: "먼저 저장된 맵 스탬프를 바탕으로 초안을 만들었어요."
            )
        ]
        if !hasExplicitDayCount(message) {
            notes.append(outputLanguage.localized(
                english: "Tell me how many days and your style if you want me to reshape it.",
                traditionalChinese: "如果要我重排，可以告訴我天數和想要的風格。",
                simplifiedChinese: "如果需要重新调整，可以告诉我天数和想要的风格。",
                japanese: "組み直したい場合は、日数や好みのスタイルを教えてください。",
                korean: "다시 조정하고 싶다면 일수와 원하는 스타일을 알려 주세요."
            ))
        }
        let categories = Set(selectedPlaces.map(\.category))
        if categories.isSubset(of: [.food, .cafe, .bar]) {
            notes.append(outputLanguage.localized(
                english: "You mostly saved food/drink stops. Any public activity candidate stays separate and needs your approval.",
                traditionalChinese: "你目前多半存的是吃喝點；公開景點候選會分開標記，並由你核准後才加入。",
                simplifiedChinese: "你目前大多保存的是餐饮地点；公开景点候选会单独标出，待你批准后再加入。",
                japanese: "保存済みの場所は飲食が中心です。公開アクティビティ候補は分けて表示され、承認後にのみ追加されます。",
                korean: "저장된 장소가 대부분 식음료 위주예요. 공개 활동 후보는 따로 표시되며 승인 후에만 추가됩니다."
            ))
        } else if !categories.contains(.attraction) {
            notes.append(outputLanguage.localized(
                english: "This draft has no saved attractions yet. Public activity candidates stay separate and need your approval.",
                traditionalChinese: "這版還沒有已存景點；公開景點候選會與地圖章分開，並由你核准後才加入。",
                simplifiedChinese: "这版还没有已保存的景点；公开景点候选会与地图章分开显示，待你批准后再加入。",
                japanese: "この下書きには保存済みの観光スポットがまだありません。公開アクティビティ候補はマップスタンプと分けて表示され、承認後にのみ追加されます。",
                korean: "이 초안에는 아직 저장된 명소가 없어요. 공개 활동 후보는 맵 스탬프와 구분되어 표시되며 승인 후에만 추가됩니다."
            ))
        }
        return notes.joined(separator: " ")
    }

    private func hasExplicitDayCount(_ message: String) -> Bool {
        requestedDayCount(from: message) != nil
    }

    // MARK: - Trip Judge

    func tripHealth(
        for stops: [ItineraryStop],
        savedPlaces: [Place] = [],
        dayNumber: Int,
        maxStopsPerDay: Int,
        outputLanguage: AppLanguage
    ) -> TripHealth {
        let dayId = "day-\(dayNumber)"
        var warnings: [TripWarning] = []
        var gaps: [TripGap] = []

        if stops.count > maxStopsPerDay {
            warnings.append(TripWarning(
                id: "\(dayId)-too-many-stops",
                type: .tooManyStops,
                severity: .medium,
                message: outputLanguage.localized(
                    english: "This day has \(stops.count) stops; make it less rushed before committing.",
                    traditionalChinese: "這天有 \(stops.count) 站；確認前建議排鬆一點。",
                    simplifiedChinese: "这一天有 \(stops.count) 站；确认前建议安排得更宽松一些。",
                    japanese: "この日は \(stops.count) 件入っています。確定前にもう少しゆとりを持たせるのがおすすめです。",
                    korean: "이날은 장소가 \(stops.count)곳이에요. 확정 전에 조금 더 여유롭게 줄여 보세요."
                ),
                dayId: dayId,
                affectedBlockIds: stops.map(\.id.uuidString)
            ))
        }

        if stops.contains(where: { $0.risks.contains(.hoursUnknown) }) {
            warnings.append(TripWarning(
                id: "\(dayId)-hours-unknown",
                type: .hoursUnknown,
                severity: .low,
                message: outputLanguage.localized(
                    english: "Opening hours are not verified for every stop.",
                    traditionalChinese: "不是每一站都已確認營業時間。",
                    simplifiedChinese: "并非每一站都已核实营业时间。",
                    japanese: "すべてのスポットで営業時間が確認できているわけではありません。",
                    korean: "모든 장소의 영업시간이 확인된 것은 아닙니다."
                ),
                dayId: dayId,
                affectedBlockIds: stops.filter { $0.risks.contains(.hoursUnknown) }.map(\.id.uuidString)
            ))
        }

        let categoriesByID = Dictionary(savedPlaces.map { ($0.id.uuidString, $0.category) }, uniquingKeysWith: { first, _ in first })
        func category(of stop: ItineraryStop) -> PlaceCategory? {
            stop.placeId.flatMap { categoriesByID[$0] } ?? stop.mapCandidate?.category
        }
        func hasMeal(in window: Range<Int>) -> Bool {
            stops.contains { stop in
                guard let type = category(of: stop), [.food, .bar].contains(type),
                      let time = stop.time.flatMap(TripClock.minutes(fromDisplay:)) else { return false }
                return window.contains(time)
            }
        }

        if !hasMeal(in: (11 * 60)..<(15 * 60)) {
            gaps.append(TripGap(
                id: "\(dayId)-missing-lunch",
                type: .missingLunch,
                dayId: dayId,
                severity: .medium,
                message: outputLanguage.localized(
                    english: "Lunch is not clearly covered.",
                    traditionalChinese: "午餐還沒有明確安排。",
                    simplifiedChinese: "午餐还没有明确安排。",
                    japanese: "昼食の予定がまだはっきり決まっていません。",
                    korean: "점심 식사 일정이 아직 명확하지 않아요."
                )
            ))
        }

        if !hasMeal(in: (17 * 60)..<(22 * 60)) {
            gaps.append(TripGap(
                id: "\(dayId)-missing-dinner",
                type: .missingDinner,
                dayId: dayId,
                severity: .medium,
                message: outputLanguage.localized(
                    english: "Dinner is not clearly covered.",
                    traditionalChinese: "晚餐還沒有明確安排。",
                    simplifiedChinese: "晚餐还没有明确安排。",
                    japanese: "夕食の予定がまだはっきり決まっていません。",
                    korean: "저녁 식사 일정이 아직 명확하지 않아요."
                )
            ))
        }

        if !stops.contains(where: { stop in
            guard let type = category(of: stop) else { return false }
            return [.attraction, .shopping].contains(type)
        }) {
            gaps.append(TripGap(
                id: "\(dayId)-missing-afternoon-activity",
                type: .missingAfternoonActivity,
                dayId: dayId,
                severity: .medium,
                message: outputLanguage.localized(
                    english: "There is no clear afternoon activity between meals.",
                    traditionalChinese: "兩餐之間還沒有明確的下午活動。",
                    simplifiedChinese: "两餐之间还没有明确的下午活动。",
                    japanese: "食事と食事の間に明確な午後の予定がありません。",
                    korean: "식사 사이에 명확한 오후 일정이 아직 없어요."
                )
            ))
        }

        let strengths = [
            outputLanguage.localized(
                english: "Uses confirmed saved Map Stamps first.",
                traditionalChinese: "優先使用你已確認的地圖章。",
                simplifiedChinese: "优先使用你已确认的地图章。",
                japanese: "確認済みのマップスタンプを優先して使用します。",
                korean: "확인된 맵 스탬프를 우선으로 사용합니다."
            ),
            outputLanguage.localized(
                english: "Keeps public discovery candidates labeled and approval-gated.",
                traditionalChinese: "公開探索候選會保留標記，並須由你核准。",
                simplifiedChinese: "公开探索候选会保留标记，并需经你批准。",
                japanese: "公開探索候補はラベル付きで表示し、承認制を維持します。",
                korean: "공개 추천 후보는 별도로 표시되며 승인 후에만 반영됩니다."
            )
        ]

        return TripHealth.scored(strengths: strengths, warnings: warnings, gaps: gaps)
    }

    func overallTripHealth(for days: [ItineraryDay], outputLanguage: AppLanguage) -> TripHealth {
        TripHealth.aggregating(days, strengths: [
            outputLanguage.localized(
                english: "Builds from saved Map Stamps and labels public discovery separately.",
                traditionalChinese: "從已存地圖章生成，並將公開探索分開標記。",
                simplifiedChinese: "基于已保存地图章生成，并将公开探索单独标出。",
                japanese: "保存済みのマップスタンプから構成し、公開スポットは分けて表示します。",
                korean: "저장된 맵 스탬프로 구성하며 공개 추천은 별도로 표시합니다."
            ),
            outputLanguage.localized(
                english: "Each stop keeps its source state visible.",
                traditionalChinese: "每一站都保留來源狀態標籤。",
                simplifiedChinese: "每一站都保留来源状态标签。",
                japanese: "すべてのスポットで出典ステータスを表示します。",
                korean: "모든 장소에 출처 상태가 표시됩니다."
            )
        ])
    }

}
