#if SAVVY_MAIN_APP
import SwiftUI

/// Account-scoped persistence for real user check-in timestamps (`visitedAt`).
/// Never leaks timestamps across accounts; falls back cleanly to `Place.createdAt`
/// with explicit `"Saved"` provenance for older visited places without a recorded check-in.
@MainActor
final class SaveVisitDateStore {
    static let shared = SaveVisitDateStore()

    private let defaults: UserDefaults
    private let keyPrefix = "save.mosey.visitDates.v1."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func storageKey(for ownerSubject: String) -> String {
        let trimmed = ownerSubject.trimmingCharacters(in: .whitespacesAndNewlines)
        return keyPrefix + (trimmed.isEmpty ? "anonymous" : trimmed)
    }

    func allVisitDates(ownerSubject: String) -> [UUID: Date] {
        guard let raw = defaults.dictionary(forKey: storageKey(for: ownerSubject)) as? [String: Double] else {
            return [:]
        }
        var result: [UUID: Date] = [:]
        result.reserveCapacity(raw.count)
        for (key, seconds) in raw {
            guard let id = UUID(uuidString: key), seconds.isFinite else { continue }
            result[id] = Date(timeIntervalSince1970: seconds)
        }
        return result
    }

    func visitedAt(for placeID: UUID, ownerSubject: String) -> Date? {
        allVisitDates(ownerSubject: ownerSubject)[placeID]
    }

    func recordVisit(for placeID: UUID, at date: Date = Date(), ownerSubject: String) {
        let key = storageKey(for: ownerSubject)
        var raw = (defaults.dictionary(forKey: key) as? [String: Double]) ?? [:]
        raw[placeID.uuidString] = date.timeIntervalSince1970
        defaults.set(raw, forKey: key)
    }

    func removeVisit(for placeID: UUID, ownerSubject: String) {
        let key = storageKey(for: ownerSubject)
        guard var raw = defaults.dictionary(forKey: key) as? [String: Double] else { return }
        raw.removeValue(forKey: placeID.uuidString)
        defaults.set(raw, forKey: key)
    }

    func clear(ownerSubject: String) {
        defaults.removeObject(forKey: storageKey(for: ownerSubject))
    }
}

/// City passport stamp summary derived purely from confirmed visited places.
struct LiveMemoryPassportStamp: Identifiable, Equatable {
    let city: LiveCityFilter
    let visitedCount: Int
    var id: String { city.rawValue }
}

/// Top-level segment for the Memory (`紀錄`) tab: horizontal gallery walk vs collectible city passport badges.
enum LiveMemorySegment: String, CaseIterable, Identifiable, Equatable {
    case timeline
    case badges

    var id: String { rawValue }
}

/// Progression tiers for collectible city passport badges (purely derived from confirmed visited count).
enum LiveCityBadgeTier: Int, CaseIterable, Equatable, Comparable {
    case locked = 0
    case lv1 = 1
    case lv2 = 2
    case lv3 = 3

    static func < (lhs: LiveCityBadgeTier, rhs: LiveCityBadgeTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    static func tier(for visitedCount: Int) -> LiveCityBadgeTier {
        if visitedCount >= 15 { return .lv3 }
        if visitedCount >= 5 { return .lv2 }
        if visitedCount >= 1 { return .lv1 }
        return .locked
    }

    var nextThreshold: Int? {
        switch self {
        case .locked: return 1
        case .lv1: return 5
        case .lv2: return 15
        case .lv3: return nil
        }
    }

    func progress(for visitedCount: Int) -> Double {
        let clamped = max(0, visitedCount)
        switch self {
        case .locked:
            return 0
        case .lv1:
            return min(1.0, Double(clamped) / 5.0)
        case .lv2:
            return min(1.0, Double(clamped - 5) / 10.0)
        case .lv3:
            return 1.0
        }
    }

    func title(language: AppLanguage) -> String {
        switch (self, language) {
        case (.locked, .english): "Locked"
        case (.locked, .traditionalChinese): "尚未解鎖"
        case (.lv1, .english): "Lv.1 First Visit"
        case (.lv1, .traditionalChinese): "Lv.1 初訪"
        case (.lv2, .english): "Lv.2 Regular"
        case (.lv2, .traditionalChinese): "Lv.2 熟客"
        case (.lv3, .english): "Lv.3 Local"
        case (.lv3, .traditionalChinese): "Lv.3 在地通"
        }
    }

    func progressHint(visitedCount: Int, language: AppLanguage) -> String {
        let clamped = max(0, visitedCount)
        switch self {
        case .locked:
            return language == .english ? "Visit 1 place to unlock" : "去過 1 間即解鎖"
        case .lv1:
            return language == .english ? "\(clamped) / 5 · Next: Regular" : "\(clamped) / 5 · 下一級 熟客"
        case .lv2:
            return language == .english ? "\(clamped) / 15 · Next: Local" : "\(clamped) / 15 · 下一級 在地通"
        case .lv3:
            return language == .english ? "\(clamped) visited · Max tier" : "已訪 \(clamped) 間 · 最高等級"
        }
    }
}

/// Collectible city passport badge for the `城市徽章 / City Badges` tab.
struct LiveCityBadge: Identifiable, Equatable {
    let id: String
    let code: String
    let englishName: String
    let traditionalChineseName: String
    let visitedCount: Int

    var isUnlocked: Bool { visitedCount >= 1 }
    var tier: LiveCityBadgeTier { LiveCityBadgeTier.tier(for: visitedCount) }
    var progress: Double { tier.progress(for: visitedCount) }

    func displayName(language: AppLanguage) -> String {
        language == .english ? englishName : traditionalChineseName
    }
}

/// Unified bottom-navbar Expandable Liquid Glass mode shared across Memory (`紀錄`), Saved (`收藏`), and Trips (`旅程`).
enum LiveDockExpandMode: String, Equatable, CaseIterable, Sendable {
    case collapsed
    case primary
    case secondary

    mutating func toggle(_ target: LiveDockExpandMode) {
        self = (self == target) ? .collapsed : target
    }

    mutating func dismiss() {
        self = .collapsed
    }
}

/// Expandable Liquid Glass control state machine (`rit3zh/expandable-bottom-tabs` pattern).
enum LiveMoseyGlassBarMode: String, Equatable, CaseIterable {
    case collapsed
    case cityPassport
    case quickCheckIn

    mutating func toggle(_ target: LiveMoseyGlassBarMode) {
        self = (self == target) ? .collapsed : target
    }

    mutating func dismiss() {
        self = .collapsed
    }

    var dockMode: LiveDockExpandMode {
        switch self {
        case .collapsed: .collapsed
        case .cityPassport: .primary
        case .quickCheckIn: .secondary
        }
    }

    init(dockMode: LiveDockExpandMode) {
        switch dockMode {
        case .collapsed: self = .collapsed
        case .primary: self = .cityPassport
        case .secondary: self = .quickCheckIn
        }
    }
}

@MainActor
struct SavvyMoseyHomeView: View {
    let places: [Place]
    let isActive: Bool
    let onOpen: (Place) -> Void
    let onCapture: () -> Void
    let ownerSubject: String
    let visitDateStore: SaveVisitDateStore
    let onCheckIn: (@MainActor (Place, String?) async throws -> Void)?
    private let externalSearchVisible: Binding<Bool>?
    private let externalSearchQuery: Binding<String>?
    private let externalSelectedSegment: Binding<LiveMemorySegment>?
    private let externalSelectedBadgeID: Binding<String?>?
    private let externalShowCheckInSheet: Binding<Bool>?
    private let externalVisitDatesVersion: Int
    private let overrideMemoryViewMode: String?
    @AppStorage("savvy.memory.viewMode") private var memoryViewModeRaw: String = "walk"

    @Environment(\.appLanguageSettings) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var localSelectedSegment: LiveMemorySegment
    @State private var localSearchVisible: Bool
    @State private var localSearchQuery: String
    @State private var localSelectedBadgeID: String?
    @State private var localShowCheckInSheet = false
    @State private var calendarDisplayMode: LiveMoseyCalendarDisplayMode
    @State private var selectedCalendarDay: LiveMoseyArchCalendarDay? = nil
    @State private var activePlaceID: UUID?
    @State private var viewportWidth: CGFloat = 0
    @State private var isWalking = false
    @State private var walkingLeft = false
    @State private var lastScrollOffset: CGFloat?
    @State private var settleTask: Task<Void, Never>?
    @State private var localVisitDatesVersion = 0

    init(
        places: [Place],
        isActive: Bool,
        onOpen: @escaping (Place) -> Void,
        onCapture: @escaping () -> Void,
        ownerSubject: String = "local",
        visitDateStore: SaveVisitDateStore = .shared,
        onCheckIn: (@MainActor (Place, String?) async throws -> Void)? = nil,
        isSearchVisible: Binding<Bool>? = nil,
        searchQuery: Binding<String>? = nil,
        selectedSegment: Binding<LiveMemorySegment>? = nil,
        selectedBadgeID: Binding<String?>? = nil,
        showCheckInSheet: Binding<Bool>? = nil,
        visitDatesVersion: Int = 0,
        initialSegment: LiveMemorySegment = .timeline,
        initialSearchVisible: Bool = false,
        initialSearchQuery: String = "",
        overrideMemoryViewMode: String? = nil,
        initialCalendarDisplayMode: LiveMoseyCalendarDisplayMode = .reel
    ) {
        self.places = places
        self.isActive = isActive
        self.onOpen = onOpen
        self.onCapture = onCapture
        self.ownerSubject = ownerSubject
        self.visitDateStore = visitDateStore
        self.onCheckIn = onCheckIn
        self.externalSearchVisible = isSearchVisible
        self.externalSearchQuery = searchQuery
        self.externalSelectedSegment = selectedSegment
        self.externalSelectedBadgeID = selectedBadgeID
        self.externalShowCheckInSheet = showCheckInSheet
        self.externalVisitDatesVersion = visitDatesVersion
        self.overrideMemoryViewMode = overrideMemoryViewMode
        self._localSelectedSegment = State(initialValue: initialSegment)
        self._localSearchVisible = State(initialValue: initialSearchVisible)
        self._localSearchQuery = State(initialValue: initialSearchQuery)
        self._calendarDisplayMode = State(initialValue: initialCalendarDisplayMode)
    }

    private var effectiveMemoryViewMode: String {
        overrideMemoryViewMode ?? memoryViewModeRaw
    }

    private var isSearchVisibleBinding: Binding<Bool> {
        externalSearchVisible ?? $localSearchVisible
    }

    private var searchQueryBinding: Binding<String> {
        externalSearchQuery ?? $localSearchQuery
    }

    private var selectedSegmentBinding: Binding<LiveMemorySegment> {
        externalSelectedSegment ?? $localSelectedSegment
    }

    private var selectedBadgeIDBinding: Binding<String?> {
        externalSelectedBadgeID ?? $localSelectedBadgeID
    }

    private var showCheckInSheetBinding: Binding<Bool> {
        externalShowCheckInSheet ?? $localShowCheckInSheet
    }

    static var liquidGlassSpring: Animation {
        .interpolatingSpring(mass: 0.9, stiffness: 260, damping: 20)
    }

    private var glassAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : Self.liquidGlassSpring
    }

    private struct ShowcaseCitySpec {
        let id: String
        let code: String
        let englishName: String
        let traditionalChineseName: String
    }

    private static let showcaseCities: [ShowcaseCitySpec] = [
        ShowcaseCitySpec(id: "taipei", code: "TPE", englishName: "Taipei", traditionalChineseName: "台北"),
        ShowcaseCitySpec(id: "shanghai", code: "SHA", englishName: "Shanghai", traditionalChineseName: "上海"),
        ShowcaseCitySpec(id: "beijing", code: "BJS", englishName: "Beijing", traditionalChineseName: "北京"),
        ShowcaseCitySpec(id: "tokyo", code: "TYO", englishName: "Tokyo", traditionalChineseName: "東京"),
    ]

    private static let monthDayFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "MMM d"
        return fmt
    }()

    static func effectiveWalkDate(for place: Place, visitDates: [UUID: Date]) -> Date {
        visitDates[place.id] ?? place.createdAt
    }

    /// Chronological ordering (`oldest -> newest`) so `Today` sits naturally at the far right of the walk wall.
    static func orderedVisitedPlaces(from places: [Place], visitDates: [UUID: Date] = [:]) -> [Place] {
        places
            .filter { $0.status == .visited }
            .sorted { lhs, rhs in
                let lhsDate = effectiveWalkDate(for: lhs, visitDates: visitDates)
                let rhsDate = effectiveWalkDate(for: rhs, visitDates: visitDates)
                if lhsDate != rhsDate { return lhsDate < rhsDate }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    static func hasCheckedInToday(
        in visitedPlaces: [Place],
        visitDates: [UUID: Date],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        visitedPlaces.contains { place in
            guard let visitedAt = visitDates[place.id] else { return false }
            return calendar.isDate(visitedAt, inSameDayAs: now)
        }
    }

    /// Returns clean speech bubble copy, strictly stripping machine-imported `Source URL:` / `Venue name:` / `Highlight:`
    /// metadata via `LivePlaceNotePersistence.split(rawNote:)` so raw URLs never leak above the walker.
    static func speechBubbleCopy(for place: Place) -> (title: String, note: String?) {
        let split = LivePlaceNotePersistence.split(rawNote: place.note)
        let cleanLine = split.personalNote
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })
        return (place.name, cleanLine)
    }

    static func cardDateLabel(
        for place: Place,
        visitDates: [UUID: Date],
        language: AppLanguage,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        if let visitedAt = visitDates[place.id] {
            if calendar.isDate(visitedAt, inSameDayAs: now) {
                return language == .english ? "Today" : "今天"
            }
            return formattedMonthDay(for: visitedAt)
        }
        // Fallback timestamps come from Place.createdAt (save date); keep provenance explicit.
        let formatted = formattedMonthDay(for: place.createdAt)
        return language == .english ? "Saved \(formatted)" : "收藏於 \(formatted)"
    }

    static func walkDateRangePill(
        for visitedPlaces: [Place],
        visitDates: [UUID: Date],
        language: AppLanguage,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let todayText = language == .english ? "Today" : "今天"
        guard let first = visitedPlaces.first else { return todayText }
        let startDate = effectiveWalkDate(for: first, visitDates: visitDates)
        if calendar.isDate(startDate, inSameDayAs: now) {
            return todayText
        }
        let startLabel = formattedMonthDay(for: startDate)
        return language == .english ? "\(startLabel) – \(todayText)" : "\(startLabel) – \(todayText)"
    }

    static func passportStamps(from visitedPlaces: [Place]) -> [LiveMemoryPassportStamp] {
        var counts: [LiveCityFilter: Int] = [:]
        for place in visitedPlaces {
            guard let city = LiveCityFilter.detect(
                address: place.address,
                coordinate: place.hasValidCoordinate ? place.coordinate : nil
            ) else { continue }
            counts[city, default: 0] += 1
        }
        return counts
            .map { LiveMemoryPassportStamp(city: $0.key, visitedCount: $0.value) }
            .sorted {
                if $0.visitedCount != $1.visitedCount { return $0.visitedCount > $1.visitedCount }
                return $0.city.rawValue < $1.city.rawValue
            }
    }

    static func detectBadgeCityID(for place: Place) -> String? {
        if let city = LiveCityFilter.detect(
            address: place.address,
            coordinate: place.hasValidCoordinate ? place.coordinate : nil
        ) {
            return city.rawValue
        }
        let lowered = place.address.lowercased()
        if lowered.contains("tokyo") || place.address.contains("東京") || place.address.contains("东京") {
            return "tokyo"
        }
        if place.hasValidCoordinate,
           (35.40...36.00).contains(place.latitude),
           (139.30...140.10).contains(place.longitude) {
            return "tokyo"
        }
        return nil
    }

    static func cityCode(for place: Place) -> String? {
        guard let cityID = detectBadgeCityID(for: place) else { return nil }
        return showcaseCities.first(where: { $0.id == cityID })?.code
    }

    /// Builds collectible city badges with unlocked cities first (highest visited count first),
    /// followed by locked showcase cities (`TPE`, `SHA`, `BJS`, `TYO`) to inspire collection.
    static func cityBadges(from visitedPlaces: [Place]) -> [LiveCityBadge] {
        var counts: [String: Int] = [:]
        for place in visitedPlaces {
            guard let cityID = detectBadgeCityID(for: place) else { continue }
            counts[cityID, default: 0] += 1
        }
        let orderIndex = Dictionary(uniqueKeysWithValues: showcaseCities.enumerated().map { ($1.id, $0) })
        let allBadges = showcaseCities.map { spec in
            LiveCityBadge(
                id: spec.id,
                code: spec.code,
                englishName: spec.englishName,
                traditionalChineseName: spec.traditionalChineseName,
                visitedCount: counts[spec.id] ?? 0
            )
        }
        return allBadges.sorted { lhs, rhs in
            if lhs.isUnlocked != rhs.isUnlocked { return lhs.isUnlocked && !rhs.isUnlocked }
            if lhs.visitedCount != rhs.visitedCount { return lhs.visitedCount > rhs.visitedCount }
            return (orderIndex[lhs.id] ?? Int.max) < (orderIndex[rhs.id] ?? Int.max)
        }
    }

    static func filterVisitedPlaces(
        _ visitedPlaces: [Place],
        by badgeID: String?,
        searchQuery: String = ""
    ) -> [Place] {
        let cityScoped: [Place]
        if let badgeID {
            cityScoped = visitedPlaces.filter { detectBadgeCityID(for: $0) == badgeID }
        } else {
            cityScoped = visitedPlaces
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return cityScoped }
        return cityScoped.filter { matchesMemorySearch(place: $0, query: q) }
    }

    /// Matches live Memory search against place name, address, localized city name/code,
    /// and clean personal note (strictly stripped via `LivePlaceNotePersistence.split`
    /// so raw `Source URL:` / `Venue name:` / `Highlight:` metadata never matches falsely).
    static func matchesMemorySearch(place: Place, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        if place.name.localizedCaseInsensitiveContains(q) { return true }
        if place.address.localizedCaseInsensitiveContains(q) { return true }
        if let cityID = detectBadgeCityID(for: place),
           let spec = showcaseCities.first(where: { $0.id == cityID }) {
            if spec.englishName.localizedCaseInsensitiveContains(q)
                || spec.traditionalChineseName.localizedCaseInsensitiveContains(q)
                || spec.code.localizedCaseInsensitiveContains(q) {
                return true
            }
        }
        let cleanPersonal = LivePlaceNotePersistence.split(rawNote: place.note).personalNote
        if !cleanPersonal.isEmpty && cleanPersonal.localizedCaseInsensitiveContains(q) {
            return true
        }
        return false
    }

    static func formattedMonthDay(for date: Date) -> String {
        monthDayFormatter.string(from: date)
    }

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    var body: some View {
        let _ = localVisitDatesVersion &+ externalVisitDatesVersion
        let visitDates = visitDateStore.allVisitDates(ownerSubject: ownerSubject)
        let allMemories = Self.orderedVisitedPlaces(from: places, visitDates: visitDates)
        let badges = Self.cityBadges(from: allMemories)
        let activeBadge = badges.first(where: { $0.id == selectedBadgeIDBinding.wrappedValue && $0.isUnlocked })
        let activeSearchQuery = isSearchVisibleBinding.wrappedValue ? searchQueryBinding.wrappedValue : ""
        let trimmedSearchQuery = activeSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let memories = Self.filterVisitedPlaces(allMemories, by: activeBadge?.id, searchQuery: activeSearchQuery)
        let activePlace = memories.first(where: { $0.id == activePlaceID }) ?? memories.first
        let checkedInToday = Self.hasCheckedInToday(in: allMemories, visitDates: visitDates)
        let rangePill = Self.walkDateRangePill(for: memories, visitDates: visitDates, language: language.language)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(copy("Your walk", "你的散步"))
                        .font(.system(size: 26, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(EditsPalette.ink)
                        .lineLimit(1)
                    Text("\(allMemories.count) " + copy("footprints", "個足跡"))
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(EditsPalette.muted)
                }
                Spacer(minLength: 8)
                Text(rangePill)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(EditsPalette.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white, in: Capsule())
                    .overlay(Capsule().stroke(EditsPalette.hairline, lineWidth: 1))
                    .accessibilityIdentifier("live.mosey.dateRange")
            }

            if isSearchVisibleBinding.wrappedValue {
                inlineSearchBar
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }

            if selectedSegmentBinding.wrappedValue == .badges {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(glassAnimation) {
                            selectedSegmentBinding.wrappedValue = .timeline
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.caption.weight(.bold))
                            Text(copy("Back to Walk", "返回散步牆"))
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(EditsPalette.ink)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(EditsPalette.card, in: Capsule())
                        .overlay(Capsule().stroke(EditsPalette.hairline, lineWidth: 0.75))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback()
                    .accessibilityIdentifier("live.mosey.badges.backToWalk")
                    Spacer(minLength: 0)
                }

                cityBadgesGrid(badges)
            } else if effectiveMemoryViewMode == "calendar" {
                HStack(spacing: 8) {
                    if let activeBadge {
                        activeCityFilterBar(badge: activeBadge)
                    } else {
                        Spacer(minLength: 0)
                    }
                    calendarDisplayModePill
                }

                if calendarDisplayMode == .reel {
                    LiveMoseyArchReelView(
                        memories: memories,
                        visitDates: visitDates,
                        onOpenPlace: onOpen,
                        onTapTodayBlank: {
                            SaveHaptics.tap()
                            showCheckInSheetBinding.wrappedValue = true
                        },
                        onSelectVisitedDay: { day in
                            SaveHaptics.tap()
                            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.82)) {
                                selectedCalendarDay = day
                            }
                        }
                    )
                } else {
                    LiveMoseyArchCalendarView(
                        memories: memories,
                        visitDates: visitDates,
                        onTapTodayBlank: {
                            SaveHaptics.tap()
                            showCheckInSheetBinding.wrappedValue = true
                        },
                        onSelectVisitedDay: { day in
                            SaveHaptics.tap()
                            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.82)) {
                                selectedCalendarDay = day
                            }
                        }
                    )
                }
            } else {
                if let activeBadge {
                    activeCityFilterBar(badge: activeBadge)
                }

                if !trimmedSearchQuery.isEmpty && memories.isEmpty {
                    emptySearchState(query: trimmedSearchQuery)
                } else {
                    horizontalWalkGallery(
                        memories: memories,
                        visitDates: visitDates,
                        activePlace: activePlace,
                        checkedInToday: checkedInToday
                    )
                }

                Spacer(minLength: 0)

                walkerStage(activePlace: activePlace)
            }
        }
        .overlay {
            if let day = selectedCalendarDay {
                LiveMoseyArchDayDetailOverlay(
                    day: day,
                    onOpenPlace: { place in
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.84)) {
                            selectedCalendarDay = nil
                        }
                        onOpen(place)
                    },
                    onLogDay: {
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.84)) {
                            selectedCalendarDay = nil
                        }
                        showCheckInSheetBinding.wrappedValue = true
                    },
                    onClose: {
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.84)) {
                            selectedCalendarDay = nil
                        }
                    }
                )
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .background(EditsPalette.canvas)
        .foregroundStyle(EditsPalette.ink)
        .preferredColorScheme(.light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.mosey")
        .sheet(isPresented: showCheckInSheetBinding) {
            LiveMoseyCheckInSheet(
                places: places,
                onCheckIn: { place, note in
                    if let onCheckIn {
                        try await onCheckIn(place, note)
                    }
                    visitDateStore.recordVisit(for: place.id, at: Date(), ownerSubject: ownerSubject)
                    localVisitDatesVersion &+= 1
                    activePlaceID = place.id
                    selectedBadgeIDBinding.wrappedValue = nil
                    selectedSegmentBinding.wrappedValue = .timeline
                },
                onCaptureNew: {
                    showCheckInSheetBinding.wrappedValue = false
                    onCapture()
                },
                onClose: { showCheckInSheetBinding.wrappedValue = false }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: isActive) { _, active in
            if !active {
                stopWalking()
                lastScrollOffset = nil
            }
        }
        .onChange(of: ownerSubject) { _, _ in
            localVisitDatesVersion &+= 1
            activePlaceID = nil
            selectedBadgeIDBinding.wrappedValue = nil
        }
        .onDisappear { stopWalking() }
    }

    // MARK: - Inline Memory Search

    private var inlineSearchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(EditsPalette.muted)
                TextField(
                    copy("Search footprints, city, or note…", "搜尋足跡、城市或筆記…"),
                    text: searchQueryBinding
                )
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("live.mosey.searchField")
                if !searchQueryBinding.wrappedValue.isEmpty {
                    Button {
                        searchQueryBinding.wrappedValue = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(EditsPalette.muted)
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(copy("Clear search", "清除搜尋"))
                    .accessibilityIdentifier("live.mosey.search.clear")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))

            Button {
                withAnimation(glassAnimation) {
                    searchQueryBinding.wrappedValue = ""
                    isSearchVisibleBinding.wrappedValue = false
                }
            } label: {
                Text(copy("Cancel", "取消"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(EditsPalette.ink)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("live.mosey.search.cancel")
        }
    }

    private func emptySearchState(query: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.title3.weight(.semibold))
                .foregroundStyle(EditsPalette.muted)
            Text(copy("No matching footprints", "找不到符合的足跡"))
                .font(.headline.weight(.bold))
                .foregroundStyle(EditsPalette.ink)
            Text(copy("No visited places matched “\(query)”. Try a city name, venue name, or personal note.",
                      "沒有去過的地點符合「\(query)」，試試其他城市、店名或心得關鍵字。"))
                .font(.caption)
                .foregroundStyle(EditsPalette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                withAnimation(glassAnimation) {
                    searchQueryBinding.wrappedValue = ""
                }
            } label: {
                Text(copy("Clear search", "清除搜尋"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 38)
                    .background(EditsPalette.ink, in: Capsule())
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .savvyPressFeedback(prominent: true)
            .accessibilityIdentifier("live.mosey.search.emptyClear")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))
        .padding(.top, 8)
    }

    // MARK: - Horizontal Staggered Gallery Wall

    private func horizontalWalkGallery(
        memories: [Place],
        visitDates: [UUID: Date],
        activePlace: Place?,
        checkedInToday: Bool
    ) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .center, spacing: 14) {
                ForEach(Array(memories.enumerated()), id: \.element.id) { idx, place in
                    staggeredGalleryColumn(
                        place: place,
                        index: idx,
                        visitDates: visitDates,
                        isActive: activePlace?.id == place.id
                    )
                }

                todayCheckInColumn(
                    checkedInToday: checkedInToday,
                    isEmptyWalk: memories.isEmpty,
                    staggerTop: memories.count % 2 == 0
                )
            }
            .padding(.leading, 6)
            .padding(.trailing, 14)
            .padding(.vertical, 6)
            .onGeometryChange(for: MoseyScrollSample.self) { geometry in
                MoseyScrollSample(
                    offset: -geometry.frame(in: .named("mosey.scroll")).minX,
                    travel: max(1, geometry.size.width - viewportWidth)
                )
            } action: { sample in
                guard isActive, viewportWidth > 0 else { return }
                defer { lastScrollOffset = sample.offset }
                guard let previous = lastScrollOffset,
                      abs(sample.offset - previous) > 0.25 else { return }
                walkingLeft = sample.offset < previous
                if let index = sample.index(count: memories.count) {
                    activePlaceID = memories[index].id
                }
                isWalking = true
                settleTask?.cancel()
                settleTask = Task { @MainActor in
                    do { try await Task.sleep(for: .seconds(0.22)) }
                    catch { return }
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                        isWalking = false
                    }
                }
            }
        }
        .coordinateSpace(name: "mosey.scroll")
        .accessibilityIdentifier("live.mosey.cards")
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            viewportWidth = width
            lastScrollOffset = nil
            stopWalking()
        }
    }

    private func staggeredGalleryColumn(
        place: Place,
        index: Int,
        visitDates: [UUID: Date],
        isActive: Bool
    ) -> some View {
        let isTopAligned = index % 2 == 0
        let frameStyle = MoseyGalleryFrameStyle.style(for: index)
        let dateText = Self.cardDateLabel(for: place, visitDates: visitDates, language: language.language)

        return VStack(spacing: 12) {
            if !isTopAligned {
                galleryMiniAccent(for: place, index: index)
                    .frame(height: 54, alignment: .bottom)
            }

            VStack(spacing: 8) {
                framedGalleryCard(place: place, style: frameStyle, isActive: isActive)
                Text(dateText)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isActive ? EditsPalette.ink : EditsPalette.muted)
                    .lineLimit(1)
                    .accessibilityIdentifier("live.mosey.savedDate.\(place.id.uuidString)")
            }

            if isTopAligned {
                galleryMiniAccent(for: place, index: index)
                    .frame(height: 54, alignment: .top)
            }
        }
        .frame(width: 162, height: 318, alignment: .center)
    }

    private func framedGalleryCard(
        place: Place,
        style: MoseyGalleryFrameStyle,
        isActive: Bool
    ) -> some View {
        Button {
            activePlaceID = place.id
            onOpen(place)
        } label: {
            ZStack(alignment: .bottomLeading) {
                LiveSavedPlaceCover(place: place)
                    .frame(width: 142, height: 188)
                    .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.10), .black.opacity(0.68)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                Text(place.name)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                    .accessibilityIdentifier("live.mosey.name.\(place.id.uuidString)")
            }
            .frame(width: 142, height: 188)
            .clipShape(RoundedRectangle(cornerRadius: style.innerCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: style.innerCornerRadius, style: .continuous)
                    .stroke(EditsPalette.ink.opacity(style == .blushMat ? 0.85 : 0.14), lineWidth: style == .blushMat ? 1 : 0.75)
            )
            .padding(style.matPadding)
            .background {
                switch style {
                case .museumMat:
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(EditsPalette.ink, lineWidth: isActive ? 2.2 : 1.5)
                        )
                case .postageStamp:
                    MoseyPostageStampShape(scallopRadius: 4.5, scallopSpacing: 14)
                        .fill(Color.white)
                        .overlay(
                            MoseyPostageStampShape(scallopRadius: 4.5, scallopSpacing: 14)
                                .stroke(EditsPalette.ink, lineWidth: isActive ? 2.2 : 1.6)
                        )
                case .blushMat:
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(hex: "FADCE8"))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(EditsPalette.ink, lineWidth: isActive ? 2.2 : 1.5)
                        )
                }
            }
            .shadow(color: .black.opacity(isActive ? 0.10 : 0.04), radius: isActive ? 10 : 5, y: 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback(prominent: isActive)
        .accessibilityIdentifier("live.mosey.card.\(place.id.uuidString)")
        .accessibilityHint(copy("Open place details", "開啟地點詳細資訊"))
    }

    private func galleryMiniAccent(for place: Place, index: Int) -> some View {
        let code = Self.cityCode(for: place)
        let symbol: String = switch place.category {
        case .food: "fork.knife"
        case .cafe: "cup.and.saucer.fill"
        case .bar: "wineglass.fill"
        case .attraction: "star.fill"
        case .stay: "bed.double.fill"
        case .shopping: "bag.fill"
        }
        let isCircular = index % 2 == 1

        return HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(EditsPalette.ink)
            if let code {
                Text(code)
                    .font(.caption2.weight(.black))
                    .tracking(0.8)
                    .foregroundStyle(EditsPalette.ink)
            }
        }
        .padding(.horizontal, isCircular ? 12 : 11)
        .padding(.vertical, 8)
        .background(
            Group {
                if isCircular {
                    Capsule().fill(Color.white)
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(EditsPalette.card)
                }
            }
        )
        .overlay(
            Group {
                if isCircular {
                    Capsule().stroke(EditsPalette.ink.opacity(0.85), lineWidth: 1.4)
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(EditsPalette.ink.opacity(0.85), lineWidth: 1.4)
                }
            }
        )
        .accessibilityHidden(true)
    }

    private func todayCheckInColumn(
        checkedInToday: Bool,
        isEmptyWalk: Bool,
        staggerTop: Bool
    ) -> some View {
        VStack(spacing: 12) {
            if !staggerTop {
                Spacer().frame(height: 54)
            }

            VStack(spacing: 8) {
                Button {
                    SaveHaptics.tap()
                    showCheckInSheetBinding.wrappedValue = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        VStack(spacing: 12) {
                            Image(systemName: checkedInToday ? "plus.circle" : "figure.walk")
                                .font(.system(size: 32, weight: .regular))
                                .foregroundStyle(EditsPalette.ink.opacity(0.28))
                            VStack(spacing: 4) {
                                Text(checkedInToday
                                     ? copy("Log another stop", "再記一站")
                                     : (isEmptyWalk
                                        ? copy("Start your walk", "今天去哪了？")
                                        : copy("Check in today", "今天去哪了？")))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(EditsPalette.ink)
                                    .multilineTextAlignment(.center)
                                Text(copy("Pick from Saved places", "從想去清單打卡"))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(EditsPalette.muted)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(14)
                        .frame(width: 154, height: 202)
                        .background(Color(hex: "F5F5F7"), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(
                                    EditsPalette.ink.opacity(0.32),
                                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])
                                )
                        )

                        // Top-right circular pencil/plus badge matching 01-mosey.mp4 frame_03
                        ZStack {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 36, height: 36)
                                .overlay(Circle().stroke(EditsPalette.ink, lineWidth: 1.5))
                                .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                            Image(systemName: checkedInToday ? "plus" : "pencil")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(EditsPalette.ink)
                        }
                        .frame(width: 44, height: 44)
                        .offset(x: 8, y: -10)
                    }
                    .padding(.top, 8)
                    .padding(.trailing, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .accessibilityLabel(copy("Check in today", "今天去哪打卡"))
                .accessibilityIdentifier("live.mosey.todayCheckIn")

                Text(copy("Today", "今天"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(EditsPalette.muted)
            }

            if staggerTop {
                Spacer().frame(height: 54)
            }
        }
        .frame(width: 166, height: 318, alignment: .center)
    }

    // MARK: - Walker Stage + Bordered Speech Bubble

    private func walkerStage(activePlace: Place?) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                VStack(spacing: 5) {
                    Rectangle()
                        .fill(EditsPalette.ink)
                        .frame(height: 1.5)
                    Path { p in
                        for x in stride(from: CGFloat(12), to: geo.size.width - 12, by: 26) {
                            p.move(to: CGPoint(x: x, y: 0))
                            p.addLine(to: CGPoint(x: x + 10, y: 0))
                        }
                    }
                    .stroke(EditsPalette.muted.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .frame(height: 2)
                }
                .padding(.bottom, 2)

                VStack(alignment: .center, spacing: 3) {
                    if !isWalking || reduceMotion {
                        speechBubbleButton(activePlace: activePlace)
                            .transition(reduceMotion ? .identity : .opacity)
                    }

                    MoseyWalker(
                        isWalking: isWalking,
                        walkingLeft: walkingLeft,
                        isActive: isActive,
                        reduceMotion: reduceMotion
                    )
                    .frame(width: 96, height: 122)
                }
                .frame(maxWidth: .infinity, alignment: .bottom)
                .offset(y: -6)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .frame(height: 178)
    }

    @ViewBuilder
    private func speechBubbleButton(activePlace: Place?) -> some View {
        if let active = activePlace {
            let bubble = Self.speechBubbleCopy(for: active)
            Button {
                onOpen(active)
            } label: {
                VStack(spacing: 0) {
                    VStack(alignment: .center, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(bubble.title)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(EditsPalette.ink)
                                .lineLimit(1)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(EditsPalette.muted)
                        }
                        if let note = bubble.note {
                            Text(note)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(EditsPalette.muted)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(maxWidth: 276)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(EditsPalette.ink, lineWidth: 1.5)
                    )
                    MoseyBorderedBubbleTail()
                        .offset(y: -1.5)
                }
            }
            .buttonStyle(.plain)
            .savvyPressFeedback()
            .accessibilityIdentifier("live.mosey.caption")
        } else {
            Button {
                SaveHaptics.tap()
                showCheckInSheetBinding.wrappedValue = true
            } label: {
                VStack(spacing: 0) {
                    Text(copy("Tap Today to log your first stop", "點一下「今天」記錄第一站"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(EditsPalette.ink)
                        .lineLimit(1)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(EditsPalette.ink, lineWidth: 1.5)
                        )
                    MoseyBorderedBubbleTail()
                        .offset(y: -1.5)
                }
            }
            .buttonStyle(.plain)
            .savvyPressFeedback()
            .accessibilityIdentifier("live.mosey.caption")
        }
    }

    // MARK: - City Badges

    private var calendarDisplayModePill: some View {
        HStack(spacing: 2) {
            calendarModeButton(.reel, title: copy("Turntable", "轉盤"))
            calendarModeButton(.grid, title: copy("Month", "月曆"))
        }
        .padding(3)
        .background(EditsPalette.card, in: Capsule())
        .overlay(Capsule().stroke(EditsPalette.hairline, lineWidth: 0.75))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.mosey.calendar.modePicker")
    }

    private func calendarModeButton(_ target: LiveMoseyCalendarDisplayMode, title: String) -> some View {
        let isSelected = calendarDisplayMode == target
        return Button {
            SaveHaptics.tap()
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.82)) {
                calendarDisplayMode = target
            }
        } label: {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(isSelected ? Color.white : EditsPalette.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(isSelected ? EditsPalette.ink : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("live.mosey.calendar.mode.\(target.rawValue)")
    }

    private func activeCityFilterBar(badge: LiveCityBadge) -> some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                    selectedBadgeIDBinding.wrappedValue = nil
                }
            } label: {
                HStack(spacing: 6) {
                    Text(badge.code)
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                    Text(badge.displayName(language: language.language))
                        .font(.caption.weight(.semibold))
                    Text("\(badge.visitedCount)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.22), in: Capsule())
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(EditsPalette.ink, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .savvyPressFeedback(prominent: true)
            .accessibilityLabel(copy("Clear \(badge.englishName) filter", "清除\(badge.traditionalChineseName)篩選"))
            .accessibilityIdentifier("live.mosey.activeCityFilter")
            Spacer(minLength: 0)
        }
    }

    private func cityBadgesGrid(_ badges: [LiveCityBadge]) -> some View {
        let columns = dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(badges) { badge in
                    cityBadgeCard(badge)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.mosey.badgesGrid")
    }

    @ViewBuilder
    private func cityBadgeCard(_ badge: LiveCityBadge) -> some View {
        if badge.isUnlocked {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                    selectedBadgeIDBinding.wrappedValue = badge.id
                    selectedSegmentBinding.wrappedValue = .timeline
                }
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(badge.code)
                                .font(.system(size: 22, weight: .black, design: .rounded))
                                .tracking(1.2)
                                .foregroundStyle(EditsPalette.ink)
                            Text(badge.displayName(language: language.language))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(EditsPalette.ink)
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 4) {
                            Image(systemName: "seal.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("\(badge.visitedCount)")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(EditsPalette.ink, in: Capsule())
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(badge.tier.title(language: language.language))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(EditsPalette.ink)
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.up.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(EditsPalette.muted)
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(EditsPalette.card)
                                Capsule()
                                    .fill(EditsPalette.ink)
                                    .frame(width: max(8, geo.size.width * badge.progress))
                            }
                        }
                        .frame(height: 5)

                        Text(badge.tier.progressHint(visitedCount: badge.visitedCount, language: language.language))
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(EditsPalette.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 152, alignment: .topLeading)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(EditsPalette.ink.opacity(0.85), lineWidth: 1.25)
                )
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            .savvyPressFeedback()
            .accessibilityIdentifier("live.mosey.badge.\(badge.id)")
            .accessibilityHint(copy("Filter walk wall by \(badge.englishName)", "於散步牆篩選\(badge.traditionalChineseName)足跡"))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(badge.code)
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(EditsPalette.muted.opacity(0.65))
                        Text(badge.displayName(language: language.language))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EditsPalette.muted)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(EditsPalette.muted)
                        .frame(width: 26, height: 26)
                        .background(Color.white, in: Circle())
                        .overlay(Circle().stroke(EditsPalette.hairline, lineWidth: 0.75))
                }

                Spacer(minLength: 4)

                VStack(alignment: .leading, spacing: 4) {
                    Text(copy("Locked", "尚未解鎖"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(EditsPalette.muted)
                    Text(copy("Visit 1 place to unlock", "去過 1 間即解鎖"))
                        .font(.caption2)
                        .foregroundStyle(EditsPalette.muted.opacity(0.85))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 152, alignment: .topLeading)
            .background(Color(hex: "F5F5F7"), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        EditsPalette.ink.opacity(0.18),
                        style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                    )
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("live.mosey.badge.locked.\(badge.id)")
        }
    }

    private func stopWalking() {
        settleTask?.cancel()
        settleTask = nil
        isWalking = false
    }
}

// MARK: - Today Check-In Sheet

@MainActor
struct LiveMoseyCheckInSheet: View {
    let places: [Place]
    let onCheckIn: @MainActor (Place, String?) async throws -> Void
    let onCaptureNew: () -> Void
    let onClose: () -> Void

    @Environment(\.appLanguageSettings) private var language
    @State private var query = ""
    @State private var selectedPlaceID: UUID?
    @State private var personalNote = ""
    @State private var isSubmitting = false
    @State private var submitError: String?

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    private var filteredWantToGo: [Place] {
        filter(places.filter { $0.status == .wantToGo })
    }

    private var filteredVisited: [Place] {
        filter(places.filter { $0.status == .visited })
    }

    private func filter(_ items: [Place]) -> [Place] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = items.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        guard !q.isEmpty else { return sorted }
        return sorted.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || $0.address.localizedCaseInsensitiveContains(q)
        }
    }

    private var selectedPlace: Place? {
        guard let selectedPlaceID else { return nil }
        return places.first(where: { $0.id == selectedPlaceID })
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(EditsPalette.muted)
                            TextField(
                                copy("Search your saved places…", "搜尋你想去的地點…"),
                                text: $query
                            )
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            if !query.isEmpty {
                                Button { query = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(EditsPalette.muted)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))
                        .accessibilityIdentifier("live.mosey.checkin.search")

                        VStack(alignment: .leading, spacing: 6) {
                            Text(copy("Today's note (optional)", "今天的心得（選填）"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(EditsPalette.muted)
                            TextField(
                                copy("Write a short note for today…", "寫一句今天的心得（選填）"),
                                text: $personalNote
                            )
                            .font(.subheadline)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))
                            .accessibilityIdentifier("live.mosey.checkin.note")
                        }

                        if let submitError {
                            Label(submitError, systemImage: "exclamationmark.circle")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color(hex: "D93025"))
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if !filteredWantToGo.isEmpty {
                            sectionHeader(copy("Want to go", "想去清單"), count: filteredWantToGo.count)
                            VStack(spacing: 8) {
                                ForEach(filteredWantToGo) { place in
                                    placeSelectionRow(place)
                                }
                            }
                        }

                        if !filteredVisited.isEmpty {
                            sectionHeader(copy("Already visited · log again", "已去過・再次打卡"), count: filteredVisited.count)
                            VStack(spacing: 8) {
                                ForEach(filteredVisited) { place in
                                    placeSelectionRow(place)
                                }
                            }
                        }

                        if filteredWantToGo.isEmpty && filteredVisited.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(copy("No matching saved places", "找不到符合的收藏地點"))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(EditsPalette.ink)
                                Text(copy("Capture a new link or place first, then check in here.", "先匯入或新增一個地點，就能馬上在這裡打卡。"))
                                    .font(.caption)
                                    .foregroundStyle(EditsPalette.muted)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        Button(action: onCaptureNew) {
                            HStack(spacing: 10) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(EditsPalette.ink)
                                Text(copy("Capture a new spot", "新增其他地點"))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(EditsPalette.ink)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(EditsPalette.muted)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .savvyPressFeedback()
                        .accessibilityIdentifier("live.mosey.checkin.captureNew")
                    }
                    .padding(16)
                }

                VStack(spacing: 0) {
                    Divider().overlay(EditsPalette.hairline)
                    Button {
                        guard let place = selectedPlace, !isSubmitting else { return }
                        submitError = nil
                        isSubmitting = true
                        let note = LivePlaceNotePersistence.normalize(personalNote)
                        Task { @MainActor in
                            defer { isSubmitting = false }
                            do {
                                try await onCheckIn(place, note)
                                SaveHaptics.tap()
                                onClose()
                            } catch {
                                submitError = error.localizedDescription
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView().tint(.white).controlSize(.small)
                            }
                            Text(copy("Check in", "打卡"))
                                .font(.headline.weight(.bold))
                        }
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(
                            (selectedPlace == nil || isSubmitting) ? EditsPalette.ink.opacity(0.32) : EditsPalette.ink,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback(prominent: true)
                    .disabled(selectedPlace == nil || isSubmitting)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .accessibilityIdentifier("live.mosey.checkin.confirm")
                }
                .background(Color.white)
            }
            .background(Color.white)
            .navigationTitle(copy("Check in today", "今天去哪打卡"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Color.white, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy("Close", "關閉"), action: onClose)
                        .accessibilityIdentifier("live.mosey.checkin.close")
                }
            }
        }
        .tint(EditsPalette.ink)
        .foregroundStyle(EditsPalette.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.mosey.checkin.sheet")
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(EditsPalette.muted)
            Text("\(count)")
                .font(.caption2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(EditsPalette.muted)
        }
        .padding(.top, 4)
    }

    private func placeSelectionRow(_ place: Place) -> some View {
        let isSelected = selectedPlaceID == place.id
        return Button {
            SaveHaptics.tap()
            selectedPlaceID = place.id
            if personalNote.isEmpty {
                let existing = LivePlaceNotePersistence.split(rawNote: place.note).personalNote
                if !existing.isEmpty { personalNote = existing }
            }
        } label: {
            HStack(spacing: 12) {
                LiveSavedPlaceCover(place: place)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))

                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(EditsPalette.ink)
                        .lineLimit(1)
                    Text(place.address)
                        .font(.caption)
                        .foregroundStyle(EditsPalette.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isSelected ? EditsPalette.ink : EditsPalette.muted.opacity(0.45))
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .background(isSelected ? Color.white : EditsPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? EditsPalette.ink : EditsPalette.hairline, lineWidth: isSelected ? 1.5 : 0.75)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityIdentifier("live.mosey.checkin.row.\(place.id.uuidString)")
    }
}

// MARK: - Gallery Frame & Speech Bubble Shapes

private enum MoseyGalleryFrameStyle {
    case museumMat
    case postageStamp
    case blushMat

    static func style(for index: Int) -> MoseyGalleryFrameStyle {
        switch abs(index) % 3 {
        case 0: return .museumMat
        case 1: return .postageStamp
        default: return .blushMat
        }
    }

    var matPadding: CGFloat {
        switch self {
        case .museumMat: return 7
        case .postageStamp: return 11
        case .blushMat: return 7
        }
    }

    var innerCornerRadius: CGFloat {
        switch self {
        case .museumMat: return 10
        case .postageStamp: return 8
        case .blushMat: return 10
        }
    }
}

nonisolated private struct MoseyPostageStampShape: Shape {
    let scallopRadius: CGFloat
    let scallopSpacing: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let inset: CGFloat = scallopRadius * 0.55
        let box = rect.insetBy(dx: inset, dy: inset)

        func addEdge(from start: CGPoint, to end: CGPoint) {
            let dx = end.x - start.x
            let dy = end.y - start.y
            let length = hypot(dx, dy)
            guard length > scallopSpacing else {
                path.addLine(to: end)
                return
            }
            let count = max(2, Int((length / scallopSpacing).rounded()))
            let ux = dx / length
            let uy = dy / length
            // Outward normal for clockwise traversal in SwiftUI coordinates (y downward)
            let nx = uy
            let ny = -ux
            let step = length / CGFloat(count)
            for i in 0..<count {
                let p0 = CGPoint(x: start.x + ux * (CGFloat(i) * step), y: start.y + uy * (CGFloat(i) * step))
                let p1 = CGPoint(x: start.x + ux * (CGFloat(i + 1) * step), y: start.y + uy * (CGFloat(i + 1) * step))
                let mid = CGPoint(x: (p0.x + p1.x) * 0.5 + nx * scallopRadius, y: (p0.y + p1.y) * 0.5 + ny * scallopRadius)
                path.addQuadCurve(to: p1, control: mid)
            }
        }

        let tl = CGPoint(x: box.minX, y: box.minY)
        let tr = CGPoint(x: box.maxX, y: box.minY)
        let br = CGPoint(x: box.maxX, y: box.maxY)
        let bl = CGPoint(x: box.minX, y: box.maxY)

        path.move(to: tl)
        addEdge(from: tl, to: tr)
        addEdge(from: tr, to: br)
        addEdge(from: br, to: bl)
        addEdge(from: bl, to: tl)
        path.closeSubpath()
        return path
    }
}

private struct MoseyBorderedBubbleTail: View {
    var body: some View {
        ZStack {
            MoseyBubbleTail()
                .fill(Color.white)
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: 6.5, y: 8))
                p.addLine(to: CGPoint(x: 13, y: 0))
            }
            .stroke(EditsPalette.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 13, height: 8)
    }
}

nonisolated private struct MoseyBubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return p
    }
}

// Offsets stay in points: the walking trigger must not shrink with collection size.
nonisolated struct MoseyScrollSample: Equatable {
    let offset: CGFloat
    let travel: CGFloat

    func index(count: Int) -> Int? {
        guard count > 0, offset.isFinite, travel.isFinite else { return nil }
        let progress = travel > 0 ? min(1, max(0, offset / travel)) : 0
        return min(count - 1, max(0, Int((progress * CGFloat(count - 1)).rounded())))
    }
}

nonisolated enum MoseyWalkCycle {
    static let frameCount = 8
    static let frameDuration = 1.0 / 12

    static func frame(at time: TimeInterval, walking: Bool, active: Bool, reduceMotion: Bool) -> Int? {
        guard walking, active, !reduceMotion, time.isFinite, time >= 0 else { return nil }
        let cycle = time.truncatingRemainder(dividingBy: Double(frameCount) * frameDuration)
        return min(frameCount - 1, Int(cycle / frameDuration))
    }
}

// Selected photo-outfit character: registered idle plus eight walking poses.
private struct MoseyWalker: View {
    @Environment(\.appLanguageSettings) private var language
    let isWalking: Bool
    let walkingLeft: Bool
    let isActive: Bool
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: MoseyWalkCycle.frameDuration,
                                paused: !isWalking || !isActive || reduceMotion)) { timeline in
            let frame = MoseyWalkCycle.frame(at: timeline.date.timeIntervalSinceReferenceDate,
                                            walking: isWalking, active: isActive, reduceMotion: reduceMotion)
            Image(frame.map { String(format: "MemoryWalkerWalk%02d", $0) } ?? "MemoryWalkerIdle")
                .resizable()
                .scaledToFit()
                .scaleEffect(x: walkingLeft && !reduceMotion ? -1 : 1, y: 1)
                .transaction { $0.animation = nil }
                .accessibilityHidden(false)
                .accessibilityLabel(language.localized(english: "Memory walking illustration", traditionalChinese: "記憶散步插畫"))
                .accessibilityValue(isWalking && isActive && !reduceMotion
                    ? language.localized(english: "Walking", traditionalChinese: "走路中")
                    : language.localized(english: "Standing", traditionalChinese: "站立"))
                .accessibilityIdentifier("live.mosey.walker")
        }
    }
}

/// Native iOS 26 Liquid Glass surface with graceful `.ultraThinMaterial` + hairline + soft shadow fallback on iOS 17–25.
struct MoseyLiquidGlassSurface<S: Shape>: ViewModifier {
    let shape: S
    var enabled: Bool = true

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: shape)
                .overlay(shape.stroke(Color(hex: "E5E5EA").opacity(0.6), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(Color.white.opacity(0.86), in: shape)
                .overlay(shape.stroke(Color(hex: "E5E5EA"), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.10), radius: 14, y: 4)
        }
    }
}

/// Grokbot-style expressive mood for `SavvyMiniCompanionEyes`.
enum SavvyCompanionMood: Equatable {
    case idle
    case typing
    case thinking
    case happy
}

nonisolated private struct HappyCompanionEyeArc: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.15)
        )
        return p
    }
}

/// Lively Grokbot-style minimal companion (`90% Edits / 10% Minimal Companion`):
/// Pure `#111111` circle with expressive white eyes:
/// - `.idle`: natural periodic blink (~3.2s, 110ms squash) + organic look-around
/// - `.typing`: right-glancing curious eyes with micro-bounce on `typingPulse`
/// - `.thinking`: smooth left-right scanning gaze + playful `±5°` tilt & gentle bob
/// - `.happy`: crisp curved `^ ^` happy eyes
/// Honors `accessibilityReduceMotion` with static crisp eyes.
@MainActor
struct SavvyMiniCompanionEyes: View {
    var size: CGFloat = 24
    var mood: SavvyCompanionMood = .idle
    var typingPulse: Int = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bounceScale: CGFloat = 1.0

    init(size: CGFloat = 24, mood: SavvyCompanionMood = .idle, typingPulse: Int = 0) {
        self.size = size
        self.mood = mood
        self.typingPulse = typingPulse
    }

    init(size: CGFloat = 24, lookingRight: Bool, isThinking: Bool = false) {
        self.size = size
        self.mood = isThinking ? .thinking : (lookingRight ? .typing : .idle)
        self.typingPulse = 0
    }

    var body: some View {
        let needsTimeline = !reduceMotion && (mood == .idle || mood == .thinking)
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !needsTimeline)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            faceContent(time: t)
        }
        .onChange(of: typingPulse) { _, _ in
            guard !reduceMotion, mood == .typing else { return }
            withAnimation(.spring(response: 0.16, dampingFraction: 0.52)) {
                bounceScale = 1.14
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(90))
                withAnimation(.spring(response: 0.22, dampingFraction: 0.72)) {
                    bounceScale = 1.0
                }
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func faceContent(time t: TimeInterval) -> some View {
        let eyeWidth = max(2.2, size * 0.115)
        let baseEyeHeight = max(4.8, size * 0.27)
        let spacing = max(3.2, size * 0.16)

        // Compute organic blink + gaze offsets
        let blinkCycle = t.truncatingRemainder(dividingBy: 3.2)
        let isBlinking = !reduceMotion && mood == .idle && blinkCycle > 3.09
        let blinkScaleY: CGFloat = isBlinking ? 0.16 : 1.0

        let gazeX: CGFloat = {
            if reduceMotion { return mood == .typing ? size * 0.07 : 0 }
            switch mood {
            case .idle:
                return CGFloat(sin(t * 0.85)) * min(1.8, size * 0.075)
            case .typing:
                return min(2.4, size * 0.092)
            case .thinking:
                return CGFloat(sin(t * 4.2)) * min(2.4, size * 0.095)
            case .happy:
                return 0
            }
        }()

        let gazeY: CGFloat = {
            if reduceMotion { return 0 }
            switch mood {
            case .idle:
                return CGFloat(cos(t * 0.6)) * min(0.7, size * 0.025)
            case .typing:
                return -min(0.6, size * 0.025)
            case .thinking:
                return -min(1.4, size * 0.055) + CGFloat(sin(t * 5.2)) * min(0.9, size * 0.035)
            case .happy:
                return -size * 0.02
            }
        }()

        let headTilt: Double = (!reduceMotion && mood == .thinking) ? sin(t * 3.1) * 5.0 : 0
        let headBob: CGFloat = (!reduceMotion && mood == .thinking) ? CGFloat(cos(t * 4.6)) * min(1.2, size * 0.045) : 0
        let typingHeightBoost: CGFloat = mood == .typing ? 1.12 : 1.0

        ZStack {
            Circle()
                .fill(EditsPalette.ink)

            if mood == .happy {
                HStack(spacing: max(3.0, size * 0.15)) {
                    HappyCompanionEyeArc()
                        .stroke(Color.white, style: StrokeStyle(lineWidth: max(1.7, size * 0.085), lineCap: .round))
                        .frame(width: max(4.8, size * 0.22), height: max(3.2, size * 0.14))
                    HappyCompanionEyeArc()
                        .stroke(Color.white, style: StrokeStyle(lineWidth: max(1.7, size * 0.085), lineCap: .round))
                        .frame(width: max(4.8, size * 0.22), height: max(3.2, size * 0.14))
                }
                .offset(x: gazeX, y: gazeY)
            } else {
                HStack(spacing: spacing) {
                    Capsule()
                        .fill(Color.white)
                        .frame(width: eyeWidth * (mood == .typing ? 1.08 : 1.0), height: baseEyeHeight * typingHeightBoost)
                        .scaleEffect(x: 1.0, y: blinkScaleY, anchor: .center)
                    Capsule()
                        .fill(Color.white)
                        .frame(width: eyeWidth * (mood == .typing ? 1.08 : 1.0), height: baseEyeHeight * typingHeightBoost)
                        .scaleEffect(x: 1.0, y: blinkScaleY, anchor: .center)
                }
                .offset(x: gazeX, y: gazeY)
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(reduceMotion ? 1.0 : bounceScale)
        .rotationEffect(.degrees(headTilt))
        .offset(y: headBob)
    }
}

/// Ampersand-style (`@rafa_b_g`) live `HH:mm` status clock optically aligned left of Dynamic Island,
/// gently shifting left when the top-right bezel cutout menu expands.
@MainActor
struct LiveAmpersandStatusClock: View {
    let isShiftedLeft: Bool
    var topSafeAreaInset: CGFloat = 54
    var fixedDate: Date? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let clockFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "HH:mm"
        return fmt
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let displayDate = fixedDate ?? timeline.date
            Text(Self.clockFormatter.string(from: displayDate))
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(EditsPalette.ink)
                .padding(.leading, 28)
                .padding(.top, max(14, topSafeAreaInset * 0.28))
                .offset(x: isShiftedLeft && !reduceMotion ? -6 : 0)
                .animation(
                    reduceMotion ? nil : LiveTopRightSettingsEar.earSpring,
                    value: isShiftedLeft
                )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Pure `#000000` Ampersand-style 45°-symmetric cubic Bézier liquid-bezel drop anchored flush to `(top: 0, right: 0)`:
/// zero straight inner lines, zero boxy corner — one continuous organic diagonal curve bulging ~28pt past
/// iPhone 14 Pro's 55pt physical OLED display corner.
nonisolated struct TopRightCornerCutoutShape: Shape {
    var bottomLeftRadius: CGFloat = 20
    var fillet: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let ext = min(w, h) * 0.20
        var p = Path()
        // Tangent horizontal along top screen bezel
        p.move(to: CGPoint(x: rect.minX - ext, y: rect.minY))
        // Curve 1: concave top bezel flare -> 45° convex diagonal belly
        p.addCurve(
            to: CGPoint(x: rect.minX + w * 0.30, y: rect.maxY - h * 0.30),
            control1: CGPoint(x: rect.minX + w * 0.12, y: rect.minY),
            control2: CGPoint(x: rect.minX + w * 0.08, y: rect.maxY - h * 0.54)
        )
        // Curve 2: exact 45° mirror back into right screen bezel
        p.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY + ext),
            control1: CGPoint(x: rect.minX + w * 0.54, y: rect.maxY - h * 0.08),
            control2: CGPoint(x: rect.maxX, y: rect.maxY - h * 0.12)
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Stepped Dynamic-Island-safe pure `#000000` top-right bezel cutout shape:
/// - Top neck (`y = 0 .. neckHeight`) stays strictly `neckWidth` (`54pt`) wide so it clears
///   Dynamic Island by >75pt on every iPhone.
/// - Below `neckHeight` (cleanly below Dynamic Island), curves leftward via an inner concave
///   fillet into the compact `196pt` rounded-left menu body, flowing back into the right bezel.
nonisolated struct TopRightSteppedExpandedEarShape: Shape {
    var neckWidth: CGFloat = 54
    var neckHeight: CGFloat = 52
    var topFillet: CGFloat = 10
    var innerFillet: CGFloat = 14
    var bodyTopLeftRadius: CGFloat = 22
    var bottomLeftRadius: CGFloat = 24
    var bottomFillet: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        let nw = min(neckWidth, rect.width * 0.45)
        let nh = min(neckHeight, rect.height * 0.45)
        let neckLeftX = rect.maxX - nw
        let tf = min(topFillet, nw * 0.35, nh * 0.35)
        let inf = min(innerFillet, nh * 0.4, max(0, (neckLeftX - rect.minX) * 0.25))
        let tlr = min(bodyTopLeftRadius, (rect.height - nh) * 0.4, max(0, neckLeftX - rect.minX - inf))
        let blr = min(bottomLeftRadius, (rect.height - nh) * 0.45, rect.width * 0.45)
        let bf = min(bottomFillet, rect.width * 0.22)

        var p = Path()
        // Top concave fillet flowing into top bezel (minY = 0)
        p.move(to: CGPoint(x: neckLeftX - tf, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: neckLeftX, y: rect.minY + tf),
            control: CGPoint(x: neckLeftX, y: rect.minY)
        )
        // Narrow neck vertical edge clearing Dynamic Island
        p.addLine(to: CGPoint(x: neckLeftX, y: nh - inf))
        // Smooth inner concave fillet stepping leftward below Dynamic Island
        p.addQuadCurve(
            to: CGPoint(x: neckLeftX - inf, y: nh),
            control: CGPoint(x: neckLeftX, y: nh)
        )
        // Menu body top edge leftward to rounded top-left corner
        p.addLine(to: CGPoint(x: rect.minX + tlr, y: nh))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: nh + tlr),
            control: CGPoint(x: rect.minX, y: nh)
        )
        // Menu body left edge down to rounded bottom-left corner
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - blr))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + blr, y: rect.maxY),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        // Bottom edge rightward into concave bezel fillet
        p.addLine(to: CGPoint(x: rect.maxX - bf, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY + bf),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        // Right bezel edge back to top-right
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Legacy alias kept compiling for any external callers.
nonisolated struct TopRightConcaveEarShape: Shape {
    var fillet: CGFloat = 10
    func path(in rect: CGRect) -> Path {
        TopRightCornerCutoutShape(bottomLeftRadius: 20, fillet: fillet).path(in: rect)
    }
}

/// Legacy alias kept compiling for any external callers.
nonisolated struct TopRightExpandedEarShape: Shape {
    var cornerRadius: CGFloat = 24
    var fillet: CGFloat = 10
    func path(in rect: CGRect) -> Path {
        TopRightSteppedExpandedEarShape(bottomLeftRadius: cornerRadius, bottomFillet: fillet).path(in: rect)
    }
}

/// True hardware-safe Ampersand top-right pure `#000000` diagonal liquid-bezel drop (`(top: 0, right: 0)`):
/// - Collapsed: `52×52pt` 45°-symmetric diagonal bezel drop (`demo.tab.passport`) with `14pt` white `gearshape.fill`
///   centered optically at `(W - 25.5, 25.5)` — completely clear of iPhone 14/15/16/17/18 Pro's `55pt` physical OLED corner!
/// - Expanded: stepped Dynamic-Island-safe cutout (`52pt` top neck framing `✕` at exact same `(W - 25.5, 25.5)` -> `184pt` menu body).
@MainActor
struct LiveTopRightSettingsEar: View {
    static let collapsedWidth: CGFloat = 52
    static let collapsedHeight: CGFloat = 52
    static let collapsedHitTargetSize: CGFloat = 52
    static let iconInsetFromCorner: CGFloat = 25.5
    static let expandedNeckWidth: CGFloat = 52
    static let expandedMenuWidth: CGFloat = 184

    @Binding var isExpanded: Bool
    let pendingReviewCount: Int
    var topSafeAreaInset: CGFloat = 54
    let onOpenAccount: () -> Void
    let onOpenPaywall: () -> Void
    let onOpenReviewInbox: () -> Void
    var onBeforeExpand: () -> Void = {}

    @Environment(\.appLanguageSettings) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static var earSpring: Animation {
        .interpolatingSpring(mass: 0.75, stiffness: 250, damping: 21)
    }

    static func expandedNeckHeight(for topSafeAreaInset: CGFloat) -> CGFloat {
        max(52, topSafeAreaInset - 2)
    }

    private var animation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : Self.earSpring
    }

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    var body: some View {
        let neckHeight = Self.expandedNeckHeight(for: topSafeAreaInset)

        ZStack(alignment: .topTrailing) {
            if !isExpanded {
                Button {
                    SaveHaptics.tap()
                    onBeforeExpand()
                    withAnimation(animation) {
                        isExpanded = true
                    }
                } label: {
                    ZStack {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .position(
                                x: Self.collapsedWidth - Self.iconInsetFromCorner,
                                y: Self.iconInsetFromCorner
                            )
                        if pendingReviewCount > 0 {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 4.5, height: 4.5)
                                .position(
                                    x: Self.collapsedWidth - Self.iconInsetFromCorner - 7.5,
                                    y: Self.iconInsetFromCorner + 7.5
                                )
                        }
                    }
                    .frame(width: Self.collapsedWidth, height: Self.collapsedHeight)
                    .background(TopRightCornerCutoutShape().fill(Color.black))
                    .shadow(color: .black.opacity(0.14), radius: 5, x: -1, y: 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback(prominent: true)
                .accessibilityLabel(copy("Settings and account", "設定與帳號"))
                .accessibilityIdentifier("demo.tab.passport")
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .scale(scale: 0.86, anchor: .topTrailing))
                )
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    // Narrow `52pt` top neck framing `✕` at exact same `(W - 25.5, 25.5)` optical center — clears Dynamic Island by >81pt
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Button {
                            SaveHaptics.tap()
                            withAnimation(animation) {
                                isExpanded = false
                            }
                        } label: {
                            ZStack {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 26, height: 26)
                                    .background(Color.white.opacity(0.16), in: Circle())
                                    .position(
                                        x: Self.expandedNeckWidth - Self.iconInsetFromCorner,
                                        y: Self.iconInsetFromCorner
                                    )
                            }
                            .frame(width: Self.expandedNeckWidth, height: neckHeight)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(copy("Close settings", "關閉設定"))
                        .accessibilityIdentifier("live.settingsEar.close")
                    }
                    .frame(height: neckHeight)

                    // Sleek compact `184pt` menu body strictly BELOW Dynamic Island
                    VStack(alignment: .leading, spacing: 0) {
                        Text("SAVVY")
                            .font(.system(size: 9, weight: .black, design: .rounded))
                            .tracking(1.6)
                            .foregroundStyle(Color.white.opacity(0.50))
                            .padding(.horizontal, 13)
                            .padding(.top, 9)
                            .padding(.bottom, 3)

                        earRow(
                            icon: "person.crop.circle",
                            title: copy("Profile & Share", "個人檔案與分享"),
                            id: "live.settingsEar.profile"
                        ) {
                            collapseAndRun(onOpenAccount)
                        }

                        earDivider

                        earRow(
                            icon: "sparkles",
                            title: "Savvy Pro",
                            pill: "500+",
                            id: "live.settingsEar.pro"
                        ) {
                            collapseAndRun(onOpenPaywall)
                        }

                        earDivider

                        earRow(
                            icon: "airplane",
                            title: copy("Offline Vault", "離線旅遊包"),
                            id: "live.settingsEar.vault"
                        ) {
                            collapseAndRun(onOpenAccount)
                        }

                        if pendingReviewCount > 0 {
                            earDivider
                            earRow(
                                icon: "tray.full",
                                title: copy("To review", "待確認線索"),
                                pill: "\(pendingReviewCount)",
                                id: "live.settingsEar.review"
                            ) {
                                collapseAndRun(onOpenReviewInbox)
                            }
                        }

                        earDivider

                        earRow(
                            icon: "globe",
                            title: language.language == .traditionalChinese
                                ? "語言：繁體中文"
                                : "Language: EN",
                            id: "live.settingsEar.language"
                        ) {
                            SaveHaptics.tap()
                            language.language = language.language == .traditionalChinese
                                ? .english
                                : .traditionalChinese
                        }

                        earDivider

                        earRow(
                            icon: "rectangle.portrait.and.arrow.right",
                            title: copy("Account & Sign Out", "帳號與登出"),
                            id: "live.settingsEar.account"
                        ) {
                            collapseAndRun(onOpenAccount)
                        }
                    }
                    .padding(.bottom, 9)
                }
                .frame(width: Self.expandedMenuWidth, alignment: .leading)
                .background(
                    TopRightSteppedExpandedEarShape(
                        neckWidth: Self.expandedNeckWidth,
                        neckHeight: neckHeight,
                        topFillet: 8,
                        innerFillet: 13,
                        bodyTopLeftRadius: 20,
                        bottomLeftRadius: 22,
                        bottomFillet: 8
                    )
                    .fill(Color.black)
                )
                .shadow(color: .black.opacity(0.26), radius: 18, x: -4, y: 8)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("live.settingsEar.menu")
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .scale(scale: 0.78, anchor: .topTrailing))
                )
            }
        }
        .animation(animation, value: isExpanded)
    }

    private var earDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.10))
            .frame(height: 0.5)
            .padding(.horizontal, 13)
    }

    private func collapseAndRun(_ action: @escaping () -> Void) {
        SaveHaptics.tap()
        withAnimation(animation) {
            isExpanded = false
        }
        action()
    }

    private func earRow(
        icon: String,
        title: String,
        pill: String? = nil,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .frame(width: 17, alignment: .center)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
                Spacer(minLength: 4)
                if let pill {
                    Text(pill)
                        .font(.system(size: 10, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white, in: Capsule())
                }
            }
            .padding(.horizontal, 13)
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityIdentifier(id)
    }
}

// MARK: - Build 230 PR A: `@rakshaa_t` Arch-Card Month Calendar + Day Detail Overlay

/// Signature `@rakshaa_t` Arch Card shape: full semicircular dome top + `8pt` subtle bottom corners.
nonisolated struct MoseyArchCardShape: Shape {
    var bottomCornerRadius: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        let domeRadius = rect.width / 2
        let br = min(bottomCornerRadius, rect.width * 0.35, max(0, (rect.height - domeRadius) * 0.5))
        var p = Path()
        p.addArc(
            center: CGPoint(x: rect.midX, y: rect.minY + domeRadius),
            radius: domeRadius,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - br, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + br, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - br),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        p.closeSubpath()
        return p
    }
}

struct LiveMoseyArchCalendarDay: Identifiable, Equatable {
    let id: String
    let date: Date
    let dayNumber: Int
    let isToday: Bool
    let places: [Place]
}

struct LiveMoseyArchCalendarMonth: Identifiable, Equatable {
    let id: String
    let year: Int
    let month: Int
    let leadingEmptySlots: Int
    let days: [LiveMoseyArchCalendarDay]
    let totalVisits: Int

    func title(language: AppLanguage) -> String {
        if language == .english {
            let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            let label = (1...12).contains(month) ? names[month - 1] : "\(month)"
            return "\(label) \(year)"
        }
        return "\(month)月"
    }
}

enum LiveMoseyArchCalendarModel {
    static let weekdayLabels = ["M", "T", "W", "T", "F", "S", "S"]

    /// Builds deterministic newest-first monthly calendar sections (Monday-first 7-column grid).
    /// Always includes `today`'s month so Today's `#FF4D6D` focal dot & quick check-in arch are reachable.
    static func buildMonths(
        from memories: [Place],
        visitDates: [UUID: Date],
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> [LiveMoseyArchCalendarMonth] {
        var cal = calendar
        cal.firstWeekday = 2

        let todayDay = cal.startOfDay(for: today)
        var placesByDay: [Date: [Place]] = [:]
        var monthKeys = Set<DateComponents>()

        let todayYM = cal.dateComponents([.year, .month], from: todayDay)
        monthKeys.insert(todayYM)

        for place in memories {
            let effective = SavvyMoseyHomeView.effectiveWalkDate(for: place, visitDates: visitDates)
            let dayStart = cal.startOfDay(for: effective)
            placesByDay[dayStart, default: []].append(place)
            monthKeys.insert(cal.dateComponents([.year, .month], from: dayStart))
        }

        let sortedYM = monthKeys.sorted { lhs, rhs in
            let ly = lhs.year ?? 0, ry = rhs.year ?? 0
            if ly != ry { return ly > ry }
            return (lhs.month ?? 0) > (rhs.month ?? 0)
        }

        return sortedYM.compactMap { ym in
            guard let year = ym.year, let month = ym.month,
                  let firstOfMonth = cal.date(from: DateComponents(year: year, month: month, day: 1)),
                  let range = cal.range(of: .day, in: .month, for: firstOfMonth) else { return nil }

            let weekday = cal.component(.weekday, from: firstOfMonth)
            let leadingSlots = (weekday + 5) % 7

            var days: [LiveMoseyArchCalendarDay] = []
            var monthTotal = 0
            days.reserveCapacity(range.count)
            for dayNum in range {
                guard let dayDate = cal.date(from: DateComponents(year: year, month: month, day: dayNum)) else { continue }
                let start = cal.startOfDay(for: dayDate)
                let dayPlaces = placesByDay[start] ?? []
                monthTotal += dayPlaces.count
                days.append(
                    LiveMoseyArchCalendarDay(
                        id: String(format: "%04d-%02d-%02d", year, month, dayNum),
                        date: start,
                        dayNumber: dayNum,
                        isToday: start == todayDay,
                        places: dayPlaces
                    )
                )
            }
            return LiveMoseyArchCalendarMonth(
                id: String(format: "%04d-%02d", year, month),
                year: year,
                month: month,
                leadingEmptySlots: leadingSlots,
                days: days,
                totalVisits: monthTotal
            )
        }
    }
}

/// `@rakshaa_t` 7-column Arch-Card Month Calendar for Memory (`拱門月曆`).
@MainActor
struct LiveMoseyArchCalendarView: View {
    let memories: [Place]
    let visitDates: [UUID: Date]
    var today: Date = Date()
    let onTapTodayBlank: () -> Void
    let onSelectVisitedDay: (LiveMoseyArchCalendarDay) -> Void

    @Environment(\.appLanguageSettings) private var language

    private static let todayFocalPink = Color(hex: "FF4D6D")
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: 7)

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    var body: some View {
        let months = LiveMoseyArchCalendarModel.buildMonths(
            from: memories,
            visitDates: visitDates,
            today: today
        )
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 20, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(months) { month in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(month.title(language: language.language))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(EditsPalette.ink)
                                Text("· \(month.totalVisits) " + copy(month.totalVisits == 1 ? "footprint" : "footprints", "個足跡"))
                                    .font(.caption.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(EditsPalette.muted)
                                Spacer(minLength: 0)
                            }

                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(0..<month.leadingEmptySlots, id: \.self) { slot in
                                    Color.clear
                                        .frame(height: 1)
                                        .accessibilityHidden(true)
                                        .id("\(month.id)-pad-\(slot)")
                                }
                                ForEach(month.days) { day in
                                    archDayCell(day)
                                }
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("live.mosey.calendar.month.\(month.id)")
                    }
                } header: {
                    LazyVGrid(columns: columns, spacing: 7) {
                        ForEach(Array(LiveMoseyArchCalendarModel.weekdayLabels.enumerated()), id: \.offset) { _, label in
                            Text(label)
                                .font(.system(size: 11, weight: .bold))
                                .tracking(0.6)
                                .foregroundStyle(EditsPalette.muted)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.vertical, 6)
                    .background(EditsPalette.canvas.opacity(0.96))
                }
            }
            .padding(.bottom, 96)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.mosey.calendar")
    }

    private func archDayCell(_ day: LiveMoseyArchCalendarDay) -> some View {
        let heroPlace = day.places.first
        let isInteractive = heroPlace != nil || day.isToday
        return Button {
            if !day.places.isEmpty {
                onSelectVisitedDay(day)
            } else if day.isToday {
                onTapTodayBlank()
            }
        } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .bottomTrailing) {
                    if let heroPlace {
                        LiveSavedPlaceCover(place: heroPlace)
                            .clipShape(MoseyArchCardShape(bottomCornerRadius: 8))
                            .overlay(
                                MoseyArchCardShape(bottomCornerRadius: 8)
                                    .stroke(day.isToday ? Self.todayFocalPink : Color.black.opacity(0.08), lineWidth: day.isToday ? 1.5 : 0.6)
                            )
                        if day.places.count > 1 {
                            Text("+\(day.places.count - 1)")
                                .font(.system(size: 8.5, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1.5)
                                .background(EditsPalette.ink.opacity(0.86), in: Capsule())
                                .padding(3)
                        }
                    } else {
                        MoseyArchCardShape(bottomCornerRadius: 8)
                            .fill(Color(hex: "F2F2F5"))
                            .overlay(
                                MoseyArchCardShape(bottomCornerRadius: 8)
                                    .stroke(
                                        day.isToday ? Self.todayFocalPink.opacity(0.65) : EditsPalette.hairline,
                                        style: day.isToday ? StrokeStyle(lineWidth: 1.25, dash: [3, 2.5]) : StrokeStyle(lineWidth: 0.5)
                                    )
                            )
                            .overlay {
                                if day.isToday {
                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Self.todayFocalPink)
                                }
                            }
                    }
                }
                .aspectRatio(0.76, contentMode: .fit)

                VStack(spacing: 2) {
                    Text("\(day.dayNumber)")
                        .font(.system(size: 11, weight: day.isToday ? .bold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(day.isToday ? EditsPalette.ink : EditsPalette.muted)
                    Circle()
                        .fill(day.isToday ? Self.todayFocalPink : Color.clear)
                        .frame(width: 4.5, height: 4.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isInteractive)
        .accessibilityIdentifier("live.mosey.calendar.day.\(day.id)")
    }
}

/// Centered oversized Arch Hero Card + Vertical Day Timeline overlay when tapping a visited day in `LiveMoseyArchCalendarView`.
@MainActor
struct LiveMoseyArchDayDetailOverlay: View {
    let day: LiveMoseyArchCalendarDay
    let onOpenPlace: (Place) -> Void
    let onLogDay: () -> Void
    let onClose: () -> Void

    @Environment(\.appLanguageSettings) private var language

    private static let monthDayFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "MMM d"
        return fmt
    }()

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    var body: some View {
        let hero = day.places.first
        let cityLabel: String? = hero.flatMap { place in
            LiveCityFilter.detect(
                address: place.address,
                coordinate: place.hasValidCoordinate ? place.coordinate : nil
            )?.displayName(language: language.language)
        }

        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.monthDayFormatter.string(from: day.date))
                            .font(.system(size: 20, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(EditsPalette.ink)
                        Text("\(day.places.count) " + copy(day.places.count == 1 ? "footprint" : "footprints", "個足跡"))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(EditsPalette.muted)
                    }
                    Spacer(minLength: 8)
                    Button {
                        SaveHaptics.tap()
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(EditsPalette.ink)
                            .frame(width: 34, height: 34)
                            .background(EditsPalette.card, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(copy("Close day detail", "關閉當日足跡"))
                    .accessibilityIdentifier("live.mosey.calendar.detail.close")
                }

                // Centered Oversized Arch Hero Card
                if let hero {
                    ZStack(alignment: .bottomLeading) {
                        LiveSavedPlaceCover(place: hero)
                            .frame(width: 210, height: 258)
                            .clipShape(MoseyArchCardShape(bottomCornerRadius: 16))

                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.62)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                        .frame(width: 210, height: 258)
                        .clipShape(MoseyArchCardShape(bottomCornerRadius: 16))
                        .allowsHitTesting(false)

                        VStack(alignment: .leading, spacing: 4) {
                            if let cityLabel {
                                Text(cityLabel)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(EditsPalette.ink)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.white.opacity(0.92), in: Capsule())
                            }
                            Text(hero.name)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Color.white)
                                .lineLimit(2)
                        }
                        .padding(14)
                    }
                    .frame(width: 210, height: 258)
                    .overlay(
                        MoseyArchCardShape(bottomCornerRadius: 16)
                            .stroke(Color.black.opacity(0.08), lineWidth: 0.75)
                    )
                    .shadow(color: .black.opacity(0.14), radius: 16, y: 8)
                }

                // Vertical timeline of places visited on this day
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(day.places) { place in
                            let cleanNote = LivePlaceNotePersistence.split(rawNote: place.note).personalNote
                            Button {
                                SaveHaptics.tap()
                                onOpenPlace(place)
                            } label: {
                                HStack(spacing: 10) {
                                    LiveSavedPlaceCover(place: place)
                                        .frame(width: 40, height: 40)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(place.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(EditsPalette.ink)
                                            .lineLimit(1)
                                        Text(cleanNote.isEmpty ? place.address : cleanNote)
                                            .font(.caption2)
                                            .foregroundStyle(EditsPalette.muted)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(EditsPalette.muted)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(minHeight: 52)
                                .background(Color(hex: "F5F5F7"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback()
                            .accessibilityIdentifier("live.mosey.calendar.detail.place.\(place.id.uuidString)")
                        }
                    }
                }
                .frame(maxHeight: 168)

                Button {
                    SaveHaptics.tap()
                    onLogDay()
                } label: {
                    Label(copy("Log another stop for this day", "補記這一天"), systemImage: "plus")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(EditsPalette.ink, in: Capsule())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback(prominent: true)
                .accessibilityIdentifier("live.mosey.calendar.detail.logDay")
            }
            .padding(18)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))
            .shadow(color: .black.opacity(0.20), radius: 24, y: 10)
            .padding(.horizontal, 20)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.mosey.calendar.detail")
    }
}

// MARK: - Build 231: `@rakshaa_t` 3D Circular Arch-Card Turntable (`LiveMoseyArchReelView`)

enum LiveMoseyCalendarDisplayMode: String, Equatable, CaseIterable {
    case reel
    case grid
}

/// Pure, 60fps isometric 3D turntable geometry math for `@rakshaa_t`'s circular arch-card reel.
enum LiveMoseyArchReelGeometry {
    static let radiusX: CGFloat = 126
    static let radiusY: CGFloat = 46
    static let frontFocusHalfAngle: Double = 0.35

    struct SlotTransform: Equatable {
        let x: CGFloat
        let y: CGFloat
        let scale: CGFloat
        let opacity: Double
        let yRotationDegrees: Double
        let liftY: CGFloat
        let zIndex: Double
        let isFrontFocused: Bool
    }

    /// Wraps any radian angle cleanly into `[-π, π]`.
    static func normalizedAngle(_ radians: Double) -> Double {
        var angle = radians.truncatingRemainder(dividingBy: 2.0 * .pi)
        if angle > .pi { angle -= 2.0 * .pi }
        if angle < -.pi { angle += 2.0 * .pi }
        return angle
    }

    static func transform(forRelativeAngle rawTheta: Double) -> SlotTransform {
        let theta = normalizedAngle(rawTheta)
        let frontness = (cos(theta) + 1.0) / 2.0
        let x = CGFloat(sin(theta)) * radiusX
        let y = CGFloat(cos(theta)) * radiusY
        let absTheta = abs(theta)
        let isFrontFocused = absTheta < frontFocusHalfAngle

        // Smoothstep focal blend for silky front lift + upright hinge
        let rawFocus = max(0.0, min(1.0, 1.0 - absTheta / 0.44))
        let focus = rawFocus * rawFocus * (3.0 - 2.0 * rawFocus)

        let baseScale = 0.56 + frontness * 0.36
        let scale = CGFloat(baseScale + focus * (1.18 - baseScale))
        let liftY = CGFloat(-24.0 * focus)
        let yRotationDegrees = (sin(theta) * -42.0) * (1.0 - focus)
        let opacity = 0.45 + frontness * 0.55
        let zIndex = frontness * 100.0 + (isFrontFocused ? 20.0 : 0.0)

        return SlotTransform(
            x: x,
            y: y,
            scale: scale,
            opacity: opacity,
            yRotationDegrees: yRotationDegrees,
            liftY: liftY,
            zIndex: zIndex,
            isFrontFocused: isFrontFocused
        )
    }

    /// Builds a balanced 12-to-16 day ring of recent/visited arch slots around `today` so the 3D turntable
    /// always forms a full sculptural circular ring.
    static func buildReelDays(
        from memories: [Place],
        visitDates: [UUID: Date],
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> [LiveMoseyArchCalendarDay] {
        let todayStart = calendar.startOfDay(for: today)
        var byDay: [Date: [Place]] = [:]
        for place in memories {
            let effective = SavvyMoseyHomeView.effectiveWalkDate(for: place, visitDates: visitDates)
            let dayStart = calendar.startOfDay(for: effective)
            byDay[dayStart, default: []].append(place)
        }

        // Collect all visited days (up to 12 most recent) + today + trailing days to reach at least 12 slots
        var chosenDates = Set<Date>([todayStart])
        for visitedDay in byDay.keys.sorted(by: >).prefix(12) {
            chosenDates.insert(visitedDay)
        }
        var offset = 1
        while chosenDates.count < 12 && offset <= 30 {
            if let candidate = calendar.date(byAdding: .day, value: -offset, to: todayStart) {
                chosenDates.insert(calendar.startOfDay(for: candidate))
            }
            offset += 1
        }

        let ordered = chosenDates.sorted(by: <).suffix(16)
        return ordered.map { dayDate in
            let comps = calendar.dateComponents([.year, .month, .day], from: dayDate)
            let y = comps.year ?? 2026
            let m = comps.month ?? 1
            let d = comps.day ?? 1
            return LiveMoseyArchCalendarDay(
                id: String(format: "%04d-%02d-%02d", y, m, d),
                date: dayDate,
                dayNumber: d,
                isToday: dayDate == todayStart,
                places: byDay[dayDate] ?? []
            )
        }
    }
}

/// `@rakshaa_t`-inspired 60fps 3D Circular Arch-Card Turntable (`轉盤`):
/// smooth horizontal drag spins arch cards around an isometric puck ring with front lift, upright hinge,
/// `#FF4D6D` active focal tick, haptic ticks, and live day summary + squircle stop row below.
@MainActor
struct LiveMoseyArchReelView: View {
    let memories: [Place]
    let visitDates: [UUID: Date]
    var today: Date = Date()
    let onOpenPlace: (Place) -> Void
    let onTapTodayBlank: () -> Void
    let onSelectVisitedDay: (LiveMoseyArchCalendarDay) -> Void

    @State private var wheelAngle: Double = 0
    @State private var dragStartAngle: Double? = nil
    @State private var lastTickIndex: Int? = nil
    @State private var didInitializeSelection = false

    @Environment(\.appLanguageSettings) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let focalPink = Color(hex: "FF4D6D")

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    private func stepAngle(count: Int) -> Double {
        guard count > 0 else { return 0 }
        return (2.0 * .pi) / Double(count)
    }

    private func focusedIndex(count: Int) -> Int {
        guard count > 0 else { return 0 }
        let step = stepAngle(count: count)
        let raw = Int((-wheelAngle / step).rounded())
        let mod = ((raw % count) + count) % count
        return mod
    }

    private func formattedDaySubtitle(_ date: Date) -> String {
        let fmt = DateFormatter()
        if language.language == .english {
            fmt.locale = Locale(identifier: "en_US_POSIX")
            fmt.dateFormat = "EEEE · MMM d"
        } else {
            fmt.locale = Locale(identifier: "zh_Hant_TW")
            fmt.dateFormat = "EEEE · M月 d日"
        }
        return fmt.string(from: date)
    }

    private func dayHeadline(for day: LiveMoseyArchCalendarDay) -> String {
        guard let first = day.places.first else {
            return day.isToday
                ? copy("Today · Tap to log a stop", "今天 · 點一下記錄第一站")
                : copy("No footprints logged", "這天尚未記錄足跡")
        }
        let cityName = LiveCityFilter.detect(
            address: first.address,
            coordinate: first.hasValidCoordinate ? first.coordinate : nil
        )?.displayName(language: language.language)
        if day.places.count == 1 {
            if let cityName { return "\(cityName) · \(first.name)" }
            return first.name
        }
        if let cityName {
            return language.language == .english
                ? "\(cityName) · \(first.name) +\(day.places.count - 1)"
                : "\(cityName) · \(first.name) 等 \(day.places.count) 個足跡"
        }
        return language.language == .english
            ? "\(first.name) & \(day.places.count - 1) more"
            : "\(first.name) 等 \(day.places.count) 個足跡"
    }

    var body: some View {
        let days = LiveMoseyArchReelGeometry.buildReelDays(
            from: memories,
            visitDates: visitDates,
            today: today
        )
        let count = max(1, days.count)
        let step = stepAngle(count: count)
        let currentIndex = focusedIndex(count: count)
        let focusedDay = days.indices.contains(currentIndex) ? days[currentIndex] : days.first

        VStack(alignment: .leading, spacing: 14) {
            if reduceMotion {
                reduceMotionArchStrip(days: days, currentIndex: currentIndex, step: step)
            } else {
                isometricTurntableStage(days: days, count: count, step: step, currentIndex: currentIndex)
            }

            if let focusedDay {
                focusedDayFooter(focusedDay)
            }

            Spacer(minLength: 0)
        }
        .onAppear {
            guard !didInitializeSelection else { return }
            didInitializeSelection = true
            let defaultIndex = days.lastIndex(where: { !$0.places.isEmpty }) ?? max(0, days.count - 1)
            wheelAngle = -Double(defaultIndex) * step
            lastTickIndex = defaultIndex
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.mosey.reel")
    }

    private func isometricTurntableStage(
        days: [LiveMoseyArchCalendarDay],
        count: Int,
        step: Double,
        currentIndex: Int
    ) -> some View {
        ZStack {
            // Frosted circular turntable puck ring + #FF4D6D front focal rim tick
            ZStack(alignment: .bottom) {
                Ellipse()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.95), Color(hex: "F2F2F5").opacity(0.92)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Ellipse()
                            .stroke(Color.black.opacity(0.08), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.08), radius: 18, y: 10)
                    .frame(width: 286, height: 112)

                // Active focal rim tick directly beneath front card
                Capsule()
                    .fill(Self.focalPink)
                    .frame(width: 18, height: 4)
                    .shadow(color: Self.focalPink.opacity(0.45), radius: 5, y: 1)
                    .offset(y: -4)
            }
            .offset(y: 44)
            .allowsHitTesting(false)

            ForEach(Array(days.enumerated()), id: \.element.id) { idx, day in
                let theta = Double(idx) * step + wheelAngle
                let tf = LiveMoseyArchReelGeometry.transform(forRelativeAngle: theta)
                let isFocused = idx == currentIndex

                Button {
                    if isFocused {
                        if !day.places.isEmpty {
                            onSelectVisitedDay(day)
                        } else if day.isToday {
                            onTapTodayBlank()
                        }
                    } else {
                        SaveHaptics.select()
                        let delta = LiveMoseyArchReelGeometry.normalizedAngle(theta)
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.80)) {
                            wheelAngle -= delta
                        }
                        lastTickIndex = idx
                    }
                } label: {
                    reelArchCard(day: day, isFocused: isFocused)
                }
                .buttonStyle(.plain)
                .scaleEffect(tf.scale)
                .opacity(tf.opacity)
                .rotation3DEffect(
                    .degrees(tf.yRotationDegrees),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: 0.45
                )
                .offset(x: tf.x, y: tf.y + tf.liftY)
                .zIndex(tf.zIndex)
                .accessibilityIdentifier("live.mosey.reel.day.\(day.id)")
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 248)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    let base = dragStartAngle ?? wheelAngle
                    if dragStartAngle == nil { dragStartAngle = base }
                    let nextAngle = base + Double(value.translation.width) / 112.0
                    wheelAngle = nextAngle
                    let idx = focusedIndex(count: count)
                    if lastTickIndex != idx {
                        lastTickIndex = idx
                        SaveHaptics.select()
                    }
                }
                .onEnded { value in
                    let predicted = (dragStartAngle ?? wheelAngle) + Double(value.predictedEndTranslation.width) / 112.0
                    let snappedSlot = (predicted / step).rounded()
                    dragStartAngle = nil
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.80)) {
                        wheelAngle = snappedSlot * step
                    }
                    lastTickIndex = focusedIndex(count: count)
                }
        )
    }

    private func reduceMotionArchStrip(
        days: [LiveMoseyArchCalendarDay],
        currentIndex: Int,
        step: Double
    ) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Array(days.enumerated()), id: \.element.id) { idx, day in
                    let isFocused = idx == currentIndex
                    Button {
                        if isFocused {
                            if !day.places.isEmpty { onSelectVisitedDay(day) }
                            else if day.isToday { onTapTodayBlank() }
                        } else {
                            wheelAngle = -Double(idx) * step
                            lastTickIndex = idx
                        }
                    } label: {
                        reelArchCard(day: day, isFocused: isFocused)
                            .scaleEffect(isFocused ? 1.08 : 0.94)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
        }
        .frame(height: 152)
    }

    private func reelArchCard(day: LiveMoseyArchCalendarDay, isFocused: Bool) -> some View {
        VStack(spacing: 4) {
            ZStack(alignment: .bottomTrailing) {
                if let hero = day.places.first {
                    LiveSavedPlaceCover(place: hero)
                        .frame(width: 68, height: 88)
                        .clipShape(MoseyArchCardShape(bottomCornerRadius: 10))
                        .overlay(
                            MoseyArchCardShape(bottomCornerRadius: 10)
                                .stroke(isFocused ? EditsPalette.ink : Color.black.opacity(0.10), lineWidth: isFocused ? 1.5 : 0.75)
                        )
                    if day.places.count > 1 {
                        Text("+\(day.places.count - 1)")
                            .font(.system(size: 8.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(EditsPalette.ink.opacity(0.88), in: Capsule())
                            .padding(4)
                    }
                } else {
                    MoseyArchCardShape(bottomCornerRadius: 10)
                        .fill(Color(hex: "F2F2F5"))
                        .frame(width: 68, height: 88)
                        .overlay(
                            MoseyArchCardShape(bottomCornerRadius: 10)
                                .stroke(
                                    day.isToday ? Self.focalPink.opacity(0.75) : EditsPalette.hairline,
                                    style: day.isToday ? StrokeStyle(lineWidth: 1.25, dash: [3.5, 2.5]) : StrokeStyle(lineWidth: 0.6)
                                )
                        )
                        .overlay {
                            if day.isToday {
                                Image(systemName: "plus")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Self.focalPink)
                            }
                        }
                }
            }
            .shadow(color: .black.opacity(isFocused ? 0.18 : 0.06), radius: isFocused ? 12 : 4, y: isFocused ? 6 : 2)

            HStack(spacing: 3) {
                Text("\(day.dayNumber)")
                    .font(.system(size: 10.5, weight: isFocused ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(isFocused ? EditsPalette.ink : EditsPalette.muted)
                if day.isToday {
                    Circle()
                        .fill(Self.focalPink)
                        .frame(width: 4.5, height: 4.5)
                }
            }
        }
    }

    private func focusedDayFooter(_ day: LiveMoseyArchCalendarDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(formattedDaySubtitle(day.date))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(EditsPalette.muted)
                Text(dayHeadline(for: day))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(EditsPalette.ink)
                    .lineLimit(1)
            }
            .accessibilityIdentifier("live.mosey.reel.headline")

            if !day.places.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(day.places) { place in
                            Button {
                                SaveHaptics.tap()
                                onOpenPlace(place)
                            } label: {
                                VStack(spacing: 4) {
                                    LiveSavedPlaceCover(place: place)
                                        .frame(width: 56, height: 56)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .stroke(EditsPalette.hairline, lineWidth: 0.75)
                                        )
                                    Text(place.name)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(EditsPalette.ink)
                                        .lineLimit(1)
                                        .frame(width: 62)
                                }
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback()
                        }
                    }
                }
            } else if day.isToday {
                Button(action: onTapTodayBlank) {
                    Label(copy("Check in today", "今天打卡記錄"), systemImage: "plus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .frame(height: 38)
                        .background(EditsPalette.ink, in: Capsule())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback(prominent: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))
    }
}

/// Unified bottom-navbar Expandable Liquid Glass control (`rit3zh/expandable-bottom-tabs` pattern)
/// rendered on the actual bottom `dock` row (`height: 52pt`) across all main tabs.
@MainActor
struct LiveExpandableBottomDock<CollapsedTabs: View, PrimaryExpanded: View>: View {
    @Binding var mode: LiveDockExpandMode
    let collapsedTabIcon: String
    let primaryIcon: String
    var primaryBadgeSymbol: String? = nil
    let primaryLabel: String
    let primaryExpandedTitle: String
    var primaryExpandedSubtitle: String? = nil
    var primaryHasIndicator: Bool = false
    let primaryID: String
    let primaryExpandedID: String
    let secondaryIcon: String
    let secondaryLabel: String
    let secondaryExpandedTitle: String
    var secondaryHasIndicator: Bool = false
    let secondaryID: String
    let secondaryExpandedID: String
    var dockID: String = "live.dock.expandable"
    var hidesSecondaryWhenPrimaryExpanded: Bool = false
    var usesLightPrimaryExpandedSurface: Bool = false
    var onBeforeToggle: () -> Void = {}
    var onBeforeCollapse: () -> Void = {}
    @ViewBuilder let collapsedTabs: () -> CollapsedTabs
    let customPrimaryExpanded: ((CGFloat) -> PrimaryExpanded)?

    @Environment(\.appLanguageSettings) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var dockMorphNS

    init(
        mode: Binding<LiveDockExpandMode>,
        collapsedTabIcon: String,
        primaryIcon: String,
        primaryBadgeSymbol: String? = nil,
        primaryLabel: String,
        primaryExpandedTitle: String,
        primaryExpandedSubtitle: String? = nil,
        primaryHasIndicator: Bool = false,
        primaryID: String,
        primaryExpandedID: String,
        secondaryIcon: String,
        secondaryLabel: String,
        secondaryExpandedTitle: String,
        secondaryHasIndicator: Bool = false,
        secondaryID: String,
        secondaryExpandedID: String,
        dockID: String = "live.dock.expandable",
        hidesSecondaryWhenPrimaryExpanded: Bool = false,
        usesLightPrimaryExpandedSurface: Bool = false,
        onBeforeToggle: @escaping () -> Void = {},
        onBeforeCollapse: @escaping () -> Void = {},
        @ViewBuilder collapsedTabs: @escaping () -> CollapsedTabs,
        @ViewBuilder primaryExpandedContent: @escaping (CGFloat) -> PrimaryExpanded
    ) {
        self._mode = mode
        self.collapsedTabIcon = collapsedTabIcon
        self.primaryIcon = primaryIcon
        self.primaryBadgeSymbol = primaryBadgeSymbol
        self.primaryLabel = primaryLabel
        self.primaryExpandedTitle = primaryExpandedTitle
        self.primaryExpandedSubtitle = primaryExpandedSubtitle
        self.primaryHasIndicator = primaryHasIndicator
        self.primaryID = primaryID
        self.primaryExpandedID = primaryExpandedID
        self.secondaryIcon = secondaryIcon
        self.secondaryLabel = secondaryLabel
        self.secondaryExpandedTitle = secondaryExpandedTitle
        self.secondaryHasIndicator = secondaryHasIndicator
        self.secondaryID = secondaryID
        self.secondaryExpandedID = secondaryExpandedID
        self.dockID = dockID
        self.hidesSecondaryWhenPrimaryExpanded = hidesSecondaryWhenPrimaryExpanded
        self.usesLightPrimaryExpandedSurface = usesLightPrimaryExpandedSurface
        self.onBeforeToggle = onBeforeToggle
        self.onBeforeCollapse = onBeforeCollapse
        self.collapsedTabs = collapsedTabs
        self.customPrimaryExpanded = primaryExpandedContent
    }

    init(
        mode: Binding<LiveDockExpandMode>,
        collapsedTabIcon: String,
        primaryIcon: String,
        primaryBadgeSymbol: String? = nil,
        primaryLabel: String,
        primaryExpandedTitle: String,
        primaryExpandedSubtitle: String? = nil,
        primaryHasIndicator: Bool = false,
        primaryID: String,
        primaryExpandedID: String,
        secondaryIcon: String,
        secondaryLabel: String,
        secondaryExpandedTitle: String,
        secondaryHasIndicator: Bool = false,
        secondaryID: String,
        secondaryExpandedID: String,
        dockID: String = "live.dock.expandable",
        onBeforeToggle: @escaping () -> Void = {},
        @ViewBuilder collapsedTabs: @escaping () -> CollapsedTabs
    ) where PrimaryExpanded == EmptyView {
        self._mode = mode
        self.collapsedTabIcon = collapsedTabIcon
        self.primaryIcon = primaryIcon
        self.primaryBadgeSymbol = primaryBadgeSymbol
        self.primaryLabel = primaryLabel
        self.primaryExpandedTitle = primaryExpandedTitle
        self.primaryExpandedSubtitle = primaryExpandedSubtitle
        self.primaryHasIndicator = primaryHasIndicator
        self.primaryID = primaryID
        self.primaryExpandedID = primaryExpandedID
        self.secondaryIcon = secondaryIcon
        self.secondaryLabel = secondaryLabel
        self.secondaryExpandedTitle = secondaryExpandedTitle
        self.secondaryHasIndicator = secondaryHasIndicator
        self.secondaryID = secondaryID
        self.secondaryExpandedID = secondaryExpandedID
        self.dockID = dockID
        self.hidesSecondaryWhenPrimaryExpanded = false
        self.usesLightPrimaryExpandedSurface = false
        self.onBeforeToggle = onBeforeToggle
        self.collapsedTabs = collapsedTabs
        self.customPrimaryExpanded = nil
    }

    private var glassAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : SavvyMoseyHomeView.liquidGlassSpring
    }

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 6) {
                    dockRowContent
                }
            } else {
                dockRowContent
            }
        }
        .frame(height: 52)
        .animation(glassAnimation, value: mode)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(dockID)
    }

    private var dockRowContent: some View {
        GeometryReader { geo in
            let totalWidth = max(240, geo.size.width)
            let circleWidth: CGFloat = 52
            let gap: CGFloat = 6
            let standardWideWidth = max(120, totalWidth - circleWidth * 2 - gap * 2)
            let fullWideWidth = max(160, totalWidth - circleWidth - gap)
            let isExpanded = mode != .collapsed
            let isPrimary = mode == .primary
            let isSecondary = mode == .secondary
            let hideSecondaryNow = isPrimary && hidesSecondaryWhenPrimaryExpanded

            let leftWidth = isExpanded ? circleWidth : standardWideWidth
            let primaryWidth = isPrimary ? (hideSecondaryNow ? fullWideWidth : standardWideWidth) : circleWidth
            let secondaryWidth = hideSecondaryNow ? 0 : (isSecondary ? standardWideWidth : circleWidth)

            HStack(spacing: 0) {
                // Segment 0: Persistent tab strip <-> collapsed active-tab circle (zero if/else remount)
                ZStack(alignment: .leading) {
                    collapsedTabs()
                        .frame(width: standardWideWidth, height: 52)
                        .modifier(DockMorphBlur(isVisible: !isExpanded, reduceMotion: reduceMotion))

                    Button {
                        SaveHaptics.tap()
                        onBeforeCollapse()
                        withAnimation(glassAnimation) {
                            mode.dismiss()
                        }
                    } label: {
                        Image(systemName: collapsedTabIcon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(EditsPalette.ink)
                            .frame(width: circleWidth, height: 52)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback()
                    .accessibilityLabel(copy("Show navigation tabs", "返回主導覽列"))
                    .accessibilityIdentifier("\(dockID).collapse")
                    .modifier(DockMorphBlur(isVisible: isExpanded, reduceMotion: reduceMotion))
                }
                .frame(width: leftWidth, height: 52, alignment: .leading)
                .clipShape(Capsule())
                .modifier(MoseyLiquidGlassSurface(shape: Capsule()))
                .modifier(DockMorphID(id: "dock.tabs", namespace: dockMorphNS))

                Spacer().frame(width: gap)

                // Segment 1: Persistent primary circle <-> expanded primary pill / interactive search bar
                ZStack {
                    if !usesLightPrimaryExpandedSurface {
                        Capsule()
                            .fill(EditsPalette.ink)
                            .opacity(isPrimary ? 1 : 0)
                            .allowsHitTesting(false)
                    } else {
                        Capsule()
                            .fill(Color.white.opacity(0.96))
                            .overlay(Capsule().stroke(EditsPalette.ink.opacity(0.22), lineWidth: 1))
                            .opacity(isPrimary ? 1 : 0)
                            .allowsHitTesting(false)
                    }

                    Button {
                        SaveHaptics.tap()
                        onBeforeToggle()
                        withAnimation(glassAnimation) {
                            mode.toggle(.primary)
                        }
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: primaryIcon)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(EditsPalette.ink)
                                .frame(width: circleWidth, height: 52)
                            if let primaryBadgeSymbol {
                                Image(systemName: primaryBadgeSymbol)
                                    .font(.system(size: 8.5, weight: .black))
                                    .foregroundStyle(EditsPalette.ink)
                                    .offset(x: -10, y: 11)
                            } else if primaryHasIndicator {
                                Circle()
                                    .fill(EditsPalette.ink)
                                    .frame(width: 6, height: 6)
                                    .offset(x: -11, y: 12)
                            }
                        }
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback()
                    .accessibilityLabel(primaryLabel)
                    .accessibilityIdentifier(primaryID)
                    .modifier(DockMorphBlur(isVisible: !isPrimary, reduceMotion: reduceMotion))

                    Group {
                        if let customPrimaryExpanded {
                            customPrimaryExpanded(hideSecondaryNow ? fullWideWidth : standardWideWidth)
                                .frame(width: hideSecondaryNow ? fullWideWidth : standardWideWidth, height: 52)
                                .disabled(!isPrimary)
                                .allowsHitTesting(isPrimary)
                        } else {
                            Button {
                                SaveHaptics.tap()
                                withAnimation(glassAnimation) {
                                    mode.dismiss()
                                }
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: primaryIcon)
                                        .font(.system(size: 16, weight: .semibold))
                                    Text(primaryExpandedTitle)
                                        .font(.subheadline.weight(.bold))
                                        .lineLimit(1)
                                    if let subtitle = primaryExpandedSubtitle, !subtitle.isEmpty {
                                        Text(subtitle)
                                            .font(.caption.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(Color.white.opacity(0.82))
                                            .lineLimit(1)
                                    }
                                }
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 14)
                                .frame(width: standardWideWidth, height: 52)
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback(prominent: true)
                            .accessibilityIdentifier(primaryExpandedID)
                        }
                    }
                    .modifier(DockMorphBlur(isVisible: isPrimary, reduceMotion: reduceMotion))
                }
                .frame(width: primaryWidth, height: 52)
                .clipShape(Capsule())
                .modifier(MoseyLiquidGlassSurface(shape: Capsule()))
                .modifier(DockMorphID(id: "dock.primary", namespace: dockMorphNS))

                Spacer().frame(width: hideSecondaryNow ? 0 : gap)

                // Segment 2: Persistent secondary circle <-> expanded secondary pill
                ZStack {
                    Capsule()
                        .fill(EditsPalette.ink)
                        .opacity(isSecondary ? 1 : 0)
                        .allowsHitTesting(false)

                    Button {
                        SaveHaptics.tap()
                        onBeforeToggle()
                        withAnimation(glassAnimation) {
                            mode.toggle(.secondary)
                        }
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: secondaryIcon)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(EditsPalette.ink)
                                .frame(width: circleWidth, height: 52)
                            if secondaryHasIndicator {
                                Circle()
                                    .fill(EditsPalette.ink)
                                    .frame(width: 6, height: 6)
                                    .offset(x: -11, y: 12)
                            }
                        }
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback()
                    .accessibilityLabel(secondaryLabel)
                    .accessibilityIdentifier(secondaryID)
                    .modifier(DockMorphBlur(isVisible: !isSecondary && !hideSecondaryNow, reduceMotion: reduceMotion))

                    Button {
                        SaveHaptics.tap()
                        onBeforeCollapse()
                        withAnimation(glassAnimation) {
                            mode.dismiss()
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: secondaryIcon)
                                .font(.system(size: 16, weight: .bold))
                            Text(secondaryExpandedTitle)
                                .font(.subheadline.weight(.bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 14)
                        .frame(width: standardWideWidth, height: 52)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback(prominent: true)
                    .accessibilityIdentifier(secondaryExpandedID)
                    .modifier(DockMorphBlur(isVisible: isSecondary, reduceMotion: reduceMotion))
                }
                .frame(width: secondaryWidth, height: 52)
                .opacity(hideSecondaryNow ? 0 : 1)
                .allowsHitTesting(!hideSecondaryNow)
                .accessibilityHidden(hideSecondaryNow)
                .clipShape(Capsule())
                .modifier(MoseyLiquidGlassSurface(shape: Capsule()))
                .modifier(DockMorphID(id: "dock.secondary", namespace: dockMorphNS))
            }
            .frame(width: totalWidth, height: 52, alignment: .leading)
        }
    }
}

/// `rit3zh/expandable-bottom-tabs` MorphBlur crossfade inside each persistent capsule:
/// outgoing content blurs (0 -> 14pt) and contracts (1.0 -> 0.65) while incoming content un-blurs into focus.
private struct DockMorphBlur: ViewModifier {
    let isVisible: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .scaleEffect(isVisible || reduceMotion ? 1.0 : 0.65)
            .blur(radius: isVisible || reduceMotion ? 0 : 14)
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
    }
}

private struct DockMorphID: ViewModifier {
    let id: String
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffectID(id, in: namespace)
        } else {
            content
        }
    }
}

private struct UpwardGlassMorphModifier: ViewModifier {
    let scale: CGFloat
    let yOffset: CGFloat
    let blurRadius: CGFloat
    let opacityValue: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale, anchor: .bottom)
            .offset(y: yOffset)
            .blur(radius: blurRadius)
            .opacity(opacityValue)
    }
}

/// Reusable floating Liquid Glass container anchored directly above the bottom navbar (growing UPWARD).
@MainActor
struct LiveUpwardGlassSheet<Content: View>: View {
    let identifier: String
    @ViewBuilder let content: () -> Content

    static var openSpring: Animation {
        .interpolatingSpring(mass: 0.6, stiffness: 140, damping: 15)
    }

    static var closeSpring: Animation {
        .interpolatingSpring(mass: 0.6, stiffness: 150, damping: 22)
    }

    static func upwardTransition(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion {
            return .opacity.animation(.easeInOut(duration: 0.2))
        }
        return .asymmetric(
            insertion: .modifier(
                active: UpwardGlassMorphModifier(scale: 0.92, yOffset: 16, blurRadius: 8, opacityValue: 0),
                identity: UpwardGlassMorphModifier(scale: 1.0, yOffset: 0, blurRadius: 0, opacityValue: 1)
            ).animation(openSpring),
            removal: .modifier(
                active: UpwardGlassMorphModifier(scale: 0.92, yOffset: 16, blurRadius: 8, opacityValue: 0),
                identity: UpwardGlassMorphModifier(scale: 1.0, yOffset: 0, blurRadius: 0, opacityValue: 1)
            ).animation(closeSpring)
        )
    }

    var body: some View {
        content()
            .padding(14)
            .modifier(MoseyLiquidGlassSurface(shape: RoundedRectangle(cornerRadius: 24, style: .continuous)))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
    }
}

/// Convenience wrapper for Tab 1 (`紀錄`) bottom-navbar Expandable Liquid Glass dock,
/// delegating directly to `LiveExpandableBottomDock`.
@MainActor
struct LiveMoseyExpandableBottomDock<CollapsedTabs: View>: View {
    @Binding var glassMode: LiveMoseyGlassBarMode
    let unlockedCityCount: Int
    let activeBadge: LiveCityBadge?
    let onClearQuickError: () -> Void
    @ViewBuilder let collapsedTabs: () -> CollapsedTabs

    @Environment(\.appLanguageSettings) private var language

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    var body: some View {
        let dockBinding = Binding<LiveDockExpandMode>(
            get: { glassMode.dockMode },
            set: { glassMode = LiveMoseyGlassBarMode(dockMode: $0) }
        )
        LiveExpandableBottomDock(
            mode: dockBinding,
            collapsedTabIcon: "book.closed.fill",
            primaryIcon: "medal.fill",
            primaryLabel: copy("City Passport", "城市護照"),
            primaryExpandedTitle: copy("City Passport", "城市護照"),
            primaryExpandedSubtitle: "· \(unlockedCityCount) " + copy(unlockedCityCount == 1 ? "city" : "cities", "個城市"),
            primaryHasIndicator: activeBadge != nil,
            primaryID: "live.mosey.dock.passport",
            primaryExpandedID: "live.mosey.dock.passport.expanded",
            secondaryIcon: "pencil",
            secondaryLabel: copy("Quick check in today", "快速今天打卡"),
            secondaryExpandedTitle: copy("Quick check-in today", "快速打卡今天"),
            secondaryHasIndicator: false,
            secondaryID: "live.mosey.dock.quickCheckIn",
            secondaryExpandedID: "live.mosey.dock.quickCheckIn.expanded",
            dockID: "live.mosey.dock",
            onBeforeToggle: onClearQuickError,
            collapsedTabs: collapsedTabs
        )
    }
}

/// Floating Liquid Glass panel anchored directly ABOVE the bottom navbar (growing UPWARD)
/// for Mode 1 (City Passport) and Mode 2 (Quick Check-In Menu).
@MainActor
struct LiveMoseyUpwardGlassSheet: View {
    let mode: LiveMoseyGlassBarMode
    let badges: [LiveCityBadge]
    let activeBadge: LiveCityBadge?
    let quickWantToGo: [Place]
    let quickCheckingInPlaceID: UUID?
    let quickCheckInError: String?
    let onSelectCity: (String?) -> Void
    let onViewAllBadges: () -> Void
    let onQuickCheckIn: (Place) -> Void
    let onOpenFullCheckInSheet: () -> Void

    @Environment(\.appLanguageSettings) private var language

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    var body: some View {
        switch mode {
        case .collapsed:
            EmptyView()
        case .cityPassport:
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Label(copy("City Passport", "城市護照"), systemImage: "medal.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(EditsPalette.ink)
                    Spacer(minLength: 4)
                    if activeBadge != nil {
                        Button {
                            onSelectCity(nil)
                        } label: {
                            Text(copy("All footprints", "全部足跡"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(EditsPalette.ink)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(EditsPalette.card, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("live.mosey.glass.resetCity")
                    }
                    Button(action: onViewAllBadges) {
                        HStack(spacing: 3) {
                            Text(copy("View all badges", "查看全部徽章"))
                                .font(.caption.weight(.semibold))
                            Image(systemName: "arrow.right")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(EditsPalette.ink)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("live.mosey.glass.viewAllBadges")
                }

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                    spacing: 10
                ) {
                    ForEach(badges) { badge in
                        compactCityTile(badge: badge, isSelected: activeBadge?.id == badge.id)
                    }
                }
            }
            .padding(14)
            .modifier(MoseyLiquidGlassSurface(shape: RoundedRectangle(cornerRadius: 24, style: .continuous)))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("live.mosey.glass.cityPassport")

        case .quickCheckIn:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(copy("Quick check-in today", "快速打卡今天"), systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(EditsPalette.ink)
                    Spacer(minLength: 4)
                    Text(copy("1-tap", "一鍵打卡"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(EditsPalette.muted)
                }

                if let quickCheckInError {
                    Label(quickCheckInError, systemImage: "exclamationmark.circle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(hex: "D93025"))
                }

                if quickWantToGo.isEmpty {
                    Text(copy("No saved want-to-go spots yet. Search or capture a place to log today.",
                              "目前沒有想去清單的地點，點下方搜尋或新增一間馬上打卡。"))
                        .font(.caption)
                        .foregroundStyle(EditsPalette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 6) {
                        ForEach(quickWantToGo) { place in
                            let isBusy = quickCheckingInPlaceID == place.id
                            Button {
                                onQuickCheckIn(place)
                            } label: {
                                HStack(spacing: 10) {
                                    LiveSavedPlaceCover(place: place)
                                        .frame(width: 36, height: 36)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(place.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(EditsPalette.ink)
                                            .lineLimit(1)
                                        Text(place.address)
                                            .font(.caption2)
                                            .foregroundStyle(EditsPalette.muted)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 6)
                                    if isBusy {
                                        ProgressView().controlSize(.small).tint(EditsPalette.ink)
                                    } else {
                                        Text(copy("Check in", "打卡"))
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.white)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(EditsPalette.ink, in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(minHeight: 48)
                                .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback()
                            .disabled(quickCheckingInPlaceID != nil)
                            .accessibilityIdentifier("live.mosey.glass.quickRow.\(place.id.uuidString)")
                        }
                    }
                }

                Divider().overlay(EditsPalette.hairline)

                Button(action: onOpenFullCheckInSheet) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption.weight(.bold))
                        Text(copy("Search more places…", "搜尋更多地點…"))
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(EditsPalette.muted)
                    }
                    .foregroundStyle(EditsPalette.ink)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("live.mosey.glass.searchMore")
            }
            .padding(14)
            .modifier(MoseyLiquidGlassSurface(shape: RoundedRectangle(cornerRadius: 24, style: .continuous)))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("live.mosey.glass.quickCheckIn")
        }
    }

    @ViewBuilder
    private func compactCityTile(badge: LiveCityBadge, isSelected: Bool) -> some View {
        if badge.isUnlocked {
            Button {
                SaveHaptics.tap()
                onSelectCity(isSelected ? nil : badge.id)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(badge.code)
                            .font(.system(size: 16, weight: .black, design: .rounded))
                            .tracking(0.8)
                        Spacer(minLength: 4)
                        Text("\(badge.visitedCount)")
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                isSelected ? Color.white.opacity(0.22) : EditsPalette.card,
                                in: Capsule()
                            )
                    }
                    Text("\(badge.displayName(language: language.language)) · \(badge.tier.title(language: language.language))")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(isSelected ? Color.white.opacity(0.24) : EditsPalette.card)
                            Capsule()
                                .fill(isSelected ? Color.white : EditsPalette.ink)
                                .frame(width: max(6, geo.size.width * badge.progress))
                        }
                    }
                    .frame(height: 4)
                }
                .foregroundStyle(isSelected ? Color.white : EditsPalette.ink)
                .padding(11)
                .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                .background(isSelected ? EditsPalette.ink : Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(isSelected ? EditsPalette.ink : EditsPalette.ink.opacity(0.72), lineWidth: 1.1)
                )
            }
            .buttonStyle(.plain)
            .savvyPressFeedback(prominent: isSelected)
            .accessibilityIdentifier("live.mosey.glass.city.\(badge.id)")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(badge.code)
                        .font(.system(size: 16, weight: .black, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(EditsPalette.muted.opacity(0.65))
                    Spacer(minLength: 4)
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(EditsPalette.muted)
                }
                Text(badge.displayName(language: language.language))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(EditsPalette.muted)
                Text(copy("Visit 1 to unlock", "去過 1 間即解鎖"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(EditsPalette.muted.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
            .background(Color(hex: "F5F5F7").opacity(0.88), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        EditsPalette.ink.opacity(0.18),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
            )
            .accessibilityIdentifier("live.mosey.glass.city.locked.\(badge.id)")
        }
    }
}
#endif
