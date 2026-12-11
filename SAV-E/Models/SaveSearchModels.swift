import CoreLocation
import Foundation

enum SaveSearchObjectType: String, Codable, CaseIterable, Hashable {
    case savedPlace = "saved_place"
    case pendingCandidate = "pending_candidate"
    case sourceOnlyClue = "source_only_clue"
    case triedMemory = "tried_memory"
    case review = "review"
    case tripStop = "trip_stop"
    case mapVisibleUnsavedPlace = "map_visible_unsaved_place"
    case newRecommendation = "new_recommendation"

    var displayName: String {
        switch self {
        case .savedPlace: return "Map Stamp"
        case .pendingCandidate: return "Review Candidate"
        case .sourceOnlyClue: return "Clue"
        case .triedMemory: return "Visited Map Stamp"
        case .review: return "Private review"
        case .tripStop: return "Trip stop"
        case .mapVisibleUnsavedPlace: return "Not saved yet"
        case .newRecommendation: return "Recommendation"
        }
    }

    func displayName(language: AppLanguage) -> String {
        switch self {
        case .savedPlace:
            return language.localized(
                english: "Map Stamp",
                traditionalChinese: "地圖章",
                simplifiedChinese: "地图章",
                japanese: "マップスタンプ",
                korean: "맵 스탬프"
            )
        case .pendingCandidate:
            return language.localized(
                english: "Review Candidate",
                traditionalChinese: "待確認地點",
                simplifiedChinese: "待确认地点",
                japanese: "確認待ちの場所",
                korean: "확인 대기 장소"
            )
        case .sourceOnlyClue:
            return language.localized(
                english: "Clue",
                traditionalChinese: "線索",
                simplifiedChinese: "线索",
                japanese: "手がかり",
                korean: "단서"
            )
        case .triedMemory:
            return language.localized(
                english: "Visited Map Stamp",
                traditionalChinese: "去過的地圖章",
                simplifiedChinese: "去过的地图章",
                japanese: "訪問済みマップスタンプ",
                korean: "방문한 맵 스탬프"
            )
        case .review:
            return language.localized(
                english: "Private review",
                traditionalChinese: "私人評論",
                simplifiedChinese: "私密评价",
                japanese: "非公開レビュー",
                korean: "비공개 리뷰"
            )
        case .tripStop:
            return language.localized(
                english: "Trip stop",
                traditionalChinese: "行程地點",
                simplifiedChinese: "行程地点",
                japanese: "行程スポット",
                korean: "일정 장소"
            )
        case .mapVisibleUnsavedPlace:
            return language.localized(
                english: "Not saved yet",
                traditionalChinese: "尚未保存",
                simplifiedChinese: "尚未保存",
                japanese: "未保存",
                korean: "미저장"
            )
        case .newRecommendation:
            return language.localized(
                english: "Recommendation",
                traditionalChinese: "推薦",
                simplifiedChinese: "推荐",
                japanese: "おすすめ",
                korean: "추천"
            )
        }
    }
}

enum SaveSearchPrimaryAction: String, Codable, Hashable {
    case openSource = "open_source"
    case runRecovery = "run_recovery"
    case savePlace = "save_place"
    case confirmMapStamp = "confirm_map_stamp"
    case planAround = "plan_around"
    case addToTrip = "add_to_trip"
    case markTried = "mark_tried"
    case addReview = "add_review"
    case addProof = "add_proof"
    case showNearby = "show_nearby"
    case recommendOrder = "recommend_order"
    case addNote = "add_note"
    case saveClue = "save_clue"
    case none = "none"

    var displayName: String {
        switch self {
        case .openSource: return "Open source"
        case .runRecovery: return "Find exact place"
        case .savePlace: return "Save this place"
        case .confirmMapStamp: return "Confirm Map Stamp"
        case .planAround: return "Plan around this"
        case .addToTrip: return "Add to trip"
        case .markTried: return "Mark as tried"
        case .addReview: return "Add private review"
        case .addProof: return "Add proof"
        case .showNearby: return "Show nearby"
        case .recommendOrder: return "What should I order?"
        case .addNote: return "Add note"
        case .saveClue: return "Save as clue"
        case .none: return "No action"
        }
    }

    func displayName(language: AppLanguage) -> String {
        switch self {
        case .openSource:
            return language.localized(
                english: "Open source",
                traditionalChinese: "打開來源",
                simplifiedChinese: "打开来源",
                japanese: "元情報を開く",
                korean: "출처 열기"
            )
        case .runRecovery:
            return language.localized(
                english: "Find exact place",
                traditionalChinese: "找出精確地點",
                simplifiedChinese: "找出精确地点",
                japanese: "正確な場所を探す",
                korean: "정확한 장소 찾기"
            )
        case .savePlace:
            return language.localized(
                english: "Save this place",
                traditionalChinese: "保存這個地點",
                simplifiedChinese: "保存这个地点",
                japanese: "この場所を保存",
                korean: "이 장소 저장"
            )
        case .confirmMapStamp:
            return language.localized(
                english: "Confirm Map Stamp",
                traditionalChinese: "確認成地圖章",
                simplifiedChinese: "确认为地图章",
                japanese: "マップスタンプとして確定",
                korean: "맵 스탬프로 확인"
            )
        case .planAround:
            return language.localized(
                english: "Plan around this",
                traditionalChinese: "用這裡規劃",
                simplifiedChinese: "围绕这里规划",
                japanese: "この周辺でプラン作成",
                korean: "이곳 주변 일정 짜기"
            )
        case .addToTrip:
            return language.localized(
                english: "Add to trip",
                traditionalChinese: "加入行程",
                simplifiedChinese: "加入行程",
                japanese: "旅行に追加",
                korean: "일정에 추가"
            )
        case .markTried:
            return language.localized(
                english: "Mark as tried",
                traditionalChinese: "標記為去過",
                simplifiedChinese: "标记为去过",
                japanese: "訪問済みにする",
                korean: "방문함으로 표시"
            )
        case .addReview:
            return language.localized(
                english: "Add private review",
                traditionalChinese: "新增私人評論",
                simplifiedChinese: "添加私密评价",
                japanese: "非公開レビューを追加",
                korean: "비공개 리뷰 추가"
            )
        case .addProof:
            return language.localized(
                english: "Add proof",
                traditionalChinese: "新增憑證",
                simplifiedChinese: "添加凭证",
                japanese: "根拠を追加",
                korean: "근거 추가"
            )
        case .showNearby:
            return language.localized(
                english: "Show nearby",
                traditionalChinese: "顯示附近",
                simplifiedChinese: "显示附近",
                japanese: "周辺を表示",
                korean: "주변 보기"
            )
        case .recommendOrder:
            return language.localized(
                english: "What should I order?",
                traditionalChinese: "我該點什麼？",
                simplifiedChinese: "我该点什么？",
                japanese: "何を注文すべき？",
                korean: "무엇을 주문할까요?"
            )
        case .addNote:
            return language.localized(
                english: "Add note",
                traditionalChinese: "新增筆記",
                simplifiedChinese: "添加笔记",
                japanese: "メモを追加",
                korean: "메모 추가"
            )
        case .saveClue:
            return language.localized(
                english: "Save as clue",
                traditionalChinese: "保存成線索",
                simplifiedChinese: "保存为线索",
                japanese: "手がかりとして保存",
                korean: "단서로 저장"
            )
        case .none:
            return language.localized(
                english: "No action",
                traditionalChinese: "沒有動作",
                simplifiedChinese: "无操作",
                japanese: "操作なし",
                korean: "동작 없음"
            )
        }
    }

    var systemImage: String {
        switch self {
        case .openSource: return "link"
        case .runRecovery: return "sparkle.magnifyingglass"
        case .savePlace: return "bookmark.badge.plus"
        case .confirmMapStamp: return "checkmark.seal"
        case .planAround: return "wand.and.stars"
        case .addToTrip: return "plus.square.on.square"
        case .markTried: return "checkmark.seal"
        case .addReview: return "text.bubble"
        case .addProof: return "receipt"
        case .showNearby: return "location.magnifyingglass"
        case .recommendOrder: return "fork.knife"
        case .addNote: return "note.text"
        case .saveClue: return "tray.and.arrow.down"
        case .none: return "circle"
        }
    }
}

struct SaveAgentDrawerAction: Identifiable, Hashable {
    var kind: SaveSearchPrimaryAction
    var label: String
    var systemImage: String

    var id: SaveSearchPrimaryAction { kind }

    init(kind: SaveSearchPrimaryAction, label: String? = nil) {
        self.kind = kind
        self.label = label ?? kind.displayName
        self.systemImage = kind.systemImage
    }

    init(resolution: SavePlaceActionResolution) {
        self.kind = resolution.kind
        self.label = resolution.title
        self.systemImage = resolution.systemImage
    }
}

struct SaveAgentActionDrawerModel: Hashable {
    var heading: String
    var contextLine: String
    var primaryAction: SaveAgentDrawerAction
    var secondaryActions: [SaveAgentDrawerAction]
    var evidenceSummary: String
    var missingInfo: [String]

    init(result: SaveSearchResult) {
        heading = Self.heading(for: result)
        contextLine = Self.contextLine(for: result)
        primaryAction = SaveAgentDrawerAction(resolution: SavePlaceActionResolution(result: result))
        secondaryActions = Self.secondaryActions(for: result, excluding: primaryAction.kind)
        evidenceSummary = Self.evidenceSummary(for: result)
        missingInfo = result.missingInfo
    }

    private static func heading(for result: SaveSearchResult) -> String {
        switch result.objectType {
        case .sourceOnlyClue: return "Source clue"
        case .pendingCandidate: return "Review before stamping"
        case .mapVisibleUnsavedPlace: return "Not saved yet"
        case .savedPlace: return "Saved to your place memory"
        case .triedMemory: return "Update visited Map Stamp"
        case .review: return "Upgrade review proof"
        case .tripStop: return "Use trip stop"
        case .newRecommendation: return "Recommendation"
        }
    }

    private static func contextLine(for result: SaveSearchResult) -> String {
        switch result.objectType {
        case .sourceOnlyClue:
            return "Savvy found a source, but not enough proof for a place yet."
        case .pendingCandidate:
            return "Savvy found a likely place. Review the evidence before stamping it to your map."
        case .mapVisibleUnsavedPlace:
            return "This is a map-visible suggestion, not a saved memory yet."
        case .savedPlace:
            return "Ask what to order, plan around it, or add private notes later."
        case .triedMemory:
            return "Add private notes or proof to this visited Map Stamp."
        case .review:
            return "Keep the review private by default and add proof only when useful."
        case .tripStop:
            return "Reuse this stop in a route or guide."
        case .newRecommendation:
            return "Recommendations are contextual answers; choose a place before saving anything."
        }
    }

    private static func secondaryActions(for result: SaveSearchResult, excluding primary: SaveSearchPrimaryAction) -> [SaveAgentDrawerAction] {
        var actions: [SaveSearchPrimaryAction] = []

        switch result.objectType {
        case .sourceOnlyClue:
            actions = [.openSource, .addNote, .saveClue]
        case .pendingCandidate:
            actions = [.openSource, .runRecovery]
        case .mapVisibleUnsavedPlace:
            actions = [.planAround, .openSource, .showNearby]
        case .savedPlace:
            actions = [.planAround, .addNote, .openSource, .addToTrip, .markTried]
        case .triedMemory:
            actions = [.addProof, .planAround, .addToTrip]
        case .review:
            actions = [.openSource, .planAround]
        case .tripStop:
            actions = [.addToTrip, .showNearby]
        case .newRecommendation:
            actions = []
        }

        if !hasValidHTTPSourceURL(result.sourceURL) {
            actions.removeAll { $0 == .openSource }
        }
        actions.removeAll { $0 == primary || $0 == .none }

        var seen = Set<SaveSearchPrimaryAction>()
        return actions.compactMap { action in
            guard seen.insert(action).inserted else { return nil }
            return SaveAgentDrawerAction(kind: action)
        }
    }

    private static func hasValidHTTPSourceURL(_ sourceURL: String?) -> Bool {
        guard
            let rawValue = sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            let url = URL(string: rawValue),
            let scheme = url.scheme?.lowercased(),
            (scheme == "http" || scheme == "https"),
            url.host?.isEmpty == false
        else {
            return false
        }
        return true
    }

    private static func evidenceSummary(for result: SaveSearchResult) -> String {
        if !result.missingInfo.isEmpty {
            return "Missing: \(result.missingInfo.prefix(3).joined(separator: ", "))"
        }
        if result.objectType == .mapVisibleUnsavedPlace {
            return "Evidence: \(result.evidence.first ?? "Visible on map; not saved yet")"
        }
        if let sourcePlatform = result.sourcePlatform {
            return "Evidence: \(sourcePlatform.displayName) source linked"
        }
        if let first = result.evidence.first {
            return "Evidence: \(first)"
        }
        return "Evidence: no source attached yet"
    }
}

/// Presentation only: these hints never promote a clue or change confirmation eligibility.
enum SaveReviewNextStep: Equatable {
    case pendingAnalysis, chooseMatch, confirm, addCity, addAddress, locatePlace

    init(pending: Bool, savable: Bool, address: String, city: String?, missingInfo: [String]) {
        if pending { self = .pendingAnalysis }
        else if missingInfo.contains(where: { $0.caseInsensitiveCompare("Choose the correct map candidate") == .orderedSame }) { self = .chooseMatch }
        else if savable { self = .confirm }
        else if address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self = (city ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .addCity : .addAddress
        } else { self = .locatePlace }
    }

    var english: String { text(language: .english) }
    var traditionalChinese: String { text(language: .traditionalChinese) }

    func text(language: AppLanguage) -> String {
        switch self {
        case .pendingAnalysis:
            return language.localized(
                english: "Source saved; analysis still needs to finish.",
                traditionalChinese: "來源已保存，分析尚待完成。",
                simplifiedChinese: "来源已保存，分析尚待完成。",
                japanese: "ソースを保存しました。解析の完了待ちです。",
                korean: "출처가 저장되었어요. 분석이 아직 진행 중입니다."
            )
        case .chooseMatch:
            return language.localized(
                english: "More than one map match. Check the branch and address.",
                traditionalChinese: "有多個地圖結果，請核對分店和地址。",
                simplifiedChinese: "有多个地图结果，请核对分店和地址。",
                japanese: "地図の候補が複数あります。支店と住所をご確認ください。",
                korean: "지도 검색 결과가 여러 개예요. 지점과 주소를 확인해 주세요."
            )
        case .confirm:
            return language.localized(
                english: "Check the name and address before confirming.",
                traditionalChinese: "確認前，請核對名稱和地址。",
                simplifiedChinese: "确认前，请核对名称和地址。",
                japanese: "確定前に名称と住所をご確認ください。",
                korean: "확인 전에 이름과 주소를 확인해 주세요."
            )
        case .addCity:
            return language.localized(
                english: "Search for this place with a city, address, or map link.",
                traditionalChinese: "用城市、地址或地圖連結搜尋這個地點。",
                simplifiedChinese: "用城市、地址或地图链接搜索这个地点。",
                japanese: "都市名・住所・地図リンクでこの場所を検索してください。",
                korean: "도시, 주소 또는 지도 링크로 이 장소를 검색해 보세요."
            )
        case .addAddress:
            return language.localized(
                english: "Search for this place with an address, caption, or map link.",
                traditionalChinese: "用地址、貼文文字或地圖連結搜尋這個地點。",
                simplifiedChinese: "用地址、帖子文字或地图链接搜索这个地点。",
                japanese: "住所・投稿テキスト・地図リンクでこの場所を検索してください。",
                korean: "주소, 게시물 내용 또는 지도 링크로 이 장소를 검색해 보세요."
            )
        case .locatePlace:
            return language.localized(
                english: "An address is available; find and check its map match.",
                traditionalChinese: "已有地址，請找出並核對地圖結果。",
                simplifiedChinese: "已有地址，请找出并核对地图结果。",
                japanese: "住所があります。地図上の候補を見つけてご確認ください。",
                korean: "주소가 있어요. 지도에서 일치하는 장소를 찾아 확인해 주세요."
            )
        }
    }
}

extension PlaceReviewCandidate {
    var reviewNextStep: SaveReviewNextStep {
        SaveReviewNextStep(pending: isAnalysisPending, savable: hasSavableLocation,
                          address: address, city: city, missingInfo: missingInfo)
    }
}

/// Saves-row copy: known evidence first, then next-step guidance. Never replaces
/// a source handle, platform, city, address, pending, or missing-place clue.
struct SaveReviewCandidateSavesRowDetail: Equatable {
    let knownEvidenceEnglish: String
    let knownEvidenceTraditionalChinese: String
    let knownEvidenceSimplifiedChinese: String
    let knownEvidenceJapanese: String
    let knownEvidenceKorean: String
    let nextStep: SaveReviewNextStep

    init(candidate: PlaceReviewCandidate) {
        nextStep = candidate.reviewNextStep
        let isSourceClue = candidate.status == "source_only" || !candidate.hasSavableLocation
        knownEvidenceEnglish = Self.knownEvidence(candidate, isSourceClue: isSourceClue, language: .english)
        knownEvidenceTraditionalChinese = Self.knownEvidence(candidate, isSourceClue: isSourceClue, language: .traditionalChinese)
        knownEvidenceSimplifiedChinese = Self.knownEvidence(candidate, isSourceClue: isSourceClue, language: .simplifiedChinese)
        knownEvidenceJapanese = Self.knownEvidence(candidate, isSourceClue: isSourceClue, language: .japanese)
        knownEvidenceKorean = Self.knownEvidence(candidate, isSourceClue: isSourceClue, language: .korean)
    }

    var english: String { text(language: .english) }
    var traditionalChinese: String { text(language: .traditionalChinese) }

    func text(language: AppLanguage) -> String {
        let evidence = language.localized(
            english: knownEvidenceEnglish,
            traditionalChinese: knownEvidenceTraditionalChinese,
            simplifiedChinese: knownEvidenceSimplifiedChinese,
            japanese: knownEvidenceJapanese,
            korean: knownEvidenceKorean
        )
        if nextStep == .pendingAnalysis { return evidence }
        let separator: String
        switch language {
        case .english, .korean:
            separator = ". "
        case .traditionalChinese, .simplifiedChinese, .japanese:
            separator = "。"
        }
        return Self.combined(evidence, nextStep.text(language: language), separator: separator)
    }

    static func combined(_ evidence: String, _ nextStep: String, separator: String = ". ") -> String {
        if evidence.isEmpty { return nextStep }
        if nextStep.isEmpty { return evidence }
        if evidence.compare(nextStep, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
            return evidence
        }
        var trimmedEvidence = evidence
        while trimmedEvidence.hasSuffix(".") || trimmedEvidence.hasSuffix("。") {
            trimmedEvidence = String(trimmedEvidence.dropLast())
        }
        return "\(trimmedEvidence)\(separator)\(nextStep)"
    }

    private static func knownEvidence(
        _ candidate: PlaceReviewCandidate,
        isSourceClue: Bool,
        language: AppLanguage
    ) -> String {
        if candidate.isAnalysisPending {
            return language.localized(
                english: "Source saved; analysis pending",
                traditionalChinese: "來源已保存，分析待完成",
                simplifiedChinese: "来源已保存，分析待完成",
                japanese: "ソース保存済み・解析待ち",
                korean: "출처 저장됨 · 분석 대기 중"
            )
        }
        if isSourceClue {
            return language.localized(
                english: "Missing exact place",
                traditionalChinese: "缺少精確地點",
                simplifiedChinese: "缺少精确地点",
                japanese: "正確な場所が未特定",
                korean: "정확한 장소 정보 없음"
            )
        }

        let source = ReviewSourceReceiptPresentation(candidate: candidate)
        if let handle = SaveSourceHandle.resolved(candidate.sourceHandle) {
            return language.localized(
                english: "From \(handle)",
                traditionalChinese: "來自 \(handle)",
                simplifiedChinese: "来自 \(handle)",
                japanese: "\(handle) より",
                korean: "\(handle) 출처"
            )
        }
        if let handle = SaveSourceHandle.resolved(source.handle) {
            return language.localized(
                english: "From \(handle)",
                traditionalChinese: "來自 \(handle)",
                simplifiedChinese: "来自 \(handle)",
                japanese: "\(handle) より",
                korean: "\(handle) 출처"
            )
        }
        if source.sourcePlatform != .other {
            let name = source.sourcePlatform.displayName
            return language.localized(
                english: "From \(name)",
                traditionalChinese: "來自 \(name)",
                simplifiedChinese: "来自 \(name)",
                japanese: "\(name) より",
                korean: "\(name) 출처"
            )
        }
        if let city = candidate.city?.trimmingCharacters(in: .whitespacesAndNewlines),
           !city.isEmpty {
            return city
        }
        let address = candidate.address.trimmingCharacters(in: .whitespacesAndNewlines)
        return address.isEmpty
            ? language.localized(
                english: "Shared link",
                traditionalChinese: "分享連結",
                simplifiedChinese: "分享链接",
                japanese: "共有リンク",
                korean: "공유 링크"
            )
            : address
    }
}

struct SavePlaceActionResolution: Hashable {
    var kind: SaveSearchPrimaryAction
    var title: String
    var systemImage: String

    init(kind: SaveSearchPrimaryAction) {
        self.kind = kind
        title = kind.displayName
        systemImage = kind.systemImage
    }

    init(result: SaveSearchResult) {
        self.init(kind: Self.primaryAction(for: result))
    }

    init(candidate: PlaceReviewCandidate) {
        self.init(kind: candidate.hasSavableLocation ? .confirmMapStamp : .runRecovery)
    }

    init(place: Place) {
        self.init(kind: place.status == .visited ? .addReview : .recommendOrder)
    }

    init(mapCandidate: SaveMapCandidate) {
        self.init(kind: .savePlace)
    }

    var confirmsMapStamp: Bool {
        kind == .confirmMapStamp
    }

    private static func primaryAction(for result: SaveSearchResult) -> SaveSearchPrimaryAction {
        switch result.objectType {
        case .sourceOnlyClue:
            return .runRecovery
        case .pendingCandidate:
            // Pending candidates stay in recovery unless the service marks them map-ready.
            if result.primaryAction == .confirmMapStamp {
                return .confirmMapStamp
            }
            return .runRecovery
        case .mapVisibleUnsavedPlace:
            return .savePlace
        case .savedPlace:
            return .recommendOrder
        case .tripStop:
            return .planAround
        case .triedMemory:
            return .addReview
        case .review:
            return .addProof
        case .newRecommendation:
            return result.primaryAction
        }
    }
}

enum SavePlaceMemoryState: Equatable {
    case clue
    case reviewCandidate
    case unsavedMapCandidate
    case mapStamp
    case menuOrderDraft
    case actionReceipt
}

struct SavePlaceDrawerPresentation: Equatable {
    var state: SavePlaceMemoryState
    var eyebrow: String
    var title: String
    var contextLine: String
    var trustLine: String
    var primaryActionTitle: String
    var primaryActionSystemImage: String
    var secondaryActionTitles: [String]

    init(
        state: SavePlaceMemoryState,
        eyebrow: String,
        title: String,
        contextLine: String,
        trustLine: String,
        primaryActionTitle: String,
        primaryActionSystemImage: String,
        secondaryActionTitles: [String]
    ) {
        self.state = state
        self.eyebrow = eyebrow
        self.title = title
        self.contextLine = contextLine
        self.trustLine = trustLine
        self.primaryActionTitle = primaryActionTitle
        self.primaryActionSystemImage = primaryActionSystemImage
        self.secondaryActionTitles = secondaryActionTitles
    }

    private static func primaryActionFields(
        _ resolution: SavePlaceActionResolution
    ) -> (title: String, systemImage: String) {
        (resolution.title, resolution.systemImage)
    }

    static func clue(
        title: String,
        contextLine: String,
        trustLine: String = "Savvy found a source, but not enough proof for a place yet."
    ) -> SavePlaceDrawerPresentation {
        let primary = primaryActionFields(SavePlaceActionResolution(kind: .runRecovery))
        return SavePlaceDrawerPresentation(
            state: .clue,
            eyebrow: "Clue · Needs exact place",
            title: title,
            contextLine: contextLine,
            trustLine: trustLine,
            primaryActionTitle: primary.title,
            primaryActionSystemImage: primary.systemImage,
            secondaryActionTitles: ["View source", "Add note", "Save as clue"]
        )
    }

    static func reviewCandidate(
        title: String,
        contextLine: String,
        trustLine: String = "Savvy found a likely place. Review the evidence before stamping it to your map."
    ) -> SavePlaceDrawerPresentation {
        let primary = primaryActionFields(SavePlaceActionResolution(kind: .confirmMapStamp))
        return SavePlaceDrawerPresentation(
            state: .reviewCandidate,
            eyebrow: "Review Candidate · Check before saving",
            title: title,
            contextLine: contextLine,
            trustLine: trustLine,
            primaryActionTitle: primary.title,
            primaryActionSystemImage: primary.systemImage,
            secondaryActionTitles: ["Save", "Reject", "View source"]
        )
    }

    static func unsavedMapCandidate(
        title: String,
        contextLine: String,
        trustLine: String = "Public discovery result, not one of your Savvy memories yet."
    ) -> SavePlaceDrawerPresentation {
        let primary = primaryActionFields(SavePlaceActionResolution(kind: .savePlace))
        return SavePlaceDrawerPresentation(
            state: .unsavedMapCandidate,
            eyebrow: "Public discovery · Not saved yet",
            title: title,
            contextLine: contextLine,
            trustLine: trustLine,
            primaryActionTitle: primary.title,
            primaryActionSystemImage: primary.systemImage,
            secondaryActionTitles: ["Maps"]
        )
    }

    static func mapStamp(
        title: String,
        contextLine: String,
        trustLine: String = "Saved to your place memory."
    ) -> SavePlaceDrawerPresentation {
        let primary = primaryActionFields(SavePlaceActionResolution(kind: .recommendOrder))
        return SavePlaceDrawerPresentation(
            state: .mapStamp,
            eyebrow: "Map Stamp · From your Savvy",
            title: title,
            contextLine: contextLine,
            trustLine: trustLine,
            primaryActionTitle: primary.title,
            primaryActionSystemImage: primary.systemImage,
            secondaryActionTitles: ["Plan around this", "Add private note", "Share Savvy Card", "Edit memory"]
        )
    }

    static func menuOrderDraft(
        title: String,
        contextLine: String,
        trustLine: String = "Savvy can turn this place memory into an order idea before you go."
    ) -> SavePlaceDrawerPresentation {
        SavePlaceDrawerPresentation(
            state: .menuOrderDraft,
            eyebrow: "Order draft · From your Savvy",
            title: title,
            contextLine: contextLine,
            trustLine: trustLine,
            primaryActionTitle: "Draft order idea",
            primaryActionSystemImage: "fork.knife.circle",
            secondaryActionTitles: ["View place memory", "Add private note", "Share Savvy Card"]
        )
    }

    static func actionReceipt(
        title: String,
        contextLine: String,
        trustLine: String = "Tried memory or proof attached."
    ) -> SavePlaceDrawerPresentation {
        let primary = primaryActionFields(SavePlaceActionResolution(kind: .addReview))
        return SavePlaceDrawerPresentation(
            state: .actionReceipt,
            eyebrow: "Action / Receipt · Proof attached",
            title: title,
            contextLine: contextLine,
            trustLine: trustLine,
            primaryActionTitle: primary.title,
            primaryActionSystemImage: primary.systemImage,
            secondaryActionTitles: ["View receipt", "Use again", "More"]
        )
    }

    init(place: Place) {
        switch place.status {
        case .visited:
            self = .actionReceipt(
                title: place.name,
                contextLine: "\(place.category.displayName) · Tried memory",
                trustLine: "Saved place you have marked as tried."
            )
        case .wantToGo:
            self = .mapStamp(
                title: place.name,
                contextLine: "\(place.category.displayName) · Saved memory"
            )
        }
    }

    init(reviewCandidate candidate: PlaceReviewCandidate) {
        if candidate.hasReliableCoordinates {
            self = .reviewCandidate(
                title: candidate.name,
                contextLine: candidate.address.isEmpty ? "Likely match" : candidate.address
            )
        } else {
            self = .clue(
                title: candidate.name,
                contextLine: candidate.city ?? "Source clue"
            )
        }
    }

    init(mapCandidate candidate: SaveMapCandidate) {
        var parts = [candidate.category?.displayName ?? "Place", "Map search"]
        if let distanceLabel = candidate.distanceLabel {
            parts.append(distanceLabel)
        }
        self = .unsavedMapCandidate(
            title: candidate.title,
            contextLine: parts.joined(separator: " · ")
        )
    }
}

struct SaveEvidenceDrawerModel: Hashable {
    var sourceURL: String?
    var sourcePlatform: SourcePlatform?
    var provenanceLabel: String?
    var confidenceLabel: String
    var evidenceAtoms: [SaveEvidenceAtom]
    var missingFields: [String]
    var recoveryQueries: [String]
    var candidateExplanation: String?

    init(result: SaveSearchResult) {
        sourceURL = result.sourceURL
        sourcePlatform = result.sourcePlatform
        provenanceLabel = Self.provenanceLabel(for: result)
        confidenceLabel = Self.confidenceLabel(for: result)
        evidenceAtoms = Self.evidenceAtoms(for: result)
        missingFields = result.missingInfo
        recoveryQueries = result.recoveryQueries
        candidateExplanation = Self.candidateExplanation(for: result)
    }

    private static func provenanceLabel(for result: SaveSearchResult) -> String? {
        switch result.objectType {
        case .sourceOnlyClue:
            return result.sourcePlatform.map { "Clue from \($0.displayName)" } ?? "Source Clue"
        case .pendingCandidate:
            return "Review Candidate; confirm before Map Stamp"
        case .mapVisibleUnsavedPlace:
            return "Unsaved candidate; not a Map Stamp"
        case .savedPlace:
            return "Map Stamp saved in Savvy"
        case .triedMemory:
            return "Visited Map Stamp"
        case .review:
            return "Private review"
        case .tripStop:
            return "Trip stop"
        case .newRecommendation:
            return "Recommendation; no saved memory"
        }
    }

    private static func confidenceLabel(for result: SaveSearchResult) -> String {
        if let confidence = result.confidence {
            return "\(Int((confidence * 100).rounded()))% confidence"
        }
        switch result.objectType {
        case .sourceOnlyClue:
            return "Exact place unconfirmed"
        case .pendingCandidate:
            return "Candidate needs review"
        case .mapVisibleUnsavedPlace:
            return "Map evidence present"
        case .savedPlace:
            return "Map Stamp"
        case .triedMemory, .tripStop:
            return "Map Stamp"
        case .review:
            return "Review evidence"
        case .newRecommendation:
            return "Unsaved recommendation"
        }
    }

    private static func candidateExplanation(for result: SaveSearchResult) -> String? {
        if let confidenceReason = prefixedEvidenceValue("Confidence reason:", in: result.evidence) {
            return "Why Savvy guessed this: \(confidenceReason)"
        }
        switch result.objectType {
        case .sourceOnlyClue:
            return "Savvy is preserving the source clue without creating a Map Stamp."
        case .pendingCandidate:
            return "This can become a Map Stamp only after the place evidence is confirmed."
        case .mapVisibleUnsavedPlace:
            return "This is an unsaved candidate, not a Map Stamp yet."
        case .savedPlace:
            return "This Map Stamp is already saved in Savvy."
        case .newRecommendation:
            return "This is a recommendation, not a saved memory. Choose a concrete place first."
        case .triedMemory, .review, .tripStop:
            return nil
        }
    }

    private static func prefixedEvidenceValue(_ prefix: String, in evidence: [String]) -> String? {
        guard let line = evidence.first(where: { $0.range(of: prefix, options: [.anchored, .caseInsensitive]) != nil }) else {
            return nil
        }
        return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func evidenceAtoms(for result: SaveSearchResult) -> [SaveEvidenceAtom] {
        var atoms: [SaveEvidenceAtom] = []

        if let sourceURL = result.sourceURL, !sourceURL.isEmpty {
            atoms.append(SaveEvidenceAtom(kind: .sourceURL, label: "Source", value: sourceURL))
        } else if result.objectType == .mapVisibleUnsavedPlace {
            atoms.append(SaveEvidenceAtom(kind: .sourceURL, label: "Source", value: "Map result"))
        }

        if let sourcePlatform = result.sourcePlatform {
            atoms.append(SaveEvidenceAtom(kind: .sourceURL, label: "Platform", value: sourcePlatform.displayName))
        }
        if !result.subtitle.isEmpty, result.objectType != .sourceOnlyClue {
            let label = result.objectType == .mapVisibleUnsavedPlace ? "Map label" : "Address"
            atoms.append(SaveEvidenceAtom(kind: .address, label: label, value: result.subtitle))
        }
        if result.latitude != nil, result.longitude != nil {
            atoms.append(SaveEvidenceAtom(kind: .coordinates, label: "Coordinates", value: "present"))
        }
        if let rating = result.rating {
            atoms.append(SaveEvidenceAtom(kind: .rating, label: "Rating", value: String(format: "%.1f", rating)))
        }
        if let reviewCount = result.reviewCount {
            atoms.append(SaveEvidenceAtom(kind: .reviewCount, label: "Reviews", value: "\(reviewCount)"))
        }
        if result.userState == .unsaved {
            atoms.append(SaveEvidenceAtom(kind: .receipt, label: "State", value: "Unsaved; not a Map Stamp"))
        } else if result.objectType == .savedPlace {
            atoms.append(SaveEvidenceAtom(kind: .receipt, label: "State", value: "Saved Map Stamp"))
        }

        for evidence in result.evidence {
            if let atom = SaveEvidenceAtom(evidenceLine: evidence) {
                atoms.append(atom)
            }
        }

        return Self.uniqueAtoms(atoms)
    }

    private static func uniqueAtoms(_ atoms: [SaveEvidenceAtom]) -> [SaveEvidenceAtom] {
        var seen = Set<String>()
        return atoms.filter { atom in
            let key = "\(atom.kind.rawValue)|\(atom.label)|\(atom.value)"
            return seen.insert(key).inserted
        }
    }
}

struct SaveEvidenceAtom: Identifiable, Hashable {
    var id: UUID
    var kind: SaveEvidenceAtomKind
    var label: String
    var value: String

    init(id: UUID = UUID(), kind: SaveEvidenceAtomKind, label: String, value: String) {
        self.id = id
        self.kind = kind
        self.label = label
        self.value = value
    }

    init?(evidenceLine: String) {
        let line = evidenceLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }

        let lowered = line.lowercased()
        if lowered.hasPrefix("source url:") || lowered.hasPrefix("source:") {
            self.init(kind: .sourceURL, label: "Source", value: Self.value(afterColonIn: line))
        } else if lowered.contains("caption") {
            self.init(kind: .caption, label: "Caption clue", value: line)
        } else if lowered.contains("creator") || lowered.contains("provenance") {
            self.init(kind: .creator, label: "Creator/provenance", value: line)
        } else if lowered.contains("venue handle") {
            self.init(kind: .venueHandle, label: "Venue handle", value: line)
        } else if lowered.contains("address") {
            self.init(kind: .address, label: "Address clue", value: line)
        } else if lowered.contains("coordinate") {
            self.init(kind: .coordinates, label: "Coordinates", value: line)
        } else if lowered.contains("rating") {
            self.init(kind: .rating, label: "Rating", value: line)
        } else if lowered.contains("review") {
            self.init(kind: .reviewCount, label: "Review count", value: line)
        } else if lowered.contains("receipt") {
            self.init(kind: .receipt, label: "Receipt", value: line)
        } else {
            self.init(kind: .userNote, label: "Evidence", value: line)
        }
    }

    private static func value(afterColonIn line: String) -> String {
        guard let colon = line.firstIndex(of: ":") else { return line }
        return String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum SaveEvidenceAtomKind: String, Hashable {
    case sourceURL
    case caption
    case creator
    case venueHandle
    case address
    case city
    case coordinates
    case rating
    case reviewCount
    case userNote
    case receipt
}

struct SaveMapCandidate: Identifiable, Hashable {
    var id: String
    var title: String
    var subtitle: String
    var latitude: Double
    var longitude: Double
    var category: PlaceCategory?
    var rating: Double?
    var reviewCount: Int?
    var sourceURL: String?
    var sourcePlatform: SourcePlatform?
    var locationProvider: PlaceMatchProvider?
    var providerPlaceId: String?
    var googlePlaceId: String?
    var photoURL: String?
    var businessPhotoURLs: [String]?
    var distanceMeters: Double?
    var evidence: [String]
    var createdAt: Date

    init(
        id: String = UUID().uuidString,
        title: String,
        subtitle: String,
        latitude: Double,
        longitude: Double,
        category: PlaceCategory? = nil,
        rating: Double? = nil,
        reviewCount: Int? = nil,
        sourceURL: String? = nil,
        sourcePlatform: SourcePlatform? = nil,
        locationProvider: PlaceMatchProvider? = nil,
        providerPlaceId: String? = nil,
        googlePlaceId: String? = nil,
        photoURL: String? = nil,
        businessPhotoURLs: [String]? = nil,
        distanceMeters: Double? = nil,
        evidence: [String] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
        self.category = category
        self.rating = rating
        self.reviewCount = reviewCount
        self.sourceURL = sourceURL
        self.sourcePlatform = sourcePlatform
        self.locationProvider = locationProvider
        self.providerPlaceId = providerPlaceId
        self.googlePlaceId = googlePlaceId
        self.photoURL = photoURL
        self.businessPhotoURLs = businessPhotoURLs
        self.distanceMeters = distanceMeters
        self.evidence = evidence
        self.createdAt = createdAt
    }
}

extension SaveMapCandidate {
    var resolvedGooglePlaceId: String? {
        if let trimmed = googlePlaceId?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            return trimmed
        }
        if locationProvider == .googlePlaces,
           let trimmed = providerPlaceId?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            return trimmed
        }
        if sourcePlatform == .googleMaps,
           let source = sourceURL.flatMap({ URLComponents(string: $0) }),
           source.host == "www.google.com" || source.host == "maps.google.com",
           let queryID = source.queryItems?.first(where: { $0.name == "query_place_id" })?.value?
               .trimmingCharacters(in: .whitespacesAndNewlines),
           !queryID.isEmpty {
            return queryID
        }
        return nil
    }

    var resolvedProviderPlaceId: String? {
        if let trimmed = providerPlaceId?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            if let provider = locationProvider {
                return PlaceProviderMatch.canonicalProviderPlaceId(for: provider, rawID: trimmed)
            }
            return PlaceProviderMatch.isSyntheticAppleCoordinateID(trimmed) ? nil : trimmed
        }
        if let googleID = resolvedGooglePlaceId {
            return googleID
        }
        return nil
    }

    /// Canonical temporary `Place` used to run `Place.matches(_:)` consistently
    /// across candidate cards, manual map search, and save-time deduplication.
    func asMatchingPlace() -> Place {
        let googleID = resolvedGooglePlaceId
        let provider = locationProvider ?? (googleID != nil ? .googlePlaces : nil)
        return Place(
            id: UUID(),
            name: title,
            address: subtitle,
            latitude: latitude,
            longitude: longitude,
            googlePlaceId: googleID,
            category: category ?? .food,
            status: .wantToGo,
            rating: nil,
            note: nil,
            sourceUrl: sourceURL,
            sourcePlatform: sourcePlatform ?? .other,
            coordinateSystem: .wgs84,
            locationProvider: provider,
            providerPlaceId: resolvedProviderPlaceId,
            sourceImageUrl: photoURL,
            businessPhotoUrls: businessPhotoURLs,
            extractedDishes: nil,
            priceRange: nil,
            recommender: nil,
            googleRating: rating,
            googlePriceLevel: nil,
            openingHours: nil,
            createdAt: createdAt
        )
    }

    func existingSavedPlace(in savedPlaces: [Place]) -> Place? {
        let probe = asMatchingPlace()
        return savedPlaces.first { $0.matches(probe) }
    }
    var coordinate: CLLocationCoordinate2D {
        let projected = ChinaCoordinateTransform.mapKitCoordinate(
            latitude: latitude,
            longitude: longitude,
            coordinateSystem: nil
        )
        return CLLocationCoordinate2D(latitude: projected.latitude, longitude: projected.longitude)
    }

    var hasTrustworthyCoordinate: Bool {
        SaveChromeNavigation.isTrustworthyMapCoordinate(coordinate)
    }

    var businessPhotoURLStrings: [String] {
        var values = businessPhotoURLs ?? []
        if let photoURL {
            values.insert(photoURL, at: 0)
        }
        return values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .removingDuplicates()
    }

    func matches(_ other: SaveMapCandidate) -> Bool {
        let nearby = abs(latitude - other.latitude) < 0.0008 &&
            abs(longitude - other.longitude) < 0.0008
        let sameName = title.localizedCaseInsensitiveCompare(other.title) == .orderedSame
        return sameName && nearby
    }

    var distanceLabel: String? {
        distanceMeters.map(Self.distanceLabel)
    }

    var shareSubject: String {
        "Savvy Map Result: \(title)"
    }

    var saveShareURL: URL? {
        SharedPlaceData.from(candidate: self).toURL()
    }

    var shareText: String {
        var lines = [
            "Savvy Map Result",
            title,
            subtitle
        ]

        if let category {
            lines.append("Category: \(category.displayName)")
        }
        if let rating {
            lines.append("Rating: \(String(format: "%.1f", rating))")
        }
        if let reviewCount {
            lines.append("Reviews: \(reviewCount)")
        }
        if let distanceLabel {
            lines.append("Distance: \(distanceLabel)")
        }
        if let safeSourceURL = ShareRoutePayloadSanitizer.publicURL(from: sourceURL) {
            lines.append("Source: \(safeSourceURL.absoluteString)")
        }
        if let saveShareURL {
            lines.append("Open in Savvy: \(saveShareURL.absoluteString)")
        }

        return lines.joined(separator: "\n")
    }

    var shareMessage: String {
        var parts = [subtitle]
        if let category {
            parts.append(category.displayName)
        }
        if let rating {
            parts.append(String(format: "%.1f stars", rating))
        }
        if let reviewCount {
            parts.append("\(reviewCount) reviews")
        }
        if let distanceLabel {
            parts.append(distanceLabel)
        }
        return parts.joined(separator: " · ")
    }

    var shareAreaLabel: String {
        if let resolved = SaveAddressLocality.resolve(subtitle)?.label
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !resolved.isEmpty,
           !Self.isStandalonePostcode(resolved) {
            return resolved
        }
        let parts = subtitle
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !Self.isStandalonePostcode($0) }
        if parts.count >= 2 { return parts[parts.count - 2] }
        return parts.first ?? ""
    }

    private static func isStandalonePostcode(_ value: String) -> Bool {
        let normalized = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .applyingTransform(.fullwidthToHalfwidth, reverse: false)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? value.trimmingCharacters(in: .whitespacesAndNewlines)
        return SaveAddressLocality.isStandalonePostcodeToken(normalized)
    }

    var shareNote: String? {
        var parts: [String] = []
        if let rating {
            parts.append(String(format: "%.1f stars", rating))
        }
        if let reviewCount {
            parts.append("\(reviewCount) reviews")
        }
        if let distanceLabel {
            parts.append(distanceLabel)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var appleMapsURL: URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [
            URLQueryItem(name: "q", value: title),
            URLQueryItem(name: "ll", value: "\(latitude),\(longitude)")
        ]
        return components?.url
    }

    private static func distanceLabel(_ meters: Double) -> String {
        if meters >= 1_000 {
            return String(format: "%.1f km away", meters / 1_000)
        }
        return "\(Int(meters.rounded())) m away"
    }
}


struct FoodPlaceOrderAnalysis: Equatable {
    var title: String
    var message: String
    var citedEvidence: [String]
    var recommendedItems: [RecommendedItem]
    var placeID: String?
}

struct FoodPlaceAnalysisService {
    private let insightService: FoodPlaceInsightService

    init(insightService: FoodPlaceInsightService = FoodPlaceInsightService()) {
        self.insightService = insightService
    }

    func whatShouldIOrder(
        at place: Place,
        outputLanguage: AppLanguage = .english
    ) -> SaveAIResponse {
        let analysis = orderAnalysis(for: place, outputLanguage: outputLanguage)
        return SaveAIResponse(
            componentType: .message,
            title: analysis.title,
            placeIds: analysis.placeID.map { [$0] } ?? [],
            navigationPlaceId: analysis.placeID,
            transportMode: .walking,
            itineraryDays: [],
            messageText: analysis.message,
            mapAction: MapActionData(
                type: .focusRegion,
                placeIds: analysis.placeID.map { [$0] },
                lat: place.latitude,
                lng: place.longitude,
                span: 0.01
            ),
            aiMessage: analysis.message
        )
    }

    func orderAnalysis(
        for place: Place,
        outputLanguage: AppLanguage = .english
    ) -> FoodPlaceOrderAnalysis {
        guard let insight = insightService.insight(for: place) else {
            let message = outputLanguage.localized(
                english: "I do not have saved order evidence for \(place.name) yet, so I will not invent a dish. Add a saved note or source clue with the item you want Savvy to remember.",
                traditionalChinese: "我目前沒有「\(place.name)」的已保存點餐證據，所以不會編造菜名。可以新增筆記或來源線索，讓 Savvy 記住推薦品項。",
                simplifiedChinese: "我目前没有“\(place.name)”的已保存点餐证据，所以不会编造菜名。可以添加笔记或来源线索，让 Savvy 记住推荐菜品。",
                japanese: "「\(place.name)」の保存済み注文メモがまだないため、料理名を作り出すことはしません。覚えておきたいメニューがあれば、メモや手がかりを追加してください。",
                korean: "‘\(place.name)’에 저장된 주문 근거가 아직 없어 메뉴를 지어내지 않을게요. Savvy가 기억하길 원하는 메뉴를 메모나 출처 단서로 추가해 주세요."
            )
            return FoodPlaceOrderAnalysis(
                title: outputLanguage.localized(
                    english: "No saved order clue yet",
                    traditionalChinese: "尚無已保存點餐線索",
                    simplifiedChinese: "暂无已保存点餐线索",
                    japanese: "注文の手がかりがまだありません",
                    korean: "저장된 주문 단서가 아직 없어요"
                ),
                message: message,
                citedEvidence: [],
                recommendedItems: [],
                placeID: place.id.uuidString
            )
        }
        return orderAnalysis(for: insight, placeID: place.id.uuidString, outputLanguage: outputLanguage)
    }

    func orderAnalysis(
        for insight: FoodPlaceInsight,
        placeID: String? = nil,
        outputLanguage: AppLanguage = .english
    ) -> FoodPlaceOrderAnalysis {
        let citedEvidence = groundedEvidence(from: insight)
        if !insight.recommendedItems.isEmpty {
            let items = insight.recommendedItems.prefix(3).map(\.displayText).joined(separator: ", ")
            let context = supportingContext(from: insight, outputLanguage: outputLanguage)
            let source = sourceLine(from: insight, outputLanguage: outputLanguage)
            let message = outputLanguage.localized(
                english: "Order \(items).\(context) This is based only on your saved Savvy evidence\(source).",
                traditionalChinese: "可以點 \(items)。\(context) 這只根據你已保存的 Savvy 證據\(source)。",
                simplifiedChinese: "可以点 \(items)。\(context) 以上仅基于你已保存的 Savvy 证据\(source)。",
                japanese: "おすすめは \(items) です。\(context) これは保存済みの Savvy の根拠のみに基づいています\(source)。",
                korean: "\(items)을(를) 추천해요.\(context) 저장된 Savvy 근거만을 바탕으로 안내했어요\(source)."
            )
            return FoodPlaceOrderAnalysis(
                title: outputLanguage.localized(
                    english: "What to order at \(insight.title)",
                    traditionalChinese: "在「\(insight.title)」點什麼",
                    simplifiedChinese: "在“\(insight.title)”点什么",
                    japanese: "「\(insight.title)」で注文するもの",
                    korean: "‘\(insight.title)’에서 추천 메뉴"
                ),
                message: message,
                citedEvidence: citedEvidence,
                recommendedItems: Array(insight.recommendedItems.prefix(3)),
                placeID: placeID
            )
        }

        let fallbackClue = firstNonDishClue(from: insight, outputLanguage: outputLanguage)
        let message = outputLanguage.localized(
            english: "I do not have a saved dish for \(insight.title) yet, so I will not invent a menu item.\(fallbackClue)",
            traditionalChinese: "我目前沒有「\(insight.title)」的已保存菜名，所以不會編造菜單品項。\(fallbackClue)",
            simplifiedChinese: "我目前没有“\(insight.title)”的已保存菜名，所以不会编造菜单项。\(fallbackClue)",
            japanese: "「\(insight.title)」の保存済み料理名がまだないため、メニューを作り出すことはしません。\(fallbackClue)",
            korean: "‘\(insight.title)’에 저장된 메뉴 이름이 아직 없어 메뉴를 지어내지 않을게요.\(fallbackClue)"
        )
        return FoodPlaceOrderAnalysis(
            title: outputLanguage.localized(
                english: "No saved dish yet",
                traditionalChinese: "尚無已保存菜名",
                simplifiedChinese: "暂无已保存菜名",
                japanese: "保存済みの料理名がまだありません",
                korean: "저장된 메뉴가 아직 없어요"
            ),
            message: message,
            citedEvidence: citedEvidence,
            recommendedItems: [],
            placeID: placeID
        )
    }

    private func groundedEvidence(from insight: FoodPlaceInsight) -> [String] {
        var evidence: [String] = []
        evidence.append(contentsOf: insight.recommendedItems.map { "Recommended item: \($0.displayText)" })
        evidence.append(contentsOf: insight.highlights.map { "Highlight: \($0)" })
        evidence.append(contentsOf: insight.vibeTags.map { "Vibe: \($0)" })
        evidence.append(contentsOf: insight.accessNotes.map { "Access: \($0)" })
        evidence.append(contentsOf: insight.evidence)
        return evidence.removingDuplicatesForFoodInsight()
    }

    private func supportingContext(from insight: FoodPlaceInsight, outputLanguage: AppLanguage) -> String {
        if let highlight = insight.highlights.first?.trimmingCharacters(in: .whitespacesAndNewlines), !highlight.isEmpty {
            return outputLanguage.localized(
                english: " Saved note: \(highlight).",
                traditionalChinese: " 已保存筆記：\(highlight)。",
                simplifiedChinese: " 已保存笔记：\(highlight)。",
                japanese: " 保存済みメモ：\(highlight)。",
                korean: " 저장된 메모: \(highlight)."
            )
        }
        if let vibe = insight.vibeTags.first?.trimmingCharacters(in: .whitespacesAndNewlines), !vibe.isEmpty {
            return outputLanguage.localized(
                english: " Saved vibe: \(vibe).",
                traditionalChinese: " 已保存氛圍：\(vibe)。",
                simplifiedChinese: " 已保存氛围：\(vibe)。",
                japanese: " 保存済みの雰囲気：\(vibe)。",
                korean: " 저장된 분위기: \(vibe)."
            )
        }
        return ""
    }

    private func sourceLine(from insight: FoodPlaceInsight, outputLanguage: AppLanguage) -> String {
        if let handle = insight.sourceHandle?.trimmingCharacters(in: .whitespacesAndNewlines), !handle.isEmpty {
            return outputLanguage.localized(
                english: " from @\(handle)",
                traditionalChinese: "，來源是 @\(handle)",
                simplifiedChinese: "，来源是 @\(handle)",
                japanese: "（出典：@\(handle)）",
                korean: " (출처: @\(handle))"
            )
        }
        if insight.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return outputLanguage.localized(
                english: " from the saved source",
                traditionalChinese: "，來源是已保存連結",
                simplifiedChinese: "，来源是已保存链接",
                japanese: "（保存済みリンクより）",
                korean: " (저장된 출처 기준)"
            )
        }
        return ""
    }

    private func firstNonDishClue(from insight: FoodPlaceInsight, outputLanguage: AppLanguage) -> String {
        if let highlight = insight.highlights.first?.trimmingCharacters(in: .whitespacesAndNewlines), !highlight.isEmpty {
            return outputLanguage.localized(
                english: " Saved clue: \(highlight).",
                traditionalChinese: " 已保存線索：\(highlight)。",
                simplifiedChinese: " 已保存线索：\(highlight)。",
                japanese: " 保存済みの手がかり：\(highlight)。",
                korean: " 저장된 단서: \(highlight)."
            )
        }
        if let vibe = insight.vibeTags.first?.trimmingCharacters(in: .whitespacesAndNewlines), !vibe.isEmpty {
            return outputLanguage.localized(
                english: " Saved vibe: \(vibe).",
                traditionalChinese: " 已保存氛圍：\(vibe)。",
                simplifiedChinese: " 已保存氛围：\(vibe)。",
                japanese: " 保存済みの雰囲気：\(vibe)。",
                korean: " 저장된 분위기: \(vibe)."
            )
        }
        if let access = insight.accessNotes.first?.trimmingCharacters(in: .whitespacesAndNewlines), !access.isEmpty {
            return outputLanguage.localized(
                english: " Saved access note: \(access).",
                traditionalChinese: " 已保存交通/到訪線索：\(access)。",
                simplifiedChinese: " 已保存交通/到访线索：\(access)。",
                japanese: " 保存済みのアクセス情報：\(access)。",
                korean: " 저장된 방문/이동 메모: \(access)."
            )
        }
        return ""
    }
}

private extension Array where Element == String {
    func removingDuplicates() -> [String] {
        var seen: Set<String> = []
        return filter { seen.insert($0).inserted }
    }
}

struct SavePlaceDraft: Hashable {
    var title: String
    var address: String?
    var latitude: Double?
    var longitude: Double?
    var category: PlaceCategory?
    var sourceURL: String?
    var sourcePlatform: SourcePlatform?
    var evidence: [String]
    var externalRating: Double?
    var externalReviewCount: Int?
}

/// O(1)-amortized lookup index for checking many map candidates against a user's
/// saved places without O(candidates * savedPlaces) Unicode normalization or
/// `CLLocation` allocations. Preserves exact `Place.matches(_:)` semantics and
/// first-match ordering.
struct SavedPlaceLookupIndex {
    private struct ProviderKey: Hashable {
        let provider: PlaceMatchProvider
        let id: String
    }

    private let places: [Place]
    private let indexByID: [UUID: Int]
    private let indicesByGoogleID: [String: [Int]]
    private let indicesByProviderKey: [ProviderKey: [Int]]
    private let indicesByNormalizedName: [String: [Int]]

    init(places: [Place]) {
        self.places = places
        var byID: [UUID: Int] = [:]
        byID.reserveCapacity(places.count)
        var byGoogleID: [String: [Int]] = [:]
        var byProviderKey: [ProviderKey: [Int]] = [:]
        var byNormalizedName: [String: [Int]] = [:]
        byNormalizedName.reserveCapacity(places.count)

        for (index, place) in places.enumerated() {
            if byID[place.id] == nil {
                byID[place.id] = index
            }
            if let googleID = place.googlePlaceId?.trimmingCharacters(in: .whitespacesAndNewlines),
               !googleID.isEmpty {
                byGoogleID[googleID, default: []].append(index)
            }
            if let provider = place.locationProvider,
               let rawProviderID = place.providerPlaceId?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawProviderID.isEmpty {
                byProviderKey[ProviderKey(provider: provider, id: rawProviderID), default: []].append(index)
            }
            let normalizedName = place.name.normalizedVenueIdentity
            if !normalizedName.isEmpty {
                byNormalizedName[normalizedName, default: []].append(index)
            }
        }

        self.indexByID = byID
        self.indicesByGoogleID = byGoogleID
        self.indicesByProviderKey = byProviderKey
        self.indicesByNormalizedName = byNormalizedName
    }

    func firstMatch(for probe: Place) -> Place? {
        guard !places.isEmpty else { return nil }
        var bestIndex: Int? = indexByID[probe.id]

        func consider(_ indices: [Int]?) {
            guard let indices else { return }
            for idx in indices {
                if let currentBest = bestIndex, idx >= currentBest { break }
                if places[idx].matches(probe) {
                    bestIndex = idx
                    break
                }
            }
        }

        if let provider = probe.locationProvider,
           let providerID = probe.providerPlaceId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !providerID.isEmpty {
            consider(indicesByProviderKey[ProviderKey(provider: provider, id: providerID)])
        }
        if let googleID = probe.googlePlaceId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !googleID.isEmpty {
            consider(indicesByGoogleID[googleID])
        }
        let normalizedName = probe.name.normalizedVenueIdentity
        if !normalizedName.isEmpty {
            consider(indicesByNormalizedName[normalizedName])
        }

        return bestIndex.map { places[$0] }
    }

    func contains(_ candidate: SaveMapCandidate) -> Bool {
        firstMatch(for: candidate.asMatchingPlace()) != nil
    }
}

extension PlaceProviderMatch {
    /// Synthetic Apple Maps IDs (`"apple-<name>-<lat>-<lng>"`) embed floating-point
    /// coordinates and vary on slight coordinate jitter. Drop them so `Place.matches(_:)`
    /// uses canonical normalized-name + <120m distance instead of failing an ID comparison.
    static func isSyntheticAppleCoordinateID(_ rawID: String) -> Bool {
        let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("apple-") else { return false }
        guard let beforeLng = popTrailingSignedDecimalCoordinate(from: trimmed[...], range: -180...180),
              let beforeLat = popTrailingSignedDecimalCoordinate(from: beforeLng, range: -90...90),
              beforeLat.hasPrefix("apple-"),
              beforeLat.count > "apple-".count else {
            return false
        }
        return true
    }

    private static func popTrailingSignedDecimalCoordinate(
        from value: Substring,
        range: ClosedRange<Double>
    ) -> Substring? {
        guard let lastDash = value.lastIndex(of: "-") else { return nil }
        let afterDash = value[value.index(after: lastDash)...]
        guard !afterDash.isEmpty,
              afterDash.contains("."),
              afterDash.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "." }) else {
            return nil
        }
        let beforeDash = value[..<lastDash]
        let numberText: Substring
        let remaining: Substring
        if beforeDash.hasSuffix("-") {
            numberText = value[lastDash...]
            remaining = beforeDash.dropLast()
        } else {
            numberText = afterDash
            remaining = beforeDash
        }
        guard let parsed = Double(numberText),
              parsed.isFinite,
              range.contains(parsed) else {
            return nil
        }
        return remaining
    }

    static func canonicalProviderPlaceId(for provider: PlaceMatchProvider, rawID: String) -> String? {
        let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if provider == .appleMaps, isSyntheticAppleCoordinateID(trimmed) {
            return nil
        }
        return trimmed
    }

    /// Canonical temporary `Place` (with WGS-84 coordinates and provider IDs)
    /// used to match inline provider search results against saved places.
    func asMatchingPlace() -> Place {
        let wgs84 = ChinaCoordinateTransform.wgs84Coordinate(
            latitude: latitude,
            longitude: longitude,
            coordinateSystem: coordinateSystem.rawValue
        )
        let providerID = Self.canonicalProviderPlaceId(for: provider, rawID: id)
        let sourcePlatform: SourcePlatform = switch provider {
        case .amap: .amap
        case .appleMaps: .appleMaps
        case .googlePlaces: .googleMaps
        case .baidu: .baidu
        }
        return Place(
            id: UUID(),
            name: name,
            address: address,
            latitude: wgs84.latitude,
            longitude: wgs84.longitude,
            googlePlaceId: provider == .googlePlaces ? providerID : nil,
            category: PlaceCategory.from(googleTypes: types) ?? .food,
            status: .wantToGo,
            rating: nil,
            note: nil,
            sourceUrl: mapURL,
            sourcePlatform: sourcePlatform,
            coordinateSystem: .wgs84,
            locationProvider: provider,
            providerPlaceId: providerID,
            sourceImageUrl: nil,
            extractedDishes: nil,
            priceRange: nil,
            recommender: nil,
            googleRating: rating,
            googlePriceLevel: priceLevel,
            openingHours: nil,
            createdAt: Date()
        )
    }

    func existingSavedPlace(in savedPlaces: [Place]) -> Place? {
        let probe = asMatchingPlace()
        return savedPlaces.first { $0.matches(probe) }
    }
}

enum SavePlaceDraftError: LocalizedError {
    case notSaveableMapCandidate
    case missingCoordinates

    func message(language: AppLanguage) -> String {
        switch self {
        case .notSaveableMapCandidate:
            return language.localized(
                english: "Choose a specific place on the map before saving.",
                traditionalChinese: "請先在地圖上選擇確切地點再收藏。",
                simplifiedChinese: "请先在地图上选择确切地点再收藏。",
                japanese: "保存する前に地図上で正確な場所を選んでください。",
                korean: "저장하기 전에 지도에서 정확한 장소를 선택해 주세요."
            )
        case .missingCoordinates:
            return language.localized(
                english: "This place needs a confirmed location before it can be saved.",
                traditionalChinese: "這個地點需要先確認位置才能收藏。",
                simplifiedChinese: "这个地点需要先确认位置才能收藏。",
                japanese: "保存するにはこの場所の位置情報が必要です。",
                korean: "저장하려면 이 장소의 정확한 위치가 필요해요."
            )
        }
    }

    var errorDescription: String? {
        message(language: .english)
    }
}

enum SaveSearchUserState: String, Codable, CaseIterable, Hashable {
    case wantToGo = "want_to_go"
    case waitingReview = "waiting_review"
    case sourceOnly = "source_only"
    case visited = "visited"
    case reviewed = "reviewed"
    case unsaved = "unsaved"

    var displayName: String {
        switch self {
        case .wantToGo: return "Saved"
        case .waitingReview: return "Needs review"
        case .sourceOnly: return "Needs one more clue"
        case .visited: return "Visited"
        case .reviewed: return "Reviewed"
        case .unsaved: return "Unsaved"
        }
    }

    func displayName(language: AppLanguage) -> String {
        switch self {
        case .wantToGo:
            return language.localized(
                english: "Saved",
                traditionalChinese: "已保存",
                simplifiedChinese: "已保存",
                japanese: "保存済み",
                korean: "저장됨"
            )
        case .waitingReview:
            return language.localized(
                english: "Needs review",
                traditionalChinese: "需要確認",
                simplifiedChinese: "需要确认",
                japanese: "要確認",
                korean: "확인 필요"
            )
        case .sourceOnly:
            return language.localized(
                english: "Needs one more clue",
                traditionalChinese: "還需要線索",
                simplifiedChinese: "还需要线索",
                japanese: "手がかりが不足",
                korean: "단서 추가 필요"
            )
        case .visited:
            return language.localized(
                english: "Visited",
                traditionalChinese: "去過",
                simplifiedChinese: "去过",
                japanese: "訪問済み",
                korean: "방문함"
            )
        case .reviewed:
            return language.localized(
                english: "Reviewed",
                traditionalChinese: "已評論",
                simplifiedChinese: "已评价",
                japanese: "レビュー済み",
                korean: "리뷰 완료"
            )
        case .unsaved:
            return language.localized(
                english: "Unsaved",
                traditionalChinese: "未保存",
                simplifiedChinese: "未保存",
                japanese: "未保存",
                korean: "미저장"
            )
        }
    }
}

enum SaveReviewVisibility: String, Codable, Hashable {
    case privateOnly = "private"
    case shareableSnapshot = "shareable_snapshot"
}

enum SaveReceiptProofKind: String, Codable, Hashable {
    case sourceLink = "source_link"
    case mapConfirmed = "map_confirmed"
    case visitMarked = "visit_marked"
    case receiptCommitment = "receipt_commitment"
}

struct SaveReceiptProofRef: Codable, Hashable {
    var kind: SaveReceiptProofKind
    var label: String
    var url: String?
    var commitmentHash: String?
}

struct SavePrivateReviewDraft: Identifiable, Codable, Hashable {
    var id: UUID
    var placeId: UUID
    var rating: Double?
    var tags: [String]
    var note: String
    var visitDate: Date
    var visibility: SaveReviewVisibility
    var proofRefs: [SaveReceiptProofRef]
    var createdAt: Date

    init(
        id: UUID = UUID(),
        placeId: UUID,
        rating: Double? = nil,
        tags: [String] = [],
        note: String = "",
        visitDate: Date = Date(),
        visibility: SaveReviewVisibility = .privateOnly,
        proofRefs: [SaveReceiptProofRef] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.placeId = placeId
        self.rating = rating
        self.tags = tags
        self.note = note
        self.visitDate = visitDate
        self.visibility = visibility
        self.proofRefs = proofRefs
        self.createdAt = createdAt
    }
}

struct SaveSearchResult: Identifiable, Hashable {
    var id: String
    var objectType: SaveSearchObjectType
    var userState: SaveSearchUserState
    var title: String
    var subtitle: String
    var statusLabel: String
    var sourceURL: String?
    var sourcePlatform: SourcePlatform?
    var category: PlaceCategory?
    var cityOrArea: String?
    var latitude: Double?
    var longitude: Double?
    var rating: Double?
    var reviewCount: Int?
    var confidence: Double?
    var missingInfo: [String]
    var evidence: [String]
    var recoveryQueries: [String]
    var createdAt: Date
    var canRunRecovery: Bool
    var isRecommendationShell: Bool
    var primaryAction: SaveSearchPrimaryAction
    var distanceMeters: Double? = nil
    var photoURL: String? = nil
    var businessPhotoURLs: [String]? = nil
    var placeHighlights: [String] = []
    var recommendedItems: [RecommendedItem] = []
    var vibeTags: [String] = []
    var accessNotes: [String] = []
    var sourceHandle: String? = nil

    var searchText: String {
        [
            title,
            subtitle,
            statusLabel,
            sourceURL,
            sourcePlatform?.displayName,
            category?.displayName,
            cityOrArea,
            rating.map { "rating \($0)" },
            reviewCount.map { "reviews \($0)" },
            missingInfo.joined(separator: " "),
            evidence.joined(separator: " "),
            recoveryQueries.joined(separator: " "),
            placeHighlights.joined(separator: " "),
            recommendedItems.map(\.displayText).joined(separator: " "),
            vibeTags.joined(separator: " "),
            accessNotes.joined(separator: " "),
            sourceHandle,
        ]
        .compactMap { $0 }
        .joined(separator: " ")
    }

    var agentDrawer: SaveAgentActionDrawerModel {
        SaveAgentActionDrawerModel(result: self)
    }

    var evidenceDrawer: SaveEvidenceDrawerModel {
        SaveEvidenceDrawerModel(result: self)
    }
}

extension SaveSearchResult {
    var businessPhotoURLStrings: [String] {
        var values = businessPhotoURLs ?? []
        if let photoURL {
            values.insert(photoURL, at: 0)
        }
        return values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .removingDuplicates()
    }

    var distanceLabel: String? {
        distanceMeters.map(Self.distanceLabel)
    }

    var shareSubject: String {
        "Savvy Place: \(title)"
    }

    var saveShareURL: URL? {
        SharedPlaceData.from(result: self)?.toURL()
    }

    var shareText: String {
        var lines = [
            "Savvy Place",
            title,
            subtitle,
            "Type: \(objectType.displayName)",
            "State: \(userState.displayName)"
        ]

        if let category {
            lines.append("Category: \(category.displayName)")
        }
        if let rating {
            lines.append("Rating: \(String(format: "%.1f", rating))")
        }
        if let reviewCount {
            lines.append("Reviews: \(reviewCount)")
        }
        if let safeSourceURL = ShareRoutePayloadSanitizer.publicURL(from: sourceURL) {
            lines.append("Source: \(safeSourceURL.absoluteString)")
        }
        if let saveShareURL {
            lines.append("Open in Savvy: \(saveShareURL.absoluteString)")
        }
        if !missingInfo.isEmpty {
            lines.append("Needs: \(missingInfo.joined(separator: ", "))")
        }

        return lines.joined(separator: "\n")
    }

    var shareMessage: String {
        var parts = [subtitle]
        if let category {
            parts.append(category.displayName)
        }
        if let rating {
            parts.append(String(format: "%.1f stars", rating))
        }
        if let reviewCount {
            parts.append("\(reviewCount) reviews")
        }
        return parts.joined(separator: " · ")
    }

    var shareNote: String? {
        var parts: [String] = []
        if let rating {
            parts.append(String(format: "%.1f stars", rating))
        }
        if let reviewCount {
            parts.append("\(reviewCount) reviews")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func distanceLabel(_ meters: Double) -> String {
        if meters >= 1_000 {
            return String(format: "%.1f km away", meters / 1_000)
        }
        return "\(Int(meters.rounded())) m away"
    }
}

struct SaveSearchSection: Identifiable, Hashable {
    var id: String
    var label: String?
    var title: String
    var subtitle: String
    var results: [SaveSearchResult]
    var emptyMessage: String?
    var showsNearbySearchAction: Bool

    init(
        id: String,
        label: String? = nil,
        title: String,
        subtitle: String,
        results: [SaveSearchResult],
        emptyMessage: String? = nil,
        showsNearbySearchAction: Bool = false
    ) {
        self.id = id
        self.label = label
        self.title = title
        self.subtitle = subtitle
        self.results = results
        self.emptyMessage = emptyMessage
        self.showsNearbySearchAction = showsNearbySearchAction
    }
}

struct SaveSearchFollowUpChoice: Identifiable, Hashable {
    var id: String
    var label: String
    var prompt: String
    var systemImage: String

    init(id: String, label: String, prompt: String, systemImage: String) {
        self.id = id
        self.label = label
        self.prompt = prompt
        self.systemImage = systemImage
    }
}

struct SaveAgentGrounding: Equatable {
    var allowedResultIDs: [String]
    var sectionIDs: [String]
    var hasContext: Bool

    init(sections: [SaveSearchSection]) {
        allowedResultIDs = sections.flatMap { section in
            section.results.map(\.id)
        }
        sectionIDs = sections
            .filter { section in
                !section.results.isEmpty ||
                    section.emptyMessage?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ||
                    section.showsNearbySearchAction
            }
            .map(\.id)
        hasContext = !allowedResultIDs.isEmpty || !sectionIDs.isEmpty
    }
}

struct SaveAgentAnswer: Equatable {
    enum Source: String, Equatable {
        case deterministic
        case groundedLLM
    }

    var message: String
    var source: Source
    var grounding: SaveAgentGrounding

    init(message: String, source: Source, grounding: SaveAgentGrounding) {
        self.message = message.trimmingCharacters(in: .whitespacesAndNewlines)
        self.source = source
        self.grounding = grounding
    }
}

struct SaveSearchResponse: Equatable {
    var query: String
    var assistantMessage: String?
    var agentAnswer: SaveAgentAnswer?
    var fromYourSave: SaveSearchSection
    var additionalSections: [SaveSearchSection]
    var newRecommendations: SaveSearchSection
    var followUpChoices: [SaveSearchFollowUpChoice]

    init(
        query: String,
        assistantMessage: String? = nil,
        agentAnswer: SaveAgentAnswer? = nil,
        fromYourSave: SaveSearchSection,
        additionalSections: [SaveSearchSection] = [],
        newRecommendations: SaveSearchSection,
        followUpChoices: [SaveSearchFollowUpChoice] = []
    ) {
        self.query = query
        self.assistantMessage = assistantMessage
        self.agentAnswer = agentAnswer
        self.fromYourSave = fromYourSave
        self.additionalSections = additionalSections
        self.newRecommendations = newRecommendations
        self.followUpChoices = followUpChoices
    }
}

extension SaveSearchResponse {
    var resolvedAgentAnswer: SaveAgentAnswer? {
        if let agentAnswer {
            return agentAnswer
        }
        guard let assistantMessage,
              !assistantMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }
        return SaveAgentAnswer(
            message: assistantMessage,
            source: .deterministic,
            grounding: groundedAnswerGrounding
        )
    }

    mutating func replaceAgentAnswer(_ message: String, source: SaveAgentAnswer.Source) {
        assistantMessage = message
        agentAnswer = SaveAgentAnswer(
            message: message,
            source: source,
            grounding: groundedAnswerGrounding
        )
    }

    var groundedAnswerGrounding: SaveAgentGrounding {
        SaveAgentGrounding(sections: groundedAnswerSections)
    }

    var shouldAutoSearchNearbyUnsavedCandidates: Bool {
        fromYourSave.results.isEmpty &&
            newRecommendations.showsNearbySearchAction &&
            newRecommendations.results.isEmpty
    }

    var groundedAnswerSections: [SaveSearchSection] {
        let savedAndReviewSections = saveUsedEvidenceSections
        if isNearbyRecommendationResponse {
            guard fromYourSave.results.isEmpty else { return savedAndReviewSections }
            return savedAndReviewSections + [newRecommendations]
        }
        return savedAndReviewSections + farSavedSections + [newRecommendations]
    }

    var saveUsedEvidenceSections: [SaveSearchSection] {
        ([fromYourSave] + reviewCandidateSections)
            .filter { !$0.results.isEmpty || $0.emptyMessage != nil || $0.showsNearbySearchAction }
    }

    var farSavedSections: [SaveSearchSection] {
        additionalSections.filter { $0.id == "saved-but-not-nearby" }
    }

    var publicDiscoverySections: [SaveSearchSection] {
        [newRecommendations].filter { !$0.results.isEmpty || $0.emptyMessage != nil || $0.showsNearbySearchAction }
    }

    var primaryAnswerDisplaySections: [SaveSearchSection] {
        [fromYourSave, newRecommendations]
            .filter { !$0.results.isEmpty || $0.emptyMessage != nil || $0.showsNearbySearchAction }
    }

    var contextDisplaySections: [SaveSearchSection] {
        additionalSections
            .filter { !$0.results.isEmpty || $0.emptyMessage != nil || $0.showsNearbySearchAction }
    }

    var secondaryDisplaySections: [SaveSearchSection] {
        if isNearbyRecommendationResponse, fromYourSave.results.isEmpty {
            return publicDiscoverySections + farSavedSections
        }
        return farSavedSections + publicDiscoverySections
    }

    private var isNearbyRecommendationResponse: Bool {
        fromYourSave.id == "from-your-save-nearby"
    }

    private var reviewCandidateSections: [SaveSearchSection] {
        additionalSections.filter { $0.id == "review-candidates" }
    }

    func recommendationAnalysisReceiptDraft(shownAt: Date = Date()) -> RecommendationAnalysisReceiptDraft? {
        guard let answer = resolvedAgentAnswer else { return nil }
        let snapshots = groundedAnswerSections
            .flatMap(\.results)
            .prefix(8)
            .map(RecommendationAnalysisResultSnapshot.init(result:))
        guard !snapshots.isEmpty else { return nil }

        let signals = recommendationAnalysisPreferenceSignals
        return RecommendationAnalysisReceiptDraft(
            query: query,
            answerSource: answer.source.rawValue,
            answerMessage: answer.message,
            resultSnapshots: Array(snapshots),
            preferenceSignals: signals,
            publicFallbackUsed: fromYourSave.results.isEmpty && !newRecommendations.results.isEmpty,
            shownAt: shownAt
        )
    }

    var recommendationAnalysisPreferenceSignals: [String] {
        var signals = Set<String>()
        let results = groundedAnswerSections.flatMap(\.results)

        for result in results.prefix(8) {
            signals.insert("source:\(recommendationAnalysisSource(for: result))")
            if let category = result.category {
                signals.insert("category:\(category.rawValue)")
            }
            if let rating = result.rating {
                if rating >= 4.5 {
                    signals.insert("rating:high")
                } else if rating >= 4.0 {
                    signals.insert("rating:positive")
                }
            }
            if result.evidence.contains(where: { $0.localizedCaseInsensitiveContains("visited") }) {
                signals.insert("visited_memory")
            }
        }

        if query.localizedCaseInsensitiveContains("nearby") || query.contains("附近") {
            signals.insert("nearby")
        }
        signals.insert("proof_level:user_confirmed_place")
        return Array(Array(signals).sorted().prefix(12))
    }

    private func recommendationAnalysisSource(for result: SaveSearchResult) -> String {
        switch result.objectType {
        case .triedMemory:
            return "visited_memory"
        case .savedPlace, .review, .tripStop:
            return "saved_memory"
        case .pendingCandidate, .sourceOnlyClue:
            return "review_candidate"
        case .mapVisibleUnsavedPlace, .newRecommendation:
            return "public_quality"
        }
    }
}

struct RecommendationAnalysisReceiptDraft {
    var query: String
    var answerSource: String
    var answerMessage: String
    var resultSnapshots: [RecommendationAnalysisResultSnapshot]
    var preferenceSignals: [String]
    var publicFallbackUsed: Bool
    var shownAt: Date

    var body: [String: Any] {
        [
            "agent_id": "save-ios",
            "request": [
                "intent": query,
                "constraints": preferenceSignals,
                "proof_level_min": "user_confirmed_place",
                "shown_at": shownAt.ISO8601Format(),
            ],
            "output": [
                "answer_source": answerSource,
                "answer_message": answerMessage,
                "public_fallback_used": publicFallbackUsed,
                "results": resultSnapshots.map(\.body),
                "preference_signals": preferenceSignals,
            ],
        ]
    }
}

struct RecommendationAnalysisResultSnapshot: Hashable {
    var resultID: String
    var title: String
    var objectType: String
    var userState: String
    var category: String?
    var rating: Double?
    var reviewCount: Int?
    var distanceMeters: Double?
    var reasons: [String]

    init(result: SaveSearchResult) {
        resultID = result.id
        title = result.title
        objectType = result.objectType.rawValue
        userState = result.userState.rawValue
        category = result.category?.rawValue
        rating = result.rating
        reviewCount = result.reviewCount
        distanceMeters = result.distanceMeters
        reasons = result.evidence
    }

    var body: [String: Any] {
        [
            "result_id": resultID,
            "title": title,
            "object_type": objectType,
            "user_state": userState,
            "category": category ?? NSNull(),
            "rating": rating ?? NSNull(),
            "review_count": reviewCount ?? NSNull(),
            "distance_meters": distanceMeters ?? NSNull(),
            "reasons": reasons,
        ]
    }
}

struct FoodPlaceInsight: Identifiable, Hashable {
    var id: String
    var title: String
    var subtitle: String
    var recommendedItems: [RecommendedItem]
    var highlights: [String]
    var vibeTags: [String]
    var accessNotes: [String]
    var sourceHandle: String?
    var sourceURL: String?
    var evidence: [String]
    var isFromSavedPrivateMemory: Bool

    var hasOrderableItems: Bool { !recommendedItems.isEmpty }

    var headline: String {
        if let first = recommendedItems.first { return "Try \(first.displayText)" }
        if let first = highlights.first { return first }
        return "Saved food memory"
    }
}

struct FoodPlaceInsightService {
    func insight(for place: Place) -> FoodPlaceInsight? {
        guard isFoodLike(
            category: place.category,
            text: [place.name, place.address, place.note ?? "", place.savedRecommendedItems.map(\.displayText).joined(separator: " "), place.savedPlaceHighlights.joined(separator: " ")].joined(separator: " ")
        ) else { return nil }
        let recommendedItems = place.savedRecommendedItems
        let highlights = place.savedPlaceHighlights
        let vibeTags = place.savedVibeTags
        let accessNotes = place.savedAccessNotes
        guard !recommendedItems.isEmpty || !highlights.isEmpty || !vibeTags.isEmpty || !accessNotes.isEmpty else { return nil }
        return FoodPlaceInsight(
            id: "place-\(place.id.uuidString)",
            title: place.name,
            subtitle: place.address,
            recommendedItems: recommendedItems,
            highlights: highlights,
            vibeTags: vibeTags,
            accessNotes: accessNotes,
            sourceHandle: place.savedSourceHandle,
            sourceURL: place.sourceUrl,
            evidence: foodEvidence(sourceURL: place.sourceUrl, sourceHandle: place.savedSourceHandle, recommendedItems: recommendedItems, highlights: highlights, vibeTags: vibeTags, accessNotes: accessNotes, fallbackNote: place.note),
            isFromSavedPrivateMemory: true
        )
    }

    func insight(for record: SaveMemoryRecord) -> FoodPlaceInsight? {
        guard record.state == .confirmedPlace || record.state == .reviewCandidate else { return nil }
        let category = record.category ?? .inferred(from: [record.title, record.placeName ?? "", record.address ?? "", record.evidence.joined(separator: " ")].joined(separator: " "))
        guard isFoodLike(category: category, text: record.evidence.joined(separator: " ")) else { return nil }
        guard !record.recommendedItems.isEmpty || !record.placeHighlights.isEmpty || !record.vibeTags.isEmpty || !record.accessNotes.isEmpty else { return nil }
        return FoodPlaceInsight(
            id: "record-\(record.id.uuidString)",
            title: record.displayTitle,
            subtitle: record.address ?? "",
            recommendedItems: record.recommendedItems,
            highlights: record.placeHighlights,
            vibeTags: record.vibeTags,
            accessNotes: record.accessNotes,
            sourceHandle: record.sourceHandle,
            sourceURL: record.sourceURL,
            evidence: record.evidence,
            isFromSavedPrivateMemory: true
        )
    }

    func insight(for result: SaveSearchResult) -> FoodPlaceInsight? {
        guard result.objectType == .savedPlace || result.objectType == .triedMemory || result.objectType == .pendingCandidate || result.objectType == .sourceOnlyClue else { return nil }
        let category = result.category ?? .inferred(from: [result.title, result.subtitle, result.evidence.joined(separator: " ")].joined(separator: " "))
        guard isFoodLike(category: category, text: result.searchText) else { return nil }
        guard !result.recommendedItems.isEmpty || !result.placeHighlights.isEmpty || !result.vibeTags.isEmpty || !result.accessNotes.isEmpty else { return nil }
        return FoodPlaceInsight(
            id: result.id,
            title: result.title,
            subtitle: result.subtitle,
            recommendedItems: result.recommendedItems,
            highlights: result.placeHighlights,
            vibeTags: result.vibeTags,
            accessNotes: result.accessNotes,
            sourceHandle: result.sourceHandle,
            sourceURL: result.sourceURL,
            evidence: result.evidence,
            isFromSavedPrivateMemory: result.userState != .unsaved
        )
    }

    private func isFoodLike(category: PlaceCategory, text: String) -> Bool {
        if category == .food || category == .cafe || category == .bar { return true }
        let lowered = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: .current).lowercased()
        return lowered.range(of: #"\b(order|dish|menu|ramen|sushi|coffee|cafe|bakery|dessert|brunch|lunch|dinner|restaurant|bar|cocktail|noodle|rice|taco|pizza)\b|推薦|必點|餐|咖啡|甜點|拉麵|拉面|火鍋|火锅|壽司|寿司|牛舌|燒肉|烧肉"#, options: .regularExpression) != nil
    }

    private func foodEvidence(
        sourceURL: String?,
        sourceHandle: String?,
        recommendedItems: [RecommendedItem],
        highlights: [String],
        vibeTags: [String],
        accessNotes: [String],
        fallbackNote: String?
    ) -> [String] {
        var evidence: [String] = []
        if let sourceURL, !sourceURL.isEmpty { evidence.append("Source URL: \(sourceURL)") }
        if let sourceHandle, !sourceHandle.isEmpty { evidence.append("Source handle: @\(sourceHandle)") }
        evidence.append(contentsOf: recommendedItems.map { "Recommended item: \($0.displayText)" })
        evidence.append(contentsOf: highlights.map { "Highlight: \($0)" })
        evidence.append(contentsOf: vibeTags.map { "Vibe: \($0)" })
        evidence.append(contentsOf: accessNotes.map { "Access: \($0)" })
        if let fallbackNote, !fallbackNote.isEmpty { evidence.append(fallbackNote) }
        return evidence.removingDuplicatesForFoodInsight()
    }
}

private extension Array where Element == String {
    func removingDuplicatesForFoodInsight() -> [String] {
        var seen = Set<String>()
        return filter { seen.insert($0).inserted }
    }
}
