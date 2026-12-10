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
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.saveError)
                        .padding(.top, 1)
                    Text(copy("Public posts aren’t available right now. Your saved places are in Saved.",
                              "公開貼文暫時無法載入。你的收藏仍可在「收藏」查看。",
                              "公开帖子暂时无法加载。你的收藏仍可在“收藏”中查看。",
                              "公開投稿を今読み込めません。保存済みの場所は「保存済み」で確認できます。",
                              "지금은 공개 게시물을 불러올 수 없어요. 저장한 장소는 ‘저장됨’에서 확인할 수 있어요."))
                        .font(.caption).foregroundStyle(EditsPalette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    SaveHaptics.tap()
                    onRetry()
                } label: {
                    Text(copy("Try again", "重新載入", "重新加载", "もう一度試す", "다시 시도"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(EditsPalette.ink, in: Capsule())
                }
                .savvyPressFeedback(prominent: true)
            } else if let page = model.page {
                let postCount = Set(page.posts.map(\.id)).count
                let venueCount = page.venues.count
                if postCount == 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(copy("No posts in this area yet", "這個範圍還沒有已收錄的貼文", "此范围内还没有收录的帖子", "このエリアにはまだ投稿がありません", "이 지역에 등록된 게시물이 아직 없어요"),
                              systemImage: "sparkle.magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EditsPalette.ink)
                        Text(copy("Pan or zoom to another neighborhood to explore public picks.",
                                  "移動或縮放地圖到其他區域，探索更多公開分享。",
                                  "移动或缩放地图到其他区域，探索更多公开分享。",
                                  "別のエリアへ移動またはズームして公開投稿を探してみてください。",
                                  "다른 지역으로 이동하거나 확대해 공개 추천을 둘러보세요."))
                            .font(.caption)
                            .foregroundStyle(EditsPalette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))
                } else {
                    Text(copy("\(postCount) \(postCount == 1 ? "post" : "posts") · \(venueCount) \(venueCount == 1 ? "place" : "places")",
                              "\(postCount) 篇貼文 · \(venueCount) 個地點",
                              "\(postCount) 篇帖子 · \(venueCount) 个地点",
                              "投稿 \(postCount) 件・場所 \(venueCount) 件",
                              "게시물 \(postCount)건 · 장소 \(venueCount)곳"))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(EditsPalette.muted)
                }
                let connected = page.coverage.filter { $0.status == "connected" }.map { Self.platformName($0.platform, language: language.language) }
                Text(connected.isEmpty ? copy("No platforms connected", "尚未接通平台", "尚未接入平台", "連携中のプラットフォームなし", "연결된 플랫폼 없음")
                     : copy("Indexed sources: ", "已收錄來源：", "已收录来源：", "収録ソース：", "수록 출처: ") + connected.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(EditsPalette.muted)
                if page.nextCursor != nil {
                    Button {
                        SaveHaptics.tap()
                        onMore()
                    } label: {
                        Text(copy("Show more posts", "顯示更多貼文", "显示更多帖子", "さらに投稿を見る", "게시물 더 보기"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EditsPalette.ink)
                            .frame(minHeight: 44)
                    }
                    .savvyPressFeedback()
                    .disabled(model.isLoadingMore)
                }
            } else {
                Text(copy("Finding public posts in this area…", "正在找這個範圍的公開貼文…", "正在查找此范围的公开帖子…", "このエリアの公開投稿を探しています…", "이 지역의 공개 게시물을 찾는 중…"))
                    .font(.caption).foregroundStyle(EditsPalette.muted)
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
                                .frame(height: 190).clipped().clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            if case .bundled(let photo) = LiveBusinessPhotoSource.resolve(pin.place), let source = photo.original {
                                Link(photo.credit, destination: source).font(.caption).foregroundStyle(EditsPalette.muted)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Label(copy("Public posts", "公開貼文", "公开帖子", "公開投稿", "공개 게시물"), systemImage: "globe.asia.australia")
                            .font(.caption.weight(.semibold)).foregroundStyle(EditsPalette.muted)
                        Text(venue.place.name).font(.title2.weight(.bold))
                        Text(venue.place.address).font(.subheadline).foregroundStyle(EditsPalette.muted)
                        let now = Date()
                        if let discoveryExpiresAt, discoveryExpiresAt > now,
                           let count = venue.recentTopicAccountCount(at: now) {
                            Label(copy("\(count) \(count == 1 ? "account" : "accounts") posted about this place in the past 30 days",
                                       "近 30 天有 \(count) 個帳號提到這裡",
                                       "近 30 天有 \(count) 个账号提到这里",
                                       "過去 30 日間に \(count) 件のアカウントがこの場所を投稿",
                                       "최근 30일간 \(count)개 계정이 이 장소를 언급했어요"),
                                  systemImage: "flame.fill")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(EditsPalette.ink)
                                .accessibilityIdentifier("live.discovery.recentTopic")
                        }
                        Text(copy("Check the place before saving. Posts are their authors’ views.",
                                  "收藏前請確認地點；貼文內容代表原作者的分享。",
                                  "收藏前请确认地点；帖子内容仅代表原作者观点。",
                                  "保存前に場所をご確認ください。投稿内容は各投稿者の見解です。",
                                  "저장 전에 장소를 확인하세요. 게시물 내용은 작성자의 의견입니다."))
                            .font(.caption).foregroundStyle(EditsPalette.muted)
                    }
                    HStack(spacing: 12) {
                        Button {
                            SaveHaptics.tap()
                            onSave()
                        } label: {
                            Label(alreadySaved
                                  ? copy("Saved", "已收藏", "已收藏", "保存済み", "저장됨")
                                  : copy("Confirm & save", "確認地點並收藏", "确认地点并收藏", "確認して保存", "확인 후 저장"),
                                  systemImage: alreadySaved ? "bookmark.fill" : "bookmark")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                                .foregroundStyle(alreadySaved ? EditsPalette.ink : Color.white)
                                .background(alreadySaved ? EditsPalette.card : EditsPalette.ink, in: Capsule())
                        }
                        .savvyPressFeedback(prominent: !alreadySaved)
                        .disabled(alreadySaved || isSaving)
                        Button {
                            SaveHaptics.tap()
                            onDirections()
                        } label: {
                            Image(systemName: "arrow.turn.up.right")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(EditsPalette.ink)
                                .frame(width: 48, height: 48)
                                .background(EditsPalette.card, in: Circle())
                        }
                        .savvyPressFeedback()
                        .accessibilityLabel(copy("Walking directions", "步行導航", "步行导航", "徒歩ルート", "도보 길찾기"))
                    }
                    if onGuideDestination != nil, discoveryExpiresAt != nil {
                        Button {
                            SaveHaptics.tap()
                            guidePresented = true
                        } label: {
                            Label(copy("Plan with friends", "和朋友一起安排", "和朋友一起安排", "友だちと計画する", "친구와 함께 계획하기"), systemImage: "person.2")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(EditsPalette.ink)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(EditsPalette.card, in: Capsule())
                        }
                        .savvyPressFeedback()
                        .disabled(isSaving)
                        .accessibilityIdentifier("live.discovery.guide")
                    }
                    if isSaving { ProgressView(copy("Saving…", "正在收藏…", "正在收藏…", "保存中…", "저장 중…")) }
                    if let saveError {
                        Label(saveError, systemImage: "exclamationmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.saveError)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if availablePlatforms.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                platformFilterChip(title: copy("All (\(venue.posts.count))", "全部 (\(venue.posts.count))", "全部 (\(venue.posts.count))", "すべて (\(venue.posts.count))", "전체 (\(venue.posts.count))"),
                                                   symbol: activePlatformFilter == nil ? "globe.asia.australia.fill" : "globe.asia.australia",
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
                                    .frame(height: 190).clipped().clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Label(LivePublicDiscoverySummary.platformName(post.platform, language: language.language),
                                          systemImage: LiveExploreSourceFilter.symbol(for: post.platform))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(EditsPalette.ink)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(EditsPalette.canvas, in: Capsule())
                                        .overlay(Capsule().stroke(EditsPalette.hairline, lineWidth: 0.5))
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
                            .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))
                    }
                    if activePlatformFilter == nil, venue.posts.count > LivePublicDiscoveryVenue.highlightLimit {
                        Button(showAllPosts
                               ? copy("Show highlights", "只看精選", "仅看精选", "ハイライトのみ表示", "주요 게시물만 보기")
                               : copy("Show all \(venue.posts.count) posts", "查看全部 \(venue.posts.count) 篇貼文", "查看全部 \(venue.posts.count) 篇帖子", "全 \(venue.posts.count) 件の投稿を見る", "게시물 \(venue.posts.count)건 모두 보기")) {
                            SaveHaptics.tap()
                            showAllPosts.toggle()
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .tint(EditsPalette.ink)
                        .accessibilityIdentifier("live.discovery.allPosts")
                    }
                }.padding(20)
            }.background(EditsPalette.canvas).foregroundStyle(EditsPalette.ink)
                .navigationTitle(copy("\(venue.posts.count) \(venue.posts.count == 1 ? "post" : "posts")", "\(venue.posts.count) 篇貼文", "\(venue.posts.count) 篇帖子", "投稿 \(venue.posts.count) 件", "게시물 \(venue.posts.count)건"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarBackground(EditsPalette.canvas, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(copy("Close", "關閉", "关闭", "閉じる", "닫기"), action: onClose)
                            .accessibilityIdentifier("live.discovery.detail.close")
                    }
                }
        }
        .preferredColorScheme(.light)
        .tint(EditsPalette.ink)
        .accessibilityElement(children: .contain)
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
                        .presentationDetents([.large]).presentationBackground(EditsPalette.canvas)
                }
            }
    }

    private func platformFilterChip(title: String, symbol: String, selected: Bool,
                                    action: @escaping () -> Void) -> some View {
        Button {
            SaveHaptics.select()
            action()
        } label: {
            Label(title, systemImage: symbol)
                .font(.caption.weight(selected ? .bold : .medium))
                .monospacedDigit()
                .padding(.horizontal, 12).frame(minHeight: 34)
                .foregroundStyle(selected ? Color.white : EditsPalette.ink)
                .background(selected ? EditsPalette.ink : EditsPalette.card, in: Capsule())
                .overlay(Capsule().stroke(selected ? EditsPalette.ink : EditsPalette.hairline, lineWidth: 0.75))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .savvyPressFeedback(prominent: selected)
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
        }.font(.caption2).foregroundStyle(EditsPalette.muted)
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
            .tint(EditsPalette.ink)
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
                Image(systemName: "photo").font(.title2).foregroundStyle(EditsPalette.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(EditsPalette.card)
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
