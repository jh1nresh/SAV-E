import SwiftUI
import PhotosUI
import UIKit

#if SAVVY_MAIN_APP
private enum ProfileEditsPalette {
    static let canvas = Color.white
    static let card = Color(hex: "F2F2F5")
    static let surface = Color.white
    static let ink = Color(hex: "111111")
    static let muted = Color(hex: "6E6E73")
    static let hairline = Color(hex: "E5E5EA")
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
        Color.white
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
    @Environment(\.appLanguageSettings) private var languageSettings
    @StateObject private var viewModel = ProfileViewModel()
    @State private var showEditProfile = false
    @State private var showLanguageSettings = false
    @State private var showProPaywall = false
    @State private var showSignOutConfirmation = false
    @State private var showDeleteAccountConfirmation = false
    @State private var draftDisplayName = ""
    @State private var draftAvatarData: Data?
    @State private var localSavedPlaces: [Place] = []
    @State private var offlineVaultState: OfflineVaultLoadState = .loaded([])
    @State private var isRestoringPurchases = false
    @State private var restoreStatusMessage: String?
    var savedPlaces: [Place] = []
    var onUpdatePlaceVisibility: (Place, PlaceVisibility) async throws -> Void = { _, _ in }
    var currentUserID: String?
    var opensAccountSettings = true
    var compactAccountOnly = true
    var previewOfflineVaultPlaces: [Place]? = nil
    @Binding var requestsConnections: Bool

    /// Same city X/Y Home Collected uses. The sheet mounts with
    /// `localSavedPlaces == []` until `.task` runs; Home already showed
    /// Collected from `savedPlaces`, so do not wait on the local copy.
    private var passportPlaces: [Place] {
        localSavedPlaces.isEmpty ? savedPlaces : localSavedPlaces
    }

    private var passportRoot: some View {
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
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("passport.root")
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
        .preferredColorScheme(.light)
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
                        title: languageSettings.localized(
                            english: "Savvy Pro",
                            traditionalChinese: "Savvy Pro"
                        ),
                        detail: viewModel.profile.isPremium
                            ? languageSettings.localized(
                                english: "Unlimited saved places · Manage subscription",
                                traditionalChinese: "Savvy Pro 無上限・管理訂閱"
                            )
                            : languageSettings.localized(
                                english: "Free \(SAVEProAccessPolicy.freeSavedPlaceLimit) places · Upgrade for unlimited",
                                traditionalChinese: "免費 \(SAVEProAccessPolicy.freeSavedPlaceLimit) 個地點・升級無限收藏"
                            ),
                        accessibilityIdentifier: "profile.pro"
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
                    accessibilityIdentifier: "profile.restorePurchases",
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
            compactButton(
                icon: "globe",
                title: languageSettings.localized(english: "Language", traditionalChinese: "語言設定"),
                detail: languageSettings.preference.displayName(language: languageSettings.language),
                accessibilityIdentifier: "profile.language"
            ) {
                SaveHaptics.tap()
                showLanguageSettings = true
            }
            Divider().overlay(ProfileEditsPalette.hairline)
            compactButton(
                icon: "arrow.right.square",
                title: languageSettings.text(.signOut),
                accessibilityIdentifier: "profile.signOut",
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
                    accessibilityIdentifier: "profile.deleteAccount",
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
                               accessibilityIdentifier: String, destructive: Bool = false, isBusy: Bool = false,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CompactProfileRow(icon: icon, title: title, detail: detail, destructive: destructive, isBusy: isBusy)
        }.savvyPressFeedback().accessibilityIdentifier(accessibilityIdentifier)
    }

    private func editIdentity() {
        draftDisplayName = viewModel.profile.displayName
        draftAvatarData = nil
        showEditProfile = true
    }

    var body: some View {
        NavigationStack {
            passportRoot
        }
        .onChange(of: requestsConnections) { _, requested in
            if requested { requestsConnections = false }
        }
        .onAppear {
            if requestsConnections { requestsConnections = false }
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
            await viewModel.loadProfile()
        }
        .onChange(of: savedPlaces) { _, places in
            localSavedPlaces = places
            refreshOfflineVaultSnapshot()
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
        .sheet(isPresented: $showLanguageSettings) {
            ProfileLanguageSettingsSheet()
        }
        .fullScreenCover(isPresented: $showProPaywall) {
            SavvyPaywallView(trigger: .passport)
                .environment(\.appLanguageSettings, languageSettings)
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
    }
}

// MARK: - Edit Profile

private struct EditProfileSheet: View {
    @Environment(\.appLanguageSettings) private var languageSettings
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
        .onAppear {
            isNameFocused = true
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task { await loadSelectedPhoto(item) }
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

private struct EditableProfileAvatar: View {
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
                .foregroundColor(ProfileEditsPalette.ink)
                .frame(width: 28, height: 28)
                .background(ProfileEditsPalette.surface)
                .overlay(Circle().stroke(ProfileEditsPalette.hairline, lineWidth: 1.2))
                .clipShape(Circle())
                .offset(x: 2, y: 2)
        }
        .frame(width: 92, height: 92)
        .clipShape(Circle())
        .overlay(Circle().stroke(ProfileEditsPalette.hairline, lineWidth: 2))
    }
}

private struct ProfileAvatarView: View {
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
        .overlay(Circle().stroke(ProfileEditsPalette.hairline, lineWidth: 1.6))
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

private struct ProfileLanguageSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguageSettings) private var languageSettings

    var body: some View {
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
}

#Preview {
    ProfileView(requestsConnections: .constant(false))
        .environment(\.appLanguageSettings, AppLanguageSettings())
}
