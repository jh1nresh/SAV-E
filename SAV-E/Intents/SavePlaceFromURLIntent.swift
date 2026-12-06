import AppIntents
import Foundation
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Vision

struct SavePlaceFromURLIntent: AppIntent {
    static let title: LocalizedStringResource = "Save URL to Savvy"
    static let description = IntentDescription("Save a place, event, or social URL into Savvy local memory for later review.")
    static let openAppWhenRun = false

    @Parameter(title: "URL")
    var url: URL

    @Parameter(title: "Note", default: "")
    var note: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let auth = PrivyAuthService.shared
        let snapshot = try await auth.resolvedActiveOwner()
        let startedBy = snapshot.ownerSubject
        let candidates: [PendingReviewCandidate]
        do {
            candidates = try await SocialLinkReviewCandidateService.shared.reviewCandidates(from: url)
        } catch {
            try auth.revalidateActiveOwner(snapshot)
            try Self.ensureInitiatingSession(snapshot)
            let record = try SaveLocalVaultService.shared.saveSourceOnly(
                url: url,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                ownerSubject: startedBy
            )
            return .result(dialog: "Saved \(record.displayTitle) as a Savvy source clue. Open Savvy to review it.")
        }

        try auth.revalidateActiveOwner(snapshot)
        try Self.ensureInitiatingSession(snapshot)

        var savedCount = 0
        var failedCount = 0
        for var candidate in candidates {
            do {
                if candidate.ownerSubject == nil {
                    candidate.ownerSubject = startedBy
                }
                _ = try SaveLocalVaultService.shared.saveReviewCandidate(candidate)
                savedCount += 1
            } catch {
                failedCount += 1
            }
        }

        if failedCount == 0 {
            let countLabel = candidates.count == 1 ? "1 review candidate" : "\(candidates.count) review candidates"
            return .result(dialog: "Saved \(countLabel) to Savvy Review.")
        }

        if savedCount > 0 {
            return .result(dialog: "Saved \(savedCount) review candidates to Savvy Review. \(failedCount) could not be saved.")
        }

        return .result(dialog: "Savvy found review candidates but could not save them. Open Savvy and try again.")
    }

    /// A late analysis result must not persist into a different signed-in account.
    /// Reuse the resolved snapshot; do not re-bind a pre-restore generation.
    @MainActor
    static func ensureInitiatingSession(_ snapshot: SaveActiveOwnerSnapshot) throws {
        do {
            try PrivyAuthService.shared.revalidateActiveOwner(snapshot)
        } catch {
            throw ReviewCandidateError.sessionChangedAfterCommit
        }
    }
}

// MARK: - Build 237 Screenshot-as-Prompt Models & Client

nonisolated struct ScreenshotPromptPlace: Codable, Equatable, Sendable {
    var name: String
    var address: String?
    var city: String?
    var category: String
    var mustOrderDishes: [String]?
    var scheduledTimeText: String?
    var partySize: Int?
    var note: String?
    var confidence: String
}

nonisolated struct ScreenshotPromptPlan: Codable, Equatable, Sendable {
    var intent: String
    var headline: String
    var suggestedSteps: [String]
    var places: [ScreenshotPromptPlace]
    var mode: String
    var model: String?
}

private final class ScreenshotCaptureNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

nonisolated enum ScreenshotPromptCaptureClient {
    static let maxPixelDimension: CGFloat = 1_200
    static let maxJPEGBytes: Int = 2_500_000
    static let maxResponseBytes: Int = 1_000_000
    static let pendingScreenshotsDirectoryName = "pending-screenshots"

    static func compressedJPEGData(
        from imageData: Data,
        maxPixelSize: CGFloat = maxPixelDimension,
        maxByteCount: Int = maxJPEGBytes
    ) -> Data? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(imageData as CFData, sourceOptions) else {
            return nil
        }
        let thumbOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else {
            return nil
        }
        let image = UIImage(cgImage: cgImage)
        for quality in [CGFloat(0.80), CGFloat(0.65), CGFloat(0.50), CGFloat(0.38)] {
            if let jpeg = image.jpegData(compressionQuality: quality), jpeg.count <= maxByteCount {
                return jpeg
            }
        }
        return nil
    }

    static func normalizedSavvyCategory(from raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "food", "restaurant", "dining":
            return "food"
        case "cafe", "coffee", "bakery", "dessert":
            return "cafe"
        case "bar", "pub", "nightlife":
            return "bar"
        case "spot", "culture", "attraction", "sight", "museum", "park":
            return "attraction"
        case "shop", "shopping", "store":
            return "shopping"
        case "hotel", "stay", "lodging":
            return "stay"
        default:
            return "food"
        }
    }

    static func confidenceScore(from raw: String) -> Double {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "high": return 0.86
        case "medium": return 0.68
        case "low": return 0.48
        default: return 0.62
        }
    }

    static func buildRequest(
        jpegData: Data,
        caption: String?,
        bearerToken: String,
        apiBaseURL: String,
        locale: String,
        sourceHint: String = "shortcut"
    ) -> URLRequest? {
        guard !bearerToken.isEmpty,
              jpegData.count <= maxJPEGBytes,
              let origin = URL(string: apiBaseURL),
              origin.scheme == "https",
              origin.host != nil,
              origin.user == nil,
              origin.password == nil,
              origin.query == nil,
              origin.fragment == nil,
              let endpoint = URL(
                  string: apiBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                      + "/v0/capture/screenshot"
              ) else {
            return nil
        }

        var payload: [String: Any] = [
            "imageBase64": jpegData.base64EncodedString(),
            "mimeType": "image/jpeg",
            "locale": locale,
            "sourceHint": sourceHint
        ]
        if let trimmed = caption?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            payload["caption"] = String(trimmed.prefix(1_000))
        }
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return nil
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 22
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        return request
    }

    static func capturePlan(
        jpegData: Data,
        caption: String?,
        bearerToken: String,
        apiBaseURL: String,
        locale: String,
        session: URLSession = .shared
    ) async -> ScreenshotPromptPlan? {
        guard let request = buildRequest(
            jpegData: jpegData,
            caption: caption,
            bearerToken: bearerToken,
            apiBaseURL: apiBaseURL,
            locale: locale
        ) else {
            return nil
        }

        do {
            let (data, response) = try await session.data(for: request, delegate: ScreenshotCaptureNoRedirect())
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  data.count <= maxResponseBytes else {
                return nil
            }
            let plan = try JSONDecoder().decode(ScreenshotPromptPlan.self, from: data)
            guard plan.mode.lowercased() == "gemini", !plan.places.isEmpty else {
                return nil
            }
            return plan
        } catch {
            return nil
        }
    }

    static func recognizedTextLines(from jpegData: Data) async -> [String] {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(jpegData as CFData, sourceOptions) else {
            return []
        }
        let thumbOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceThumbnailMaxPixelSize: 1_024
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else {
            return []
        }

        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                let lines = observations
                    .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                continuation.resume(returning: Array(lines.prefix(80)))
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["zh-Hant", "zh-Hans", "en-US"]
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: [])
            }
        }
    }

    static func persistScreenshotToAppGroup(jpegData: Data) -> URL? {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SAVEProductionConfig.appGroupSuiteName
        ) else {
            return nil
        }
        let folder = containerURL.appendingPathComponent(pendingScreenshotsDirectoryName, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let fileURL = folder.appendingPathComponent("shortcut-\(UUID().uuidString).jpg")
            try jpegData.write(to: fileURL, options: [.atomic])
            return fileURL
        } catch {
            return nil
        }
    }

    @MainActor
    static func reviewCandidates(
        from plan: ScreenshotPromptPlan,
        note: String,
        ownerSubject: String?
    ) -> [PendingReviewCandidate] {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return plan.places.compactMap { place in
            let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let address = place.address?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let city = place.city?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let resolvedAddress = address.isEmpty ? city : address
            let dishes = (place.mustOrderDishes ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let scheduledTime = place.scheduledTimeText?.trimmingCharacters(in: .whitespacesAndNewlines)
            let placeNote = place.note?.trimmingCharacters(in: .whitespacesAndNewlines)

            var evidence: [String] = [
                "Input: screenshot shortcut (Gemini Vision)",
                "Plan intent: \(plan.intent)",
                "Plan headline: \(plan.headline)"
            ]
            if !resolvedAddress.isEmpty { evidence.append("Location clue: \(resolvedAddress)") }
            if !dishes.isEmpty { evidence.append("Must-order dishes: \(dishes.joined(separator: ", "))") }
            if let scheduledTime, !scheduledTime.isEmpty { evidence.append("Scheduled time: \(scheduledTime)") }
            if let partySize = place.partySize, partySize > 0 { evidence.append("Party size: \(partySize)") }
            if let placeNote, !placeNote.isEmpty { evidence.append("Note: \(placeNote)") }
            if !trimmedNote.isEmpty { evidence.append("User note: \(trimmedNote)") }

            let sourceText = [
                plan.headline,
                scheduledTime.flatMap { $0.isEmpty ? nil : $0 },
                placeNote.flatMap { $0.isEmpty ? nil : $0 },
                trimmedNote.isEmpty ? nil : trimmedNote
            ]
            .compactMap { $0 }
            .joined(separator: "\n")

            let missingInfo: [String] = resolvedAddress.isEmpty
                ? ["Confirm exact address / coordinates before saving as a Map Stamp"]
                : ["User confirmation before saving as Map Stamp"]

            return PendingReviewCandidate(
                ownerSubject: ownerSubject,
                candidateName: name,
                address: resolvedAddress,
                category: normalizedSavvyCategory(from: place.category),
                sourceURL: nil,
                sourceText: sourceText.isEmpty ? nil : sourceText,
                evidence: evidence,
                confidence: confidenceScore(from: place.confidence),
                missingInfo: missingInfo,
                savedAt: Date(),
                isSourceOnly: false,
                reviewState: "screenshot_prompt_candidate"
            )
        }
    }
}

// MARK: - Build 237 Action Button / Shortcuts "Screenshot is the Prompt" Intent

struct SaveScreenshotIntent: AppIntent {
    static let title: LocalizedStringResource = "Save Screenshot to Savvy"
    static let description = IntentDescription("Analyze a screenshot with Savvy and queue places or plans into Review.")
    static let openAppWhenRun = false

    @Parameter(title: "Screenshot", supportedTypeIdentifiers: ["public.image"])
    var screenshot: IntentFile

    @Parameter(title: "Note", default: "")
    var note: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let auth = PrivyAuthService.shared
        let snapshot = try await auth.resolvedActiveOwner()
        let startedBy = snapshot.ownerSubject
        let isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        let locale = isChinese ? "zh-Hant" : "en"
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)

        let rawData = screenshot.data
        guard let jpegData = ScreenshotPromptCaptureClient.compressedJPEGData(from: rawData) else {
            let emptyPlan = ScreenshotPromptPlan(
                intent: "save_place",
                headline: isChinese ? "無法讀取這張截圖" : "Couldn't read screenshot",
                suggestedSteps: [isChinese ? "請改用較清晰的截圖再試一次" : "Try sharing a clearer screenshot"],
                places: [],
                mode: "fallback",
                model: nil
            )
            return .result(
                dialog: IntentDialog(stringLiteral: isChinese
                    ? "Savvy 無法讀取這張截圖，請再試一次。"
                    : "Savvy couldn't read that screenshot. Please try again."),
                view: SavvyPlanToReviewCard(plan: emptyPlan, sourceLabel: isChinese ? "截圖" : "Screenshot", showActionBar: false)
            )
        }

        // 1. Try Railway Gemini Vision POST /v0/capture/screenshot first when signed in.
        var resolvedPlan: ScreenshotPromptPlan?
        let apiBaseURL = SAVEProductionConfig.URLConfigValue(for: ["SAVE_API_URL", "WANDERLY_API_URL"])
            ?? SAVEProductionConfig.defaultAPIBaseURL
        if let token = try? await auth.accessToken(), !token.isEmpty {
            resolvedPlan = await ScreenshotPromptCaptureClient.capturePlan(
                jpegData: jpegData,
                caption: trimmedNote.isEmpty ? nil : trimmedNote,
                bearerToken: token,
                apiBaseURL: apiBaseURL,
                locale: locale
            )
        }

        var candidates: [PendingReviewCandidate] = []
        if let plan = resolvedPlan {
            candidates = ScreenshotPromptCaptureClient.reviewCandidates(
                from: plan,
                note: trimmedNote,
                ownerSubject: startedBy
            )
        }

        // 2. Seamless local OCR fallback when offline / unauthenticated / fallback mode.
        if candidates.isEmpty {
            let ocrLines = await ScreenshotPromptCaptureClient.recognizedTextLines(from: jpegData)
            if let ocrMatch = SocialOCRCandidateHeuristics.candidate(from: ocrLines) {
                let ocrSummary = ocrLines.prefix(8).joined(separator: "\n")
                var evidence = [
                    "Input: screenshot shortcut (local OCR fallback)",
                    "OCR-derived candidate: \(ocrMatch.name)"
                ]
                if !trimmedNote.isEmpty { evidence.append("User note: \(trimmedNote)") }
                let fallbackCandidate = PendingReviewCandidate(
                    ownerSubject: startedBy,
                    candidateName: ocrMatch.name,
                    address: "",
                    category: "food",
                    sourceURL: nil,
                    sourceText: [trimmedNote, ocrSummary].filter { !$0.isEmpty }.joined(separator: "\n"),
                    evidence: evidence,
                    confidence: ocrMatch.confidence,
                    missingInfo: ["Confirm exact address / coordinates before saving as a Map Stamp"],
                    savedAt: Date(),
                    isSourceOnly: false,
                    reviewState: "screenshot_ocr_candidate"
                )
                candidates = [fallbackCandidate]
                resolvedPlan = ScreenshotPromptPlan(
                    intent: "save_place",
                    headline: isChinese ? "儲存「\(ocrMatch.name)」" : "Save \(ocrMatch.name)",
                    suggestedSteps: [
                        isChinese ? "已透過離線辨識加入 Savvy 待確認清單" : "Queued via on-device OCR into Savvy Review",
                        isChinese ? "開啟 Savvy 確認地址後即可釘上地圖" : "Open Savvy to confirm the address before pinning"
                    ],
                    places: [
                        ScreenshotPromptPlace(
                            name: ocrMatch.name,
                            address: nil,
                            city: nil,
                            category: "food",
                            mustOrderDishes: nil,
                            scheduledTimeText: nil,
                            partySize: nil,
                            note: trimmedNote.isEmpty ? nil : trimmedNote,
                            confidence: "medium"
                        )
                    ],
                    mode: "fallback",
                    model: nil
                )
            }
        }

        // 3. Revalidate initiating owner before persisting anything to App Group or vault.
        try auth.revalidateActiveOwner(snapshot)
        try SavePlaceFromURLIntent.ensureInitiatingSession(snapshot)

        if candidates.isEmpty {
            let queuedURL = ScreenshotPromptCaptureClient.persistScreenshotToAppGroup(jpegData: jpegData)
            let clue = PendingReviewCandidate(
                ownerSubject: startedBy,
                candidateName: isChinese ? "截圖靈感線索" : "Screenshot clue",
                address: "",
                category: "food",
                sourceURL: nil,
                sourceText: trimmedNote.isEmpty ? nil : trimmedNote,
                evidence: [
                    "Input: screenshot shortcut",
                    queuedURL.map { "App Group screenshot queued: \($0.lastPathComponent)" } ?? "Screenshot saved as clue"
                ],
                confidence: 0.25,
                missingInfo: ["Verified place name", "Verified address", "User confirmation"],
                savedAt: Date(),
                isSourceOnly: true,
                reviewState: "screenshot_source_only"
            )
            _ = try? SaveLocalVaultService.shared.saveReviewCandidate(clue)
            let fallbackPlan = ScreenshotPromptPlan(
                intent: "trip_inspiration",
                headline: isChinese ? "已先保留截圖線索" : "Screenshot clue saved",
                suggestedSteps: [
                    isChinese ? "截圖已排入 Savvy 待確認清單" : "Queued your screenshot in Savvy Review",
                    isChinese ? "開啟 Savvy 補上店名或地址" : "Open Savvy to add the place name or address"
                ],
                places: [],
                mode: "fallback",
                model: nil
            )
            return .result(
                dialog: IntentDialog(stringLiteral: isChinese
                    ? "已先保留這張截圖到 Savvy 待確認清單。"
                    : "Saved this screenshot clue to Savvy Review."),
                view: SavvyPlanToReviewCard(plan: fallbackPlan, sourceLabel: isChinese ? "截圖" : "Screenshot", showActionBar: false)
            )
        }

        var savedCount = 0
        for var candidate in candidates {
            if candidate.ownerSubject == nil {
                candidate.ownerSubject = startedBy
            }
            if (try? SaveLocalVaultService.shared.saveReviewCandidate(candidate)) != nil {
                savedCount += 1
            }
        }

        let displayPlan = resolvedPlan ?? ScreenshotPromptPlan(
            intent: candidates.count > 1 ? "save_list" : "save_place",
            headline: isChinese ? "已加入 \(savedCount) 個待確認地點" : "Queued \(savedCount) places for review",
            suggestedSteps: [isChinese ? "開啟 Savvy 核對並釘上地圖" : "Open Savvy to confirm and pin on your map"],
            places: candidates.map {
                ScreenshotPromptPlace(
                    name: $0.candidateName,
                    address: $0.address.isEmpty ? nil : $0.address,
                    city: nil,
                    category: $0.category,
                    mustOrderDishes: nil,
                    scheduledTimeText: nil,
                    partySize: nil,
                    note: nil,
                    confidence: "medium"
                )
            },
            mode: "fallback",
            model: nil
        )

        let dialogText: String
        if isChinese {
            dialogText = savedCount == 1
                ? "已將「\(candidates[0].candidateName)」加入 Savvy 待確認清單。"
                : "已將 \(savedCount) 個地點加入 Savvy 待確認清單。"
        } else {
            dialogText = savedCount == 1
                ? "Added \(candidates[0].candidateName) to Savvy Review."
                : "Added \(savedCount) places to Savvy Review."
        }

        return .result(
            dialog: IntentDialog(stringLiteral: dialogText),
            view: SavvyPlanToReviewCard(
                plan: displayPlan,
                thumbnailImage: UIImage(data: jpegData),
                sourceLabel: isChinese ? "截圖" : "Screenshot",
                showActionBar: false
            )
        )
    }
}

// MARK: - Pure Edits Monochrome Light "Plan to review" Floating Sheet / Snippet View

struct SavvyPlanToReviewCard: View {
    let plan: ScreenshotPromptPlan
    var thumbnailImage: UIImage? = nil
    var sourceLabel: String = "截圖"
    var sourceSystemImage: String = "photo"
    var isChinese: Bool = Locale.preferredLanguages.first?.hasPrefix("zh") == true
    var showQuickControls: Bool = true
    var showActionBar: Bool = true
    var selectedIndices: Set<Int>? = nil

    private static let canvas = Color(red: 1, green: 1, blue: 1)
    private static let surface = Color(red: 242 / 255, green: 242 / 255, blue: 245 / 255)
    private static let hairline = Color(red: 229 / 255, green: 229 / 255, blue: 234 / 255)
    private static let ink = Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255)
    private static let muted = Color(red: 110 / 255, green: 110 / 255, blue: 115 / 255)

    private var activeSelection: Set<Int> {
        selectedIndices ?? Set(0..<plan.places.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header: Savvy Grokbot Eyes + Top eyebrow/source row + Full-width Inferred Headline
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle().fill(Self.ink)
                    HStack(spacing: 4.8) {
                        Capsule().fill(Self.canvas).frame(width: 4.5, height: 10.5)
                        Capsule().fill(Self.canvas).frame(width: 4.5, height: 10.5)
                    }
                }
                .frame(width: 32, height: 32)
                .clipShape(Circle())
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("Plan to review")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Self.muted)
                            .lineLimit(1)
                            .fixedSize()
                        if plan.mode == "gemini" {
                            Text(isChinese ? "AI 辨識" : "AI parsed")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Self.ink)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Self.surface, in: Capsule())
                                .overlay(Capsule().stroke(Self.hairline, lineWidth: 0.5))
                                .fixedSize()
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 4) {
                            Image(systemName: sourceSystemImage)
                                .font(.system(size: 10, weight: .semibold))
                            Text(sourceLabel)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .foregroundStyle(Self.muted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Self.surface, in: Capsule())
                        .overlay(Capsule().stroke(Self.hairline, lineWidth: 0.5))
                    }
                    Text(plan.headline)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Self.ink)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Thumbnail + concise suggestedSteps
            let steps = Array(plan.suggestedSteps.prefix(3))
            if thumbnailImage != nil || !steps.isEmpty {
                HStack(alignment: .top, spacing: 11) {
                    if let thumbnailImage {
                        Image(uiImage: thumbnailImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 50, height: 62)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Self.hairline, lineWidth: 0.5)
                            )
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                            HStack(alignment: .top, spacing: 7) {
                                Circle()
                                    .fill(Self.ink)
                                    .frame(width: 4, height: 4)
                                    .padding(.top, 5.5)
                                Text(step)
                                    .font(.system(size: 12.5, weight: .regular))
                                    .foregroundStyle(Self.muted)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .background(Self.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Self.hairline, lineWidth: 0.5)
                )
            }

            // Quick intent toggle (想去 / 去過) + 1-line note pill
            if showQuickControls {
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        HStack(spacing: 4) {
                            Image(systemName: "bookmark")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(isChinese ? "想去" : "Want to go")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(Self.canvas)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Self.ink, in: Capsule())

                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(isChinese ? "去過" : "Been here")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(Self.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                    }
                    .padding(3)
                    .background(Self.surface, in: Capsule())
                    .overlay(Capsule().stroke(Self.hairline, lineWidth: 0.5))

                    Spacer(minLength: 4)

                    HStack(spacing: 4) {
                        Image(systemName: "plus.bubble")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(isChinese ? "補一句備註" : "Add note")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Self.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Self.surface, in: Capsule())
                    .overlay(Capsule().stroke(Self.hairline, lineWidth: 0.5))
                }
            }

            // Selectable place list with mustOrderDishes / scheduledTimeText / partySize chips
            if !plan.places.isEmpty {
                VStack(spacing: 8) {
                    ForEach(Array(plan.places.prefix(4).enumerated()), id: \.offset) { index, place in
                        let isSelected = activeSelection.contains(index)
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(isSelected ? Self.ink : Self.muted)
                                .frame(width: 22, height: 22)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(place.name)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(Self.ink)
                                    .lineLimit(1)

                                let locationText = [place.address, place.city]
                                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                                    .first(where: { !$0.isEmpty }) ?? ""
                                if !locationText.isEmpty {
                                    Text(locationText)
                                        .font(.system(size: 12, weight: .regular))
                                        .foregroundStyle(Self.muted)
                                        .lineLimit(1)
                                }

                                let time = place.scheduledTimeText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                                let dishes = Array((place.mustOrderDishes ?? []).prefix(3))
                                if !time.isEmpty || (place.partySize ?? 0) > 0 || !dishes.isEmpty {
                                    HStack(spacing: 5) {
                                        if !time.isEmpty {
                                            HStack(spacing: 3) {
                                                Image(systemName: "clock")
                                                    .font(.system(size: 9.5, weight: .semibold))
                                                Text(time)
                                                    .font(.system(size: 10.5, weight: .semibold))
                                                    .monospacedDigit()
                                            }
                                            .foregroundStyle(Self.canvas)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3.5)
                                            .background(Self.ink, in: Capsule())
                                        }
                                        if let party = place.partySize, party > 0 {
                                            HStack(spacing: 3) {
                                                Image(systemName: "person.2")
                                                    .font(.system(size: 9.5, weight: .semibold))
                                                Text(isChinese ? "\(party) 人" : "\(party) ppl")
                                                    .font(.system(size: 10.5, weight: .semibold))
                                                    .monospacedDigit()
                                            }
                                            .foregroundStyle(Self.ink)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3.5)
                                            .background(Self.surface, in: Capsule())
                                            .overlay(Capsule().stroke(Self.hairline, lineWidth: 0.5))
                                        }
                                        ForEach(dishes, id: \.self) { dish in
                                            Text(dish)
                                                .font(.system(size: 10.5, weight: .medium))
                                                .foregroundStyle(Self.ink)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 3.5)
                                                .background(Self.surface, in: Capsule())
                                                .overlay(Capsule().stroke(Self.hairline, lineWidth: 0.5))
                                                .lineLimit(1)
                                        }
                                    }
                                }
                            }
                            Spacer(minLength: 2)
                        }
                        .padding(11)
                        .background(Self.canvas, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(isSelected ? Self.ink.opacity(0.28) : Self.hairline, lineWidth: isSelected ? 1 : 0.5)
                        )
                    }
                }
            }

            // 2-button monochrome bottom bar: 編輯 + 確認儲存
            if showActionBar {
                HStack(spacing: 10) {
                    Text(isChinese ? "編輯" : "Edit")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Self.ink)
                        .frame(minWidth: 88, minHeight: 46)
                        .padding(.horizontal, 14)
                        .background(Self.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Self.hairline, lineWidth: 0.5)
                        )

                    let countSuffix = plan.places.count > 1 ? " (\(activeSelection.count))" : ""
                    Text((isChinese ? "確認儲存" : "Confirm & Save") + countSuffix)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Self.canvas)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Self.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
        .background(Self.canvas, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Self.hairline, lineWidth: 0.5)
        )
        .preferredColorScheme(.light)
    }
}
