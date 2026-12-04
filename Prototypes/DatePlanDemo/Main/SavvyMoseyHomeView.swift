#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import SwiftUI

@MainActor
struct SavvyMoseyHomeView: View {
    let places: [Place]
    let isActive: Bool
    let onOpen: (Place) -> Void
    let onCapture: () -> Void

    @Environment(\.appLanguageSettings) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var activePlaceID: UUID?
    @State private var viewportWidth: CGFloat = 0
    @State private var lastScrollOffset: CGFloat?
    @State private var isWalking = false
    @State private var walkingLeft = false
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
        let memories = Self.orderedVisitedPlaces(from: places)
        let activePlace = memories.first(where: { $0.id == activePlaceID }) ?? memories.first
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(copy("Your\nwalk", "你的\n散步"))
                        .font(.system(size: 30, weight: .bold))
                        .tracking(-0.4)
                        .lineSpacing(-1)
                        .foregroundStyle(EditsPalette.ink)
                    Text(walkDateRangeLabel(count: memories.count))
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(EditsPalette.muted)
                }
                Spacer()
                Button {
                    if let first = memories.first {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.65)) {
                            activePlaceID = first.id
                        }
                    }
                } label: {
                    Image(systemName: "shoeprints.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(EditsPalette.ink)
                        .frame(width: 56, height: 44)
                        .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(EditsPalette.hairline, lineWidth: 1)
                        )
                }
                .savvyPressFeedback()
            }

            if memories.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "figure.walk")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(EditsPalette.ink)
                    Text(copy("Your footprints start here", "從第一個腳印開始"))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(EditsPalette.ink)
                    Text(copy("Mark a saved place as visited to pin it along your walk.", "把收藏地點標記為去過，就會沿著散步路線留下紀錄。"))
                        .font(.subheadline)
                        .foregroundStyle(EditsPalette.muted)
                    Button(action: onCapture) {
                        Text(copy("Add a place", "新增地點"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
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
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .center, spacing: 12) {
                        ForEach(Array(memories.enumerated()), id: \.element.id) { idx, place in
                            moseyCard(place, index: idx)
                            if idx < memories.count - 1 {
                                moseyStickerAccent(index: idx)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 14)
                    .onGeometryChange(for: MoseyScrollSample.self) { geometry in
                        MoseyScrollSample(offset: -geometry.frame(in: .named("mosey.scroll")).minX,
                                          travel: geometry.size.width - viewportWidth)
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
                Spacer(minLength: 0)
            }

            // Keep the frame clock inside the walker, outside the collection/date work.
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    // Solid ink ground line + dashed ruler ticks underneath
                    VStack(spacing: 6) {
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

                    VStack(alignment: .center, spacing: 4) {
                        if !isWalking || reduceMotion, let active = activePlace {
                            Button {
                                onOpen(active)
                            } label: {
                                VStack(spacing: 0) {
                                    HStack(spacing: 5) {
                                        Text(active.name)
                                            .font(.system(size: 13, weight: .semibold))
                                            .lineLimit(1)
                                        Text("→")
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(EditsPalette.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    MoseyBubbleTail()
                                        .fill(EditsPalette.ink)
                                        .frame(width: 12, height: 7)
                                }
                            }
                            .savvyPressFeedback()
                            .accessibilityIdentifier("live.mosey.caption")
                            .transition(reduceMotion ? .identity : .opacity)
                        }

                        MoseyWalker(isWalking: isWalking, walkingLeft: walkingLeft,
                                    isActive: isActive, reduceMotion: reduceMotion)
                            .frame(width: 112, height: 146)
                    }
                    .frame(maxWidth: .infinity, alignment: .bottom)
                    .offset(y: -8)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            }
            .frame(height: 190)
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

    private func stopWalking() {
        settleTask?.cancel()
        settleTask = nil
        isWalking = false
    }

    @ViewBuilder
    private func moseyStickerAccent(index: Int) -> some View {
        let isCircle = index % 2 == 0
        let yOffset: CGFloat = index % 2 == 0 ? -40 : 34
        let symbols = ["sparkle", "mappin", "heart.fill", "leaf.fill"]
        let sym = symbols[index % symbols.count]

        Image(systemName: sym)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(EditsPalette.ink)
            .frame(width: 24, height: 24)
            .background(
                Group {
                    if isCircle {
                        Circle().fill(EditsPalette.activePill)
                    } else {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(EditsPalette.activePill)
                    }
                }
            )
            .overlay(
                Group {
                    if isCircle {
                        Circle().stroke(EditsPalette.hairline, lineWidth: 1)
                    } else {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 1)
                    }
                }
            )
            .offset(y: yOffset)
    }

    private func moseyCard(_ place: Place, index: Int) -> some View {
        let isActive = activePlaceID == place.id
        let yOffset: CGFloat = index % 2 == 0 ? -6 : 8
        let cardWidth: CGFloat = dynamicTypeSize.isAccessibilitySize ? 280 : 172

        return Button {
            activePlaceID = place.id
            onOpen(place)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                LiveSavedPlaceCover(place: place)
                    .frame(width: cardWidth - 16, height: dynamicTypeSize.isAccessibilitySize ? 120 : 168)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(EditsPalette.ink)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("live.mosey.name.\(place.id.uuidString)")
                    Text(copy("Saved ", "收藏於 ") + dateLabel(for: place.createdAt))
                        .accessibilityIdentifier("live.mosey.savedDate.\(place.id.uuidString)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(EditsPalette.muted)
                }
                .padding(.horizontal, 2)
            }
            .padding(8)
            .frame(width: cardWidth, alignment: .leading)
            .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isActive ? EditsPalette.ink : EditsPalette.hairline, lineWidth: isActive ? 1.5 : 0.75)
            )
            .offset(y: yOffset)
        }
        .buttonStyle(.plain)
        .savvyPressFeedback(prominent: isActive)
        .accessibilityIdentifier("live.mosey.card.\(place.id.uuidString)")
        .accessibilityHint(copy("Open place details", "開啟地點詳細資訊"))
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
