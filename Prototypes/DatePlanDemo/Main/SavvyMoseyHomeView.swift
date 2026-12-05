#if SAVVY_MAIN_APP
import SwiftUI

/// City passport stamp summary derived purely from confirmed visited places.
struct LiveMemoryPassportStamp: Identifiable, Equatable {
    let city: LiveCityFilter
    let visitedCount: Int
    var id: String { city.rawValue }
}

@MainActor
struct SavvyMoseyHomeView: View {
    let places: [Place]
    let isActive: Bool
    let onOpen: (Place) -> Void
    let onCapture: () -> Void

    @Environment(\.appLanguageSettings) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedCity: LiveCityFilter = .all
    @State private var activePlaceID: UUID?
    @State private var isWalking = false
    @State private var walkingLeft = false
    @State private var lastScrollOffset: CGFloat?
    @State private var settleTask: Task<Void, Never>?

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
        let stamps = Self.passportStamps(from: allMemories)
        let memories = selectedCity == .all
            ? allMemories
            : allMemories.filter { selectedCity.matches(place: $0) }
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
                    if let first = timelineMemories.first {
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

            if !allMemories.isEmpty {
                passportStampStrip(totalCount: allMemories.count, stamps: stamps)
            }

            if allMemories.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "figure.walk")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(EditsPalette.ink)
                    Text(copy("Your footprints start here", "從第一個腳印開始"))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(EditsPalette.ink)
                    Text(copy("Mark a saved place as visited to collect city passport stamps along your walk.",
                              "把收藏地點標記為去過，就會集滿城市護照章並留下照片時間軸。"))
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

    private func passportStampStrip(totalCount: Int, stamps: [LiveMemoryPassportStamp]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                passportStampChip(
                    title: copy("All", "全部"),
                    count: totalCount,
                    symbol: "globe.asia.australia.fill",
                    isSelected: selectedCity == .all,
                    id: "live.mosey.stamp.all"
                ) {
                    selectedCity = .all
                }
                ForEach(stamps) { stamp in
                    passportStampChip(
                        title: stamp.city.displayName(language: language.language),
                        count: stamp.visitedCount,
                        symbol: "seal.fill",
                        isSelected: selectedCity == stamp.city,
                        id: "live.mosey.stamp.\(stamp.city.rawValue)"
                    ) {
                        selectedCity = (selectedCity == stamp.city) ? .all : stamp.city
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.mosey.passportStrip")
    }

    private func passportStampChip(
        title: String,
        count: Int,
        symbol: String,
        isSelected: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                action()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.caption.weight(.semibold))
                Text("\(count)")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        isSelected ? Color.white.opacity(0.22) : EditsPalette.activePill,
                        in: Capsule()
                    )
            }
            .foregroundStyle(isSelected ? Color.white : EditsPalette.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(isSelected ? EditsPalette.ink : EditsPalette.card, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        isSelected ? EditsPalette.ink : EditsPalette.ink.opacity(0.14),
                        style: StrokeStyle(lineWidth: 1, dash: isSelected ? [] : [3, 2])
                    )
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback(prominent: isSelected)
        .accessibilityIdentifier(id)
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
                        .padding(.top, 4)
                    .padding(.bottom, 12)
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
