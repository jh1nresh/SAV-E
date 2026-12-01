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

    private var visitedPlaces: [Place] {
        places.filter { $0.status == .visited }.sorted { $0.createdAt < $1.createdAt }
    }

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    private func dateLabel(for date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return copy("Today", "今天")
        }
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        return fmt.string(from: date)
    }

    // Place.createdAt records saving, not a visit. Keep that provenance explicit.
    private var walkDateRangeLabel: String {
        "\(visitedPlaces.count) " + copy("footprints · ordered by save date", "個足跡・依收藏日期排列")
    }

    var body: some View {
        let memories = visitedPlaces
        let activePlace = memories.first(where: { $0.id == activePlaceID }) ?? memories.first
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(copy("Your\nwalk", "你的\n散步"))
                        .font(.system(size: 32, weight: .black, design: .rounded))
                        .lineSpacing(-2)
                        .foregroundStyle(SaveBrandUI.ink)
                    Text(walkDateRangeLabel)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(SaveBrandUI.muted)
                }
                Spacer()
                // Mosey signature red-bordered sneaker/footprint stamp badge
                Button {
                    if let first = visitedPlaces.first {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.65)) {
                            activePlaceID = first.id
                        }
                    }
                } label: {
                    Image(systemName: "shoeprints.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(SaveBrandUI.ink)
                        .frame(width: 66, height: 50)
                        .background(Color(red: 0.96, green: 0.93, blue: 0.89), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color(red: 0.84, green: 0.22, blue: 0.18), lineWidth: 5)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(SaveBrandUI.ink, lineWidth: 2)
                        )
                }
                .savvyPressFeedback()
            }

            if memories.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "figure.walk")
                        .font(.title2)
                        .foregroundStyle(SaveBrandUI.brand)
                    Text(copy("Your footprints start here", "從第一個腳印開始"))
                        .font(.headline)
                        .foregroundStyle(SaveBrandUI.ink)
                    Text(copy("Mark a saved place as visited to pin it along your walk.", "把收藏地點標記為去過，就會沿著散步路線留下紀錄。"))
                        .font(.subheadline)
                        .foregroundStyle(SaveBrandUI.muted)
                    Button(action: onCapture) {
                        Text(copy("Add a place", "新增地點"))
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(SaveBrandUI.actionInk)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(SaveBrandUI.action, in: Capsule())
                    }
                    .savvyPressFeedback(prominent: true)
                    .padding(.top, 4)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SaveBrandUI.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(SaveBrandUI.ink.opacity(0.14), lineWidth: 1.8))
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .center, spacing: 10) {
                        ForEach(Array(memories.enumerated()), id: \.element.id) { idx, place in
                            moseyCard(place, index: idx)
                            if idx < memories.count - 1 {
                                moseyStickerAccent(index: idx)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 16)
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
                    // Solid black ground line + dashed ruler ticks underneath
                    VStack(spacing: 6) {
                        Rectangle()
                            .fill(SaveBrandUI.ink)
                            .frame(height: 2)
                        Path { p in
                            for x in stride(from: CGFloat(12), to: geo.size.width - 12, by: 26) {
                                p.move(to: CGPoint(x: x, y: 0))
                                p.addLine(to: CGPoint(x: x + 10, y: 0))
                            }
                        }
                        .stroke(SaveBrandUI.muted.opacity(0.45), style: StrokeStyle(lineWidth: 2, lineCap: .round))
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
                                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                            .lineLimit(1)
                                        Text("→")
                                            .font(.system(size: 12, weight: .bold))
                                    }
                                    .foregroundStyle(SaveBrandUI.ink)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(SaveBrandUI.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(SaveBrandUI.ink, lineWidth: 2)
                                    )
                                    MoseyBubbleTail()
                                        .fill(SaveBrandUI.surface)
                                        .overlay(MoseyBubbleTail().stroke(SaveBrandUI.ink, lineWidth: 2))
                                        .frame(width: 14, height: 8)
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
        let yOffset: CGFloat = index % 2 == 0 ? -44 : 38
        let symbols = ["sparkle", "star.fill", "heart.fill", "leaf.fill"]
        let colors: [Color] = [
            Color(red: 0.94, green: 0.77, blue: 0.34), // gold
            Color(red: 0.22, green: 0.42, blue: 0.84), // cobalt
            Color(red: 0.84, green: 0.22, blue: 0.18), // red
            SaveBrandUI.brand
        ]
        let tint = colors[index % colors.count]
        let sym = symbols[index % symbols.count]

        Image(systemName: sym)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(isCircle ? SaveBrandUI.ink : SaveBrandUI.surface)
            .frame(width: 24, height: 24)
            .background(
                Group {
                    if isCircle {
                        Circle().fill(tint)
                    } else {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tint)
                    }
                }
            )
            .overlay(
                Group {
                    if isCircle {
                        Circle().stroke(SaveBrandUI.ink, lineWidth: 1.6)
                    } else {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(SaveBrandUI.ink, lineWidth: 1.6)
                    }
                }
            )
            .rotationEffect(.degrees(isCircle ? -8 : 12))
            .offset(y: yOffset)
    }

    private func moseyCard(_ place: Place, index: Int) -> some View {
        let isActive = activePlaceID == place.id
        let yOffset: CGFloat = index % 2 == 0 ? -10 : 12
        let tilt: Double = isActive ? (index % 2 == 0 ? -2.2 : 2.2) : (index % 2 == 0 ? 1.0 : -1.0)
        let cardWidth: CGFloat = dynamicTypeSize.isAccessibilitySize ? 280 : 170

        return Button {
            activePlaceID = place.id
            onOpen(place)
        } label: {
            VStack(alignment: .center, spacing: 7) {
                ZStack(alignment: .topTrailing) {
                    LiveSavedPlaceCover(place: place)
                        .frame(width: cardWidth - 22, height: dynamicTypeSize.isAccessibilitySize ? 110 : 158)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(8)
                        .background(SaveBrandUI.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(isActive ? SaveBrandUI.brand : SaveBrandUI.ink.opacity(0.2), lineWidth: 2))

                }

                Text(copy("Saved ", "收藏於 ") + dateLabel(for: place.createdAt))
                    .accessibilityIdentifier("live.mosey.savedDate.\(place.id.uuidString)")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(SaveBrandUI.ink)
                Text(place.name)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(SaveBrandUI.ink)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("live.mosey.name.\(place.id.uuidString)")
            }
            .frame(width: cardWidth)
            .rotationEffect(.degrees(tilt))
            .offset(y: yOffset)
        }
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
