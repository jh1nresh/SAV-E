import StoreKit
import SwiftUI
import UIKit

/// Current Savvy visual system for the App Clip (`SAVEClip`), mirroring `SaveBrandUI`
/// (Sakura Blush / Indigo in Light, Deep Plum / Lavender in Dark) plus Zero-Ad Consensus
/// Emerald and Private Gallery midnight framing.
///
/// Always adaptive across Light and Dark modes without locking color scheme.
enum SavvyClipBrandUI {
    private static let pinkHex = "FCDDEA"
    private static let indigoHex = "4F43B9"
    private static let plumHex = "231835"
    private static let lavenderHex = "8481F5"

    static let brand = Color(clipLight: indigoHex, clipDark: lavenderHex)
    static let ink = Color(clipLight: plumHex, clipDark: "F1EAFD")
    static let muted = Color(clipLight: "61516E", clipDark: "C8BCDB")
    static let canvas = Color(clipLight: "FDEBF2", clipDark: plumHex)
    static let surface = Color(clipLight: "FFFAFD", clipDark: "302343")
    static let soft = Color(clipLight: pinkHex, clipDark: "3D2C55")
    static let accent = Color(clipLight: indigoHex, clipDark: "B6ACFF")
    static let action = brand
    static let actionInk = Color(clipLight: pinkHex, clipDark: plumHex)
    static let darkTabFill = Color(clipHex: "59489D")

    // Zero-Ad Consensus Emerald (matches UnbiasedConsensusView)
    static let consensusInk = Color(clipLight: "177045", clipDark: "B8F5CC")
    static let consensusSurface = Color(clipLight: "DEF5E8", clipDark: "1A4733")
    static let consensusStroke = Color(
        uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 0.45, green: 0.85, blue: 0.62, alpha: 0.45)
            }
            return UIColor(red: 0.14, green: 0.50, blue: 0.32, alpha: 0.28)
        }
    )

    // Private Gallery Wall midnight framing + Mosey stamp accents
    static let galleryNight = Color(clipHex: "0F172E")
    static let galleryFrame = Color(clipHex: "1C2744")
    static let stampBrass = Color(clipHex: "F0C457")
    static let stampCobalt = Color(clipHex: "386BD6")
    static let stampCrimson = Color(clipHex: "D6382E")

    // Semantic status tints
    static let warningInk = Color(clipLight: "8A4B08", clipDark: "FFD580")
    static let warningSurface = Color(clipLight: "FFF4DE", clipDark: "3D2B14")
    static let errorInk = Color(clipLight: "B42318", clipDark: "FCA5A5")
    static let errorSurface = Color(clipLight: "FEECEB", clipDark: "431C26")
}

/// Native SF Pro Rounded typography ladder — Dynamic Type safe across all sizes.
enum SavvyClipBrandType {
    static let hero = Font.system(.largeTitle, design: .rounded, weight: .black)
    static let title = Font.system(.title2, design: .rounded, weight: .bold)
    static let title3 = Font.system(.title3, design: .rounded, weight: .bold)
    static let headline = Font.system(.headline, design: .rounded, weight: .bold)
    static let body = Font.system(.body, design: .rounded)
    static let subheadline = Font.system(.subheadline, design: .rounded)
    static let subheadlineSemibold = Font.system(.subheadline, design: .rounded, weight: .semibold)
    static let caption = Font.system(.caption, design: .rounded, weight: .semibold)
    static let caption2 = Font.system(.caption2, design: .rounded, weight: .semibold)
}

enum SavvyClipBrandLayout {
    static let screenMargin: CGFloat = 20
    static let cardRadius: CGFloat = 24
    static let planRadius: CGFloat = 20
    static let innerRadius: CGFloat = 16
    static let minTap: CGFloat = 44
    static let ctaHeight: CGFloat = 54
}

@MainActor
enum SavvyClipHaptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func stamp() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

// MARK: - Brand Wordmark & Badges

/// Clean SF Pro Rounded Savvy wordmark rendered in `SavvyClipBrandUI.brand` without
/// bundling extra bitmap assets in the 15 MB App Clip target.
struct SavvyClipWordmarkView: View {
    var showsProBadge: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(SavvyClipBrandUI.brand)
                    .frame(width: 28, height: 28)
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(SavvyClipBrandUI.actionInk)
            }
            .accessibilityHidden(true)

            Text("Savvy")
                .font(.system(size: 24, weight: .black, design: .rounded))
                .tracking(-0.4)
                .foregroundStyle(SavvyClipBrandUI.brand)
                .lineLimit(1)

            if showsProBadge {
                SavvyClipProBadge()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(showsProBadge ? "Savvy Pro" : "Savvy")
    }
}

struct SavvyClipProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.system(size: 11, weight: .black, design: .rounded))
            .tracking(1.0)
            .foregroundStyle(SavvyClipBrandUI.actionInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(SavvyClipBrandUI.brand, in: Capsule())
            .accessibilityHidden(true)
    }
}

struct SavvyClipZeroAdPill: View {
    let language: SavvyClipLanguage

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 11, weight: .bold))
            Text(language.localized(
                english: "Zero-Ad Consensus",
                traditionalChinese: "無業配共識"
            ))
            .font(SavvyClipBrandType.caption2)
            .lineLimit(1)
        }
        .foregroundStyle(SavvyClipBrandUI.consensusInk)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(SavvyClipBrandUI.consensusSurface, in: Capsule())
        .overlay(
            Capsule().strokeBorder(SavvyClipBrandUI.consensusStroke, lineWidth: 1)
        )
    }
}

// MARK: - Surface & Glass Modifiers

struct SavvyClipBrandCardModifier: ViewModifier {
    var cornerRadius: CGFloat = SavvyClipBrandLayout.cardRadius
    var isSelected: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(SavvyClipBrandUI.surface, in: shape)
            .overlay(
                shape.strokeBorder(
                    isSelected ? SavvyClipBrandUI.brand : SavvyClipBrandUI.ink.opacity(0.06),
                    lineWidth: isSelected ? 2 : 1
                )
            )
            .shadow(color: .black.opacity(0.075), radius: 18, x: 0, y: 6)
    }
}

struct SavvyClipGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency {
            content
                .glassEffect(.regular.interactive(!reduceMotion), in: shape)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(SavvyClipBrandUI.soft, in: shape)
            .overlay(
                shape.strokeBorder(SavvyClipBrandUI.ink.opacity(0.08), lineWidth: 1)
            )
    }
}

extension View {
    func savvyClipCard(
        cornerRadius: CGFloat = SavvyClipBrandLayout.cardRadius,
        isSelected: Bool = false
    ) -> some View {
        modifier(SavvyClipBrandCardModifier(cornerRadius: cornerRadius, isSelected: isSelected))
    }

    func savvyClipGlassControl<S: InsettableShape>(in shape: S) -> some View {
        modifier(SavvyClipGlassSurfaceModifier(shape: shape))
    }
}

// MARK: - Primary CTA Button

struct SavvyClipPrimaryCTAButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    var isLoading: Bool = false
    var isDisabled: Bool = false
    var trailingSymbol: String? = "arrow.right"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if isLoading {
                    ProgressView()
                        .tint(SavvyClipBrandUI.actionInk)
                }

                Text(title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(SavvyClipBrandUI.actionInk)
                    .multilineTextAlignment(.center)

                if !isLoading, let trailingSymbol {
                    Spacer(minLength: 4)
                    Image(systemName: trailingSymbol)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(SavvyClipBrandUI.actionInk)
                        .frame(width: 28, height: 28)
                        .background(
                            colorScheme == .dark
                                ? SavvyClipBrandUI.ink.opacity(0.12)
                                : Color.white.opacity(0.16),
                            in: Circle()
                        )
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: SavvyClipBrandLayout.ctaHeight)
            .background(SavvyClipBrandUI.action, in: Capsule())
            .shadow(color: SavvyClipBrandUI.brand.opacity(0.24), radius: 12, x: 0, y: 6)
            .contentShape(Capsule())
        }
        .buttonStyle(SavvyClipPressButtonStyle(reduceMotion: reduceMotion))
        .disabled(isDisabled || isLoading)
        .opacity(isDisabled ? 0.55 : 1)
    }
}

private struct SavvyClipPressButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78),
                value: configuration.isPressed
            )
    }
}

// MARK: - App Clip Full-App SKOverlay Presenter

/// Native App Store overlay (`SKOverlay.AppClipConfiguration`) for onboarding and paywall
/// full-app install handoff without touching `ClipContentView`.
struct SavvyClipAppOverlayHost: UIViewControllerRepresentable {
    @Binding var isPresented: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }

        switch context.coordinator.presentation.update(requested: isPresented, hasScene: scene != nil) {
        case .none:
            break
        case .present:
            guard let scene else { return }
            context.coordinator.scene = scene
            let overlay = SKOverlay(configuration: SKOverlay.AppClipConfiguration(position: .bottom))
            overlay.present(in: scene)
        case .dismiss:
            if let presentedScene = context.coordinator.scene {
                SKOverlay.dismiss(in: presentedScene)
            }
            context.coordinator.scene = nil
        }
    }

    static func dismantleUIViewController(_ controller: UIViewController, coordinator: Coordinator) {
        if let scene = coordinator.scene {
            SKOverlay.dismiss(in: scene)
        }
        coordinator.scene = nil
        _ = coordinator.presentation.update(requested: false, hasScene: false)
    }

    final class Coordinator {
        var presentation = ClipOverlayPresentationState()
        weak var scene: UIWindowScene?
    }
}

// MARK: - Color Hex Helpers

private extension Color {
    init(clipHex: String) {
        self.init(uiColor: UIColor(clipHex: clipHex))
    }

    init(clipLight: String, clipDark: String) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(clipHex: clipDark)
                : UIColor(clipHex: clipLight)
        })
    }
}

private extension UIColor {
    convenience init(clipHex: String) {
        let cleaned = clipHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
}
