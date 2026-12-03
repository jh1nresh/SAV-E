#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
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
                Label(copy("Explore posts", "探索公開貼文"), systemImage: "sparkle.magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if model.isLoading || model.isLoadingMore { ProgressView() }
            }
            if model.unavailable {
                Text(copy("Public posts aren’t available right now. Your saved places are in Mine.",
                          "公開貼文暫時無法載入。你的收藏仍可在「我的」查看。"))
                    .font(.caption).foregroundStyle(DateTheme.muted)
                Button(copy("Try again", "重新載入"), action: onRetry).frame(minHeight: 44)
            } else if let page = model.page {
                let postCount = Set(page.posts.map(\.id)).count
                Text(postCount == 0
                     ? copy("No indexed posts in this area. Try another area.", "這個範圍還沒有已收錄的貼文，試試其他區域。")
                     : copy("\(postCount) posts · \(page.venues.count) places", "\(postCount) 篇貼文 · \(page.venues.count) 個地點"))
                    .font(.caption).foregroundStyle(DateTheme.muted)
                let connected = page.coverage.filter { $0.status == "connected" }.map { Self.platformName($0.platform) }
                Text(connected.isEmpty ? copy("No platforms connected", "尚未接通平台")
                     : copy("Indexed sources: ", "已收錄來源：") + connected.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(DateTheme.muted)
                if page.nextCursor != nil {
                    Button(copy("Show more posts", "顯示更多貼文"), action: onMore)
                        .disabled(model.isLoadingMore).frame(minHeight: 44)
                }
            } else {
                Text(copy("Finding public posts in this area…", "正在找這個範圍的公開貼文…"))
                    .font(.caption).foregroundStyle(DateTheme.muted)
            }
        }.accessibilityIdentifier("live.discovery.summary")
    }

    static func platformName(_ platform: String) -> String {
        switch platform.lowercased() {
        case "instagram": "Instagram"
        case "threads": "Threads"
        case "xiaohongshu": "小紅書"
        case "youtube": "YouTube"
        case "tiktok": "TikTok"
        case "douyin": "抖音"
        case "x", "twitter": "X"
        default: platform
        }
    }
    private func copy(_ english: String, _ chinese: String) -> String { language.localized(english: english, traditionalChinese: chinese) }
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
    @ObservedObject private var consensusStore = CanonicalSocialConsensusStore.shared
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
                        Label(copy("Public posts", "公開貼文"), systemImage: "globe.asia.australia")
                            .font(.caption.weight(.semibold)).foregroundStyle(DateTheme.blue)
                        Text(venue.place.name).font(.title2.weight(.bold))
                        Text(venue.place.address).font(.subheadline).foregroundStyle(DateTheme.muted)
                        let now = Date()
                        if let discoveryExpiresAt, discoveryExpiresAt > now,
                           let count = venue.recentTopicAccountCount(at: now) {
                            Label(copy("\(count) accounts posted about this place in the past 30 days",
                                       "近 30 天有 \(count) 個帳號提到這裡"),
                                  systemImage: "flame.fill")
                                .font(.caption.weight(.semibold)).foregroundStyle(DateTheme.ink)
                                .accessibilityIdentifier("live.discovery.recentTopic")
                        }
                        Text(copy("Check the place before saving. Posts are their authors’ views.",
                                  "收藏前請確認地點；貼文內容代表原作者的分享。"))
                            .font(.caption).foregroundStyle(DateTheme.muted)
                    }
                    HStack(spacing: 12) {
                        Button(action: onSave) {
                            Label(alreadySaved ? copy("Saved", "已收藏") : copy("Confirm & save", "確認地點並收藏"),
                                  systemImage: alreadySaved ? "bookmark.fill" : "bookmark")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                        }.buttonStyle(.plain).foregroundStyle(DateTheme.actionInk)
                            .background(DateTheme.action, in: Capsule()).disabled(alreadySaved || isSaving)
                        Button(action: onDirections) {
                            Image(systemName: "arrow.turn.up.right").frame(width: 48, height: 48)
                        }.buttonStyle(.plain).background(DateTheme.soft, in: Circle())
                            .accessibilityLabel(copy("Walking directions", "步行導航"))
                    }
                    if onGuideDestination != nil, discoveryExpiresAt != nil {
                        Button { guidePresented = true } label: {
                            Label(copy("Plan with friends", "和朋友一起安排"), systemImage: "person.2")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                        }.buttonStyle(.plain).background(DateTheme.soft, in: Capsule())
                            .disabled(isSaving).accessibilityIdentifier("live.discovery.guide")
                    }
                    if isSaving { ProgressView(copy("Saving…", "正在收藏…")) }
                    if let saveError { Text(saveError).font(.caption).foregroundStyle(DateTheme.ink) }
                    if let resolvedConsensus = consensusStore.resolve(
                        name: venue.place.name,
                        address: venue.place.address,
                        latitude: venue.place.latitude,
                        longitude: venue.place.longitude,
                        googlePlaceId: venue.place.provider == "google_places" ? venue.place.providerPlaceID : nil
                    ) {
                        UnbiasedConsensusSection(resolved: resolvedConsensus, style: .liveCard)
                    }
                    if availablePlatforms.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                platformFilterChip(title: copy("All (\(venue.posts.count))", "全部 (\(venue.posts.count))"),
                                                   symbol: "globe.asia.australia",
                                                   selected: activePlatformFilter == nil) {
                                    activePlatformFilter = nil
                                }
                                ForEach(availablePlatforms, id: \.self) { platform in
                                    let count = venue.posts.filter { $0.platform.lowercased() == platform }.count
                                    platformFilterChip(
                                        title: "\(LivePublicDiscoverySummary.platformName(platform)) (\(count))",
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
                                    Label(LivePublicDiscoverySummary.platformName(post.platform),
                                          systemImage: LiveExploreSourceFilter.symbol(for: post.platform))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(DateTheme.blue)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(DateTheme.soft, in: Capsule())
                                    Text(post.authorName ?? post.authorHandle ?? copy("Author unavailable", "作者資料暫缺"))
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
                        Button(showAllPosts ? copy("Show highlights", "只看精選")
                               : copy("Show all \(venue.posts.count) posts", "查看全部 \(venue.posts.count) 篇貼文")) {
                            showAllPosts.toggle()
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .tint(DateTheme.blue)
                        .accessibilityIdentifier("live.discovery.allPosts")
                    }
                }.padding(20)
            }.background(Color.clear).foregroundStyle(DateTheme.ink)
                .navigationTitle(copy("\(venue.posts.count) posts", "\(venue.posts.count) 篇貼文"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(copy("Close", "關閉"), action: onClose)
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

    private func copy(_ english: String, _ chinese: String) -> String { language.localized(english: english, traditionalChinese: chinese) }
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
                let platform = LivePublicDiscoverySummary.platformName(post.platform)
                Label(language.localized(english: "Read on \(platform)", traditionalChinese: "在 \(platform) 查看原文"),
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
struct LiveSavedVenuePostsEntry: View {
    let place: Place
    let ownerSubject: String
    let sessionGeneration: Int
    @ObservedObject private var auth = PrivyAuthService.shared

    var body: some View {
        let originals = LiveReviewedOriginals.matching(place)
        if !originals.isEmpty {
            if case .authenticated(let owner) = auth.authState,
               owner == ownerSubject, auth.sessionGeneration == sessionGeneration {
                LiveReviewedOriginalLinks(originals: originals)
            }
#if targetEnvironment(simulator)
            if LivePlanningReviewFixture.reviewedVenuePostsAreCurrent,
               ProcessInfo.processInfo.environment["SAVE_UI_TEST_PUBLIC_PREVIEW"] == "1",
               place.id == LivePlanningReviewFixture.reviewedVenue.id,
               ownerSubject == LivePlanningReviewFixture.shared.ownerSubject,
               sessionGeneration == LivePlanningReviewFixture.shared.sessionGeneration {
                LiveReviewedOriginalLinks(originals: originals)
            }
#endif
        } else if let key = LivePublicDiscoveryVenueKey(savedPlace: place) {
            if case .authenticated(let owner) = auth.authState,
               owner == ownerSubject, auth.currentUserId == ownerSubject,
               auth.sessionGeneration == sessionGeneration {
                LiveSavedVenuePosts(venue: key, owner: ownerSubject, generation: sessionGeneration)
                    .id("\(ownerSubject):\(sessionGeneration):\(key.provider):\(key.id)")
            }
#if targetEnvironment(simulator)
            if LivePlanningReviewFixture.reviewedVenuePostsAreCurrent,
               place.id == LivePlanningReviewFixture.reviewedVenue.id,
               ownerSubject == LivePlanningReviewFixture.shared.ownerSubject,
               sessionGeneration == LivePlanningReviewFixture.shared.sessionGeneration {
                LiveSavedVenuePosts(venue: key, fixture: LivePlanningReviewFixture.shared)
            }
#endif
        }
    }
}

/// Original-link references remain separate from the expiring discovery feed.
/// No cached post body, likes or old image URL is restored by this section.
struct LiveReviewedOriginalLinks: View {
    let originals: [LiveReviewedOriginal]
    @State private var expanded = false
    @Environment(\.appLanguageSettings) private var language
    private func copy(_ en: String, _ zh: String) -> String { language.localized(english: en, traditionalChinese: zh) }
    var body: some View {
        TimelineView(.explicit(LiveReviewedOriginals.visibilityDates(originals))) { context in
            links(originals.filter { $0.isVisible(at: context.date) })
        }
    }
    @ViewBuilder private func links(_ visible: [LiveReviewedOriginal]) -> some View {
        let primary = ["instagram", "threads"].compactMap { platform in visible.first { $0.source.platform.rawValue == platform } }
        if !visible.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(copy("Original links", "原文連結")).font(.subheadline.weight(.semibold))
                ForEach(expanded ? visible : primary) { original in
                    Link(destination: original.source.originalURL) {
                        Label(copy("Open original in \(original.source.platform.displayName)",
                                   "在 \(original.source.platform.displayName) 開啟原文"), systemImage: "arrow.up.right.square")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.horizontal, 12)
                            .background(DateTheme.soft, in: RoundedRectangle(cornerRadius: 14))
                    }.accessibilityIdentifier("live.reviewed.original." + original.id)
                }
                if visible.count > primary.count {
                    Button(copy(expanded ? "Fewer mentions" : "Other mentions (\(visible.count - primary.count))",
                                expanded ? "收起其他提及" : "其他提及（\(visible.count - primary.count)）")) { expanded.toggle() }
                        .frame(minHeight: 44)
                }
                Text(copy("Previously matched to this branch. Originals may change.", "先前已核對此分店；原文可能更新。"))
                    .font(.caption2).foregroundStyle(DateTheme.muted)
            }.tint(DateTheme.blue)
                .accessibilityElement(children: .contain)
                .onChange(of: originals.map(\.id)) { _, _ in expanded = false }
        }
    }
}

/// Saved opens a scoped read for the provider ID only. An indexed post remains
/// separate from the original URL, note and visit status stored by the owner.
@MainActor
struct LiveSavedVenuePosts: View {
    let venue: LivePublicDiscoveryVenueKey
    let isCurrent: @MainActor () -> Bool
    @StateObject private var discovery: LivePublicDiscoveryModel
    @State private var refresh = 0
    @State private var showAll = false
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.scenePhase) private var scenePhase

    init(venue: LivePublicDiscoveryVenueKey, owner: String, generation: Int) {
        self.venue = venue
        self.isCurrent = {
            let auth = PrivyAuthService.shared
            guard case .authenticated(let active) = auth.authState else { return false }
            return active == owner && auth.currentUserId == owner && auth.sessionGeneration == generation
        }
        _discovery = StateObject(wrappedValue: LivePublicDiscoveryModel(ownerSubject: owner, sessionGeneration: generation))
    }

#if targetEnvironment(simulator)
    init(venue: LivePublicDiscoveryVenueKey, fixture: LivePlanningReviewFixture) {
        self.venue = venue
        self.isCurrent = { fixture.isCurrent && LivePlanningReviewFixture.reviewedVenuePostsAreCurrent }
        _discovery = StateObject(wrappedValue: fixture.makeVenueDiscovery())
    }
#endif

    private var viewport: LivePublicDiscoveryViewport? {
        try? LivePublicDiscoveryViewport(west: -180, south: -90, east: 180, north: 90)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let page = discovery.page, let matched = page.venues.first, isCurrent() {
                VStack(alignment: .leading, spacing: 8) {
                    Text(copy("Public posts", "公開貼文")).font(.headline)
                        .accessibilityIdentifier("live.saved.venuePosts")
                    ForEach(showAll ? matched.postsByHighlight : matched.highlightedPosts) { post in
                        VStack(alignment: .leading, spacing: 4) {
                            let attribution = [LivePublicDiscoverySummary.platformName(post.platform),
                                               post.authorName ?? post.authorHandle].compactMap { $0 }.joined(separator: " · ")
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(attribution).font(.caption).foregroundStyle(DateTheme.muted)
                                Spacer(minLength: 0)
                                LivePublicPostDateLabel(post: post)
                            }
                            if !post.title.isEmpty { Text(post.title).font(.subheadline) }
                            LiveVenueOriginalButton(post: post, expiresAt: page.expiresAt,
                                isCurrent: { canRead(post, revision: page.indexRevision) })
                        }
                    }
                    if page.nextCursor != nil {
                        Button(copy("Show more posts", "顯示更多貼文")) {
                            showAll = true
                            Task { await discovery.loadMore() }
                        }.disabled(discovery.isLoadingMore).frame(minHeight: 44)
                    } else if matched.posts.count > LivePublicDiscoveryVenue.highlightLimit {
                        Button(showAll ? copy("Show highlights", "只看精選") : copy("Show all", "查看全部")) {
                            showAll.toggle()
                        }.frame(minHeight: 44)
                    }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(DateTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            } else if discovery.unavailable, isCurrent() {
                VStack(alignment: .leading, spacing: 4) {
                    Text(copy("Sources could not be refreshed", "暫時無法更新來源"))
                        .font(.subheadline.weight(.semibold))
                    Text(copy("Try again to load current Instagram and Threads links.", "重試以取得目前可用的 Instagram 與 Threads 原文連結。"))
                        .font(.caption).foregroundStyle(DateTheme.muted)
                    Button(copy("Retry public posts", "重新載入公開貼文")) { refresh &+= 1 }
                        .font(.subheadline).frame(minHeight: 44)
                        .accessibilityIdentifier("live.saved.venuePosts.retry")
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task(id: refresh) {
            guard let viewport, isCurrent() else { return }
            await discovery.refresh(viewport, venue: venue)
        }
        .onDisappear { discovery.clear() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh &+= 1 }
            else { discovery.clear() }
        }
    }

    private func canRead(_ post: LivePublicDiscoveryPost, revision: String) -> Bool {
        guard isCurrent(), scenePhase == .active, let page = discovery.page,
              Date() < page.expiresAt, page.indexRevision == revision else { return false }
        return page.posts.contains(post)
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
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
        .accessibilityLabel(language.localized(english: "Original post preview", traditionalChinese: "原始貼文預覽"))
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
