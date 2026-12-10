import SwiftUI
import UIKit

/// Pure Edits Monochrome Light tokens for Savvy App Clip.
/// Catalog colors (`ClipCanvas` `#FFFFFF`, `ClipCard` `#F2F2F5`, `ClipInk` `#111111`,
/// `ClipMuted` `#6E6E73`, `ClipLine` `#E5E5EA`, `ClipCoral` `#FF4D6D`) stay light-locked.
enum ClipJournalPalette {
    static let canvas = Color("ClipCanvas")
    static let card = Color("ClipCard")
    static let paper = canvas
    static let ink = Color("ClipInk")
    static let muted = Color("ClipMuted")
    static let line = Color("ClipLine")
    static let kraft = Color("ClipKraft")
    static let coral = Color("ClipCoral")
    static let cream = Color("ClipCream")
    static let forest = Color("ClipForest")
    static let cardRadius: CGFloat = 16
    nonisolated static let strokeWidth: CGFloat = 0.5
}

enum ClipEditsPalette {
    static let canvas = Color(red: 1.0, green: 1.0, blue: 1.0)
    static let card = Color(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 245.0 / 255.0)
    static let ink = Color(red: 17.0 / 255.0, green: 17.0 / 255.0, blue: 17.0 / 255.0)
    static let muted = Color(red: 110.0 / 255.0, green: 110.0 / 255.0, blue: 115.0 / 255.0)
    static let hairline = Color(red: 229.0 / 255.0, green: 229.0 / 255.0, blue: 234.0 / 255.0)
    static let roseAccent = Color(red: 1.0, green: 77.0 / 255.0, blue: 109.0 / 255.0)
}

enum ClipJournalLayout {
    static let screenMargin: CGFloat = 20
    static let heroWidth: CGFloat = 393
    static let heroHeight: CGFloat = 360
    static let heroHeightRatio: CGFloat = 0.44
    static let heroMedallion: CGFloat = 112
    static let wordmarkHeight: CGFloat = 20
    static let wordmarkPlateHeight: CGFloat = 34
    static let chipHeight: CGFloat = 34
    static let avatar: CGFloat = 22
    static let cardPadding: CGFloat = 16
    static let minTap: CGFloat = 44
    static let buttonHeight: CGFloat = 54
    static let secondaryButtonHeight: CGFloat = 50
    static let buttonGap: CGFloat = 12
    static let buttonGroupBottom: CGFloat = 28
    static let stateCircle: CGFloat = 96
    static let stateBadge: CGFloat = 32
    static let stateTitleGap: CGFloat = 20
    static let stateBodyGap: CGFloat = 10
    static let stateBodyMaxWidth: CGFloat = 300
    static let stateTitleMaxWidth: CGFloat = 300
    static let namePointLatin: CGFloat = 28
    static let namePointCJK: CGFloat = 26
    static let listTitlePoint: CGFloat = 20
}

enum ClipJournalType {
    static func system(
        _ size: CGFloat,
        weight: UIFont.Weight,
        relativeTo style: Font.TextStyle
    ) -> Font {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        return Font(UIFontMetrics(forTextStyle: style.uiTextStyle).scaledFont(for: font))
    }
}

enum ClipDisplayType {
    /// Clean system SF Pro typography for place names, list titles, and state titles.
    static func title(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        ClipJournalType.system(size, weight: .bold, relativeTo: style)
    }

    static var placeName: Font {
        title(
            ClipCopy.usesCJK ? ClipJournalLayout.namePointCJK : ClipJournalLayout.namePointLatin,
            relativeTo: .title
        )
    }

    static var wordmark: Font {
        Font.system(size: 15, weight: .bold, design: .default)
    }
}

enum ClipCopy {
    static let supportedLanguageCodes = ["en", "zh-Hant", "zh-Hans", "ja", "ko"]

    static var resolvedLanguageCode: String {
        Bundle.preferredLocalizations(
            from: supportedLanguageCodes,
            forPreferences: Locale.preferredLanguages
        ).first ?? "en"
    }

    static var usesTraditionalChinese: Bool {
        resolvedLanguageCode == "zh-Hant"
    }

    static var usesCJK: Bool {
        switch resolvedLanguageCode {
        case "zh-Hant", "zh-Hans", "ja", "ko":
            return true
        default:
            return false
        }
    }

    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key)
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: String(localized: String.LocalizationValue(stringLiteral: key)), arguments: arguments)
    }
}

struct ClipWordmark: View {
    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(ClipEditsPalette.roseAccent)
                .frame(width: 6, height: 6)
            Text("Savvy")
                .font(ClipDisplayType.wordmark)
                .tracking(-0.3)
                .foregroundStyle(ClipEditsPalette.ink)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(height: ClipJournalLayout.wordmarkHeight, alignment: .center)
        .accessibilityHidden(true)
    }
}

struct ClipWordmarkPlate: View {
    var body: some View {
        ClipWordmark()
            .padding(.horizontal, 12)
            .frame(height: ClipJournalLayout.wordmarkPlateHeight)
            .background(ClipEditsPalette.canvas.opacity(0.96), in: Capsule())
            .overlay {
                Capsule()
                    .stroke(ClipEditsPalette.hairline, lineWidth: ClipJournalPalette.strokeWidth)
            }
            .shadow(color: ClipEditsPalette.ink.opacity(0.06), radius: 8, y: 2)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("clip.wordmark")
    }
}

struct ClipDisplayTitle: View {
    let text: String
    var pointSize: CGFloat = 24
    var relativeTo: Font.TextStyle = .title2
    var color: Color = ClipEditsPalette.ink
    var alignment: TextAlignment = .center
    var maxWidth: CGFloat = ClipJournalLayout.stateTitleMaxWidth
    var accessibilityID: String? = nil

    var body: some View {
        Text(text)
            .font(ClipDisplayType.title(pointSize, relativeTo: relativeTo))
            .tracking(-0.4)
            .foregroundStyle(color)
            .multilineTextAlignment(alignment)
            .lineLimit(3)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: maxWidth, alignment: frameAlignment)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(ClipOptionalAccessibilityID(accessibilityID))
    }

    private var frameAlignment: Alignment {
        switch alignment {
        case .leading: return .leading
        case .trailing: return .trailing
        default: return .center
        }
    }
}

private struct ClipOptionalAccessibilityID: ViewModifier {
    let identifier: String?

    init(_ identifier: String?) {
        self.identifier = identifier
    }

    func body(content: Content) -> some View {
        if let identifier, !identifier.isEmpty {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

/// Pure `#FFFFFF` Edits canvas (no dot grid).
struct ClipDottedBackground: View {
    var body: some View {
        ClipEditsPalette.canvas
    }
}

enum ClipStickerKind: String {
    case noodle, coffee, lantern, place, seal

    static func forHero(_ raw: String?) -> ClipStickerKind {
        let value = (raw ?? "").lowercased()
        if value.contains("cafe") || value.contains("coffee") || value.contains("咖啡") {
            return .coffee
        }
        if value.contains("food") || value.contains("restaurant") || value.contains("noodle")
            || value.contains("餐") || value.contains("麵") || value.contains("面") {
            return .noodle
        }
        return .place
    }

    var systemImage: String {
        switch self {
        case .noodle: return "fork.knife"
        case .coffee: return "cup.and.saucer.fill"
        case .lantern: return "sparkles"
        case .place: return "mappin.and.ellipse"
        case .seal: return "bookmark.fill"
        }
    }
}

struct ClipHeroSticker: View {
    let kind: ClipStickerKind

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(ClipEditsPalette.canvas)
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(ClipEditsPalette.hairline, lineWidth: ClipJournalPalette.strokeWidth)
            Image(systemName: kind.systemImage)
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(ClipEditsPalette.ink)
        }
        .frame(width: ClipJournalLayout.heroMedallion, height: ClipJournalLayout.heroMedallion)
        .shadow(color: ClipEditsPalette.ink.opacity(0.06), radius: 16, y: 6)
        .accessibilityHidden(true)
    }
}

struct ClipSharerChip: View {
    let name: String

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(ClipEditsPalette.card)
                Text(String(name.prefix(1)).uppercased())
                    .font(ClipJournalType.system(11, weight: .bold, relativeTo: .caption))
                    .foregroundStyle(ClipEditsPalette.ink)
            }
            .frame(width: ClipJournalLayout.avatar, height: ClipJournalLayout.avatar)
            Text(ClipCopy.format("clip.from", name))
                .font(ClipJournalType.system(13, weight: .semibold, relativeTo: .subheadline))
                .foregroundStyle(ClipEditsPalette.ink)
                .lineLimit(1)
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .frame(height: ClipJournalLayout.chipHeight)
        .background(ClipEditsPalette.canvas.opacity(0.96), in: Capsule())
        .overlay {
            Capsule()
                .stroke(ClipEditsPalette.hairline, lineWidth: ClipJournalPalette.strokeWidth)
        }
        .shadow(color: ClipEditsPalette.ink.opacity(0.06), radius: 8, y: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ClipCopy.format("clip.from", name))
        .accessibilityIdentifier("clip.sharer")
    }
}

/// Crisp Edits monochrome friend-note surface card (replaces tilted yellow washi tape).
struct ClipWashiNote: View {
    let text: String
    var attribution: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(ClipJournalType.system(15, weight: .regular, relativeTo: .body))
                .foregroundStyle(ClipEditsPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let attribution, !attribution.isEmpty {
                Text(ClipCopy.format("clip.noteBy", attribution))
                    .font(ClipJournalType.system(12, weight: .medium, relativeTo: .caption))
                    .foregroundStyle(ClipEditsPalette.muted)
                    .accessibilityIdentifier("clip.friendNote.by")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ClipEditsPalette.card,
            in: RoundedRectangle(cornerRadius: ClipJournalPalette.cardRadius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: ClipJournalPalette.cardRadius, style: .continuous)
                .stroke(ClipEditsPalette.hairline, lineWidth: ClipJournalPalette.strokeWidth)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clip.friendNote")
    }
}

private struct ClipEditsPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct ClipJournalPrimaryButton: View {
    let title: String
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(ClipJournalType.system(16, weight: .semibold, relativeTo: .headline))
                .foregroundStyle(ClipEditsPalette.canvas)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: ClipJournalLayout.buttonHeight)
                .background(ClipEditsPalette.ink, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(ClipEditsPressButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.48)
        .frame(minHeight: ClipJournalLayout.minTap)
    }
}

struct ClipJournalSecondaryButton: View {
    let title: String
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(ClipJournalType.system(16, weight: .semibold, relativeTo: .headline))
                .foregroundStyle(ClipEditsPalette.ink)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: ClipJournalLayout.secondaryButtonHeight)
                .background(ClipEditsPalette.card, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(ClipEditsPalette.hairline, lineWidth: ClipJournalPalette.strokeWidth)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(ClipEditsPressButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.48)
        .frame(minHeight: ClipJournalLayout.minTap)
    }
}

struct ClipListSaveCountTable: View {
    let counts: ClipListSaveCounts

    var body: some View {
        VStack(spacing: 0) {
            row(ClipCopy.string("clip.listSaved.row.new"), counts.newlySaved, highlight: false)
            Divider().overlay(ClipEditsPalette.hairline)
            row(ClipCopy.string("clip.listSaved.row.already"), counts.alreadySaved, highlight: false)
            Divider().overlay(ClipEditsPalette.hairline)
            row(ClipCopy.string("clip.listSaved.row.over"), counts.overCap, highlight: counts.overCap > 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(
            ClipEditsPalette.card,
            in: RoundedRectangle(cornerRadius: ClipJournalPalette.cardRadius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: ClipJournalPalette.cardRadius, style: .continuous)
                .stroke(ClipEditsPalette.hairline, lineWidth: ClipJournalPalette.strokeWidth)
        }
        .accessibilityIdentifier("clip.list.counts")
    }

    private func row(_ title: String, _ value: Int, highlight: Bool) -> some View {
        HStack {
            Text(title)
                .font(ClipJournalType.system(15, weight: .regular, relativeTo: .body))
                .foregroundStyle(highlight ? ClipEditsPalette.roseAccent : ClipEditsPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Text("\(value)")
                .font(ClipJournalType.system(16, weight: .semibold, relativeTo: .headline))
                .monospacedDigit()
                .foregroundStyle(highlight ? ClipEditsPalette.roseAccent : ClipEditsPalette.ink)
                .accessibilityIdentifier(highlight ? "clip.list.counts.over" : "clip.list.counts.value")
        }
        .padding(.vertical, 12)
    }
}

struct ClipStateIllustration: View {
    let sticker: ClipStickerKind
    let badge: String

    var body: some View {
        ZStack {
            Circle()
                .fill(ClipEditsPalette.card)
            Circle()
                .stroke(ClipEditsPalette.hairline, lineWidth: ClipJournalPalette.strokeWidth)
            Image(systemName: sticker.systemImage)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(ClipEditsPalette.ink)
        }
        .frame(width: ClipJournalLayout.stateCircle, height: ClipJournalLayout.stateCircle)
        .overlay(alignment: .topTrailing) {
            if !badge.isEmpty {
                ZStack {
                    Circle()
                        .fill(ClipEditsPalette.canvas)
                    Circle()
                        .stroke(ClipEditsPalette.hairline, lineWidth: 1)
                    if badge == "✕" {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(ClipEditsPalette.roseAccent)
                    } else {
                        Text(badge)
                            .font(ClipJournalType.system(14, weight: .bold, relativeTo: .headline))
                            .foregroundStyle(ClipEditsPalette.roseAccent)
                    }
                }
                .frame(width: ClipJournalLayout.stateBadge, height: ClipJournalLayout.stateBadge)
                .offset(x: 6, y: -4)
            }
        }
        .accessibilityHidden(true)
    }
}

struct ClipLoadingDots: View {
    var reduceMotion: Bool
    @State private var activeDot = 0

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { index in
                let isActive = !reduceMotion && activeDot == index
                Circle()
                    .fill(ClipEditsPalette.ink)
                    .frame(width: 7, height: 7)
                    .opacity(reduceMotion ? 0.55 : (isActive ? 0.92 : 0.24))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: activeDot)
            }
        }
        .task(id: reduceMotion) {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled else { break }
                activeDot = (activeDot + 1) % 3
            }
        }
        .accessibilityHidden(true)
    }
}

struct ClipMapsTextLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "map")
                    .font(.system(size: 14, weight: .semibold))
                Text(title)
                    .font(ClipJournalType.system(15, weight: .semibold, relativeTo: .subheadline))
            }
            .foregroundStyle(ClipEditsPalette.ink)
            .frame(maxWidth: .infinity, minHeight: ClipJournalLayout.secondaryButtonHeight)
            .background(ClipEditsPalette.card, in: Capsule())
            .overlay {
                Capsule()
                    .stroke(ClipEditsPalette.hairline, lineWidth: ClipJournalPalette.strokeWidth)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(ClipEditsPressButtonStyle())
        .frame(minHeight: ClipJournalLayout.minTap)
    }
}

struct ClipOwnedPhoto: View {
    let url: URL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        AsyncImage(
            url: url,
            transaction: Transaction(animation: reduceMotion ? nil : .easeOut(duration: 0.2))
        ) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            default:
                ClipEditsPalette.card
            }
        }
        .accessibilityHidden(true)
    }
}

struct ClipPageIndicator: View {
    let count: Int
    let current: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? ClipEditsPalette.ink : ClipEditsPalette.ink.opacity(0.22))
                    .frame(width: 5, height: index == current ? 16 : 5)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82), value: current)
        .padding(.vertical, 8)
        .padding(.horizontal, 5)
        .background(ClipEditsPalette.canvas.opacity(0.9), in: Capsule())
        .overlay {
            Capsule()
                .stroke(ClipEditsPalette.hairline, lineWidth: ClipJournalPalette.strokeWidth)
        }
        .accessibilityHidden(true)
    }
}

extension Font.TextStyle {
    var uiTextStyle: UIFont.TextStyle {
        if self == .largeTitle { return .largeTitle }
        if self == .title { return .title1 }
        if self == .title2 { return .title2 }
        if self == .title3 { return .title3 }
        if self == .headline { return .headline }
        if self == .subheadline { return .subheadline }
        if self == .callout { return .callout }
        if self == .footnote { return .footnote }
        if self == .caption { return .caption1 }
        if self == .caption2 { return .caption2 }
        return .body
    }
}
