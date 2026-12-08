#if SAVVY_MAIN_APP
import ImageIO
import MapKit
import SwiftUI

@MainActor
struct LivePublicDiscoverySummary: View {
    @ObservedObject var model: LivePublicDiscoveryModel
    let onRetry: () -> Void
    let onMore: () -> Void
    @Environment(\.appLanguageSettings) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(copy("Explore posts", "探索公開貼文", "探索公开帖子", "公開投稿を探索", "공개 게시물 탐색"), systemImage: "sparkle.magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if model.isLoading || model.isLoadingMore { ProgressView() }
            }
            if model.unavailable {
                Text(copy("Public posts aren’t available right now. Your saved places are in Mine.",
                          "公開貼文暫時無法載入。你的收藏仍可在「我的」查看。",
                          "公开帖子暂时无法加载。你的收藏仍可在“我的”中查看。",
                          "公開投稿を今読み込めません。保存済みの場所は「マイ」で確認できます。",
                          "지금은 공개 게시물을 불러올 수 없어요. 저장한 장소는 '내 목록'에서 확인할 수 있어요."))
                    .font(.caption).foregroundStyle(DateTheme.muted)
                Button(copy("Try again", "重新載入", "重新加载", "もう一度試す", "다시 시도"), action: onRetry).frame(minHeight: 44)
            } else if let page = model.page {
                let postCount = Set(page.posts.map(\.id)).count
                Text(postCount == 0
                     ? copy("No indexed posts in this area. Try another area.", "這個範圍還沒有已收錄的貼文，試試其他區域。", "此范围内还没有收录的帖子，试试其他区域。", "このエリアにはまだ収録された投稿がありません。別のエリアをお試しください。", "이 지역에 등록된 게시물이 아직 없어요. 다른 지역을 탐색해 보세요.")
                     : copy("\(postCount) posts · \(page.venues.count) places", "\(postCount) 篇貼文 · \(page.venues.count) 個地點", "\(postCount) 篇帖子 · \(page.venues.count) 个地点", "投稿 \(postCount) 件・場所 \(page.venues.count) 件", "게시물 \(postCount)건 · 장소 \(page.venues.count)곳"))
                    .font(.caption).foregroundStyle(DateTheme.muted)
                let connected = page.coverage.filter { $0.status == "connected" }.map { Self.platformName($0.platform, language: language.language) }
                Text(connected.isEmpty ? copy("No platforms connected", "尚未接通平台", "尚未接入平台", "連携中のプラットフォームなし", "연결된 플랫폼 없음")
                     : copy("Indexed sources: ", "已收錄來源：", "已收录来源：", "収録ソース：", "수록 출처: ") + connected.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(DateTheme.muted)
                if page.nextCursor != nil {
                    Button(copy("Show more posts", "顯示更多貼文", "显示更多帖子", "さらに投稿を見る", "게시물 더 보기"), action: onMore)
                        .disabled(model.isLoadingMore).frame(minHeight: 44)
                }
            } else {
                Text(copy("Finding public posts in this area…", "正在找這個範圍的公開貼文…", "正在查找此范围的公开帖子…", "このエリアの公開投稿を探しています…", "이 지역의 공개 게시물을 찾는 중…"))
                    .font(.caption).foregroundStyle(DateTheme.muted)
            }
        }.accessibilityIdentifier("live.discovery.summary")
    }

    static func platformName(_ platform: String) -> String {
        platformName(platform, language: .traditionalChinese)
    }

    static func platformName(_ platform: String, language: AppLanguage) -> String {
        switch platform.lowercased() {
        case "instagram": "Instagram"
        case "threads": "Threads"
        case "xiaohongshu":
            language.localized(
                english: "Xiaohongshu",
                traditionalChinese: "小紅書",
                simplifiedChinese: "小红书",
                japanese: "小紅書 (RED)",
                korean: "샤오홍슈"
            )
        case "youtube": "YouTube"
        case "tiktok": "TikTok"
        case "douyin":
            language.localized(
                english: "Douyin",
                traditionalChinese: "抖音",
                simplifiedChinese: "抖音",
                japanese: "Douyin",
                korean: "더우인"
            )
        case "x", "twitter": "X"
        default: platform
        }
    }
    private func copy(
        _ english: String,
        _ traditionalChinese: String,
        _ simplifiedChinese: String,
        _ japanese: String,
        _ korean: String
    ) -> String {
        language.localized(
            english: english,
            traditionalChinese: traditionalChinese,
            simplifiedChinese: simplifiedChinese,
            japanese: japanese,
            korean: korean
        )
    }
}

@MainActor
struct LivePublicDiscoveryDetail: View {
    let venue: LivePublicDiscoveryVenue
    let ownerSubject: String
    let sessionGeneration: Int
    let alreadySaved: Bool
    let isSaving: Bool
    let saveError: String?
    let onSave: () -> Void
    let onDirections: () -> Void
    let onClose: () -> Void
    var discoveryExpiresAt: Date? = nil
    var onGuideDestination: ((LivePublicGuideDestination) -> Void)? = nil
    var canReadPost: @MainActor (LivePublicDiscoveryPost) -> Bool = { _ in false }
    var initialPlatformFilter: String? = nil
    @State private var guidePresented = false
    @State private var showAllPosts = false
    @State private var activePlatformFilter: String?
    @Environment(\.appLanguageSettings) private var language

    init(venue: LivePublicDiscoveryVenue, ownerSubject: String, sessionGeneration: Int,
         alreadySaved: Bool, isSaving: Bool, saveError: String?,
         onSave: @escaping () -> Void, onDirections: @escaping () -> Void, onClose: @escaping () -> Void,
         discoveryExpiresAt: Date? = nil,
         onGuideDestination: ((LivePublicGuideDestination) -> Void)? = nil,
         canReadPost: @escaping @MainActor (LivePublicDiscoveryPost) -> Bool = { _ in false },
         initialPlatformFilter: String? = nil) {
        self.venue = venue
        self.ownerSubject = ownerSubject
        self.sessionGeneration = sessionGeneration
        self.alreadySaved = alreadySaved
        self.isSaving = isSaving
        self.saveError = saveError
        self.onSave = onSave
        self.onDirections = onDirections
        self.onClose = onClose
        self.discoveryExpiresAt = discoveryExpiresAt
        self.onGuideDestination = onGuideDestination
        self.canReadPost = canReadPost
        self.initialPlatformFilter = initialPlatformFilter
        let available = Set(venue.posts.map { $0.platform.lowercased() })
        let matched = initialPlatformFilter.flatMap { available.contains($0.lowercased()) ? $0.lowercased() : nil }
        _activePlatformFilter = State(initialValue: matched)
    }

    private var availablePlatforms: [String] {
        var seen = Set<String>()
        return venue.postsByHighlight.map { $0.platform.lowercased() }.filter { seen.insert($0).inserted }
    }

    var body: some View {
        let basePosts = showAllPosts ? venue.postsByHighlight : venue.highlightedPosts
        let displayedPosts: [LivePublicDiscoveryPost] = {
            guard let activePlatformFilter else { return basePosts }
            return venue.postsByHighlight.filter { $0.platform.lowercased() == activePlatformFilter }
        }()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let pin = LiveMapPlace.discovery(venue), LiveBusinessPhotoSource.resolve(pin.place).hasPhoto {
                        VStack(alignment: .leading, spacing: 4) {
                            LiveBusinessPhoto(place: pin.place)
                                .frame(height: 190).clipped().clipShape(RoundedRectangle(cornerRadius: 18))
                            if case .bundled(let photo) = LiveBusinessPhotoSource.resolve(pin.place), let source = photo.original {
                                Link(photo.credit, destination: source).font(.caption).foregroundStyle(DateTheme.muted)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Label(copy("Public posts", "公開貼文", "公开帖子", "公開投稿", "공개 게시물"), systemImage: "globe.asia.australia")
                            .font(.caption.weight(.semibold)).foregroundStyle(DateTheme.blue)
                        Text(venue.place.name).font(.title2.weight(.bold))
                        Text(venue.place.address).font(.subheadline).foregroundStyle(DateTheme.muted)
                        let now = Date()
                        if let discoveryExpiresAt, discoveryExpiresAt > now,
                           let count = venue.recentTopicAccountCount(at: now) {
                            Label(copy("\(count) accounts posted about this place in the past 30 days",
                                       "近 30 天有 \(count) 個帳號提到這裡",
                                       "近 30 天有 \(count) 个账号提到这里",
                                       "過去 30 日間に \(count) 件のアカウントがこの場所を投稿",
                                       "최근 30일간 \(count)개 계정이 이 장소를 언급했어요"),
                                  systemImage: "flame.fill")
                                .font(.caption.weight(.semibold)).foregroundStyle(DateTheme.ink)
                                .accessibilityIdentifier("live.discovery.recentTopic")
                        }
                        Text(copy("Check the place before saving. Posts are their authors’ views.",
                                  "收藏前請確認地點；貼文內容代表原作者的分享。",
                                  "收藏前请确认地点；帖子内容仅代表原作者观点。",
                                  "保存前に場所をご確認ください。投稿内容は各投稿者の見解です。",
                                  "저장 전에 장소를 확인하세요. 게시물 내용은 작성자의 의견입니다."))
                            .font(.caption).foregroundStyle(DateTheme.muted)
                    }
                    HStack(spacing: 12) {
                        Button(action: onSave) {
                            Label(alreadySaved
                                  ? copy("Saved", "已收藏", "已收藏", "保存済み", "저장됨")
                                  : copy("Confirm & save", "確認地點並收藏", "确认地点并收藏", "確認して保存", "확인 후 저장"),
                                  systemImage: alreadySaved ? "bookmark.fill" : "bookmark")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                        }.buttonStyle(.plain).foregroundStyle(DateTheme.actionInk)
                            .background(DateTheme.action, in: Capsule()).disabled(alreadySaved || isSaving)
                        Button(action: onDirections) {
                            Image(systemName: "arrow.turn.up.right").frame(width: 48, height: 48)
                        }.buttonStyle(.plain).background(DateTheme.soft, in: Circle())
                            .accessibilityLabel(copy("Walking directions", "步行導航", "步行导航", "徒歩ルート", "도보 길찾기"))
                    }
                    if onGuideDestination != nil, discoveryExpiresAt != nil {
                        Button { guidePresented = true } label: {
                            Label(copy("Plan with friends", "和朋友一起安排", "和朋友一起安排", "友だちと計画する", "친구와 함께 계획하기"), systemImage: "person.2")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                        }.buttonStyle(.plain).background(DateTheme.soft, in: Capsule())
                            .disabled(isSaving).accessibilityIdentifier("live.discovery.guide")
                    }
                    if isSaving { ProgressView(copy("Saving…", "正在收藏…", "正在收藏…", "保存中…", "저장 중…")) }
                    if let saveError { Text(saveError).font(.caption).foregroundStyle(DateTheme.ink) }
                    if availablePlatforms.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                platformFilterChip(title: copy("All (\(venue.posts.count))", "全部 (\(venue.posts.count))", "全部 (\(venue.posts.count))", "すべて (\(venue.posts.count))", "전체 (\(venue.posts.count))"),
                                                   symbol: "globe.asia.australia",
                                                   selected: activePlatformFilter == nil) {
                                    activePlatformFilter = nil
                                }
                                ForEach(availablePlatforms, id: \.self) { platform in
                                    let count = venue.posts.filter { $0.platform.lowercased() == platform }.count
                                    platformFilterChip(
                                        title: "\(LivePublicDiscoverySummary.platformName(platform, language: language.language)) (\(count))",
                                        symbol: LiveExploreSourceFilter.symbol(for: platform),
                                        selected: activePlatformFilter == platform
                                    ) {
                                        activePlatformFilter = platform
                                    }
                                }
                            }
                        }
                        .accessibilityIdentifier("live.discovery.platformFilter")
                    }
                    ForEach(displayedPosts) { post in
                        VStack(alignment: .leading, spacing: 12) {
                            if post.cover != nil {
                                LivePublicPostCover(post: post, ownerSubject: ownerSubject, sessionGeneration: sessionGeneration)
                                    .frame(height: 190).clipped().clipShape(RoundedRectangle(cornerRadius: 18))
                            }
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Label(LivePublicDiscoverySummary.platformName(post.platform, language: language.language),
                                          systemImage: LiveExploreSourceFilter.symbol(for: post.platform))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(DateTheme.blue)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(DateTheme.soft, in: Capsule())
                                    Text(post.authorName ?? post.authorHandle ?? copy("Author unavailable", "作者資料暫缺", "作者信息暂缺", "投稿者情報なし", "작성자 정보 없음"))
                                        .font(.subheadline.weight(.semibold))
                                }
                                Spacer()
                                LivePublicPostDateLabel(post: post)
                            }
                            if !post.title.isEmpty { Text(post.title).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
                            if let expiry = discoveryExpiresAt {
                                LiveVenueOriginalButton(post: post, expiresAt: expiry, isCurrent: { canReadPost(post) })
                            }
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            .background(DateTheme.surface, in: RoundedRectangle(cornerRadius: 22))
                    }
                    if activePlatformFilter == nil, venue.posts.count > LivePublicDiscoveryVenue.highlightLimit {
                        Button(showAllPosts
                               ? copy("Show highlights", "只看精選", "仅看精选", "ハイライトのみ表示", "주요 게시물만 보기")
                               : copy("Show all \(venue.posts.count) posts", "查看全部 \(venue.posts.count) 篇貼文", "查看全部 \(venue.posts.count) 篇帖子", "全 \(venue.posts.count) 件の投稿を見る", "게시물 \(venue.posts.count)건 모두 보기")) {
                            showAllPosts.toggle()
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .tint(DateTheme.blue)
                        .accessibilityIdentifier("live.discovery.allPosts")
                    }
                }.padding(20)
            }.background(Color.clear).foregroundStyle(DateTheme.ink)
                .navigationTitle(copy("\(venue.posts.count) posts", "\(venue.posts.count) 篇貼文", "\(venue.posts.count) 篇帖子", "投稿 \(venue.posts.count) 件", "게시물 \(venue.posts.count)건"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(copy("Close", "關閉", "关闭", "閉じる", "닫기"), action: onClose)
                            .accessibilityIdentifier("live.discovery.detail.close")
                    }
                }
        }.accessibilityElement(children: .contain)
            .accessibilityIdentifier("live.discovery.detail")
            .onChange(of: venue.id) { _, _ in
                showAllPosts = false
                let available = Set(venue.posts.map { $0.platform.lowercased() })
                activePlatformFilter = initialPlatformFilter.flatMap { available.contains($0.lowercased()) ? $0.lowercased() : nil }
            }
            .sheet(isPresented: $guidePresented) {
                if let expiry = discoveryExpiresAt {
                    LivePublicGuideChooser(venue: venue, expiresAt: expiry, ownerSubject: ownerSubject,
                        sessionGeneration: sessionGeneration, onDestination: { target in
                            guidePresented = false; onGuideDestination?(target)
                        }, onClose: { guidePresented = false })
                        .presentationDetents([.large]).presentationBackground(DateTheme.canvas)
                }
            }
    }

    private func platformFilterChip(title: String, symbol: String, selected: Bool,
                                    action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12).frame(minHeight: 34)
                .foregroundStyle(selected ? DateTheme.actionInk : DateTheme.ink)
                .background(selected ? DateTheme.action : DateTheme.soft, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func copy(
        _ english: String,
        _ traditionalChinese: String,
        _ simplifiedChinese: String,
        _ japanese: String,
        _ korean: String
    ) -> String {
        language.localized(
            english: english,
            traditionalChinese: traditionalChinese,
            simplifiedChinese: simplifiedChinese,
            japanese: japanese,
            korean: korean
        )
    }
}

private struct LivePublicPostDateLabel: View {
    let post: LivePublicDiscoveryPost
    @Environment(\.locale) private var locale

    var body: some View {
        Group {
            if let day = post.formattedPublicationDay(locale: locale) {
                Text(day)
            } else if let date = post.publishedAt.flatMap(LivePublicPostCover.date) {
                Text(date, style: .date)
            }
        }.font(.caption2).foregroundStyle(DateTheme.muted)
    }
}

@MainActor
struct LiveVenueOriginalButton: View {
    let post: LivePublicDiscoveryPost
    let expiresAt: Date
    let isCurrent: @MainActor () -> Bool
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.openURL) private var openURL
    @State private var presented = false

    var body: some View {
        if let url = post.sourceLink {
            let source = LiveSourcePostURL.parse(url)
            Button {
                guard Date() < expiresAt, isCurrent() else { return }
                if source != nil { presented = true }
                else { openURL(url) }
            } label: {
                let platform = LivePublicDiscoverySummary.platformName(post.platform, language: language.language)
                Label(language.localized(
                    english: "Read on \(platform)",
                    traditionalChinese: "在 \(platform) 查看原文",
                    simplifiedChinese: "在 \(platform) 查看原文",
                    japanese: "\(platform) で元投稿を見る",
                    korean: "\(platform)에서 원본 보기"
                ),
                      systemImage: "arrow.up.right")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .tint(DateTheme.blue)
            .accessibilityIdentifier("live.discovery.original.\(post.id)")
            .sheet(isPresented: $presented) {
                if let source {
                    LiveSourcePostView(source: source, expiresAt: expiresAt, isCurrent: isCurrent,
                                       onClose: { presented = false })
                }
            }
        }
    }
}

@MainActor
struct LivePublicPostCover: View {
    let post: LivePublicDiscoveryPost
    let ownerSubject: String
    let sessionGeneration: Int
    @State private var image: UIImage?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.appLanguageSettings) private var language

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else {
                Image(systemName: "photo").font(.title2).foregroundStyle(DateTheme.blue)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(DateTheme.soft)
            }
        }
        .accessibilityLabel(language.localized(
            english: "Original post preview",
            traditionalChinese: "原始貼文預覽",
            simplifiedChinese: "原帖预览",
            japanese: "元投稿のプレビュー",
            korean: "원본 게시물 미리보기"
        ))
        .task(id: "\(post.id):\(post.cover?.url ?? ""):\(scenePhase == .active)") {
            image = nil
            guard scenePhase == .active, currentSession, let cover = post.cover,
                  let url = cover.previewURL(at: Date(), platform: post.platform),
                  let expires = Self.date(cover.expiresAt), expires > Date() else { return }
            do {
                let thumbnail = try await Self.thumbnail(url)
                guard !Task.isCancelled, scenePhase == .active, currentSession, expires > Date() else { return }
                image = thumbnail
            } catch { image = nil }
        }
        .onDisappear { image = nil }
    }
    /// Caller validates the platform URL, account context, and permission
    /// deadline and drops the decoded thumbnail at the end of its selection.
    static func thumbnail(_ url: URL) async throws -> UIImage {
        let data = try await PublicPostImageRead.data(url)
        guard !Task.isCancelled, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 800,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { throw URLError(.cannotDecodeContentData) }
        return UIImage(cgImage: thumbnail)
    }
    private var currentSession: Bool {
        let auth = PrivyAuthService.shared
        guard case .authenticated(let owner) = auth.authState else { return false }
        return owner == ownerSubject && auth.sessionGeneration == sessionGeneration
    }
    static func date(_ value: String) -> Date? {
        let parser = ISO8601DateFormatter(); parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
}

private final class PublicPostImageRead: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    nonisolated static func data(_ url: URL) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil; configuration.httpCookieStorage = nil; configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 8; configuration.timeoutIntervalForResource = 12
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url); request.httpShouldHandleCookies = false
        let (bytes, response) = try await session.bytes(for: request, delegate: PublicPostImageRead())
        let maximum = 2 * 1_024 * 1_024
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true,
              response.expectedContentLength <= maximum else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < maximum else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
#endif
