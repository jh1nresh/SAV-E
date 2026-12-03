import SwiftUI

/// Presentation only: illuminating a frame never marks a place visited or saves it.
struct SavedGalleryItem: Identifiable, Equatable {
    let id: UUID
    let title: String
    var regionName: String? = nil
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

/// Constructed when collection inputs change, never for each flashlight position.
struct SavedGalleryLayout {
    let items: [SavedGalleryItem]
    let itemsByID: [UUID: SavedGalleryItem]

    init(items: [SavedGalleryItem]) {
        var unique: [SavedGalleryItem] = []
        var byID: [UUID: SavedGalleryItem] = [:]
        for item in items where byID[item.id] == nil {
            unique.append(item)
            byID[item.id] = item
        }
        self.items = unique
        itemsByID = byID
    }

    static func frameSeed(for id: UUID) -> Int { Int(id.uuid.15) }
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
    private let layout: SavedGalleryLayout
    let palette: SavedGalleryPalette
    var drawsBackdrop = true
    let chinese: Bool
    let onOpen: (UUID) -> Void
    @ViewBuilder let photo: (SavedGalleryItem) -> Photo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @GestureState private var dragPoint: CGPoint?
    @AccessibilityFocusState private var torchFocused: Bool
    @State private var accessibleTarget: UUID?
    @State private var bounds: [UUID: CGRect] = [:]
    @State private var torchOrigin = CGPoint.zero
    @State private var wallViewport = CGRect.zero

    init(items: [SavedGalleryItem], palette: SavedGalleryPalette, drawsBackdrop: Bool = true,
         chinese: Bool,
         onOpen: @escaping (UUID) -> Void, @ViewBuilder photo: @escaping (SavedGalleryItem) -> Photo) {
        self.items = items
        self.layout = SavedGalleryLayout(items: items)
        self.palette = palette
        self.drawsBackdrop = drawsBackdrop
        self.chinese = chinese
        self.onOpen = onOpen
        self.photo = photo
    }

    private var singleColumn: Bool { typeSize.isAccessibilitySize || voiceOver }
    private var spotlight: CGPoint? {
        if let dragPoint { return wallViewport.contains(dragPoint) ? dragPoint : nil }
        guard torchFocused, let accessibleTarget, let rect = bounds[accessibleTarget] else { return nil }
        let visible = rect.intersection(wallViewport)
        return visible.isEmpty ? nil : CGPoint(x: visible.midX, y: visible.midY)
    }

    private var torchTarget: SavedGalleryItem? {
        guard let spotlight else { return nil }
        guard let id = bounds.first(where: { $0.value.contains(spotlight) && layout.itemsByID[$0.key] != nil })?.key else { return nil }
        return layout.itemsByID[id]
    }

    var body: some View {
        let target = torchTarget
        return VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20),
                                             count: singleColumn ? 1 : 2), alignment: .leading, spacing: 22) {
                        ForEach(layout.items) { item in
                            frame(item, index: SavedGalleryLayout.frameSeed(for: item.id),
                                  torchOnPhoto: target?.id == item.id)
                        }
                    }
                }
                .padding(.horizontal, 4).padding(.top, 8).padding(.bottom, 20)
            }
            .onGeometryChange(for: CGRect.self) { geometry in
                geometry.frame(in: .named("saved.gallery"))
            } action: { wallViewport = $0 }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .top) {
                if drawsBackdrop {
                LinearGradient(colors: [palette.canvas, palette.canvas.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                if drawsBackdrop {
                LinearGradient(colors: [palette.canvas.opacity(0), palette.canvas], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16).allowsHitTesting(false)
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                torchControl
                if !typeSize.isAccessibilitySize {
                Text(target?.title ?? (chinese ? "畫燈記錄去過的地方。拖動手電筒，看看下一站。" : "Picture lights mark visits. Drag the flashlight to explore your next stop."))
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
                    .padding(.bottom, 8)
                    .contentTransition(.opacity)
                }
                Spacer(minLength: 0)
            }.padding(.top, 8).padding(.bottom, 4)

        }
        .background {
            if drawsBackdrop { SavedGalleryBackdrop(palette: palette) }
        }
        .environment(\.colorScheme, .dark)
        .coordinateSpace(name: "saved.gallery")
        .onPreferenceChange(GalleryFrameBounds.self) { bounds = $0 }
        .onPreferenceChange(GalleryTorchOrigin.self) { torchOrigin = $0 }
        .overlay { if let spotlight, !reduceMotion { beam(to: spotlight).allowsHitTesting(false) } }
        .onChange(of: torchFocused) { _, focused in
            if !focused { accessibleTarget = nil }
        }
        .onChange(of: items.map(\.id)) { _, _ in accessibleTarget = nil }
        .onDisappear { accessibleTarget = nil }
    }

    private func frame(_ item: SavedGalleryItem, index: Int, torchOnPhoto: Bool) -> some View {
        let illuminated = item.markedVisited
        let ratio: CGFloat = index % 5 == 4 ? 1.35 : (index % 2 == 0 ? 0.76 : 0.84)
        let style = index % 3
        let tilt: Double = style == 2 ? (index % 2 == 0 ? -1.4 : 1.4) : 0
        return Button {
            onOpen(item.id)
        } label: {
            VStack(spacing: 4) {
                GalleryPictureLight(lit: item.markedVisited, palette: palette)
                    .frame(width: 44, height: 14).accessibilityHidden(true)
                Color.clear.aspectRatio(ratio, contentMode: .fit)
                    .overlay {
                        if item.photoURL != nil {
                            GeometryReader { geometry in
                            // Constrain both copies before masking: scaled-to-fill images
                            // may otherwise propose a wider coordinate space than the frame.
                            photo(item)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .clipped()
                                .saturation(illuminated ? 1 : 0)
                                .brightness(illuminated ? 0.08 : 0)
                                .opacity(illuminated ? 1 : 0.32)
                                .overlay {
                                    if !illuminated, torchOnPhoto, let spotlight, let rect = bounds[item.id] {
                                        photo(item)
                                            .frame(width: geometry.size.width, height: geometry.size.height)
                                            .clipped()
                                            .mask {
                                                Circle().frame(width: 84, height: 84)
                                                    .position(x: spotlight.x - rect.minX, y: spotlight.y - rect.minY)
                                            }
                                    }
                                }
                            }
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: item.symbol).font(.title3)
                                Text(chinese ? "尚無照片" : "No photo yet").font(.caption)
                            }.foregroundStyle(palette.muted)
                        }
                    }
                    .overlay(alignment: .top) {
                        if illuminated {
                            LinearGradient(
                                colors: [Color(red: 1.0, green: 0.86, blue: 0.44).opacity(0.30), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .allowsHitTesting(false)
                        }
                    }
                    .clipShape(GalleryFrameShape(style: style))
                    .background(GeometryReader { geometry in
                        Color.clear.preference(key: GalleryFrameBounds.self,
                                               value: [item.id: geometry.frame(in: .named("saved.gallery"))])
                    })
                    .padding(10)
                    .background(palette.surface, in: GalleryFrameShape(style: style))
                    .overlay {
                        GalleryFrame(style: style, lit: item.markedVisited, palette: palette)
                            .opacity(illuminated ? 1 : 0.35)
                            .allowsHitTesting(false)
                    }
                    .shadow(
                        color: item.markedVisited
                            ? Color(red: 1.0, green: 0.84, blue: 0.42).opacity(0.32)
                            : palette.ink.opacity(0.14),
                        radius: item.markedVisited ? 10 : 3,
                        x: 2, y: 3
                    )
                    .rotationEffect(.degrees(tilt))
                Text(item.title).font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(palette.ink).lineLimit(singleColumn ? nil : 2)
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
                Label(
                    item.markedVisited
                        ? (chinese ? "標記去過" : "Marked visited")
                        : (chinese ? "尚未造訪" : "Not visited"),
                    systemImage: item.markedVisited ? "checkmark.circle.fill" : "circle"
                )
                .font(.caption2)
                .foregroundStyle(palette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !item.location.isEmpty {
                    Text(item.location).font(.caption).foregroundStyle(palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let kind = item.photoKindLabel {
                    Text(kind).font(.caption2).foregroundStyle(palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: singleColumn ? 220 : .infinity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: illuminated)
            .contentShape(Rectangle())
        }
        .buttonStyle(GalleryPressStyle(reduceMotion: reduceMotion))
        .accessibilityIdentifier("live.library.place.\(item.id.uuidString)")
        .accessibilityLabel([item.title, item.location, item.photoKindLabel,
                             item.markedVisited ? (chinese ? "標記去過" : "Marked visited")
                                : (chinese ? "尚未造訪" : "Not visited")]
            .compactMap { $0 }.joined(separator: chinese ? "，" : ", "))
        .accessibilityValue(illuminated ? "Illuminated" : "Dim")
        .accessibilityHint(chinese ? "開啟地點詳細資訊" : "Open place details")
        .contextMenu {
            if let credit = item.photoCredit, let source = item.photoSource { Link(credit, destination: source) }
        }
    }

    private var torchControl: some View {
        Image("GalleryGuide")
            .resizable().scaledToFit()
            .frame(width: 64, height: 94)
            .opacity(spotlight != nil ? 1 : 0.62)
            .background(GeometryReader { geometry in
                let rect = geometry.frame(in: .named("saved.gallery"))
                // The illustration's flashlight lens is 80% across and 16% down.
                Color.clear.preference(key: GalleryTorchOrigin.self,
                    value: CGPoint(x: rect.minX + rect.width * 0.80,
                                   y: rect.minY + rect.height * 0.16))
            })

            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("saved.gallery"))
                .updating($dragPoint) { value, point, _ in point = value.location })
            .accessibilityLabel(chinese ? "小女孩的手電筒" : "Gallery guide flashlight")
            .accessibilityHint(chinese ? "點兩下暫時照看下一張照片，移開焦點後恢復；不會標記去過" : "Double tap to explore the next photo while focused. This does not mark it visited.")
            .accessibilityValue(torchTarget?.title ?? "")
            .accessibilityAddTraits(.isButton)
            .accessibilityFocused($torchFocused)
            .accessibilityAction {
                let visible = items.filter { item in
                    guard let rect = bounds[item.id] else { return false }
                    return !rect.intersection(wallViewport).isEmpty
                }
                if let index = visible.firstIndex(where: { $0.id == accessibleTarget }) {
                    accessibleTarget = visible.dropFirst(index + 1).first?.id
                } else {
                    accessibleTarget = visible.first?.id
                }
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

struct SavedGalleryBackdrop: View {
    let palette: SavedGalleryPalette

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [palette.canvas, palette.surface],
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
                    ctx.fill(moon, with: .color(palette.canvas))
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
