import XCTest
@testable import SAVE

@MainActor
final class SavePlanAgentTests: XCTestCase {
    func testInitialProviderOutageDoesNotClaimAnExistingDraft() {
        let message = SavePlanAgent.failureMessage(
            for: SAVEGeminiTransportError.upstreamStatus(429), hasDraft: false, language: .traditionalChinese)
        XCTAssertTrue(message.contains("規劃服務暫時無法使用"))
        XCTAssertTrue(message.contains("你輸入的訊息已保留"))
        XCTAssertFalse(message.contains("草稿"))
        XCTAssertFalse(message.contains("調整"))
    }

    func testProviderOutagePreservesExistingDraftMessage() {
        let message = SavePlanAgent.failureMessage(
            for: SAVEGeminiTransportError.upstreamStatus(503), hasDraft: true, language: .english)
        XCTAssertTrue(message.contains("planning service is temporarily unavailable"))
        XCTAssertTrue(message.contains("Your draft and message are kept"))
    }

    func testMissingModelsReportServiceFailureAndPreserveOnlyExistingState() {
        for language in AppLanguage.allCases {
            for hasDraft in [false, true] {
                let message = SavePlanAgent.failureMessage(
                    for: SAVEGeminiTransportError.upstreamStatus(404), hasDraft: hasDraft, language: language)
                XCTAssertTrue(message.contains(language.localized(
                    english: "planning service is temporarily unavailable",
                    traditionalChinese: "規劃服務暫時無法使用",
                    simplifiedChinese: "规划服务暂时不可用",
                    japanese: "プラン作成サービスは一時的に利用できません",
                    korean: "일정 계획 서비스를 일시적으로 이용할 수 없어요")))
                XCTAssertTrue(message.hasSuffix(language.localized(
                    english: hasDraft ? "Your draft and message are kept." : "Your message is kept.",
                    traditionalChinese: hasDraft ? "原本草稿和你輸入的訊息都已保留。" : "你輸入的訊息已保留。",
                    simplifiedChinese: hasDraft ? "原有草稿和你输入的消息都已保留。" : "你输入的消息已保留。",
                    japanese: hasDraft ? "元の下書きとメッセージは保持されています。" : "入力したメッセージは保持されています。",
                    korean: hasDraft ? "기존 초안과 입력하신 메시지는 그대로 유지되었어요." : "입력하신 메시지는 그대로 유지되었어요.")))
            }
        }
    }

    func testPlanFailureDistinguishesConnectionAndInvalidProposal() {
        let network = SavePlanAgent.failureMessage(
            for: URLError(.notConnectedToInternet), hasDraft: false, language: .traditionalChinese)
        XCTAssertTrue(network.contains("檢查網路連線"))
        let invalid = SavePlanAgent.failureMessage(
            for: SavePlanAgentValidationError("synthetic invalid proposal"), hasDraft: false, language: .traditionalChinese)
        XCTAssertTrue(invalid.contains("沒能完成規劃"))
        XCTAssertFalse(invalid.contains("調整"))
        XCTAssertFalse(invalid.contains("synthetic"))
        let edit = SavePlanAgent.failureMessage(
            for: SavePlanAgentValidationError("synthetic invalid proposal"), hasDraft: true, language: .traditionalChinese)
        XCTAssertTrue(edit.contains("沒能完成調整"))
        XCTAssertTrue(edit.contains("原本草稿"))
    }

    private func place(_ name: String, area: String = "Taipei", category: PlaceCategory = .attraction) -> Place {
        Place(id: UUID(), name: name, address: area, latitude: 25.04, longitude: 121.54,
              category: category, status: .wantToGo, sourcePlatform: .other, createdAt: Date())
    }
    private func decision(_ days: [[Place]]) -> SavePlanAgentDecision {
        .init(action: "draft", message: "先排好草稿。", area: "Taipei", days: days.count, pace: "balanced",
              transport: "walking", assumptions: ["未指定步調，先適中安排"],
              changedDays: days.enumerated().map { index, places in
                .init(day: index + 1, stops: places.enumerated().map { offset, place in
                    .init(ref: "s:" + place.id.uuidString, start: 600 + offset * 120, duration: 60)
                })
              })
    }
    private func validate(_ action: SavePlanAgentDecision, places: [Place], candidates: [SaveMapCandidate] = [],
                          previous: SavePlanAgentResult? = nil, anchor: UUID? = nil) throws -> SavePlanAgentResult {
        try SavePlanAgent.validate(action, request: previous?.request, draft: previous?.draft,
            inventory: .init(savedPlaces: places, candidates: candidates, draft: previous?.draft, anchorID: anchor),
            anchorID: anchor, language: .traditionalChinese)
    }
    private func json(_ action: SavePlanAgentDecision) throws -> String {
        String(decoding: try JSONEncoder().encode(action), as: UTF8.self)
    }
    private func agent(_ generate: @escaping SavePlanAgent.Generate) -> SavePlanAgent {
        SavePlanAgent(generate: generate, checkTravel: { draft, _, _ in draft }, search: { _, _ in [] })
    }
    private func respond(_ agent: SavePlanAgent, places: [Place], query: String = "台北，想多玩一點",
                         previous: SavePlanAgentResult? = nil) async throws -> SavePlanAgentResult {
        try await agent.respond(query: query, history: [], request: previous?.request, draft: previous?.draft,
            savedPlaces: places, candidates: [], anchorID: nil, language: .traditionalChinese)
    }

    func testFirstTurnReachesModelWithoutPaceOrClockQuestionnaire() async throws {
        let a = place("Museum")
        var calls = 0
        let response = try json(decision([[a]]))
        let result = try await respond(agent { prompt in
            calls += 1
            XCTAssertTrue(prompt.contains("台北，想多玩一點"))
            return response
        }, places: [a])
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(result.draft?.placeIds, [a.id.uuidString])
        XCTAssertTrue(result.message.contains("這版先採用"))
    }

    func testLocalDayEditPreservesOtherDayExactlyAndChangesActualStops() throws {
        let a = place("Museum"), b = place("Garden"), c = place("Cafe", category: .cafe)
        let first = try validate(decision([[a], [b, c]]), places: [a, b, c])
        var patch = decision([[a], [c]])
        patch.changedDays?.removeFirst()
        let result = try validate(patch, places: [a, b, c], previous: first)
        XCTAssertEqual(result.draft?.itineraryDays[0], first.draft?.itineraryDays[0])
        XCTAssertEqual(result.draft?.itineraryDays[1].stops.map(\.placeId), [c.id.uuidString])
        XCTAssertFalse(result.draft?.placeIds.contains(b.id.uuidString) ?? true)
        XCTAssertEqual(c.name, "Cafe")
    }

    func testRetainedManuallyReorderedDayRequiresExplicitRepair() async throws {
        let a = place("Museum"), b = place("Garden"), c = place("Cafe")
        var first = try validate(decision([[a, b], [c]]), places: [a, b, c])
        let original = try XCTUnwrap(first.draft)
        var canvas = TripCanvasDraft(days: original.itineraryDays)
        canvas.moveStopEarlier(original.itineraryDays[0].stops[1].id)
        first.draft = original.replacingItineraryDays(canvas.visibleDays, tripHealth: original.tripHealth)
        var patch = decision([[a, b], [c]])
        patch.changedDays?.removeFirst()
        let invalid = try json(patch)
        let repaired = try json(decision([[b, a], [c]]))
        var calls = 0
        let result = try await respond(agent { prompt in
            calls += 1
            if calls == 1 { return invalid }
            XCTAssertTrue(prompt.contains("Day 1 has overlapping/out-of-window stops"))
            return repaired
        }, places: [a, b, c], previous: first)
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(result.draft?.itineraryDays[0].stops.map(\.placeId), [b.id.uuidString, a.id.uuidString])
        XCTAssertEqual(result.draft?.itineraryDays[0].stops.map(\.time), ["10:00 AM", "12:00 PM"])
    }

    func testRetainedDayRejectsInvalidDurationWindowClockAndPace() throws {
        let a = place("Museum"), b = place("Garden")
        let first = try validate(decision([[a], [b]]), places: [a, b])
        let draft = try XCTUnwrap(first.draft)
        let stop = draft.itineraryDays[0].stops[0]
        var patch = decision([[a], [b]])
        patch.changedDays?.removeFirst()
        for (time, duration) in [("10:00 AM", 14), ("10:00 AM", 241), ("8:00 AM", 60), ("8:30 PM", 60), ("invalid", 60)] {
            let invalid = ItineraryStop(id: stop.id, placeId: stop.placeId, placeName: stop.placeName,
                                        time: time, duration: duration, note: nil)
            var days = draft.itineraryDays
            days[0] = days[0].replacingStops([invalid])
            XCTAssertThrowsError(try validate(patch, places: [a, b], previous: .init(message: first.message,
                request: first.request, draft: draft.replacingItineraryDays(days, tripHealth: draft.tripHealth))))
        }
        var days = draft.itineraryDays
        days[0] = days[0].replacingStops(Array(repeating: stop, count: 20))
        XCTAssertThrowsError(try validate(patch, places: [a, b], previous: .init(message: first.message,
            request: first.request, draft: draft.replacingItineraryDays(days, tripHealth: draft.tripHealth)))) { error in
            XCTAssertTrue(String(describing: error).contains("pace limit"))
        }
    }

    func testReplacementAndReorderingUseCanonicalPlaceIdentity() throws {
        let a = place("Museum"), b = place("Cafe A", category: .cafe), c = place("Cafe B", category: .cafe)
        let first = try validate(decision([[a, b]]), places: [a, b, c])
        let result = try validate(decision([[c, a]]), places: [a, b, c], previous: first)
        XCTAssertEqual(result.draft?.placeIds, [c.id.uuidString, a.id.uuidString])
        XCTAssertEqual(result.draft?.itineraryDays[0].stops.last?.id, first.draft?.itineraryDays[0].stops.first?.id)
    }

    func testRepeatedHotelKeepsDistinctDayIdentityAfterLaterDayPatch() throws {
        let hotel = place("Hotel", category: .stay), museum = place("Museum")
        let first = try validate(decision([[hotel], [museum, hotel]]), places: [hotel, museum])
        let original = try XCTUnwrap(first.draft)
        var patch = decision([[hotel], [museum, hotel]])
        patch.changedDays?.removeFirst()
        patch.changedDays?[0].stops[1].duration = 45
        let result = try validate(patch, places: [hotel, museum], previous: first)
        let days = try XCTUnwrap(result.draft).itineraryDays
        XCTAssertEqual(days[0], original.itineraryDays[0])
        XCTAssertEqual(days[1].stops[1].id, original.itineraryDays[1].stops[1].id)
        XCTAssertEqual(Set(days.flatMap(\.stops).map(\.id)).count, 3)
        var canvas = TripCanvasDraft(days: days)
        canvas.moveStopEarlier(days[1].stops[1].id)
        XCTAssertEqual(canvas.visibleDays[0], days[0])
        XCTAssertEqual(canvas.visibleDays[1].stops.first?.id, days[1].stops[1].id)
        canvas.skipStop(days[1].stops[1].id)
        XCTAssertEqual(canvas.visibleDays[0], days[0])
        XCTAssertEqual(canvas.visibleDays[1].stops.map(\.placeId), [museum.id.uuidString])
    }

    func testNewHotelOccurrenceCannotReuseLaterRetainedDayIdentity() throws {
        let hotel = place("Hotel", category: .stay), museum = place("Museum")
        let first = try validate(decision([[museum], [hotel]]), places: [hotel, museum])
        var patch = decision([[museum, hotel], [hotel]])
        patch.changedDays?.removeLast()
        let result = try validate(patch, places: [hotel, museum], previous: first)
        let days = try XCTUnwrap(result.draft).itineraryDays
        XCTAssertEqual(days[1], first.draft?.itineraryDays[1])
        XCTAssertNotEqual(days[0].stops[1].id, days[1].stops[0].id)
    }

    func testInvalidModelReferencesCannotBePromoted() throws {
        let a = place("Museum")
        var value = decision([[a]])
        value.changedDays?[0].stops[0].ref = "s:" + UUID().uuidString
        XCTAssertThrowsError(try validate(value, places: [a]))
        let elsewhere = place("Tokyo Museum", area: "Tokyo")
        value.changedDays?[0].stops[0].ref = "s:" + elsewhere.id.uuidString
        XCTAssertThrowsError(try validate(value, places: [a, elsewhere]))
    }

    func testTimeOverlapPaceAndDuplicateBoundariesRejectWholeAction() throws {
        let a = place("Museum"), b = place("Garden")
        var value = decision([[a, b]])
        value.changedDays?[0].stops[1].start = 630
        XCTAssertThrowsError(try validate(value, places: [a, b]))
        value = decision([[a]])
        value.endMinutes = 620
        XCTAssertThrowsError(try validate(value, places: [a]))
        value = decision([[a, a]])
        XCTAssertThrowsError(try validate(value, places: [a]))
        value = decision([[a]])
        value.startMinutes = -1
        XCTAssertThrowsError(try validate(value, places: [a]))
        value = decision([[a]])
        value.changedDays?[0].stops[0].duration = 1000
        XCTAssertThrowsError(try validate(value, places: [a]))
        let many = (1...4).map { place("Stop \($0)") }
        value = decision([many]); value.pace = "relaxed"
        XCTAssertThrowsError(try validate(value, places: many))
    }

    func testGlobalConstraintChangesCannotLeaveUnvalidatedDays() throws {
        let a = place("Museum"), b = place("Garden")
        let first = try validate(decision([[a], [b]]), places: [a, b])
        var value = decision([[a], [b]])
        value.changedDays?.removeLast()
        value.pace = "packed"
        XCTAssertThrowsError(try validate(value, places: [a, b], previous: first))
        value = decision([[a], [b]])
        value.changedDays?[1].day = 1
        XCTAssertThrowsError(try validate(value, places: [a, b]))
    }

    func testAskKeepsDraftOutOfMutationAndAnchorIsRequiredInitially() throws {
        let a = place("Museum"), b = place("Garden")
        let first = try validate(decision([[a]]), places: [a])
        let result = try validate(.init(action: "ask", message: "想改去哪個城市？"), places: [a], previous: first)
        XCTAssertNil(result.draft)
        XCTAssertEqual(first.draft?.placeIds, [a.id.uuidString])
        XCTAssertThrowsError(try validate(decision([[b]]), places: [a, b], anchor: a.id))
        XCTAssertThrowsError(try validate(decision([[b]]), places: [a, b], previous: first, anchor: a.id))
        var replacement = decision([[b]])
        replacement.releaseAnchor = true
        let later = try validate(replacement, places: [a, b], previous: first, anchor: a.id)
        XCTAssertEqual(later.draft?.placeIds, [b.id.uuidString])
        XCTAssertNil(later.request?.anchorPlaceID)
    }

    func testInitialWrongCityCannotBypassAnchorEvenWithReleaseMarker() throws {
        let anchor = place("Museum"), elsewhere = place("Tokyo Garden", area: "Tokyo")
        var action = decision([[elsewhere]])
        action.area = "Tokyo"
        for release in [false, true] {
            action.releaseAnchor = release
            XCTAssertThrowsError(try validate(action, places: [anchor, elsewhere], anchor: anchor.id))
        }
    }

    func testLocalPatchPreservesActiveAnchorWithoutReleaseMarker() throws {
        let anchor = place("Museum"), other = place("Garden")
        let first = try validate(decision([[anchor], [other]]), places: [anchor, other], anchor: anchor.id)
        var patch = decision([[anchor], [other]])
        patch.changedDays?.removeFirst()
        patch.changedDays?[0].stops[0].duration = 45
        let result = try validate(patch, places: [anchor, other], previous: first)
        XCTAssertEqual(result.request?.anchorPlaceID, anchor.id)
        XCTAssertEqual(result.draft?.itineraryDays[0], first.draft?.itineraryDays[0])
        var omission = decision([[other], []])
        XCTAssertThrowsError(try validate(omission, places: [anchor, other], previous: result))
        omission.releaseAnchor = false
        XCTAssertThrowsError(try validate(omission, places: [anchor, other], previous: result))
    }

    func testSearchReturnsGroundedUnconfirmedPlaceThroughSameValidator() async throws {
        let a = place("Museum")
        let candidate = SaveMapCandidate(id: "new-cafe", title: "Cafe", subtitle: "Nearby unsaved place", latitude: 25.041,
                                        longitude: 121.54, category: .cafe)
        let far = SaveMapCandidate(id: "far-cafe", title: "Far Cafe", subtitle: "Taipei", latitude: 26,
                                  longitude: 121.54, category: .cafe)
        let invalid = SaveMapCandidate(id: "invalid-cafe", title: "Invalid Cafe", subtitle: "Taipei", latitude: .nan,
                                      longitude: 121.54, category: .cafe)
        let search = SavePlanAgentDecision(action: "search", message: "找附近咖啡店", area: "Taipei",
                                          searchAnchor: "s:" + a.id.uuidString, searchCategories: ["cafe"])
        var proposal = decision([[a]])
        proposal.changedDays?[0].stops.append(.init(ref: "c:new-cafe", start: 750, duration: 60))
        let replies = try [json(search), json(proposal)]
        var calls = 0, searches = 0
        var runner = agent { prompt in
            defer { calls += 1 }
            if calls == 1 {
                XCTAssertTrue(prompt.contains("new-cafe"))
                XCTAssertFalse(prompt.contains("far-cafe"))
                XCTAssertFalse(prompt.contains("invalid-cafe"))
            }
            return replies[calls]
        }
        runner.search = { anchor, categories in
            searches += 1
            XCTAssertEqual(anchor.id, a.id)
            XCTAssertEqual(categories, [.cafe])
            return [candidate, far, invalid]
        }
        let result = try await respond(runner, places: [a])
        XCTAssertEqual(calls, 2); XCTAssertEqual(searches, 1)
        let stop = try XCTUnwrap(result.draft?.itineraryDays[0].stops.last)
        XCTAssertNil(stop.placeId)
        XCTAssertEqual(stop.placeState, .externalSuggestion)
        XCTAssertEqual(stop.mapCandidate, candidate)
        XCTAssertEqual(result.draft?.placeIds, [a.id.uuidString])
        proposal.changedDays?[0].stops[1].duration = 45
        let followUp = try validate(proposal, places: [a], previous: result)
        let preserved = try XCTUnwrap(followUp.draft?.itineraryDays[0].stops.last)
        XCTAssertEqual(preserved.id, stop.id)
        XCTAssertEqual(preserved.mapCandidate, candidate)
        XCTAssertEqual(preserved.placeState, .externalSuggestion)
        XCTAssertNil(preserved.placeId)
        XCTAssertEqual(preserved.duration, 45)
    }

    func testSearchPrioritizesFreshResultAtCapacityAndKeepsDraftCandidate() async throws {
        let a = place("Museum")
        let old = (0..<60).map { SaveMapCandidate(id: "old-\($0)", title: "Old \($0)", subtitle: "Taipei",
                                                latitude: 25.041, longitude: 121.54, category: .cafe) }
        let fresh = SaveMapCandidate(id: "fresh", title: "Fresh", subtitle: "", latitude: 25.042,
                                     longitude: 121.54, category: .cafe)
        var initial = decision([[a]])
        initial.changedDays?[0].stops.append(.init(ref: "c:old-0", start: 720, duration: 45))
        let first = try validate(initial, places: [a], candidates: old)
        let search = SavePlanAgentDecision(action: "search", message: "Searching", area: "Taipei",
            searchAnchor: "s:" + a.id.uuidString, searchCategories: ["cafe"])
        var proposal = initial
        proposal.changedDays?[0].stops.append(.init(ref: "c:fresh", start: 840, duration: 45))
        let replies = try [json(search), json(proposal)]
        var calls = 0
        var runner = agent { prompt in
            defer { calls += 1 }
            if calls == 1 {
                XCTAssertTrue(prompt.contains("c:fresh"))
                XCTAssertTrue(prompt.contains("c:old-0"))
            }
            return replies[calls]
        }
        runner.search = { _, _ in [fresh] }
        let result = try await runner.respond(query: "Find another cafe", history: [], request: first.request,
            draft: first.draft, savedPlaces: [a], candidates: old, anchorID: nil, language: .english)
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(result.draft?.itineraryDays[0].stops.compactMap { $0.mapCandidate?.id }, ["old-0", "fresh"])
        var inventory = SavePlanAgent.Inventory(savedPlaces: [a], candidates: old, draft: first.draft, anchorID: nil)
        inventory.prioritizeSearch([fresh], draft: first.draft)
        XCTAssertEqual(inventory.publicPlaces.count, 60)
        XCTAssertNotNil(inventory.publicPlaces["c:old-0"])
        XCTAssertNotNil(inventory.publicPlaces["c:fresh"])
    }

    func testConfirmRepeatedCandidateCanonicalizesAllOccurrencesOnly() throws {
        let anchor = place("Museum"), confirmed = place("Hotel", category: .stay)
        let hotel = SaveMapCandidate(id: "hotel", title: "Hotel", subtitle: "Taipei", latitude: 25.041,
                                     longitude: 121.54, category: .stay)
        let other = SaveMapCandidate(id: "different-hotel", title: "Hotel", subtitle: "Taipei", latitude: 25.06,
                                     longitude: 121.54, category: .stay)
        var action = decision([[anchor], [], []])
        action.changedDays?[0].stops.append(.init(ref: "c:hotel", start: 720, duration: 60))
        action.changedDays?[1].stops = [.init(ref: "c:hotel", start: 600, duration: 45)]
        action.changedDays?[2].stops = [.init(ref: "c:different-hotel", start: 600, duration: 60)]
        let first = try validate(action, places: [anchor], candidates: [hotel, other])
        let source = try XCTUnwrap(first.draft)
        var canvas = TripCanvasDraft(days: source.itineraryDays)
        canvas.confirmExternalStop(source.itineraryDays[0].stops[1].id, as: confirmed)
        let days = canvas.visibleDays
        for (day, index) in [(0, 1), (1, 0)] {
            let stop = days[day].stops[index], original = source.itineraryDays[day].stops[index]
            XCTAssertEqual(stop.id, original.id)
            XCTAssertEqual(stop.time, original.time)
            XCTAssertEqual(stop.duration, original.duration)
            XCTAssertEqual(stop.note, original.note)
            XCTAssertEqual(stop.placeId, confirmed.id.uuidString)
            XCTAssertEqual(stop.placeState, .confirmedMapStamp)
            XCTAssertFalse(stop.risks.contains(.externalSuggestion))
        }
        XCTAssertNotEqual(days[0].stops[1].id, days[1].stops[0].id)
        XCTAssertEqual(days[2], source.itineraryDays[2])
    }

    func testNearbySearchBoundsWrapLongitudeAndRejectOutsideRegion() {
        var anchor = place("Island")
        anchor.longitude = 179.99
        let near = SaveMapCandidate(id: "near", title: "Cafe", subtitle: "", latitude: anchor.latitude,
                                   longitude: -179.99, category: .cafe)
        let far = SaveMapCandidate(id: "far", title: "Cafe", subtitle: "Taipei", latitude: anchor.latitude + 0.026,
                                  longitude: 179.99, category: .cafe)
        XCTAssertTrue(SavePlanAgent.Inventory.isNearby(near, anchor: anchor))
        XCTAssertFalse(SavePlanAgent.Inventory.isNearby(far, anchor: anchor))
        let inventory = SavePlanAgent.Inventory(savedPlaces: [anchor], candidates: [near], draft: nil, anchorID: nil)
        XCTAssertTrue(inventory.matches(area: "Taipei", candidate: near))
        XCTAssertFalse(inventory.matches(area: "Tokyo", candidate: near))
    }

    func testInvalidDecisionGetsFeedbackAndBoundedRepair() async throws {
        let a = place("Museum")
        var broken = decision([[a]])
        broken.changedDays?[0].stops[0].ref = "invented"
        let outputs = try [json(broken), json(decision([[a]]))]
        var calls = 0
        let result = try await respond(agent { prompt in
            defer { calls += 1 }
            if calls == 1 { XCTAssertTrue(prompt.contains("Unknown or out-of-area")) }
            return outputs[calls]
        }, places: [a])
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(result.draft?.placeIds.count, 1)
        calls = 0
        do {
            _ = try await respond(agent { _ in calls += 1; return "garbage" }, places: [a])
            XCTFail("Malformed decisions must not succeed")
        } catch { XCTAssertEqual(calls, SavePlanAgent.maximumDecisions) }
    }

    func testRepeatedSearchIsBoundedAndNeverApplied() async throws {
        let a = place("Museum")
        let output = try json(.init(action: "search", message: "找附近", area: "Taipei",
            searchAnchor: "s:" + a.id.uuidString, searchCategories: ["cafe"]))
        var searches = 0
        var runner = agent { _ in output }
        runner.search = { _, _ in searches += 1; return [] }
        do { _ = try await respond(runner, places: [a]); XCTFail("Repeated search cannot complete a draft") }
        catch { XCTAssertEqual(searches, 1) }
    }

    func testTravelFailureFeedsRealFeedbackBackToModel() async throws {
        let a = place("Museum"), b = place("Garden")
        var calls = 0, checks = 0
        let output = try json(decision([[a, b]]))
        var runner = agent { prompt in
            calls += 1
            if calls == 2 { XCTAssertTrue(prompt.contains("Travel check rejected")) }
            return output
        }
        runner.checkTravel = { draft, _, _ in
            checks += 1
            guard checks == 1 else { return draft }
            var stops = draft.itineraryDays[0].stops
            stops[1].risks.append(.tooFarFromPrevious)
            return draft.replacingItineraryDays([draft.itineraryDays[0].replacingStops(stops)], tripHealth: nil)
        }
        let result = try await respond(runner, places: [a, b])
        XCTAssertEqual(calls, 2)
        XCTAssertFalse(result.draft!.itineraryDays[0].stops[1].risks.contains(.tooFarFromPrevious))
    }

    func testNetworkFailureAndCancellationDoNotReturnReplacementDraft() async throws {
        let a = place("Museum")
        let first = try validate(decision([[a]]), places: [a])
        do {
            _ = try await respond(agent { _ in throw URLError(.notConnectedToInternet) }, places: [a], previous: first)
            XCTFail("Network failure must not masquerade as an edit")
        } catch { XCTAssertEqual(first.draft?.placeIds, [a.id.uuidString]) }
        let task = Task { try await respond(agent { _ in
            try await Task.sleep(nanoseconds: 1_000_000_000)
            return "{}"
        }, places: [a]) }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelled result must not be returned") }
        catch { XCTAssertTrue(error is CancellationError) }
    }

    func testPromptExcludesPrivateNotesAddressesAndCoordinates() throws {
        var a = place("Museum", area: "123 Secret Road, Taipei")
        a.note = "PRIVATE-NOTE-NOT-FOR-PROVIDER"
        let inventory = SavePlanAgent.Inventory(savedPlaces: [a], candidates: [], draft: nil, anchorID: nil)
        let prompt = try SavePlanAgent.prompt(query: "Plan Taipei", history: [], request: nil, draft: nil,
            inventory: inventory, anchorID: nil, language: .english, feedback: "")
        XCTAssertFalse(prompt.contains("PRIVATE-NOTE"))
        XCTAssertFalse(prompt.contains("123 Secret Road"))
        XCTAssertFalse(prompt.contains("121.54"))
        XCTAssertFalse(prompt.contains("25.04"))
        XCTAssertTrue(prompt.contains(a.name))
        XCTAssertTrue(prompt.contains("Taipei"))
    }

    func testLargeInventoryPrioritizesRequestedAreaAndKeepsCurrentDraft() throws {
        let elsewhere = (1...100).map { place("Other \($0)", area: "Tokyo") }
        let target = place("Taipei Museum")
        let inventory = SavePlanAgent.Inventory(savedPlaces: elsewhere + [target], candidates: [], draft: nil,
                                                anchorID: nil, preferredAreas: ["Taipei"])
        XCTAssertNotNil(inventory.saved["s:" + target.id.uuidString])
        XCTAssertEqual(inventory.saved.count, 80)
        XCTAssertTrue(inventory.availableAreas.contains("Tokyo"))
    }

    func testTravelChecksOnlyChangedDayAndPreservesOtherDayDecoration() async throws {
        let a = place("Museum"), b = place("Garden"), c = place("Cafe", category: .cafe)
        var first = try validate(decision([[a, b], [c]]), places: [a, b, c])
        let draft = try XCTUnwrap(first.draft)
        var days = draft.itineraryDays
        var stops = days[0].stops
        stops[1].risks.append(.tooFarFromPrevious)
        days[0] = days[0].replacingStops(stops)
        days[0].windowNote = "Existing transfer warning"
        first.draft = draft.replacingItineraryDays(days, tripHealth: draft.tripHealth)
        let retainedLeg = TripTravelLeg(fromPlaceId: a.id.uuidString, toPlaceId: b.id.uuidString,
                                        durationMinutes: 90, distanceMeters: 6000, mode: .walking)
        first.draft?.travelLegs = [retainedLeg]
        var patch = decision([[a, b], [c]])
        patch.changedDays?[1].stops[0].duration = 45
        patch.changedDays?.removeFirst()
        let output = try json(patch)
        var checkedNumbers: [Int] = []
        var calls = 0
        var runner = agent { _ in calls += 1; return output }
        runner.checkTravel = { draft, _, _ in
            checkedNumbers = draft.itineraryDays.map(\.dayNumber)
            return draft
        }
        let result = try await respond(runner, places: [a, b, c], previous: first)
        XCTAssertTrue(result.message.contains("部分交通仍需要更多時間"))
        XCTAssertEqual(calls, 1, "A retained travel warning must not retry an unrelated day edit.")
        XCTAssertEqual(checkedNumbers, [2])
        XCTAssertEqual(result.draft?.travelLegs, [retainedLeg])
        XCTAssertEqual(result.draft?.itineraryDays[1].stops[0].duration, 45)
        XCTAssertEqual(result.draft?.itineraryDays[0], first.draft?.itineraryDays[0])
    }

    func testInventoryBoundsInvalidCoordinatesAndThinSevenDayDraft() throws {
        let a = place("Museum")
        var invalid = place("Invalid")
        invalid.latitude = .nan
        let inventory = SavePlanAgent.Inventory(savedPlaces: [a, invalid], candidates: [], draft: nil, anchorID: nil)
        XCTAssertEqual(inventory.saved.count, 1)
        let result = try validate(decision([[a], [], [], [], [], [], []]), places: [a])
        XCTAssertEqual(result.draft?.itineraryDays.count, 7)
        XCTAssertEqual(result.draft?.placeIds, [a.id.uuidString])
    }

    func testDailyCategoryCapsAndBalanceInvariants() throws {
        let foods = (1...4).map { place("Food \($0)", category: .food) }
        let cafes = (1...2).map { place("Cafe \($0)", category: .cafe) }
        let bars = (1...2).map { place("Bar \($0)", category: .bar) }
        let sights = (1...3).map { place("Sight \($0)", category: .attraction) }
        let shop = place("Market", category: .shopping)
        let all = foods + cafes + bars + sights + [shop]

        // Rejects >2 food, >1 cafe, >1 bar on a normal trip.
        XCTAssertThrowsError(try validate(decision([[foods[0], foods[1], foods[2], sights[0]]]), places: all))
        XCTAssertThrowsError(try validate(decision([[cafes[0], cafes[1], sights[0]]]), places: all))
        XCTAssertThrowsError(try validate(decision([[bars[0], bars[1], sights[0]]]), places: all))

        // Rejects all-food/drink days when unused activities exist in inventory.
        XCTAssertThrowsError(try validate(decision([[foods[0], cafes[0]]]), places: all))
        XCTAssertThrowsError(try validate(decision([[foods[0], foods[1]]]), places: all))

        // Rejects all-activity days when unused food exists in inventory.
        XCTAssertThrowsError(try validate(decision([[sights[0], sights[1]]]), places: all))
        XCTAssertThrowsError(try validate(decision([[sights[0], sights[1], sights[2]]]), places: all))

        // Accepts balanced combinations mixing meals and activities.
        let balanced = try validate(decision([[sights[0], foods[0], cafes[0], shop, foods[1]]]), places: all)
        XCTAssertEqual(balanced.draft?.itineraryDays[0].stops.count, 5)

        // Respects explicit user overrides (food tour, cafe hopping, bar crawl, no-food sightseeing).
        let foodIntent = SavePlanAgent.CategoryIntent.from(query: "台北美食一日遊")
        let foodInventory = SavePlanAgent.Inventory(savedPlaces: all, candidates: [], draft: nil, anchorID: nil)
        XCTAssertNoThrow(try SavePlanAgent.validate(decision([[foods[0], foods[1], foods[2]]]),
            request: nil, draft: nil, inventory: foodInventory, anchorID: nil, language: .traditionalChinese, categoryIntent: foodIntent))

        let cafeIntent = SavePlanAgent.CategoryIntent.from(query: "想跑咖，排兩家咖啡廳")
        XCTAssertNoThrow(try SavePlanAgent.validate(decision([[sights[0], cafes[0], cafes[1]]]),
            request: nil, draft: nil, inventory: foodInventory, anchorID: nil, language: .traditionalChinese, categoryIntent: cafeIntent))

        let noFoodIntent = SavePlanAgent.CategoryIntent.from(query: "純景點，不要排吃的")
        XCTAssertNoThrow(try SavePlanAgent.validate(decision([[sights[0], sights[1], sights[2]]]),
            request: nil, draft: nil, inventory: foodInventory, anchorID: nil, language: .traditionalChinese, categoryIntent: noFoodIntent))
    }

    func testFoodOnlyVaultAutoSearchesActivitiesAndBalancesDraft() async throws {
        let f1 = place("Ramen", category: .food)
        let f2 = place("Dumpling", category: .food)
        let cafe = place("Roaster", category: .cafe)
        let museum = SaveMapCandidate(id: "public-museum", title: "National Museum", subtitle: "Taipei",
                                      latitude: 25.041, longitude: 121.541, category: .attraction)
        let allFoodDraft = decision([[f1, cafe, f2]])
        var balancedDraft = decision([[f1, cafe, f2]])
        balancedDraft.changedDays?[0].stops.insert(.init(ref: "c:public-museum", start: 540, duration: 45), at: 0)

        let replies = try [json(allFoodDraft), json(balancedDraft)]
        var calls = 0, searches = 0
        var searchedCategories: Set<PlaceCategory> = []
        var runner = agent { prompt in
            defer { calls += 1 }
            if calls == 0 {
                XCTAssertTrue(prompt.contains("areaCategoryBalance"))
                XCTAssertTrue(prompt.contains("attraction"))
            } else {
                XCTAssertTrue(prompt.contains("c:public-museum"))
                XCTAssertTrue(prompt.contains("unbalanced and missing"))
            }
            return replies[calls]
        }
        runner.search = { _, categories in
            searches += 1
            searchedCategories = categories
            return [museum]
        }
        let result = try await respond(runner, places: [f1, f2, cafe], query: "幫我排台北一天行程")
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(searches, 1)
        XCTAssertEqual(searchedCategories, [.attraction, .shopping])
        XCTAssertEqual(result.draft?.itineraryDays[0].stops.first?.mapCandidate?.id, "public-museum")
    }

    func testAttractionOnlyVaultAutoSearchesFoodAndBalancesDraft() async throws {
        let m1 = place("Museum", category: .attraction)
        let m2 = place("Park", category: .attraction)
        let m3 = place("Gallery", category: .attraction)
        let bistro = SaveMapCandidate(id: "public-bistro", title: "Neighborhood Bistro", subtitle: "Taipei",
                                      latitude: 25.041, longitude: 121.541, category: .food)
        let noFoodDraft = decision([[m1, m2, m3]])
        var balancedDraft = decision([[m1, m2]])
        balancedDraft.changedDays?[0].stops.insert(.init(ref: "c:public-bistro", start: 720, duration: 60), at: 1)
        balancedDraft.changedDays?[0].stops[2].start = 840

        let replies = try [json(noFoodDraft), json(balancedDraft)]
        var calls = 0, searches = 0
        var searchedCategories: Set<PlaceCategory> = []
        var runner = agent { prompt in
            defer { calls += 1 }
            if calls == 1 { XCTAssertTrue(prompt.contains("c:public-bistro")) }
            return replies[calls]
        }
        runner.search = { _, categories in
            searches += 1
            searchedCategories = categories
            return [bistro]
        }
        let result = try await respond(runner, places: [m1, m2, m3], query: "台北一日遊")
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(searches, 1)
        XCTAssertEqual(searchedCategories, [.food])
        XCTAssertTrue(result.draft?.itineraryDays[0].stops.contains { $0.mapCandidate?.id == "public-bistro" } ?? false)
    }

    func testStayOnlyVaultAutoSearchesBothActivitiesAndFood() async throws {
        let hotel = place("Grand Hotel", category: .stay)
        let park = SaveMapCandidate(id: "park", title: "Riverside Park", subtitle: "Taipei",
                                    latitude: 25.041, longitude: 121.541, category: .attraction)
        let diner = SaveMapCandidate(id: "diner", title: "Local Diner", subtitle: "Taipei",
                                     latitude: 25.042, longitude: 121.541, category: .food)
        let stayOnly = decision([[hotel]])
        var balanced = decision([[hotel]])
        balanced.changedDays?[0].stops.append(.init(ref: "c:park", start: 720, duration: 60))
        balanced.changedDays?[0].stops.append(.init(ref: "c:diner", start: 840, duration: 60))

        let replies = try [json(stayOnly), json(balanced)]
        var calls = 0
        var searchedCategories: Set<PlaceCategory> = []
        var runner = agent { _ in defer { calls += 1 }; return replies[calls] }
        runner.search = { _, categories in
            searchedCategories = categories
            return [park, diner]
        }
        let result = try await respond(runner, places: [hotel], query: "台北一天")
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(searchedCategories, [.attraction, .shopping, .food])
        XCTAssertEqual(result.draft?.itineraryDays[0].stops.count, 3)
    }

    func testAutoSearchEmptyResultKeepsDraftWithHonestGapNoteAndNoExtraLLMCall() async throws {
        let f1 = place("Noodle Shop", category: .food)
        let f2 = place("Hotpot", category: .food)
        let allFoodDraft = try json(decision([[f1, f2]]))
        var calls = 0, searches = 0
        var runner = agent { _ in calls += 1; return allFoodDraft }
        runner.search = { _, _ in searches += 1; return [] }
        let result = try await respond(runner, places: [f1, f2], query: "台北一天")
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(searches, 1)
        XCTAssertEqual(result.draft?.placeIds, [f1.id.uuidString, f2.id.uuidString])
        XCTAssertTrue(result.message.contains("公開景點"))
    }

    func testCapRejectionOnFoodOnlyVaultTriggersAutoActivitySearch() async throws {
        let f1 = place("Ramen", category: .food)
        let f2 = place("Sushi", category: .food)
        let f3 = place("Hotpot", category: .food)
        let museum = SaveMapCandidate(id: "cap-museum", title: "City Museum", subtitle: "Taipei",
                                      latitude: 25.041, longitude: 121.541, category: .attraction)
        let overstuffedFood = decision([[f1, f2, f3]])
        var repaired = decision([[f1, f2]])
        repaired.changedDays?[0].stops.insert(.init(ref: "c:cap-museum", start: 540, duration: 45), at: 0)

        let replies = try [json(overstuffedFood), json(repaired)]
        var calls = 0, searches = 0
        var runner = agent { prompt in
            defer { calls += 1 }
            if calls == 1 { XCTAssertTrue(prompt.contains("c:cap-museum")) }
            return replies[calls]
        }
        runner.search = { _, categories in
            searches += 1
            XCTAssertEqual(categories, [.attraction, .shopping])
            return [museum]
        }
        let result = try await respond(runner, places: [f1, f2, f3], query: "幫我排台北一天")
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(searches, 1)
        XCTAssertEqual(result.draft?.itineraryDays[0].stops.first?.mapCandidate?.id, "cap-museum")
    }

    func testDecisionResponseSchemaMatchesCodableContract() throws {
        let body = SaveAIService.planDecisionBody(for: "Plan Taipei")
        XCTAssertTrue(JSONSerialization.isValidJSONObject(body))
        let config = try XCTUnwrap(body["generationConfig"] as? [String: Any])
        XCTAssertEqual(config["responseMimeType"] as? String, "application/json")
        let schema = try XCTUnwrap(config["responseSchema"] as? [String: Any])
        XCTAssertEqual(schema["type"] as? String, "OBJECT")
        XCTAssertEqual(Set(schema["required"] as? [String] ?? []), ["action", "message"])

        let properties = try XCTUnwrap(schema["properties"] as? [String: [String: Any]])
        let expectedKeys: Set<String> = [
            "action", "message", "area", "days", "pace", "startMinutes", "endMinutes",
            "transport", "assumptions", "changedDays", "searchAnchor", "searchCategories", "releaseAnchor"
        ]
        XCTAssertEqual(Set(properties.keys), expectedKeys)
        XCTAssertEqual(properties["action"]?["enum"] as? [String], ["draft", "ask", "search"])
        XCTAssertEqual(properties["pace"]?["enum"] as? [String], ["relaxed", "balanced", "packed"])
        XCTAssertEqual(properties["transport"]?["enum"] as? [String], ["walking", "transit", "driving"])
        let searchCategoryItems = try XCTUnwrap(properties["searchCategories"]?["items"] as? [String: Any])
        XCTAssertEqual(Set(searchCategoryItems["enum"] as? [String] ?? []), Set(PlaceCategory.allCases.map(\.rawValue)))

        // Sample JSON matching the schema must decode cleanly into SavePlanAgentDecision.
        let sample = """
        {"action":"draft","message":"OK","area":"Taipei","days":1,"pace":"balanced","startMinutes":null,"endMinutes":null,"transport":"walking","assumptions":[],"changedDays":[{"day":1,"stops":[{"ref":"s:1","start":600,"duration":60}]}],"searchAnchor":null,"searchCategories":null,"releaseAnchor":false}
        """
        let decoded = try JSONDecoder().decode(SavePlanAgentDecision.self, from: Data(sample.utf8))
        XCTAssertEqual(decoded.action, "draft")
        XCTAssertEqual(decoded.changedDays?.first?.stops.first?.ref, "s:1")
    }

    func testSegregatedMultiDayDraftRejectsAllFoodDayWhenOtherChangedDayHasExcessActivities() throws {
        let f1 = place("Ramen", category: .food)
        let f2 = place("Sushi", category: .food)
        let s1 = place("Museum", category: .attraction)
        let s2 = place("Park", category: .attraction)
        let places = [f1, f2, s1, s2]
        // Exhausting all 4 places into [all-food Day 1, all-sight Day 2] must be rejected so categories redistribute.
        XCTAssertThrowsError(try validate(decision([[f1, f2], [s1, s2]]), places: places))
        let balanced = try validate(decision([[s1, f1], [s2, f2]]), places: places)
        XCTAssertEqual(balanced.draft?.itineraryDays.count, 2)
    }

    func testEmptyAutoSearchOnCapRejectionConsumesSearchBudgetOnce() async throws {
        let f1 = place("Ramen", category: .food)
        let f2 = place("Sushi", category: .food)
        let f3 = place("Hotpot", category: .food)
        let overstuffed = decision([[f1, f2, f3]])
        let trimmed = decision([[f1, f2]])
        let replies = try [json(overstuffed), json(trimmed)]
        var calls = 0, searches = 0
        var runner = agent { _ in defer { calls += 1 }; return replies[calls] }
        runner.search = { _, _ in searches += 1; return [] }
        let result = try await respond(runner, places: [f1, f2, f3], query: "幫我排台北一天")
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(searches, 1, "An empty auto-search on cap rejection must still consume the once-per-turn search budget.")
        XCTAssertEqual(result.draft?.placeIds, [f1.id.uuidString, f2.id.uuidString])
    }

    func testFoodHeavyLargeInventoryPreservesSavedAttractionsPastCap() {
        let restaurants = (1...90).map { place("Restaurant \($0)", category: .food) }
        let attractions = (1...3).map { place("Museum \($0)", category: .attraction) }
        let inventory = SavePlanAgent.Inventory(savedPlaces: restaurants + attractions, candidates: [], draft: nil,
                                                anchorID: nil, preferredAreas: ["Taipei"])
        XCTAssertEqual(inventory.saved.count, 80)
        for museum in attractions {
            XCTAssertNotNil(inventory.saved["s:" + museum.id.uuidString], "Saved attractions must not be truncated behind 80 restaurants")
        }
    }
}

/// Opt-in synthetic provider evaluation; default CI never makes paid/live model calls.
@MainActor
final class SavePlanAgentLiveEvaluation: XCTestCase {
    func testLiveChinesePlanningAndLocalEdits() async throws {
        guard ProcessInfo.processInfo.environment["SAVE_RUN_PLAN_LIVE_EVAL"] == "1" else {
            throw XCTSkip("Opt-in live provider evaluation")
        }
        let endpoint = SAVEProductionConfig.defaultAPIBaseURL
        var guestRequest = URLRequest(url: URL(string: endpoint + "/v0/guest-sessions")!)
        guestRequest.httpMethod = "POST"
        let (data, response) = try await URLSession.shared.data(for: guestRequest)
        guard (response as? HTTPURLResponse)?.statusCode == 200 || (response as? HTTPURLResponse)?.statusCode == 201,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = object["guest_token"] as? String else {
            XCTFail("Existing review-demo guest transport unavailable"); return
        }
        let transport = SAVEGeminiTransport(guestTokenProvider: { token }, directAPIKey: nil, maxAttemptsPerModel: 1)
        let names = ["Taipei Museum A", "Taipei Garden B", "Taipei Riverside C", "Taipei Gallery D",
                     "Taipei Cafe E", "Taipei Cafe F", "Taipei Restaurant G", "Taipei Restaurant H"]
        let places = names.enumerated().map { index, name in
            Place(id: UUID(), name: name, address: "Taipei", latitude: 25.04 + Double(index) * 0.001,
                  longitude: 121.54, category: index < 4 ? .attraction : index < 6 ? .cafe : .food,
                  status: .wantToGo, sourcePlatform: .other, createdAt: Date())
        }
        var captures: [String] = []
        let agent = SavePlanAgent(generate: { prompt in
            let response = try await transport.generateContent(body: SaveAIService.planDecisionBody(for: prompt))
            let candidates = response["candidates"] as? [[String: Any]]
            let content = candidates?.first?["content"] as? [String: Any]
            let parts = content?["parts"] as? [[String: Any]]
            let text = try XCTUnwrap(parts?.first?["text"] as? String)
            captures.append(text)
            return text
        }, checkTravel: { draft, _, _ in draft }, search: { _, _ in [] })
        defer {
            let attachment = XCTAttachment(string: captures.joined(separator: "\n\n"))
            attachment.name = "plan-agent-live-synthetic-responses"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let initial = "台北兩天，想逛景點也想喝咖啡，你幫我安排就好"
        let first = try await agent.respond(query: initial, history: [], request: nil, draft: nil,
            savedPlaces: places, candidates: [], anchorID: nil, language: .traditionalChinese)
        let draft = try XCTUnwrap(first.draft, "A clear city and duration should produce a draft without a questionnaire")
        XCTAssertEqual(draft.itineraryDays.count, 2)
        XCTAssertTrue(draft.itineraryDays.allSatisfy { !$0.stops.isEmpty })
        let followup = "第二天太累，少排一點，第一天不要動"
        let second = try await agent.respond(query: followup,
            history: [.init(userMessage: initial, assistantResponse: first.message)], request: first.request, draft: draft,
            savedPlaces: places, candidates: [], anchorID: nil, language: .traditionalChinese)
        let revised = try XCTUnwrap(second.draft)
        XCTAssertEqual(revised.itineraryDays[0], draft.itineraryDays[0])
        XCTAssertLessThan(revised.itineraryDays[1].stops.count, draft.itineraryDays[1].stops.count)
        let unknown = try await agent.respond(query: "改去京都", history: [], request: second.request, draft: revised,
            savedPlaces: places, candidates: [], anchorID: nil, language: .traditionalChinese)
        XCTAssertNil(unknown.draft, "Unavailable destination must not silently become Taipei")
        XCTAssertTrue(unknown.message.contains("京都"))
    }
}
