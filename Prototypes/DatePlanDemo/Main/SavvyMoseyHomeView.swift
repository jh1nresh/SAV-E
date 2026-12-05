#if SAVVY_MAIN_APP
import SwiftUI

/// City passport stamp summary derived purely from confirmed visited places.
struct LiveMemoryPassportStamp: Identifiable, Equatable {
    let city: LiveCityFilter
    let visitedCount: Int
    var id: String { city.rawValue }
}

/// Top-level segment for the Memory (`紀錄`) tab: photo timeline vs collectible city passport badges.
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

@MainActor
struct SavvyMoseyHomeView: View {
    let places: [Place]
    let isActive: Bool
    let onOpen: (Place) -> Void
    let onCapture: () -> Void
    private let initialSegment: LiveMemorySegment

    @Environment(\.appLanguageSettings) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedSegment: LiveMemorySegment
    @State private var selectedBadgeID: String?
    @State private var activePlaceID: UUID?
    @State private var isWalking = false
    @State private var walkingLeft = false
    @State private var lastScrollOffset: CGFloat?
    @State private var settleTask: Task<Void, Never>?

    init(
        places: [Place],
        isActive: Bool,
        onOpen: @escaping (Place) -> Void,
        onCapture: @escaping () -> Void,
        initialSegment: LiveMemorySegment = .timeline
    ) {
        self.places = places
        self.isActive = isActive
        self.onOpen = onOpen
        self.onCapture = onCapture
        self.initialSegment = initialSegment
        self._selectedSegment = State(initialValue: initialSegment)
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
        fmt.dateFormat = "MMM d"
        return fmt
    }()

    static func orderedVisitedPlaces(from places: [Place]) -> [Place] {
        places
            .filter { $0.status == .visited }
            .sorted {
                if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                return $0.id.uuidString < $1.id.uuidString
            }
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

    static func filterVisitedPlaces(_ visitedPlaces: [Place], by badgeID: String?) -> [Place] {
        guard let badgeID else { return visitedPlaces }
        return visitedPlaces.filter { detectBadgeCityID(for: $0) == badgeID }
    }

    static func formattedMonthDay(for date: Date) -> String {
        monthDayFormatter.string(from: date)
    }

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    private func dateLabel(for date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return copy("Today", "今天")
        }
        return Self.formattedMonthDay(for: date)
    }

    // Place.createdAt records saving, not a visit. Keep that provenance explicit.
    private func walkDateRangeLabel(count: Int) -> String {
        "\(count) " + copy("footprints · ordered by save date", "個足跡・依收藏日期排列")
    }

    var body: some View {
        let allMemories = Self.orderedVisitedPlaces(from: places)
        let badges = Self.cityBadges(from: allMemories)
        let unlockedBadgeCount = badges.filter(\.isUnlocked).count
        let activeBadge = badges.first(where: { $0.id == selectedBadgeID && $0.isUnlocked })
        let memories = Self.filterVisitedPlaces(allMemories, by: activeBadge?.id)
        let timelineMemories = Array(memories.reversed())
        let activePlace = memories.first(where: { $0.id == activePlaceID }) ?? timelineMemories.first

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(copy("Your\nwalk", "你的\n散步"))
                        .font(.system(size: 28, weight: .bold))
                        .tracking(-0.4)
                        .lineSpacing(-1)
                        .foregroundStyle(EditsPalette.ink)
                    Text(walkDateRangeLabel(count: allMemories.count))
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(EditsPalette.muted)
                }
                Spacer()
                Button {
                    if selectedSegment == .badges {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                            selectedSegment = .timeline
                        }
                    } else if let first = timelineMemories.first {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.65)) {
                            activePlaceID = first.id
                        }
                    }
                } label: {
                    Image(systemName: "shoeprints.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(EditsPalette.ink)
                        .frame(width: 52, height: 44)
                        .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(EditsPalette.hairline, lineWidth: 1)
                        )
                }
                .savvyPressFeedback()
            }

            segmentControl(unlockedCount: unlockedBadgeCount)

            if selectedSegment == .badges {
                cityBadgesGrid(badges)
            } else {
                if let activeBadge {
                    activeCityFilterBar(badge: activeBadge)
                }

                if allMemories.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "figure.walk")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(EditsPalette.ink)
                        Text(copy("Your footprints start here", "從第一個腳印開始"))
                            .font(.headline.weight(.bold))
                            .foregroundStyle(EditsPalette.ink)
                        Text(copy("Mark a saved place as visited to collect city passport badges along your walk.",
                                  "把收藏地點標記為去過，就會解鎖城市護照徽章並留下照片時間軸。"))
                            .font(.subheadline)
                            .foregroundStyle(EditsPalette.muted)
                        Button(action: onCapture) {
                            Text(copy("Add a place", "新增地點"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 18)
                                .frame(minHeight: 44)
                                .background(EditsPalette.ink, in: Capsule())
                        }
                        .savvyPressFeedback(prominent: true)
                        .padding(.top, 4)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))
                    Spacer()
                } else {
                    let columns = dynamicTypeSize.isAccessibilitySize
                        ? [GridItem(.flexible())]
                        : [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(timelineMemories) { place in
                                passportPhotoCard(place)
                            }
                        }
                        .padding(.top, 4)
                        .padding(.bottom, 12)
                        .onGeometryChange(for: CGFloat.self) { geometry in
                            -geometry.frame(in: .named("mosey.scroll")).minY
                        } action: { offset in
                            guard isActive else { return }
                            defer { lastScrollOffset = offset }
                            guard let previous = lastScrollOffset, abs(offset - previous) > 1.5 else { return }
                            walkingLeft = offset < previous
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
                }

                // Keep the frame clock inside the walker, outside the collection/date work.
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
                            if !isWalking || reduceMotion, let active = activePlace {
                                Button {
                                    onOpen(active)
                                } label: {
                                    VStack(spacing: 0) {
                                        HStack(spacing: 5) {
                                            Text(active.name)
                                                .font(.system(size: 12, weight: .semibold))
                                                .lineLimit(1)
                                            Text("→")
                                                .font(.system(size: 11, weight: .semibold))
                                        }
                                        .foregroundStyle(Color.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(EditsPalette.ink, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                        MoseyBubbleTail()
                                            .fill(EditsPalette.ink)
                                            .frame(width: 10, height: 6)
                                    }
                                }
                                .savvyPressFeedback()
                                .accessibilityIdentifier("live.mosey.caption")
                                .transition(reduceMotion ? .identity : .opacity)
                            }

                            MoseyWalker(isWalking: isWalking, walkingLeft: walkingLeft,
                                        isActive: isActive, reduceMotion: reduceMotion)
                                .frame(width: 86, height: 110)
                        }
                        .frame(maxWidth: .infinity, alignment: .bottom)
                        .offset(y: -6)
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                }
                .frame(height: 146)
            }
        }
        .background(EditsPalette.canvas)
        .foregroundStyle(EditsPalette.ink)
        .preferredColorScheme(.light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.mosey")
        .onChange(of: isActive) { _, active in
            if !active { stopWalking(); lastScrollOffset = nil }
        }
        .onDisappear { stopWalking() }
    }

    private func segmentControl(unlockedCount: Int) -> some View {
        HStack(spacing: 4) {
            segmentButton(
                segment: .timeline,
                title: copy("Timeline", "時間軸"),
                badgeCount: nil,
                id: "live.mosey.segment.timeline"
            )
            segmentButton(
                segment: .badges,
                title: copy("City Badges", "城市徽章"),
                badgeCount: unlockedCount > 0 ? unlockedCount : nil,
                id: "live.mosey.segment.badges"
            )
        }
        .padding(4)
        .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(EditsPalette.hairline, lineWidth: 0.75)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.mosey.segment")
    }

    private func segmentButton(
        segment: LiveMemorySegment,
        title: String,
        badgeCount: Int?,
        id: String
    ) -> some View {
        let isSelected = selectedSegment == segment
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                selectedSegment = segment
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let badgeCount {
                    Text("\(badgeCount)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isSelected ? Color.white.opacity(0.22) : EditsPalette.activePill,
                            in: Capsule()
                        )
                }
            }
            .foregroundStyle(isSelected ? Color.white : EditsPalette.ink)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(isSelected ? EditsPalette.ink : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback(prominent: isSelected)
        .accessibilityIdentifier(id)
    }

    private func activeCityFilterBar(badge: LiveCityBadge) -> some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                    selectedBadgeID = nil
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
                .frame(minHeight: 36)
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
                    selectedBadgeID = badge.id
                    selectedSegment = .timeline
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
            .accessibilityHint(copy("Filter timeline by \(badge.englishName)", "於時間軸篩選\(badge.traditionalChineseName)足跡"))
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

    private func passportPhotoCard(_ place: Place) -> some View {
        let isActive = activePlaceID == place.id
        let cityLabel = LiveCityFilter.detect(
            address: place.address,
            coordinate: place.hasValidCoordinate ? place.coordinate : nil
        )?.displayName(language: language.language)

        return Button {
            activePlaceID = place.id
            onOpen(place)
        } label: {
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay {
                    LiveSavedPlaceCover(place: place)
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.16), .black.opacity(0.72)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                }
                .overlay(alignment: .topLeading) {
                    Text(copy("Saved ", "收藏於 ") + dateLabel(for: place.createdAt))
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.56), in: Capsule())
                        .padding(8)
                        .accessibilityIdentifier("live.mosey.savedDate.\(place.id.uuidString)")
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let cityLabel {
                            Text(cityLabel)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.84))
                        }
                        Text(place.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                            .multilineTextAlignment(.leading)
                            .accessibilityIdentifier("live.mosey.name.\(place.id.uuidString)")
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(isActive ? EditsPalette.ink : EditsPalette.hairline, lineWidth: isActive ? 2 : 0.75)
                )
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .savvyPressFeedback(prominent: isActive)
        .accessibilityIdentifier("live.mosey.card.\(place.id.uuidString)")
        .accessibilityHint(copy("Open place details", "開啟地點詳細資訊"))
    }

    private func stopWalking() {
        settleTask?.cancel()
        settleTask = nil
        isWalking = false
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
#endif
