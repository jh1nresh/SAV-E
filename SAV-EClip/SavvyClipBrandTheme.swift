import StoreKit
import SwiftUI
import UIKit

/// Savvy Editorial v2 visual system for the App Clip (`SAVEClip`).
///
/// Adaptive across Light (Sakura Blush `#FDEBF2` canvas, `#1C1719` obsidian ink, `#F26B7E` coral)
/// and Dark (Warm Obsidian `#181416` canvas, `#F6F1F3` pearl ink, `#FF7B8E` coral), paired with
/// Zero-Ad Consensus Emerald and translucent iOS Liquid Glass overlays over real photography.
enum SavvyClipBrandUI {
    // Editorial v2 adaptive palette
    static let canvas = Color(clipLight: "FDEBF2", clipDark: "181416")
    static let surface = Color(clipLight: "FFFAFD", clipDark: "241E22")
    static let soft = Color(clipLight: "FCDDEA", clipDark: "33272D")
    static let ink = Color(clipLight: "1C1719", clipDark: "F6F1F3")
    static let muted = Color(clipLight: "61516E", clipDark: "B8ADB3")
    static let coral = Color(clipLight: "F26B7E", clipDark: "FF7B8E")

    // High-contrast editorial CTA (obsidian in Light, pearl in Dark)
    static let ctaFill = Color(clipLight: "1C1719", clipDark: "F6F1F3")
    static let ctaInk = Color(clipLight: "FFFFFF", clipDark: "181416")

    // Core Savvy brand indigo / lavender accents
    static let brand = Color(clipLight: "4F43B9", clipDark: "8481F5")
    static let accent = Color(clipLight: "4F43B9", clipDark: "B6ACFF")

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

    // Semantic status tints
    static let warningInk = Color(clipLight: "8A4B08", clipDark: "FFD580")
    static let warningSurface = Color(clipLight: "FFF4DE", clipDark: "3D2B14")
    static let errorInk = Color(clipLight: "B42318", clipDark: "FCA5A5")
    static let errorSurface = Color(clipLight: "FEECEB", clipDark: "431C26")
}

/// Native SF Pro Rounded typography ladder — Dynamic Type safe across all sizes.
enum SavvyClipBrandType {
    static let display = Font.system(.title, design: .rounded, weight: .black)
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
    static let screenMargin: CGFloat = 22
    static let planRadius: CGFloat = 20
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

// MARK: - Editorial Photo Helpers

/// Tall multi-stop feathered dissolve from full-bleed photography into the adaptive canvas.
struct SavvyClipHeroFeatheredFade: View {
    var height: CGFloat = 136

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: SavvyClipBrandUI.canvas.opacity(0.0), location: 0.0),
                .init(color: SavvyClipBrandUI.canvas.opacity(0.18), location: 0.28),
                .init(color: SavvyClipBrandUI.canvas.opacity(0.62), location: 0.62),
                .init(color: SavvyClipBrandUI.canvas.opacity(0.94), location: 0.86),
                .init(color: SavvyClipBrandUI.canvas, location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Editorial real-photograph card with crisp gallery mat & natural drop shadow.
struct SavvyClipFramedPhoto: View {
    let imageName: String
    var cornerRadius: CGFloat = 18
    var borderWidth: CGFloat = 3

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Image(imageName)
            .resizable()
            .scaledToFill()
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(Color.white.opacity(0.92), lineWidth: borderWidth)
            )
            .shadow(color: .black.opacity(0.24), radius: 18, x: 0, y: 10)
            .accessibilityHidden(true)
    }
}

/// Compact emerald Zero-Ad Consensus shield pill matching `UnbiasedConsensusView`.
struct SavvyClipZeroAdPill: View {
    let language: SavvyClipLanguage

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 10, weight: .bold))
            Text(language.localized(
                english: "Zero-Ad Consensus",
                traditionalChinese: "無業配共識"
            ))
            .font(SavvyClipBrandType.caption2)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(SavvyClipBrandUI.consensusInk)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(SavvyClipBrandUI.consensusSurface, in: Capsule())
        .overlay(
            Capsule().strokeBorder(SavvyClipBrandUI.consensusStroke, lineWidth: 1)
        )
    }
}

// MARK: - Translucent Liquid Glass Floating Chrome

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
        Group {
            if reduceTransparency {
                content
                    .background(SavvyClipBrandUI.surface.opacity(0.95), in: shape)
            } else {
                content
                    .background(.ultraThinMaterial, in: shape)
            }
        }
        .overlay(
            shape.strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
        )
    }
}

extension View {
    func savvyClipGlassControl<S: InsettableShape>(in shape: S) -> some View {
        modifier(SavvyClipGlassSurfaceModifier(shape: shape))
    }
}

// MARK: - High-Contrast Editorial Primary CTA

struct SavvyClipPrimaryCTAButton: View {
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
                        .tint(SavvyClipBrandUI.ctaInk)
                }

                Text(title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(SavvyClipBrandUI.ctaInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                if !isLoading, let trailingSymbol {
                    Image(systemName: trailingSymbol)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(SavvyClipBrandUI.ctaInk.opacity(0.9))
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, minHeight: SavvyClipBrandLayout.ctaHeight)
            .background(SavvyClipBrandUI.ctaFill, in: Capsule())
            .shadow(color: .black.opacity(0.16), radius: 14, x: 0, y: 6)
            .contentShape(Capsule())
        }
        .buttonStyle(SavvyClipPressButtonStyle(reduceMotion: reduceMotion))
        .disabled(isDisabled || isLoading)
        .opacity(isDisabled ? 0.5 : 1)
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
