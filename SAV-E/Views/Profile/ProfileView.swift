import SwiftUI
import PhotosUI
import UIKit

#if SAVVY_MAIN_APP
private enum ProfileEditsPalette {
    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    static let canvas = dynamic(light: UIColor(Color.white), dark: UIColor(Color(hex: "171718")))
    static let card = dynamic(light: UIColor(Color(hex: "F2F2F5")), dark: UIColor(Color(hex: "242426")))
    static let surface = dynamic(light: UIColor(Color.white), dark: UIColor(Color(hex: "2C2C2E")))
    static let ink = dynamic(light: UIColor(Color(hex: "111111")), dark: UIColor(Color(hex: "F5F5F7")))
    static let muted = dynamic(light: UIColor(Color(hex: "6E6E73")), dark: UIColor(Color(hex: "98989D")))
    static let hairline = dynamic(light: UIColor.black.withAlphaComponent(0.08), dark: UIColor.white.withAlphaComponent(0.10))
    static let destructive = Color(hex: "FF4D6D")
}

/// `@AdityaSur11`-inspired Clean Sign Out floating bottom confirmation overlay:
/// dimmed tap-to-dismiss backdrop, rounded-36 bottom card springing upward, Savvy Rose-Coral `#FF4D6D`
/// 56×56 circular badge executing a 3D Y-axis coin flip (`360° -> 0°`), and staggered MorphBlur copy reveal.
@MainActor
struct SavvySignOutConfirmationOverlay: View {
    let onConfirm: () -> Void
    let onCancel: () -> Void
    var isBusy: Bool = false
    var initialSettledForPreview: Bool = false

    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var backdropVisible = false
    @State private var cardEntered = false
    @State private var badgeFlipped = false
    @State private var contentRevealed = false

    private static let coralRed = Color(hex: "FF4D6D")

    private func copy(_ en: String, _ zh: String) -> String {
        languageSettings.localized(english: en, traditionalChinese: zh)
    }

    private var cardBackground: Color {
        colorScheme == .dark ? Color(hex: "242426") : Color.white
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
                .opacity(backdropVisible ? 0.28 : 0.0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !isBusy else { return }
                    dismissWithAnimation()
                }
                .accessibilityHidden(true)

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(Self.coralRed)
                        .frame(width: 56, height: 56)
                        .shadow(color: Self.coralRed.opacity(0.28), radius: 12, x: 0, y: 6)

                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .offset(x: 1)
                }
                .scaleEffect(reduceMotion ? 1.0 : (badgeFlipped ? 1.0 : 0.72))
                .rotation3DEffect(
                    .degrees(reduceMotion ? 0 : (badgeFlipped ? 0 : 360)),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: 0.55
                )
                .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text(copy("Sign out of Savvy?", "確定要登出 Savvy？"))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(ProfileEditsPalette.ink)
                        .multilineTextAlignment(.center)

                    Text(
                        copy(
                            "Your saved places and walk footprints stay safely in your account. You can sign back in any time.",
                            "你的收藏與散步足跡都安全保存在帳號裡，隨時可以重新登入。"
                        )
                    )
                    .font(.system(size: 14))
                    .foregroundStyle(ProfileEditsPalette.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
                }
                .opacity(contentRevealed ? 1.0 : 0.0)
                .offset(y: reduceMotion ? 0 : (contentRevealed ? 0 : 8))
                .blur(radius: reduceMotion ? 0 : (contentRevealed ? 0 : 6))

                VStack(spacing: 8) {
                    Button {
                        guard !isBusy else { return }
                        SaveHaptics.tap()
                        onConfirm()
                    } label: {
                        HStack(spacing: 8) {
                            if isBusy {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(Color.white)
                            }
                            Text(copy("Sign out", "登出"))
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(Color.white)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Self.coralRed, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .savvyPressFeedback(prominent: true)
                    .accessibilityIdentifier("profile.signOut.confirm")

                    Button {
                        guard !isBusy else { return }
                        SaveHaptics.tap()
                        dismissWithAnimation()
                    } label: {
                        Text(copy("Cancel", "取消"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ProfileEditsPalette.muted)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .savvyPressFeedback()
                    .accessibilityIdentifier("profile.signOut.cancel")
                }
                .padding(.top, 4)
                .opacity(contentRevealed ? 1.0 : 0.0)
                .offset(y: reduceMotion ? 0 : (contentRevealed ? 0 : 8))
                .blur(radius: reduceMotion ? 0 : (contentRevealed ? 0 : 6))
            }
            .padding(.horizontal, 22)
            .padding(.top, 26)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 36, style: .continuous)
                    .stroke(ProfileEditsPalette.hairline, lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.14), radius: 28, x: 0, y: 12)
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
            .offset(y: reduceMotion ? 0 : (cardEntered ? 0 : 120))
            .opacity(cardEntered ? 1.0 : 0.0)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profile.signOut.overlay")
        }
        .onAppear {
            if initialSettledForPreview || reduceMotion {
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : nil) {
                    backdropVisible = true
                    cardEntered = true
                    badgeFlipped = true
                    contentRevealed = true
                }
                return
            }
            withAnimation(.easeOut(duration: 0.22)) {
                backdropVisible = true
            }
            withAnimation(.interpolatingSpring(mass: 0.78, stiffness: 250, damping: 23)) {
                cardEntered = true
            }
            withAnimation(.interpolatingSpring(mass: 0.72, stiffness: 175, damping: 18).delay(0.05)) {
                badgeFlipped = true
            }
            withAnimation(.easeOut(duration: 0.28).delay(0.11)) {
                contentRevealed = true
            }
        }
    }

    private func dismissWithAnimation() {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.18)) {
                backdropVisible = false
                cardEntered = false
                contentRevealed = false
            }
            onCancel()
            return
        }
        withAnimation(.easeOut(duration: 0.18)) {
            backdropVisible = false
            cardEntered = false
            contentRevealed = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            onCancel()
        }
    }
}

private struct CompactProfileAppearanceKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var compactProfileAppearance: Bool {
        get { self[CompactProfileAppearanceKey.self] }
        set { self[CompactProfileAppearanceKey.self] = newValue }
    }
}

private extension View {
    func compactProfileCard() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ProfileEditsPalette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(ProfileEditsPalette.hairline, lineWidth: 1))
    }
}

private struct CompactProfileRow: View {
    let icon: String
    let title: String
    var detail: String? = nil
    var destructive = false
    var isBusy = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(destructive ? ProfileEditsPalette.destructive : ProfileEditsPalette.ink)
                .frame(width: 36, height: 36)
                .background(ProfileEditsPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ProfileEditsPalette.hairline, lineWidth: 0.75))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(destructive ? ProfileEditsPalette.destructive : ProfileEditsPalette.ink)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(ProfileEditsPalette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .tint(ProfileEditsPalette.ink)
            } else {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(ProfileEditsPalette.muted).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

private struct OfflineVaultCitySummary: Identifiable, Hashable {
    let city: String
    let count: Int
    var id: String { city }
}

private enum OfflineVaultLoadState: Equatable {
    case loaded([Place])
    case unavailable
}
#endif

struct ProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.appLanguageSettings) private var languageSettings
    @ObservedObject private var locationService = LocationService.shared
    @StateObject private var viewModel = ProfileViewModel()
    @State private var showSettings = false
    @State private var showEditProfile = false
    @State private var showLanguageSettings = false
    @State private var showTutorial = false
    @State private var showProPaywall = false
    @State private var showSignOutConfirmation = false
    @State private var showDeleteAccountConfirmation = false
    @AppStorage("savvy.appearanceMode") private var appearanceModeRaw = "light"
    @State private var draftDisplayName = ""
    @State private var draftAvatarData: Data?
    @State private var localSavedPlaces: [Place] = []
    @State private var offlineVaultState: OfflineVaultLoadState = .loaded([])
    @State private var isRestoringPurchases = false
    @State private var restoreStatusMessage: String?
    var savedPlaces: [Place] = []
    var waitingClues: Int = 0
    var collaborativeLists: [SaveCollaborativeList] = []
    var followedFriends: [SaveFollowedFriend] = []
    var isLoadingFollowedFriends = false
    var hasMoreFollowedFriends = false
    var onUpdatePlaceVisibility: (Place, PlaceVisibility) async throws -> Void = { _, _ in }
    var onCreateList: (String, String?) -> Void = { _, _ in }
    var onShareListURL: (SaveCollaborativeList, SaveListRole) -> URL? = { _, _ in nil }
    var onShareListLink: (SaveCollaborativeList, SaveListRole) async -> URL? = { list, role in
        list.shareURL(role: role)
    }
    var onLoadMyReferralURL: () async -> URL? = { nil }
    var onOpenListOnMap: (SaveCollaborativeList) -> Void = { _ in }
    var currentUserID: String?
    var onRefreshLists: () async -> Void = {}
    var onLoadListMembers: (SaveCollaborativeList) async -> [SaveListMemberInfo] = { _ in [] }
    var onRemoveListMember: (SaveListMemberInfo, SaveCollaborativeList) async throws -> Void = { _, _ in }
    var onLoadListShareCodes: (SaveCollaborativeList) async -> [SaveListShareCodeInfo] = { _ in [] }
    var onRevokeListShareCode: (SaveListShareCodeInfo, SaveCollaborativeList) async throws -> Void = { _, _ in }
    var onFollowReferral: (String) async throws -> Void = { _ in }
    var onRefreshFollowedFriends: () async -> Void = {}
    var onSearchFollowedFriends: (String) async -> Void = { _ in }
    var onLoadMoreFollowedFriends: () async -> Void = {}
    var onUnfollowFriend: (SaveFollowedFriend) async throws -> Void = { _ in }
    var onReviewAll: () -> Void = {}
    var onUpdatePlace: (Place) async throws -> Void = { _ in }
    var onOpenPlace: (Place) -> Void = { _ in }
    var isRootTab = false
    var opensAccountSettings = false
    var compactAccountOnly = false
    var previewOfflineVaultPlaces: [Place]? = nil
    var collectionMode: SavePassportCollectionMode = .collection
    @Binding var requestsConnections: Bool
    @State private var opensConnections = false
    @State private var opensCollected = false
    @State private var opensListsDirectly = false
    @State private var shareFocusPlace: Place?
    @State private var hasSharedInvite = SavePassportInviteShareStore.shared.hasSharedInvite
    @State private var recentFieldActivity = SavePassportFieldStreakStore.shared.recentActivity
    @State private var fieldStreak = SavePassportFieldStreakStore.shared.currentStreak
    @State private var hasFieldActionToday = SavePassportFieldStreakStore.shared.hasFieldActionToday
    @State private var visitFocusPlace: Place?
    @State private var isUpdatingVisit = false
    @State private var visitError: String?
    @State private var inviteURLAvailable = false
    private var passportStats: PassportStats {
        PassportStats(profile: viewModel.profile, savedPlaces: passportPlaces, waitingClues: waitingClues)
    }

    /// Same city X/Y Home Collected uses. The sheet mounts with
    /// `localSavedPlaces == []` until `.task` runs; Home already showed
    /// Collected from `savedPlaces`, so do not wait on the local copy.
    private var passportPlaces: [Place] {
        localSavedPlaces.isEmpty ? savedPlaces : localSavedPlaces
    }

    /// DEBUG rail launch-arg. Production Settings Pro row follows B7
    /// (`!passportPlaces.isEmpty`); this flag does not widen that gate.
    private var offersProForUITest: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("--uitest-show-paywall")
            && !passportPlaces.isEmpty
#else
        false
#endif
    }

    private var todayMissions: [SavePassportTodayMission] {
        guard isRootTab else { return [] }
        return SavePassportTodayCatalog.missions(
            waitingClues: waitingClues,
            savedPlaces: passportPlaces,
            followedFriends: followedFriends,
            hasSharedInvite: hasSharedInvite,
            inviteURLAvailable: inviteURLAvailable
        )
    }

    /// Sticker grid or Collected. Collected stays an if-else, never an
    /// isPresented destination — that modifier attaches to ContentView's
    /// outer stack and replaces the Atlas tab bar.
    private var passportRoot: some View {
        Group {
            if usesCompactAccountAppearance {
                compactAccountPage
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button { dismiss() } label: {
                                Image(systemName: "xmark").font(.body.weight(.semibold))
                                    .frame(width: 44, height: 44)
                            }
                            .savvyPressFeedback()
                            .accessibilityLabel(languageSettings.localized(english: "Close", traditionalChinese: "關閉"))
                            .accessibilityIdentifier("profile.account.close")
                        }
                    }
            } else {
                legacySettingsPage
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("passport.root")
        .navigationDestination(isPresented: $showSettings) {
            settingsPage
        }
        .navigationDestination(isPresented: $opensConnections) {
            if !compactAccountOnly { connectionsDestination }
        }
    }

    private var usesCompactAccountAppearance: Bool {
        opensAccountSettings && compactAccountOnly
    }

    @ViewBuilder
    private var settingsPage: some View {
        if usesCompactAccountAppearance { compactAccountPage } else { legacySettingsPage }
    }

    private var legacySettingsPage: some View {
        ScrollView {
            VStack(spacing: 20) {
                PassportStampSection(stats: passportStats).accessibilityIdentifier("profile.stampLedger")
                PassportFieldStreakStrip(streak: fieldStreak, hasActionToday: hasFieldActionToday, recentActivity: recentFieldActivity)
                    .accessibilityIdentifier("profile.fieldStreak")
                settingsContent
            }.padding(.vertical, 20)
        }
        .background(SaveAtlasPalette.canvas)
        .navigationTitle(languageSettings.localized(english: "Passport settings", traditionalChinese: "護照設定"))
        .toolbar(.visible, for: .navigationBar)
    }

    private var compactAccountPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                compactIdentityAndShareCard

                if let error = viewModel.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.subheadline).foregroundStyle(ProfileEditsPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .compactProfileCard()
                        .accessibilityIdentifier("profile.account.error")
                }

                compactProAndVaultCard

                compactPreferencesAndAccountCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .background(ProfileEditsPalette.canvas.ignoresSafeArea())
        .foregroundStyle(ProfileEditsPalette.ink).tint(ProfileEditsPalette.ink)
        .navigationTitle(languageSettings.localized(english: "Profile", traditionalChinese: "個人檔案"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(ProfileEditsPalette.canvas, for: .navigationBar)
        .overlay {
            if showSignOutConfirmation {
                SavvySignOutConfirmationOverlay(
                    onConfirm: {
                        showSignOutConfirmation = false
                        Task { await viewModel.signOut() }
                    },
                    onCancel: {
                        showSignOutConfirmation = false
                    }
                )
            }
        }
        .accessibilityIdentifier("main.account.compact")
    }

    private var compactIdentityAndShareCard: some View {
        let savedCount = passportPlaces.count
        let visitedCount = passportPlaces.filter { $0.status == .visited }.count
        let shareSummary = LiveProfileShareSummary.text(places: passportPlaces, language: languageSettings.language)
        let primaryName = viewModel.identityOwnerID == nil
            ? languageSettings.localized(english: "Your Profile", traditionalChinese: "你的個人檔案")
            : viewModel.profile.displayName
        let trimmedEmail = viewModel.profile.email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let subtitle = (viewModel.identityOwnerID != nil && !trimmedEmail.isEmpty)
            ? trimmedEmail
            : languageSettings.localized(english: "Savvy place archive", traditionalChinese: "Savvy 個人地圖檔案")

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                ProfileAvatarView(
                    avatarURLString: viewModel.profile.avatarUrl,
                    localAvatarData: viewModel.localAvatarData,
                    size: 56
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(primaryName)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(ProfileEditsPalette.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ProfileEditsPalette.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button { editIdentity() } label: {
                    if viewModel.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(ProfileEditsPalette.ink)
                            .frame(width: 44, height: 36)
                    } else {
                        Label(
                            languageSettings.localized(english: "Edit", traditionalChinese: "編輯"),
                            systemImage: "pencil"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ProfileEditsPalette.ink)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(ProfileEditsPalette.surface, in: Capsule())
                        .overlay(Capsule().stroke(ProfileEditsPalette.hairline, lineWidth: 0.75))
                        .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .disabled(PrivyAuthService.shared.isReviewerDemo)
                .accessibilityIdentifier("profile.edit")
            }

            HStack(spacing: 8) {
                compactCountPill(
                    icon: "bookmark.fill",
                    text: languageSettings.localized(
                        english: "\(savedCount) Saved",
                        traditionalChinese: "已收藏 \(savedCount)"
                    )
                )
                compactCountPill(
                    icon: "checkmark.circle.fill",
                    text: languageSettings.localized(
                        english: "\(visitedCount) Visited",
                        traditionalChinese: "去過 \(visitedCount)"
                    )
                )
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("profile.identity.counts")

            ShareLink(
                item: shareSummary,
                subject: Text(languageSettings.localized(english: "My Savvy Map", traditionalChinese: "我的 Savvy 地圖"))
            ) {
                Label(
                    languageSettings.localized(english: "Share profile", traditionalChinese: "分享個人檔案"),
                    systemImage: "square.and.arrow.up"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(ProfileEditsPalette.ink, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .savvyPressFeedback(prominent: true)
            .accessibilityIdentifier("live.passport.shareProfile")

            Text(
                languageSettings.localized(
                    english: "Private notes are never included when sharing.",
                    traditionalChinese: "分享時僅包含公開摘要，絕不包含私人筆記。"
                )
            )
            .font(.caption2)
            .foregroundStyle(ProfileEditsPalette.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .compactProfileCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.identityCard")
    }

    private func compactCountPill(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ProfileEditsPalette.ink)
                .accessibilityHidden(true)
            Text(text)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ProfileEditsPalette.ink)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(ProfileEditsPalette.surface, in: Capsule())
        .overlay(Capsule().stroke(ProfileEditsPalette.hairline, lineWidth: 0.75))
    }

    private var compactProAndVaultCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            compactHeading(
                languageSettings.localized(
                    english: "Savvy Pro & Offline Vault",
                    traditionalChinese: "Savvy Pro 與離線旅遊包"
                )
            )

            VStack(alignment: .leading, spacing: 4) {
                if !passportPlaces.isEmpty {
                    compactButton(
                        icon: "sparkles",
                        title: "Savvy Pro",
                        detail: viewModel.profile.isPremium
                            ? languageSettings.localized(
                                english: "Unlimited saved places · Manage subscription",
                                traditionalChinese: "Savvy Pro 無上限・管理訂閱"
                            )
                            : languageSettings.localized(
                                english: "Free \(SAVEProAccessPolicy.freeSavedPlaceLimit) places · Upgrade for unlimited",
                                traditionalChinese: "免費 \(SAVEProAccessPolicy.freeSavedPlaceLimit) 個地點・升級無限收藏"
                            ),
                        identifier: "profile.pro"
                    ) {
                        SaveHaptics.tap()
                        showProPaywall = true
                    }
                    Divider().overlay(ProfileEditsPalette.hairline)
                }

                compactButton(
                    icon: "arrow.clockwise.circle",
                    title: languageSettings.localized(english: "Restore Purchases", traditionalChinese: "回復購買"),
                    detail: restoreStatusMessage ?? languageSettings.localized(
                        english: "Sync previous Savvy Pro subscriptions from Apple",
                        traditionalChinese: "從 Apple 同步先前的 Savvy Pro 訂閱"
                    ),
                    identifier: "profile.restorePurchases",
                    isBusy: isRestoringPurchases
                ) {
                    guard !isRestoringPurchases else { return }
                    SaveHaptics.tap()
                    Task { await restorePurchasesFromProfile() }
                }
                .disabled(isRestoringPurchases)
            }

            Divider().overlay(ProfileEditsPalette.hairline)

            offlineTravelVaultSection
        }
        .compactProfileCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.proAndVaultCard")
    }

    private var compactPreferencesAndAccountCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            compactHeading(
                languageSettings.localized(
                    english: "Preferences & Account",
                    traditionalChinese: "偏好與帳號"
                )
            )
            compactAppearanceThemeRow
            Divider().overlay(ProfileEditsPalette.hairline)
            compactButton(
                icon: "globe",
                title: languageSettings.localized(english: "Language", traditionalChinese: "語言設定"),
                detail: languageSettings.preference.displayName(language: languageSettings.language),
                identifier: "profile.language"
            ) {
                SaveHaptics.tap()
                showLanguageSettings = true
            }
            Divider().overlay(ProfileEditsPalette.hairline)
            compactButton(
                icon: "arrow.right.square",
                title: languageSettings.text(.signOut),
                identifier: "profile.signOut",
                destructive: true
            ) {
                SaveHaptics.tap()
                showSignOutConfirmation = true
            }
            if !PrivyAuthService.shared.isReviewerDemo {
                Divider().overlay(ProfileEditsPalette.hairline)
                compactButton(
                    icon: "trash",
                    title: languageSettings.localized(english: "Delete Account", traditionalChinese: "刪除帳號"),
                    detail: languageSettings.localized(
                        english: "Permanently delete your account and saved data",
                        traditionalChinese: "永久刪除帳號與已儲存資料"
                    ),
                    identifier: "profile.deleteAccount",
                    destructive: true,
                    isBusy: viewModel.isDeletingAccount
                ) {
                    SaveHaptics.tap()
                    showDeleteAccountConfirmation = true
                }.disabled(viewModel.isDeletingAccount)
            }
        }
        .compactProfileCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.controlPocket")
    }

    private var compactAppearanceThemeRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: appearanceModeRaw == "dark" ? "moon.fill" : "sun.max.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ProfileEditsPalette.ink)
                    .frame(width: 36, height: 36)
                    .background(ProfileEditsPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ProfileEditsPalette.hairline, lineWidth: 0.75))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(languageSettings.localized(english: "Appearance", traditionalChinese: "外觀主題"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ProfileEditsPalette.ink)
                    Text(
                        appearanceModeRaw == "dark"
                            ? languageSettings.localized(english: "Dark", traditionalChinese: "深色模式")
                            : languageSettings.localized(english: "Light", traditionalChinese: "淺色模式")
                    )
                    .font(.caption)
                    .foregroundStyle(ProfileEditsPalette.muted)
                }
                Spacer(minLength: 8)
            }

            HStack(spacing: 10) {
                compactThemePreviewTile(
                    mode: "dark",
                    title: languageSettings.localized(english: "Dark", traditionalChinese: "深色"),
                    canvas: Color(hex: "171718"),
                    card: Color(hex: "242426"),
                    bar: Color(hex: "F5F5F7")
                )
                compactThemePreviewTile(
                    mode: "light",
                    title: languageSettings.localized(english: "Light", traditionalChinese: "淺色"),
                    canvas: Color.white,
                    card: Color(hex: "F2F2F5"),
                    bar: Color(hex: "111111")
                )
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.theme.picker")
    }

    private func compactThemePreviewTile(
        mode: String,
        title: String,
        canvas: Color,
        card: Color,
        bar: Color
    ) -> some View {
        let isSelected = (mode == "dark") ? (appearanceModeRaw == "dark") : (appearanceModeRaw != "dark")
        return Button {
            SaveHaptics.select()
            appearanceModeRaw = mode
        } label: {
            VStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(bar.opacity(0.82))
                        .frame(width: 28, height: 4)
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(card)
                            .frame(height: 18)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(card)
                            .frame(height: 18)
                    }
                    Capsule()
                        .fill(bar.opacity(0.16))
                        .frame(height: 6)
                }
                .padding(8)
                .frame(maxWidth: .infinity)
                .background(canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            isSelected ? ProfileEditsPalette.ink : ProfileEditsPalette.hairline,
                            lineWidth: isSelected ? 1.75 : 0.75
                        )
                )

                HStack(spacing: 4) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(ProfileEditsPalette.ink)
                    }
                    Text(title)
                        .font(.caption.weight(isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? ProfileEditsPalette.ink : ProfileEditsPalette.muted)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback(prominent: isSelected)
        .accessibilityIdentifier("profile.theme.\(mode)")
    }

    private var offlineVaultCachedPlaces: [Place] {
        switch offlineVaultState {
        case .loaded(let places):
            return places
        case .unavailable:
            return []
        }
    }

    private var offlineVaultCitySummaries: [OfflineVaultCitySummary] {
        var counts: [String: Int] = [:]
        for place in offlineVaultCachedPlaces {
            let city = Self.offlineVaultCityLabel(for: place, language: languageSettings.language)
            counts[city, default: 0] += 1
        }
        return counts
            .map { OfflineVaultCitySummary(city: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.city.localizedCaseInsensitiveCompare(rhs.city) == .orderedAscending
            }
    }

    private var offlineTravelVaultSection: some View {
        let isVaultUnavailable = offlineVaultState == .unavailable
        let cachedPlaces = offlineVaultCachedPlaces
        let cities = offlineVaultCitySummaries
        let limit = SAVEProAccessPolicy.freeSavedPlaceLimit
        let savedCount = passportPlaces.count
        let quotaProgress = min(1.0, max(0.0, Double(savedCount) / Double(max(1, limit))))

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Label(
                    languageSettings.localized(english: "Offline Travel Vault", traditionalChinese: "離線旅遊包"),
                    systemImage: "airplane.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ProfileEditsPalette.ink)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Image(
                        systemName: isVaultUnavailable
                            ? "exclamationmark.triangle.fill"
                            : (cachedPlaces.isEmpty ? "tray" : "checkmark.circle.fill")
                    )
                    .font(.caption2.weight(.semibold))
                    Text(
                        isVaultUnavailable
                            ? languageSettings.localized(english: "Unavailable", traditionalChinese: "無法讀取")
                            : cachedPlaces.isEmpty
                                ? languageSettings.localized(english: "Not cached", traditionalChinese: "尚未快取")
                                : languageSettings.localized(
                                    english: "\(cachedPlaces.count) cached",
                                    traditionalChinese: "已快取 \(cachedPlaces.count) 筆"
                                )
                    )
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                }
                .foregroundStyle(isVaultUnavailable ? ProfileEditsPalette.destructive : ProfileEditsPalette.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(ProfileEditsPalette.surface, in: Capsule())
                .overlay(Capsule().stroke(ProfileEditsPalette.hairline, lineWidth: 0.75))
            }

            Text(
                isVaultUnavailable
                    ? languageSettings.localized(
                        english: "Unable to read local offline storage right now.",
                        traditionalChinese: "暫時無法讀取本機離線資料庫。"
                    )
                    : cachedPlaces.isEmpty
                        ? languageSettings.localized(
                            english: "Saved places cache automatically for offline addresses & taxi cards.",
                            traditionalChinese: "儲存後自動快取，無網路也能查地址與大字卡。"
                        )
                        : languageSettings.localized(
                            english: "Addresses & Show Driver cards available offline.",
                            traditionalChinese: "無網路也能查地址與給司機看大字卡"
                        )
            )
            .font(.caption)
            .foregroundStyle(ProfileEditsPalette.muted)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)

            if !cities.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(cities) { item in
                            HStack(spacing: 5) {
                                Text(item.city)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ProfileEditsPalette.ink)
                                Text("\(item.count)")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(ProfileEditsPalette.muted)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(ProfileEditsPalette.surface, in: Capsule())
                            .overlay(Capsule().stroke(ProfileEditsPalette.hairline, lineWidth: 0.75))
                        }
                    }
                    .padding(.vertical, 1)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(languageSettings.localized(english: "Saved Place Quota", traditionalChinese: "收藏額度"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ProfileEditsPalette.muted)
                    Spacer(minLength: 8)
                    Text(
                        viewModel.profile.isPremium
                            ? languageSettings.localized(english: "Savvy Pro · Unlimited", traditionalChinese: "Savvy Pro 無上限")
                            : languageSettings.localized(
                                english: "\(savedCount) / \(limit) saved",
                                traditionalChinese: "已存 \(savedCount) / \(limit)"
                            )
                    )
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(ProfileEditsPalette.ink)
                }

                if !viewModel.profile.isPremium {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(ProfileEditsPalette.surface)
                            Capsule()
                                .fill(ProfileEditsPalette.ink)
                                .frame(width: max(savedCount > 0 ? 6 : 0, geo.size.width * quotaProgress))
                        }
                    }
                    .frame(height: 5)
                }
            }
            .padding(.top, 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.offlineVault")
    }

    private func refreshOfflineVaultSnapshot() {
        if let previewPlaces = previewOfflineVaultPlaces {
            offlineVaultState = .loaded(previewPlaces)
            return
        }
        let vault = PrivyAuthService.shared.isReviewerDemo
            ? ReviewDemoStorage.localVaultService
            : SaveLocalVaultService.shared
        do {
            let loaded = try vault.confirmedPlaces(belongingTo: currentUserID)
            offlineVaultState = .loaded(loaded)
        } catch {
            offlineVaultState = .unavailable
        }
    }

    private func restorePurchasesFromProfile() async {
        isRestoringPurchases = true
        defer { isRestoringPurchases = false }
        switch await SaveStoreKitService.shared.restorePurchases() {
        case .success:
            await viewModel.loadProfile()
            restoreStatusMessage = languageSettings.localized(
                english: "Purchases restored.",
                traditionalChinese: "已恢復購買。"
            )
        case .failed(let message):
            restoreStatusMessage = message
        case .unavailable:
            restoreStatusMessage = languageSettings.localized(
                english: "Nothing to restore yet.",
                traditionalChinese: "目前沒有可恢復的購買。"
            )
        case .userCancelled, .pending:
            break
        }
    }

    private static func offlineVaultCityLabel(for place: Place, language: AppLanguage) -> String {
        let addr = place.address.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = addr.lowercased()
        let knownCities: [(match: [String], zh: String, en: String)] = [
            (["台北市", "臺北市", "taipei"], "台北", "Taipei"),
            (["新北市", "new taipei"], "新北", "New Taipei"),
            (["台中市", "臺中市", "taichung"], "台中", "Taichung"),
            (["台南市", "臺南市", "tainan"], "台南", "Tainan"),
            (["高雄市", "kaohsiung"], "高雄", "Kaohsiung"),
            (["上海市", "上海", "shanghai"], "上海", "Shanghai"),
            (["北京市", "北京", "beijing"], "北京", "Beijing"),
            (["深圳市", "深圳", "shenzhen"], "深圳", "Shenzhen"),
            (["廣州市", "广州市", "廣州", "广州", "guangzhou"], "廣州", "Guangzhou"),
            (["成都市", "成都", "chengdu"], "成都", "Chengdu"),
            (["杭州市", "杭州", "hangzhou"], "杭州", "Hangzhou"),
            (["東京", "东京", "tokyo"], "東京", "Tokyo"),
            (["大阪", "osaka"], "大阪", "Osaka"),
            (["京都", "kyoto"], "京都", "Kyoto"),
            (["首爾", "首尔", "seoul"], "首爾", "Seoul"),
            (["香港", "hong kong"], "香港", "Hong Kong"),
            (["澳門", "澳门", "macau", "macao"], "澳門", "Macau"),
            (["新加坡", "singapore"], "新加坡", "Singapore"),
            (["曼谷", "bangkok"], "曼谷", "Bangkok"),
            (["倫敦", "伦敦", "london"], "倫敦", "London"),
            (["巴黎", "paris"], "巴黎", "Paris"),
            (["紐約", "纽约", "new york"], "紐約", "New York"),
        ]
        for entry in knownCities {
            if entry.match.contains(where: { addr.contains($0) || lowered.contains($0) }) {
                return language == .traditionalChinese ? entry.zh : entry.en
            }
        }
        let area = place.shareAreaLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !area.isEmpty { return area }
        return language == .traditionalChinese ? "其他地點" : "Other"
    }

    private func compactHeading(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(ProfileEditsPalette.muted)
            .padding(.bottom, 4)
    }

    private func compactButton(icon: String, title: String, detail: String? = nil,
                               identifier: String, destructive: Bool = false, isBusy: Bool = false,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CompactProfileRow(icon: icon, title: title, detail: detail, destructive: destructive, isBusy: isBusy)
        }.savvyPressFeedback().accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private var missionsOverlay: some View {
        if !todayMissions.isEmpty {
            PassportTodayOnSavvyStrip(missions: todayMissions) { missionID in
                handleTodayMission(missionID)
            }
            .padding(.horizontal, SaveLayout.screenMargin)
            .padding(.top, 48 + SaveSpace.xs)
        }
    }

    private var collectedPage: some View {
        ScrollView {
            VStack(spacing: SaveTheme.Spacing.lg) {
                PassportTopBar(
                    waitingClues: waitingClues,
                    allowsEditing: true,
                    showsCloseButton: true,
                    onClose: { opensCollected = false },
                    onEdit: { showSettings = true }
                )
                .padding(.horizontal)

                passportIdentity
                    .padding(.horizontal, 16)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("profile.cover")

                if let errorMessage = viewModel.errorMessage {
                    HStack(spacing: SaveTheme.Spacing.sm) {
                        Image(systemName: "exclamationmark.triangle")
                        Text(errorMessage)
                            .lineLimit(2)
                        Spacer()
                    }
                    .font(SaveTheme.Typography.supporting)
                    .foregroundColor(.saveError)
                    .padding(SaveTheme.Spacing.md)
                    .background(Color.saveError.opacity(0.08))
                    .cornerRadius(SaveTheme.Spacing.md)
                    .padding(.horizontal)
                }

                HStack {
                    Text(languageSettings.localized(english: "Shared places", traditionalChinese: "我的分享"))
                        .font(SaveAtlasType.strong(18))
                    Spacer()
                    Label(languageSettings.localized(english: "Followers only", traditionalChinese: "追蹤你的人可見"), systemImage: "eye")
                        .font(SaveAtlasType.body(11)).foregroundStyle(SaveAtlasPalette.muted)
                }.foregroundStyle(SaveAtlasPalette.forest).padding(.horizontal, 16)

                Button {
                    SaveHaptics.tap()
                    opensListsDirectly = false
                    opensConnections = true
                } label: {
                    SettingsRow(
                        icon: "person.2.fill",
                        title: languageSettings.localized(english: "Friends & Lists", traditionalChinese: "朋友與清單"),
                        detail: languageSettings.localized(
                            english: "\(followedFriends.count) friends · \(collaborativeLists.count) lists",
                            traditionalChinese: "\(followedFriends.count) 位朋友 · \(collaborativeLists.count) 個清單"
                        ),
                        color: SaveAtlasPalette.mint
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("profile.connections")
            }
            .padding(.bottom, SaveSpace.lg)
            .padding(.top, SaveSpace.sm)
        }
        .background(SaveDottedBackground().ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityIdentifier("profile.collected.root")
    }

    private var settingsContent: some View {
        VStack(spacing: 20) {
            VStack(alignment: .leading, spacing: SaveTheme.Spacing.sm) {
                DisclosureGroup {
                    SettingsRow(
                        icon: "globe.asia.australia",
                        title: languageSettings.text(.language),
                        detail: languageSettings.preference.displayName(language: languageSettings.language),
                        color: .saveCocoa,
                        accessibilityIdentifier: "profile.language"
                    ) {
                        SaveHaptics.tap()
                        showLanguageSettings = true
                    }

                    // B7: Settings opens the informational paywall after a Map
                    // Stamp exists. Purchase buttons still honor purchasingIsAvailable.
                    if !passportPlaces.isEmpty {
                        SettingsRow(
                            icon: "sparkles",
                            title: languageSettings.localized(
                                english: "Savvy Pro",
                                traditionalChinese: "Savvy Pro"
                            ),
                            detail: languageSettings.localized(
                                english: "Free: \(SAVEProAccessPolicy.freeSavedPlaceLimit) places",
                                traditionalChinese: "免費：\(SAVEProAccessPolicy.freeSavedPlaceLimit) 個地點"
                            ),
                            color: SaveAtlasPalette.lavender,
                            accessibilityIdentifier: "profile.pro"
                        ) {
                            SaveHaptics.tap()
                            showProPaywall = true
                        }
                    }
                } label: {
                    Text(languageSettings.text(.passportControls))
                        .font(SaveTheme.Typography.eyebrow)
                        .foregroundColor(.saveCocoa)
                }
                .padding(.horizontal, SaveTheme.Spacing.xs)
                // Without `.contain`, XCTest copies this identifier onto every
                // child row. CI 39703881022: Savvy Pro was on screen as
                // `profile.controlsDisclosure` / "Savvy Pro, Free: 50 places"
                // while `profile.pro` never existed (same flattening #290
                // fixed on Home More).
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("profile.controlsDisclosure")

                SettingsRow(
                    icon: "book.pages",
                    title: languageSettings.localized(english: "How to use Savvy", traditionalChinese: "Savvy 使用教學"),
                    detail: languageSettings.localized(english: "Try a clue, review it, then make a Map Stamp", traditionalChinese: "從線索、確認到地圖章，跟著做一次"),
                    color: SaveAtlasPalette.forest,
                    accessibilityIdentifier: "profile.tutorial"
                ) {
                    showTutorial = true
                }

                NavigationLink {
                    SaveMemoryDebugView(
                        localVaultService: PrivyAuthService.shared.isReviewerDemo
                            ? ReviewDemoStorage.localVaultService
                            : .shared
                    )
                } label: {
                    SettingsRow(
                        icon: "brain.head.profile",
                        title: languageSettings.localized(english: "Memory & Preferences", traditionalChinese: "記憶與偏好"),
                        detail: languageSettings.localized(english: "Inspect and control what Savvy remembers", traditionalChinese: "查看並控制 Savvy 記住的內容"),
                        color: .saveCocoa
                    )
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { SaveHaptics.tap() })
                .accessibilityIdentifier("profile.memoryPreferences")

                if !compactAccountOnly {
                Button {
                    SaveHaptics.tap()
                    opensListsDirectly = false
                    opensConnections = true
                } label: {
                    SettingsRow(
                        icon: "person.2.fill",
                        title: languageSettings.localized(english: "Friends & Lists", traditionalChinese: "朋友與清單"),
                        detail: languageSettings.localized(
                            english: "\(followedFriends.count) friends · \(collaborativeLists.count) lists",
                            traditionalChinese: "\(followedFriends.count) 位朋友 · \(collaborativeLists.count) 個清單"
                        ),
                        color: SaveAtlasPalette.mint
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("profile.connections")

                SettingsRow(
                    icon: "list.bullet.rectangle",
                    title: languageSettings.localized(english: "Your lists", traditionalChinese: "你的清單"),
                    detail: languageSettings.localized(
                        english: "\(collaborativeLists.count) shared place collections",
                        traditionalChinese: "\(collaborativeLists.count) 個共享地點清單"
                    ),
                    color: SaveAtlasPalette.kraft,
                    accessibilityIdentifier: "profile.lists"
                ) {
                    SaveHaptics.tap()
                    opensListsDirectly = true
                    opensConnections = true
                }

                }

                SettingsRow(
                    icon: "arrow.right.square",
                    title: languageSettings.text(.signOut),
                    color: .saveError,
                    accessibilityIdentifier: "profile.signOut"
                ) {
                    SaveHaptics.tap()
                    Task { await viewModel.signOut() }
                }

                if !PrivyAuthService.shared.isReviewerDemo {
                    SettingsRow(
                        icon: "trash.fill",
                        title: languageSettings.localized(
                            english: "Delete Account",
                            traditionalChinese: "刪除帳號"
                        ),
                        detail: languageSettings.localized(
                            english: "Permanently delete your account and saved data",
                            traditionalChinese: "永久刪除帳號與已儲存資料"
                        ),
                        color: .saveError,
                        accessibilityIdentifier: "profile.deleteAccount"
                    ) {
                        SaveHaptics.tap()
                        showDeleteAccountConfirmation = true
                    }
                    .disabled(viewModel.isDeletingAccount)
                }
            }
            .padding(.horizontal, SaveTheme.Spacing.md)
            .padding(.top, SaveTheme.Spacing.lg)
            .padding(.bottom, SaveTheme.Spacing.xl)
            .background(SaveAtlasPalette.paper, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(SaveAtlasPalette.line.opacity(0.3)) }
            .padding(.horizontal)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profile.controlPocket")

            PassportCountingRulesPanel(stats: passportStats)

            PassportVisibilityPanel(
                places: visibilityPlaces,
                onUpdate: updatePlaceVisibility
            )
            .id("profile.sharingPrivacy")
        }
    }


    private var passportIdentity: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 18) {
                Button { editIdentity() } label: {
                    ProfileAvatarView(avatarURLString: viewModel.profile.avatarUrl, localAvatarData: viewModel.localAvatarData, size: 72)
                }
                .buttonStyle(.plain).disabled(PrivyAuthService.shared.isReviewerDemo)
                .accessibilityLabel(languageSettings.localized(english: "Change Passport photo", traditionalChinese: "變更護照照片"))
                .accessibilityIdentifier("profile.editAvatar")
                Spacer(minLength: 0)
            }
            Text(viewModel.profile.displayName).font(SaveAtlasType.strong(22))
            Text(languageSettings.localized(english: "Places I dream of. Places I remember.", traditionalChinese: "收藏想去的風景，分享走過的日常。"))
                .font(SaveAtlasType.body(13)).foregroundStyle(SaveAtlasPalette.muted)
            HStack(spacing: 10) {
                Button { editIdentity() } label: {
                    Text(languageSettings.localized(english: "Edit profile", traditionalChinese: "編輯個人資料")).frame(maxWidth: .infinity, minHeight: 38)
                }.disabled(PrivyAuthService.shared.isReviewerDemo).accessibilityIdentifier("profile.edit")
            }
            .font(SaveAtlasType.strong(13)).buttonStyle(.bordered).tint(SaveAtlasPalette.forest)
        }
        .foregroundStyle(SaveAtlasPalette.forest)
    }

    private func profileCount(_ count: Int?, title: String) -> some View {
        VStack(spacing: 4) {
            Text(count.map(String.init) ?? "—").font(SaveAtlasType.strong(21)).monospacedDigit()
            Text(title).font(SaveAtlasType.body(12))
        }.frame(maxWidth: .infinity, minHeight: 48)
    }

    private func editIdentity() {
        draftDisplayName = viewModel.profile.displayName
        draftAvatarData = nil
        showEditProfile = true
    }

    var body: some View {
        // Root tab already lives in ContentView's NavigationStack. Nesting
        // another stack here steals later Home → Saves pushes after a
        // Passport visit (FiveTabLanding). Sheet Passport still owns a
        // stack so settings and connections do not use Home's path.
        Group {
            if isRootTab {
                passportRoot
            } else {
                NavigationStack {
                    passportRoot
                }
            }
        }
        .onChange(of: requestsConnections) { _, requested in
            if requested { opensConnections = !compactAccountOnly; requestsConnections = false }
        }
        .onAppear {
            if requestsConnections { opensConnections = !compactAccountOnly; requestsConnections = false }
            if localSavedPlaces.isEmpty { localSavedPlaces = savedPlaces }
            refreshOfflineVaultSnapshot()
        }
        .onChange(of: savedPlaces.count) { _, _ in
            localSavedPlaces = savedPlaces
            refreshOfflineVaultSnapshot()
        }
        .task(id: currentUserID) {
            viewModel.resetForCurrentSession()
            draftAvatarData = nil
            showEditProfile = false
            localSavedPlaces = savedPlaces
            refreshOfflineVaultSnapshot()
            refreshFieldStreak()
            hasSharedInvite = SavePassportInviteShareStore.shared.hasSharedInvite
            if !compactAccountOnly { inviteURLAvailable = await onLoadMyReferralURL() != nil }
            await viewModel.loadProfile()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !compactAccountOnly { refreshFieldStreak() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshFieldStreak()
        }
        .onChange(of: savedPlaces) { _, places in
            localSavedPlaces = places
            refreshOfflineVaultSnapshot()
            refreshFieldStreak()
        }
        .onChange(of: opensConnections) { _, isOpen in
            guard !isOpen else { return }
            hasSharedInvite = SavePassportInviteShareStore.shared.hasSharedInvite
            opensListsDirectly = false
        }
        .sheet(item: $visitFocusPlace) { place in
            visitMissionSheet(place)
        }
        .sheet(isPresented: $showEditProfile) {
            EditProfileSheet(
                displayName: $draftDisplayName,
                avatarURLString: viewModel.profile.avatarUrl,
                selectedAvatarData: $draftAvatarData,
                localAvatarData: viewModel.localAvatarData,
                isSaving: viewModel.isSaving,
                errorMessage: viewModel.errorMessage,
                onCancel: { showEditProfile = false },
                onSave: {
                    let saved = await viewModel.updateProfile(displayName: draftDisplayName, avatarData: draftAvatarData)
                    if saved { showEditProfile = false }
                }
            )
        }
        .fullScreenCover(isPresented: $showTutorial) {
            OnboardingView(isReplay: true) { _ in
                showTutorial = false
            }
        }
        .sheet(isPresented: $showLanguageSettings) {
            LegacyLanguageSettingsSheet()
        }
        .fullScreenCover(isPresented: $showProPaywall) {
            SaveProPaywallView(trigger: .passport)
        }
        .confirmationDialog(
            languageSettings.localized(
                english: "Permanently delete your account?",
                traditionalChinese: "要永久刪除帳號嗎？"
            ),
            isPresented: $showDeleteAccountConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                languageSettings.localized(english: "Delete Account", traditionalChinese: "刪除帳號"),
                role: .destructive
            ) {
                Task { _ = await viewModel.deleteAccount() }
            }
            Button(languageSettings.localized(english: "Cancel", traditionalChinese: "取消"), role: .cancel) {}
        } message: {
            Text(languageSettings.localized(
                english: "This deletes your Savvy account and saved places. This cannot be undone.",
                traditionalChinese: "這會刪除你的 Savvy 帳號與已儲存地點，而且無法復原。"
            ))
        }
#if SAVVY_MAIN_APP
        .environment(\.compactProfileAppearance, usesCompactAccountAppearance)
#endif
    }

    private var localMemoryTitle: String {
        switch languageSettings.language {
        case .english: return "Raw local memory"
        case .traditionalChinese: return "原始本機記憶"
        }
    }

    private var localMemoryDetail: String {
        switch languageSettings.language {
        case .english: return "Captured clue inbox"
        case .traditionalChinese: return "已捕捉線索的收件匣"
        }
    }

    private var visibilityPlaces: [Place] {
        guard let focused = shareFocusPlace else { return passportPlaces }
        return [focused] + passportPlaces.filter { $0.id != focused.id }
    }

    private var connectionsDestination: PassportConnectionsView {
        PassportConnectionsView(
            collaborativeLists: collaborativeLists,
            followedFriends: followedFriends,
            isLoadingFollowedFriends: isLoadingFollowedFriends,
            hasMoreFollowedFriends: hasMoreFollowedFriends,
            onCreateList: onCreateList,
            onShareListURL: onShareListURL,
            onShareListLink: onShareListLink,
            onLoadMyReferralURL: onLoadMyReferralURL,
            onOpenListOnMap: onOpenListOnMap,
            currentUserID: currentUserID,
            onRefreshLists: onRefreshLists,
            onLoadListMembers: onLoadListMembers,
            onRemoveListMember: onRemoveListMember,
            onLoadListShareCodes: onLoadListShareCodes,
            onRevokeListShareCode: onRevokeListShareCode,
            onFollowReferral: onFollowReferral,
            onRefreshFollowedFriends: onRefreshFollowedFriends,
            onSearchFollowedFriends: onSearchFollowedFriends,
            onLoadMoreFollowedFriends: onLoadMoreFollowedFriends,
            onUnfollowFriend: onUnfollowFriend,
            initiallyShowLists: opensListsDirectly,
            onSharedInvite: markInviteShared
        )
    }

    private func handleTodayMission(
        _ missionID: SavePassportTodayMissionID,
        scrollProxy: ScrollViewProxy? = nil
    ) {
        switch missionID {
        case .confirmWaitingClue:
            onReviewAll()
        case .markVisitedStamp:
            visitError = nil
            visitFocusPlace = SavePassportTodayCatalog.firstVisitEligiblePlace(in: passportPlaces)
            withAnimation(SaveTheme.Motion.standardSpring) {
                scrollProxy?.scrollTo("profile.today", anchor: .center)
            }
        case .shareRecommendation:
            shareFocusPlace = SavePassportTodayCatalog.firstShareEligiblePlace(in: passportPlaces)
            withAnimation(SaveTheme.Motion.standardSpring) {
                scrollProxy?.scrollTo("profile.posts", anchor: .top)
            }
        case .inviteOrFollowFriend:
            opensConnections = true
        }
    }

    private func markInviteShared() {
        SavePassportInviteShareStore.shared.markShared()
        hasSharedInvite = true
    }

    private func refreshFieldStreak() {
        recentFieldActivity = SavePassportFieldStreakStore.shared.recentActivity
        fieldStreak = SavePassportFieldStreakStore.shared.currentStreak
        hasFieldActionToday = SavePassportFieldStreakStore.shared.hasFieldActionToday
    }

    @discardableResult
    private func markPlaceVisited(_ place: Place) async -> Bool {
        var updated = place
        updated.status = .visited
        do {
            try await onUpdatePlace(updated)
            SavePassportFieldStreakStore.shared.recordFieldAction()
            refreshFieldStreak()
            if let index = localSavedPlaces.firstIndex(where: { $0.id == place.id }) {
                localSavedPlaces[index].status = .visited
            }
            return true
        } catch {
            visitError = languageSettings.localized(
                english: "Couldn’t update this place. Please try again.",
                traditionalChinese: "暫時無法更新這個地點，請再試一次。"
            )
            return false
        }
    }

    private func visitMissionSheet(_ place: Place) -> some View {
        VStack(alignment: .leading, spacing: SaveTheme.Spacing.md) {
            HStack(spacing: SaveTheme.Spacing.md) {
                PassportIconButton(systemName: "xmark") {
                    SaveHaptics.tap()
                    visitFocusPlace = nil
                }
                .accessibilityLabel(languageSettings.localized(english: "Close", traditionalChinese: "關閉"))

                VStack(alignment: .leading, spacing: 2) {
                    Text(languageSettings.localized(
                        english: "MARK VISITED",
                        traditionalChinese: "標記去過"
                    ))
                    .font(SaveAtlasType.strong(11))
                    .tracking(0.9)
                    .foregroundStyle(SaveAtlasPalette.forest)
                    Text(place.name)
                        .font(SaveAtlasType.body(13))
                        .foregroundStyle(SaveAtlasPalette.muted)
                        .lineLimit(2)
                }
            }

            Text(languageSettings.localized(
                english: "Mark a saved place as visited to complete today’s activity.",
                traditionalChinese: "將一個已存地點標記為去過，完成今天的探索紀錄。"
            ))
            .font(SaveAtlasType.body(13))
            .foregroundStyle(SaveAtlasPalette.ink)

            Button {
                SaveHaptics.tap()
                isUpdatingVisit = true
                visitError = nil
                Task {
                    defer { isUpdatingVisit = false }
                    let didVisit = await markPlaceVisited(place)
                    if didVisit {
                        visitFocusPlace = nil
                    }
                }
            } label: {
                Text(languageSettings.localized(english: "Mark visited", traditionalChinese: "標記去過"))
                    .font(SaveAtlasType.strong(15))
                    .foregroundStyle(SaveAtlasPalette.paper)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(SaveAtlasPalette.coral, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isUpdatingVisit)
            .accessibilityIdentifier("profile.today.markVisitedConfirm")
            if isUpdatingVisit { ProgressView() }
            if let visitError {
                Text(visitError)
                    .font(SaveAtlasType.body(13))
                    .foregroundStyle(SaveAtlasPalette.ink)
                    .accessibilityIdentifier("profile.today.visitError")
            }

            Spacer(minLength: 0)
        }
        .padding(SaveTheme.Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(SaveDottedBackground().ignoresSafeArea())
        .presentationDetents([.medium])
    }


    private func updatePlaceVisibility(_ place: Place, visibility: PlaceVisibility) async throws {
        try await onUpdatePlaceVisibility(place, visibility)
        if let index = localSavedPlaces.firstIndex(where: { $0.id == place.id }) {
            localSavedPlaces[index].visibility = visibility
        }
        if shareFocusPlace?.id == place.id {
            shareFocusPlace?.visibility = visibility
        }
    }
}

// MARK: - Passport Connections

private struct PassportConnectionsView: View {
    private enum Section: String, CaseIterable {
        case friends
        case lists
    }

    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.dismiss) private var dismiss

    let collaborativeLists: [SaveCollaborativeList]
    let followedFriends: [SaveFollowedFriend]
    let isLoadingFollowedFriends: Bool
    let hasMoreFollowedFriends: Bool
    let onCreateList: (String, String?) -> Void
    let onShareListURL: (SaveCollaborativeList, SaveListRole) -> URL?
    let onShareListLink: (SaveCollaborativeList, SaveListRole) async -> URL?
    let onLoadMyReferralURL: () async -> URL?
    let onOpenListOnMap: (SaveCollaborativeList) -> Void
    let currentUserID: String?
    let onRefreshLists: () async -> Void
    let onLoadListMembers: (SaveCollaborativeList) async -> [SaveListMemberInfo]
    let onRemoveListMember: (SaveListMemberInfo, SaveCollaborativeList) async throws -> Void
    let onLoadListShareCodes: (SaveCollaborativeList) async -> [SaveListShareCodeInfo]
    let onRevokeListShareCode: (SaveListShareCodeInfo, SaveCollaborativeList) async throws -> Void
    let onFollowReferral: (String) async throws -> Void
    let onRefreshFollowedFriends: () async -> Void
    let onSearchFollowedFriends: (String) async -> Void
    let onLoadMoreFollowedFriends: () async -> Void
    let onUnfollowFriend: (SaveFollowedFriend) async throws -> Void
    var initiallyShowLists = false
    var onSharedInvite: () -> Void = {}

    @State private var selectedSection: Section = .friends
    @State private var referralValue = ""
    @State private var friendQuery = ""
    @State private var listTitle = ""
    @State private var listNote = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var myInviteURL: URL?

    var body: some View {
        ScrollView {
            VStack(spacing: SaveTheme.Spacing.lg) {
                topBar
                sectionPicker

                if selectedSection == .friends {
                    friendsSection
                } else {
                    listsSection
                }
            }
            .padding(.horizontal)
            .padding(.bottom, SaveTheme.Spacing.xl)
        }
        .background(SaveDottedBackground().ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard followedFriends.isEmpty else { return }
            await onRefreshFollowedFriends()
        }
        .task {
            guard myInviteURL == nil else { return }
            myInviteURL = await onLoadMyReferralURL()
        }
        // Poll-on-open: server membership/role changes (someone joined, a code
        // was revoked, you were removed) land when the lists section shows.
        .task {
            await onRefreshLists()
        }
        .onAppear {
            if initiallyShowLists { selectedSection = .lists }
        }
        .onChange(of: selectedSection) { _, newSection in
            guard newSection == .lists else { return }
            Task { await onRefreshLists() }
        }
        .accessibilityIdentifier("profile.connections.root")
    }

    private var topBar: some View {
        HStack(spacing: SaveTheme.Spacing.md) {
            PassportIconButton(systemName: "chevron.left") {
                SaveHaptics.tap()
                dismiss()
            }
            .accessibilityLabel(languageSettings.localized(english: "Back to Passport", traditionalChinese: "返回護照"))
            .accessibilityIdentifier("profile.connections.back")

            VStack(alignment: .leading, spacing: 2) {
                Text(languageSettings.localized(english: "PASSPORT CONNECTIONS", traditionalChinese: "護照連線"))
                    .font(SaveAtlasType.strong(11))
                    .tracking(1.1)
                    .foregroundStyle(SaveAtlasPalette.forest)
                Text(languageSettings.localized(
                    english: "People and shared place collections",
                    traditionalChinese: "朋友與共享地點清單"
                ))
                .font(SaveAtlasType.body(12))
                .foregroundStyle(SaveAtlasPalette.muted)
            }

            Spacer()

            SavePostcardPostmark()
                .scaleEffect(0.68)
                .frame(width: 48, height: 34)
                .opacity(0.66)
        }
        .padding(.top, SaveTheme.Spacing.lg)
    }

    private var sectionPicker: some View {
        HStack(spacing: SaveTheme.Spacing.xs) {
            sectionButton(
                .friends,
                title: languageSettings.localized(english: "Friends", traditionalChinese: "朋友"),
                count: followedFriends.count
            )
            sectionButton(
                .lists,
                title: languageSettings.localized(english: "Lists", traditionalChinese: "清單"),
                count: collaborativeLists.count
            )
        }
        .padding(5)
        .background(SaveAtlasPalette.paper.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SaveAtlasPalette.line.opacity(0.45), lineWidth: 1)
        }
    }

    private func sectionButton(_ section: Section, title: String, count: Int) -> some View {
        Button {
            SaveHaptics.tap()
            selectedSection = section
            errorMessage = nil
        } label: {
            HStack(spacing: 6) {
                Text(title)
                Text("\(count)")
                    .font(SaveAtlasType.strong(11))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(SaveAtlasPalette.paper.opacity(0.72), in: Capsule())
            }
            .font(SaveAtlasType.strong(13))
            .foregroundStyle(SaveAtlasPalette.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(
                selectedSection == section ? SaveAtlasPalette.mint.opacity(0.72) : .clear,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("profile.connections.\(section.rawValue)")
    }

    private var friendsSection: some View {
        VStack(spacing: SaveTheme.Spacing.md) {
            // Hidden while nil (API unconfigured or the referral fetch failed)
            // so there is never a dead share button.
            if let myInviteURL {
                ShareLink(item: myInviteURL) {
                    HStack(spacing: SaveTheme.Spacing.md) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(SaveAtlasPalette.forest)
                            .frame(width: 44, height: 44)
                            .background(SaveAtlasPalette.honey.opacity(0.55), in: SavePostcardSealShape())

                        VStack(alignment: .leading, spacing: 3) {
                            Text(languageSettings.localized(english: "My invite link", traditionalChinese: "我的邀請連結"))
                                .font(SaveAtlasType.strong(15))
                                .foregroundStyle(SaveAtlasPalette.ink)
                            Text(languageSettings.localized(
                                english: "Friends who open it follow you",
                                traditionalChinese: "朋友打開後就會追蹤你"
                            ))
                            .font(SaveAtlasType.body(12))
                            .foregroundStyle(SaveAtlasPalette.muted)
                        }

                        Spacer()

                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(SaveAtlasPalette.forest)
                    }
                    .padding(SaveTheme.Spacing.md)
                    .background(SaveAtlasPalette.paper.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(SaveAtlasPalette.honey.opacity(0.78), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded {
                    onSharedInvite()
                })
                .accessibilityIdentifier("profile.connections.myInvite")
            }

            postcardPocket(
                eyebrow: languageSettings.localized(english: "FOLLOW A FRIEND", traditionalChinese: "追蹤朋友"),
                title: languageSettings.localized(english: "Paste their Savvy link", traditionalChinese: "貼上對方的 Savvy 連結")
            ) {
                TextField(
                    languageSettings.localized(english: "Referral link or code", traditionalChinese: "邀請連結或代碼"),
                    text: $referralValue
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(SaveTheme.Spacing.md)
                .background(SaveAtlasPalette.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(SaveAtlasPalette.line.opacity(0.50), lineWidth: 1)
                }
                .accessibilityIdentifier("profile.connections.referral")

                Button {
                    followFriend()
                } label: {
                    Label(
                        languageSettings.localized(english: "Follow", traditionalChinese: "追蹤"),
                        systemImage: "person.badge.plus"
                    )
                    .font(SaveAtlasType.strong(13))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(SaveAtlasPalette.coral, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isWorking || referralValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("profile.connections.follow")
            }

            VStack(spacing: SaveTheme.Spacing.sm) {
                HStack(spacing: SaveTheme.Spacing.sm) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(SaveAtlasPalette.muted)
                    TextField(
                        languageSettings.localized(english: "Search friends", traditionalChinese: "搜尋朋友"),
                        text: $friendQuery
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    Button {
                        Task { await onSearchFollowedFriends(friendQuery) }
                    } label: {
                        Image(systemName: "arrow.right.circle.fill")
                            .foregroundStyle(SaveAtlasPalette.forest)
                    }
                    .accessibilityLabel(languageSettings.localized(english: "Search", traditionalChinese: "搜尋"))
                }
                .padding(SaveTheme.Spacing.md)
                .background(SaveAtlasPalette.paper.opacity(0.94), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(SaveAtlasPalette.line.opacity(0.45), lineWidth: 1)
                }

                if isLoadingFollowedFriends && followedFriends.isEmpty {
                    ProgressView()
                        .tint(SaveAtlasPalette.forest)
                        .padding(.vertical, SaveTheme.Spacing.xl)
                } else if followedFriends.isEmpty {
                    emptyTicket(
                        title: languageSettings.localized(english: "No friends here yet", traditionalChinese: "還沒有朋友"),
                        detail: languageSettings.localized(
                            english: "A friend link keeps this list intentional — it never changes your map automatically.",
                            traditionalChinese: "貼上朋友連結即可追蹤；朋友內容不會自動改動你的地圖。"
                        )
                    )
                } else {
                    ForEach(followedFriends) { friend in
                        friendTicket(friend)
                    }
                }

                if hasMoreFollowedFriends {
                    Button {
                        Task { await onLoadMoreFollowedFriends() }
                    } label: {
                        Text(languageSettings.localized(english: "Load more", traditionalChinese: "載入更多"))
                            .font(SaveAtlasType.strong(13))
                            .foregroundStyle(SaveAtlasPalette.forest)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingFollowedFriends)
                }
            }

            inlineError
        }
    }

    private var listsSection: some View {
        VStack(spacing: SaveTheme.Spacing.md) {
            postcardPocket(
                eyebrow: languageSettings.localized(english: "NEW SHARED LIST", traditionalChinese: "新增共享清單"),
                title: languageSettings.localized(english: "Collect places with people", traditionalChinese: "和朋友一起整理地點")
            ) {
                TextField(
                    languageSettings.localized(english: "List name", traditionalChinese: "清單名稱"),
                    text: $listTitle
                )
                .padding(SaveTheme.Spacing.md)
                .background(SaveAtlasPalette.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                TextField(
                    languageSettings.localized(english: "Optional note", traditionalChinese: "備註（可選）"),
                    text: $listNote,
                    axis: .vertical
                )
                .lineLimit(2...4)
                .padding(SaveTheme.Spacing.md)
                .background(SaveAtlasPalette.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    let title = listTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { return }
                    onCreateList(title, listNote)
                    listTitle = ""
                    listNote = ""
                    SaveHaptics.stamp()
                } label: {
                    Label(
                        languageSettings.localized(english: "Create list", traditionalChinese: "建立清單"),
                        systemImage: "plus"
                    )
                    .font(SaveAtlasType.strong(13))
                    .foregroundStyle(SaveAtlasPalette.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(SaveAtlasPalette.honey, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(listTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("profile.connections.createList")
            }

            if collaborativeLists.isEmpty {
                emptyTicket(
                    title: languageSettings.localized(english: "No shared lists yet", traditionalChinese: "還沒有共享清單"),
                    detail: languageSettings.localized(
                        english: "Create one here, then add confirmed Map Stamps from their postcard.",
                        traditionalChinese: "在這裡建立，再從地圖章明信片加入已確認地點。"
                    )
                )
            } else {
                ForEach(collaborativeLists) { list in
                    listTicket(list)
                }
            }

            inlineError
        }
    }

    private func postcardPocket<Content: View>(
        eyebrow: String,
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: SaveTheme.Spacing.md) {
            Text(eyebrow)
                .font(SaveAtlasType.strong(10))
                .tracking(1.05)
                .foregroundStyle(SaveAtlasPalette.coral)
            Text(title)
                .font(SaveAtlasType.display(22))
                .foregroundStyle(SaveAtlasPalette.forest)
            content()
        }
        .padding(SaveTheme.Spacing.lg)
        .background {
            SavePostcardScallopedRectangle(depth: 4, pitch: 12)
                .fill(SaveAtlasPalette.kraft.opacity(0.28))
        }
        .overlay {
            SavePostcardScallopedRectangle(depth: 4, pitch: 12)
                .stroke(SaveAtlasPalette.kraft.opacity(0.70), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
    }

    private func friendTicket(_ friend: SaveFollowedFriend) -> some View {
        HStack(spacing: SaveTheme.Spacing.md) {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(SaveAtlasPalette.forest)
                .frame(width: 48, height: 48)
                .background(SaveAtlasPalette.mint.opacity(0.62), in: SavePostcardSealShape())

            VStack(alignment: .leading, spacing: 3) {
                Text(friend.displayName)
                    .font(SaveAtlasType.strong(15))
                    .foregroundStyle(SaveAtlasPalette.ink)
                if let handle = friend.handleLabel {
                    Text(handle)
                        .font(SaveAtlasType.body(12))
                        .foregroundStyle(SaveAtlasPalette.muted)
                }
            }

            Spacer()

            Button {
                Task { await unfollow(friend) }
            } label: {
                Image(systemName: "person.crop.circle.badge.minus")
                    .foregroundStyle(SaveAtlasPalette.coral)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(languageSettings.localized(english: "Unfollow", traditionalChinese: "取消追蹤"))
        }
        .padding(SaveTheme.Spacing.md)
        .background(SaveAtlasPalette.paper.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SaveAtlasPalette.mint.opacity(0.72), lineWidth: 1)
        }
    }

    private func listTicket(_ list: SaveCollaborativeList) -> some View {
        VStack(alignment: .leading, spacing: SaveTheme.Spacing.sm) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(list.title)
                        .font(SaveAtlasType.strong(16))
                        .foregroundStyle(SaveAtlasPalette.forest)
                    Text("\(list.placeCountLabel) · \(list.ownerDisplayName)")
                        .font(SaveAtlasType.body(12))
                        .foregroundStyle(SaveAtlasPalette.muted)
                }
                Spacer()
                Text(list.viewerRole.displayName.uppercased())
                    .font(SaveAtlasType.strong(9))
                    .tracking(0.7)
                    .foregroundStyle(SaveAtlasPalette.forest)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(SaveAtlasPalette.mint.opacity(0.62), in: Capsule())
            }

            if let note = list.note, !note.isEmpty {
                Text(note)
                    .font(SaveAtlasType.body(12))
                    .foregroundStyle(SaveAtlasPalette.ink)
                    .lineLimit(3)
            }

            HStack(spacing: SaveTheme.Spacing.sm) {
                Button {
                    onOpenListOnMap(list)
                } label: {
                    Label(
                        languageSettings.localized(english: "Show on Map", traditionalChinese: "在地圖顯示"),
                        systemImage: "map"
                    )
                    .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("profile.connections.openList")

                ListShareLinkControl(
                    list: list,
                    legacyURL: onShareListURL(list, .viewer),
                    resolve: onShareListLink
                )

                // Members/share-code management only exists server-side, so
                // local-only lists get no dead Manage entry.
                if list.serverBacked {
                    NavigationLink {
                        ListManageView(
                            list: list,
                            currentUserID: currentUserID,
                            onLoadMembers: onLoadListMembers,
                            onRemoveMember: onRemoveListMember,
                            onLoadShareCodes: onLoadListShareCodes,
                            onRevokeShareCode: onRevokeListShareCode
                        )
                    } label: {
                        Label(
                            languageSettings.localized(english: "Manage", traditionalChinese: "管理"),
                            systemImage: "person.2.badge.gearshape"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .simultaneousGesture(TapGesture().onEnded { SaveHaptics.tap() })
                    .accessibilityIdentifier("profile.connections.manageList")
                }
            }
            .font(SaveAtlasType.strong(12))
            .foregroundStyle(SaveAtlasPalette.ink)
            .buttonStyle(.bordered)
            .tint(SaveAtlasPalette.kraft)
        }
        .padding(SaveTheme.Spacing.md)
        .background {
            SavePostcardScallopedRectangle(depth: 3, pitch: 11)
                .fill(SaveAtlasPalette.mint.opacity(0.18))
        }
        .overlay {
            SavePostcardScallopedRectangle(depth: 3, pitch: 11)
                .stroke(SaveAtlasPalette.mint.opacity(0.76), lineWidth: 1)
        }
    }

    private func emptyTicket(title: String, detail: String) -> some View {
        VStack(spacing: SaveTheme.Spacing.sm) {
            Image(systemName: "envelope.open")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(SaveAtlasPalette.kraft)
            Text(title)
                .font(SaveAtlasType.strong(15))
                .foregroundStyle(SaveAtlasPalette.forest)
            Text(detail)
                .font(SaveAtlasType.body(12))
                .foregroundStyle(SaveAtlasPalette.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(SaveTheme.Spacing.lg)
        .background(SaveAtlasPalette.paper.opacity(0.86), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SaveAtlasPalette.line.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
    }

    @ViewBuilder
    private var inlineError: some View {
        if let errorMessage {
            Text(errorMessage)
                .font(SaveAtlasType.body(12))
                .foregroundStyle(Color.saveError)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SaveTheme.Spacing.md)
                .background(Color.saveError.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func followFriend() {
        let value = referralValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        isWorking = true
        errorMessage = nil
        Task {
            do {
                try await onFollowReferral(value)
                referralValue = ""
                SaveHaptics.stamp()
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func unfollow(_ friend: SaveFollowedFriend) async {
        errorMessage = nil
        do {
            try await onUnfollowFriend(friend)
            SaveHaptics.tap()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Share button for a list ticket. Shows the legacy base64 viewer link
/// immediately (never a dead button) and swaps in the server short-code URL
/// once `resolve` returns it.
private struct ListShareLinkControl: View {
    @Environment(\.appLanguageSettings) private var languageSettings

    let list: SaveCollaborativeList
    let legacyURL: URL?
    let resolve: (SaveCollaborativeList, SaveListRole) async -> URL?

    @State private var resolvedURL: URL?

    var body: some View {
        if let url = resolvedURL ?? legacyURL ?? list.shareURL(role: .viewer) {
            ShareLink(item: url) {
                Label(
                    languageSettings.localized(english: "Share", traditionalChinese: "分享"),
                    systemImage: "square.and.arrow.up"
                )
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("profile.connections.shareList")
            .task(id: list.id) {
                guard resolvedURL == nil else { return }
                resolvedURL = await resolve(list, .viewer)
            }
        }
    }
}

// MARK: - List Management

/// Member + share-code management for one server-backed collaborative list.
/// Owners remove members and revoke share codes; everyone else can only
/// leave the list. All mutations round-trip through the Savvy backend.
private struct ListManageView: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.dismiss) private var dismiss

    let list: SaveCollaborativeList
    let currentUserID: String?
    let onLoadMembers: (SaveCollaborativeList) async -> [SaveListMemberInfo]
    let onRemoveMember: (SaveListMemberInfo, SaveCollaborativeList) async throws -> Void
    let onLoadShareCodes: (SaveCollaborativeList) async -> [SaveListShareCodeInfo]
    let onRevokeShareCode: (SaveListShareCodeInfo, SaveCollaborativeList) async throws -> Void

    @State private var members: [SaveListMemberInfo] = []
    @State private var shareCodes: [SaveListShareCodeInfo] = []
    @State private var isLoadingMembers = true
    @State private var isLoadingShareCodes = true
    @State private var memberPendingRemoval: SaveListMemberInfo?
    @State private var codePendingRevoke: SaveListShareCodeInfo?
    @State private var isLeaveConfirmationPresented = false
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var isOwner: Bool {
        list.viewerRole == .owner
    }

    var body: some View {
        ScrollView {
            VStack(spacing: SaveTheme.Spacing.lg) {
                topBar
                membersSection

                if isOwner {
                    shareCodesSection
                } else {
                    leaveButton
                }

                inlineError
            }
            .padding(.horizontal)
            .padding(.bottom, SaveTheme.Spacing.xl)
        }
        .background(SaveDottedBackground().ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            members = await onLoadMembers(list)
            isLoadingMembers = false
        }
        .task {
            guard isOwner else {
                isLoadingShareCodes = false
                return
            }
            shareCodes = await onLoadShareCodes(list)
            isLoadingShareCodes = false
        }
        .confirmationDialog(
            languageSettings.localized(english: "Remove this member?", traditionalChinese: "要移除這位成員嗎？"),
            isPresented: Binding(
                get: { memberPendingRemoval != nil },
                set: { if !$0 { memberPendingRemoval = nil } }
            ),
            titleVisibility: .visible,
            presenting: memberPendingRemoval
        ) { member in
            Button(
                languageSettings.localized(english: "Remove \(member.displayName)", traditionalChinese: "移除 \(member.displayName)"),
                role: .destructive
            ) {
                Task { await remove(member) }
            }
        } message: { member in
            Text(languageSettings.localized(
                english: "\(member.displayName) loses access to \"\(list.title)\". Their own saved places stay untouched.",
                traditionalChinese: "\(member.displayName) 將失去「\(list.title)」的存取權；對方自己收藏的地點不受影響。"
            ))
        }
        .confirmationDialog(
            languageSettings.localized(english: "Revoke this share code?", traditionalChinese: "要撤銷這個分享碼嗎？"),
            isPresented: Binding(
                get: { codePendingRevoke != nil },
                set: { if !$0 { codePendingRevoke = nil } }
            ),
            titleVisibility: .visible,
            presenting: codePendingRevoke
        ) { code in
            Button(
                languageSettings.localized(english: "Revoke code", traditionalChinese: "撤銷分享碼"),
                role: .destructive
            ) {
                Task { await revoke(code) }
            }
        } message: { _ in
            Text(languageSettings.localized(
                english: "The link stops working for new joiners. People already in the list keep access.",
                traditionalChinese: "連結將無法再加入新成員；已加入的成員仍保有存取權。"
            ))
        }
        .confirmationDialog(
            languageSettings.localized(english: "Leave this list?", traditionalChinese: "要退出這個清單嗎？"),
            isPresented: $isLeaveConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(
                languageSettings.localized(english: "Leave list", traditionalChinese: "退出清單"),
                role: .destructive
            ) {
                Task { await leave() }
            }
        } message: {
            Text(languageSettings.localized(
                english: "\"\(list.title)\" disappears from your passport. Rejoin any time with a fresh share link.",
                traditionalChinese: "「\(list.title)」會從你的護照移除；之後可用新的分享連結再加入。"
            ))
        }
        .accessibilityIdentifier("profile.connections.manageList.root")
    }

    private var topBar: some View {
        HStack(spacing: SaveTheme.Spacing.md) {
            PassportIconButton(systemName: "chevron.left") {
                SaveHaptics.tap()
                dismiss()
            }
            .accessibilityLabel(languageSettings.localized(english: "Back to connections", traditionalChinese: "返回連線"))
            .accessibilityIdentifier("profile.connections.manageList.back")

            VStack(alignment: .leading, spacing: 2) {
                Text(languageSettings.localized(english: "MANAGE LIST", traditionalChinese: "管理清單"))
                    .font(SaveAtlasType.strong(11))
                    .tracking(1.1)
                    .foregroundStyle(SaveAtlasPalette.forest)
                Text(list.title)
                    .font(SaveAtlasType.body(12))
                    .foregroundStyle(SaveAtlasPalette.muted)
                    .lineLimit(1)
            }

            Spacer()

            Text(list.viewerRole.displayName.uppercased())
                .font(SaveAtlasType.strong(9))
                .tracking(0.7)
                .foregroundStyle(SaveAtlasPalette.forest)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(SaveAtlasPalette.mint.opacity(0.62), in: Capsule())
        }
        .padding(.top, SaveTheme.Spacing.lg)
    }

    private var membersSection: some View {
        VStack(alignment: .leading, spacing: SaveTheme.Spacing.sm) {
            Text(languageSettings.localized(english: "MEMBERS", traditionalChinese: "成員"))
                .font(SaveAtlasType.strong(10))
                .tracking(1.05)
                .foregroundStyle(SaveAtlasPalette.coral)

            if isLoadingMembers {
                ProgressView()
                    .tint(SaveAtlasPalette.forest)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, SaveTheme.Spacing.lg)
            } else if members.isEmpty {
                Text(languageSettings.localized(
                    english: "Couldn't load members. Check your connection and reopen this page.",
                    traditionalChinese: "無法載入成員，請確認網路後再重開此頁。"
                ))
                .font(SaveAtlasType.body(12))
                .foregroundStyle(SaveAtlasPalette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SaveTheme.Spacing.md)
            } else {
                ForEach(members) { member in
                    memberRow(member)
                }
            }
        }
    }

    private func memberRow(_ member: SaveListMemberInfo) -> some View {
        HStack(spacing: SaveTheme.Spacing.md) {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(SaveAtlasPalette.forest)
                .frame(width: 42, height: 42)
                .background(SaveAtlasPalette.mint.opacity(0.62), in: SavePostcardSealShape())

            VStack(alignment: .leading, spacing: 3) {
                Text(isSelf(member)
                    ? languageSettings.localized(english: "\(member.displayName) (You)", traditionalChinese: "\(member.displayName)（你）")
                    : member.displayName)
                    .font(SaveAtlasType.strong(14))
                    .foregroundStyle(SaveAtlasPalette.ink)
                if let joinedAt = member.joinedAt {
                    Text(languageSettings.localized(
                        english: "Joined \(joinedAt.formatted(date: .abbreviated, time: .omitted))",
                        traditionalChinese: "加入於 \(joinedAt.formatted(date: .abbreviated, time: .omitted))"
                    ))
                    .font(SaveAtlasType.body(11))
                    .foregroundStyle(SaveAtlasPalette.muted)
                }
            }

            Spacer()

            Text(member.role.displayName.uppercased())
                .font(SaveAtlasType.strong(9))
                .tracking(0.7)
                .foregroundStyle(SaveAtlasPalette.forest)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(SaveAtlasPalette.honey.opacity(0.55), in: Capsule())

            // The backend rejects owner self-removal (409), so the minus only
            // renders for other members.
            if isOwner, !isSelf(member) {
                Button {
                    SaveHaptics.tap()
                    memberPendingRemoval = member
                } label: {
                    Image(systemName: "person.crop.circle.badge.minus")
                        .foregroundStyle(SaveAtlasPalette.coral)
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)
                .disabled(isWorking)
                .accessibilityLabel(languageSettings.localized(english: "Remove member", traditionalChinese: "移除成員"))
                .accessibilityIdentifier("profile.connections.removeMember")
            }
        }
        .padding(SaveTheme.Spacing.md)
        .background(SaveAtlasPalette.paper.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SaveAtlasPalette.mint.opacity(0.72), lineWidth: 1)
        }
    }

    private var shareCodesSection: some View {
        VStack(alignment: .leading, spacing: SaveTheme.Spacing.sm) {
            Text(languageSettings.localized(english: "SHARE CODES", traditionalChinese: "分享碼"))
                .font(SaveAtlasType.strong(10))
                .tracking(1.05)
                .foregroundStyle(SaveAtlasPalette.coral)

            if isLoadingShareCodes {
                ProgressView()
                    .tint(SaveAtlasPalette.forest)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, SaveTheme.Spacing.lg)
            } else if shareCodes.isEmpty {
                Text(languageSettings.localized(
                    english: "No active share codes. Tap Share on the list to mint one.",
                    traditionalChinese: "目前沒有分享碼；在清單上點「分享」即可產生。"
                ))
                .font(SaveAtlasType.body(12))
                .foregroundStyle(SaveAtlasPalette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SaveTheme.Spacing.md)
            } else {
                ForEach(shareCodes) { code in
                    shareCodeRow(code)
                }
            }
        }
    }

    private func shareCodeRow(_ code: SaveListShareCodeInfo) -> some View {
        HStack(spacing: SaveTheme.Spacing.md) {
            Image(systemName: "link")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(SaveAtlasPalette.forest)
                .frame(width: 42, height: 42)
                .background(SaveAtlasPalette.honey.opacity(0.55), in: SavePostcardSealShape())

            VStack(alignment: .leading, spacing: 3) {
                Text(code.code)
                    .font(SaveAtlasType.strong(13))
                    .foregroundStyle(SaveAtlasPalette.ink)
                    .lineLimit(1)
                Text(expiryLabel(for: code))
                    .font(SaveAtlasType.body(11))
                    .foregroundStyle(SaveAtlasPalette.muted)
            }

            Spacer()

            Text(code.role.displayName.uppercased())
                .font(SaveAtlasType.strong(9))
                .tracking(0.7)
                .foregroundStyle(SaveAtlasPalette.forest)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(SaveAtlasPalette.mint.opacity(0.62), in: Capsule())

            Button {
                SaveHaptics.tap()
                codePendingRevoke = code
            } label: {
                Image(systemName: "xmark.circle")
                    .foregroundStyle(SaveAtlasPalette.coral)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
            .accessibilityLabel(languageSettings.localized(english: "Revoke share code", traditionalChinese: "撤銷分享碼"))
            .accessibilityIdentifier("profile.connections.revokeCode")
        }
        .padding(SaveTheme.Spacing.md)
        .background(SaveAtlasPalette.paper.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SaveAtlasPalette.honey.opacity(0.72), lineWidth: 1)
        }
    }

    private var leaveButton: some View {
        Button {
            SaveHaptics.tap()
            isLeaveConfirmationPresented = true
        } label: {
            Label(
                languageSettings.localized(english: "Leave list", traditionalChinese: "退出清單"),
                systemImage: "rectangle.portrait.and.arrow.right"
            )
            .font(SaveAtlasType.strong(13))
            .foregroundStyle(Color.saveError)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(Color.saveError.opacity(0.08), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(Color.saveError.opacity(0.45), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(isWorking || currentUserID == nil)
        .accessibilityIdentifier("profile.connections.leaveList")
    }

    @ViewBuilder
    private var inlineError: some View {
        if let errorMessage {
            Text(errorMessage)
                .font(SaveAtlasType.body(12))
                .foregroundStyle(Color.saveError)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SaveTheme.Spacing.md)
                .background(Color.saveError.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func isSelf(_ member: SaveListMemberInfo) -> Bool {
        guard let currentUserID else { return false }
        return member.userID == currentUserID
    }

    private func expiryLabel(for code: SaveListShareCodeInfo) -> String {
        guard let expiresAt = code.expiresAt else {
            return languageSettings.localized(english: "Never expires", traditionalChinese: "永不過期")
        }
        let formatted = expiresAt.formatted(date: .abbreviated, time: .shortened)
        return languageSettings.localized(english: "Expires \(formatted)", traditionalChinese: "到期：\(formatted)")
    }

    private func remove(_ member: SaveListMemberInfo) async {
        isWorking = true
        errorMessage = nil
        do {
            try await onRemoveMember(member, list)
            members.removeAll { $0.userID == member.userID }
            SaveHaptics.tap()
        } catch {
            errorMessage = error.localizedDescription
        }
        isWorking = false
    }

    private func revoke(_ code: SaveListShareCodeInfo) async {
        isWorking = true
        errorMessage = nil
        do {
            try await onRevokeShareCode(code, list)
            shareCodes = await onLoadShareCodes(list)
            SaveHaptics.tap()
        } catch {
            errorMessage = error.localizedDescription
        }
        isWorking = false
    }

    private func leave() async {
        guard let currentUserID else { return }
        isWorking = true
        errorMessage = nil
        let selfMember = members.first { $0.userID == currentUserID }
            ?? SaveListMemberInfo(userID: currentUserID, role: list.viewerRole, displayName: "You")
        do {
            try await onRemoveMember(selfMember, list)
            SaveHaptics.stamp()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isWorking = false
    }
}

// MARK: - Edit Profile

private struct EditProfileSheet: View {
    @Environment(\.appLanguageSettings) private var languageSettings
#if SAVVY_MAIN_APP
    @Environment(\.compactProfileAppearance) private var compactAppearance
#endif
    @Binding var displayName: String
    let avatarURLString: String?
    @Binding var selectedAvatarData: Data?
    let localAvatarData: Data?
    let isSaving: Bool
    let errorMessage: String?
    let onCancel: () -> Void
    let onSave: () async -> Void
    @FocusState private var isNameFocused: Bool
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var photoError: String?

    var body: some View {
        Group {
#if SAVVY_MAIN_APP
            if compactAppearance { compactBody } else { legacyBody }
#else
            legacyBody
#endif
        }
        .onAppear {
            isNameFocused = true
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task { await loadSelectedPhoto(item) }
        }
    }

#if SAVVY_MAIN_APP
    private var compactBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(spacing: 16) {
                        EditableProfileAvatar(avatarURLString: avatarURLString,
                                              selectedAvatarData: selectedAvatarData,
                                              localAvatarData: localAvatarData)
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label(languageSettings.localized(english: "Choose photo", traditionalChinese: "選擇照片"), systemImage: "camera")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(ProfileEditsPalette.ink)
                                .padding(.horizontal, 18).frame(minHeight: 44)
                                .background(ProfileEditsPalette.surface, in: Capsule())
                                .overlay(Capsule().stroke(ProfileEditsPalette.hairline, lineWidth: 1))
                        }
                        .savvyPressFeedback().disabled(isSaving)
                        .accessibilityIdentifier("profile.editPhoto")
                        Text(languageSettings.localized(
                            english: "Your photo is saved for this account on this device.",
                            traditionalChinese: "照片會保存在這台裝置，僅用於此帳號。"))
                            .font(.caption).foregroundStyle(ProfileEditsPalette.muted)
                            .multilineTextAlignment(.center)
                        if let photoError { Text(photoError).font(.caption).foregroundStyle(ProfileEditsPalette.destructive) }
                    }
                    .frame(maxWidth: .infinity).compactProfileCard()

                    VStack(alignment: .leading, spacing: 12) {
                        Text(languageSettings.text(.passportName))
                            .font(.caption.weight(.semibold)).foregroundStyle(ProfileEditsPalette.muted)
                        TextField(languageSettings.text(.name), text: $displayName)
                            .font(.title3.weight(.semibold)).foregroundStyle(ProfileEditsPalette.ink)
                            .textInputAutocapitalization(.words).focused($isNameFocused)
                            .padding(.horizontal, 14).frame(minHeight: 52)
                            .background(ProfileEditsPalette.surface, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(ProfileEditsPalette.hairline, lineWidth: 1))
                            .savvyInputFeedback()
                            .accessibilityIdentifier("profile.editName")
                        if let errorMessage {
                            Text(errorMessage).font(.subheadline).foregroundStyle(ProfileEditsPalette.destructive)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(languageSettings.text(.accountManagedByLogin))
                                .font(.caption).foregroundStyle(ProfileEditsPalette.muted)
                        }
                    }.compactProfileCard()
                }.padding(20)
            }
            .background(ProfileEditsPalette.canvas.ignoresSafeArea()).tint(ProfileEditsPalette.ink)
            .navigationTitle(languageSettings.localized(english: "Edit profile", traditionalChinese: "編輯個人資料"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(languageSettings.localized(english: "Cancel", traditionalChinese: "取消")) {
                        SaveHaptics.tap()
                        onCancel()
                    }.frame(minWidth: 44, minHeight: 44).disabled(isSaving)
                        .savvyPressFeedback(plain: false)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        SaveHaptics.stamp()
                        Task { await onSave() }
                    } label: {
                        Text(isSaving ? languageSettings.text(.saving) : languageSettings.text(.save))
                            .font(.subheadline.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
                    }.disabled(isSaving).savvyPressFeedback(plain: false)
                        .accessibilityIdentifier("profile.editSave")
                }
            }
        }
    }
#endif

    private var legacyBody: some View {
        let photoTitle = languageSettings.localized(english: "Choose photo", traditionalChinese: "選擇照片")
        let inkColor = Color.saveInk
        let horizontalPadding = SaveTheme.Spacing.md
        let honeyColor = SaveAtlasPalette.kraft
        let notebookLineColor = SaveAtlasPalette.line

        return NavigationStack {
            VStack(spacing: SaveTheme.Spacing.lg) {
                HStack(spacing: SaveTheme.Spacing.md) {
                    Button(action: {
                        SaveHaptics.tap()
                        onCancel()
                    }) {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.saveInk)
                            .frame(width: 38, height: 38)
                            .background(SaveAtlasPalette.paper)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(SaveAtlasPalette.line, lineWidth: 1.4)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(isSaving)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(languageSettings.text(.editPassport))
                            .font(SaveTheme.Typography.entryTitle)
                            .foregroundColor(.saveInk)
                        Text(languageSettings.text(.editPassportDescription))
                            .font(SaveTheme.Typography.supporting)
                            .foregroundColor(.saveMutedText)
                    }

                    Spacer()

                    Button {
                        SaveHaptics.stamp()
                        Task { await onSave() }
                    } label: {
                        Text(isSaving ? languageSettings.text(.saving) : languageSettings.text(.save))
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, SaveTheme.Spacing.md)
                            .frame(height: 38)
                            .background(SaveAtlasPalette.coral)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(isSaving)
                    .accessibilityIdentifier("profile.editSave")
                }
                .padding(.horizontal)
                .padding(.top, SaveTheme.Spacing.lg)

                VStack(spacing: SaveTheme.Spacing.sm) {
                    EditableProfileAvatar(
                        avatarURLString: avatarURLString,
                        selectedAvatarData: selectedAvatarData,
                        localAvatarData: localAvatarData
                    )

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Label(photoTitle, systemImage: "camera.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(inkColor)
                            .padding(.horizontal, horizontalPadding)
                            .frame(height: 36)
                            .background(honeyColor.opacity(0.42))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(notebookLineColor, lineWidth: 1.4)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving)
                    Text(languageSettings.localized(
                        english: "Your photo is saved for this account on this device.",
                        traditionalChinese: "照片會保存在這台裝置，僅用於此帳號。"
                    ))
                    .font(SaveTheme.Typography.supporting)
                    .foregroundStyle(SaveAtlasPalette.muted)

                    if let photoError {
                        Text(photoError)
                            .font(SaveTheme.Typography.supporting)
                            .foregroundColor(.saveError)
                    }
                }
                .padding(SaveTheme.Spacing.lg)
                .saveAtlasPaper(radius: 20)
                .padding(.horizontal)

                VStack(alignment: .leading, spacing: SaveTheme.Spacing.sm) {
                    Text(languageSettings.text(.passportName))
                        .font(SaveTheme.Typography.eyebrow)
                        .foregroundColor(.saveCocoa)

                    TextField(languageSettings.text(.name), text: $displayName)
                        .font(.title3.weight(.bold))
                        .foregroundColor(.saveInk)
                        .textInputAutocapitalization(.words)
                        .focused($isNameFocused)
                        .padding(SaveTheme.Spacing.md)
                        .saveAtlasPaper(radius: 14)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(SaveTheme.Typography.supporting)
                            .foregroundColor(.saveError)
                    } else {
                        Text(languageSettings.text(.accountManagedByLogin))
                            .font(SaveTheme.Typography.supporting)
                            .foregroundColor(.saveMutedText)
                    }
                }
                .padding(SaveTheme.Spacing.lg)
                .saveAtlasPaper(radius: 20)
                .padding(.horizontal)

                Spacer()
            }
            .background(SaveDottedBackground().ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func loadSelectedPhoto(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                photoError = languageSettings.localized(english: "Couldn’t load that photo.", traditionalChinese: "無法載入這張照片。")
                return
            }
            selectedAvatarData = data
            photoError = nil
        } catch {
            photoError = error.localizedDescription
        }
    }
}

// MARK: - Today on Savvy


// MARK: - Field streak

private struct PassportFieldStreakStrip: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let streak: Int
    let hasActionToday: Bool
    let recentActivity: [Bool]

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: SaveTheme.Spacing.md) {
                SavePostcardPerforatedMedallion(
                    systemName: "flame.fill",
                    tint: hasActionToday ? SaveAtlasPalette.coral : SaveAtlasPalette.kraft,
                    edge: SaveAtlasPalette.forest
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(languageSettings.localized(
                        english: "DAILY STREAK",
                        traditionalChinese: "每日探索"
                    ))
                    .font(SaveAtlasType.strong(11))
                    .tracking(0.7)
                    .foregroundStyle(SaveAtlasPalette.forest)

                    Text(streakTitle)
                        .font(SaveAtlasType.strong(18))
                        .foregroundStyle(SaveAtlasPalette.ink)

                    Text(streakDetail)
                        .font(SaveAtlasType.body(12))
                        .foregroundStyle(SaveAtlasPalette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                ForEach(Array(recentActivity.enumerated()), id: \.offset) { index, completed in
                    Image(systemName: completed ? "checkmark" : "minus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(completed ? SaveAtlasPalette.forest : SaveAtlasPalette.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background(completed ? SaveAtlasPalette.mint : SaveAtlasPalette.canvas, in: Capsule())
                        .overlay { Capsule().stroke(index == 6 ? SaveAtlasPalette.forest : .clear, lineWidth: 1) }
                }
            }
            .accessibilityLabel(languageSettings.localized(
                english: "Last seven days, \(recentActivity.filter { $0 }.count) completed; today is last",
                traditionalChinese: "最近七天完成 \(recentActivity.filter { $0 }.count) 天，最右邊是今天"
            ))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background {
            SavePostcardScallopedRectangle(depth: 4, pitch: 12)
                .fill(SaveAtlasPalette.paper)
        }
        .overlay {
            SavePostcardScallopedRectangle(depth: 4, pitch: 12)
                .stroke(
                    SaveAtlasPalette.kraft.opacity(0.82),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                )
        }
        .shadow(color: SaveAtlasPalette.ink.opacity(0.07), radius: 6, y: 3)
        .padding(.horizontal)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(streakTitle + ". " + streakDetail)
    }

    private var streakTitle: String {
        if streak <= 0 {
            return languageSettings.localized(
                english: "Start your streak today",
                traditionalChinese: "從今天開始累積"
            )
        }
        return languageSettings.localized(
            english: "\(streak)-day streak",
            traditionalChinese: "連續 \(streak) 天"
        )
    }

    private var streakDetail: String {
        if hasActionToday {
            return languageSettings.localized(
                english: "Today is complete. One place, one day at a time.",
                traditionalChinese: "今天已完成，每天一個地點，慢慢累積。"
            )
        }
        return languageSettings.localized(
            english: "Save one place or mark a place visited today. Activity is kept on this device.",
            traditionalChinese: "今天存一個地點，或將一個地點標記為去過。紀錄保留在此裝置。"
        )
    }
}

private struct PassportTodayOnSavvyStrip: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @State private var expanded = false
    let missions: [SavePassportTodayMission]
    let onSelect: (SavePassportTodayMissionID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(languageSettings.localized(english: "Your quests", traditionalChinese: "你的探索任務"))
                    .font(SaveAtlasType.strong(17))
                    .foregroundStyle(SaveAtlasPalette.forest)
                Spacer()
                if missions.count > 1 {
                    Button {
                        expanded.toggle()
                    } label: {
                        Label(languageSettings.localized(english: expanded ? "Less" : "All \(missions.count)", traditionalChinese: expanded ? "收起" : "全部 \(missions.count) 項"), systemImage: expanded ? "chevron.up" : "chevron.down")
                            .font(SaveAtlasType.body(12)).frame(minHeight: 44)
                    }.accessibilityIdentifier("profile.today.expand")
                }
            }
            VStack(spacing: 0) {
                ForEach(expanded ? missions : Array(missions.prefix(1))) { mission in
                    PassportTodayMissionRow(mission: mission) {
                        SaveHaptics.tap()
                        onSelect(mission.id)
                    }
                    if expanded && mission.id != missions.last?.id {
                        Rectangle()
                            .fill(SaveAtlasPalette.line.opacity(0.2))
                            .frame(height: 1)
                            .padding(.leading, 62)
                            .padding(.trailing, 16)
                    }
                }
            }
            .saveAtlasPaper(radius: 18)
        }
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.today")
    }
}

private struct PassportTodayMissionRow: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let mission: SavePassportTodayMission
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: SaveTheme.Spacing.md) {
                Image(systemName: iconName)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(SaveAtlasPalette.forest)
                    .frame(width: 36, height: 40)
                    .background(medallionTint.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(SaveAtlasType.strong(15))
                        .foregroundStyle(SaveAtlasPalette.forest)
                    Text(detail)
                        .font(SaveAtlasType.body(12))
                        .foregroundStyle(SaveAtlasPalette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(SaveAtlasPalette.muted)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(rowAccessibilityIdentifier)
    }

    private var rowAccessibilityIdentifier: String {
        switch mission.id {
        case .confirmWaitingClue:
            return "profile.today.confirmWaitingClue"
        case .markVisitedStamp:
            return "profile.today.markVisitedStamp"
        case .shareRecommendation:
            return "profile.today.shareRecommendation"
        case .inviteOrFollowFriend:
            return "profile.today.inviteFriend"
        }
    }

    private var title: String {
        switch mission.id {
        case .confirmWaitingClue:
            return languageSettings.localized(
                english: "Confirm a waiting clue",
                traditionalChinese: "確認一個待審線索"
            )
        case .markVisitedStamp:
            return languageSettings.localized(
                english: "Mark one Map Stamp visited",
                traditionalChinese: "把一個地圖章標成去過"
            )
        case .shareRecommendation:
            return languageSettings.localized(
                english: "Share one Map Stamp",
                traditionalChinese: "分享一個地圖章推薦"
            )
        case .inviteOrFollowFriend:
            return languageSettings.localized(
                english: "Invite or follow a friend",
                traditionalChinese: "邀請或追蹤朋友"
            )
        }
    }

    private var detail: String {
        switch mission.id {
        case .confirmWaitingClue:
            return languageSettings.localized(
                english: "Choose which places belong in your memory",
                traditionalChinese: "看看哪些地點值得留下"
            )
        case .markVisitedStamp:
            return languageSettings.localized(
                english: "Keep a memory of somewhere you’ve been",
                traditionalChinese: "把走過的地方留在記憶裡"
            )
        case .shareRecommendation:
            return languageSettings.localized(
                english: "Let friends discover a place you recommend",
                traditionalChinese: "讓朋友發現你推薦的好地方"
            )
        case .inviteOrFollowFriend:
            return languageSettings.localized(
                english: "Find inspiration in a friend’s places",
                traditionalChinese: "從朋友的地點找些新靈感"
            )
        }
    }

    private var iconName: String {
        switch mission.id {
        case .confirmWaitingClue:
            return "circle.hexagongrid"
        case .markVisitedStamp:
            return "figure.walk"
        case .shareRecommendation:
            return "square.and.arrow.up"
        case .inviteOrFollowFriend:
            return "person.badge.plus"
        }
    }

    private var medallionTint: Color {
        switch mission.id {
        case .confirmWaitingClue:
            return SaveAtlasPalette.coral
        case .markVisitedStamp:
            return SaveAtlasPalette.mint
        case .shareRecommendation:
            return SaveAtlasPalette.mint
        case .inviteOrFollowFriend:
            return SaveAtlasPalette.kraft
        }
    }
}

// MARK: - Passport

private struct PassportTopBar: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let waitingClues: Int
    let allowsEditing: Bool
    let showsCloseButton: Bool
    let onClose: () -> Void
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: SaveTheme.Spacing.md) {
            if showsCloseButton {
                PassportIconButton(systemName: "xmark", action: onClose)
                    .accessibilityIdentifier("profile.close")
            }

            VStack(alignment: .leading, spacing: 6) {
                SaveDisplayTitle(text: "Savvy", pointSize: 22)
                    .accessibilityLabel("Savvy")
                    .accessibilityIdentifier("profile.brandLogo")
                Text(languageSettings.localized(english: "Your personal atlas", traditionalChinese: "你的私人地點圖鑑"))
                    .font(SaveAtlasType.body(12))
                    .foregroundStyle(SaveAtlasPalette.muted)
            }

            Spacer()

            if allowsEditing {
                Button(action: onEdit) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(SaveAtlasPalette.ink)
                        .frame(width: 44, height: 44)
                        .background(SaveAtlasPalette.paper, in: RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(SaveAtlasPalette.kraft.opacity(0.68), lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(languageSettings.localized(english: "Settings", traditionalChinese: "設定"))
                .accessibilityIdentifier("profile.settings")
            }
        }
        .padding(.vertical, SaveTheme.Spacing.xs)
    }
}

private struct PassportIconButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(SaveAtlasPalette.ink)
                .frame(width: 44, height: 44)
                .background(SaveAtlasPalette.paper.opacity(0.90), in: Circle())
                .overlay {
                    Circle().stroke(SaveAtlasPalette.line.opacity(0.40), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }
}

private struct EditableProfileAvatar: View {
#if SAVVY_MAIN_APP
    @Environment(\.compactProfileAppearance) private var compactAppearance
#endif
    let avatarURLString: String?
    let selectedAvatarData: Data?
    let localAvatarData: Data?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let selectedAvatarData, let image = UIImage(data: selectedAvatarData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ProfileAvatarView(avatarURLString: avatarURLString, localAvatarData: localAvatarData, size: 92)
            }

            Image(systemName: "camera.fill")
                .font(.caption.weight(.bold))
                .foregroundColor(avatarInk)
                .frame(width: 28, height: 28)
                .background(avatarFill)
                .overlay(Circle().stroke(avatarRim, lineWidth: 1.2))
                .clipShape(Circle())
                .offset(x: 2, y: 2)
        }
        .frame(width: 92, height: 92)
        .clipShape(Circle())
        .overlay(Circle().stroke(avatarRim, lineWidth: 2))
    }

    private var avatarInk: Color {
#if SAVVY_MAIN_APP
        if compactAppearance { return ProfileEditsPalette.ink }
#endif
        return .saveInk
    }

    private var avatarFill: Color {
#if SAVVY_MAIN_APP
        if compactAppearance { return ProfileEditsPalette.surface }
#endif
        return SaveAtlasPalette.kraft
    }

    private var avatarRim: Color {
#if SAVVY_MAIN_APP
        if compactAppearance { return ProfileEditsPalette.hairline }
#endif
        return SaveAtlasPalette.line
    }
}

private struct ProfileAvatarView: View {
#if SAVVY_MAIN_APP
    @Environment(\.compactProfileAppearance) private var compactAppearance
#endif
    let avatarURLString: String?
    var localAvatarData: Data? = nil
    var size: CGFloat

    var body: some View {
        Group {
            if let localAvatarData, let image = UIImage(data: localAvatarData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let localImage {
                Image(uiImage: localImage)
                    .resizable()
                    .scaledToFill()
            } else if let remoteURL {
                CachedAsyncImage(url: remoteURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        Image("SavvyLogo")
                            .resizable()
                            .scaledToFill()
                    }
                }
            } else {
                Image("SavvyLogo")
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(avatarRim, lineWidth: 1.6))
    }

    private var avatarRim: Color {
#if SAVVY_MAIN_APP
        if compactAppearance { return ProfileEditsPalette.hairline }
#endif
        return SaveAtlasPalette.line
    }

    private var remoteURL: URL? {
        guard let avatarURLString,
              let url = URL(string: avatarURLString),
              url.isFileURL == false
        else { return nil }
        return url
    }

    private var localImage: UIImage? {
        guard let avatarURLString,
              let url = URL(string: avatarURLString),
              url.isFileURL
        else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

private struct PassportStampSection: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let stats: PassportStats

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(languageSettings.localized(english: "Your place memory", traditionalChinese: "你的地點記憶"))
                .font(SaveAtlasType.strong(17))
                .foregroundStyle(SaveAtlasPalette.forest)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 1) {
                stat(stats.savedCount, title: languageSettings.localized(english: "Map Stamps", traditionalChinese: "地圖章"), symbol: "mappin", tint: SaveAtlasPalette.mint)
                stat(stats.visitedCount, title: languageSettings.text(.visited), symbol: "figure.walk", tint: SaveAtlasPalette.mint)
                stat(stats.citiesCount, title: languageSettings.text(.cities), symbol: "building.2", tint: SaveAtlasPalette.kraft)
                stat(stats.waitingClues, title: languageSettings.text(.waitingClues), symbol: "tray", tint: SaveAtlasPalette.sky)
            }
            .background(SaveAtlasPalette.line.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            Text(languageSettings.localized(english: "Visited places are marked by you.", traditionalChinese: "去過的地點由你自己標記。"))
                .font(SaveAtlasType.body(12))
                .foregroundStyle(SaveAtlasPalette.muted)
            if !stats.cityNames.isEmpty {
                DisclosureGroup(languageSettings.text(.cities)) {
                    PassportCityStrip(cityNames: stats.cityNames)
                }
                .font(SaveAtlasType.body(14))
                .tint(SaveAtlasPalette.forest)
            }
        }
        .padding(.horizontal, 16)
    }

    private func stat(_ count: Int, title: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(SaveAtlasPalette.forest)
                    .padding(5)
                    .background(tint.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                Text(title).foregroundStyle(SaveAtlasPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(SaveAtlasType.body(14))
            Spacer(minLength: 4)
            Text(count.formatted())
                .font(SaveAtlasType.strong(22, relativeTo: .title2))
                .foregroundStyle(SaveAtlasPalette.forest)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(SaveAtlasPalette.paper)
        .accessibilityElement(children: .combine)
    }
}

private struct PassportCityStrip: View {
    let cityNames: [String]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: SaveTheme.Spacing.xs) {
                ForEach(cityNames.prefix(8), id: \.self) { city in
                    Text(city)
                        .font(SaveTheme.Typography.stamp)
                        .foregroundColor(.saveInk)
                        .lineLimit(1)
                        .padding(.horizontal, SaveTheme.Spacing.sm)
                        .padding(.vertical, SaveTheme.Spacing.xs)
                        .background(SaveAtlasPalette.kraft.opacity(0.2))
                        .overlay(Capsule().stroke(SaveAtlasPalette.line.opacity(0.62), lineWidth: 1))
                        .clipShape(Capsule())
                }
            }
            .padding(.vertical, 1)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }
}

private struct PassportCountingRulesPanel: View {
    @Environment(\.appLanguageSettings) private var languageSettings
#if SAVVY_MAIN_APP
    @Environment(\.compactProfileAppearance) private var compactAppearance
#endif
    let stats: PassportStats

    @ViewBuilder
    var body: some View {
#if SAVVY_MAIN_APP
        if compactAppearance {
            VStack(alignment: .leading, spacing: 10) {
                Label(title, systemImage: "info.circle")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(ProfileEditsPalette.ink)
                Text(cityRule).font(.caption).foregroundStyle(ProfileEditsPalette.muted)
                Text(visitedRule).font(.caption).foregroundStyle(ProfileEditsPalette.muted)
            }.compactProfileCard()
        } else { legacyBody }
#else
        legacyBody
#endif
    }

    private var legacyBody: some View {
        HStack(alignment: .top, spacing: 16) {
            SavePostcardPostmark()
                .scaleEffect(0.82)
                .frame(width: 66, height: 56)

            VStack(alignment: .leading, spacing: SaveTheme.Spacing.sm) {
                Text(title.uppercased())
                    .font(SaveAtlasType.strong(10))
                    .tracking(0.9)
                    .foregroundStyle(SaveAtlasPalette.forest)
                Text(cityRule)
                    .font(SaveAtlasType.body(12))
                    .foregroundStyle(SaveAtlasPalette.muted)
                Text(visitedRule)
                    .font(SaveAtlasType.body(12))
                    .foregroundStyle(SaveAtlasPalette.muted)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(SaveAtlasPalette.paper.opacity(0.74))
        .overlay {
            RoundedRectangle(cornerRadius: 2)
                .stroke(
                    SaveAtlasPalette.line.opacity(0.48),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                )
        }
        .padding(.horizontal)
    }

    private var title: String {
        switch languageSettings.language {
        case .english: return "How Passport counts stamps"
        case .traditionalChinese: return "護照印章怎麼計算"
        }
    }

    private var cityRule: String {
        switch languageSettings.language {
        case .english: return "Cities come from the city or area in saved place addresses."
        case .traditionalChinese: return "城市會從已存地點地址裡的城市或區域整理出來。"
        }
    }

    private var visitedRule: String {
        switch languageSettings.language {
        case .english: return "Visited counts places you marked visited in Savvy."
        case .traditionalChinese: return "去過數量只計算你自己標記為去過的地點。"
        }
    }
}

private struct PassportVisibilityPanel: View {
    @Environment(\.appLanguageSettings) private var languageSettings
#if SAVVY_MAIN_APP
    @Environment(\.compactProfileAppearance) private var compactAppearance
#endif
    let places: [Place]
    let onUpdate: (Place, PlaceVisibility) async throws -> Void
    @State private var showsSharedRatings = false

    @ViewBuilder
    var body: some View {
#if SAVVY_MAIN_APP
        if compactAppearance { compactBody } else { legacyBody }
#else
        legacyBody
#endif
    }

#if SAVVY_MAIN_APP
    private var compactBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(languageSettings.localized(english: "Sharing & Privacy", traditionalChinese: "分享與隱私"), systemImage: "hand.raised")
                .font(.subheadline.weight(.semibold)).foregroundStyle(ProfileEditsPalette.ink)
            Button { showsSharedRatings = true } label: {
                CompactProfileRow(icon: "star",
                                  title: languageSettings.localized(english: "Shared restaurant ratings", traditionalChinese: "已分享的餐廳評分"))
            }
            .buttonStyle(.plain).accessibilityIdentifier("profile.sharedRatings")
            .sheet(isPresented: $showsSharedRatings) { PassportSharedRatingsSheet(places: places) }
            Text(places.isEmpty
                 ? languageSettings.localized(english: "Save places first, then choose which memories stay private or become shareable links.", traditionalChinese: "先保存地點。私人只自己看；朋友、公開連結與分享推薦依每個地點設定。")
                 : languageSettings.localized(english: "Each place keeps its own setting: private, friends, link, or Origin recommendation. Private notes stay private.", traditionalChinese: "每個地點各自設定：私人、朋友、公開連結或 Origin 推薦；私人筆記維持私密。"))
                .font(.caption).foregroundStyle(ProfileEditsPalette.muted)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(places.prefix(4)) { place in
                PassportVisibilityRow(place: place, onUpdate: onUpdate)
            }
        }.compactProfileCard()
    }
#endif

    private var legacyBody: some View {
        VStack(alignment: .leading, spacing: SaveTheme.Spacing.sm) {
            HStack(spacing: SaveTheme.Spacing.sm) {
                SavePostcardPerforatedMedallion(
                    systemName: "person.2.wave.2.fill",
                    tint: SaveAtlasPalette.mint,
                    edge: SaveAtlasPalette.forest
                )
                Text(languageSettings.localized(
                    english: "SHARING & PRIVACY",
                    traditionalChinese: "分享與隱私"
                ))
                    .font(SaveAtlasType.strong(11))
                    .tracking(0.9)
                    .foregroundStyle(SaveAtlasPalette.forest)
                Spacer()
            }

            Button {
                showsSharedRatings = true
            } label: {
                HStack {
                    Text(languageSettings.localized(
                        english: "Shared restaurant ratings",
                        traditionalChinese: "已分享的餐廳評分"
                    ))
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(SaveTheme.Typography.supporting)
                .foregroundStyle(SaveAtlasPalette.forest)
                .frame(minHeight: 44)
            }
            .accessibilityIdentifier("profile.sharedRatings")
            .sheet(isPresented: $showsSharedRatings) {
                PassportSharedRatingsSheet(places: places)
            }

            if places.isEmpty {
                Text(languageSettings.localized(
                    english: "Save places first, then choose which memories stay private or become shareable links.",
                    traditionalChinese: "先保存地點。私人只自己看；朋友、公開連結與分享推薦依每個地點設定。"
                ))
                    .font(SaveTheme.Typography.supporting)
                    .foregroundColor(.saveCocoa.opacity(0.72))
            } else {
                Text(languageSettings.localized(
                    english: "Each place keeps its own setting: private, friends, link, or Origin recommendation. Private notes stay private.",
                    traditionalChinese: "每個地點各自設定：私人、朋友、公開連結或 Origin 推薦；私人筆記維持私密。"
                ))
                    .font(SaveTheme.Typography.supporting)
                    .foregroundColor(.saveCocoa.opacity(0.72))

                VStack(spacing: SaveTheme.Spacing.sm) {
                    ForEach(places.prefix(4)) { place in
                        PassportVisibilityRow(place: place, onUpdate: onUpdate)
                    }
                }
            }
        }
        .padding(18)
        .background {
            SavePostcardScallopedRectangle(depth: 3, pitch: 10)
                .fill(SaveAtlasPalette.paper)
        }
        .overlay {
            SavePostcardScallopedRectangle(depth: 3, pitch: 10)
                .stroke(
                    SaveAtlasPalette.mint.opacity(0.90),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                )
        }
        .padding(.horizontal)
    }
}

private struct PassportSharedRatingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguageSettings) private var languageSettings
    @ObservedObject private var auth = PrivyAuthService.shared
    @StateObject private var model = SharedRestaurantRatingsViewModel()
    let places: [Place]
#if SAVVY_MAIN_APP
    @Environment(\.compactProfileAppearance) private var compactAppearance
#endif

    private var ratingsInk: Color {
#if SAVVY_MAIN_APP
        if compactAppearance { return ProfileEditsPalette.ink }
#endif
        return SaveAtlasPalette.forest
    }

    private var ratingsSurface: Color {
#if SAVVY_MAIN_APP
        if compactAppearance { return ProfileEditsPalette.card }
#endif
        return SaveAtlasPalette.paper
    }

    private var ratingsCanvas: Color {
#if SAVVY_MAIN_APP
        if compactAppearance { return ProfileEditsPalette.canvas }
#endif
        return SaveAtlasPalette.canvas
    }

    private var ratingsControlHeight: CGFloat? {
#if SAVVY_MAIN_APP
        if compactAppearance { return 44 }
#endif
        return nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(languageSettings.localized(
                        english: "Stop sharing a rating with friends. Your saved place and personal rating stay in your account.",
                        traditionalChinese: "停止向朋友分享評分。你的已保存地點與個人評分仍會保留。"
                    ))
                    .font(SaveTheme.Typography.supporting)
                    .foregroundStyle(ratingsInk)
                }
                .listRowBackground(ratingsSurface)

                if model.isLoading {
                    ProgressView()
                } else if model.hasError {
                    Section {
                        Text(languageSettings.localized(
                            english: "Couldn’t update shared ratings. Please try again.",
                            traditionalChinese: "無法更新已分享的評分，請再試一次。"
                        ))
                        Button(languageSettings.localized(english: "Retry", traditionalChinese: "重試")) {
                            Task { await model.load() }
                        }
                        .frame(minHeight: ratingsControlHeight)
                    }
                } else if model.ratings.isEmpty {
                    Text(languageSettings.localized(
                        english: "No shared restaurant ratings",
                        traditionalChinese: "沒有已分享的餐廳評分"
                    ))
                    .accessibilityIdentifier("profile.sharedRatings.empty")
                }

                ForEach(model.ratings, id: \.place_id) { rating in
                    VStack(alignment: .leading, spacing: SaveTheme.Spacing.sm) {
                        Text(rating.place_name ?? places.first(where: { $0.id == rating.place_id })?.name
                             ?? languageSettings.localized(english: "Saved restaurant", traditionalChinese: "已保存的餐廳"))
                            .font(SaveTheme.Typography.stamp)
                        if rating.place_name == nil && !places.contains(where: { $0.id == rating.place_id }) {
                            Text(rating.place_id.uuidString)
                                .font(.caption2)
                                .textSelection(.enabled)
                        }
                        HStack {
                            Label(String(format: "%.1f", rating.stars), systemImage: "star.fill")
                            Spacer()
                            Button(languageSettings.localized(english: "Stop sharing", traditionalChinese: "停止分享")) {
                                Task { await model.stopSharing(rating.place_id) }
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: ratingsControlHeight)
                            .disabled(model.withdrawingID != nil || model.isLoading)
                            .accessibilityIdentifier("profile.sharedRatings.withdraw.\(rating.place_id.uuidString)")
                        }
                    }
                    .foregroundStyle(ratingsInk)
                    .listRowBackground(ratingsSurface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(ratingsCanvas)
            .navigationTitle(languageSettings.localized(english: "Shared ratings", traditionalChinese: "已分享的評分"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(languageSettings.localized(english: "Done", traditionalChinese: "完成")) { dismiss() }
                        .frame(minHeight: ratingsControlHeight)
                        .accessibilityIdentifier("profile.sharedRatings.done")
                }
            }
            .tint(ratingsInk)
            .task { await model.load() }
            .onChange(of: auth.sessionGeneration) { _, _ in
                model.invalidate()
                dismiss()
            }
            .onDisappear { model.invalidate() }
        }
    }
}

private struct PassportVisibilityRow: View {
    @Environment(\.appLanguageSettings) private var languageSettings
#if SAVVY_MAIN_APP
    @Environment(\.compactProfileAppearance) private var compactAppearance
#endif
    let place: Place
    let onUpdate: (Place, PlaceVisibility) async throws -> Void
    @State private var selectedVisibility: PlaceVisibility
    @State private var isUpdating = false
    @State private var errorMessage: String?

    init(place: Place, onUpdate: @escaping (Place, PlaceVisibility) async throws -> Void) {
        self.place = place
        self.onUpdate = onUpdate
        _selectedVisibility = State(initialValue: place.effectiveVisibility)
    }

    @ViewBuilder
    var body: some View {
#if SAVVY_MAIN_APP
        if compactAppearance { compactBody } else { legacyBody }
#else
        legacyBody
#endif
    }

#if SAVVY_MAIN_APP
    private var compactBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(place.name).font(.subheadline.weight(.semibold)).foregroundStyle(ProfileEditsPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(errorMessage ?? selectedVisibility.detailText(language: languageSettings.language))
                .font(.caption).foregroundStyle(errorMessage == nil ? ProfileEditsPalette.muted : ProfileEditsPalette.destructive)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Menu {
                    ForEach(PlaceVisibility.allCases, id: \.self) { visibility in
                        Button {
                            Task { await update(visibility) }
                        } label: {
                            Label(visibility.displayName(language: languageSettings.language), systemImage: visibility.systemImage)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isUpdating { ProgressView().controlSize(.small) }
                        else { Image(systemName: selectedVisibility.systemImage) }
                        Text(selectedVisibility.displayName(language: languageSettings.language))
                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                    }
                    .font(.subheadline.weight(.medium)).foregroundStyle(ProfileEditsPalette.ink)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(ProfileEditsPalette.surface, in: Capsule())
                    .overlay(Capsule().stroke(ProfileEditsPalette.hairline, lineWidth: 1))
                }
                .disabled(isUpdating).accessibilityIdentifier("profile.visibility.\(place.id)")
                Spacer(minLength: 4)
                SavePlaceShareButton(content: .place(place)) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .medium))
                        .foregroundStyle(ProfileEditsPalette.ink).frame(width: 44, height: 44)
                        .background(ProfileEditsPalette.surface, in: Circle())
                        .overlay(Circle().stroke(ProfileEditsPalette.hairline, lineWidth: 1))
                }
                .accessibilityLabel(languageSettings.localized(english: "Share \(place.name)", traditionalChinese: "分享 \(place.name)"))
                .accessibilityIdentifier("profile.share.\(place.id)")
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider().overlay(DateTheme.ink.opacity(0.06)) }
        .onChange(of: place.effectiveVisibility) { _, visibility in
            selectedVisibility = visibility
        }
    }
#endif

    private var legacyBody: some View {
        HStack(spacing: SaveTheme.Spacing.md) {
            SaveMemoryBadge(state: .saved(place.category), size: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(place.name)
                    .font(SaveTheme.Typography.stamp)
                    .foregroundColor(.saveInk)
                    .lineLimit(1)
                Text(errorMessage ?? selectedVisibility.detailText(language: languageSettings.language))
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(errorMessage == nil ? .saveCocoa.opacity(0.72) : .saveError)
                    .lineLimit(1)
            }

            Spacer()

            SavePlaceShareButton(content: .place(place)) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(SaveAtlasPalette.forest)
                    .frame(width: 36, height: 36)
                    .background(SaveAtlasPalette.sky.opacity(0.72), in: Circle())
                    .overlay {
                        Circle()
                            .stroke(SaveAtlasPalette.forest.opacity(0.20), lineWidth: 1)
                    }
            }
            .accessibilityLabel(languageSettings.localized(
                english: "Share \(place.name)",
                traditionalChinese: "分享 \(place.name)"
            ))
            .accessibilityIdentifier("profile.share.\(place.id)")

            Menu {
                ForEach(PlaceVisibility.allCases, id: \.self) { visibility in
                    Button {
                        Task { await update(visibility) }
                    } label: {
                        Label(visibility.displayName(language: languageSettings.language), systemImage: visibility.systemImage)
                    }
                }
            } label: {
                HStack(spacing: SaveTheme.Spacing.xs) {
                    if isUpdating {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: selectedVisibility.systemImage)
                    }
                    Text(selectedVisibility.displayName(language: languageSettings.language))
                }
                .font(SaveTheme.Typography.stamp)
                .foregroundColor(.saveInk)
                .padding(.horizontal, SaveTheme.Spacing.sm)
                .padding(.vertical, SaveTheme.Spacing.xs)
                .background(SaveAtlasPalette.paper.opacity(0.76))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(SaveAtlasPalette.line.opacity(0.35), lineWidth: 1))
            }
            .disabled(isUpdating)
            .accessibilityIdentifier("profile.visibility.\(place.id)")
        }
        .padding(.vertical, SaveTheme.Spacing.sm)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(SaveAtlasPalette.line.opacity(0.22))
                .frame(height: 1)
        }
        .onChange(of: place.effectiveVisibility) { _, visibility in
            selectedVisibility = visibility
        }
    }

    private func update(_ visibility: PlaceVisibility) async {
        guard visibility != selectedVisibility else { return }
        SaveHaptics.select()
        let previous = selectedVisibility
        withAnimation(SaveTheme.Motion.standardSpring) {
            selectedVisibility = visibility
        }
        isUpdating = true
        errorMessage = nil
        defer { isUpdating = false }

        do {
            try await onUpdate(place, visibility)
        } catch {
            withAnimation(SaveTheme.Motion.standardSpring) {
                selectedVisibility = previous
            }
            if let privacyError = error as? PlaceVisibilityUpdateError {
                errorMessage = privacyError.message(language: languageSettings.language)
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Settings Row

struct SettingsRow: View {
    let icon: String
    let title: String
    var detail: String? = nil
    let color: Color
    var accessibilityIdentifier: String? = nil
    var action: (() -> Void)?

    @ViewBuilder
    var body: some View {
        if let action {
            Button(action: action) {
                rowContent
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(accessibilityIdentifier ?? "")
        } else {
            rowContent
        }
    }

    private var rowContent: some View {
        HStack(spacing: SaveTheme.Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(SaveAtlasPalette.forest)
                .frame(width: 36, height: 40)
                .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(SaveAtlasType.strong(15))
                    .foregroundStyle(SaveAtlasPalette.forest)

                if let detail {
                    Text(detail)
                        .font(SaveAtlasType.body(12))
                        .foregroundStyle(SaveAtlasPalette.muted)
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(SaveAtlasPalette.muted)
        }
        .padding(.vertical, SaveTheme.Spacing.sm)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(SaveAtlasPalette.kraft.opacity(0.32))
                .frame(height: 1)
                .padding(.leading, 62)
        }
    }
}

private struct LegacyLanguageSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguageSettings) private var languageSettings
#if SAVVY_MAIN_APP
    @Environment(\.compactProfileAppearance) private var compactAppearance
#endif

    @ViewBuilder
    var body: some View {
#if SAVVY_MAIN_APP
        if compactAppearance { compactBody } else { legacyBody }
#else
        legacyBody
#endif
    }

#if SAVVY_MAIN_APP
    private var compactBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(languageSettings.text(.languageDescription))
                        .font(.subheadline).foregroundStyle(DateTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 8) {
                        ForEach(AppLanguagePreference.allCases) { preference in
                            Button {
                                SaveHaptics.select()
                                withAnimation(SaveTheme.Motion.standardSpring) {
                                    languageSettings.preference = preference
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Text(preference.displayName(language: languageSettings.language))
                                        .font(.body.weight(.medium)).foregroundStyle(DateTheme.ink)
                                    Spacer(minLength: 8)
                                    if languageSettings.preference == preference {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(DateTheme.blue)
                                    }
                                }
                                .padding(.horizontal, 16).frame(minHeight: 52)
                                .background(languageSettings.preference == preference ? DateTheme.soft : DateTheme.surface,
                                            in: RoundedRectangle(cornerRadius: 16))
                                .contentShape(RoundedRectangle(cornerRadius: 16))
                            }
                            .savvyPressFeedback()
                            .accessibilityAddTraits(languageSettings.preference == preference ? .isSelected : [])
                            .accessibilityIdentifier("profile.languageOption.\(preference.id)")
                        }
                    }.compactProfileCard()
                }.padding(20)
            }
            .background(DateTheme.canvas.ignoresSafeArea()).tint(DateTheme.blue)
            .navigationTitle(languageSettings.text(.chooseLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(languageSettings.localized(english: "Done", traditionalChinese: "完成")) {
                        SaveHaptics.tap()
                        dismiss()
                    }.frame(minWidth: 44, minHeight: 44)
                        .savvyPressFeedback(plain: false)
                        .accessibilityIdentifier("profile.language.close")
                }
            }
        }
    }
#endif

    private var legacyBody: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: SaveTheme.Spacing.lg) {
                HStack(spacing: SaveTheme.Spacing.md) {
                    Button(action: {
                        SaveHaptics.tap()
                        dismiss()
                    }) {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.saveInk)
                            .frame(width: 38, height: 38)
                            .background(SaveAtlasPalette.paper)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(SaveAtlasPalette.line, lineWidth: 1.4)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    .accessibilityLabel(languageSettings.localized(english: "Close", traditionalChinese: "關閉"))
                    .accessibilityIdentifier("profile.language.close")

                    VStack(alignment: .leading, spacing: SaveTheme.Spacing.xs) {
                        Text(languageSettings.text(.chooseLanguage))
                            .font(SaveTheme.Typography.entryTitle)
                            .foregroundColor(.saveInk)
                        Text(languageSettings.text(.languageDescription))
                            .font(SaveTheme.Typography.supporting)
                            .foregroundColor(.saveMutedText)
                    }
                }
                .padding(.top, SaveTheme.Spacing.lg)

                VStack(spacing: SaveTheme.Spacing.sm) {
                    ForEach(AppLanguagePreference.allCases) { preference in
                        Button {
                            SaveHaptics.select()
                            withAnimation(SaveTheme.Motion.standardSpring) {
                                languageSettings.preference = preference
                            }
                        } label: {
                            HStack(spacing: SaveTheme.Spacing.md) {
                                Text(preference.displayName(language: languageSettings.language))
                                    .font(.headline.weight(.bold))
                                    .foregroundColor(.saveInk)

                                Spacer()

                                if languageSettings.preference == preference {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title3.weight(.bold))
                                        .foregroundColor(.saveSuccess)
                                }
                            }
                            .padding(SaveTheme.Spacing.md)
                            .background(
                                languageSettings.preference == preference
                                ? SaveAtlasPalette.kraft.opacity(0.25)
                                : SaveAtlasPalette.canvas.opacity(0.5)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(SaveAtlasPalette.line.opacity(0.24), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(languageSettings.preference == preference ? .isSelected : [])
                        .accessibilityIdentifier("profile.languageOption.\(preference.id)")
                    }
                }

                Spacer()
            }
            .padding(.horizontal, SaveTheme.Spacing.lg)
            .background(SaveDottedBackground().ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

#Preview {
    ProfileView(requestsConnections: .constant(false))
        .environment(\.appLanguageSettings, AppLanguageSettings())
}
