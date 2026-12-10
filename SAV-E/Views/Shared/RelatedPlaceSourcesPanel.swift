import SwiftUI

enum RelatedPlaceSourcesLoadState: Equatable {
    case idle
    case loading
    case loaded(RelatedPlaceSourcePack)
    case failed(RelatedPlaceSourcesDisplayError)
}

/// A source receipt is valid only for the exact confirmed venue identity that
/// started the request. The same Map Stamp can be corrected in place.
struct RelatedPlaceSourceRequestIdentity: Equatable {
    let placeID: UUID
    let googlePlaceID: String

    init(place: Place) {
        placeID = place.id
        googlePlaceID = place.googlePlaceId?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""
    }

    var isConfirmed: Bool { !googlePlaceID.isEmpty }

    func matches(_ receipt: RelatedSourcePlaceIdentity) -> Bool {
        isConfirmed && receipt.id == placeID && (receipt.requestedGooglePlaceId ?? receipt.googlePlaceId)?
            .trimmingCharacters(in: .whitespacesAndNewlines) == googlePlaceID
    }
}

enum RelatedPlaceSourcesDisplayError: Equatable {
    case signInRequired
    case mapStampUnavailable
    case publicVenueRequired
    case googleConfirmationRequired
    case rateLimited
    case temporarilyUnavailable
    case network
    case invalidResponse

    static func classify(_ error: Error) -> RelatedPlaceSourcesDisplayError {
        guard let error = error as? SupabaseError else {
            if error is RelatedPlaceSourcesClientError {
                return .invalidResponse
            }
            return .temporarilyUnavailable
        }

        switch error {
        case .notAuthenticated:
            return .signInRequired
        case .recordNotFound:
            return .mapStampUnavailable
        case .notConfigured:
            return .temporarilyUnavailable
        case .networkError:
            return .network
        case .invalidResponse:
            return .invalidResponse
        case .apiError(let statusCode, _):
            switch statusCode {
            case 400: return .publicVenueRequired
            case 401, 403: return .signInRequired
            case 404: return .mapStampUnavailable
            case 409: return .googleConfirmationRequired
            case 429: return .rateLimited
            case 503: return .temporarilyUnavailable
            default: return .temporarilyUnavailable
            }
        }
    }

    func title(language: AppLanguage) -> String {
        switch self {
        case .signInRequired:
            return language.localized(
                english: "Account required",
                traditionalChinese: "需要登入帳號",
                simplifiedChinese: "需要登录账号",
                japanese: "アカウントが必要です",
                korean: "계정 로그인 필요"
            )
        case .mapStampUnavailable:
            return language.localized(
                english: "Map Stamp unavailable",
                traditionalChinese: "找不到這個地圖章",
                simplifiedChinese: "找不到这个地图章",
                japanese: "マップスタンプが見つかりません",
                korean: "맵 스탬프를 찾을 수 없음"
            )
        case .publicVenueRequired:
            return language.localized(
                english: "Public venues only",
                traditionalChinese: "僅支援公開場所",
                simplifiedChinese: "仅支持公开场所",
                japanese: "公開施設のみ対応",
                korean: "공개 장소만 지원"
            )
        case .googleConfirmationRequired:
            return language.localized(
                english: "Confirm the exact place first",
                traditionalChinese: "請先確認正確地點",
                simplifiedChinese: "请先确认准确地点",
                japanese: "先に正確な場所を確認してください",
                korean: "먼저 정확한 장소를 확인해 주세요"
            )
        case .rateLimited:
            return language.localized(
                english: "Search limit reached",
                traditionalChinese: "已達搜尋次數上限",
                simplifiedChinese: "已达搜索次数上限",
                japanese: "検索回数の上限に達しました",
                korean: "검색 한도에 도달함"
            )
        case .temporarilyUnavailable:
            return language.localized(
                english: "Search unavailable",
                traditionalChinese: "目前無法搜尋",
                simplifiedChinese: "目前无法搜索",
                japanese: "現在検索できません",
                korean: "지금은 검색할 수 없음"
            )
        case .network:
            return language.localized(
                english: "Connection interrupted",
                traditionalChinese: "網路連線中斷",
                simplifiedChinese: "网络连接中断",
                japanese: "接続が中断されました",
                korean: "네트워크 연결이 끊김"
            )
        case .invalidResponse:
            return language.localized(
                english: "Receipt unavailable",
                traditionalChinese: "無法讀取搜尋收據",
                simplifiedChinese: "无法读取搜索收据",
                japanese: "検索レシートを読み込めません",
                korean: "검색 영수증을 불러올 수 없음"
            )
        }
    }

    func message(language: AppLanguage) -> String {
        switch self {
        case .signInRequired:
            return language.localized(
                english: "Sign in with your Savvy account to search sources for this private Map Stamp.",
                traditionalChinese: "請登入 Savvy 帳號，才能為這個私人地圖章搜尋來源。",
                simplifiedChinese: "请登录 Savvy 账号，才能为这个私人地图章搜索来源。",
                japanese: "このプライベートなマップスタンプの関連ソースを検索するには、Savvy アカウントでサインインしてください。",
                korean: "이 프라이빗 맵 스탬프의 출처를 검색하려면 Savvy 계정으로 로그인해 주세요."
            )
        case .mapStampUnavailable:
            return language.localized(
                english: "This Map Stamp may not be synced to your account yet.",
                traditionalChinese: "這個地圖章可能還沒有同步到你的帳號。",
                simplifiedChinese: "这个地图章可能还没有同步到你的账号。",
                japanese: "このマップスタンプはまだアカウントに同期されていない可能性があります。",
                korean: "이 맵 스탬프가 아직 계정에 동기화되지 않았을 수 있습니다."
            )
        case .publicVenueRequired:
            return language.localized(
                english: "Related-source discovery is limited to verified public venues.",
                traditionalChinese: "相關來源搜尋僅支援已驗證的公開場所。",
                simplifiedChinese: "相关来源搜索仅支持已验证的公开场所。",
                japanese: "関連ソースの検索は、確認済みの公開施設のみ対象です。",
                korean: "관련 출처 검색은 확인된 공개 장소에서만 지원됩니다."
            )
        case .googleConfirmationRequired:
            return language.localized(
                english: "Confirm this Map Stamp with an exact Google place before searching public sources.",
                traditionalChinese: "請先用正確的 Google 地點確認這個地圖章，再搜尋公開來源。",
                simplifiedChinese: "请先用准确的 Google 地点确认这个地图章，再搜索公开来源。",
                japanese: "公開ソースを検索する前に、このマップスタンプを正確な Google の場所と紐づけて確認してください。",
                korean: "공개 출처를 검색하기 전에 이 맵 스탬프를 정확한 Google 장소로 먼저 확인해 주세요."
            )
        case .rateLimited:
            return language.localized(
                english: "Wait a few minutes before searching this account again.",
                traditionalChinese: "請稍候幾分鐘，再使用這個帳號搜尋。",
                simplifiedChinese: "请稍等几分钟，再使用这个账号搜索。",
                japanese: "このアカウントで再検索するまで数分お待ちください。",
                korean: "몇 분 뒤에 이 계정으로 다시 검색해 주세요."
            )
        case .temporarilyUnavailable:
            return language.localized(
                english: "Public venue verification or search is temporarily unavailable. Try again later.",
                traditionalChinese: "公開場所驗證或搜尋暫時無法使用，請稍後再試。",
                simplifiedChinese: "公开场所验证或搜索暂时不可用，请稍后再试。",
                japanese: "公開施設の確認または検索が一時的に利用できません。しばらくしてからもう一度お試しください。",
                korean: "공개 장소 확인 또는 검색을 일시적으로 이용할 수 없습니다. 잠시 후 다시 시도해 주세요."
            )
        case .network:
            return language.localized(
                english: "Check your connection and try again.",
                traditionalChinese: "請檢查網路連線後再試一次。",
                simplifiedChinese: "请检查网络连接后再试一次。",
                japanese: "通信状況を確認して、もう一度お試しください。",
                korean: "네트워크 연결을 확인한 후 다시 시도해 주세요."
            )
        case .invalidResponse:
            return language.localized(
                english: "Savvy did not receive a valid source receipt. Nothing was saved.",
                traditionalChinese: "Savvy 沒有收到有效的來源收據，也沒有儲存任何內容。",
                simplifiedChinese: "Savvy 没有收到有效的来源收据，也没有保存任何内容。",
                japanese: "Savvy は有効なソースレシートを受け取れませんでした。何も保存されていません。",
                korean: "Savvy가 유효한 출처 영수증을 받지 못했습니다. 저장된 내용은 없습니다."
            )
        }
    }
}

struct RelatedPlaceSourcesPanel: View {
    @Environment(\.appLanguageSettings) private var languageSettings
    @Environment(\.openURL) private var openURL

    let place: Place
    let discover: (Place, Bool) async throws -> RelatedPlaceSourcePack

    @State private var state: RelatedPlaceSourcesLoadState = .idle
    @State private var loadRequestID: UUID?
    @State private var requestedForceRefresh = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            stateContent
        }
        .padding(14)
        .saveAtlasPaper(radius: 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.saved.relatedSources")
        .task(id: loadRequestID) {
            guard let requestID = loadRequestID else { return }
            await loadSources(requestID: requestID)
        }
        .onChange(of: requestIdentity) { _, _ in
            loadRequestID = nil
            requestedForceRefresh = false
            state = .idle
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "magnifyingglass.circle.fill")
                .font(.title3)
                .foregroundColor(.saveCocoa)

            VStack(alignment: .leading, spacing: 3) {
                Text(languageSettings.localized(
                    english: "Related public sources",
                    traditionalChinese: "相關公開來源",
                    simplifiedChinese: "相关公开来源",
                    japanese: "関連する公開ソース",
                    korean: "관련 공개 출처"
                ))
                .font(.subheadline.weight(.bold))
                .foregroundColor(.saveInk)

                Text(languageSettings.localized(
                    english: "Public-index candidates; verify before using.",
                    traditionalChinese: "這些是公開索引候選，使用前請再次確認。",
                    simplifiedChinese: "这些是公开索引候选，使用前请再次确认。",
                    japanese: "公開インデックスの候補です。利用前に内容をご確認ください。",
                    korean: "공개 인덱스 후보입니다. 사용하기 전에 내용을 확인해 주세요."
                ))
                .font(.caption)
                .foregroundColor(.saveCocoa.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var stateContent: some View {
        switch state {
        case .idle:
            VStack(alignment: .leading, spacing: 10) {
                if !hasGoogleIdentity {
                    identityRequiredNotice
                }

                Text(languageSettings.localized(
                    english: "Search seven supported platforms for this confirmed place. Results will not change your Map Stamp or Trip.",
                    traditionalChinese: "在七個支援平台搜尋這個已確認地點；結果不會改動地圖章或行程。",
                    simplifiedChinese: "在七个支持平台中搜索这个已确认地点；结果不会改动地图章或行程。",
                    japanese: "対応する 7 つのプラットフォームでこの確認済みの場所を検索します。検索結果によってマップスタンプや旅行プランが変更されることはありません。",
                    korean: "지원되는 7개 플랫폼에서 이 확인된 장소를 검색합니다. 결과는 맵 스탬프나 여행 일정에 영향을 주지 않습니다."
                ))
                .font(.caption)
                .foregroundColor(.saveMutedText)
                .fixedSize(horizontal: false, vertical: true)

                findButton(
                    title: languageSettings.localized(
                        english: "Find related sources",
                        traditionalChinese: "尋找相關來源",
                        simplifiedChinese: "查找相关来源",
                        japanese: "関連ソースを探す",
                        korean: "관련 출처 찾기"
                    ),
                    systemImage: "sparkle.magnifyingglass",
                    forceRefresh: false
                )
                .disabled(!hasGoogleIdentity)
            }

        case .loading:
            HStack(spacing: 10) {
                ProgressView()
                    .tint(.saveCocoa)
                Text(languageSettings.localized(
                    english: "Searching supported public sources…",
                    traditionalChinese: "正在搜尋支援的公開來源…",
                    simplifiedChinese: "正在搜索支持的公开来源…",
                    japanese: "対応する公開ソースを検索中…",
                    korean: "지원되는 공개 출처 검색 중…"
                ))
                .font(.caption.weight(.semibold))
                .foregroundColor(.saveCocoa)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .accessibilityIdentifier("drawer.saved.relatedSources.loading")

        case .loaded(let pack):
            loadedContent(pack)

        case .failed(let error):
            failedContent(error)
        }
    }

    private func loadedContent(_ pack: RelatedPlaceSourcePack) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let storage = pack.storage, storage.isStale {
                staleNotice(storage)
            }

            if pack.sources.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(emptyStateTitle(pack))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.saveInk)

                    Text(emptyStateMessage(pack))
                    .font(.caption)
                    .foregroundColor(.saveMutedText)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("drawer.saved.relatedSources.empty")
            } else {
                ForEach(Array(pack.sources.enumerated()), id: \.element.id) { index, source in
                    RelatedPlaceSourceRow(source: source) {
                        openURL(source.url)
                    }
                    .accessibilityIdentifier(
                        "drawer.saved.relatedSources.result.\(source.platform.rawValue).\(index)"
                    )
                }
            }

            coverageView(pack)

            Button {
                startDiscovery(forceRefresh: true)
            } label: {
                Label(
                    languageSettings.localized(
                        english: "Refresh public sources",
                        traditionalChinese: "重新搜尋公開來源",
                        simplifiedChinese: "重新搜索公开来源",
                        japanese: "公開ソースを再検索",
                        korean: "공개 출처 다시 검색"
                    ),
                    systemImage: "arrow.clockwise"
                )
                .saveOutlinedButton(fill: SaveAtlasPalette.paper)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("drawer.saved.relatedSources.refresh")
        }
    }

    private func coverageView(_ pack: RelatedPlaceSourcePack) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(languageSettings.localized(
                english: "Coverage receipt",
                traditionalChinese: "搜尋範圍收據",
                simplifiedChinese: "搜索范围收据",
                japanese: "検索範囲レシート",
                korean: "검색 범위 영수증"
            ))
            .font(.caption.weight(.bold))
            .foregroundColor(.saveCocoa)

            FlowLayout(spacing: 6) {
                ForEach(pack.coverage) { entry in
                    RelatedSourceCoverageChip(entry: entry)
                }
            }

            Text(receiptSummary(pack))
                .font(.caption2.weight(.medium))
                .foregroundColor(.saveMutedText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .saveAtlasPaper(radius: 12)
        .accessibilityIdentifier("drawer.saved.relatedSources.coverage")
    }

    private func failedContent(_ error: RelatedPlaceSourcesDisplayError) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(error.title(language: languageSettings.language))
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(.subheadline.weight(.bold))
            .foregroundColor(.saveError)

            Text(error.message(language: languageSettings.language))
                .font(.caption)
                .foregroundColor(.saveMutedText)
                .fixedSize(horizontal: false, vertical: true)

            findButton(
                title: languageSettings.localized(
                    english: "Try again",
                    traditionalChinese: "再試一次",
                    simplifiedChinese: "再试一次",
                    japanese: "もう一度試す",
                    korean: "다시 시도"
                ),
                systemImage: "arrow.clockwise",
                forceRefresh: true
            )
        }
        .accessibilityIdentifier("drawer.saved.relatedSources.error")
    }

    private func findButton(title: String, systemImage: String, forceRefresh: Bool) -> some View {
        Button {
            startDiscovery(forceRefresh: forceRefresh)
        } label: {
            Label(title, systemImage: systemImage)
        }
        .buttonStyle(SaveBrandPrimaryButtonStyle(fill: SaveAtlasPalette.coral, foreground: .white))
        .disabled(state == .loading || !hasGoogleIdentity)
        .accessibilityIdentifier("drawer.saved.relatedSources.find")
    }

    private var hasGoogleIdentity: Bool {
        requestIdentity.isConfirmed
    }

    private var requestIdentity: RelatedPlaceSourceRequestIdentity {
        RelatedPlaceSourceRequestIdentity(place: place)
    }

    private var identityRequiredNotice: some View {
        Label {
            Text(languageSettings.localized(
                english: "Confirm the exact Google place before searching public sources.",
                traditionalChinese: "請先確認正確的 Google 地點，再搜尋公開來源。",
                simplifiedChinese: "请先确认准确的 Google 地点，再搜索公开来源。",
                japanese: "公開ソースを検索する前に、正確な Google の場所を確認してください。",
                korean: "공개 출처를 검색하기 전에 정확한 Google 장소를 먼저 확인해 주세요."
            ))
        } icon: {
            Image(systemName: "checkmark.seal")
        }
        .font(.caption.weight(.semibold))
        .foregroundColor(.saveCocoa)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("drawer.saved.relatedSources.identityRequired")
    }

    private func startDiscovery(forceRefresh: Bool) {
        guard hasGoogleIdentity else { return }
        SaveHaptics.tap()
        state = .loading
        requestedForceRefresh = forceRefresh
        loadRequestID = UUID()
    }

    private func loadSources(requestID: UUID) async {
        let requestedPlace = place
        let requestedIdentity = requestIdentity
        do {
            let pack = try await discover(requestedPlace, requestedForceRefresh)
            try Task.checkCancellation()
            guard loadRequestID == requestID,
                  requestIdentity == requestedIdentity
            else { return }
            // A cached response can predate an in-place Google identity correction.
            guard requestedIdentity.matches(pack.place) else {
                state = .failed(.invalidResponse)
                return
            }
            state = .loaded(pack)
        } catch is CancellationError {
            return
        } catch {
            guard loadRequestID == requestID,
                  requestIdentity == requestedIdentity
            else { return }
            state = .failed(RelatedPlaceSourcesDisplayError.classify(error))
        }
    }

    @ViewBuilder
    private func staleNotice(_ storage: RelatedSourcesStorage) -> some View {
        Label {
            Text(languageSettings.localized(
                english: "Saved result may be out of date · Last checked \(staleAgeDays(storage.fetchedAt)) days ago.",
                traditionalChinese: "已儲存的結果可能已過期 · 上次檢查是 \(staleAgeDays(storage.fetchedAt)) 天前。",
                simplifiedChinese: "已保存的结果可能已过期 · 上次检查于 \(staleAgeDays(storage.fetchedAt)) 天前。",
                japanese: "保存済みの結果は古い可能性があります · 最終確認：\(staleAgeDays(storage.fetchedAt)) 日前。",
                korean: "저장된 결과가 오래되었을 수 있습니다 · 마지막 확인: \(staleAgeDays(storage.fetchedAt))일 전."
            ))
        } icon: {
            Image(systemName: "clock.badge.exclamationmark")
        }
        .font(.caption.weight(.semibold))
        .foregroundColor(.saveCocoa)
        .accessibilityIdentifier("drawer.saved.relatedSources.stale")
    }

    private func emptyStateTitle(_ pack: RelatedPlaceSourcePack) -> String {
        if pack.coverage.contains(where: { $0.status != .searched }) {
            return languageSettings.localized(
                english: "Search coverage incomplete",
                traditionalChinese: "搜尋範圍不完整",
                simplifiedChinese: "搜索范围不完整",
                japanese: "検索範囲が不完全です",
                korean: "검색 범위가 완전하지 않음"
            )
        }
        return languageSettings.localized(
            english: "No useful public candidates found",
            traditionalChinese: "沒有找到可用的公開候選",
            simplifiedChinese: "没有找到可用的公开候选",
            japanese: "有用な公開候補が見つかりませんでした",
            korean: "유용한 공개 후보를 찾지 못했습니다"
        )
    }

    private func emptyStateMessage(_ pack: RelatedPlaceSourcePack) -> String {
        if pack.coverage.contains(where: { $0.status != .searched }) {
            return languageSettings.localized(
                english: "Some requested platforms failed or returned partial coverage. Use the receipt below before drawing any conclusion.",
                traditionalChinese: "部分指定平台搜尋失敗或只取得部分範圍；請先查看下方收據再判斷。",
                simplifiedChinese: "部分指定平台搜索失败或仅返回部分范围；请先查看下方收据再做判断。",
                japanese: "一部の対象プラットフォームで検索に失敗したか、部分的な結果のみ返されました。判断する前に下のレシートを確認してください。",
                korean: "일부 요청한 플랫폼에서 검색이 실패했거나 일부 범위만 반환되었습니다. 판단하기 전에 아래 영수증을 확인해 주세요."
            )
        }
        return languageSettings.localized(
            english: "The searched platforms are listed below. This does not mean no post exists.",
            traditionalChinese: "下方列出已搜尋的平台；這不代表網路上完全沒有相關貼文。",
            simplifiedChinese: "下方列出了已搜索的平台；这并不代表网上完全没有相关帖子。",
            japanese: "検索済みのプラットフォームを以下に表示しています。関連投稿が存在しないことを意味するものではありません。",
            korean: "검색한 플랫폼 목록은 아래와 같습니다. 관련 게시물이 전혀 없다는 뜻은 아닙니다."
        )
    }

    private func staleAgeDays(_ fetchedAt: String) -> Int {
        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = fractionalFormatter.date(from: fetchedAt)
            ?? ISO8601DateFormatter().date(from: fetchedAt)
        guard let date else { return 7 }
        return max(7, Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 7)
    }

    private func receiptSummary(_ pack: RelatedPlaceSourcePack) -> String {
        let failedCount = pack.coverage.filter { $0.status == .failed }.count
        let candidateCount = pack.sources.count
        if failedCount > 0 {
            return languageSettings.localized(
                english: "\(candidateCount) candidates · \(pack.receipt.searchedPlatforms.count) platforms searched · \(failedCount) unavailable. Public-index coverage, not every post.",
                traditionalChinese: "\(candidateCount) 個候選 · 已搜尋 \(pack.receipt.searchedPlatforms.count) 個平台 · \(failedCount) 個無法使用。這是公開索引範圍，不是所有貼文。",
                simplifiedChinese: "\(candidateCount) 个候选 · 已搜索 \(pack.receipt.searchedPlatforms.count) 个平台 · \(failedCount) 个不可用。这是公开索引范围，并非所有帖子。",
                japanese: "候補 \(candidateCount) 件 · \(pack.receipt.searchedPlatforms.count) プラットフォーム検索済み · \(failedCount) 件利用不可。公開インデックスの範囲であり、すべての投稿ではありません。",
                korean: "후보 \(candidateCount)개 · \(pack.receipt.searchedPlatforms.count)개 플랫폼 검색됨 · \(failedCount)개 이용 불가. 공개 인덱스 범위이며 모든 게시물을 포함하지는 않습니다."
            )
        }
        return languageSettings.localized(
            english: "\(candidateCount) candidates · \(pack.receipt.searchedPlatforms.count) platforms searched. Public-index coverage, not every post.",
            traditionalChinese: "\(candidateCount) 個候選 · 已搜尋 \(pack.receipt.searchedPlatforms.count) 個平台。這是公開索引範圍，不是所有貼文。",
            simplifiedChinese: "\(candidateCount) 个候选 · 已搜索 \(pack.receipt.searchedPlatforms.count) 个平台。这是公开索引范围，并非所有帖子。",
            japanese: "候補 \(candidateCount) 件 · \(pack.receipt.searchedPlatforms.count) プラットフォーム検索済み。公開インデックスの範囲であり、すべての投稿ではありません。",
            korean: "후보 \(candidateCount)개 · \(pack.receipt.searchedPlatforms.count)개 플랫폼 검색됨. 공개 인덱스 범위이며 모든 게시물을 포함하지는 않습니다."
        )
    }
}

private struct RelatedPlaceSourceRow: View {
    @Environment(\.appLanguageSettings) private var languageSettings

    let source: RelatedPlaceSource
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(source.platform.displayName)
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.saveInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(SaveAtlasPalette.kraft.opacity(0.55))
                        .clipShape(Capsule())

                    Text(relationLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.saveCocoa)

                    Spacer(minLength: 0)

                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.saveCocoa)
                }

                Text(source.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.saveInk)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)

                if let snippet = source.snippet, !snippet.isEmpty {
                    Text(snippet)
                        .font(.caption)
                        .foregroundColor(.saveMutedText)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .saveAtlasPaper(radius: 12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(source.platform.displayName), \(source.title), \(relationLabel)")
        .accessibilityHint(languageSettings.localized(
            english: "Opens the public source. It will not save or change this Map Stamp.",
            traditionalChinese: "開啟公開來源，不會儲存或改動這個地圖章。",
            simplifiedChinese: "打开公开来源，不会保存或改动这个地图章。",
            japanese: "公開ソースを開きます。このマップスタンプは保存・変更されません。",
            korean: "공개 출처를 엽니다. 이 맵 스탬프는 저장되거나 변경되지 않습니다."
        ))
    }

    private var relationLabel: String {
        switch source.relation {
        case .samePlace:
            return languageSettings.localized(
                english: "Likely same venue · Candidate",
                traditionalChinese: "可能是同一地點 · 候選",
                simplifiedChinese: "可能是同一地点 · 候选",
                japanese: "同じ場所の可能性あり · 候補",
                korean: "같은 장소일 가능성 높음 · 후보"
            )
        case .mentionsPlace:
            return languageSettings.localized(
                english: "Mentions venue · Candidate",
                traditionalChinese: "提到此地點 · 候選",
                simplifiedChinese: "提到此地点 · 候选",
                japanese: "この場所に言及 · 候補",
                korean: "이 장소를 언급함 · 후보"
            )
        }
    }
}

private struct RelatedSourceCoverageChip: View {
    let entry: RelatedSourceCoverage

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: statusIcon)
                .font(.caption2.weight(.bold))
            Text("\(entry.platform.displayName) \(entry.resultCount)")
                .font(.caption2.weight(.semibold))
        }
        .foregroundColor(.saveInk)
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(statusColor.opacity(0.64))
        .clipShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.platform.displayName), \(entry.status.rawValue), \(entry.resultCount) results")
    }

    private var statusIcon: String {
        switch entry.status {
        case .searched: return "checkmark.circle.fill"
        case .partial: return "exclamationmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }

    private var statusColor: Color {
        switch entry.status {
        case .searched: return SaveAtlasPalette.mint
        case .partial: return SaveAtlasPalette.honey
        case .failed: return .saveError.opacity(0.38)
        }
    }
}
