#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import SwiftUI

@MainActor
struct SavvyMoseyHomeView: View {
    let places: [Place]
    let onOpen: (Place) -> Void
    let onCapture: () -> Void

    @Environment(\.appLanguageSettings) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sketchedID: UUID?
    @State private var scrollProgress: CGFloat = 0
    @State private var lastScrollProgress: CGFloat = 0
    @State private var isWalking = false
    @State private var walkingLeft = false
    @State private var settleTask: Task<Void, Never>?

    private var visitedPlaces: [Place] {
        let visited = places.filter { $0.status == .visited }
        let base = visited.isEmpty ? Array(places.prefix(12)) : visited
        return base.sorted { $0.createdAt < $1.createdAt }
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

    private var walkDateRangeLabel: String {
        guard let first = visitedPlaces.first?.createdAt,
              let last = visitedPlaces.last?.createdAt else {
            return copy("Your walk", "你的散步")
        }
        let cal = Calendar.current
        if cal.isDate(first, inSameDayAs: last) {
            return "\(visitedPlaces.count) " + copy("footprints", "個足跡")
        }
        let monthFmt = DateFormatter()
        monthFmt.dateFormat = "MMM"
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "d"
        if cal.isDate(first, equalTo: last, toGranularity: .month) {
            return "\(monthFmt.string(from: first)) \(dayFmt.string(from: first)) to \(dayFmt.string(from: last))"
        }
        return "\(dateLabel(for: first)) to \(dateLabel(for: last))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.65)) {
                            sketchedID = first.id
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

            if visitedPlaces.isEmpty {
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
                        ForEach(Array(visitedPlaces.enumerated()), id: \.element.id) { idx, place in
                            moseyCard(place, index: idx)
                            if idx < visitedPlaces.count - 1 {
                                moseyStickerAccent(index: idx)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 16)
                    .background(GeometryReader { g in
                        let minX = g.frame(in: .named("mosey.scroll")).minX
                        let maxSpan = max(1, g.size.width - 320)
                        Color.clear.preference(key: MoseyScrollProgressKey.self, value: min(1, max(0, -minX / maxSpan)))
                    })
                }
                .coordinateSpace(name: "mosey.scroll")
                .onPreferenceChange(MoseyScrollProgressKey.self) { newProgress in
                    let delta = newProgress - lastScrollProgress
                    guard abs(delta) > 0.002 else { return }
                    walkingLeft = delta < 0
                    lastScrollProgress = newProgress
                    scrollProgress = newProgress

                    if !visitedPlaces.isEmpty {
                        let maxIdx = max(0, visitedPlaces.count - 1)
                        let activeIdx = min(maxIdx, max(0, Int(round(newProgress * CGFloat(maxIdx)))))
                        sketchedID = visitedPlaces[activeIdx].id
                    }

                    if !isWalking {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                            isWalking = true
                        }
                    }

                    settleTask?.cancel()
                    settleTask = Task { @MainActor in
                        try? await Task.sleep(for: .seconds(0.22))
                        guard !Task.isCancelled else { return }
                        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.72)) {
                            isWalking = false
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            // Bottom Mosey Ground Line + Comic Speech Bubble + Horizontally Centered Walking Character
            TimelineView(.animation(paused: !isWalking || reduceMotion)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let stepBob: CGFloat = (isWalking && !reduceMotion) ? (1 - cos(t * 14.0)) * 2.4 : 0
                let stepTilt: Double = (isWalking && !reduceMotion) ? sin(t * 7.0) * 3.0 : 0
                let activePlace = visitedPlaces.first(where: { $0.id == sketchedID }) ?? visitedPlaces.first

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
                            if !isWalking, let active = activePlace {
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
                                .transition(.scale(scale: 0.85, anchor: .bottom).combined(with: .opacity))
                            }

                            Image("GalleryGuide")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 62, height: 88)
                                .scaleEffect(x: walkingLeft ? -1 : 1, y: 1, anchor: .bottom)
                                .rotationEffect(.degrees(stepTilt), anchor: .bottom)
                                .offset(y: -stepBob)
                        }
                        .frame(maxWidth: .infinity, alignment: .bottom)
                        .offset(y: -8)
                    }
                }
                .frame(height: 132)
            }
        }
        .accessibilityIdentifier("live.mosey")
        .onDisappear {
            settleTask?.cancel()
            settleTask = nil
        }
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
        let isSketched = sketchedID == place.id
        let yOffset: CGFloat = index % 2 == 0 ? -10 : 12
        let tilt: Double = isSketched ? (index % 2 == 0 ? -2.2 : 2.2) : (index % 2 == 0 ? 1.0 : -1.0)
        let styleIdx = index % 3
        let brassGold = Color(red: 0.94, green: 0.77, blue: 0.34)
        let cobaltBlue = Color(red: 0.22, green: 0.42, blue: 0.84)
        let moseyRed = Color(red: 0.84, green: 0.22, blue: 0.18)

        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.66)) {
                sketchedID = place.id
            }
        } label: {
            VStack(alignment: .center, spacing: 7) {
                ZStack(alignment: .topTrailing) {
                    LiveSavedPlaceCover(place: place)
                        .frame(width: 148, height: 158)
                        .clipShape(RoundedRectangle(cornerRadius: styleIdx == 1 ? 4 : 8, style: .continuous))
                        .padding(8)
                        .background(
                            Group {
                                if styleIdx == 1 {
                                    MoseyScallopedStampShape()
                                        .fill(SaveBrandUI.surface)
                                } else {
                                    RoundedRectangle(cornerRadius: styleIdx == 2 ? 16 : 10, style: .continuous)
                                        .fill(SaveBrandUI.surface)
                                }
                            }
                        )
                        .overlay(
                            Group {
                                switch styleIdx {
                                case 0:
                                    // Gold-beaded frame
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(isSketched ? SaveBrandUI.brand : brassGold, lineWidth: 5.5)
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(
                                                SaveBrandUI.ink,
                                                style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: isSketched ? [6, 5] : [1, 7])
                                            )
                                    }
                                case 1:
                                    // Cobalt scalloped stamp frame
                                    ZStack {
                                        MoseyScallopedStampShape()
                                            .stroke(isSketched ? SaveBrandUI.brand : cobaltBlue, lineWidth: 4.5)
                                        MoseyScallopedStampShape()
                                            .stroke(SaveBrandUI.ink, lineWidth: 1.8)
                                    }
                                default:
                                    // Red rounded frame
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(isSketched ? SaveBrandUI.brand : moseyRed, lineWidth: 5.5)
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(
                                                SaveBrandUI.ink,
                                                style: isSketched
                                                    ? StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [6, 5])
                                                    : StrokeStyle(lineWidth: 2)
                                            )
                                    }
                                }
                            }
                        )

                    if isSketched {
                        Image(systemName: "pencil.tip.crop.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(SaveBrandUI.brand, SaveBrandUI.surface)
                            .offset(x: 6, y: -6)
                    }
                }

                Text(dateLabel(for: place.createdAt))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(SaveBrandUI.ink)
                Text(place.name)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(SaveBrandUI.ink)
                    .lineLimit(1)
            }
            .frame(width: 170)
            .rotationEffect(.degrees(tilt))
            .offset(y: yOffset)
        }
        .savvyPressFeedback(prominent: isSketched)
    }
}

nonisolated private struct MoseyScallopedStampShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = rect.insetBy(dx: 2, dy: 2)
        let tooth: CGFloat = 10
        let amp: CGFloat = 2.6

        p.move(to: CGPoint(x: r.minX, y: r.minY))
        // Top edge
        var x = r.minX
        while x < r.maxX {
            let next = min(r.maxX, x + tooth)
            let mid = (x + next) * 0.5
            p.addQuadCurve(to: CGPoint(x: next, y: r.minY), control: CGPoint(x: mid, y: r.minY - amp))
            x = next
        }
        // Right edge
        var y = r.minY
        while y < r.maxY {
            let next = min(r.maxY, y + tooth)
            let mid = (y + next) * 0.5
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: next), control: CGPoint(x: r.maxX + amp, y: mid))
            y = next
        }
        // Bottom edge
        x = r.maxX
        while x > r.minX {
            let next = max(r.minX, x - tooth)
            let mid = (x + next) * 0.5
            p.addQuadCurve(to: CGPoint(x: next, y: r.maxY), control: CGPoint(x: mid, y: r.maxY + amp))
            x = next
        }
        // Left edge
        y = r.maxY
        while y > r.minY {
            let next = max(r.minY, y - tooth)
            let mid = (y + next) * 0.5
            p.addQuadCurve(to: CGPoint(x: r.minX, y: next), control: CGPoint(x: r.minX - amp, y: mid))
            y = next
        }
        p.closeSubpath()
        return p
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

nonisolated private struct MoseyScrollProgressKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
#endif
