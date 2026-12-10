import SwiftUI
import UIKit

/// 0-Step Instant Shared Place App Clip experience (Apple HIG compliant).
///
/// Opens immediately on the shared place with full-bleed real photography (`ClipHeroCafe`),
/// floating frosted Liquid Glass sharer chrome, borderless editorial typography, emerald
/// Zero-Ad Consensus, friend note, and a 1-tap `Save to Savvy` CTA that stamps the save
/// and slides up the compact half-height full-app handoff sheet (`SavvyClipPaywallView`).
///
/// Zero multi-step onboarding wizard, zero skip wall, zero forced sign-in.
struct SavvyClipOnboardingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var saveState: SavvyClipInstantSaveState
    @State private var language: SavvyClipLanguage

    private let place: SavvyClipSharedPlacePreview
    private let policy: SavvyClipPolicyConfig
    private let onDismiss: (() -> Void)?

    init(
        place: SavvyClipSharedPlacePreview = .featured,
        initialLanguage: SavvyClipLanguage = SavvyClipLanguage.resolved(),
        initiallyShowsHandoffSheet: Bool = false,
        onDismiss: (() -> Void)? = nil
    ) {
        self.place = place
        self.policy = .live
        _saveState = State(initialValue: SavvyClipInstantSaveState(initiallyShowsHandoffSheet: initiallyShowsHandoffSheet))
        _language = State(initialValue: initialLanguage)
        self.onDismiss = onDismiss
    }

    var body: some View {
        GeometryReader { proxy in
            let totalHeight = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            let heroHeight = dynamicTypeSize.isAccessibilitySize
                ? 260
                : max(360, min(468, totalHeight * 0.52))

            ZStack(alignment: .bottom) {
                SavvyClipBrandUI.canvas
                    .ignoresSafeArea()

                // Main 0-step instant shared place surface
                ZStack(alignment: .top) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            fullBleedPlaceHero(width: proxy.size.width, height: heroHeight)

                            placeEditorialDetails
                                .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
                                .padding(.top, 2)
                                .padding(.bottom, 20)
                        }
                        .frame(width: proxy.size.width, alignment: .leading)
                    }
                    .ignoresSafeArea(edges: .top)
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)

                    floatingTopChrome
                        .frame(width: proxy.size.width)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomActionDock
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .blur(radius: (saveState.showsHandoffSheet && !reduceMotion) ? 2.5 : 0)
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: 0.24),
                    value: saveState.showsHandoffSheet
                )

                // Post-save compact half-height bottom sheet layered over dimmed shared place
                if saveState.showsHandoffSheet {
                    Color.black
                        .opacity(0.42)
                        .ignoresSafeArea()
                        .onTapGesture {
                            dismissHandoffSheet()
                        }
                        .transition(.opacity)
                        .accessibilityHidden(true)

                    SavvyClipPaywallView(
                        place: place,
                        language: language,
                        policy: policy,
                        onGetApp: {
                            SavvyClipHaptics.tap()
                            saveState.requestAppStoreOverlay()
                        },
                        onDone: {
                            dismissHandoffSheet()
                        }
                    )
                    .frame(width: proxy.size.width)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .bottom).combined(with: .opacity)
                    )
                    .zIndex(2)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .foregroundStyle(SavvyClipBrandUI.ink)
        .background {
            SavvyClipAppOverlayHost(
                isPresented: Binding(
                    get: { saveState.presentsAppStoreOverlay },
                    set: { isPresented in
                        if !isPresented {
                            saveState.dismissAppStoreOverlay()
                        }
                    }
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clipInstant.root")
    }

    // MARK: - Floating Liquid Glass Top Chrome

    private var floatingTopChrome: some View {
        HStack(spacing: 10) {
            // Frosted sharer pill: "Maya shared with you" / "Maya 分享給你"
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(SavvyClipBrandUI.coral)
                    Text(String(place.sharerName.prefix(1)))
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                }
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)

                Text(place.sharerPillText(language: language))
                    .font(SavvyClipBrandType.caption)
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.leading, 8)
            .padding(.trailing, 14)
            .frame(minHeight: 40)
            .savvyClipGlassControl(in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("clipInstant.sharer")

            Spacer(minLength: 8)

            Menu {
                ForEach(SavvyClipLanguage.allCases) { option in
                    Button {
                        SavvyClipHaptics.select()
                        language = option
                    } label: {
                        if option == language {
                            Label(option.displayName, systemImage: "checkmark")
                        } else {
                            Text(option.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe")
                        .font(.system(size: 13, weight: .semibold))
                    Text(language.shortBadgeLabel)
                        .font(SavvyClipBrandType.caption)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 13)
                .frame(minWidth: SavvyClipBrandLayout.minTap, minHeight: SavvyClipBrandLayout.minTap)
                .savvyClipGlassControl(in: Capsule())
                .contentShape(Capsule())
            }
            .accessibilityIdentifier("clipInstant.language")
            .accessibilityLabel(language.localized(
                english: "Language: \(language.displayName)",
                traditionalChinese: "語言：\(language.displayName)",
                simplifiedChinese: "语言：\(language.displayName)",
                japanese: "言語：\(language.displayName)",
                korean: "언어: \(language.displayName)"
            ))
        }
        .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
        .padding(.top, 8)
    }

    // MARK: - Full-Bleed Real Place Photography Hero

    private func fullBleedPlaceHero(width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .frame(width: width, height: height)
                .overlay {
                    Image(place.heroImageName)
                        .resizable()
                        .scaledToFill()
                }
                .clipped()

            // Top contrast scrim for floating glass sharer pill & language toggle
            LinearGradient(
                colors: [.black.opacity(0.44), .black.opacity(0.0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 122)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)

            // Tall multi-stop feathered dissolve into adaptive canvas
            SavvyClipHeroFeatheredFade(height: 154)
        }
        .frame(width: width, height: height)
        .clipped()
    }

    // MARK: - Borderless Editorial Place Details

    private var placeEditorialDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Whisper-subtle 1-line inline micro-context
            HStack(spacing: 6) {
                Circle()
                    .fill(SavvyClipBrandUI.coral)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(SavvyClipInstantCopy.microContext(language: language))
                    .font(SavvyClipBrandType.caption2)
                    .foregroundStyle(SavvyClipBrandUI.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
            }
            .accessibilityIdentifier("clipInstant.microContext")

            // Bold SF Rounded Place Title + District & Category
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name)
                    .font(.system(.largeTitle, design: .rounded, weight: .black))
                    .foregroundStyle(SavvyClipBrandUI.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("clipInstant.placeTitle")

                Text(place.districtCategory(language: language))
                    .font(SavvyClipBrandType.subheadlineSemibold)
                    .foregroundStyle(SavvyClipBrandUI.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Crisp emerald Zero-Ad Consensus pill
            HStack(spacing: 5) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.caption2.weight(.bold))
                Text(place.consensusBadgeText(language: language))
                    .font(SavvyClipBrandType.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
            }
            .foregroundStyle(SavvyClipBrandUI.consensusInk)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(SavvyClipBrandUI.consensusSurface, in: Capsule())
            .overlay(
                Capsule().strokeBorder(SavvyClipBrandUI.consensusStroke, lineWidth: 1)
            )
            .accessibilityIdentifier("clipInstant.consensus")

            // Borderless friend's short note with delicate left coral accent bar
            HStack(alignment: .top, spacing: 10) {
                Capsule()
                    .fill(SavvyClipBrandUI.coral)
                    .frame(width: 3)
                    .padding(.vertical, 2)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(place.friendNote(language: language))
                        .font(SavvyClipBrandType.body)
                        .foregroundStyle(SavvyClipBrandUI.ink)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("— \(place.sharerName)")
                        .font(SavvyClipBrandType.caption2)
                        .foregroundStyle(SavvyClipBrandUI.muted)
                }
            }
            .padding(.top, 2)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("clipInstant.note")
        }
        .frame(maxWidth: 480, alignment: .leading)
    }

    // MARK: - Grounded Bottom Action Dock

    private var bottomActionDock: some View {
        VStack(spacing: 6) {
            SavvyClipPrimaryCTAButton(
                title: SavvyClipInstantCopy.primarySaveButton(
                    isSaved: saveState.isSaved,
                    language: language
                ),
                trailingSymbol: saveState.isSaved ? "checkmark" : "bookmark.fill"
            ) {
                SavvyClipHaptics.stamp()
                if reduceMotion {
                    saveState.tapSave()
                } else {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                        saveState.tapSave()
                    }
                }
            }
            .accessibilityIdentifier("clipInstant.saveButton")

            if let mapsURL = place.appleMapsURL() {
                Button {
                    SavvyClipHaptics.tap()
                    UIApplication.shared.open(mapsURL)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "map")
                            .font(.system(size: 13, weight: .semibold))
                        Text(SavvyClipInstantCopy.openInAppleMaps(language: language))
                            .font(SavvyClipBrandType.subheadlineSemibold)
                    }
                    .foregroundStyle(SavvyClipBrandUI.muted)
                    .frame(maxWidth: .infinity, minHeight: SavvyClipBrandLayout.minTap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SavvyClipPressButtonStyle(reduceMotion: reduceMotion))
                .accessibilityIdentifier("clipInstant.mapsButton")
            }
        }
        .padding(.horizontal, SavvyClipBrandLayout.screenMargin)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .background {
            SavvyClipBrandUI.canvas
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func dismissHandoffSheet() {
        SavvyClipHaptics.tap()
        if reduceMotion {
            saveState.dismissHandoffSheet()
        } else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                saveState.dismissHandoffSheet()
            }
        }
        onDismiss?()
    }
}

#if DEBUG
#Preview("Clip Instant Shared Place · EN Light") {
    SavvyClipOnboardingView(
        initialLanguage: .english,
        initiallyShowsHandoffSheet: false
    )
}

#Preview("Clip Instant Shared Place · zh-Hant Dark") {
    SavvyClipOnboardingView(
        initialLanguage: .traditionalChinese,
        initiallyShowsHandoffSheet: false
    )
    .preferredColorScheme(.dark)
}

#Preview("Clip Post-Save Half-Sheet · EN Dark") {
    SavvyClipOnboardingView(
        initialLanguage: .english,
        initiallyShowsHandoffSheet: true
    )
    .preferredColorScheme(.dark)
}
#endif
