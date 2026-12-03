import SwiftUI

/// Presentation only: illuminating a frame never marks a place visited or saves it.
struct SavedGalleryItem: Identifiable, Equatable {
    let id: UUID
    let title: String
    let location: String
    let symbol: String
    let photoURL: URL?
    let aspectRatio: CGFloat
    let photoCredit: String?
    let photoSource: URL?
    var markedVisited = false
    var photoKindLabel: String? = nil
    var consensusBadge: String? = nil
}

struct SavedGalleryPalette {
    let canvas: Color
    let surface: Color
    let ink: Color
    let muted: Color
    let accent: Color
    let pink: Color
}

@MainActor
struct SavedGalleryWall<Photo: View>: View {
    let items: [SavedGalleryItem]
    let palette: SavedGalleryPalette
    let chinese: Bool
    @Binding var lightsOn: Bool
    let onOpen: (UUID) -> Void
    @ViewBuilder let photo: (SavedGalleryItem) -> Photo
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var revealed = Set<UUID>()
    @State private var spotlight: CGPoint?
    @State private var activeFrame: UUID?
    @GestureState private var cordDrag = CGSize.zero
    @State private var bounds: [UUID: CGRect] = [:]
    @State private var torchOrigin = CGPoint.zero
    @State private var wallViewport = CGRect.zero

    private var singleColumn: Bool { typeSize.isAccessibilitySize || voiceOver }
    private var spotlightTitle: String? {
        guard let spotlight else { return nil }
        return items.first { bounds[$0.id]?.contains(spotlight) == true }?.title
    }
    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.64) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                if !singleColumn && items.count > 4 {
                    let grouped = Dictionary(grouping: items) { item in
                        item.location.isEmpty ? (chinese ? "其他收藏" : "Saved") : item.location
                    }
                    let keys = grouped.keys.sorted()
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(keys, id: \.self) { groupKey in
                            let groupItems = grouped[groupKey] ?? []
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Text(groupKey)
                                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                                        .foregroundStyle(palette.ink)
                                    Text("\(groupItems.count)")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(palette.muted)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(palette.surface.opacity(0.85), in: Capsule())
                                }
                                .padding(.horizontal, 12)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(alignment: .top, spacing: 12) {
                                        ForEach(Array(groupItems.enumerated()), id: \.element.id) { idx, item in
                                            frame(item, index: idx)
                                                .frame(width: 118)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                } else {
                    HStack(alignment: .top, spacing: 22) {
                        ForEach(0..<(singleColumn ? 1 : 2), id: \.self) { column in
                            LazyVStack(spacing: 14) {
                                ForEach(Array(items.enumerated()).filter { singleColumn || $0.offset % 2 == column }, id: \.element.id) { index, item in
                                    frame(item, index: index)
                                }
                            }.frame(maxWidth: .infinity)
                            .padding(.top, column == 1 ? 18 : 0)
                        }
                    }
                    .padding(.horizontal, 12).padding(.trailing, singleColumn ? 0 : 30)
                    .padding(.top, 4).padding(.bottom, 12)
                }
            }
            .onGeometryChange(for: CGRect.self) { geometry in
                geometry.frame(in: .named("saved.gallery"))
            } action: { wallViewport = $0 }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .top) {
                LinearGradient(colors: [palette.canvas, palette.canvas.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16).allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [palette.canvas.opacity(0), palette.canvas], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16).allowsHitTesting(false)
            }

            HStack(alignment: .bottom, spacing: 8) {
                torchControl
                Text(spotlightTitle ?? (lightsOn
                    ? (chinese ? "你的私人收藏館" : "Your private collection")
                    : (chinese ? "點照片，照亮並打開地點" : "Tap a picture to light it and open the place")))
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(palette.ink.opacity(0.85), lineWidth: 1.8)
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(palette.pink)
                            .offset(x: 3, y: 3)
                    )
                    .padding(.bottom, 20)
                    .contentTransition(.opacity)
                Spacer(minLength: 0)
            }.padding(.top, 8).padding(.bottom, 4)

        }
        .background {
            UpstairsNightSkyBackdrop()
        }
        .environment(\.colorScheme, .dark)
        .coordinateSpace(name: "saved.gallery")
        .onPreferenceChange(GalleryFrameBounds.self) { bounds = $0 }
        .onPreferenceChange(GalleryTorchOrigin.self) { torchOrigin = $0 }
        .overlay { if !lightsOn, let spotlight, !reduceMotion { beam(to: spotlight).allowsHitTesting(false) } }
        .onChange(of: lightsOn) { _, _ in
            // Header switch and pull cord share one room state and reset behavior.
            revealed.removeAll()
            spotlight = nil
            activeFrame = nil
        }
        .onChange(of: items.map(\.id)) { _, ids in
            revealed.formIntersection(ids)
            bounds = bounds.filter { ids.contains($0.key) }
            spotlight = nil
            activeFrame = nil
        }
    }

    private func frame(_ item: SavedGalleryItem, index: Int) -> some View {
        let illuminated = lightsOn || item.markedVisited || activeFrame == item.id || revealed.contains(item.id)
        let ratio: CGFloat = index % 5 == 4 ? 1.35 : (index % 2 == 0 ? 0.76 : 0.84)
        let style = index % 3
        let tilt: Double = style == 2 ? (index % 2 == 0 ? -1.4 : 1.4) : 0
        return Button {
            if !lightsOn {
                // One tap aims the light and opens the place; no second tap or delay.
                activeFrame = item.id
                revealed.insert(item.id)
                if let rect = bounds[item.id] {
                    spotlight = CGPoint(x: rect.midX, y: rect.midY)
                }
            }
            onOpen(item.id)
        } label: {
            VStack(spacing: 4) {
                GalleryPictureLight(lit: illuminated || activeFrame == item.id, palette: palette)
                    .frame(width: 44, height: 14).accessibilityHidden(true)
                Color.clear.aspectRatio(ratio, contentMode: .fit)
                    .overlay {
                        if item.photoURL != nil {
                            photo(item)
                                .saturation(illuminated ? 1 : 0)
                                .brightness(!lightsOn && illuminated ? 0.08 : 0)
                                .opacity(illuminated ? 1 : 0.32)
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: item.symbol).font(.title3)
                                Text(chinese ? "尚無照片" : "No photo yet").font(.caption)
                            }.foregroundStyle(palette.muted)
                        }
                    }
                    .overlay(alignment: .top) {
                        if !lightsOn && illuminated {
                            LinearGradient(
                                colors: [Color(red: 1.0, green: 0.86, blue: 0.44).opacity(0.30), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .allowsHitTesting(false)
                        }
                    }
                    .clipShape(GalleryFrameShape(style: style))
                    .padding(10)
                    .background(palette.surface, in: GalleryFrameShape(style: style))
                    .overlay {
                        GalleryFrame(style: style, lit: illuminated, palette: palette)
                            .opacity(illuminated ? 1 : 0.35)
                            .allowsHitTesting(false)
                    }
                    .shadow(
                        color: !lightsOn && illuminated
                            ? Color(red: 1.0, green: 0.84, blue: 0.42).opacity(0.32)
                            : palette.ink.opacity(0.14),
                        radius: !lightsOn && illuminated ? 10 : 3,
                        x: 2, y: 3
                    )
                    .rotationEffect(.degrees(tilt))
                Text(item.title).font(.caption2.weight(.medium))
                    .foregroundStyle(palette.ink).lineLimit(singleColumn ? nil : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let badge = item.consensusBadge, !badge.isEmpty {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 8, weight: .bold))
                        Text(badge)
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color(red: 0.72, green: 0.96, blue: 0.80))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(red: 0.10, green: 0.28, blue: 0.20).opacity(0.92), in: Capsule())
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if singleColumn {
                    Text(item.location).font(.caption).foregroundStyle(palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let kind = item.photoKindLabel {
                    Text(kind).font(.caption2).foregroundStyle(palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: singleColumn ? 220 : .infinity)
            .background(GeometryReader { geometry in
                Color.clear.preference(key: GalleryFrameBounds.self,
                                       value: [item.id: geometry.frame(in: .named("saved.gallery"))])
            })
            .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: illuminated)
            .contentShape(Rectangle())
        }
        .buttonStyle(GalleryPressStyle(reduceMotion: reduceMotion))
        .accessibilityIdentifier("live.library.place.\(item.id.uuidString)")
        .accessibilityLabel([item.title, item.location, item.photoKindLabel,
                             item.markedVisited ? (chinese ? "標記去過" : "Marked visited") : nil]
            .compactMap { $0 }.joined(separator: chinese ? "，" : ", "))
        .accessibilityValue(illuminated ? "Illuminated" : "Dim")
        .accessibilityHint(lightsOn
            ? (chinese ? "開啟地點詳細資訊" : "Open place details")
            : (chinese ? "照亮並開啟地點詳細資訊" : "Illuminate and open place details"))
        .contextMenu {
            if let credit = item.photoCredit, let source = item.photoSource { Link(credit, destination: source) }
        }
    }

    private var bulbControl: some View {
        Button(action: toggleLights) {
            ZStack {
                Circle()
                    .fill(lightsOn ? palette.surface : Color(red: 1.0, green: 0.84, blue: 0.42))
                    .frame(width: 36, height: 36)
                    .overlay(Circle().stroke(palette.ink.opacity(0.85), lineWidth: 2))
                    .shadow(
                        color: lightsOn ? .clear : Color(red: 1.0, green: 0.84, blue: 0.42).opacity(0.55),
                        radius: 8
                    )
                Image(systemName: lightsOn ? "lightbulb" : "lightbulb.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(lightsOn ? palette.ink : Color(red: 0.14, green: 0.09, blue: 0.21))
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(GalleryPressStyle(reduceMotion: reduceMotion))
        .accessibilityLabel(chinese ? "拉燈開關" : "Gallery light switch")
        .accessibilityValue(lightsOn ? "On" : "Off")
        .accessibilityIdentifier("gallery.bulb")
    }

    // Own a stable hit area outside the button and measure movement in the gallery,
    // not in the handle that is itself moving under the finger.
    private var pullCordControl: some View {
        let warmBulb = Color(red: 1.0, green: 0.84, blue: 0.42)
        return ZStack(alignment: .top) {
            cord.allowsHitTesting(false)
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(palette.ink.opacity(0.75))
                    .frame(width: 7, height: 5)
                Image(systemName: "drop.fill")
                    .font(.system(size: 15))
                    .rotationEffect(.degrees(180))
                    .foregroundStyle(lightsOn ? palette.pink : warmBulb)
                    .shadow(color: (lightsOn ? palette.accent : warmBulb).opacity(lightsOn ? 0.25 : 0.75), radius: lightsOn ? 3 : 8)
            }
            .frame(width: 44, height: 44).contentShape(Rectangle())
            .offset(x: cordDrag.width, y: 90 + cordDrag.height)
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("saved.gallery"))
                .updating($cordDrag) { value, state, transaction in
                    transaction.animation = nil
                    state = CGSize(width: max(-35, min(20, value.translation.width)),
                                   height: max(0, min(90, value.translation.height)))
                }
                .onEnded { value in
                    if value.translation.height > 28 { toggleLights() }
                })
            .accessibilityHidden(true)
        }
        .frame(width: 44, height: 224, alignment: .top)
        .animation(spring, value: cordDrag == .zero)
    }
    private var cord: some View {
        GalleryCord(displacement: cordDrag)
        .stroke(palette.muted.opacity(0.65), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        .accessibilityHidden(true)
    }
    private var torchControl: some View {
        Image("GalleryGuide")
            .resizable().scaledToFit()
            .frame(width: 98, height: 146)
            .opacity(lightsOn || spotlight != nil ? 1 : 0.62)
            .background(GeometryReader { geometry in
                let rect = geometry.frame(in: .named("saved.gallery"))
                // The illustration's flashlight lens is 80% across and 16% down.
                Color.clear.preference(key: GalleryTorchOrigin.self,
                    value: CGPoint(x: rect.minX + rect.width * 0.80,
                                   y: rect.minY + rect.height * 0.16))
            })

            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("saved.gallery"))
                .onChanged { value in
                    guard !lightsOn else { return }
                    // Lazy stacks also report offscreen frame bounds. Only the visible
                    // wall can receive light; the guide/footer is not a hidden photo.
                    guard wallViewport.contains(value.location) else {
                        if let activeFrame { revealed.insert(activeFrame) }
                        activeFrame = nil
                        spotlight = nil
                        return
                    }
                    spotlight = value.location
                    let hit = items.first { bounds[$0.id]?.contains(value.location) == true }?.id
                    if activeFrame != hit {
                        if let activeFrame { revealed.insert(activeFrame) }
                        activeFrame = hit
                    }
                }
                .onEnded { _ in
                    withAnimation(spring) {
                        if let activeFrame { revealed.insert(activeFrame) }
                        activeFrame = nil
                        spotlight = nil
                    }
                })
            .accessibilityLabel(chinese ? "小女孩的手電筒" : "Gallery guide flashlight")
            .accessibilityHint(lightsOn
                ? (chinese ? "先用右上角開關關燈，再照亮收藏" : "Turn off the top-right light switch to explore")
                : (chinese ? "拖向照片照亮收藏；點兩下照亮下一個地方" : "Drag toward a photo, or double tap to illuminate the next place"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                guard !lightsOn else { return }
                if let next = items.first(where: { !revealed.contains($0.id) }) { revealed.insert(next.id) }
            }
            .accessibilityIdentifier("gallery.torch")
    }
    private func beam(to point: CGPoint) -> some View {
        GeometryReader { _ in
            let source = torchOrigin
            Canvas { context, _ in
                var path = Path()
                path.move(to: source)
                let distance = max(1, hypot(point.x - source.x, point.y - source.y))
                let normal = CGSize(width: -(point.y - source.y) / distance * 40,
                                    height: (point.x - source.x) / distance * 40)
                path.addLine(to: CGPoint(x: point.x + normal.width, y: point.y + normal.height))
                path.addLine(to: CGPoint(x: point.x - normal.width, y: point.y - normal.height))
                path.closeSubpath()
                let warmYellow = Color(red: 1.0, green: 0.86, blue: 0.44)
                context.fill(path, with: .linearGradient(Gradient(colors: [warmYellow.opacity(0.46), .white.opacity(0.26), warmYellow.opacity(0.14)]),
                                                         startPoint: source, endPoint: point))
                context.fill(Path(ellipseIn: CGRect(x: source.x - 10, y: source.y - 10, width: 20, height: 20)),
                             with: .radialGradient(Gradient(colors: [warmYellow.opacity(0.9), .clear]),
                                                   center: source, startRadius: 1, endRadius: 10))
                context.fill(Path(ellipseIn: CGRect(x: point.x - 42, y: point.y - 42, width: 84, height: 84)),
                             with: .radialGradient(Gradient(colors: [warmYellow.opacity(0.28), .clear]),
                                                   center: point, startRadius: 5, endRadius: 42))
            }
        }.accessibilityHidden(true)
    }
    private func toggleLights() {
        // Avoid crossfading preferredColorScheme trees and ghosting text.
        lightsOn.toggle()
        revealed.removeAll()
        spotlight = nil
        activeFrame = nil
    }
}

/// The curve participates in the same spring as the pull handle; a raw Path
/// would snap back while the handle animates.
nonisolated private struct GalleryCord: Shape {
    var displacement: CGSize
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(displacement.width, displacement.height) }
        set { displacement = CGSize(width: newValue.first, height: newValue.second) }
    }
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 22, y: 0))
        path.addQuadCurve(to: CGPoint(x: 22 + displacement.width, y: 92 + displacement.height),
                         control: CGPoint(x: 22 + displacement.width * 0.15, y: 54))
        return path
    }
}

nonisolated private struct GalleryTorchOrigin: PreferenceKey {
    static let defaultValue = CGPoint.zero
    static func reduce(value: inout CGPoint, nextValue: () -> CGPoint) { value = nextValue() }
}

nonisolated private struct GalleryFrameBounds: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct GalleryPressStyle: ButtonStyle {
    let reduceMotion: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
    }
}

private struct UpstairsNightSkyBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.06, green: 0.09, blue: 0.18), Color(red: 0.11, green: 0.13, blue: 0.27)],
                startPoint: .top,
                endPoint: .bottom
            )
            GeometryReader { geo in
                Canvas { ctx, size in
                    let stars: [(CGFloat, CGFloat, CGFloat)] = [
                        (0.12, 0.08, 2.2), (0.28, 0.14, 1.5), (0.44, 0.06, 2.0),
                        (0.66, 0.11, 1.8), (0.82, 0.18, 2.4), (0.18, 0.28, 1.6),
                        (0.75, 0.34, 1.8), (0.90, 0.42, 1.5), (0.09, 0.48, 2.0),
                    ]
                    let starColor = Color(red: 1.0, green: 0.90, blue: 0.58)
                    for (ux, uy, r) in stars {
                        let p = CGPoint(x: ux * size.width, y: uy * size.height)
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                                 with: .color(starColor.opacity(0.65)))
                    }
                    // Upstairs crescent moon
                    let mx = size.width * 0.16
                    let my = size.height * 0.10
                    var moon = Path(ellipseIn: CGRect(x: mx - 11, y: my - 11, width: 22, height: 22))
                    ctx.fill(moon, with: .color(starColor.opacity(0.9)))
                    moon = Path(ellipseIn: CGRect(x: mx - 5, y: my - 14, width: 20, height: 20))
                    ctx.fill(moon, with: .color(Color(red: 0.07, green: 0.10, blue: 0.20)))
                }
            }
            .allowsHitTesting(false)
        }
    }
}

nonisolated private struct GalleryFrameShape: InsettableShape {
    let style: Int
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> GalleryFrameShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        switch style {
        case 1:
            // Scalloped wavy frame (matching 04-after-hours.jpg top-right frame)
            var p = Path()
            let wavesX = 6
            let wavesY = 8
            let amp: CGFloat = 3.5
            let w = insetRect.width
            let h = insetRect.height
            p.move(to: CGPoint(x: insetRect.minX, y: insetRect.minY))
            for i in 0..<wavesX {
                let x0 = insetRect.minX + CGFloat(i) * w / CGFloat(wavesX)
                let x1 = insetRect.minX + CGFloat(i + 1) * w / CGFloat(wavesX)
                p.addQuadCurve(to: CGPoint(x: x1, y: insetRect.minY), control: CGPoint(x: (x0 + x1) * 0.5, y: insetRect.minY - amp))
            }
            for i in 0..<wavesY {
                let y0 = insetRect.minY + CGFloat(i) * h / CGFloat(wavesY)
                let y1 = insetRect.minY + CGFloat(i + 1) * h / CGFloat(wavesY)
                p.addQuadCurve(to: CGPoint(x: insetRect.maxX, y: y1), control: CGPoint(x: insetRect.maxX + amp, y: (y0 + y1) * 0.5))
            }
            for i in (0..<wavesX).reversed() {
                let x0 = insetRect.minX + CGFloat(i + 1) * w / CGFloat(wavesX)
                let x1 = insetRect.minX + CGFloat(i) * w / CGFloat(wavesX)
                p.addQuadCurve(to: CGPoint(x: x1, y: insetRect.maxY), control: CGPoint(x: (x0 + x1) * 0.5, y: insetRect.maxY + amp))
            }
            for i in (0..<wavesY).reversed() {
                let y0 = insetRect.minY + CGFloat(i + 1) * h / CGFloat(wavesY)
                let y1 = insetRect.minY + CGFloat(i) * h / CGFloat(wavesY)
                p.addQuadCurve(to: CGPoint(x: insetRect.minX, y: y1), control: CGPoint(x: insetRect.minX - amp, y: (y0 + y1) * 0.5))
            }
            p.closeSubpath()
            return p
        default:
            return RoundedRectangle(cornerRadius: 12, style: .continuous).path(in: insetRect)
        }
    }
}

private struct GalleryFrame: View {
    let style: Int
    let lit: Bool
    let palette: SavedGalleryPalette
    private let brassGold = Color(red: 0.94, green: 0.77, blue: 0.34)

    var body: some View {
        GeometryReader { geometry in
            let rect = CGRect(origin: .zero, size: geometry.size)
            ZStack {
                switch style {
                case 0:
                    // Mosey ornate gold-studded frame
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.ink.opacity(0.85), lineWidth: 2)
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .inset(by: 2.5)
                        .strokeBorder(brassGold.opacity(lit ? 0.95 : 0.45), lineWidth: 4.5)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .inset(by: 7)
                        .strokeBorder(palette.ink.opacity(0.75), lineWidth: 1.2)
                    Path { path in
                        for x in stride(from: CGFloat(10), to: rect.width - 10, by: 9) {
                            path.addEllipse(in: CGRect(x: x, y: 3.5, width: 2.2, height: 2.2))
                            path.addEllipse(in: CGRect(x: x, y: rect.height - 5.7, width: 2.2, height: 2.2))
                        }
                    }
                    .fill(palette.surface.opacity(0.85))
                case 1:
                    // Upstairs arched apartment windowpane frame
                    let arch = GalleryFrameShape(style: 1)
                    arch.stroke(palette.ink.opacity(0.9), lineWidth: 2.2)
                    arch.inset(by: 3).stroke(lit ? brassGold : palette.accent.opacity(0.5), lineWidth: 3)
                    // Window sill accent at bottom
                    Path { p in
                        p.move(to: CGPoint(x: 8, y: rect.height - 8))
                        p.addLine(to: CGPoint(x: rect.width - 8, y: rect.height - 8))
                    }
                    .stroke(palette.ink.opacity(0.55), lineWidth: 1.5)
                default:
                    // Mosey sketch-journal dashed frame
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            palette.ink.opacity(0.85),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5])
                        )
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .inset(by: 4)
                        .strokeBorder(palette.pink.opacity(0.9), lineWidth: 3)
                }
            }
        }
    }
}

private struct GalleryPictureLight: View {
    let lit: Bool
    let palette: SavedGalleryPalette
    private let brassGold = Color(red: 0.96, green: 0.80, blue: 0.36)

    var body: some View {
        VStack(spacing: 0) {
            // Dual mounting brackets like 04-after-hours.jpg
            HStack(spacing: 12) {
                Rectangle().fill(brassGold.opacity(lit ? 0.92 : 0.35)).frame(width: 2.5, height: 7)
                Rectangle().fill(brassGold.opacity(lit ? 0.92 : 0.35)).frame(width: 2.5, height: 7)
            }
            Capsule()
                .fill(lit ? brassGold : palette.muted.opacity(0.22))
                .frame(height: 7)
                .overlay(Capsule().stroke(palette.ink.opacity(lit ? 0.88 : 0.30), lineWidth: 1.5))
                .shadow(color: lit ? brassGold.opacity(0.8) : .clear, radius: 7, y: 4)
        }
    }
}
