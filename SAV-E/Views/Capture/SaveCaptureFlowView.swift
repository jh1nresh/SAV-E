import SwiftUI
import UIKit
import PhotosUI
import Vision
import ImageIO

/// Modern Edits Monochrome Light + Liquid Glass capture sheet (`存一個地方`).
/// Preserves the exact import / analyze / single-place confirmation pipeline and all
/// `capture.*` / `ai.quotaExhausted` accessibility identifiers.
struct SaveCaptureFlowView: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    let tripName: String?
    let initialText: String
    let existingPlaces: [Place]
    let onDraftChange: (String) -> Void
    let onImport: (String) async throws -> [UUID]
    let onSaveGoogleTakeoutImport: ([ImportedPlaceDraft]) async throws -> GoogleTakeoutSaveSummary
    let onComplete: ([UUID]) -> Void
    let onCancel: () -> Void
    let onSearchNearby: () -> Void
    var resolveSingleCandidate: (([UUID]) -> PlaceReviewCandidate?)? = nil
    var onConfirmSingleCandidate: ((PlaceReviewCandidate) async throws -> Place)? = nil
    var onSavedSinglePlace: ((Place) -> Void)? = nil
    var onDeferSingleCandidate: (([UUID]) -> Void)? = nil
    @State private var sharedText = ""
    @State private var isAnalyzing = false
    @State private var pendingSingleCandidate: PlaceReviewCandidate?
    @State private var pendingSingleCandidateIDs: [UUID] = []
    @State private var isConfirmingSinglePlace = false
    @State private var singlePlaceHandled = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isPhotoPickerPresented = false
    @State private var isReadingPhoto = false
    @State private var errorMessage: String?
    @State private var isGoogleMapsListHelperExpanded = false
    @State private var isGoogleTakeoutPresented = false
    @FocusState private var isInputFocused: Bool
    @State private var detent: PresentationDetent = Self.raisedMediumDetent
    @State private var entitlements = SaveEntitlementStore.shared

    private enum Appearance {
        static let paper = Color.white
        static let contentBackground = Color.white
        static let surface = Color(hex: "F2F2F5")
        static let card = Color(hex: "F2F2F5")
        static let pill = Color(hex: "E5E5EA")
        static let border = Color(hex: "E5E5EA")
        static let ink = Color(hex: "111111")
        static let muted = Color(hex: "6E6E73")
        static let disabledInk = Color(hex: "8E8E93")
        static let action = Color(hex: "111111")
        static let actionInk = Color.white
        static let errorInk = Color(hex: "D93025")
        static let inputRadius: CGFloat = 18
        static let cardRadius: CGFloat = 20
        static let ctaHeight: CGFloat = 50
        static func body(_ size: CGFloat) -> Font { .system(size: size) }
        static func strong(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
    }

    @ScaledMetric(relativeTo: .body) private var scaledControlHeight = Appearance.ctaHeight
    private var controlHeight: CGFloat {
        max(Appearance.ctaHeight, scaledControlHeight)
    }

    /// Medium + 40pt so the Home peek matches the locked capture mock.
    private static var raisedMediumDetent: PresentationDetent {
        .height((UIScreen.main.bounds.height * 0.5) + 40)
    }

    var body: some View {
        Group {
            if isGoogleTakeoutPresented {
                NavigationStack {
                    GoogleTakeoutImportView(
                        existingPlaces: existingPlaces,
                        onSave: onSaveGoogleTakeoutImport,
                        onClose: { isGoogleTakeoutPresented = false }
                    )
                }
            } else {
                captureStack
            }
        }
        .interactiveDismissDisabled(isAnalyzing || isConfirmingSinglePlace)
        .presentationDetents([Self.raisedMediumDetent, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(Appearance.paper)
        .preferredColorScheme(.light)
        .tint(Appearance.ink)
        // Keep capture.flow on the cover root. Without `.contain`, the
        // identifier collapses this Group and hides takeout.import.root
        // after the in-sheet swap. Do not remount Postal Import.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capture.flow")
        .onAppear {
            if sharedText.isEmpty {
                sharedText = initialText
            }
        }
        .task {
            await entitlements.refresh()
        }
        .photosPicker(isPresented: $isPhotoPickerPresented, selection: $selectedPhoto, matching: .images)
        .task(id: selectedPhoto) {
            await readSelectedPhoto()
        }
        .onChange(of: sharedText) { _, draft in
            onDraftChange(draft)
        }
    }

    private var captureStack: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.top, 18)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let candidate = pendingSingleCandidate {
                            singlePlaceConfirmCard(candidate)
                        } else {
                            inputField

                            optionRows

                            if isGoogleMapsListHelperExpanded {
                                googleMapsListHelperCard
                            }

                            if let recentSavedPlace {
                                recentSaveCard(recentSavedPlace)
                            }

                            takeoutSecondaryLink
                        }

                        if isReadingPhoto {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(Appearance.ink)
                                Text(localized("Reading photo…", "讀取照片中…"))
                                    .font(Appearance.body(13))
                                    .foregroundStyle(Appearance.muted)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(Appearance.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(Appearance.border, lineWidth: 0.5)
                            )
                            .accessibilityIdentifier("capture.readingPhoto")
                        }

                        if let errorMessage {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Appearance.errorInk)
                                    .padding(.top, 1)
                                    .accessibilityHidden(true)
                                Text(errorMessage)
                                    .font(Appearance.body(13))
                                    .foregroundStyle(Appearance.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(Appearance.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(Appearance.border, lineWidth: 0.5)
                            )
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("capture.error")
                        }
                    }
                    .padding(.top, 16)
                    .padding(.bottom, SaveSpace.lg)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)

                if pendingSingleCandidate == nil {
                    // Keep Save as a real sibling. A bottom `safeAreaInset`
                    // painted over Import file so the in-sheet Postal swap
                    // never ran (run 40041793245 hierarchy: both frames
                    // at y≈746 on the half-screen detent).
                    captureSaveBar
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Appearance.contentBackground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var captureSaveBar: some View {
        VStack(spacing: 10) {
            if isAIQuotaExhausted {
                Text(localized(
                    "AI assist is unavailable right now. You can still save a link or import a file.",
                    "目前無法使用 AI 協助。仍可從連結或檔案存地點。"
                ))
                .font(Appearance.body(12.5))
                .foregroundStyle(Appearance.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ai.quotaExhausted")
            }

            Button(action: analyze) {
                HStack(spacing: 8) {
                    if isAnalyzing {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Appearance.actionInk)
                    } else if canSubmitDraft {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    Text(isAnalyzing
                         ? localized("Analyzing…", "分析中…")
                         : localized("Analyze & save", "開始分析並儲存"))
                }
                .font(Appearance.strong(15.5))
                .foregroundStyle(canSubmitDraft ? Appearance.actionInk : Appearance.disabledInk)
                .frame(maxWidth: .infinity)
                .frame(height: controlHeight)
                .background(
                    canSubmitDraft ? Appearance.action : Appearance.pill,
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .disabled(!canSubmitDraft)
            .savvyPressFeedback(prominent: true, plain: false)
            .accessibilityIdentifier("capture.analyze")

            Text(savedCountText)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Appearance.muted)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Appearance.surface, in: Capsule())
                .accessibilityIdentifier("capture.savedCount")
        }
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Appearance.contentBackground)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(localized("Save a place", "存一個地方"))
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(Appearance.ink)
                Text(headerSubtitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Appearance.muted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("capture.header")

            Button {
                if pendingSingleCandidate != nil {
                    deferSinglePlaceConfirmation()
                } else {
                    onCancel()
                }
            } label: {
                closeButtonBadge
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .savvyPressFeedback()
            .disabled(isAnalyzing || isConfirmingSinglePlace)
            .accessibilityLabel(localized("Close capture", "關閉新增線索"))
            .accessibilityIdentifier("capture.close")
            .offset(x: 4, y: -4)
        }
    }

    private var headerSubtitle: String {
        if let tripName {
            return localized(
                "Adding to \(tripName) · IG, Threads, Xiaohongshu or Maps",
                "加入「\(tripName)」・IG · Threads · 小紅書 · 地圖連結或店名"
            )
        }
        return localized(
            "IG · Threads · Xiaohongshu · Google Maps link or name",
            "IG · Threads · 小紅書 · Google Maps 連結或店名"
        )
    }

    @ViewBuilder
    private var closeButtonBadge: some View {
        let icon = Image(systemName: "xmark")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Appearance.ink)
            .frame(width: 34, height: 34)
        if #available(iOS 26.0, *) {
            icon
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            icon
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(Appearance.border, lineWidth: 0.75))
        }
    }

    private var inputField: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "link")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(sharedText.isEmpty ? Appearance.muted : Appearance.ink)
                .frame(width: 22)
                .accessibilityHidden(true)

            ZStack(alignment: .topLeading) {
                // Hidden sizing text gives TextEditor clean intrinsic height for 1..3 lines
                // without clipping wrapped URLs while preserving UITextView for UI tests.
                Text(sharedText.isEmpty ? " " : sharedText + " ")
                    .font(Appearance.body(15))
                    .lineLimit(3)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(0)
                    .accessibilityHidden(true)

                if sharedText.isEmpty {
                    Text(localized("Paste a link or type a place name…", "貼上連結或輸入店名…"))
                        .font(Appearance.body(15))
                        .foregroundStyle(Appearance.muted)
                        .lineLimit(1)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $sharedText)
                    .font(Appearance.body(15))
                    .foregroundStyle(Appearance.ink)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, -5)
                    .focused($isInputFocused)
                    .disabled(isBusy)
                    .accessibilityLabel(localized("Link or note", "連結或筆記"))
                    .accessibilityIdentifier("capture.input")
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button(localized("Done", "完成")) { isInputFocused = false }
                                .savvyPressFeedback(plain: false)
                                .accessibilityIdentifier("capture.keyboardDone")
                        }
                    }
            }
            .frame(minHeight: 36)

            if !sharedText.isEmpty && !isBusy {
                Button {
                    sharedText = ""
                    errorMessage = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Appearance.disabledInk)
                        .frame(width: 34, height: 34)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .accessibilityLabel(localized("Clear input", "清除輸入"))
                .accessibilityIdentifier("capture.clear")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, sharedText.isEmpty ? 14 : 8)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .background(Appearance.surface, in: RoundedRectangle(cornerRadius: Appearance.inputRadius, style: .continuous))
        .savvyInputFeedback()
        .overlay {
            RoundedRectangle(cornerRadius: Appearance.inputRadius, style: .continuous)
                .stroke(isInputFocused ? Appearance.ink.opacity(0.28) : Appearance.border, lineWidth: isInputFocused ? 1 : 0.5)
        }
    }

    private var optionRows: some View {
        VStack(spacing: 0) {
            optionRow(
                systemImage: "doc.on.clipboard",
                title: localized("Paste link", "貼上連結"),
                subtitle: localized("Quick import from clipboard", "從剪貼簿快速匯入"),
                identifier: "capture.paste"
            ) {
                if let value = UIPasteboard.general.string?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !value.isEmpty {
                    sharedText = value
                    errorMessage = nil
                }
            }

            rowHairline

            optionRow(
                systemImage: "photo.on.rectangle.angled",
                title: localized("From photo", "從照片找店"),
                subtitle: localized("Auto-detect from screenshot or food photo", "截圖或美食照片自動辨識"),
                identifier: "capture.fromPhoto"
            ) {
                isInputFocused = false
                selectedPhoto = nil
                isPhotoPickerPresented = true
            }

            rowHairline

            optionRow(
                systemImage: "map",
                title: localized("Import Google Maps List", "匯入 Google Maps 清單"),
                subtitle: localized("Paste a public list link to batch import", "貼上公開清單連結，一鍵批量匯入"),
                identifier: "capture.importGoogleMapsList"
            ) {
                isInputFocused = false
                errorMessage = nil
                withAnimation(.snappy(duration: 0.22)) {
                    isGoogleMapsListHelperExpanded.toggle()
                }
                if isGoogleMapsListHelperExpanded {
                    detent = .large
                }
            }
            .disabled(isAnalyzing)
            .accessibilityLabel(localized("Import Google Maps List", "匯入 Google Maps 清單"))
        }
        .background(Appearance.card, in: RoundedRectangle(cornerRadius: Appearance.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Appearance.cardRadius, style: .continuous)
                .stroke(Appearance.border, lineWidth: 0.5)
        }
        .disabled(isBusy)
    }

    private var googleMapsListHelperCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "map.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Appearance.ink)
                    .frame(width: 28, height: 28)
                    .background(Color.white, in: Circle())
                    .overlay(Circle().stroke(Appearance.border, lineWidth: 0.5))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(localized("How to import a Google Maps list", "一鍵匯入 Google Maps 公開清單"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Appearance.ink)
                    Text(
                        localized(
                            "In Google Maps, tap Share on your list and set it to Shared → copy the link and paste below to extract all places.",
                            "在 Google Maps 清單按「分享」設為公開 → 複製連結貼上，自動批量抽出所有店家"
                        )
                    )
                    .font(.system(size: 12.5))
                    .foregroundStyle(Appearance.muted)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button {
                pasteAndAnalyzeGoogleMapsList()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 13, weight: .semibold))
                    Text(localized("Paste list link & import", "貼上清單連結並解析"))
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(Appearance.actionInk)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Appearance.action, in: Capsule())
            }
            .buttonStyle(.plain)
            .savvyPressFeedback(prominent: true)
            .disabled(isBusy)
            .accessibilityIdentifier("capture.gmapsListPasteAndImport")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Appearance.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Appearance.border, lineWidth: 0.75)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capture.gmapsListHelper")
    }

    private var takeoutSecondaryLink: some View {
        Button {
            isInputFocused = false
            detent = .large
            isGoogleTakeoutPresented = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 11.5, weight: .medium))
                Text(localized("Or import Google Takeout file", "或匯入 Google Takeout 檔案"))
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(Appearance.muted)
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(localized("Import Google Takeout", "匯入 Google Takeout"))
        .accessibilityIdentifier("capture.importGoogleTakeout")
    }

    private func pasteAndAnalyzeGoogleMapsList() {
        let clipboard = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !clipboard.isEmpty else {
            errorMessage = localized(
                "Clipboard is empty. Copy a public Google Maps list link first, or paste it into the field above.",
                "剪貼簿目前沒有連結。請先在 Google Maps 複製公開清單連結，或直接貼到上方輸入欄。"
            )
            isInputFocused = true
            return
        }
        sharedText = clipboard
        errorMessage = nil
        if canSubmitDraft {
            analyze()
        } else {
            isInputFocused = true
        }
    }

    private var rowHairline: some View {
        Rectangle()
            .fill(Appearance.border)
            .frame(height: 0.5)
            .padding(.leading, 58)
            .padding(.trailing, 14)
    }

    private func optionRow(
        systemImage: String,
        title: String,
        subtitle: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Appearance.ink)
                    .frame(width: 32, height: 32)
                    .background(Color.white, in: Circle())
                    .overlay(Circle().stroke(Appearance.border, lineWidth: 0.5))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Appearance.ink)
                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Appearance.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Appearance.disabledInk)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityIdentifier(identifier)
    }

    private var savedCountText: String {
        let count = existingPlaces.count
        let limit = SAVEProAccessPolicy.freeSavedPlaceLimit
        return localized("\(count) / \(limit) places saved", "已收藏 \(count) / \(limit) 個地點")
    }

    /// Newest confirmed save for the mock's "recent saves" sticker card.
    /// Not a suggestion and not analyzed until the user taps Save.
    private var recentSavedPlace: Place? {
        existingPlaces.max(by: { $0.createdAt < $1.createdAt })
    }

    private func recentSaveCard(_ place: Place) -> some View {
        let eatGo = eatGoLabel(for: place.category)
        let city = SaveAddressLocality.resolve(place.address)?.label ?? ""
        let meta = city.isEmpty ? eatGo : "\(eatGo) · \(city)"
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: "bookmark.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Appearance.ink)
                .frame(width: 32, height: 32)
                .background(Color.white, in: Circle())
                .overlay(Circle().stroke(Appearance.border, lineWidth: 0.5))

            VStack(alignment: .leading, spacing: 2) {
                Text(localized("Recently saved", "最近收藏"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Appearance.muted)
                Text(place.name)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Appearance.ink)
                    .lineLimit(1)
                Text(meta)
                    .font(.system(size: 12))
                    .foregroundStyle(Appearance.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Appearance.card,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Appearance.border, lineWidth: 0.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("capture.recentSave")
        .accessibilityLabel("\(place.name), \(meta)")
    }

    private func eatGoLabel(for category: PlaceCategory) -> String {
        switch category {
        case .food, .cafe, .bar:
            return localized("Eat", "吃")
        case .attraction, .stay, .shopping:
            return localized("Go", "去")
        }
    }

    private var isBusy: Bool { isAnalyzing || isReadingPhoto || isConfirmingSinglePlace }

#if DEBUG
    private var forcesQuotaExhausted: Bool {
        ProcessInfo.processInfo.arguments.contains("--uitest-ai-quota-exhausted")
    }
#else
    private var forcesQuotaExhausted: Bool { false }
#endif

    /// Exhausted AI assist is a neutral hint on this surface. It never
    /// opens `paywall.root` — Pro is sold for unlimited saved places only.
    private var isAIQuotaExhausted: Bool {
        if forcesQuotaExhausted { return true }
        return entitlements.decideAIAssist().isRefusal
    }

    /// Links stay capturable after AI quota exhaustion. Metered analysis
    /// is the only path that turns Save off.
    private var draftLooksLikeLink: Bool {
        SaveSourceHandle.looksLikeURL(trimmedText)
    }

    private var canSubmitDraft: Bool {
        guard !trimmedText.isEmpty, !isBusy else { return false }
        if isAIQuotaExhausted { return draftLooksLikeLink }
        return true
    }

    private func readSelectedPhoto() async {
        guard let photo = selectedPhoto else { return }
        isReadingPhoto = true
        isInputFocused = false
        errorMessage = nil
        defer { isReadingPhoto = false }
        do {
            guard let data = try await photo.loadTransferable(type: Data.self) else {
                throw SaveCapturePhotoText.Failure.invalidImage
            }
            try Task.checkCancellation()
            let text = try await Task.detached(priority: .userInitiated) {
                try SaveCapturePhotoText.recognize(data)
            }.value
            try Task.checkCancellation()
            sharedText = trimmedText.isEmpty ? text : sharedText + "\n" + text
            detent = .large
            isInputFocused = true
        } catch is CancellationError {
            // Dismissing Capture must not write a late OCR result into the draft.
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = localized(
                "Could not read place text in this photo. Choose a clear sign or screenshot, or type the place name.",
                "無法辨識照片中的地點文字。請選擇清晰的招牌或截圖，或輸入地點名稱。"
            )
        }
    }

    private var trimmedText: String {
        sharedText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func analyze() {
        guard canSubmitDraft else { return }
        isAnalyzing = true
        errorMessage = nil
        Task {
            defer { isAnalyzing = false }
            do {
                let candidateIDs = try await onImport(trimmedText)
                guard !candidateIDs.isEmpty else {
                    errorMessage = localized(
                        "No place clue was found. Add the post caption, city, or a map link and try again.",
                        "沒有找到地點線索。請補上貼文文字、城市或地圖連結後再試。"
                    )
                    return
                }
                if let resolveSingleCandidate,
                   onConfirmSingleCandidate != nil,
                   let exactCandidate = resolveSingleCandidate(candidateIDs) {
                    isInputFocused = false
                    singlePlaceHandled = false
                    pendingSingleCandidate = exactCandidate
                    pendingSingleCandidateIDs = candidateIDs
                    return
                }
                onComplete(candidateIDs)
            } catch ReviewCandidateError.sourceAlreadyReviewed {
                errorMessage = localized(
                    "This source was already saved or reviewed. No new review was added.",
                    "這個來源已收藏或處理過，沒有新增待確認項目。"
                )
            } catch {
                errorMessage = localized("Analysis could not finish. Please try again later.", "分析暫時無法完成，請稍後再試。")
            }
        }
    }

    private func confirmSinglePlace(_ candidate: PlaceReviewCandidate) {
        guard !isConfirmingSinglePlace, let onConfirmSingleCandidate else { return }
        isConfirmingSinglePlace = true
        errorMessage = nil
        Task {
            defer { isConfirmingSinglePlace = false }
            do {
                let savedPlace = try await onConfirmSingleCandidate(candidate)
                pendingSingleCandidate = nil
                pendingSingleCandidateIDs = []
                if let onSavedSinglePlace {
                    onSavedSinglePlace(savedPlace)
                } else {
                    onCancel()
                }
            } catch ReviewCandidateError.alreadySavedMapStamp(let existingName) {
                singlePlaceHandled = true
                errorMessage = localized(
                    "\(existingName) is already in your Saved places.",
                    "「\(existingName)」已在你的收藏中。"
                )
            } catch SavePlaceLimitError.parkedInUnplacedInbox {
                singlePlaceHandled = true
                errorMessage = localized(
                    "Saved places limit reached. Kept in To review so nothing is lost.",
                    "已達免費收藏上限，已先保留在待確認清單中。"
                )
            } catch {
                errorMessage = localized(
                    "Could not save right now. Try again or review later.",
                    "暫時無法存進收藏，請再試一次或稍後確認。"
                )
            }
        }
    }

    private func deferSinglePlaceConfirmation() {
        let ids = pendingSingleCandidateIDs
        pendingSingleCandidate = nil
        pendingSingleCandidateIDs = []
        singlePlaceHandled = false
        if let onDeferSingleCandidate {
            onDeferSingleCandidate(ids)
        } else {
            onCancel()
        }
    }

    private func singlePlaceConfirmCard(_ candidate: PlaceReviewCandidate) -> some View {
        let category = SaveCaptureQuickConfirmPolicy.displayCategory(for: candidate)
        let cleanAddress = candidate.address.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackCity = candidate.city?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let subtitle = cleanAddress.isEmpty ? fallbackCity : cleanAddress

        return VStack(alignment: .leading, spacing: SaveSpace.md) {
            HStack(spacing: 8) {
                Label(category.displayName(language: languageSettings.language), systemImage: category.iconName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Appearance.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white, in: Capsule())
                    .overlay(Capsule().stroke(Appearance.border, lineWidth: 0.5))
                Text(localized("Exact match", "已找到精確地點"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Appearance.muted)
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(candidate.name.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Appearance.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("capture.quickConfirm.name")

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Appearance.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("capture.quickConfirm.address")
                }
            }

            VStack(spacing: SaveSpace.sm) {
                if singlePlaceHandled {
                    Button {
                        deferSinglePlaceConfirmation()
                    } label: {
                        Text(localized("Done", "完成"))
                            .font(Appearance.strong(15.5))
                            .foregroundStyle(Appearance.actionInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: controlHeight)
                            .background(Appearance.action, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback(prominent: true)
                    .accessibilityIdentifier("capture.quickConfirm.done")
                } else {
                    Button {
                        confirmSinglePlace(candidate)
                    } label: {
                        HStack(spacing: SaveSpace.xs) {
                            if isConfirmingSinglePlace {
                                ProgressView().tint(Appearance.actionInk)
                            } else {
                                Image(systemName: "bookmark.fill")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            Text(isConfirmingSinglePlace
                                 ? localized("Saving…", "儲存中…")
                                 : localized("Save to Saved", "存進收藏"))
                        }
                        .font(Appearance.strong(15.5))
                        .foregroundStyle(Appearance.actionInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: controlHeight)
                        .background(Appearance.action, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isConfirmingSinglePlace)
                    .savvyPressFeedback(prominent: true)
                    .accessibilityIdentifier("capture.quickConfirm.save")

                    Button {
                        deferSinglePlaceConfirmation()
                    } label: {
                        Text(localized("Cancel · Review later", "取消・稍後確認"))
                            .font(Appearance.strong(15))
                            .foregroundStyle(Appearance.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: controlHeight)
                            .background(Color.white, in: Capsule())
                            .overlay(Capsule().stroke(Appearance.border, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .disabled(isConfirmingSinglePlace)
                    .savvyPressFeedback()
                    .accessibilityIdentifier("capture.quickConfirm.defer")
                }
            }
        }
        .padding(SaveSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Appearance.card,
            in: RoundedRectangle(cornerRadius: Appearance.cardRadius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Appearance.cardRadius, style: .continuous)
                .stroke(Appearance.border, lineWidth: 0.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capture.quickConfirm.card")
    }

    private func localized(_ english: String, _ traditionalChinese: String) -> String {
        languageSettings.localized(english: english, traditionalChinese: traditionalChinese)
    }
}

/// Pure eligibility gate for immediate 1-tap confirmation inside `SaveCaptureFlowView`.
/// Preserves DESIGN.md's explicit-user-confirmation boundary: never auto-saves,
/// and only surfaces 1-tap save when capture resolves cleanly to ONE verified place.
enum SaveCaptureQuickConfirmPolicy {
    static let minimumConfidence: Double = 0.65

    private static let blockingMissingInfoKeywords: [String] = [
        "exact place",
        "location",
        "address",
        "coordinate",
        "ambiguous",
        "multiple",
        "analysis pending"
    ]

    static func eligibleCandidate(
        importedIDs: [UUID],
        candidates: [PlaceReviewCandidate]
    ) -> PlaceReviewCandidate? {
        var uniqueIDs: [UUID] = []
        var seen = Set<UUID>()
        for id in importedIDs where seen.insert(id).inserted {
            uniqueIDs.append(id)
        }
        guard uniqueIDs.count == 1,
              let candidate = candidates.first(where: { $0.id == uniqueIDs[0] }) else {
            return nil
        }
        return isEligibleSinglePlace(candidate) ? candidate : nil
    }

    static func isEligibleSinglePlace(_ candidate: PlaceReviewCandidate) -> Bool {
        guard candidate.status == "review",
              candidate.replacementCandidateIDs.isEmpty,
              !candidate.isAnalysisPending,
              !candidate.isUnplacedInbox else {
            return false
        }

        let cleanName = candidate.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              cleanName.caseInsensitiveCompare("Source clue") != .orderedSame else {
            return false
        }

        guard let lat = candidate.latitude, let lon = candidate.longitude,
              lat.isFinite, lon.isFinite,
              (-90.0...90.0).contains(lat), (-180.0...180.0).contains(lon),
              !(abs(lat) < 0.0001 && abs(lon) < 0.0001) else {
            return false
        }

        let hasBlockingMissingInfo = candidate.missingInfo.contains { raw in
            let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !lowered.isEmpty else { return false }
            return blockingMissingInfoKeywords.contains { lowered.contains($0) }
        }
        guard !hasBlockingMissingInfo else { return false }

        if let confidence = candidate.confidence,
           (!confidence.isFinite || confidence < minimumConfidence) {
            return false
        }

        return true
    }

    static func displayCategory(for candidate: PlaceReviewCandidate) -> PlaceCategory {
        if let category = candidate.category { return category }
        return PlaceCategory.inferred(from: "\(candidate.name) \(candidate.address)")
    }
}

/// Reads only the user-selected image on device. The caller presents editable
/// text; only the explicit Save action invokes the existing candidate pipeline.
enum SaveCapturePhotoText {
    enum Failure: Error { case invalidImage, noText }

    nonisolated static func recognize(_ data: Data) throws -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048
              ] as CFDictionary) else {
            throw Failure.invalidImage
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure.noText }
        return text
    }
}

#Preview("Capture light") {
    SaveCaptureFlowView(
        tripName: nil,
        initialText: "",
        existingPlaces: [],
        onDraftChange: { _ in },
        onImport: { _ in [] },
        onSaveGoogleTakeoutImport: { _ in
            GoogleTakeoutSaveSummary(saved: 0, skippedDuplicates: 0, reviewDrafts: 0)
        },
        onComplete: { _ in },
        onCancel: {},
        onSearchNearby: {}
    )
    .preferredColorScheme(.light)
}

#Preview("Capture dark") {
    SaveCaptureFlowView(
        tripName: nil,
        initialText: "",
        existingPlaces: [],
        onDraftChange: { _ in },
        onImport: { _ in [] },
        onSaveGoogleTakeoutImport: { _ in
            GoogleTakeoutSaveSummary(saved: 0, skippedDuplicates: 0, reviewDrafts: 0)
        },
        onComplete: { _ in },
        onCancel: {},
        onSearchNearby: {}
    )
    .preferredColorScheme(.dark)
}
