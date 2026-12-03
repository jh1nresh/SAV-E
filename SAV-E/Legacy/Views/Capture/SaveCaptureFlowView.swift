import SwiftUI
import UIKit
import PhotosUI
import Vision
import ImageIO

/// Doodle v1 Capture sheet (spec §7.5). Same import / analyze pipeline as
/// before; only the paper, handwriting, and spacing change. Sheet detents are
/// raised-medium (+40pt) / `.large`. Cards stay ungrained.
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
    @State private var isGoogleTakeoutPresented = false
    @FocusState private var isInputFocused: Bool
    @State private var detent: PresentationDetent = Self.raisedMediumDetent
    @State private var entitlements = SaveEntitlementStore.shared

    private enum Appearance {
        static let paper = Color.white
        static let contentBackground = Color.white
        static let surface = Color(hex: "F2F2F5")
        static let card = Color(hex: "F5F5F7")
        static let pill = Color(hex: "EBEBEF")
        static let ink = Color(hex: "111111")
        static let muted = Color(hex: "6E6E73")
        static let action = Color(hex: "111111")
        static let actionInk = Color.white
        static let line = Color.black.opacity(0.08)
        static let radius: CGFloat = 14
        static func body(_ size: CGFloat) -> Font { .system(size: size) }
        static func strong(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
    }

    @ScaledMetric(relativeTo: .body) private var scaledControlHeight = SaveLayout.buttonHeight
    private var controlHeight: CGFloat {
#if DEBUG && SAVVY_DATE_PLAN_PHONE_PREVIEW
        scaledControlHeight
#else
        SaveLayout.buttonHeight
#endif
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
                    .padding(.top, SaveSpace.xs)

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let candidate = pendingSingleCandidate {
                            singlePlaceConfirmCard(candidate)
                                .padding(.top, SaveSpace.md)
                        } else {
                            inputField
                                .padding(.top, SaveSpace.md)

                            optionRows
                                .padding(.top, SaveSpace.md)

                            if let recentSavedPlace {
                                recentSaveCard(recentSavedPlace)
                                    .padding(.top, SaveSpace.md)
                            }
                        }

                        if isReadingPhoto {
                            ProgressView(localized("Reading photo…", "讀取照片中…"))
                                .font(Appearance.body(13))
                                .padding(.top, SaveSpace.md)
                                .accessibilityIdentifier("capture.readingPhoto")
                        }

                        if let errorMessage {
                            Label(errorMessage, systemImage: "exclamationmark.triangle")
                                .font(Appearance.body(13))
                                .foregroundStyle(Appearance.action)
                                .padding(.top, SaveSpace.md)
                                .accessibilityIdentifier("capture.error")
                        }
                    }
                    .padding(.bottom, SaveSpace.lg)
                }
                .scrollDismissesKeyboard(.interactively)

                if pendingSingleCandidate == nil {
                    // Keep Save as a real sibling. A bottom `safeAreaInset`
                    // painted over Import file so the in-sheet Postal swap
                    // never ran (run 40041793245 hierarchy: both frames
                    // at y≈746 on the half-screen detent).
                    captureSaveBar
                }
            }
            .padding(.horizontal, SaveLayout.screenMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Appearance.contentBackground.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if pendingSingleCandidate != nil {
                            deferSinglePlaceConfirmation()
                        } else {
                            onCancel()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Appearance.ink)
                    }
                    .disabled(isAnalyzing || isConfirmingSinglePlace)
                    .accessibilityLabel(localized("Close capture", "關閉新增線索"))
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
    }

    private var captureSaveBar: some View {
        VStack(spacing: SaveSpace.sm) {
            if isAIQuotaExhausted {
                Text(localized(
                    "AI assist is unavailable right now. You can still save a link or import a file.",
                    "目前無法使用 AI 協助。仍可從連結或檔案存地點。"
                ))
                .font(Appearance.body(13))
                .foregroundStyle(Appearance.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ai.quotaExhausted")
            }

            Button(action: analyze) {
                HStack(spacing: SaveSpace.xs) {
                    if isAnalyzing { ProgressView().tint(Appearance.actionInk) }
                    Text(isAnalyzing
                         ? localized("Analyzing…", "分析中…")
                         : localized("Save", "儲存"))
                }
                .font(Appearance.strong(16))
                .foregroundStyle(canSubmitDraft ? Appearance.actionInk : Appearance.muted)
                .frame(maxWidth: .infinity)
                .frame(height: controlHeight)
                .background(
                    canSubmitDraft ? Appearance.action : Appearance.pill,
                    in: RoundedRectangle(cornerRadius: Appearance.radius, style: .continuous)
                )
            }
            .disabled(!canSubmitDraft)
            .savvyPressFeedback(prominent: true, plain: false)
            .accessibilityIdentifier("capture.analyze")

            Text(savedCountText)
                .font(Appearance.body(13))
                .monospacedDigit()
                .foregroundStyle(Appearance.muted)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("capture.savedCount")
        }
        .padding(.top, SaveSpace.xs)
        .padding(.bottom, SaveSpace.sm)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: SaveSpace.tight) {
            Text(localized("Save a place", "存一個地方"))
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(Appearance.ink)
            if let tripName {
                Text(localized("For \(tripName)", "準備加入「\(tripName)」"))
                    .font(Appearance.body(13))
                    .foregroundStyle(Appearance.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("capture.header")
    }

    private var inputField: some View {
        ZStack(alignment: .leading) {
            if sharedText.isEmpty {
                Text(localized("Paste a link or type a name", "貼上連結或輸入名稱"))
                    .font(Appearance.body(16))
                    .foregroundStyle(Appearance.muted)
                    .padding(.horizontal, SaveSpace.md)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $sharedText)
                .font(Appearance.body(16))
                .foregroundStyle(Appearance.ink)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, SaveSpace.sm)
                .padding(.vertical, SaveSpace.tight)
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
        .frame(height: controlHeight)
        .padding(.vertical, 6)
        .background(Appearance.surface, in: RoundedRectangle(cornerRadius: Appearance.radius, style: .continuous))
        .savvyInputFeedback()
        .overlay {
            RoundedRectangle(cornerRadius: Appearance.radius, style: .continuous)
                .stroke(Appearance.line, lineWidth: 0.5)
        }
    }

    private var optionRows: some View {
        VStack(spacing: 0) {
            pasteRow
            optionRow(
                systemImage: "photo",
                title: localized("From photo", "從照片"),
                identifier: "capture.fromPhoto"
            ) {
                isInputFocused = false
                selectedPhoto = nil
                isPhotoPickerPresented = true
            }
#if !(DEBUG && SAVVY_DATE_PLAN_PHONE_PREVIEW)
            optionRow(
                systemImage: "magnifyingglass",
                title: localized("Search nearby", "搜尋附近"),
                identifier: "capture.searchNearby"
            ) {
                isInputFocused = false
                onSearchNearby()
            }
#endif
            optionRow(
                systemImage: "square.and.arrow.down",
                title: localized("Import file", "匯入檔案"),
                identifier: "capture.importGoogleTakeout"
            ) {
                isInputFocused = false
                detent = .large
                isGoogleTakeoutPresented = true
            }
            .disabled(isAnalyzing)
            .accessibilityLabel(localized("Import Google Takeout", "匯入 Google Takeout"))
        }
        .disabled(isBusy)
    }

    private var pasteRow: some View {
        ZStack {
            optionRow(
                systemImage: "clipboard",
                title: localized("Paste link", "貼上連結"),
                identifier: "capture.paste"
            ) {
                if let value = UIPasteboard.general.string {
                    sharedText = value
                }
            }
            PasteButton(payloadType: String.self) { values in
                if let value = values.first { sharedText = value }
            }
            .labelStyle(.iconOnly)
            .opacity(0.015)
            .frame(maxWidth: .infinity, maxHeight: SaveLayout.buttonHeight)
            .accessibilityHidden(true)
        }
        .frame(height: controlHeight)
    }

    private func optionRow(
        systemImage: String,
        title: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            optionLabel(systemImage: systemImage, title: title)
        }
        .savvyPressFeedback()
        .accessibilityIdentifier(identifier)
    }

    private func optionLabel(systemImage: String, title: String) -> some View {
        HStack(spacing: SaveLayout.stickerToText) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Appearance.ink)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            Text(title)
                .font(Appearance.body(17))
                .foregroundStyle(Appearance.ink)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: controlHeight)
        .contentShape(Rectangle())
    }

    private var savedCountText: String {
        let count = existingPlaces.count
        return localized("\(count) places saved", "已收藏 \(count) 個地點")
    }

    /// Newest confirmed save for the mock's "recent saves" sticker card.
    /// Not a suggestion and not analyzed until the user taps Save.
    private var recentSavedPlace: Place? {
        existingPlaces.max(by: { $0.createdAt < $1.createdAt })
    }

    private func recentSaveCard(_ place: Place) -> some View {
        let eatGo = eatGoLabel(for: place.category)
        let city = SaveDoodleHomeCatalog.localityLabel(in: place.address) ?? ""
        let meta = city.isEmpty ? eatGo : "\(eatGo) · \(city)"
        return HStack(alignment: .center, spacing: SaveLayout.stickerToText) {
            Image(systemName: "bookmark.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Appearance.ink)
                .frame(width: 40, height: 40)
                .background(Appearance.pill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: SaveLayout.titleToMeta) {
                Text(place.name)
                    .font(Appearance.strong(16))
                    .foregroundStyle(Appearance.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Text(meta)
                    .font(Appearance.body(13))
                    .foregroundStyle(Appearance.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, SaveSpace.md)
        .padding(.vertical, SaveSpace.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Appearance.card,
            in: RoundedRectangle(cornerRadius: Appearance.radius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Appearance.radius, style: .continuous)
                .stroke(Appearance.line, lineWidth: 0.5)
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
                    .background(Appearance.pill, in: Capsule())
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
                            .font(Appearance.strong(16))
                            .foregroundStyle(Appearance.actionInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: controlHeight)
                            .background(
                                Appearance.action,
                                in: RoundedRectangle(cornerRadius: Appearance.radius, style: .continuous)
                            )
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
                        .font(Appearance.strong(16))
                        .foregroundStyle(Appearance.actionInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: controlHeight)
                        .background(
                            Appearance.action,
                            in: RoundedRectangle(cornerRadius: Appearance.radius, style: .continuous)
                        )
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
                            .background(
                                Appearance.surface,
                                in: RoundedRectangle(cornerRadius: Appearance.radius, style: .continuous)
                            )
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
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Appearance.line, lineWidth: 0.5)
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
