import CoreLocation
import CoreText
import MapKit
import SwiftUI
import UIKit

enum SaveInkPalette {
    static let ink = Color(hex: "1E1D1B")
    static let inkSub = Color(hex: "5F5B55")
    static let paper = Color(hex: "FAF9F4")
    static let card = Color(hex: "FFFFFF")
    /// sRGB. `UIColor(red:green:blue:alpha:)` is extended sRGB, and the still
    /// renderer uses a standard-range bitmap so the pixels stay `#B8481F`.
    static let accent = Color(hex: "B8481F")
    static let unverifiedLine = Color(hex: "6B6862")
    static let unverifiedFill = Color(hex: "EFECE6")
    static let scrim = Color(hex: "1E1D1B").opacity(0.38)
    static let mapRoad = Color(hex: "D8D2C7")
    static let emptyLine = Color(hex: "C9C4BB")
    static let onAccent = Color.white
}

enum SaveInkType {
    static let faceName = "Iansui-Ink"
    private static let register: Void = {
        let candidates = [
            Bundle.main.url(forResource: "Iansui-Ink", withExtension: "ttf", subdirectory: "DisplayFont"),
            Bundle.main.url(forResource: "Iansui-Ink", withExtension: "ttf"),
        ]
        if let url = candidates.compactMap({ $0 }).first {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        _ = register
        let name = UIFont(name: faceName, size: size) != nil ? faceName : "Iansui-Regular"
        return Font.custom(name, size: size, relativeTo: style)
    }

    static var pageTitle: Font { font(30, relativeTo: .title) }
    static var brand: Font { font(44, relativeTo: .largeTitle) }
    static var sheetTitle: Font { font(26, relativeTo: .title2) }
    static var subpageTitle: Font { font(24, relativeTo: .title2) }
    static var shop: Font { font(23, relativeTo: .title3) }
    static var friendShop: Font { font(21, relativeTo: .title3) }
    static var button: Font { font(24, relativeTo: .title2) }
    static var secondaryButton: Font { font(19, relativeTo: .body) }
    static var body: Font { font(16, relativeTo: .body) }
    static var aux: Font { font(14, relativeTo: .footnote) }
    static var minimum: Font { font(13, relativeTo: .caption) }
}

enum SaveInkRough {
    nonisolated static func jitter(seed: Int, index: Int, amplitude: CGFloat) -> CGFloat {
        var value = UInt64(bitPattern: Int64(seed &+ index &* 374761393))
        value = (value ^ (value >> 13)) &* 1274126177
        value ^= value >> 16
        let unit = Double(value % 2001) / 1000 - 1
        return CGFloat(unit) * amplitude
    }

    nonisolated static func quads(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard points.count >= 3 else { return path }
        func mid(_ lhs: CGPoint, _ rhs: CGPoint) -> CGPoint {
            CGPoint(x: (lhs.x + rhs.x) / 2, y: (lhs.y + rhs.y) / 2)
        }
        path.move(to: mid(points[points.count - 1], points[0]))
        for index in points.indices {
            let current = points[index]
            let next = points[(index + 1) % points.count]
            path.addQuadCurve(to: mid(current, next), control: current)
        }
        path.closeSubpath()
        return path
    }

    nonisolated static func roundedRect(
        _ rect: CGRect,
        radius: CGFloat,
        step: CGFloat,
        seed: Int,
        amplitude: CGFloat
    ) -> [CGPoint] {
        let radius = min(max(radius, 0), min(rect.width, rect.height) / 2)
        var samples: [(CGPoint, CGPoint)] = []
        func addLine(from: CGPoint, to: CGPoint, normal: CGPoint) {
            let length = max(hypot(to.x - from.x, to.y - from.y), 0.001)
            let count = max(Int(length / step), 1)
            for index in 0..<count {
                let t = CGFloat(index) / CGFloat(count)
                samples.append((
                    CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t),
                    normal
                ))
            }
        }
        func addArc(center: CGPoint, start: CGFloat, end: CGFloat) {
            let sweep = end - start
            let length = abs(sweep) * radius
            let count = max(Int(length / step), 2)
            for index in 0..<count {
                let angle = start + sweep * CGFloat(index) / CGFloat(count)
                samples.append((
                    CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius),
                    CGPoint(x: cos(angle), y: sin(angle))
                ))
            }
        }
        let minX = rect.minX + radius
        let maxX = rect.maxX - radius
        let minY = rect.minY + radius
        let maxY = rect.maxY - radius
        addLine(from: CGPoint(x: minX, y: rect.minY), to: CGPoint(x: maxX, y: rect.minY), normal: CGPoint(x: 0, y: -1))
        addArc(center: CGPoint(x: maxX, y: minY), start: -.pi / 2, end: 0)
        addLine(from: CGPoint(x: rect.maxX, y: minY), to: CGPoint(x: rect.maxX, y: maxY), normal: CGPoint(x: 1, y: 0))
        addArc(center: CGPoint(x: maxX, y: maxY), start: 0, end: .pi / 2)
        addLine(from: CGPoint(x: maxX, y: rect.maxY), to: CGPoint(x: minX, y: rect.maxY), normal: CGPoint(x: 0, y: 1))
        addArc(center: CGPoint(x: minX, y: maxY), start: .pi / 2, end: .pi)
        addLine(from: CGPoint(x: rect.minX, y: maxY), to: CGPoint(x: rect.minX, y: minY), normal: CGPoint(x: -1, y: 0))
        addArc(center: CGPoint(x: minX, y: minY), start: .pi, end: .pi * 1.5)
        return samples.enumerated().map { index, sample in
            let offset = jitter(seed: seed, index: index, amplitude: amplitude)
            return CGPoint(x: sample.0.x + sample.1.x * offset, y: sample.0.y + sample.1.y * offset)
        }
    }

    nonisolated static func circle(_ rect: CGRect, seed: Int, amplitude: CGFloat) -> [CGPoint] {
        let radius = min(rect.width, rect.height) / 2
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let count = max(Int((2 * CGFloat.pi * radius) / 7), 12)
        return (0..<count).map { index in
            let angle = CGFloat(index) / CGFloat(count) * 2 * .pi
            let adjusted = radius + jitter(seed: seed, index: index, amplitude: amplitude)
            return CGPoint(x: center.x + cos(angle) * adjusted, y: center.y + sin(angle) * adjusted)
        }
    }
}

struct SaveInkRoughRoundedRect: Shape {
    var cornerRadius: CGFloat
    var seed: Int
    var amplitude: CGFloat = 0.8
    var step: CGFloat = 7

    nonisolated func path(in rect: CGRect) -> Path {
        SaveInkRough.quads(
            SaveInkRough.roundedRect(rect, radius: cornerRadius, step: step, seed: seed, amplitude: amplitude)
        )
    }
}

struct SaveInkRoughCircle: Shape {
    var seed: Int
    var amplitude: CGFloat = 0.55

    nonisolated func path(in rect: CGRect) -> Path {
        SaveInkRough.quads(SaveInkRough.circle(rect, seed: seed, amplitude: amplitude))
    }
}

struct SaveInkRoughFrame<Content: View>: View {
    var seed: Int
    var cornerRadius: CGFloat = 18
    var lineWidth: CGFloat = 2
    var dashed: Bool = false
    var dash: [CGFloat] = [6, 5]
    var stroke: Color = SaveInkPalette.ink
    var fill: Color = SaveInkPalette.card
    var padding: CGFloat = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        let shape = SaveInkRoughRoundedRect(cornerRadius: cornerRadius, seed: seed)
        content()
            .padding(padding)
            .background(shape.fill(fill))
            .overlay(
                shape.stroke(
                    stroke,
                    style: StrokeStyle(
                        lineWidth: lineWidth,
                        lineCap: .round,
                        lineJoin: .round,
                        dash: dashed ? dash : []
                    )
                )
            )
    }
}

struct SaveInkCircleButton: View {
    var label: String
    var identifier: String
    var personIcon: Bool = false
    /// Spoken name. The drawn mark can stay a glyph such as 「+」.
    var spoken: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if personIcon {
                    SaveInkPersonIcon()
                        .frame(width: 22, height: 22)
                } else {
                    Text(label)
                        .font(SaveInkType.font(22, relativeTo: .title3))
                }
            }
            .foregroundStyle(SaveInkPalette.ink)
            .frame(width: 46, height: 46)
            .background(
                SaveInkRoughCircle(seed: SaveInkSeed.of(identifier), amplitude: 0.4)
                    .stroke(SaveInkPalette.ink, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(spoken ?? label)
        .frame(minWidth: 46, minHeight: 46)
    }
}

struct SaveInkOutlineButton: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    var title: String
    var identifier: String
    var compact: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(compact ? SaveInkType.secondaryButton : SaveInkType.button)
                .tracking(languageSettings.language == .english ? 0 : (compact ? 1 : 3))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .foregroundStyle(SaveInkPalette.ink)
                .frame(maxWidth: .infinity)
                .frame(minHeight: compact ? 54 : 66)
                .background(
                    SaveInkRoughRoundedRect(cornerRadius: 24, seed: SaveInkSeed.of(identifier))
                        .fill(SaveInkPalette.card)
                )
                .overlay(
                    SaveInkRoughRoundedRect(cornerRadius: 24, seed: SaveInkSeed.of(identifier))
                        .stroke(SaveInkPalette.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .frame(minHeight: 44)
    }
}

private struct SaveInkScreenshotKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var saveInkScreenshot: Bool {
        get { self[SaveInkScreenshotKey.self] }
        set { self[SaveInkScreenshotKey.self] = newValue }
    }
}

/// Screenshot stand-in. A live `TextField` paints a yellow system field.
struct SaveInkLineField: View {
    var placeholder: String
    @Binding var text: String
    var identifier: String
    var minHeight: CGFloat = 54
    @Environment(\.saveInkScreenshot) private var screenshot

    var body: some View {
        Group {
            if screenshot {
                Text(text.isEmpty ? placeholder : text)
                    .font(SaveInkType.body)
                    .foregroundStyle(text.isEmpty ? SaveInkPalette.inkSub : SaveInkPalette.ink)
                    .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
            } else {
                TextField(placeholder, text: $text, axis: .vertical)
                    .font(SaveInkType.body)
                    .foregroundStyle(SaveInkPalette.ink)
                    .lineLimit(2...4)
                    .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
            }
        }
        .padding(16)
        .background(SaveInkPalette.card)
        .overlay(
            SaveInkRoughRoundedRect(cornerRadius: 18, seed: SaveInkSeed.of(identifier))
                .stroke(SaveInkPalette.ink, lineWidth: 2)
        )
        .accessibilityIdentifier(identifier)
    }
}

/// The only accent control in the ink notebook.
struct SaveInkArriveButton: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    var isEnabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                SaveInkPinIcon()
                    .frame(width: 18, height: 22)
                Text(languageSettings.localized(english: "I’m here", traditionalChinese: "我到了"))
                    .font(SaveInkType.button)
                    .tracking(languageSettings.language == .english ? 0 : 3)
            }
            .foregroundStyle(SaveInkPalette.onAccent)
            .frame(maxWidth: .infinity)
            .frame(height: 66)
            .background(
                SaveInkRoughRoundedRect(cornerRadius: 24, seed: SaveInkSeed.of("arrive"), amplitude: 0.5)
                    .fill(SaveInkPalette.accent)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityIdentifier("ink.arrived")
        .accessibilityLabel(languageSettings.localized(english: "I’m here", traditionalChinese: "我到了"))
        .frame(minHeight: 44)
    }
}

struct SaveInkBackButton: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    var identifier: String = "ink.back"
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("←")
                .font(SaveInkType.font(22, relativeTo: .title3))
                .foregroundStyle(SaveInkPalette.ink)
                .frame(width: 46, height: 46)
                .background(
                    SaveInkRoughCircle(seed: 11, amplitude: 0.35)
                        .stroke(SaveInkPalette.ink, lineWidth: 2)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(languageSettings.localized(english: "Back", traditionalChinese: "返回"))
        .frame(minWidth: 44, minHeight: 44)
    }
}

struct SaveInkPageTitle: View {
    var title: String

    var body: some View {
        HStack(spacing: 12) {
            SaveInkBackButton(action: action)
            Text(title)
                .font(SaveInkType.subpageTitle)
                .foregroundStyle(SaveInkPalette.ink)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    var action: () -> Void = {}

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
}

enum SaveInkStampKind: Equatable {
    case verified
    case unverified
    case empty
    case notYet
    case miniVerified
    case miniUnverified
}

struct SaveInkStampMark: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    var kind: SaveInkStampKind
    var name: String = ""
    var date: String = ""
    var seed: Int

    var body: some View {
        switch kind {
        case .verified:
            roundStamp(line: 4, inner: 1.6, symbol: languageSettings.localized(english: "✓ Verified", traditionalChinese: "✓ 已驗證"), fill: .clear, stroke: SaveInkPalette.ink, dashed: false)
        case .unverified:
            squareStamp
        case .empty:
            emptyStamp
        case .notYet:
            notYetStamp
        case .miniVerified:
            miniVerifiedStamp
        case .miniUnverified:
            miniUnverifiedStamp
        }
    }

    private func roundStamp(
        line: CGFloat,
        inner: CGFloat,
        symbol: String,
        fill: Color,
        stroke: Color,
        dashed: Bool
    ) -> some View {
        ZStack {
            SaveInkRoughCircle(seed: seed, amplitude: 0.45)
                .fill(fill)
            SaveInkRoughCircle(seed: seed, amplitude: 0.45)
                .stroke(stroke, style: StrokeStyle(lineWidth: line, lineCap: .round, dash: dashed ? [6, 5] : []))
            SaveInkInsetCircle(amount: 10, seed: seed &+ 3)
                .stroke(stroke, style: StrokeStyle(lineWidth: inner, lineCap: .round))
            VStack(spacing: 2) {
                Text(symbol)
                    .font(SaveInkType.minimum)
                if !name.isEmpty {
                    Text(name)
                        .font(SaveInkType.aux)
                        .multilineTextAlignment(.center)
                }
                if !date.isEmpty {
                    Text(date)
                        .font(SaveInkType.minimum)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(SaveInkPalette.ink)
            .padding(16)
        }
    }

    private var squareStamp: some View {
        SaveInkRoughFrame(
            seed: seed,
            cornerRadius: 22,
            lineWidth: 3,
            dashed: true,
            dash: [9, 7],
            stroke: SaveInkPalette.unverifiedLine,
            fill: SaveInkPalette.unverifiedFill,
            padding: 10
        ) {
            VStack(spacing: 2) {
                Text(languageSettings.localized(english: "△ Unverified", traditionalChinese: "△ 未驗證"))
                    .font(SaveInkType.minimum)
                Text(name)
                    .font(SaveInkType.aux)
                if !date.isEmpty {
                    Text(date)
                        .font(SaveInkType.minimum)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(SaveInkPalette.inkSub)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var emptyStamp: some View {
        ZStack {
            SaveInkRoughCircle(seed: seed, amplitude: 0.3)
                .stroke(SaveInkPalette.emptyLine, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1.5, 4]))
            Text(languageSettings.localized(english: "No stamp yet", traditionalChinese: "還沒蓋"))
                .font(SaveInkType.aux)
                .foregroundStyle(SaveInkPalette.inkSub)
        }
    }

    private var notYetStamp: some View {
        ZStack {
            SaveInkRoughCircle(seed: seed, amplitude: 0.7)
                .stroke(SaveInkPalette.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [7, 6]))
            Text(languageSettings.localized(english: "Not stamped yet", traditionalChinese: "還沒蓋章"))
                .font(SaveInkType.aux)
                .foregroundStyle(SaveInkPalette.ink)
        }
    }

    private var miniVerifiedStamp: some View {
        ZStack {
            SaveInkRoughCircle(seed: seed, amplitude: 0.3)
                .stroke(SaveInkPalette.ink, lineWidth: 3)
            SaveInkInsetCircle(amount: 6, seed: seed &+ 1)
                .stroke(SaveInkPalette.ink, lineWidth: 1.4)
            Text("✓")
                .font(SaveInkType.aux)
                .foregroundStyle(SaveInkPalette.ink)
        }
        .frame(width: 52, height: 52)
        .accessibilityLabel(languageSettings.localized(english: "Verified", traditionalChinese: "已驗證"))
    }

    private var miniUnverifiedStamp: some View {
        SaveInkRoughFrame(
            seed: seed,
            cornerRadius: 10,
            lineWidth: 2.4,
            dashed: true,
            dash: [6, 5],
            stroke: SaveInkPalette.unverifiedLine,
            fill: SaveInkPalette.unverifiedFill
        ) {
            Text("△")
                .font(SaveInkType.aux)
                .foregroundStyle(SaveInkPalette.inkSub)
                .frame(width: 52, height: 52)
        }
        .frame(width: 52, height: 52)
        .accessibilityLabel(languageSettings.localized(english: "Unverified visit", traditionalChinese: "未驗證造訪"))
    }
}

struct SaveInkInsetCircle: Shape {
    var amount: CGFloat
    var seed: Int
    nonisolated func path(in rect: CGRect) -> Path {
        SaveInkRoughCircle(seed: seed, amplitude: 0.3).path(in: rect.insetBy(dx: amount, dy: amount))
    }
}

struct SaveInkBadge: View {
    var text: String
    var verified: Bool

    var body: some View {
        Text(text)
            .font(SaveInkType.minimum)
            .foregroundStyle(verified ? SaveInkPalette.ink : SaveInkPalette.inkSub)
            .padding(.horizontal, 10)
            .frame(minHeight: 28)
            .background(
                Capsule().fill(verified ? Color.clear : SaveInkPalette.unverifiedFill)
            )
            .overlay(
                Capsule().stroke(
                    verified ? SaveInkPalette.ink : SaveInkPalette.unverifiedLine,
                    style: StrokeStyle(lineWidth: 1.6, dash: verified ? [] : [4, 3])
                )
            )
    }
}

struct SaveInkPinIcon: View {
    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            Path { path in
                path.addEllipse(in: CGRect(x: width * 0.18, y: 0, width: width * 0.64, height: width * 0.64))
                path.move(to: CGPoint(x: width * 0.5, y: width * 0.58))
                path.addLine(to: CGPoint(x: width * 0.5, y: height))
            }
            .stroke(SaveInkPalette.onAccent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }
}

struct SaveInkPersonIcon: View {
    var lineWidth: CGFloat = 1.7
    var color: Color = SaveInkPalette.ink

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            Path { path in
                path.addEllipse(in: CGRect(x: side * 0.3, y: side * 0.08, width: side * 0.4, height: side * 0.4))
                path.move(to: CGPoint(x: side * 0.16, y: side * 0.92))
                path.addQuadCurve(
                    to: CGPoint(x: side * 0.84, y: side * 0.92),
                    control: CGPoint(x: side * 0.5, y: side * 0.48)
                )
            }
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        }
    }
}

struct SaveInkLockIcon: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let unit = side / 24
            Path { path in
                path.move(to: CGPoint(x: 7 * unit, y: 11 * unit))
                path.addQuadCurve(
                    to: CGPoint(x: 17 * unit, y: 11 * unit),
                    control: CGPoint(x: 12 * unit, y: 2 * unit)
                )
                path.addRoundedRect(
                    in: CGRect(x: 4 * unit, y: 11 * unit, width: 16 * unit, height: 10 * unit),
                    cornerSize: CGSize(width: 2 * unit, height: 2 * unit)
                )
            }
            .stroke(SaveInkPalette.inkSub, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}

struct SaveInkWalkMap: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    var label: String

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            SaveInkPalette.card
            GeometryReader { proxy in
                let width = proxy.size.width
                let height = proxy.size.height
                Path { path in
                    path.move(to: CGPoint(x: width * 0.05, y: height * 0.28))
                    path.addLine(to: CGPoint(x: width * 0.95, y: height * 0.62))
                    path.move(to: CGPoint(x: width * 0.42, y: height * 0.08))
                    path.addLine(to: CGPoint(x: width * 0.7, y: height * 0.95))
                }
                .stroke(SaveInkPalette.mapRoad, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                Path { path in
                    path.move(to: CGPoint(x: width * 0.22, y: height * 0.72))
                    path.addLine(to: CGPoint(x: width * 0.68, y: height * 0.28))
                }
                .stroke(
                    SaveInkPalette.ink,
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [5, 5])
                )
                Circle()
                    .stroke(SaveInkPalette.ink, lineWidth: 2)
                    .background(Circle().fill(SaveInkPalette.card))
                    .frame(width: 16, height: 16)
                    .position(x: width * 0.22, y: height * 0.72)
                SaveInkMapPin()
                    .frame(width: 22, height: 30)
                    .position(x: width * 0.68, y: height * 0.24)
            }
            Text(label)
                .font(SaveInkType.minimum)
                .foregroundStyle(SaveInkPalette.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(SaveInkPalette.paper))
                .padding(12)
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            SaveInkRoughRoundedRect(cornerRadius: 18, seed: 42, amplitude: 0.45)
                .stroke(SaveInkPalette.ink, lineWidth: 2)
        )
        .accessibilityLabel(languageSettings.localized(english: "Walking map", traditionalChinese: "步行地圖"))
    }
}

struct SaveInkMapRoute: Sendable {
    var points: [CLLocationCoordinate2D]
    var seconds: TimeInterval
    var meters: CLLocationDistance
}

/// A new request immediately clears the previous route. Only the latest,
/// uncancelled request may publish, even if MapKit completes an old request.
@MainActor
final class SaveInkMapRouteState: ObservableObject {
    @Published private(set) var route: SaveInkMapRoute?
    private var requestID = UUID()

    func refresh(_ lookup: @MainActor () async -> SaveInkMapRoute?) async {
        guard !Task.isCancelled else { return }
        let id = UUID()
        requestID = id
        route = nil
        let result = await lookup()
        guard !Task.isCancelled, requestID == id else { return }
        route = result
    }
}

/// Camera requests change only for initial framing, explicit focus or retry.
/// A data refresh may update pins without taking over the user's camera.
struct SaveInkMapViewportState {
    private(set) var viewport: PocketCityViewport?
    private(set) var lastRegion: MKCoordinateRegion?
    private var requestID = 0

    mutating func observe(_ region: MKCoordinateRegion) { lastRegion = region }

    mutating func fit(_ region: MKCoordinateRegion?, explicit: Bool = false) {
        guard explicit || lastRegion == nil, let region else { return }
        if explicit { requestID &+= 1 }
        guard let next = PocketCityViewport(region, requestID: requestID) else { return }
        viewport = next
        if explicit { lastRegion = nil }
    }

    mutating func retry() {
        if let lastRegion { viewport = PocketCityViewport(lastRegion, requestID: requestID) }
    }
}

/// Native 2D MapKit surface for saved places, place focus and walking routes.
/// Explicit screen/suite fixtures keep `SaveInkWalkMap`.
struct SaveInkLiveMap: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    var places: [SaveInkPlace]
    var userCoordinate: CLLocationCoordinate2D?
    var focusPlaceID: String?
    var showsRoute: Bool
    var onSelect: (String) -> Void
    var discoveryPlaces: [ResolvedPlaceConsensus] = []
    var discoveryPlacesAreDeduplicated: Bool = false
    var onDiscoveryViewport: ((MKCoordinateRegion) -> Void)? = nil
    var onDiscoverySelect: ((ResolvedPlaceConsensus) -> Void)? = nil

#if SAVVY_MAIN_APP && SAVVY_PUBLIC_DISCOVERY_BACKEND
    var publicVenues: [LivePublicDiscoveryVenue]?
    var onPublicViewport: ((LivePublicDiscoveryViewport) -> Void)?
    var onPublicSelect: ((LivePublicDiscoveryPinGroup) -> Void)?
#endif

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasFittedInitialCamera = false
    @StateObject private var routeState = SaveInkMapRouteState()

    private static let maxDiscoveryPins = 55
    private static let defaultDiscoverySeedRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 25.0394, longitude: 121.5482),
        span: MKCoordinateSpan(latitudeDelta: 0.028, longitudeDelta: 0.034)
    )

    private var focused: SaveInkPlace? {
        guard let focusPlaceID else { return nil }
        return places.first { $0.id == focusPlaceID }
    }

    private var pins: [Pin] {
        let source = focused.map { [$0] } ?? places
        return source.compactMap { place in
            guard let coordinate = Self.coordinate(of: place) else { return nil }
            return Pin(
                id: place.id,
                name: place.name,
                visited: place.badge == .visited,
                coordinate: coordinate
            )
        }
    }

    private var visibleDiscoveryPins: [ResolvedPlaceConsensus] {
        guard focusPlaceID == nil, !showsRoute, !discoveryPlaces.isEmpty else { return [] }
        if discoveryPlacesAreDeduplicated {
            return discoveryPlaces.count <= Self.maxDiscoveryPins
                ? discoveryPlaces
                : Array(discoveryPlaces.prefix(Self.maxDiscoveryPins))
        }
        return SaveInkDiscoveryMatcher.deduplicated(
            discoveryPlaces,
            against: places,
            limit: Self.maxDiscoveryPins
        )
    }

#if SAVVY_MAIN_APP && SAVVY_PUBLIC_DISCOVERY_BACKEND
    private var pocketPublicGroups: [LivePublicDiscoveryPinGroup] {
        LivePublicDiscoveryPinGroup.grouping(publicVenues ?? []) { _ in nil }
    }

    private var publicMapSeedRegion: MKCoordinateRegion {
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 25.0394, longitude: 121.5482),
                           span: MKCoordinateSpan(latitudeDelta: 0.028, longitudeDelta: 0.034))
    }
#endif

    var body: some View {
        Map(position: $cameraPosition) {
            if let userCoordinate, CLLocationCoordinate2DIsValid(userCoordinate) {
                Annotation(languageSettings.localized(english: "My location", traditionalChinese: "我的位置"), coordinate: userCoordinate) {
                    Circle()
                        .fill(SaveInkPalette.accent)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(SaveInkPalette.paper, lineWidth: 2))
                }
                .annotationTitles(.hidden)
            }

            if showsRoute, let route = routeState.route, route.points.count >= 2 {
                MapPolyline(coordinates: route.points)
                    .stroke(SaveInkPalette.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }

#if SAVVY_MAIN_APP && SAVVY_PUBLIC_DISCOVERY_BACKEND
            if publicVenues != nil {
                ForEach(pocketPublicGroups) { group in
                    let place = group.venues[0].place
                    let coord = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
                    Annotation(place.name, coordinate: coord, anchor: .bottom) {
                        Button {
                            onPublicSelect?(group)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "text.bubble.fill")
                                    .font(.caption2.weight(.semibold))
                                if group.venues.count > 1 {
                                    Text("\(group.venues.count)")
                                        .font(.caption2.weight(.bold))
                                }
                            }
                            .foregroundStyle(SaveInkPalette.paper)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(SaveInkPalette.ink, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .annotationTitles(.hidden)
                }
            }
#endif

            if !visibleDiscoveryPins.isEmpty {
                let isChinese = languageSettings.language == .traditionalChinese
                ForEach(visibleDiscoveryPins) { resolved in
                    if let coordinate = SaveInkDiscoveryMatcher.mapCoordinate(for: resolved.place) {
                        let title = resolved.place.displayName(chinese: isChinese)
                        Annotation(title, coordinate: coordinate, anchor: .bottom) {
                            Button {
                                onDiscoverySelect?(resolved)
                            } label: {
                                SaveInkDiscoveryPin(
                                    sourceCount: resolved.effectiveSourceCount,
                                    hasEnglishConsensus: resolved.consensus.hasEnglishConsensus
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(title)
                            .accessibilityIdentifier("ink.map.discovery.\(resolved.place.savvyPlaceId)")
                        }
                        .annotationTitles(.hidden)
                    }
                }
            }

            ForEach(pins) { pin in
                Annotation(pin.name, coordinate: pin.coordinate, anchor: .bottom) {
                    Button {
                        onSelect(pin.id)
                    } label: {
                        VStack(spacing: 2) {
                            SaveInkMapPin(visited: pin.visited)
                                .frame(width: 24, height: 30)
                            Text(pin.name)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(SaveInkPalette.ink)
                                .lineLimit(1)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(SaveInkPalette.paper.opacity(0.92), in: Capsule())
                                .overlay(Capsule().stroke(SaveInkPalette.ink.opacity(0.25), lineWidth: 0.8))
                        }
                    }
                    .buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .all, showsTraffic: false))
        .onMapCameraChange(frequency: .onEnd) { context in
            onDiscoveryViewport?(context.region)
#if SAVVY_MAIN_APP && SAVVY_PUBLIC_DISCOVERY_BACKEND
            reportPublicViewport(context.region)
#endif
        }
        .overlay(alignment: .bottomTrailing) {
            if let travelLabel {
                Text(travelLabel)
                    .font(SaveInkType.minimum)
                    .foregroundStyle(SaveInkPalette.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(SaveInkPalette.paper))
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: focusPlaceID == nil && !showsRoute ? 360 : 190)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(focusPlaceID == nil ? "ink.home.map" : "ink.place.map")
        .accessibilityLabel(mapAccessibilityLabel)
        .onAppear { fitIfNeeded() }
        .onChange(of: cameraToken) { _, _ in fitIfNeeded() }
        .onChange(of: focusPlaceID) { _, _ in fitIfNeeded(force: true) }
        .task(id: routeToken) { await loadRoute() }
    }

    private var mapAccessibilityLabel: String {
        if focusPlaceID != nil {
            return languageSettings.localized(english: "Walking map", traditionalChinese: "步行地圖")
        }
#if SAVVY_MAIN_APP && SAVVY_PUBLIC_DISCOVERY_BACKEND
        if publicVenues != nil {
            return languageSettings.localized(english: "Explore public posts map", traditionalChinese: "公開貼文探索地圖")
        }
#endif
        return languageSettings.localized(english: "Saved places map", traditionalChinese: "已存地點地圖")
    }

#if SAVVY_MAIN_APP && SAVVY_PUBLIC_DISCOVERY_BACKEND
    private func reportPublicViewport(_ region: MKCoordinateRegion) {
        if let viewport = LivePublicDiscoveryViewport.mapRegion(
            latitude: region.center.latitude, longitude: region.center.longitude,
            latitudeSpan: region.span.latitudeDelta, longitudeSpan: region.span.longitudeDelta
        ) { onPublicViewport?(viewport) }
    }
#endif

    private var cameraToken: String {
        let points = pins.map { "\($0.coordinate.latitude),\($0.coordinate.longitude)" }
        let user = userCoordinate.map { "\($0.latitude),\($0.longitude)" } ?? ""
        return ((focusPlaceID ?? "all") + "|" + points.joined(separator: ";") + "|" + user)
    }

    private var routeToken: String {
        guard showsRoute, let place = focused, let shop = Self.coordinate(of: place) else { return "" }
        let user = userCoordinate.map { "\($0.latitude),\($0.longitude)" } ?? ""
        return "\(place.id)|\(shop.latitude),\(shop.longitude)|\(user)"
    }

    private var travelLabel: String? {
        guard showsRoute, let place = focused else { return nil }
        if let route = routeState.route {
            let minutes = SaveInkPlaceCatalog.minutes(fromTravelTime: route.seconds)
            return languageSettings.localized(english: "\(minutes) min walk · \(SaveInkClock.distance(route.meters))", traditionalChinese: "步行 \(minutes) 分・\(SaveInkClock.distance(route.meters))")
        }
        if let minutes = place.walkMinutes {
            let distance = place.distanceMeters.map(SaveInkClock.distance) ?? ""
            return distance.isEmpty ? languageSettings.localized(english: "\(minutes) min walk", traditionalChinese: "步行 \(minutes) 分") : languageSettings.localized(english: "\(minutes) min walk · \(distance)", traditionalChinese: "步行 \(minutes) 分・\(distance)")
        }
        return nil
    }

    private func fitIfNeeded(force: Bool = false) {
        guard force || !hasFittedInitialCamera else { return }
        var region = SaveInkMapCamera.region(
            around: pins.map(\.coordinate), user: userCoordinate,
            focused: focused.flatMap(Self.coordinate(of:))
        )
        if region == nil, onDiscoveryViewport != nil {
            region = Self.defaultDiscoverySeedRegion
        }
#if SAVVY_MAIN_APP && SAVVY_PUBLIC_DISCOVERY_BACKEND
        if region == nil, onPublicViewport != nil { region = publicMapSeedRegion }
#endif
        if let region {
            cameraPosition = .region(region)
            hasFittedInitialCamera = true
            onDiscoveryViewport?(region)
#if SAVVY_MAIN_APP && SAVVY_PUBLIC_DISCOVERY_BACKEND
            reportPublicViewport(region)
#endif
        }
    }

    private func loadRoute() async {
        await routeState.refresh {
            guard showsRoute, let user = userCoordinate, let place = focused, let shop = Self.coordinate(of: place) else { return nil }
            guard let path = await SaveInkMapKitLookup.walkingRoute(from: user, to: shop) else { return nil }
            let count = path.polyline.pointCount
            guard count >= 2 else { return nil }
            let pointer = path.polyline.points()
            return SaveInkMapRoute(
                points: (0..<count).map { pointer[$0].coordinate },
                seconds: path.expectedTravelTime,
                meters: path.distance
            )
        }
    }

    private static func coordinate(of place: SaveInkPlace) -> CLLocationCoordinate2D? {
        guard let latitude = place.shopLatitude, let longitude = place.shopLongitude else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        guard coordinate.latitude != 0 || coordinate.longitude != 0 else { return nil }
        return coordinate
    }

    private struct Pin: Identifiable {
        var id: String
        var name: String
        var visited: Bool
        var coordinate: CLLocationCoordinate2D
    }
}

enum SaveInkAppleMaps {
    static func canOpen(_ place: SaveInkPlace) -> Bool {
        coordinate(of: place) != nil
    }

    static func open(_ place: SaveInkPlace) {
        guard let coordinate = coordinate(of: place) else { return }
        open(coordinate: coordinate, name: place.name)
    }

    static func open(coordinate: CLLocationCoordinate2D, name: String) {
        guard CLLocationCoordinate2DIsValid(coordinate),
              coordinate.latitude != 0 || coordinate.longitude != 0 else { return }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking
        ])
    }

    private static func coordinate(of place: SaveInkPlace) -> CLLocationCoordinate2D? {
        guard let latitude = place.shopLatitude, let longitude = place.shopLongitude else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        guard latitude != 0 || longitude != 0 else { return nil }
        return coordinate
    }
}

private struct SaveInkMapPin: View {
    var visited = false

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let head = Path { path in
                path.addEllipse(in: CGRect(x: width * 0.12, y: 0, width: width * 0.76, height: width * 0.76))
            }
            ZStack {
                if visited {
                    head.fill(SaveInkPalette.ink)
                }
                Path { path in
                    path.addEllipse(in: CGRect(x: width * 0.12, y: 0, width: width * 0.76, height: width * 0.76))
                    path.move(to: CGPoint(x: width * 0.5, y: width * 0.7))
                    path.addLine(to: CGPoint(x: width * 0.5, y: proxy.size.height))
                }
                .stroke(SaveInkPalette.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
    }
}

/// Monochrome ink-notebook marker for Savvy Explore discovery places, visually distinct from saved pins.
struct SaveInkDiscoveryPin: View {
    let sourceCount: Int
    let hasEnglishConsensus: Bool

    private var isReviewed: Bool {
        sourceCount > 0 || hasEnglishConsensus
    }

    var body: some View {
        Group {
            if isReviewed {
                VStack(spacing: 0) {
                    HStack(spacing: 3) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9, weight: .bold))
                        if sourceCount > 0 {
                            Text("\(sourceCount)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(SaveInkPalette.paper)
                    .padding(.horizontal, sourceCount > 0 ? 7 : 6)
                    .frame(height: 22)
                    .background(SaveInkPalette.ink, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(SaveInkPalette.paper, lineWidth: 1.5)
                    )
                    Circle()
                        .fill(SaveInkPalette.ink)
                        .frame(width: 4, height: 4)
                        .overlay(Circle().stroke(SaveInkPalette.paper, lineWidth: 0.8))
                }
                .shadow(color: SaveInkPalette.ink.opacity(0.18), radius: 2, y: 1)
            } else {
                ZStack {
                    Circle()
                        .fill(SaveInkPalette.paper)
                        .frame(width: 16, height: 16)
                    Circle()
                        .stroke(
                            SaveInkPalette.inkSub,
                            style: StrokeStyle(lineWidth: 1.4, dash: [3, 2])
                        )
                        .frame(width: 16, height: 16)
                    Circle()
                        .fill(SaveInkPalette.ink)
                        .frame(width: 5, height: 5)
                }
                .shadow(color: SaveInkPalette.ink.opacity(0.14), radius: 1.5, y: 1)
            }
        }
        .frame(minWidth: 32, minHeight: 32)
        .contentShape(Rectangle())
    }
}

/// O(S + D) deduplication and coordinate-invariant guards for Savvy Explore map discovery.
///
/// Invariants:
/// 1. **MapKit coordinate invariant**: Apple MapKit (`Map` / `MKMapItem`) ALWAYS receives WGS-84
///    (`canonicalWgs84`) globally (TW, HK_MO, GLOBAL, and CN_MAINLAND; Apple Maps applies GCJ-02
///    shifting internally on CN tiles — passing `displayGcj02` to MapKit double-shifts pins ~500 m).
/// 2. **Amap coordinate invariant**: Only `CN_MAINLAND` places may expose `displayGcj02` for Amap
///    deep links (`TW`/`HK_MO`/`GLOBAL` strictly never use GCJ-02).
/// 3. **Saved-pin precedence**: Any discovery place matching a saved notebook place by case-insensitive
///    stable UUID / `savvyPlaceId` / `aliasIDs`, normalized multilingual name (within 3 km when located),
///    or 45 m proximity + overlapping name is excluded via O(1) hash + antimeridian/high-latitude-safe
///    0.001° spatial grid lookups (zero O(N²) scan).
@MainActor
enum SaveInkDiscoveryMatcher {
    private static let lngCellMin: Int64 = -180_000
    private static let lngCellSpan: Int64 = 360_000

    private struct SavedEntry {
        let place: SaveInkPlace
        let normalizedName: String
        let coord: (lat: Double, lng: Double)?
    }

    /// Reusable O(1) lookup index over saved notebook places: lowercased ID map, normalized-name map,
    /// and 0.001° (~111 m lat) spatial grid. Cached across pan/zoom frames while `savedPlaces` is unchanged.
    struct SavedIndex {
        private let byID: [String: SaveInkPlace]
        private let byName: [String: [SavedEntry]]
        private let byCell: [Int64: [SavedEntry]]

        init(_ savedPlaces: [SaveInkPlace]) {
            var idMap: [String: SaveInkPlace] = [:]
            var nameMap: [String: [SavedEntry]] = [:]
            var cellMap: [Int64: [SavedEntry]] = [:]
            idMap.reserveCapacity(savedPlaces.count * 2)
            nameMap.reserveCapacity(savedPlaces.count)

            for place in savedPlaces {
                idMap[place.id.lowercased()] = place
                for alias in place.aliasIDs { idMap[alias.lowercased()] = place }

                let normalized = CanonicalSocialConsensusStore.normalizedMatchKey(place.name)
                let coord = SaveInkDiscoveryMatcher.validCoord(lat: place.shopLatitude, lng: place.shopLongitude)
                let entry = SavedEntry(place: place, normalizedName: normalized, coord: coord)
                if !normalized.isEmpty {
                    nameMap[normalized, default: []].append(entry)
                }
                if let coord {
                    cellMap[SaveInkDiscoveryMatcher.cellKey(lat: coord.lat, lng: coord.lng), default: []].append(entry)
                }
            }

            self.byID = idMap
            self.byName = nameMap
            self.byCell = cellMap
        }

        func match(for record: CanonicalPlaceRecord) -> SaveInkPlace? {
            if let hit = byID[SaveInkDiscoveryMatcher.stableSavedID(for: record.savvyPlaceId).lowercased()]
                ?? byID[record.savvyPlaceId.lowercased()] {
                return hit
            }

            let recordKeys = SaveInkDiscoveryMatcher.candidateNameKeys(for: record)
            let recCoord = record.canonicalWgs84
            let hasValidCoord = recCoord.isValid

            // 1. O(1) normalized-name lookup
            for key in recordKeys {
                guard let bucket = byName[key] else { continue }
                for entry in bucket {
                    guard let savedCoord = entry.coord, hasValidCoord else { return entry.place }
                    if SaveInkDiscoveryMatcher.approxMetersSquared(
                        lat1: savedCoord.lat, lng1: savedCoord.lng,
                        lat2: recCoord.lat, lng2: recCoord.lng
                    ) <= 3_000 * 3_000 {
                        return entry.place
                    }
                }
            }

            // 2. O(1) spatial grid neighborhood lookup (<= 45 m with name overlap; wraps ±180° & scales for high lat)
            guard hasValidCoord, !byCell.isEmpty else { return nil }
            let baseLatCell = Int64(floor(recCoord.lat * 1_000))
            let baseLngCell = SaveInkDiscoveryMatcher.wrapLngCell(Int64(floor(recCoord.lng * 1_000)))
            let metersPerLngCell = max(111.32 * cos(recCoord.lat * (.pi / 180.0)), 1.0)
            let lngRadius = min(max(Int64(1), Int64(ceil(45.0 / metersPerLngCell))), 12)

            for dLat in Int64(-1)...Int64(1) {
                for dLng in -lngRadius...lngRadius {
                    let key = SaveInkDiscoveryMatcher.packCell(
                        latCell: baseLatCell &+ dLat,
                        lngCell: SaveInkDiscoveryMatcher.wrapLngCell(baseLngCell &+ dLng)
                    )
                    guard let bucket = byCell[key] else { continue }
                    for entry in bucket {
                        guard let savedCoord = entry.coord else { continue }
                        guard SaveInkDiscoveryMatcher.approxMetersSquared(
                            lat1: savedCoord.lat, lng1: savedCoord.lng,
                            lat2: recCoord.lat, lng2: recCoord.lng
                        ) <= 45 * 45 else { continue }
                        if SaveInkDiscoveryMatcher.namesOverlap(entry.normalizedName, recordKeys) {
                            return entry.place
                        }
                    }
                }
            }
            return nil
        }
    }

    static func stableSavedID(for savvyPlaceId: String) -> String {
        CanonicalSocialConsensusStore.stableSavedPlaceID(for: savvyPlaceId)
    }

    /// Validated WGS-84 coordinate for Apple MapKit rendering and directions.
    static func mapCoordinate(for record: CanonicalPlaceRecord) -> CLLocationCoordinate2D? {
        guard record.canonicalWgs84.isValid else { return nil }
        let coord = record.canonicalWgs84.clCoordinate
        guard CLLocationCoordinate2DIsValid(coord) else { return nil }
        return coord
    }

    /// Validated GCJ-02 coordinate strictly for Mainland China Amap deep links (nil outside CN_MAINLAND).
    static func amapCoordinate(for record: CanonicalPlaceRecord) -> CanonicalCoordinate? {
        guard record.isMainlandChina, let gcj = record.displayGcj02, gcj.isValid else { return nil }
        return gcj
    }

    /// Single-record lookup without constructing hash/grid dictionaries (fast path for detail sheet).
    static func matchingSavedPlace(
        for record: CanonicalPlaceRecord,
        in savedPlaces: [SaveInkPlace]
    ) -> SaveInkPlace? {
        guard !savedPlaces.isEmpty else { return nil }
        let targetIDs: Set<String> = [
            stableSavedID(for: record.savvyPlaceId).lowercased(),
            record.savvyPlaceId.lowercased()
        ]
        for place in savedPlaces {
            if targetIDs.contains(place.id.lowercased())
                || place.aliasIDs.contains(where: { targetIDs.contains($0.lowercased()) }) {
                return place
            }
        }
        let recordKeys = candidateNameKeys(for: record)
        let recCoord = record.canonicalWgs84
        let hasValidCoord = recCoord.isValid
        for place in savedPlaces {
            let savedKey = CanonicalSocialConsensusStore.normalizedMatchKey(place.name)
            let savedCoord = validCoord(lat: place.shopLatitude, lng: place.shopLongitude)
            if !savedKey.isEmpty, recordKeys.contains(savedKey) {
                guard let savedCoord, hasValidCoord else { return place }
                if approxMetersSquared(lat1: savedCoord.lat, lng1: savedCoord.lng, lat2: recCoord.lat, lng2: recCoord.lng) <= 3_000 * 3_000 {
                    return place
                }
            }
            if let savedCoord, hasValidCoord,
               approxMetersSquared(lat1: savedCoord.lat, lng1: savedCoord.lng, lat2: recCoord.lat, lng2: recCoord.lng) <= 45 * 45,
               namesOverlap(savedKey, recordKeys) {
                return place
            }
        }
        return nil
    }

    static func deduplicated(
        _ discovery: [ResolvedPlaceConsensus],
        against savedPlaces: [SaveInkPlace],
        limit: Int
    ) -> [ResolvedPlaceConsensus] {
        let index = savedPlaces.isEmpty ? nil : SavedIndex(savedPlaces)
        return deduplicated(discovery, using: index, limit: limit)
    }

    static func deduplicated(
        _ discovery: [ResolvedPlaceConsensus],
        using savedIndex: SavedIndex?,
        limit: Int
    ) -> [ResolvedPlaceConsensus] {
        guard limit > 0, !discovery.isEmpty else { return [] }
        var seenIDs = Set<String>()
        seenIDs.reserveCapacity(min(limit, discovery.count))
        var result: [ResolvedPlaceConsensus] = []
        result.reserveCapacity(min(limit, discovery.count))

        for item in discovery {
            let record = item.place
            guard mapCoordinate(for: record) != nil else { continue }
            guard seenIDs.insert(record.savvyPlaceId).inserted else { continue }
            if let savedIndex, savedIndex.match(for: record) != nil { continue }
            result.append(item)
            if result.count >= limit { break }
        }
        return result
    }

    private static func validCoord(lat: Double?, lng: Double?) -> (lat: Double, lng: Double)? {
        guard let lat, let lng,
              lat.isFinite, lng.isFinite,
              (-90...90).contains(lat), (-180...180).contains(lng),
              lat != 0 || lng != 0 else { return nil }
        return (lat, lng)
    }

    private static func namesOverlap(_ savedKey: String, _ recordKeys: Set<String>) -> Bool {
        if savedKey.isEmpty || recordKeys.isEmpty { return true }
        return recordKeys.contains { key in
            key.count >= 2 && (savedKey.contains(key) || key.contains(savedKey))
        }
    }

    private static func cellKey(lat: Double, lng: Double) -> Int64 {
        packCell(latCell: Int64(floor(lat * 1_000)), lngCell: wrapLngCell(Int64(floor(lng * 1_000))))
    }

    private static func wrapLngCell(_ raw: Int64) -> Int64 {
        let offset = (raw &- lngCellMin) % lngCellSpan
        return (offset < 0 ? offset &+ lngCellSpan : offset) &+ lngCellMin
    }

    private static func packCell(latCell: Int64, lngCell: Int64) -> Int64 {
        (latCell &<< 32) ^ (lngCell & 0xFFFF_FFFF)
    }

    /// Allocation-free antimeridian-safe equirectangular squared distance in m².
    private static func approxMetersSquared(lat1: Double, lng1: Double, lat2: Double, lng2: Double) -> Double {
        let dLat = (lat2 - lat1) * 111_320.0
        var rawDLng = lng2 - lng1
        if rawDLng > 180.0 { rawDLng -= 360.0 }
        else if rawDLng < -180.0 { rawDLng += 360.0 }
        let midLatRad = ((lat1 + lat2) * 0.5) * (.pi / 180.0)
        let dLng = rawDLng * 111_320.0 * cos(midLatRad)
        return dLat * dLat + dLng * dLng
    }

    private static func candidateNameKeys(for record: CanonicalPlaceRecord) -> Set<String> {
        var keys = Set<String>()
        let add: (String?) -> Void = { raw in
            guard let raw else { return }
            let key = CanonicalSocialConsensusStore.normalizedMatchKey(raw)
            if !key.isEmpty { keys.insert(key) }
        }
        add(record.canonicalName)
        add(record.localizedNames?.zhHant)
        add(record.localizedNames?.zhHans)
        add(record.localizedNames?.en)
        if let aliases = record.aliases {
            for alias in aliases { add(alias) }
        }
        return keys
    }
}
