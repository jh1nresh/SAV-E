import StoreKit
import SwiftUI

// MARK: - Live Policy Bridge (SAVEClip target)

extension SavvyClipPolicyConfig {
    /// Live commercial policy sourced directly from `SAV-EShared/SAVEProAccessPolicy.swift`
    /// without mutating any policy flag.
    static var live: SavvyClipPolicyConfig {
        SavvyClipPolicyConfig(
            freeSavedPlaceLimit: SAVEProAccessPolicy.freeSavedPlaceLimit,
            freeTrialDays: 7,
            showsAutomaticLaunchPaywall: SAVEProAccessPolicy.showsAutomaticLaunchPaywall,
            termsURL: SAVEProAccessPolicy.Legal.termsURL,
            privacyURL: SAVEProAccessPolicy.Legal.privacyURL
        )
    }
}

// MARK: - Post-Save Compact Half-Height Handoff Sheet (Apple HIG App Clip)

/// Compact post-save bottom sheet presented over the dimmed shared place after the user
/// taps `Save to Savvy`. Zero subscription clutter, zero billing matrix, zero credit-card
/// friction inside the ephemeral App Clip — guides cleanly to the full Savvy App via native
/// `SKOverlay.AppClipConfiguration(position: .bottom)`.
struct SavvyClipPaywallView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let place: SavvyClipSharedPlacePreview
    private let language: SavvyClipLanguage
    private let policy: SavvyClipPolicyConfig
    private let onGetApp: () -> Void
    private let onDone: () -> Void

    init(
        place: SavvyClipSharedPlacePreview = .featured,
        language: SavvyClipLanguage = SavvyClipLanguage.resolved(),
        policy: SavvyClipPolicyConfig = .live,
        onGetApp: @escaping () -> Void = {},
        onDone: @escaping () -> Void = {}
    ) {
        self.place = place
        self.language = language
        self.policy = policy
        self.onGetApp = onGetApp
        self.onDone = onDone
    }

    var body: some View {
        let sheetShape = UnevenRoundedRectangle(
            topLeadingRadius: 32,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: 32,
            style: .continuous
        )

        VStack(alignment: .leading, spacing: 16) {
            // Native sheet grabber handle
            Capsule()
                .fill(SavvyClipBrandUI.ink.opacity(0.18))
                .frame(width: 38, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
                .accessibilityHidden(true)

            // Saved confirmation header w/ real mini place thumbnail + coral checkmark
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    Color.clear
                        .frame(width: 52, height: 52)
                        .overlay {
                            Image(place.heroImageName)
                                .resizable()
                                .scaledToFill()
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.65), lineWidth: 1.5)
                        )

                    ZStack {
                        Circle()
                            .fill(SavvyClipBrandUI.coral)
                        Image(systemName: "checkmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 20, height: 20)
                    .overlay(Circle().strokeBorder(SavvyClipBrandUI.surface, lineWidth: 2))
                    .offset(x: 4, y: 4)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(SavvyClipHandoffCopy.savedPill(language: language))
                        .font(SavvyClipBrandType.caption)
                        .foregroundStyle(SavvyClipBrandUI.coralText)
                        .lineLimit(1)

                    Text(place.name)
                        .font(SavvyClipBrandType.headline)
                        .foregroundStyle(SavvyClipBrandUI.ink)
                        .lineLimit(1)

                    Text(place.districtCategory(language: language))
                        .font(SavvyClipBrandType.caption2)
                        .foregroundStyle(SavvyClipBrandUI.muted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("clipHandoff.savedBadge")

            // Crisp headline + 1-sentence value line (no billing matrix)
            VStack(alignment: .leading, spacing: 6) {
                Text(SavvyClipHandoffCopy.headline(language: language))
                    .font(SavvyClipBrandType.title)
                    .foregroundStyle(SavvyClipBrandUI.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("clipHandoff.headline")

                Text(SavvyClipHandoffCopy.valueLine(policy: policy, language: language))
                    .font(SavvyClipBrandType.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(SavvyClipBrandUI.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("clipHandoff.subtitle")
            }

            // Single high-contrast App Store SKOverlay CTA + whisper-clean Done button
            VStack(spacing: 4) {
                SavvyClipPrimaryCTAButton(
                    title: SavvyClipHandoffCopy.getAppCTA(language: language),
                    trailingSymbol: "arrow.down.app.fill",
                    action: onGetApp
                )
                .accessibilityIdentifier("clipHandoff.getAppButton")

                Button(action: onDone) {
                    Text(SavvyClipHandoffCopy.doneButton(language: language))
                        .font(SavvyClipBrandType.subheadlineSemibold)
                        .foregroundStyle(SavvyClipBrandUI.muted)
                        .frame(maxWidth: .infinity, minHeight: SavvyClipBrandLayout.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SavvyClipPressButtonStyle(reduceMotion: reduceMotion))
                .accessibilityIdentifier("clipHandoff.doneButton")
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .background {
            sheetShape
                .fill(SavvyClipBrandUI.surface)
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            sheetShape
                .strokeBorder(SavvyClipBrandUI.ink.opacity(0.08), lineWidth: 1)
                .ignoresSafeArea(edges: .bottom)
        }
        .shadow(color: .black.opacity(0.22), radius: 28, x: 0, y: -8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clipHandoff.sheet")
    }
}

// MARK: - DEBUG QA Host View (for SAV-EClipApp.swift wiring)

#if DEBUG
/// Lightweight QA host wired by `SAV-EClipApp.swift` when `--qa-clip-*` arguments are passed.
struct SavvyClipQALaunchView: View {
    let mode: SavvyClipQALaunchMode

    var body: some View {
        switch mode {
        case .instantPlace(let showsHandoffSheet, let language):
            SavvyClipOnboardingView(
                place: .featured,
                initialLanguage: language,
                initiallyShowsHandoffSheet: showsHandoffSheet
            )
        }
    }
}

#Preview("Clip Half-Sheet · Light zh-Hant") {
    SavvyClipOnboardingView(
        initialLanguage: .traditionalChinese,
        initiallyShowsHandoffSheet: true
    )
}

#Preview("Clip Half-Sheet · Dark EN") {
    SavvyClipOnboardingView(
        initialLanguage: .english,
        initiallyShowsHandoffSheet: true
    )
    .preferredColorScheme(.dark)
}
#endif
