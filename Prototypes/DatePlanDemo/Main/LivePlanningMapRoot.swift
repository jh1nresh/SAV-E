#if SAVVY_MAIN_APP
import SwiftUI
import MapKit
import UIKit

/// Runtime boundaries can be replaced by isolated simulator fixtures without
/// changing authentication or reimplementing the root's presentation flow.
@MainActor
struct LivePlanningDependencies {
    let outing: LiveOutingModel
    let plan: LiveRoutePlan
    let discovery: LivePublicDiscoveryModel
    let sessionIsCurrent: @MainActor () -> Bool
    var mapSearch: LiveMapSearchModel? = nil
    var consensusStore: CanonicalSocialConsensusStore? = nil
}

enum LiveJourneySubmode: String, Equatable, CaseIterable {
    case mosey
    case trips
}

/// A child of the existing verified account root. The parent owns loading and persistence.
@MainActor
struct LivePlanningMapRoot: View {
    @ObservedObject var mapVM: MapViewModel
    @ObservedObject private var authService = PrivyAuthService.shared
    let ownerSubject: String
    let sessionGeneration: Int
    let onOpenAccount: () -> Void
    let onSignOut: (() -> Void)?
    let onCapture: () -> Void
    let onCaptureLink: ((String) -> Void)?
    private let usesCustomDependencies: Bool
    private let usesCanonicalConsensusDiscovery: Bool
    private let currentSession: @MainActor () -> Bool
    @StateObject private var outing: LiveOutingModel
    @StateObject private var plan: LiveRoutePlan
    @StateObject private var discovery: LivePublicDiscoveryModel
    @ObservedObject private var consensusStore: CanonicalSocialConsensusStore
    @State private var destination = DemoDestination.saved
    @State private var previousRootDestination = DemoDestination.saved
    @State private var savedCategory: PlaceCategory? = nil
    @State private var cityFilter: LiveCityFilter = .all
    @State private var statusFilter: PlaceStatus? = nil
    @State private var exploreState = LiveExploreSourceState()
    @State private var savedQuery = ""
    @State private var savedSearchVisible = false
    @State private var moseyQuery = ""
    @State private var moseySearchVisible = false
    @State private var tripsQuery = ""
    @State private var tripsSearchVisible = false
    @State private var moseySegment: LiveMemorySegment = .timeline
    @State private var moseySelectedBadgeID: String? = nil
    @State private var bottomDockMode: LiveDockExpandMode = .collapsed
    @State private var journeySubmode: LiveJourneySubmode = .mosey
    @Namespace private var journeySubmodeNS
    @State private var settingsEarExpanded = false
    @State private var unifiedSearchQuery = ""
    @State private var unifiedAIState: LiveUnifiedSearchAIState = .idle
    @State private var unifiedChatTurns: [LiveUnifiedSearchChatTurn] = []
    @State private var unifiedChatCityContext: LiveCityFilter = .all
    @State private var savedChatThreads: [SavvyAIChatThreadRecord] = []
    @State private var activeUnifiedChatThreadID: UUID? = nil
    @State private var isShowingChatHistoryList = false
    @State private var isUnifiedAIChatExpanded = false
    @State private var isUnifiedAISheetPresented = false
    @State private var pendingUnifiedPlace: Place? = nil
    @State private var pendingUnifiedCaptureURL: String? = nil
    @State private var pendingUnifiedCityPlanner: LiveCityFilter? = nil
    @State private var pendingUnifiedPaywallLimit: Int? = nil
    @State private var unifiedAITask: Task<Void, Never>? = nil
    @State private var dockRecentlySavedCelebration = false
    @State private var dockCelebrationTask: Task<Void, Never>? = nil
    @FocusState private var unifiedSearchFocused: Bool
    @Namespace private var tabIndicatorNS
    @State private var moseyShowCheckInSheet = false
    @State private var moseyQuickCheckingInPlaceID: UUID? = nil
    @State private var moseyQuickCheckInError: String? = nil
    @State private var moseyVisitDatesVersion = 0
    @State private var tripsAICity: LiveCityFilter? = nil
    @State private var tripsAIDays: Int = 2
    @State private var tripsAIPacing: LiveTripAIPacing = .foodie
    @State private var tripsLaunchPlan: LiveTripDayPlanLaunch? = nil
    @AccessibilityFocusState private var focusedDestination: DemoDestination?
    @State private var hasOpenedMap = false
    @State private var appliedWeatherArea: PocketCityForecast.Area?
    @State private var mapForecast: PocketCityForecast.Result?
    @State private var reviewInboxPresented = false
    @State private var starterBundlePresented = false
    @State private var pendingReviewCandidateID: UUID?
    @State private var pendingOpenCaptureFromInbox = false
    @State private var assistantPresented = false
    @State private var pendingAssistantPlaceID: UUID?
    @State private var pendingOpenCaptureFromAssistant = false
    @State private var pendingCaptureLinkFromAssistant: String?
    @State private var discoveryReload = 0
    @State private var camera = MapCameraPosition.region(MKCoordinateRegion(
        center: .init(latitude: 25.04, longitude: 121.54), span: .init(latitudeDelta: 0.07, longitudeDelta: 0.07)))
    @State private var searchRegion = MKCoordinateRegion(center: .init(latitude: 25.04, longitude: 121.54),
                                                       span: .init(latitudeDelta: 0.07, longitudeDelta: 0.07))
    @State private var friendsVisitedOnly = false
    @State private var showsHeatZones = true
    @State private var searchPresented = false
    @StateObject private var mapSearch = LiveMapSearchModel()
    @State private var searchDetent: PresentationDetent = .medium
    @State private var pendingSearchSelection: LiveMapPlace?
    @State private var selected: LiveMapPlace?
    @State private var showSignOutConfirmation = false
    @State private var pendingGuideDestination: LivePublicGuideDestination?
    @State private var guideListToOpen: UUID?
    @State private var savingPinID: String?
    @State private var saveError: String?
    @State private var saveOperation: Task<Void, Never>?
    @State private var isImportingStarterPack = false
    @State private var starterPackTask: Task<Void, Never>?
    @State private var searchPin: LiveMapPlace?
    @State private var selectedStops: [String] = []
    @State private var stopSelectionListID: UUID?
    @State private var isMounted = false
    @State private var planOperation: Task<Void, Never>?
    @State private var lifecycleRevision: UInt64 = 0
    @State private var guideAccess = LiveGuideAccess()
    @State private var teamPresented = false
    @State private var showProPaywall = false
    @State private var paywallTrigger: SavvyPaywallTrigger = .passport
    @State private var pendingProPaywallTrigger: SavvyPaywallTrigger? = nil
    @State private var newListTitle = ""
    @State private var joinCode = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.scenePhase) private var scenePhase

    init(mapVM: MapViewModel, ownerSubject: String, sessionGeneration: Int,
         onOpenAccount: @escaping () -> Void,
         onSignOut: (() -> Void)? = nil,
         onCapture: @escaping () -> Void,
         onCaptureLink: ((String) -> Void)? = nil,
         dependencies: LivePlanningDependencies? = nil) {
        self.mapVM = mapVM; self.ownerSubject = ownerSubject; self.sessionGeneration = sessionGeneration
        self.onOpenAccount = onOpenAccount; self.onSignOut = onSignOut
        self.onCapture = onCapture; self.onCaptureLink = onCaptureLink
        self.usesCustomDependencies = (dependencies != nil)
        self.usesCanonicalConsensusDiscovery = (dependencies == nil || dependencies?.consensusStore != nil)
        _consensusStore = ObservedObject(wrappedValue: dependencies?.consensusStore ?? CanonicalSocialConsensusStore.shared)
        _mapSearch = StateObject(wrappedValue: dependencies?.mapSearch ?? LiveMapSearchModel())
        _outing = StateObject(wrappedValue: dependencies?.outing
            ?? LiveOutingModel(ownerSubject: ownerSubject, sessionGeneration: sessionGeneration))
        _plan = StateObject(wrappedValue: dependencies?.plan
            ?? LiveRoutePlan(ownerSubject: ownerSubject, sessionGeneration: sessionGeneration))
        _discovery = StateObject(wrappedValue: dependencies?.discovery
            ?? LivePublicDiscoveryModel(ownerSubject: ownerSubject, sessionGeneration: sessionGeneration))
        if let dependencies {
            currentSession = dependencies.sessionIsCurrent
        } else {
            currentSession = { @MainActor in
                let auth = PrivyAuthService.shared
                guard case .authenticated = auth.authState else { return false }
                return auth.currentUserId == ownerSubject && auth.sessionGeneration == sessionGeneration
            }
        }
    }

    private var saved: [LiveMapPlace] { mapVM.places.compactMap(LiveMapPlace.saved) }
    private var groupPlaces: [LiveMapPlace] {
        guard let id = outing.selectedListID else { return [] }
        return outing.items.compactMap { LiveMapPlace.shared($0, listID: id) }
    }
    private var friendEntries: [LiveFriendMapPlace] {
        LiveFriendMapPlace.projections(posts: outing.posts)
            .filter { outing.selectedListID != nil || !friendsVisitedOnly || $0.hasVisited }
    }
    private var friendPlaces: [LiveMapPlace] { LiveFriendMapPlace.groupedByVenue(friendEntries).compactMap { $0.first?.pin } }
    // Membership comes only from the active account. Use exact provider IDs to
    // carry its bookmark onto another representation of the same branch.
    private var savedVenueKeys: Set<LivePublicDiscoveryVenueKey> {
        Set(mapVM.places.compactMap { LivePublicDiscoveryVenueKey(savedPlace: $0) })
    }
    private var pendingReviewCandidates: [PlaceReviewCandidate] {
        LiveLibraryReviewProjection(candidates: mapVM.reviewCandidates, batchIDs: nil, query: "").eligible
    }
    private var pendingReviewCount: Int { pendingReviewCandidates.count }
    private var isActiveListIsolated: Bool {
        exploreState.isActiveListIsolated(hasSelectedList: outing.selectedListID != nil)
    }
    private var mergedDiscoveryPins: [LiveMapPlace] {
        var combined = discovery.page?.venues.compactMap(LiveMapPlace.discovery) ?? []
        guard usesCanonicalConsensusDiscovery,
              exploreState.wantsDiscovery(hasSelectedList: outing.selectedListID != nil),
              let viewport = discoveryViewport else {
            return combined
        }
        let isChinese = language.language == .traditionalChinese
        let canonicalHits = consensusStore.discoveryPlaces(
            in: (minLat: viewport.south, minLng: viewport.west, maxLat: viewport.north, maxLng: viewport.east),
            limit: 60
        )
        guard !canonicalHits.isEmpty else { return combined }

        var seenGoogleIDs = Set<String>()
        var seenCoordsByNameKey: [String: [(lat: Double, lng: Double)]] = [:]
        seenGoogleIDs.reserveCapacity(combined.count)
        seenCoordsByNameKey.reserveCapacity(combined.count)
        for pin in combined {
            if let gid = pin.place.googlePlaceId, !gid.isEmpty { seenGoogleIDs.insert(gid) }
            let key = CanonicalSocialConsensusStore.normalizedMatchKey(pin.place.name)
            if !key.isEmpty {
                seenCoordsByNameKey[key, default: []].append((pin.coordinate.latitude, pin.coordinate.longitude))
            }
        }

        for resolved in canonicalHits {
            if let gid = resolved.place.externalRefs.googlePlaceId, !gid.isEmpty, seenGoogleIDs.contains(gid) {
                continue
            }
            let key = CanonicalSocialConsensusStore.normalizedMatchKey(resolved.place.canonicalName)
            let lat = resolved.place.canonicalWgs84.lat
            let lng = resolved.place.canonicalWgs84.lng
            let duplicatesPublic = !key.isEmpty && (seenCoordsByNameKey[key]?.contains { entry in
                CanonicalSocialConsensusStore.metersDistance(lat1: entry.lat, lng1: entry.lng, lat2: lat, lng2: lng) < 120
            } ?? false)
            if duplicatesPublic { continue }
            if let pin = LiveMapPlace.canonicalDiscovery(resolved, chinese: isChinese) {
                combined.append(pin)
                if let gid = pin.place.googlePlaceId, !gid.isEmpty { seenGoogleIDs.insert(gid) }
                if !key.isEmpty {
                    seenCoordsByNameKey[key, default: []].append((lat, lng))
                }
            }
        }
        return combined
    }

    private var pins: [LiveMapPlace] {
        LiveMapPinScope.resolve(
            saved: saved,
            discovery: mergedDiscoveryPins,
            friendEntries: [],
            groupPlaces: [],
            savedPlaces: mapVM.places,
            searchPin: searchPin,
            savedOnly: exploreState.savedOnly,
            showsFriends: false,
            hasActiveCollaborativeList: false,
            broadenActiveList: false,
            city: cityFilter,
            category: savedCategory,
            status: statusFilter,
            sourceFilter: exploreState.sourceFilter
        )
    }
    private var sessionIsCurrent: Bool {
        currentSession()
    }
    private var shouldRefreshOuting: Bool {
        false
    }
    private var weatherArea: PocketCityForecast.Area? {
        guard isMounted, destination == .map, scenePhase == .active,
              searchRegion.span.latitudeDelta < 4, searchRegion.span.longitudeDelta < 4 else { return nil }
        return .init(latitude: searchRegion.center.latitude, longitude: searchRegion.center.longitude)
    }

    private func followWeather(in area: PocketCityForecast.Area?) async {
        if appliedWeatherArea != area {
            mapForecast = nil
            appliedWeatherArea = area
        }
        guard let area else { return }
        do {
            try await Task.sleep(for: .milliseconds(700))
            while !Task.isCancelled {
                let forecast = try await PocketCityForecast.shared.forecast(for: area)
                guard !Task.isCancelled, area == weatherArea else { return }
                let now = Date()
                mapForecast = forecast
                let nextHour = forecast.upcoming(at: now).first?.time ?? forecast.refreshAfter
                let nextUpdate = min(nextHour, forecast.refreshAfter)
                try await Task.sleep(for: .seconds(max(1, nextUpdate.timeIntervalSinceNow)))
            }
        } catch { /* Map moved or left the foreground. */ }
    }

    private var discoveryViewport: LivePublicDiscoveryViewport? {
        let span = searchRegion.span
        let center = searchRegion.center
        return LivePublicDiscoveryViewport.mapRegion(
            latitude: center.latitude,
            longitude: center.longitude,
            latitudeSpan: span.latitudeDelta,
            longitudeSpan: span.longitudeDelta
        )
    }
    private var discoveryQuery: String {
        guard isMounted, scenePhase == .active, destination == .map,
              exploreState.wantsDiscovery(hasSelectedList: outing.selectedListID != nil),
              let viewport = discoveryViewport else { return "inactive" }
        return "\(viewport.queryValue):\(discoveryReload)"
    }
    private var canShowPlan: Bool {
        isMounted && scenePhase == .active && exploreState.showsFriends && sessionIsCurrent && guideAccess.permits(plan: plan, outing: outing)
    }

    static func tabIndex(for tab: DemoDestination) -> Int {
        switch tab {
        case .saved: 0
        case .map: 1
        case .trips, .mosey: 2
        case .passport: 0
        }
    }

    private func tabIndex(_ tab: DemoDestination) -> Int {
        Self.tabIndex(for: tab)
    }

    private func pageOffset(for tab: DemoDestination, width: CGFloat) -> CGFloat {
        CGFloat(tabIndex(tab) - tabIndex(destination)) * width
    }

    private var isCanvasBlurred: Bool {
        !reduceMotion && bottomDockMode != .collapsed
    }

    private var isCanvasInteractive: Bool {
        bottomDockMode == .collapsed && !settingsEarExpanded
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                EditsPalette.canvas.ignoresSafeArea()

                // Tab 1: Saved (clean empty top-left, photo grid starts directly below top Safe Area)
                savedPage
                    .id([ownerSubject, String(sessionGeneration)])
                    .padding(.top, 8)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                    .background(EditsPalette.canvas.ignoresSafeArea())
                    .blur(radius: (isCanvasBlurred && destination == .saved) ? 3.0 : 0)
                    .offset(x: pageOffset(for: .saved, width: geometry.size.width))
                    .opacity(destination == .passport ? 0 : 1)
                    .allowsHitTesting(destination == .saved && isCanvasInteractive)
                    .accessibilityHidden(destination != .saved)

                // Tab 2: Map (full-bleed 2D canvas, zero top-left clutter)
                if hasOpenedMap || destination == .map {
                    mapPage(height: geometry.size.height)
                        .transition(reduceMotion ? .identity : .opacity)
                        .blur(radius: (isCanvasBlurred && destination == .map) ? 3.0 : 0)
                        .offset(x: pageOffset(for: .map, width: geometry.size.width))
                        .opacity(destination == .passport ? 0 : 1)
                        .allowsHitTesting(destination == .map && isCanvasInteractive)
                        .accessibilityHidden(destination != .map)
                }

                // Tab 3: Unified Journey & Memory Hub (zero header switch — controlled cleanly from bottom List Menu)
                unifiedJourneyPage(width: geometry.size.width, height: geometry.size.height)
                    .blur(radius: (isCanvasBlurred && (destination == .trips || destination == .mosey)) ? 3.0 : 0)
                    .offset(x: pageOffset(for: .trips, width: geometry.size.width))
                    .opacity(destination == .passport ? 0 : 1)
                    .allowsHitTesting((destination == .trips || destination == .mosey) && isCanvasInteractive)
                    .accessibilityHidden(destination != .trips && destination != .mosey)

                if destination == .passport {
                    passport
                        .padding(.horizontal, 16).padding(.top, 52)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(EditsPalette.canvas.ignoresSafeArea())
                    VStack(spacing: 0) {
                        rootHeader.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .padding(.horizontal, 16).padding(.vertical, 4)
                        Spacer(minLength: 0)
                    }
                } else {
                    // Subtle white top-fade for crisp top-left Ampersand clock legibility across all 3 clean tabs
                    VStack(spacing: 0) {
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.90), location: 0.0),
                                .init(color: Color.white.opacity(0.42), location: 0.58),
                                .init(color: Color.white.opacity(0.0), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 84)
                        .ignoresSafeArea(edges: .top)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        Spacer(minLength: 0)
                    }

                    // Ampersand-style live clock left of Dynamic Island + Map Weather tucked cleanly below it
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 0) {
                            LiveAmpersandStatusClock(
                                isShiftedLeft: settingsEarExpanded,
                                topSafeAreaInset: geometry.safeAreaInsets.top
                            )
                            Spacer(minLength: 0)
                        }
                        if destination == .map {
                            LiveMapWeatherCard(
                                area: weatherArea,
                                forecast: appliedWeatherArea == weatherArea ? mapForecast : nil
                            )
                            .id(weatherArea)
                            .padding(.leading, 16)
                            .padding(.top, max(18, geometry.safeAreaInsets.top - 28))
                        }
                        Spacer(minLength: 0)
                    }
                    .ignoresSafeArea(edges: .top)
                }

                if settingsEarExpanded {
                    Color.clear
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(LiveTopRightSettingsEar.transitionAnimation(expanding: false, reduceMotion: reduceMotion)) {
                                settingsEarExpanded = false
                            }
                        }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel(copy("Close settings", "關閉設定"))
                        .accessibilityIdentifier("live.settingsEar.backdrop")
                }

                if supportsExpandableBottomDock && bottomDockMode != .collapsed {
                    unifiedBottomGlassOverlay
                }

                // Ampersand-style Top-Right Black Corner Cutout flush to (top: 0, right: 0)
                if destination != .passport {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            LiveTopRightSettingsEar(
                                isExpanded: $settingsEarExpanded,
                                pendingReviewCount: pendingReviewCount,
                                topSafeAreaInset: geometry.safeAreaInsets.top,
                                expandedWidth: LiveTopRightSettingsEar.resolvedExpandedWidth(for: geometry.size.width),
                                onOpenAccount: { onOpenAccount() },
                                onOpenPaywall: {
                                    presentProPaywall(trigger: .passport)
                                },
                                onOpenReviewInbox: { reviewInboxPresented = true },
                                onSignOut: onSignOut != nil ? { showSignOutConfirmation = true } : nil,
                                onBeforeExpand: {
                                    showSignOutConfirmation = false
                                    dismissUnifiedSearchAndKeyboard()
                                }
                            )
                        }
                        Spacer(minLength: 0)
                    }
                    .ignoresSafeArea(edges: .top)
                }

                if showSignOutConfirmation {
                    SavvySignOutConfirmationOverlay(
                        onConfirm: {
                            showSignOutConfirmation = false
                            onSignOut?()
                        },
                        onCancel: {
                            showSignOutConfirmation = false
                        }
                    )
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .foregroundStyle(EditsPalette.ink)
        }
        .statusBarHidden(destination != .passport)
        .preferredColorScheme(.light)
        .environment(\.colorScheme, .light)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if destination != .passport {
                dock.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .simultaneousGesture(pageSwipe)
                    .padding(.horizontal, 16).padding(.vertical, 6)
            }
        }
        .onChange(of: mapVM.places.count) { oldCount, newCount in
            guard newCount > oldCount else { return }
            dockCelebrationTask?.cancel()
            dockRecentlySavedCelebration = true
            dockCelebrationTask = Task {
                try? await Task.sleep(for: .milliseconds(2400))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    dockRecentlySavedCelebration = false
                }
            }
        }
        .onChange(of: bottomDockMode) { _, mode in
            if mode == .primary {
                if LiveUnifiedSearchSheetRouter.shouldOpenDirectlyIntoChat(
                    existingTurnCount: unifiedChatTurns.count,
                    isThinking: unifiedAIState.isThinking
                ) {
                    isUnifiedAIChatExpanded = true
                    unifiedSearchFocused = false
                } else if !isUnifiedAIChatExpanded {
                    unifiedSearchFocused = true
                }
            } else {
                unifiedSearchFocused = false
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                cancelUnifiedAI()
                isUnifiedAIChatExpanded = false
            }
        }
        .onAppear {
            isMounted = true
            reloadSavedChatThreads()
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--preview-tab-saved") {
                destination = .saved
            } else if args.contains("--preview-tab-map") {
                destination = .map
                hasOpenedMap = true
            } else if args.contains("--uitest-live-review-rail") {
                destination = .trips
                journeySubmode = .mosey
            }

            if args.contains("--map-mode-personal") {
                exploreState.setSavedOnly(true)
            } else if args.contains("--map-mode-explore")
                        || args.contains("--uitest-reviewed-venue-posts") {
                exploreState.select(.all)
            }
        }
        .task {
            if ProcessInfo.processInfo.arguments.contains("--preview-account")
                || ProcessInfo.processInfo.arguments.contains("--preview-tab-passport") {
                await Task.yield()
                guard !Task.isCancelled, sessionIsCurrent else { return }
                onOpenAccount()
            }
        }
        .onChange(of: destination) { old, next in
            if next == .map { hasOpenedMap = true }
            if next == .passport, old != .passport { previousRootDestination = old }
            if next != .saved { savedSearchVisible = false }
            if next != .mosey && next != .trips {
                moseySearchVisible = false
                moseyQuery = ""
                tripsSearchVisible = false
                tripsQuery = ""
            }
            settingsEarExpanded = false
            showSignOutConfirmation = false
            unifiedSearchFocused = false
            cancelUnifiedAI()
            bottomDockMode.dismiss()
        }
        .onChange(of: exploreState.showsFriends) { _, enabled in
            if !enabled {
                lifecycleRevision &+= 1
                guideAccess.invalidate()
                planOperation?.cancel(); plan.cancel()
                if destination != .trips && !teamPresented { outing.deactivate() }
                if selected?.origin == .shared { selected = nil }
                selectedStops = []; stopSelectionListID = nil; guideListToOpen = nil
            }
        }
        .onChange(of: outing.selectedListID) { _, _ in
            exploreState.broadenActiveList = false
        }
        .onChange(of: exploreState.savedOnly) { _, enabled in
            if enabled { searchPin = nil }
        }
        .onChange(of: outing.snapshotRevision) { _, _ in
            reconcilePlan()
            if selected?.origin == .shared { selected = nil }
        }
        .onChange(of: outing.error) { _, value in
            if value != nil, shouldRefreshOuting, outing.selectedListID == nil { plan.cancel() }
        }
        .onChange(of: outing.posts) { _, _ in
            if selected?.origin == .shared { selected = nil }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { suspendPlanning() }
        }
        .onChange(of: ownerSubject) { _, _ in resetSessionScopedFilters() }
        .onChange(of: sessionGeneration) { _, _ in resetSessionScopedFilters() }
        .onChange(of: authService.currentUserId) { _, _ in handleChatHistoryAccountChange() }
        .onDisappear {
            clearMapSearch()
            reviewInboxPresented = false; pendingReviewCandidateID = nil; pendingOpenCaptureFromInbox = false
        starterPackTask?.cancel(); starterPackTask = nil; isImportingStarterPack = false
        starterBundlePresented = false
            assistantPresented = false; pendingAssistantPlaceID = nil; pendingOpenCaptureFromAssistant = false
            isMounted = false; suspendPlanning(); saveOperation?.cancel()
            starterPackTask?.cancel(); starterPackTask = nil; isImportingStarterPack = false
            cancelUnifiedAI()
        }
        .task(id: weatherArea) { await followWeather(in: weatherArea) }
        .task(id: discoveryQuery) {
            guard discoveryQuery != "inactive", let viewport = discoveryViewport, sessionIsCurrent else {
                discovery.clear(); return
            }
            async let publicTask: Void = discovery.refreshMap(viewport)
            async let canonicalTask: Void = {
                guard usesCanonicalConsensusDiscovery else { return }
                await consensusStore.refreshViewport(
                    minLat: viewport.south,
                    minLng: viewport.west,
                    maxLat: viewport.north,
                    maxLng: viewport.east
                )
            }()
            _ = await (publicTask, canonicalTask)
        }
        .onChange(of: discovery.page?.indexRevision) { _, _ in
            if selected?.origin == .publicPost, selected?.id.hasPrefix("canonical:") == false {
                selected = nil
            }
        }
        .task(id: shouldRefreshOuting) {
            guard shouldRefreshOuting, !Task.isCancelled, sessionIsCurrent else { return }
            outing.resumeAfterNavigation()
            let previousSnapshot = outing.snapshotRevision
            if let listID = guideListToOpen {
                guideListToOpen = nil
                await outing.selectList(listID)
            } else {
                await outing.refresh()
            }
            guard !Task.isCancelled, shouldRefreshOuting, sessionIsCurrent else { return }
            if outing.snapshotRevision == previousSnapshot { plan.cancel(); selectedStops = [] }
        }
        .preferredColorScheme(.light)
        .tint(DateTheme.blue)
        .sheet(isPresented: $searchPresented, onDismiss: finishSearchSelection) {
            LiveMapSearch(model: mapSearch, region: searchRegion, detent: $searchDetent) { pin in
                guard sessionIsCurrent else { return }
                destination = .map
                searchPin = pin.existingSavedProjection(in: mapVM.places) == nil ? pin : nil
                let region = MKCoordinateRegion(center: pin.coordinate, span: .init(latitudeDelta: 0.012, longitudeDelta: 0.012))
                camera = .region(region)
                searchRegion = region
                pendingSearchSelection = pin
            }
            .presentationDetents([.medium, .large], selection: $searchDetent)
            .presentationDragIndicator(.visible)
            .modifier(LivePlaceSheetMaterial())
        }
        .sheet(item: $selected, onDismiss: finishPlaceDismissal) { pin in
            placeCard(pin)
                .presentationDetents([.fraction(0.58), .large])
                .presentationDragIndicator(.visible)
                .modifier(LivePlaceSheetMaterial())
        }
        .onChange(of: selected?.id) { _, _ in saveError = nil }
        .sheet(isPresented: $teamPresented, onDismiss: finishSiblingSheetDismissal) { teamSheet.presentationDetents([.large]).modifier(LivePlaceSheetMaterial()) }
        .sheet(isPresented: $starterBundlePresented, onDismiss: finishSiblingSheetDismissal) {
            LiveStarterBundleSheet(
                isImporting: isImportingStarterPack,
                onImport: { candidates in
                    importStarterCandidates(candidates)
                },
                onClose: {
                    starterBundlePresented = false
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showProPaywall) {
            SavvyPaywallView(trigger: paywallTrigger)
                .environment(\.appLanguageSettings, language)
        }
        .sheet(isPresented: $reviewInboxPresented, onDismiss: finishReviewInboxDismissal) {
            reviewInboxSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .modifier(LivePlaceSheetMaterial())
        }
        .sheet(isPresented: $isUnifiedAISheetPresented, onDismiss: finishUnifiedAISheetDismissal) {
            LiveUnifiedFullScreenAISheetContainer(
                query: $unifiedSearchQuery,
                turns: unifiedChatTurns,
                places: mapVM.places,
                aiState: unifiedAIState,
                activeCity: unifiedChatCityContext,
                prefersTripPrompts: destination == .trips || destination == .mosey,
                isChatExpanded: $isUnifiedAIChatExpanded,
                onSendFollowUp: { followUp in
                    triggerUnifiedSavvyAI(for: followUp)
                },
                onStopAI: {
                    cancelUnifiedAI()
                },
                onNewChat: {
                    resetUnifiedAIConversation()
                },
                onClearQuery: {
                    unifiedSearchQuery = ""
                    cancelUnifiedAI()
                    if unifiedChatTurns.isEmpty {
                        unifiedAIState = .idle
                    }
                },
                onUpgradeToPro: { limit in
                    pendingUnifiedPaywallLimit = limit
                    isUnifiedAISheetPresented = false
                },
                onOpenPlace: { place in
                    pendingUnifiedPlace = place
                    isUnifiedAISheetPresented = false
                },
                onOpenCityPlanner: { city in
                    pendingUnifiedCityPlanner = city
                    isUnifiedAISheetPresented = false
                },
                onCaptureURL: { url in
                    pendingUnifiedCaptureURL = url
                    isUnifiedAISheetPresented = false
                },
                onDismiss: {
                    dismissUnifiedSearchAndKeyboard()
                },
                savedThreads: savedChatThreads,
                activeThreadID: activeUnifiedChatThreadID,
                isShowingHistory: $isShowingChatHistoryList,
                onSelectHistoryThread: { thread in
                    selectSavedChatThread(thread)
                },
                onDeleteHistoryThread: { thread in
                    deleteSavedChatThread(thread)
                }
            )
            .preferredColorScheme(.light)
            .environment(\.colorScheme, .light)
            .environment(\.appLanguageSettings, language)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
            .presentationBackground(EditsPalette.canvas)
        }
        .sheet(isPresented: $assistantPresented, onDismiss: finishAssistantDismissal) {
            LiveGroundedAssistantSheet(
                places: mapVM.places,
                activeCity: cityFilter,
                onOpenPlace: { place in
                    pendingAssistantPlaceID = place.id
                    assistantPresented = false
                },
                onCapture: { link in
                    pendingOpenCaptureFromAssistant = true
                    pendingCaptureLinkFromAssistant = link
                    assistantPresented = false
                },
                onClose: { assistantPresented = false }
            )
            .preferredColorScheme(.light)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .modifier(LivePlaceSheetMaterial())
        }
    }

    private func clearFilters() {
        cityFilter = .all
        savedCategory = nil
        statusFilter = nil
    }

    private func resetSessionScopedFilters() {
        clearMapSearch()
        clearFilters()
        savedSearchVisible = false
        moseySearchVisible = false
        moseyQuery = ""
        tripsSearchVisible = false
        tripsQuery = ""
        bottomDockMode.dismiss()
        settingsEarExpanded = false
        unifiedSearchFocused = false
        unifiedSearchQuery = ""
        cancelUnifiedAI()
        unifiedAIState = .idle
        unifiedChatTurns = []
        activeUnifiedChatThreadID = nil
        unifiedChatCityContext = .all
        isShowingChatHistoryList = false
        isUnifiedAIChatExpanded = false
        isUnifiedAISheetPresented = false
        reloadSavedChatThreads()
        pendingUnifiedPlace = nil
        pendingUnifiedCaptureURL = nil
        pendingUnifiedCityPlanner = nil
        pendingUnifiedPaywallLimit = nil
        pendingProPaywallTrigger = nil
        moseySelectedBadgeID = nil
        moseySegment = .timeline
        tripsLaunchPlan = nil
        exploreState.reset()
        reviewInboxPresented = false
        pendingReviewCandidateID = nil
        pendingOpenCaptureFromInbox = false
        assistantPresented = false
        pendingAssistantPlaceID = nil
        pendingOpenCaptureFromAssistant = false
        pendingCaptureLinkFromAssistant = nil
    }

    private func finishAssistantDismissal() {
        if flushPendingProPaywallIfReady() { return }
        if pendingOpenCaptureFromAssistant {
            let link = pendingCaptureLinkFromAssistant
            pendingOpenCaptureFromAssistant = false
            pendingCaptureLinkFromAssistant = nil
            pendingAssistantPlaceID = nil
            guard sessionIsCurrent, scenePhase == .active else { return }
            if let link, !link.isEmpty, let onCaptureLink {
                onCaptureLink(link)
            } else {
                onCapture()
            }
            return
        }
        guard let id = pendingAssistantPlaceID else { return }
        pendingAssistantPlaceID = nil
        guard sessionIsCurrent, scenePhase == .active,
              let place = mapVM.places.first(where: { $0.id == id }) else { return }
        selected = LiveMapPlace.savedDetail(place)
    }

    private func selectCityFilter(_ value: LiveCityFilter) {
        cityFilter = value
        guard value != .all, !value.contains(searchRegion.center), let base = value.defaultRegion else { return }
        let matchingCenter = (saved + groupPlaces).first {
            value.matches(address: $0.place.address, coordinate: $0.coordinate)
        }?.coordinate
        let region = MKCoordinateRegion(center: matchingCenter ?? base.center, span: base.span)
        camera = .region(region)
        searchRegion = region
    }

    private func finishReviewInboxDismissal() {
        if flushPendingProPaywallIfReady() { return }
        if pendingOpenCaptureFromInbox {
            pendingOpenCaptureFromInbox = false
            pendingReviewCandidateID = nil
            guard sessionIsCurrent, scenePhase == .active else { return }
            onCapture()
            return
        }
        guard let id = pendingReviewCandidateID else { return }
        pendingReviewCandidateID = nil
        guard sessionIsCurrent, scenePhase == .active,
              let candidate = pendingReviewCandidates.first(where: { $0.id == id }) else { return }
        mapVM.selectReviewCandidate(candidate)
    }

    private var reviewInboxSheet: some View {
        NavigationStack {
            LivePlanningLibraryView(
                places: mapVM.places,
                isLoading: mapVM.isLoading,
                onOpen: { _ in },
                onCapture: {
                    pendingOpenCaptureFromInbox = true
                    reviewInboxPresented = false
                },
                reviewCandidates: mapVM.reviewCandidates,
                onOpenReview: { id in
                    pendingReviewCandidateID = id
                    reviewInboxPresented = false
                },
                reviewOnly: true
            )
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .navigationTitle(copy("To review (\(pendingReviewCount))", "待確認 (\(pendingReviewCount))"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy("Done", "完成")) { reviewInboxPresented = false }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("live.review.inbox.close")
                }
            }
        }
        .preferredColorScheme(.light)
        .tint(DateTheme.blue)
        .foregroundStyle(DateTheme.ink)
    }

    private func clearMapSearch() {
        mapSearch.reset()
        pendingSearchSelection = nil
        searchPresented = false
    }

    private func finishSearchSelection() {
        if flushPendingProPaywallIfReady() { return }
        guard let pin = pendingSearchSelection else { return }
        pendingSearchSelection = nil
        guard sessionIsCurrent else { return }
        selectMapPin(pin, fromMapFeature: false)
    }

    private func mapPage(height: CGFloat) -> some View {
        ZStack {
            realMap
            VStack(spacing: 12) {
                if destination == .map, (savedCategory != nil || statusFilter != nil) {
                    activeMapFilterChipRow
                }
                Spacer(minLength: 0)
                if destination == .map {
                    HStack {
                        Spacer()
                        mapControls
                    }
                    .padding(.bottom, 14)
                }
            }
            // The root safeAreaInset already reserves the dock height.
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 6)
        }
    }

    private var activeMapFilterChipRow: some View {
        HStack(spacing: 8) {
            if let category = savedCategory {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        savedCategory = nil
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: category.iconName)
                            .font(.system(size: 11, weight: .semibold))
                        Text(category.displayName(language: language.language))
                            .font(.system(size: 12, weight: .semibold))
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.8))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(EditsPalette.ink, in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .accessibilityLabel(copy("Clear \(category.displayName(language: .english)) filter",
                                         "清除 \(category.displayName(language: .traditionalChinese)) 篩選"))
                .accessibilityIdentifier("live.map.filter.category.clear")
            }
            if let status = statusFilter {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        statusFilter = nil
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: status == .visited ? "checkmark.circle.fill" : "heart.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(status == .visited ? copy("Visited", "去過") : copy("Want to go", "想去"))
                            .font(.system(size: 12, weight: .semibold))
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.8))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(EditsPalette.ink, in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .accessibilityLabel(copy("Clear visit status filter", "清除造訪狀態篩選"))
                .accessibilityIdentifier("live.map.filter.status.clear")
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.map.activeFilters")
    }

    private var pageSwipe: some Gesture {
        DragGesture(minimumDistance: 28).onEnded { value in
            let horizontal = value.translation.width
            guard abs(horizontal) > abs(value.translation.height) * 1.5, abs(horizontal) > 55 else { return }
            let next: DemoDestination
            switch destination {
            case .saved where horizontal < 0: next = .map
            case .map where horizontal > 0: next = .saved
            case .map where horizontal < 0: next = .trips
            case .trips where horizontal > 0, .mosey where horizontal > 0: next = .map
            default: return
            }
            navigate(to: next)
        }
    }

    private var mapCanSelect: Bool {
        LivePlanningModalStateGate.canSelectMapPin(
            isMounted: isMounted,
            scenePhaseActive: scenePhase == .active,
            isMapDestination: destination == .map,
            searchPresented: searchPresented,
            teamPresented: teamPresented,
            reviewInboxPresented: reviewInboxPresented,
            assistantPresented: assistantPresented,
            hasSelectedPlace: selected != nil,
            unifiedAISheetPresented: isUnifiedAISheetPresented,
            proPaywallPresented: showProPaywall
        )
    }

    private var hasActiveSiblingSheet: Bool {
        LivePlanningModalStateGate.hasActiveSiblingSheet(
            hasSelectedPlace: selected != nil,
            searchPresented: searchPresented,
            teamPresented: teamPresented,
            reviewInboxPresented: reviewInboxPresented,
            unifiedAISheetPresented: isUnifiedAISheetPresented,
            assistantPresented: assistantPresented,
            hasTripsLaunchPlan: tripsLaunchPlan != nil
        ) || starterBundlePresented
    }

    private func presentProPaywall(trigger: SavvyPaywallTrigger) {
        if settingsEarExpanded {
            withAnimation(LiveTopRightSettingsEar.transitionAnimation(expanding: false, reduceMotion: reduceMotion)) {
                settingsEarExpanded = false
            }
        }
        if bottomDockMode != .collapsed {
            withAnimation(moseyGlassAnimation) {
                bottomDockMode.dismiss()
            }
        }
        switch LivePlanningModalStateGate.paywallPresentationAction(hasActiveSiblingSheet: hasActiveSiblingSheet) {
        case .presentImmediately:
            pendingProPaywallTrigger = nil
            paywallTrigger = trigger
            showProPaywall = true
        case .dismissSiblingSheetsThenPresent:
            pendingProPaywallTrigger = trigger
            selected = nil
            searchPresented = false
            teamPresented = false
            reviewInboxPresented = false
            isUnifiedAISheetPresented = false
            assistantPresented = false
            tripsLaunchPlan = nil
            starterBundlePresented = false
        }
    }

    private func finishSiblingSheetDismissal() {
        _ = flushPendingProPaywallIfReady()
    }

    @discardableResult
    private func flushPendingProPaywallIfReady() -> Bool {
        guard let trigger = pendingProPaywallTrigger else { return false }
        guard !hasActiveSiblingSheet else { return true }
        pendingProPaywallTrigger = nil
        guard sessionIsCurrent, scenePhase == .active else { return true }
        paywallTrigger = trigger
        showProPaywall = true
        return true
    }

    private func suspendPlanning() {
        lifecycleRevision &+= 1
        guideAccess.invalidate()
        planOperation?.cancel(); plan.suspendForNavigation(); outing.suspendForNavigation()
        cancelUnifiedAI()
        discovery.clear()
        settingsEarExpanded = false
        showSignOutConfirmation = false
        selected = nil
        pendingGuideDestination = nil; guideListToOpen = nil
        pendingProPaywallTrigger = nil
        reviewInboxPresented = false; pendingReviewCandidateID = nil; pendingOpenCaptureFromInbox = false
        starterPackTask?.cancel(); starterPackTask = nil; isImportingStarterPack = false
        starterBundlePresented = false
        assistantPresented = false; pendingAssistantPlaceID = nil; pendingOpenCaptureFromAssistant = false
    }

    private func performOutingAction(_ action: @escaping @MainActor () async -> Void,
                                    after: (@MainActor () -> Void)? = nil) {
        let ticket = lifecycleRevision
        Task {
            guard ticket == lifecycleRevision, shouldRefreshOuting, sessionIsCurrent, !Task.isCancelled else { return }
            await action()
            guard ticket == lifecycleRevision, shouldRefreshOuting, sessionIsCurrent, !Task.isCancelled else { return }
            if outing.selectedListID == nil && !outing.isLoading && !outing.isWorking { plan.cancel() }
            after?()
        }
    }

    private func reconcilePlan() {
        guard shouldRefreshOuting, sessionIsCurrent else { return }
        if stopSelectionListID != outing.selectedListID {
            selectedStops = []; stopSelectionListID = outing.selectedListID
        }
        selectedStops = selectedStops.filter { id in groupPlaces.contains { $0.id == id } }
        guideAccess.reconcile(plan: plan, outing: outing, places: groupPlaces)
    }

    static func resolvedSearchPinAfterSelection(
        currentSearchPin: LiveMapPlace?,
        resolvedPin: LiveMapPlace,
        fromMapFeature: Bool
    ) -> LiveMapPlace? {
        if fromMapFeature {
            // Native Apple Maps POI tap must NEVER drop a black Savvy searchPin over Apple's native POI.
            return nil
        }
        if resolvedPin.origin == .search {
            return resolvedPin
        }
        return currentSearchPin
    }

    @discardableResult
    private func selectMapPin(_ pin: LiveMapPlace, fromMapFeature: Bool = false) -> String? {
        guard sessionIsCurrent, mapCanSelect else { return nil }
        // Preserve the public post or the friend's sharing context when its
        // branch is also in the owner's collection.
        let resolved = pin.origin == .search ? (pin.existingSavedProjection(in: mapVM.places) ?? pin) : pin
        searchPin = Self.resolvedSearchPinAfterSelection(
            currentSearchPin: searchPin,
            resolvedPin: resolved,
            fromMapFeature: fromMapFeature
        )
        selected = resolved
        return resolved.id
    }

    private var heatZones: [LiveMapHeatZone] {
        guard showsHeatZones else { return [] }
        let publicVenues = exploreState.wantsDiscovery(hasSelectedList: false)
            ? (discovery.page?.venues ?? [])
            : []
        let activeSavedPlaces = pins.filter { $0.origin == .saved }.map(\.place)
        return LiveMapHeatZoneEngine.compute(
            discoveryVenues: publicVenues,
            savedPlaces: activeSavedPlaces
        )
    }

    private var realMap: some View {
        LiveInteractiveMapSurface(
            position: $camera, pins: pins, routes: [], isInteractive: mapCanSelect,
            activePinID: selected?.id, friends: [],
            publicVenues: exploreState.wantsDiscovery(hasSelectedList: false) ? (discovery.page?.venues ?? []) : [],
            heatZones: heatZones,
            savedVenueKeys: savedVenueKeys,
            ownerSubject: ownerSubject, sessionGeneration: sessionGeneration,
            onSelect: { _ = selectMapPin($0, fromMapFeature: false) },
            onSelectMapFeature: { selectMapPin($0, fromMapFeature: true) },
            onCameraSettled: { _, region in
                if sessionIsCurrent && destination == .map { searchRegion = region }
            }
        )
        .id([ownerSubject, String(sessionGeneration)])
        .ignoresSafeArea()
        .accessibilityIdentifier("live.map")
    }

    private var sectionHeaderTitle: String {
        let base: String = {
            switch destination {
            case .trips: copy("Trips", "旅程")
            case .saved: copy("Saved", "收藏")
            case .map: copy("Explore", "探索")
            case .mosey: copy("Memory", "紀錄")
            case .passport: copy("Profile", "個人")
            }
        }()
        if destination == .map && isActiveListIsolated {
            return "\(base) · \(outing.selectedTitle)"
        }
        if cityFilter != .all && (destination == .saved || destination == .map) {
            return "\(base) · \(cityFilter.displayName(language: language.language))"
        }
        return base
    }

    private var hasActiveScopeFilters: Bool {
        cityFilter != .all || savedCategory != nil || statusFilter != nil
    }

    private var rootHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            if destination == .passport {
                Button { navigate(to: previousRootDestination) } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(EditsPalette.ink)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .accessibilityLabel(copy("Back", "返回"))
                .accessibilityIdentifier("live.passport.back")
                Spacer(minLength: 8)
                Text(copy("Profile", "個人檔案")).font(.system(size: 17, weight: .semibold)).foregroundStyle(EditsPalette.ink)
                Spacer(minLength: 8)
                Color.clear.frame(width: 36, height: 36).accessibilityHidden(true)
            } else {
                if destination == .mosey || destination == .saved || destination == .trips {
                    Text(sectionHeaderTitle)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(EditsPalette.ink)
                        .lineLimit(1)
                        .accessibilityIdentifier("live.\(destination.key).headerTitle")
                } else {
                    sectionTitleMenu
                }
                Spacer(minLength: 8).contentShape(Rectangle()).simultaneousGesture(pageSwipe)
                if destination == .mosey {
                    moseySearchToggleButton
                    headerAssistantButton
                } else if destination == .saved {
                    savedSearchToggleButton
                    headerAssistantButton
                } else if destination == .trips {
                    tripsSearchToggleButton
                } else if destination == .map {
                    LiveMapWeatherCard(area: weatherArea,
                                       forecast: appliedWeatherArea == weatherArea ? mapForecast : nil)
                        .id(weatherArea)
                    headerAssistantButton
                    if pendingReviewCount > 0 {
                        reviewInboxBadgeButton(floating: true)
                    }
                }
                profileAvatarButton
            }
        }
        .frame(height: 44)
    }

    private var tripsSearchToggleButton: some View {
        Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : SavvyMoseyHomeView.liquidGlassSpring) {
                bottomDockMode.dismiss()
                tripsSearchVisible.toggle()
                if !tripsSearchVisible { tripsQuery = "" }
            }
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(EditsPalette.ink)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityLabel(copy("Search Trips", "搜尋旅程"))
        .accessibilityIdentifier("live.trips.search.toggle")
    }

    private var moseySearchToggleButton: some View {
        Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : SavvyMoseyHomeView.liquidGlassSpring) {
                bottomDockMode.dismiss()
                moseySearchVisible.toggle()
                if !moseySearchVisible { moseyQuery = "" }
            }
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(EditsPalette.ink)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityLabel(copy("Search Memory", "搜尋紀錄"))
        .accessibilityIdentifier("live.mosey.search.toggle")
    }

    private var headerAssistantButton: some View {
        Button {
            bottomDockMode.dismiss()
            assistantPresented = true
        } label: {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(EditsPalette.ink)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityLabel(copy("Savvy AI assistant", "Savvy AI 助理"))
        .accessibilityIdentifier("live.ai.open")
    }

    private var savedSearchToggleButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                bottomDockMode.dismiss()
                savedSearchVisible.toggle()
                if !savedSearchVisible { savedQuery = "" }
            }
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(EditsPalette.ink)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityLabel(copy("Search Saved", "搜尋收藏"))
        .accessibilityIdentifier("live.library.search.toggle")
    }

    private var savedUtilityMenu: some View {
        let profileSummary = LiveProfileShareSummary.text(places: mapVM.places, language: language.language)
        return Menu {
            if pendingReviewCount > 0 {
                Button { reviewInboxPresented = true } label: {
                    Label(copy("To review (\(pendingReviewCount))", "待確認 (\(pendingReviewCount))"), systemImage: "tray.full")
                }
            }
            Section(copy("City", "城市")) {
                ForEach(LiveCityFilter.allCases) { option in
                    Button { selectCityFilter(option) } label: {
                        if cityFilter == option {
                            Label(option.displayName(language: language.language), systemImage: "checkmark")
                        } else {
                            Text(option.displayName(language: language.language))
                        }
                    }
                }
            }
            Section(copy("Share", "分享")) {
                ShareLink(item: profileSummary, subject: Text(copy("My Savvy Map", "我的 Savvy 地圖"))) {
                    Label(copy("Share profile", "分享個人檔案"), systemImage: "person.crop.circle")
                }
            }
            if hasActiveScopeFilters {
                Button(role: .destructive) { clearFilters() } label: {
                    Label(copy("Clear filters", "清除全部篩選"), systemImage: "xmark.circle")
                }
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(EditsPalette.ink)
                    .frame(width: 36, height: 36)
                if pendingReviewCount > 0 {
                    Circle()
                        .fill(EditsPalette.ink)
                        .frame(width: 7, height: 7)
                        .offset(x: -5, y: 6)
                }
            }
            .contentShape(Circle())
        }
        .accessibilityLabel(
            pendingReviewCount > 0
                ? copy("Sort, city and review", "篩選、城市與待確認")
                : copy("City and share", "城市與分享")
        )
        .accessibilityIdentifier("live.review.inbox.open")
    }

    private var sectionTitleMenu: some View {
        Menu {
            Section(copy("City", "城市")) {
                ForEach(LiveCityFilter.allCases) { option in
                    Button { selectCityFilter(option) } label: {
                        if cityFilter == option {
                            Label(option.displayName(language: language.language), systemImage: "checkmark")
                        } else {
                            Text(option.displayName(language: language.language))
                        }
                    }
                }
            }
            if destination == .saved || destination == .map {
                Menu {
                    LiveCategoryMenuOptions(selected: savedCategory) { savedCategory = $0 }
                } label: {
                    Label(savedCategory?.displayName(language: language.language) ?? copy("Category", "分類"),
                          systemImage: savedCategory?.iconName ?? "square.grid.2x2")
                }

                Menu {
                    LiveStatusMenuOptions(selected: statusFilter) { statusFilter = $0 }
                } label: {
                    Label(statusFilter == .visited
                          ? copy("Visited", "去過")
                          : (statusFilter == .wantToGo ? copy("Want to go", "想去") : copy("Visit status", "想去・去過")),
                          systemImage: statusFilter == .visited ? "checkmark.circle.fill" : "bookmark")
                }
            }
            if destination == .map {
                Button {
                    showsHeatZones.toggle()
                } label: {
                    Label(
                        copy("Heat zones", "🔥 熱議區"),
                        systemImage: showsHeatZones ? "checkmark.circle.fill" : "flame"
                    )
                }
                .accessibilityIdentifier("live.map.heatZones.toggle")
            }
            if destination == .map && exploreState.wantsDiscovery(hasSelectedList: false) {
                if discovery.unavailable || discovery.paginationFailed {
                    Button {
                        discoveryReload &+= 1
                    } label: {
                        Label(copy("Reload posts", "重新載入貼文"), systemImage: "arrow.clockwise")
                    }
                } else if discovery.page?.nextCursor != nil {
                    Button {
                        Task { await discovery.loadMore() }
                    } label: {
                        Label(copy("More posts", "更多貼文"), systemImage: "plus.circle")
                    }
                }
            }
            if hasActiveScopeFilters {
                Button(role: .destructive) { clearFilters() } label: {
                    Label(copy("Clear filters", "清除全部篩選"), systemImage: "xmark.circle")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(sectionHeaderTitle)
                    .font(.system(size: destination == .map ? 17 : 24, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Image(systemName: "chevron.down")
                    .font(.system(size: destination == .map ? 10 : 11, weight: .bold))
                    .foregroundStyle(EditsPalette.muted)
            }
            .foregroundStyle(EditsPalette.ink)
            .padding(.horizontal, destination == .map ? 12 : 0)
            .frame(height: destination == .map ? 36 : 44)
            .background {
                if destination == .map {
                    Capsule()
                        .fill(Color.white.opacity(0.94))
                        .overlay(Capsule().stroke(Color.black.opacity(0.06), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.10), radius: 8, y: 2)
                }
            }
            .contentShape(Capsule())
        }
        .accessibilityLabel(sectionHeaderTitle)
        .accessibilityIdentifier("live.filter.city")
    }

    private func reviewInboxBadgeButton(floating: Bool) -> some View {
        Button {
            reviewInboxPresented = true
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "tray.full")
                    .font(.system(size: floating ? 15 : 17, weight: .medium))
                    .foregroundStyle(EditsPalette.ink)
                    .frame(width: floating ? 34 : 36, height: floating ? 34 : 36)
                    .background {
                        if floating {
                            Circle()
                                .fill(Color.white.opacity(0.94))
                                .overlay(Circle().stroke(Color.black.opacity(0.06), lineWidth: 0.5))
                                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                        }
                    }
                Text(min(pendingReviewCount, 99), format: .number)
                    .font(.system(size: 9, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4).frame(minWidth: 15, minHeight: 15)
                    .background(EditsPalette.ink, in: Capsule())
                    .offset(x: 4, y: -3)
            }
            .padding(.top, 3).padding(.trailing, 4)
            .frame(minHeight: 42)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityLabel(copy("To review, \(pendingReviewCount) pending clues",
                                 "待確認，共 \(pendingReviewCount) 則線索"))
        .accessibilityIdentifier("live.review.inbox.open")
    }

    private var headerShareMenu: some View {
        let profileSummary = LiveProfileShareSummary.text(places: mapVM.places, language: language.language)
        return ShareLink(item: profileSummary, subject: Text(copy("My Savvy Map", "我的 Savvy 地圖"))) {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(EditsPalette.ink)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityLabel(copy("Share profile", "分享個人檔案"))
        .accessibilityIdentifier("live.header.share")
    }

    private var profileAvatarButton: some View {
        Button {
            bottomDockMode.dismiss()
            onOpenAccount()
        } label: {
            ZStack {
                Circle().fill(SaveBrandUI.soft)
                Text("Savvy")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(SaveBrandUI.accent)
            }
            .frame(width: 28, height: 28)
            .overlay(Circle().stroke(SaveBrandUI.accent.opacity(0.22), lineWidth: 0.75))
            .frame(width: 36, height: 36)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .savvyPressFeedback()
        .accessibilityLabel(copy("Profile and account", "個人檔案與帳號"))
        .accessibilityIdentifier("demo.tab.passport")
        .simultaneousGesture(pageSwipe)
    }

    private func openTripListOnMap(_ listID: UUID) {
        exploreState.openTripList()
        guideListToOpen = listID
        navigate(to: .map)
        performOutingAction { await outing.selectList(listID) }
    }

    private func openCityOnMap(_ city: LiveCityFilter) {
        exploreState.select(.saved)
        selectCityFilter(city)
        navigate(to: .map)
    }

    private func openCityInSaved(_ city: LiveCityFilter) {
        selectCityFilter(city)
        navigate(to: .saved)
    }

    static let bottomTabOrder: [DemoDestination] = [.saved, .map, .trips]

    // Golden 3-Tab Edits capsule: Saved / Map / Unified Journey (Memory + Trips).
    private var bottomTabPill: some View {
        let tabs: [(DemoDestination, String, String, String)] = [
            (.saved, copy("Saved", "收藏"), "bookmark", "bookmark.fill"),
            (.map, copy("Map", "地圖"), "map", "map.fill"),
            (.trips, copy("Trips", "旅程"), "suitcase", "suitcase.fill"),
        ]
        return HStack(spacing: 4) {
            ForEach(tabs, id: \.0) { tab, title, icon, selectedIcon in
                let isSelected = (destination == tab) || (tab == .trips && destination == .mosey)
                Button {
                    navigate(to: tab)
                } label: {
                    ZStack {
                        if isSelected {
                            Capsule()
                                .fill(EditsPalette.activePill)
                                .matchedGeometryEffect(id: "activeTabCapsule", in: tabIndicatorNS)
                        }
                        Image(systemName: isSelected ? selectedIcon : icon)
                            .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? EditsPalette.ink : EditsPalette.ink.opacity(0.76))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityFocused($focusedDestination, equals: tab)
                .accessibilityIdentifier("demo.tab.\(tab.key)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52)
    }

    private func navigate(to value: DemoDestination) {
        let resolved: DemoDestination
        if value == .mosey {
            journeySubmode = .mosey
            resolved = .trips
        } else {
            resolved = value
        }
        guard destination != resolved else { return }
        settingsEarExpanded = false
        let switchesTabs = destination != .passport && resolved != .passport
        let pageAnimation: Animation? = switchesTabs && !reduceMotion
            ? .spring(response: 0.34, dampingFraction: 0.80)
            : nil
        withAnimation(pageAnimation) { destination = resolved }
    }

    private func unifiedJourneyPage(width: CGFloat, height: CGFloat) -> some View {
        Group {
            if journeySubmode == .mosey {
                SavvyMoseyHomeView(
                    places: mapVM.places,
                    isActive: (destination == .trips || destination == .mosey) && journeySubmode == .mosey && scenePhase == .active,
                    onOpen: { place in
                        selected = LiveMapPlace.savedDetail(place)
                    },
                    onCapture: onCapture,
                    ownerSubject: ownerSubject,
                    onCheckIn: { place, note in
                        try await checkInToday(place: place, note: note)
                    },
                    isSearchVisible: $moseySearchVisible,
                    searchQuery: $moseyQuery,
                    selectedSegment: $moseySegment,
                    selectedBadgeID: $moseySelectedBadgeID,
                    showCheckInSheet: $moseyShowCheckInSheet,
                    visitDatesVersion: moseyVisitDatesVersion
                )
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 10)
            } else {
                tripsPage
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
        }
        .frame(width: width, height: height, alignment: .top)
        .background(EditsPalette.canvas.ignoresSafeArea())
    }

    private var mapControls: some View {
        LiveMapLocationControl(position: $camera, ownerSubject: ownerSubject,
                               sessionGeneration: sessionGeneration)
    }

    private var placesStillBootstrapping: Bool {
        mapVM.isLoading || (!mapVM.hasLoadedPlaces && mapVM.places.isEmpty)
    }

    private var tripsPage: some View {
        LiveTripsHomeView(
            places: mapVM.places,
            isLoadingPlaces: placesStillBootstrapping,
            outing: outing,
            pendingReviewCount: pendingReviewCount,
            onOpenListOnMap: openTripListOnMap,
            onOpenCityOnMap: openCityOnMap,
            onOpenCityInSaved: openCityInSaved,
            onManageTrips: { teamPresented = true },
            onOpenReviewInbox: { reviewInboxPresented = true },
            onCapture: onCapture,
            onOpenPlace: { place in
                selected = LiveMapPlace.savedDetail(place)
            },
            onImportStarterPack: importStarterPack,
            isImportingStarterPack: isImportingStarterPack,
            isSearchVisible: $tripsSearchVisible,
            searchQuery: $tripsQuery
        )
        .sheet(item: $tripsLaunchPlan, onDismiss: finishSiblingSheetDismissal) { launch in
            LiveCityDayPlannerSheet(
                city: launch.city,
                places: mapVM.places,
                onOpenPlace: { place in
                    tripsLaunchPlan = nil
                    selected = LiveMapPlace.savedDetail(place)
                },
                onClose: { tripsLaunchPlan = nil },
                onCaptureURL: onCaptureLink,
                initialSelectedDays: launch.dayCount,
                initialPacing: launch.pacing
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private var savedPage: some View {
        LivePlanningLibraryView(
            places: mapVM.places,
            isLoading: placesStillBootstrapping,
            onOpen: { place in
                selected = LiveMapPlace.savedDetail(place)
            },
            onCapture: onCapture,
            sharedQuery: $savedQuery,
            isActive: destination == .saved && !reviewInboxPresented && !starterBundlePresented && !assistantPresented && !teamPresented && selected == nil && !isUnifiedAISheetPresented && !showProPaywall,
            isSearchBarVisible: savedSearchVisible,
            onDismissSearch: { savedSearchVisible = false },
            category: savedCategory,
            city: cityFilter,
            status: statusFilter,
            onSelectCategory: { savedCategory = $0 },
            onSelectStatus: { statusFilter = $0 },
            onClearCity: { cityFilter = .all },
            onClearFilters: clearFilters,
            onImportStarterPack: importStarterPack,
            isImportingStarterPack: isImportingStarterPack
        )
        .sheet(item: $tripsLaunchPlan, onDismiss: finishSiblingSheetDismissal) { launch in
            LiveCityDayPlannerSheet(
                city: launch.city,
                places: mapVM.places,
                onOpenPlace: { place in
                    tripsLaunchPlan = nil
                    selected = LiveMapPlace.savedDetail(place)
                },
                onClose: { tripsLaunchPlan = nil },
                onCaptureURL: onCaptureLink,
                initialSelectedDays: launch.dayCount,
                initialPacing: launch.pacing
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private func importStarterPack() {
        guard sessionIsCurrent, !isImportingStarterPack else { return }
        dismissUnifiedSearchAndKeyboard()
        if bottomDockMode != .collapsed {
            withAnimation(moseyGlassAnimation) {
                bottomDockMode.dismiss()
            }
        }
        starterBundlePresented = true
    }

    private func importStarterCandidates(_ candidates: [SaveMapCandidate]) {
        guard sessionIsCurrent, !isImportingStarterPack, !candidates.isEmpty else { return }
        isImportingStarterPack = true
        let activeOwner = ownerSubject
        let activeGen = sessionGeneration
        starterPackTask = Task { @MainActor in
            defer {
                isImportingStarterPack = false
                starterPackTask = nil
                starterBundlePresented = false
            }
            for candidate in candidates {
                guard !Task.isCancelled, sessionIsCurrent else { break }
                do {
                    _ = try await LiveMapConfirmation.save(
                        candidate,
                        using: mapVM,
                        ownerSubject: activeOwner,
                        sessionGeneration: activeGen
                    )
                } catch ReviewCandidateError.alreadySavedMapStamp {
                    continue
                } catch is SavePlaceLimitError {
                    break
                } catch {
                    continue
                }
            }
        }
    }

    private var passport: some View {
        LivePlanningPassportView(
            places: mapVM.places,
            pendingReviewCount: pendingReviewCount,
            activeTripTitle: outing.selectedListID != nil ? outing.selectedTitle : nil,
            activeTripShareURL: outing.shareURL,
            onOpenReviewInbox: { reviewInboxPresented = true },
            onManageTrips: { teamPresented = true },
            onOpenLibrary: { navigate(to: .saved) },
            onOpenAccount: onOpenAccount,
            onOpenPro: {
                presentProPaywall(trigger: .passport)
            }
        )
    }

    private var outingPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if canShowPlan {
                LiveGuidePanel(title: outing.selectedTitle, plan: plan,
                               onManage: { teamPresented = true }, onSelect: selectGuideStop)
            }
            else {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(outing.selectedListID == nil ? copy("Plan together", "一起出遊") : outing.selectedTitle).font(.system(size: 21, weight: .bold))
                        Text(outing.selectedListID == nil ? copy("Choose a shared list and invite friends to add places.", "選擇共同清單，邀朋友一起加入地點。") : copy("\(outing.members.count) members · \(outing.items.count) places", "\(outing.members.count) 位實際加入成員 · \(outing.items.count) 個地點"))
                            .font(.system(size: 11)).foregroundStyle(DateTheme.muted)
                    }
                    Spacer()
                    Button { teamPresented = true } label: { Image(systemName: "person.badge.plus").frame(width: 44, height: 44) }
                        .accessibilityLabel(copy("Shared lists and members", "共同清單與成員")).accessibilityIdentifier("live.team")
                }
                if outing.selectedListID == nil {
                    HStack(spacing: 8) {
                        ForEach([false, true], id: \.self) { visitedOnly in
                            Button { friendsVisitedOnly = visitedOnly } label: {
                                Label(visitedOnly ? copy("Visited", "朋友去過") : copy("Shared", "朋友分享"),
                                      systemImage: visitedOnly ? "checkmark.seal" : "person.2")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(friendsVisitedOnly == visitedOnly ? DateTheme.actionInk : DateTheme.ink)
                                    .background(friendsVisitedOnly == visitedOnly ? DateTheme.action : DateTheme.soft,
                                                in: RoundedRectangle(cornerRadius: 12))
                            }.savvyPressFeedback()
                                .accessibilityAddTraits(friendsVisitedOnly == visitedOnly ? .isSelected : [])
                        }
                    }
                }
                if outing.isLoading || outing.isWorking { ProgressView(copy("Loading shared lists…", "連線共同清單…")) }
                if let error = outing.error {
                    Text(copy("Couldn’t complete this outing action. Try again.", error)).font(.caption).foregroundStyle(DateTheme.coral)
                    Button(copy("Try again", "重新載入")) { performOutingAction { await outing.refresh() } }.frame(minHeight: 44)
                }
                if let notice = outing.notice {
                    Text(copy("Your change was submitted. Reload the shared list to confirm it.", notice)).font(.caption).foregroundStyle(DateTheme.muted)
                    Button(copy("Reload shared list", "重新讀取共同清單")) { performOutingAction { await outing.refresh() } }
                        .disabled(outing.isLoading || outing.isWorking).frame(minHeight: 44)
                }
                if outing.selectedListID == nil, let error = outing.feedError {
                    Text(copy("Couldn’t load friends’ shared places. Try again later.", error)).font(.caption).foregroundStyle(DateTheme.muted)
                }
                if outing.unmappedItemCount + outing.items.count - groupPlaces.count > 0 {
                    Text(copy("\(outing.unmappedItemCount + outing.items.count - groupPlaces.count) places have no supported map coordinates and remain in the list.", "\(outing.unmappedItemCount + outing.items.count - groupPlaces.count) 筆地點尚無可顯示的座標，仍保留於共同清單。"))
                        .font(.caption).foregroundStyle(DateTheme.muted)
                }
                if let error = plan.error { Text(copy("Apple Maps couldn’t find walking routes. Try again or open directions.", error)).font(.caption).foregroundStyle(DateTheme.coral) }
                if plan.isLoading { ProgressView(copy("Finding walking routes…", "向 Apple Maps 查詢步行路線…")) }
                ScrollView {
                    VStack(spacing: 8) {
                        if outing.selectedListID == nil {
                            ForEach(friendEntries) { friend in
                                Button { selected = friend.pin } label: { venueRow(name: friend.pin.place.name, address: friend.pin.place.address, symbol: friend.pin.place.category.iconName, suffix: friend.statusTitle(language.language)) }
                                    .savvyPressFeedback()
                            }
                            if friendPlaces.isEmpty, !outing.isLoading {
                                Text(friendsVisitedOnly ? copy("No shared visited places yet.", "還沒有朋友分享去過的地點。") : copy("No shared places yet. Create a list or join with an invite code.", "還沒有可顯示的朋友分享。可先建立共同清單。"))
                                    .font(.subheadline).foregroundStyle(DateTheme.muted).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            ForEach(groupPlaces) { pin in
                                HStack {
                                    Button { selected = pin } label: { venueRow(name: pin.place.name, address: pin.place.address, symbol: pin.place.category.iconName, suffix: copy("Group candidate", "隊伍候選")) }
                                        .savvyPressFeedback()
                                    Button { toggleStop(pin.id) } label: {
                                        Image(systemName: selectedStops.contains(pin.id) ? "checkmark.circle.fill" : "plus.circle")
                                            .font(.system(size: 25)).frame(width: 44, height: 48)
                                    }.savvyPressFeedback().foregroundStyle(DateTheme.coral).disabled(plan.isLoading)
                                }
                            }
                            if groupPlaces.isEmpty { Text(copy("Add places from your collection or search to start planning.", "這份清單還沒有可放上地圖的地點。可從個人收藏或搜尋結果明確加入。"))
                                .font(.subheadline).foregroundStyle(DateTheme.muted) }
                        }
                    }
                }.scrollIndicators(.hidden)
            }
            if plan.stops.isEmpty && !outing.isLoading && !outing.isWorking {
                DemoPrimaryButton(title: selectedStops.isEmpty ? copy("Choose places · up to 6 stops", "選擇出遊地點 · 最多 6 站") : copy("Plan route · \(selectedStops.count) stops", "Guide 排路線 · \(selectedStops.count) 站"),
                                  enabled: selectedStops.count >= 2 && !plan.isLoading) {
                    guard let listID = outing.selectedListID else { return }
                    let values = selectedStops.compactMap { id in groupPlaces.first { $0.id == id } }
                    planOperation?.cancel()
                    planOperation = Task {
                        guard shouldRefreshOuting, !Task.isCancelled, sessionIsCurrent,
                              outing.selectedListID == listID else { return }
                        await plan.build(values, listID: listID)
                        guard shouldRefreshOuting, !Task.isCancelled, sessionIsCurrent else { return }
                        reconcilePlan()
                    }
                }
            }
        }
    }

    private func selectGuideStop(_ pin: LiveMapPlace) {
        guard canShowPlan, mapCanSelect else { return }
        selected = pin
    }

    private var floatingAddButton: some View {
        Button {
            onCapture()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(EditsPalette.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .savvyPressFeedback(prominent: true)
        .accessibilityLabel(copy("Add place or clue", "新增地點或線索"))
        .accessibilityIdentifier("live.library.add")
    }

    private var moseyBadges: [LiveCityBadge] {
        let visitDates = SaveVisitDateStore.shared.allVisitDates(ownerSubject: ownerSubject)
        let visited = SavvyMoseyHomeView.orderedVisitedPlaces(from: mapVM.places, visitDates: visitDates)
        return SavvyMoseyHomeView.cityBadges(from: visited)
    }

    private var moseyActiveBadge: LiveCityBadge? {
        moseyBadges.first(where: { $0.id == moseySelectedBadgeID && $0.isUnlocked })
    }

    private var moseyQuickWantToGo: [Place] {
        Array(
            mapVM.places
                .filter { $0.status == .wantToGo }
                .sorted {
                    if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
                    return $0.id.uuidString < $1.id.uuidString
                }
                .prefix(4)
        )
    }

    private var moseyGlassAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : SavvyMoseyHomeView.liquidGlassSpring
    }

    private var supportsExpandableBottomDock: Bool {
        destination == .mosey || destination == .saved || destination == .map || destination == .trips
    }

    private var activeSavedFilterCount: Int {
        (cityFilter != .all ? 1 : 0) + (statusFilter != nil ? 1 : 0) + (savedCategory != nil ? 1 : 0)
    }

    private var activeMapFilterCount: Int {
        (exploreState.savedOnly ? 1 : 0) + (statusFilter != nil ? 1 : 0) + (savedCategory != nil ? 1 : 0) + (!showsHeatZones ? 1 : 0)
    }

    private var bottomOverlayBlocked: Bool {
        LivePlanningModalStateGate.isBottomOverlayBlocked(
            assistantPresented: assistantPresented,
            moseyShowCheckInSheet: moseyShowCheckInSheet,
            hasSelectedPlace: selected != nil,
            reviewInboxPresented: reviewInboxPresented,
            teamPresented: teamPresented,
            hasTripsLaunchPlan: tripsLaunchPlan != nil,
            unifiedAISheetPresented: isUnifiedAISheetPresented,
            proPaywallPresented: showProPaywall
        )
    }

    private func handleSavedPasteLinkTap() {
        let clipboardURL = LiveSavedCaptureClipboard.extractFirstHTTPURL(from: UIPasteboard.general.string)
        withAnimation(moseyGlassAnimation) {
            bottomDockMode.dismiss()
        }
        if let clipboardURL, let onCaptureLink {
            onCaptureLink(clipboardURL)
        } else {
            onCapture()
        }
    }

    private func dismissUnifiedSearchAndKeyboard() {
        unifiedSearchFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        cancelUnifiedAI()
        isShowingChatHistoryList = false
        isUnifiedAISheetPresented = false
        isUnifiedAIChatExpanded = false
        if bottomDockMode != .collapsed {
            withAnimation(moseyGlassAnimation) {
                bottomDockMode.dismiss()
            }
        }
    }

    private func finishUnifiedAISheetDismissal() {
        unifiedSearchFocused = false
        cancelUnifiedAI()
        isShowingChatHistoryList = false

        if flushPendingProPaywallIfReady() {
            pendingUnifiedPaywallLimit = nil
            return
        }
        if let limit = pendingUnifiedPaywallLimit {
            pendingUnifiedPaywallLimit = nil
            presentProPaywall(trigger: .dailyAILimitReached(limit: limit))
            return
        }
        if let place = pendingUnifiedPlace {
            pendingUnifiedPlace = nil
            selected = LiveMapPlace.savedDetail(place)
            return
        }
        if let city = pendingUnifiedCityPlanner {
            pendingUnifiedCityPlanner = nil
            tripsLaunchPlan = LiveTripDayPlanLaunch(
                city: city,
                dayCount: tripsAIDays,
                pacing: tripsAIPacing
            )
            return
        }
        if let url = pendingUnifiedCaptureURL {
            pendingUnifiedCaptureURL = nil
            if let onCaptureLink { onCaptureLink(url) } else { onCapture() }
        }
    }

    private func cancelUnifiedAI() {
        unifiedAITask?.cancel()
        unifiedAITask = nil
        if unifiedAIState.isThinking {
            unifiedAIState = .idle
        }
    }

    private var chatHistoryUserId: String? {
        if let liveUserId = authService.currentUserId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !liveUserId.isEmpty {
            return liveUserId
        }
        if usesCustomDependencies {
            let trimmedOwner = ownerSubject.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedOwner.isEmpty {
                return trimmedOwner
            }
        }
        return nil
    }

    private func reloadSavedChatThreads() {
        savedChatThreads = SavvyAIChatHistoryStore.shared.loadThreads(for: chatHistoryUserId)
    }

    private func handleChatHistoryAccountChange() {
        cancelUnifiedAI()
        unifiedChatTurns = []
        activeUnifiedChatThreadID = nil
        unifiedChatCityContext = .all
        unifiedAIState = .idle
        isShowingChatHistoryList = false
        isUnifiedAIChatExpanded = false
        reloadSavedChatThreads()
    }

    private func persistActiveUnifiedChatThread(
        turns: [LiveUnifiedSearchChatTurn],
        city: LiveCityFilter
    ) {
        guard sessionIsCurrent, !turns.isEmpty else { return }
        let threadID = activeUnifiedChatThreadID ?? UUID()
        activeUnifiedChatThreadID = threadID
        let existingCreatedAt = savedChatThreads.first(where: { $0.id == threadID })?.createdAt
        let record = LiveUnifiedSearchConversation.makeThreadRecord(
            id: threadID,
            existingCreatedAt: existingCreatedAt,
            turns: turns,
            city: city
        )
        savedChatThreads = SavvyAIChatHistoryStore.shared.upsertThread(
            record,
            for: chatHistoryUserId
        )
    }

    private func selectSavedChatThread(_ thread: SavvyAIChatThreadRecord) {
        cancelUnifiedAI()
        unifiedSearchFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let restoredTurns = LiveUnifiedSearchConversation.restoreTurns(from: thread, places: mapVM.places)
        let restoredCity = LiveUnifiedSearchConversation.restoreCity(from: thread)
        withAnimation(moseyGlassAnimation) {
            activeUnifiedChatThreadID = thread.id
            unifiedChatTurns = restoredTurns
            unifiedChatCityContext = restoredCity
            unifiedAIState = .idle
            unifiedSearchQuery = ""
            isShowingChatHistoryList = false
            isUnifiedAIChatExpanded = true
        }
    }

    private func deleteSavedChatThread(_ thread: SavvyAIChatThreadRecord) {
        let updated = SavvyAIChatHistoryStore.shared.deleteThread(
            id: thread.id,
            for: chatHistoryUserId
        )
        let deletedActive = (activeUnifiedChatThreadID == thread.id)
        if deletedActive {
            cancelUnifiedAI()
        }
        withAnimation(moseyGlassAnimation) {
            savedChatThreads = updated
            if deletedActive {
                activeUnifiedChatThreadID = nil
                unifiedChatTurns = []
                unifiedChatCityContext = .all
                unifiedAIState = .idle
                isUnifiedAIChatExpanded = false
            }
        }
    }

    private func resetUnifiedAIConversation() {
        cancelUnifiedAI()
        withAnimation(moseyGlassAnimation) {
            activeUnifiedChatThreadID = nil
            unifiedChatTurns = []
            unifiedChatCityContext = .all
            unifiedAIState = .idle
            unifiedSearchQuery = ""
            isShowingChatHistoryList = false
            isUnifiedAIChatExpanded = false
        }
        unifiedSearchFocused = true
    }

    private func triggerUnifiedSavvyAI(
        for rawQuery: String,
        resetConversation: Bool = false,
        cityContext: LiveCityFilter? = nil
    ) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        unifiedSearchFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        unifiedAITask?.cancel()

        if resetConversation {
            activeUnifiedChatThreadID = nil
        }
        let priorTurns: [LiveUnifiedSearchChatTurn] = resetConversation ? [] : unifiedChatTurns
        let effectiveCity = LiveUnifiedSearchConversation.inferCity(
            query: trimmed,
            activeCity: cityContext ?? (resetConversation ? .all : unifiedChatCityContext),
            turns: priorTurns
        )
        guard let request = LiveUnifiedSearchConversation.buildAssistantRequest(
            query: trimmed,
            places: mapVM.places,
            language: language.language,
            activeCity: effectiveCity,
            turns: priorTurns
        ) else { return }

        let userTurn = LiveUnifiedSearchChatTurn(role: .user, text: trimmed)
        let updatedUserTurns = priorTurns + [userTurn]
        let threadID = activeUnifiedChatThreadID ?? UUID()
        activeUnifiedChatThreadID = threadID
        withAnimation(moseyGlassAnimation) {
            unifiedChatCityContext = effectiveCity
            unifiedChatTurns = updatedUserTurns
            unifiedSearchQuery = ""
            isShowingChatHistoryList = false
            isUnifiedAIChatExpanded = true
            unifiedAIState = .thinking(query: trimmed, phase: 0)
        }
        persistActiveUnifiedChatThread(turns: updatedUserTurns, city: effectiveCity)

        unifiedAITask = Task { @MainActor in
            let phaseTask = Task { @MainActor in
                var tick = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(900))
                    guard !Task.isCancelled else { return }
                    tick += 1
                    if case .thinking(let q, _) = unifiedAIState, q == trimmed {
                        unifiedAIState = .thinking(query: q, phase: tick)
                    } else {
                        return
                    }
                }
            }
            defer { phaseTask.cancel() }

            do {
                let response = try await SupabaseService.shared.queryAssistant(request)
                guard !Task.isCancelled, sessionIsCurrent, activeUnifiedChatThreadID == threadID else { return }
                let reply = LiveUnifiedSearchConversation.sanitizeResponse(
                    response,
                    query: trimmed,
                    places: mapVM.places,
                    language: language.language
                )
                let matchedIDs = reply.matches.map(\.id)
                let assistantTurn = LiveUnifiedSearchChatTurn(
                    role: .assistant,
                    text: reply.answer,
                    matchedPlaceIDs: matchedIDs,
                    groundingPlaces: reply.groundingPlaces,
                    taxiCard: reply.taxiCard,
                    detectedURL: reply.detectedURL
                )
                withAnimation(moseyGlassAnimation) {
                    unifiedChatTurns.append(assistantTurn)
                    unifiedAIState = .answered(
                        query: trimmed,
                        answer: reply.answer,
                        matchedPlaceIDs: matchedIDs,
                        groundingPlaces: reply.groundingPlaces,
                        detectedURL: reply.detectedURL
                    )
                }
                persistActiveUnifiedChatThread(turns: unifiedChatTurns, city: effectiveCity)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, sessionIsCurrent, activeUnifiedChatThreadID == threadID else { return }
                if let dailyLimit = SaveAssistantDailyLimitError.from(error) {
                    let limitMessage = copy(
                        "You've reached today's free Savvy AI limit (\(dailyLimit.limit)/day). Upgrade to Savvy Pro for unlimited trip planning.",
                        "今日免費 Savvy AI 額度已達上限（每日 \(dailyLimit.limit) 次）。升級 Savvy Pro 即可無限討論行程與推薦。"
                    )
                    let limitTurn = LiveUnifiedSearchChatTurn(
                        role: .assistant,
                        text: limitMessage,
                        isError: true,
                        isDailyAILimitReached: true,
                        dailyAILimit: dailyLimit.limit
                    )
                    withAnimation(moseyGlassAnimation) {
                        unifiedChatTurns.append(limitTurn)
                        unifiedAIState = .failed(query: trimmed, message: limitMessage)
                    }
                    persistActiveUnifiedChatThread(turns: unifiedChatTurns, city: effectiveCity)
                    return
                }
                let errorMessage = copy(
                    "Couldn't reach Savvy AI right now. Tap Retry or try another message.",
                    "暫時無法連線至 Savvy AI，可點擊重試或換個說法再問。"
                )
                let errorTurn = LiveUnifiedSearchChatTurn(
                    role: .assistant,
                    text: errorMessage,
                    isError: true,
                    retryQuery: trimmed
                )
                withAnimation(moseyGlassAnimation) {
                    unifiedChatTurns.append(errorTurn)
                    unifiedAIState = .failed(query: trimmed, message: errorMessage)
                }
                persistActiveUnifiedChatThread(turns: unifiedChatTurns, city: effectiveCity)
            }
        }
    }

    private var isShowingLargeUnifiedAIChat: Bool {
        bottomDockMode == .primary && (isUnifiedAIChatExpanded || unifiedAIState.isThinking)
    }

    private var unifiedBottomGlassOverlay: some View {
        let showsLargeChat = isShowingLargeUnifiedAIChat
        return ZStack(alignment: .bottom) {
            Color.black.opacity(showsLargeChat ? 0.14 : 0.10)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    dismissUnifiedSearchAndKeyboard()
                }
                .transition(.opacity)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(copy("Dismiss menu", "關閉選單"))
                .accessibilityIdentifier("live.dock.glass.backdrop")

            Group {
                if bottomDockMode == .primary {
                    if showsLargeChat {
                        LiveUnifiedSearchAIConversationSheet(
                            turns: unifiedChatTurns,
                            places: mapVM.places,
                            aiState: unifiedAIState,
                            activeCity: unifiedChatCityContext,
                            isKeyboardFocused: unifiedSearchFocused,
                            onSendFollowUp: { followUp in
                                triggerUnifiedSavvyAI(for: followUp)
                            },
                            onStopAI: {
                                cancelUnifiedAI()
                            },
                            onNewChat: {
                                resetUnifiedAIConversation()
                            },
                            onSwitchToSearch: {
                                withAnimation(moseyGlassAnimation) {
                                    isUnifiedAIChatExpanded = false
                                }
                                unifiedSearchFocused = true
                            },
                            onDismissKeyboard: {
                                unifiedSearchFocused = false
                                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            },
                            onUpgradeToPro: { limit in
                                dismissUnifiedSearchAndKeyboard()
                                presentProPaywall(trigger: .dailyAILimitReached(limit: limit))
                            },
                            onOpenPlace: { place in
                                dismissUnifiedSearchAndKeyboard()
                                selected = LiveMapPlace.savedDetail(place)
                            },
                            onCaptureURL: { url in
                                dismissUnifiedSearchAndKeyboard()
                                if let onCaptureLink { onCaptureLink(url) } else { onCapture() }
                            },
                            onDismiss: {
                                dismissUnifiedSearchAndKeyboard()
                            },
                            composerQuery: $unifiedSearchQuery,
                            composerFocusBinding: $unifiedSearchFocused,
                            onComposerClear: {
                                unifiedSearchQuery = ""
                                cancelUnifiedAI()
                            },
                            onComposerAskSavvy: {
                                triggerUnifiedSavvyAI(for: unifiedSearchQuery)
                            },
                            savedHistoryCount: savedChatThreads.count,
                            onOpenHistory: {
                                withAnimation(moseyGlassAnimation) {
                                    isShowingChatHistoryList = true
                                }
                            }
                        )
                    } else {
                        LiveUnifiedSearchAIUpwardSheet(
                            query: unifiedSearchQuery,
                            places: mapVM.places,
                            aiState: .idle,
                            prefersTripPrompts: destination == .trips || destination == .mosey,
                            resumableChatTurnCount: unifiedChatTurns.count,
                            onResumeChat: {
                                unifiedSearchFocused = false
                                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                                withAnimation(moseyGlassAnimation) {
                                    isUnifiedAIChatExpanded = true
                                }
                            },
                            onSelectPrompt: { prompt in
                                triggerUnifiedSavvyAI(for: prompt)
                            },
                            onAskSavvy: { prompt in
                                triggerUnifiedSavvyAI(for: prompt)
                            },
                            onStopAI: {
                                cancelUnifiedAI()
                            },
                            onResetToSearch: {
                                resetUnifiedAIConversation()
                            },
                            onOpenPlace: { place in
                                dismissUnifiedSearchAndKeyboard()
                                selected = LiveMapPlace.savedDetail(place)
                            },
                            onOpenCityPlanner: { city in
                                dismissUnifiedSearchAndKeyboard()
                                tripsLaunchPlan = LiveTripDayPlanLaunch(
                                    city: city,
                                    dayCount: tripsAIDays,
                                    pacing: tripsAIPacing
                                )
                            },
                            onCaptureURL: { url in
                                dismissUnifiedSearchAndKeyboard()
                                if let onCaptureLink { onCaptureLink(url) } else { onCapture() }
                            },
                            onDismiss: {
                                dismissUnifiedSearchAndKeyboard()
                            },
                            composerQuery: $unifiedSearchQuery,
                            composerFocusBinding: $unifiedSearchFocused,
                            onComposerClear: {
                                unifiedSearchQuery = ""
                                cancelUnifiedAI()
                                if unifiedChatTurns.isEmpty {
                                    unifiedAIState = .idle
                                }
                            },
                            onComposerAskSavvy: {
                                triggerUnifiedSavvyAI(for: unifiedSearchQuery)
                            },
                            savedThreads: savedChatThreads,
                            onOpenHistory: {
                                withAnimation(moseyGlassAnimation) {
                                    isShowingChatHistoryList = true
                                }
                            },
                            onSelectHistoryThread: { thread in
                                selectSavedChatThread(thread)
                            }
                        )
                    }
                } else if destination == .saved {
                    LiveSavedV2ToolsUpwardSheet(
                        selectedCity: cityFilter,
                        selectedStatus: statusFilter,
                        selectedCategory: savedCategory,
                        pendingReviewCount: pendingReviewCount,
                        onSelectCity: { selectCityFilter($0) },
                        onSelectStatus: { statusFilter = $0 },
                        onSelectCategory: { savedCategory = $0 },
                        onResetFilters: { clearFilters() },
                        onPasteLinkFromClipboard: handleSavedPasteLinkTap,
                        onCapturePhotoOrManual: {
                            withAnimation(moseyGlassAnimation) { bottomDockMode.dismiss() }
                            onCapture()
                        },
                        onOpenReviewInbox: {
                            withAnimation(moseyGlassAnimation) { bottomDockMode.dismiss() }
                            reviewInboxPresented = true
                        }
                    )
                } else if destination == .map {
                    LiveMapUpwardGlassSheet(
                        mode: .primary,
                        savedOnly: exploreState.savedOnly,
                        selectedStatus: statusFilter,
                        selectedCategory: savedCategory,
                        showsHeatZones: $showsHeatZones,
                        onSelectSavedOnly: { exploreState.setSavedOnly($0) },
                        onSelectStatus: { statusFilter = $0 },
                        onSelectCategory: { savedCategory = $0 },
                        onResetFilters: {
                            exploreState.setSavedOnly(false)
                            statusFilter = nil
                            savedCategory = nil
                            showsHeatZones = true
                        },
                        onPasteLinkFromClipboard: handleSavedPasteLinkTap,
                        onCapturePhotoOrManual: {
                            withAnimation(moseyGlassAnimation) { bottomDockMode.dismiss() }
                            onCapture()
                        }
                    )
                } else {
                    LiveJourneyMenuListSheet(
                        activeSubmode: journeySubmode,
                        unlockedCityCount: moseyBadges.filter(\.isUnlocked).count,
                        pendingReviewCount: pendingReviewCount,
                        onSelectMosey: {
                            withAnimation(moseyGlassAnimation) {
                                journeySubmode = .mosey
                                moseySegment = .timeline
                                bottomDockMode.dismiss()
                            }
                        },
                        onSelectTrips: {
                            withAnimation(moseyGlassAnimation) {
                                journeySubmode = .trips
                                bottomDockMode.dismiss()
                            }
                        },
                        onQuickCheckInToday: {
                            withAnimation(moseyGlassAnimation) { bottomDockMode.dismiss() }
                            journeySubmode = .mosey
                            moseyShowCheckInSheet = true
                        },
                        onOpenCityPassport: {
                            withAnimation(moseyGlassAnimation) {
                                journeySubmode = .mosey
                                moseySegment = .badges
                                bottomDockMode.dismiss()
                            }
                        },
                        onAddOrManageTrips: {
                            withAnimation(moseyGlassAnimation) { bottomDockMode.dismiss() }
                            if mapVM.places.isEmpty {
                                onCapture()
                            } else {
                                teamPresented = true
                            }
                        }
                    )
                }
            }
            .id("\(destination.key)-\(bottomDockMode.rawValue)")
            .padding(.top, showsLargeChat ? 12 : 0)
            .padding(.horizontal, showsLargeChat ? 12 : 14)
            .padding(.bottom, bottomDockMode == .primary ? 10 : 10)
            .frame(maxWidth: .infinity, maxHeight: showsLargeChat ? .infinity : nil, alignment: .bottom)
            .transition(LiveUpwardGlassSheet<EmptyView>.upwardTransition(reduceMotion: reduceMotion))
        }
        .onChange(of: bottomOverlayBlocked) { _, blocked in
            guard blocked else { return }
            if LivePlanningModalStateGate.shouldDismissUnifiedAISheetOnBottomOverlayBlock(
                bottomOverlayBlocked: blocked,
                unifiedAISheetPresented: isUnifiedAISheetPresented
            ) {
                dismissUnifiedSearchAndKeyboard()
            } else if bottomDockMode != .collapsed {
                withAnimation(moseyGlassAnimation) {
                    bottomDockMode.dismiss()
                }
            }
        }
    }

    private struct DockConfiguration {
        let collapsedTabIcon: String
        let secondaryIcon: String
        let secondaryLabel: String
        let secondaryExpandedTitle: String
        let secondaryHasIndicator: Bool
        let secondaryID: String
        let secondaryExpandedID: String
        let dockID: String
    }

    private var activeDockConfiguration: DockConfiguration {
        switch destination {
        case .saved:
            return DockConfiguration(
                collapsedTabIcon: "bookmark.fill",
                secondaryIcon: "slider.horizontal.3",
                secondaryLabel: copy("Saved tools & capture", "收藏工具與新增"),
                secondaryExpandedTitle: copy("Saved tools", "收藏工具"),
                secondaryHasIndicator: activeSavedFilterCount > 0 || pendingReviewCount > 0,
                secondaryID: "live.library.add",
                secondaryExpandedID: "live.saved.dock.tools.expanded",
                dockID: "live.saved.dock"
            )
        case .map:
            return DockConfiguration(
                collapsedTabIcon: "map.fill",
                secondaryIcon: "slider.horizontal.3",
                secondaryLabel: copy("Map tools & filters", "地圖工具與篩選"),
                secondaryExpandedTitle: activeMapFilterCount > 0
                    ? copy("Map filter · \(activeMapFilterCount)", "地圖篩選 · \(activeMapFilterCount)")
                    : copy("Map tools", "地圖工具"),
                secondaryHasIndicator: activeMapFilterCount > 0,
                secondaryID: "live.map.dock.filter",
                secondaryExpandedID: "live.map.dock.filter.expanded",
                dockID: "live.map.dock"
            )
        case .trips, .mosey, .passport:
            return DockConfiguration(
                collapsedTabIcon: "suitcase.fill",
                secondaryIcon: "slider.horizontal.3",
                secondaryLabel: copy("Journey menu", "旅程選單"),
                secondaryExpandedTitle: copy("Journey menu", "旅程選單"),
                secondaryHasIndicator: pendingReviewCount > 0 || moseyActiveBadge != nil,
                secondaryID: "live.trips.dock.ai",
                secondaryExpandedID: "live.trips.dock.ai.expanded",
                dockID: "live.trips.dock"
            )
        }
    }

    private var dockAvatarMood: SavvyCompanionMood {
        if unifiedAIState.isThinking { return .thinking }
        if unifiedAIState.isFailed { return .confused }
        if dockRecentlySavedCelebration { return .happy }
        if isUnifiedAISheetPresented || bottomDockMode == .primary {
            if unifiedAIState.isAnswered { return .happy }
            if !unifiedSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .searching
            }
            return .listening
        }
        return .idle
    }

    private var dock: some View {
        let cfg = activeDockConfiguration
        return LiveExpandableBottomDock(
            mode: $bottomDockMode,
            collapsedTabIcon: cfg.collapsedTabIcon,
            primaryIcon: "",
            primaryAvatarMood: dockAvatarMood,
            primaryBadgeSymbol: nil,
            primaryLabel: copy("Savvy Trip Planner", "Savvy 行程規劃夥伴"),
            primaryExpandedTitle: copy("Search & Trip Planner", "搜尋與行程規劃"),
            primaryExpandedSubtitle: nil,
            primaryHasIndicator: false,
            primaryID: "live.ai.open",
            primaryExpandedID: "live.searchAI.bar",
            secondaryIcon: cfg.secondaryIcon,
            secondaryLabel: cfg.secondaryLabel,
            secondaryExpandedTitle: cfg.secondaryExpandedTitle,
            secondaryHasIndicator: cfg.secondaryHasIndicator,
            secondaryID: cfg.secondaryID,
            secondaryExpandedID: cfg.secondaryExpandedID,
            dockID: cfg.dockID,
            hidesSecondaryWhenPrimaryExpanded: true,
            usesLightPrimaryExpandedSurface: true,
            onPrimaryTap: {
                if settingsEarExpanded {
                    withAnimation(LiveTopRightSettingsEar.transitionAnimation(expanding: false, reduceMotion: reduceMotion)) {
                        settingsEarExpanded = false
                    }
                }
                if bottomDockMode != .collapsed {
                    withAnimation(moseyGlassAnimation) {
                        bottomDockMode.dismiss()
                    }
                }
                isUnifiedAIChatExpanded = LiveUnifiedSearchSheetRouter.shouldOpenDirectlyIntoChat(
                    existingTurnCount: unifiedChatTurns.count,
                    isThinking: unifiedAIState.isThinking
                )
                isUnifiedAISheetPresented = true
            },
            onBeforeToggle: {
                moseyQuickCheckInError = nil
                if settingsEarExpanded {
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : LiveTopRightSettingsEar.earSpring) {
                        settingsEarExpanded = false
                    }
                }
            },
            onBeforeCollapse: {
                dismissUnifiedSearchAndKeyboard()
            },
            collapsedTabs: {
                bottomTabPill
            },
            primaryExpandedContent: { _ in
                LiveUnifiedBottomSearchBar(
                    query: $unifiedSearchQuery,
                    aiState: unifiedAIState,
                    focusBinding: $unifiedSearchFocused,
                    onClear: {
                        unifiedSearchQuery = ""
                        cancelUnifiedAI()
                        if unifiedChatTurns.isEmpty {
                            unifiedAIState = .idle
                        }
                    },
                    onAskSavvy: {
                        triggerUnifiedSavvyAI(for: unifiedSearchQuery)
                    },
                    onStopAI: {
                        cancelUnifiedAI()
                    },
                    onDismiss: {
                        dismissUnifiedSearchAndKeyboard()
                    }
                )
            }
        )
    }

    @ViewBuilder private func placeCard(_ pin: LiveMapPlace) -> some View {
        let isCanonicalDiscovery = pin.origin == .publicPost && pin.id.hasPrefix("canonical:")
        let key = LivePublicDiscoveryVenueKey(savedPlace: pin.place)
        let owned = (pin.origin == .saved || isCanonicalDiscovery)
            ? (mapVM.places.first(where: { $0.id == pin.place.id }) ?? key.flatMap { key in
                mapVM.places.first { LivePublicDiscoveryVenueKey(savedPlace: $0) == key }
            })
            : key.flatMap { key in
                mapVM.places.first { LivePublicDiscoveryVenueKey(savedPlace: $0) == key }
            }
        let detailPin: LiveMapPlace = {
            guard pin.origin != .publicPost, let owned else { return pin }
            var current = LiveMapPlace.savedDetail(owned)
            current.nativeMapItem = pin.nativeMapItem
            return current
        }()
        let resolvedDetailPin: LiveMapPlace = {
            guard isCanonicalDiscovery, let owned else { return detailPin }
            return LiveMapPlace.savedDetail(owned)
        }()
        if pin.origin == .publicPost,
           let venue = discovery.page?.venues.first(where: { "public:\($0.id)" == pin.id }) {
            LivePublicDiscoveryDetail(venue: venue, ownerSubject: ownerSubject, sessionGeneration: sessionGeneration,
                alreadySaved: owned != nil,
                isSaving: savingPinID != nil, saveError: saveError,
                onSave: { save(pin) }, onDirections: {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: pin.coordinate))
                    item.name = pin.place.name
                    item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                }, onClose: { selected = nil }, discoveryExpiresAt: discovery.page?.expiresAt,
                onGuideDestination: { target in
                    guard sessionIsCurrent, scenePhase == .active else { return }
                    pendingGuideDestination = target
                    selected = nil
                }, canReadPost: { post in
                    guard sessionIsCurrent, scenePhase == .active,
                          selected?.id == pin.id, let page = discovery.page,
                          Date() < page.expiresAt else { return false }
                    return page.venues.first(where: { $0.id == venue.id })?.posts.contains(post) == true
                }, initialPlatformFilter: exploreState.sourceFilter.socialPlatformKey)
        } else if pin.origin != .publicPost || isCanonicalDiscovery {
          let matchedPublicVenue: LivePublicDiscoveryVenue? = key.flatMap { venueKey in
              discovery.page?.venues.first {
                  LivePublicDiscoveryVenueKey(provider: $0.place.provider, id: $0.place.providerPlaceID) == venueKey
              }
          }
          LivePlaceDetail(
            pin: resolvedDetailPin, isSaving: savingPinID != nil, saveError: saveError,
            ownerSubject: ownerSubject, sessionGeneration: sessionGeneration,
            publicVenue: matchedPublicVenue,
            onSave: owned != nil || pin.confirmationCandidate == nil ? nil : { save(pin) },
            onShowOnMap: destination == .map ? nil : {
                guard sessionIsCurrent else { return }
                selected = nil
                if pin.origin == .search { searchPin = pin }
                destination = .map
                let region = MKCoordinateRegion(center: pin.coordinate, span: .init(latitudeDelta: 0.008, longitudeDelta: 0.010))
                camera = .region(region)
                searchRegion = region
            },
            onDirections: {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: pin.coordinate))
                item.name = pin.place.name
                item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
            },
            onAddToOuting: nil,
            canAddToOuting: false,
            onClose: { selected = nil },
            onChangeVisitStatus: owned.map { place in
                { status in updateVisitStatus(status, placeID: place.id) }
            },
            onSaveNote: owned.map { place in
                { note in try await updatePlaceNote(note, placeID: place.id) }
            },
            onUpdatePlace: owned != nil ? { updated in
                try await updateSavedPlace(updated)
            } : nil,
            onDeletePlace: owned.map { savedPlace in
                { try await deleteSavedPlace(savedPlace) }
            },
            editableLists: mapVM.collaborativeLists.filter(\.canEdit),
            onCreateList: owned != nil ? { title in
                mapVM.createCollaborativeList(title: title, note: nil)
            } : nil,
            onAddPlaceToList: owned.map { savedPlace in
                { listID in try mapVM.addPlace(savedPlace, toListID: listID) }
            }
        )
        }
    }

    private func updateSavedPlace(_ updated: Place) async throws {
        guard sessionIsCurrent, scenePhase == .active else {
            throw ReviewCandidateError.signInRequired
        }
        while let pending = saveOperation {
            _ = await pending.value
        }
        guard sessionIsCurrent, scenePhase == .active else {
            throw ReviewCandidateError.signInRequired
        }
        let pinID = "saved:\(updated.id.uuidString)"
        savingPinID = pinID
        saveError = nil
        var capturedError: Error?
        let operation = Task { @MainActor in
            defer { savingPinID = nil; saveOperation = nil }
            do {
                try Task.checkCancellation()
                guard sessionIsCurrent else { throw ReviewCandidateError.signInRequired }
                try await mapVM.updatePlace(updated)
                guard !Task.isCancelled, sessionIsCurrent,
                      let currentSelected = selected,
                      currentSelected.place.id == updated.id || currentSelected.place.matches(updated),
                      let saved = mapVM.places.first(where: { $0.id == updated.id }) else { return }
                var projection = LiveMapPlace.savedDetail(saved)
                projection.nativeMapItem = currentSelected.nativeMapItem
                selected = projection
            } catch {
                capturedError = error
            }
        }
        saveOperation = operation
        await operation.value
        if let capturedError {
            throw capturedError
        }
    }

    private func deleteSavedPlace(_ place: Place) async throws {
        guard sessionIsCurrent, scenePhase == .active else {
            throw ReviewCandidateError.signInRequired
        }
        while let pending = saveOperation {
            _ = await pending.value
        }
        guard sessionIsCurrent, scenePhase == .active else {
            throw ReviewCandidateError.signInRequired
        }
        let pinID = "saved:\(place.id.uuidString)"
        savingPinID = pinID
        saveError = nil
        var capturedError: Error?
        let operation = Task { @MainActor in
            defer { savingPinID = nil; saveOperation = nil }
            do {
                try Task.checkCancellation()
                guard sessionIsCurrent else { throw ReviewCandidateError.signInRequired }
                try await mapVM.deletePlace(place)
                guard !Task.isCancelled, sessionIsCurrent else { return }
                if let currentSelected = selected,
                   currentSelected.place.id == place.id || currentSelected.place.matches(place) {
                    selected = nil
                }
            } catch {
                capturedError = error
            }
        }
        saveOperation = operation
        await operation.value
        if let capturedError {
            throw capturedError
        }
    }

    private func updatePlaceNote(_ note: String?, placeID: UUID) async throws {
        guard sessionIsCurrent, scenePhase == .active else {
            throw ReviewCandidateError.signInRequired
        }
        while let pending = saveOperation {
            _ = await pending.value
        }
        guard sessionIsCurrent, scenePhase == .active else {
            throw ReviewCandidateError.signInRequired
        }
        guard var place = mapVM.places.first(where: { $0.id == placeID }) else {
            throw CancellationError()
        }
        let normalized = LivePlaceNotePersistence.normalize(note)
        guard LivePlaceNotePersistence.normalize(place.note) != normalized else { return }
        place.note = normalized
        let pinID = "saved:\(placeID.uuidString)"
        savingPinID = pinID
        saveError = nil
        var capturedError: Error?
        let operation = Task { @MainActor in
            defer { savingPinID = nil; saveOperation = nil }
            do {
                try Task.checkCancellation()
                guard sessionIsCurrent else { throw ReviewCandidateError.signInRequired }
                try await mapVM.updatePlace(place)
                guard !Task.isCancelled, sessionIsCurrent, selected?.id == pinID,
                      let saved = mapVM.places.first(where: { $0.id == placeID }) else { return }
                var projection = LiveMapPlace.savedDetail(saved)
                projection.nativeMapItem = selected?.nativeMapItem
                selected = projection
            } catch {
                capturedError = error
            }
        }
        saveOperation = operation
        await operation.value
        if let capturedError {
            throw capturedError
        }
    }

    private func checkInToday(place: Place, note: String?) async throws {
        guard sessionIsCurrent, scenePhase == .active else {
            throw ReviewCandidateError.signInRequired
        }
        while let pending = saveOperation {
            _ = await pending.value
        }
        guard sessionIsCurrent, scenePhase == .active else {
            throw ReviewCandidateError.signInRequired
        }
        guard var updated = mapVM.places.first(where: { $0.id == place.id }) else {
            throw CancellationError()
        }
        updated.status = .visited
        if let cleanNote = LivePlaceNotePersistence.normalize(note) {
            let legacy = LivePlaceNotePersistence.split(rawNote: updated.note).legacyMetadata
            updated.note = LivePlaceNotePersistence.recombine(
                personalNote: cleanNote,
                preservingLegacyMetadata: legacy
            )
        }
        let pinID = "saved:\(updated.id.uuidString)"
        savingPinID = pinID
        saveError = nil
        var capturedError: Error?
        let operation = Task { @MainActor in
            defer { savingPinID = nil; saveOperation = nil }
            do {
                try Task.checkCancellation()
                guard sessionIsCurrent else { throw ReviewCandidateError.signInRequired }
                try await mapVM.updatePlace(updated)
                SaveVisitDateStore.shared.recordVisit(for: updated.id, at: Date(), ownerSubject: ownerSubject)
            } catch {
                capturedError = error
            }
        }
        saveOperation = operation
        await operation.value
        if let capturedError {
            throw capturedError
        }
    }

    private func updateVisitStatus(_ status: PlaceStatus, placeID: UUID) {
        guard sessionIsCurrent, scenePhase == .active, savingPinID == nil,
              let pin = selected, pin.origin == .saved, pin.place.id == placeID,
              var place = mapVM.places.first(where: { $0.id == placeID }),
              place.status != status else { return }
        place.status = status
        savingPinID = pin.id
        saveError = nil
        saveOperation = Task { @MainActor in
            defer { savingPinID = nil; saveOperation = nil }
            do {
                try Task.checkCancellation()
                guard sessionIsCurrent else { throw ReviewCandidateError.signInRequired }
                try await mapVM.updatePlace(place)
                if status == .visited {
                    SaveVisitDateStore.shared.recordVisit(for: placeID, at: Date(), ownerSubject: ownerSubject)
                }
                guard !Task.isCancelled, sessionIsCurrent, selected?.id == pin.id,
                      let saved = mapVM.places.first(where: { $0.id == placeID }) else { return }
                var projection = LiveMapPlace.savedDetail(saved)
                projection.nativeMapItem = pin.nativeMapItem
                selected = projection
            } catch {
                guard !Task.isCancelled, sessionIsCurrent, selected?.id == pin.id else { return }
                saveError = error.localizedDescription
            }
        }
    }

    private func save(_ pin: LiveMapPlace) {
        guard sessionIsCurrent, savingPinID == nil,
              let candidate = pin.confirmationCandidate else { return }
        savingPinID = pin.id; saveError = nil
        saveOperation = Task { @MainActor in
            defer { savingPinID = nil; saveOperation = nil }
            do {
                try Task.checkCancellation()
                guard sessionIsCurrent else { throw ReviewCandidateError.signInRequired }
                let place = try await LiveMapConfirmation.save(candidate, using: mapVM,
                    ownerSubject: ownerSubject, sessionGeneration: sessionGeneration)
                guard !Task.isCancelled, sessionIsCurrent, selected?.id == pin.id else { return }
                searchPin = nil
                var projection = LiveMapPlace.saved(place)
                projection?.nativeMapItem = pin.nativeMapItem
                selected = projection
            } catch {
                guard !Task.isCancelled, sessionIsCurrent, selected?.id == pin.id else { return }
                if case ReviewCandidateError.alreadySavedMapStamp = error,
                   let existing = pin.existingSavedProjection(in: mapVM.places) {
                    searchPin = nil
                    selected = existing
                } else {
                    saveError = error.localizedDescription
                }
            }
        }
    }

    private func finishPlaceDismissal() {
        if flushPendingProPaywallIfReady() { return }
        if let target = pendingGuideDestination {
            pendingGuideDestination = nil
            guard sessionIsCurrent, scenePhase == .active else { return }
            destination = .map
            switch target {
            case .list(let id): guideListToOpen = id
            case .manageLists: teamPresented = true
            }
            let wasRefreshingOuting = shouldRefreshOuting
            exploreState.openTripList()
            if wasRefreshingOuting, let id = guideListToOpen {
                guideListToOpen = nil
                performOutingAction { await outing.selectList(id) }
            }
            return
        }
    }

    private var teamSheet: some View {
        NavigationStack {
            Form {
                Section(copy("Shared lists", "共同清單")) {
                    ForEach(outing.lists) { list in
                        Button {
                            teamPresented = false
                            openTripListOnMap(list.id)
                        } label: { HStack { Text(list.title); Spacer(); Text(copy("\(list.itemCount) places", "\(list.itemCount) 個地點")).foregroundStyle(.secondary) } }
                    }
                    if outing.isLoading { ProgressView() }
                    if let error = outing.error { Text(copy("Couldn’t complete this outing action. Try again.", error)).foregroundStyle(DateTheme.coral) }
                    if let notice = outing.notice { Text(copy("Your change was submitted. Reload the shared list to confirm it.", notice)).foregroundStyle(.secondary) }
                    if outing.error != nil || outing.notice != nil {
                        Button(copy("Reload shared list", "重新讀取共同清單")) { performOutingAction { await outing.refresh() } }
                            .disabled(outing.isLoading || outing.isWorking)
                    }
                }.listRowBackground(DateTheme.ink.opacity(0.04))
                if outing.selectedListID != nil {
                    Section(copy("Members", "已加入成員")) {
                        ForEach(outing.members) { member in
                            Label(member.displayName, systemImage: member.role == .owner ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                        }
                        if outing.canInviteSelected {
                            Button(copy("Create an invite", "產生共同加店邀請")) { performOutingAction { await outing.makeInvite() } }.disabled(outing.isWorking)
                        }
                        if let url = outing.shareURL { ShareLink(copy("Share invite link", "分享邀請連結"), item: url) }
                    }.listRowBackground(DateTheme.ink.opacity(0.04))
                }
                Section(copy("Create a shared list", "建立新的出遊清單")) {
                    TextField(copy("For example: Saturday afternoon", "例如：週六下午"), text: $newListTitle)
                    Button(copy("Create list", "建立清單")) { performOutingAction { await outing.createList(title: newListTitle) } }
                        .disabled(newListTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || outing.isWorking)
                }.listRowBackground(DateTheme.ink.opacity(0.04))
                Section(copy("Join with an invite code", "用朋友給的邀請碼加入")) {
                    TextField(copy("Invite code", "邀請碼"), text: $joinCode).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(copy("Join list", "加入清單")) { performOutingAction { await outing.join(code: joinCode) } }
                        .disabled(joinCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || outing.isWorking)
                }.listRowBackground(DateTheme.ink.opacity(0.04))
                Text(copy("Places sync to the shared list. You arrange this route; it does not cast votes for friends.", "共同清單會同步地點；此版本由你安排路線，不會代替朋友投票。"))
                    .font(.caption).foregroundStyle(.secondary)
            }.scrollContentBackground(.hidden)
                .toolbarBackground(.hidden, for: .navigationBar)
                .navigationTitle(copy("Plan together", "一起出遊")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(copy("Done", "完成")) { teamPresented = false } } }
        }.tint(DateTheme.blue).foregroundStyle(DateTheme.ink)
    }

    private func venueRow(name: String, address: String, symbol: String, suffix: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 21)).frame(width: 42, height: 42)
                .background(DateTheme.soft, in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text(address).font(.system(size: 11)).foregroundStyle(DateTheme.muted).lineLimit(2)
                Text(suffix).font(.system(size: 10)).foregroundStyle(DateTheme.muted)
            }
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .padding(10).background(DateTheme.surface, in: RoundedRectangle(cornerRadius: 17))
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }

    private func toggleStop(_ id: String) {
        guard !plan.started, !plan.isLoading else { return }
        if selectedStops.contains(id) { selectedStops.removeAll { $0 == id } }
        else if selectedStops.count < 6 { selectedStops.append(id) }
    }

}

@MainActor
struct LiveGuidePanel: View {
    let title: String
    @ObservedObject var plan: LiveRoutePlan
    let onManage: () -> Void
    let onSelect: (LiveMapPlace) -> Void
    @Environment(\.appLanguageSettings) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer()
                Button(action: onManage) {
                    Image(systemName: "person.2").frame(width: 44, height: 44)
                }.savvyPressFeedback()
                    .accessibilityLabel(language.localized(english: "Shared lists and members", traditionalChinese: "共同清單與成員"))
                    .accessibilityIdentifier("live.team")
            }
            LiveGuideTimeline(plan: plan, onSelect: onSelect)
        }
    }
}

@MainActor
struct LiveGuideTimeline: View {
    @ObservedObject var plan: LiveRoutePlan
    let onSelect: (LiveMapPlace) -> Void
    @Environment(\.appLanguageSettings) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SAV-E GUIDE").font(.caption.weight(.bold)).tracking(1)
                Spacer()
                if !plan.started {
                    DatePicker(copy("Departure", "出發"), selection: $plan.beginsAt, displayedComponents: .hourAndMinute)
                        .labelsHidden().accessibilityLabel(copy("Departure time", "出發時間"))
                    Button(copy("Replan", "重排")) { plan.cancel() }.frame(minHeight: 44)
                } else {
                    Text(copy("\(min(plan.currentIndex + 1, plan.stops.count)) of \(plan.stops.count)",
                              "第 \(min(plan.currentIndex + 1, plan.stops.count))／\(plan.stops.count) 站"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(DateTheme.blue)
                }
            }
            Text(copy("Walking routes · \(plan.dwellMinutes) min at each place · budget unconfirmed",
                      "步行路線 · 每站預留 \(plan.dwellMinutes) 分 · 預算待確認"))
                .font(.caption).foregroundStyle(DateTheme.muted).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(plan.stops.enumerated()), id: \.element.id) { index, pin in
                        Button { onSelect(pin) } label: {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(spacing: 6) {
                                    Text(plan.arrival(at: index), style: .time).font(.caption.weight(.semibold))
                                    ZStack {
                                        Circle().fill(plan.started && index == plan.currentIndex ? DateTheme.action : DateTheme.soft)
                                        if plan.started && index < plan.currentIndex { Image(systemName: "checkmark") }
                                        else { Text("\(index + 1)") }
                                    }
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(plan.started && index == plan.currentIndex ? DateTheme.actionInk : DateTheme.blue)
                                    .frame(width: 28, height: 28)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(pin.place.name).font(.subheadline.weight(.semibold)).foregroundStyle(DateTheme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(LivePlaceAddress.display(pin.place.address)).font(.caption).foregroundStyle(DateTheme.muted).lineLimit(2)
                                    if index > 0, plan.routes.indices.contains(index - 1) {
                                        Label(copy("About \(Int(ceil(plan.routes[index - 1].expectedTravelTime / 60))) min walk",
                                                   "步行約 \(Int(ceil(plan.routes[index - 1].expectedTravelTime / 60))) 分鐘"), systemImage: "figure.walk")
                                            .font(.caption).foregroundStyle(DateTheme.muted)
                                    }
                                    if plan.started && index == plan.currentIndex {
                                        Text(copy("Current stop", "目前這站")).font(.caption.weight(.semibold)).foregroundStyle(DateTheme.blue)
                                    }
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(DateTheme.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                            .background(DateTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(DateTheme.blue.opacity(plan.started && index == plan.currentIndex ? 0.6 : 0.08)))
                            .contentShape(Rectangle())
                        }.savvyPressFeedback().disabled(!plan.isAccessValidated)
                    }
                }
            }.scrollIndicators(.hidden)
            if !plan.started {
                DemoPrimaryButton(title: copy("Start this outing", "開始照行程走"), enabled: plan.isAccessValidated) { plan.start() }
            } else if plan.stops.indices.contains(plan.currentIndex) {
                DemoPrimaryButton(title: copy("Finish stop · \(plan.stops[plan.currentIndex].place.name)",
                                              "完成這站 · \(plan.stops[plan.currentIndex].place.name)"), enabled: plan.isAccessValidated) { plan.advance() }
            } else {
                Label(copy("Outing complete", "這次行程已走完"), systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(DateTheme.blue)
            }
            Text(copy("Progress is manual. Your visited places stay unchanged.", "手動記錄這次進度，不會更改地點的去過紀錄。"))
                .font(.caption).foregroundStyle(DateTheme.muted).fixedSize(horizontal: false, vertical: true)
        }.foregroundStyle(DateTheme.ink)
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }
}

/// In-memory only: owned by the current account root, never persisted or shared.
@MainActor
final class LiveMapSearchModel: ObservableObject {
    enum Failure { case empty, unavailable }
    @Published var query = ""
    @Published private(set) var values: [LiveMapPlace] = []
    @Published private(set) var searching = false
    @Published private(set) var failure: Failure?
    @Published private(set) var recent: [String] = []
    private var requestedQuery: String?
    private var generation = 0
    private var request: MKLocalSearch?
    private var operation: Task<Void, Never>?
    private let lookup: ((String, MKCoordinateRegion) async throws -> [LiveMapPlace])?

    init(lookup: ((String, MKCoordinateRegion) async throws -> [LiveMapPlace])? = nil) {
        self.lookup = lookup
    }

    func queryChanged(region: MKCoordinateRegion) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != requestedQuery else { return }
        cancel()
        values = []; failure = nil
        requestedQuery = text
        guard text.count >= 2 else { return }
        search(text, region: region, debounce: true)
    }

    func submit(_ text: String? = nil, region: MKCoordinateRegion) {
        if let text { query = text }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { queryChanged(region: region); return }
        remember(text)
        search(text, region: region, debounce: false)
    }

    func rememberSelection() { remember(query) }
    func clearRecent() { recent = [] }
    func reset() {
        cancel(); query = ""; values = []; failure = nil; recent = []; requestedQuery = nil
    }
    func cancel() {
        generation &+= 1
        operation?.cancel(); request?.cancel()
        operation = nil; request = nil; searching = false
    }
    func suspend() {
        let wasSearching = searching
        cancel()
        if wasSearching { requestedQuery = nil }
    }
    func resume(region: MKCoordinateRegion) {
        if requestedQuery == nil { queryChanged(region: region) }
    }
    private func remember(_ value: String) {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        recent.removeAll { $0.caseInsensitiveCompare(value) == .orderedSame }
        recent.insert(value, at: 0)
        recent = Array(recent.prefix(6))
    }
    private func search(_ text: String, region: MKCoordinateRegion, debounce: Bool) {
        cancel(); values = []; failure = nil; searching = true; requestedQuery = text
        let ticket = generation
        operation = Task { [weak self] in
            do {
                if debounce { try await Task.sleep(for: .milliseconds(350)) }
                guard let self, !Task.isCancelled, self.generation == ticket else { return }
                let results: [LiveMapPlace]
                if let lookup = self.lookup {
                    results = try await lookup(text, region)
                } else {
                    let input = MKLocalSearch.Request()
                    input.naturalLanguageQuery = text; input.region = region
                    let request = MKLocalSearch(request: input)
                    self.request = request
                    results = try await request.start().mapItems.compactMap(LiveMapPlace.search)
                }
                guard !Task.isCancelled, self.generation == ticket else { return }
                self.values = results
                self.failure = results.isEmpty ? .empty : nil
                self.searching = false; self.request = nil; self.operation = nil
            } catch {
                guard let self, !Task.isCancelled, self.generation == ticket else { return }
                self.failure = .unavailable
                self.searching = false; self.request = nil; self.operation = nil
            }
        }
    }
}

@MainActor
struct LiveMapSearch: View {
    @ObservedObject var model: LiveMapSearchModel
    let region: MKCoordinateRegion
    @Binding var detent: PresentationDetent
    let onPick: (LiveMapPlace) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguageSettings) private var language
    private var isEmpty: Bool { model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                if isEmpty { initialContent }
                else if model.searching {
                    HStack(spacing: 12) {
                        SavvyLoadingCloud().frame(width: 56, height: 38)
                        Text(copy("Searching…", "搜尋中…"))
                    }.listRowBackground(DateTheme.ink.opacity(0.04))
                        .accessibilityIdentifier("live.map.search.loading")
                } else if let failure = model.failure {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(failure == .empty
                             ? copy("No matching places. Try another name or address.", "沒有找到對應地點，可換個店名或地址。")
                             : copy("Search is unavailable right now. Try again.", "目前無法完成搜尋，請稍後重試。"))
                        if failure == .unavailable {
                            Button(copy("Try again", "重試")) { submit() }
                                .frame(minHeight: 44).accessibilityIdentifier("live.map.search.retry")
                        }
                    }.foregroundStyle(DateTheme.muted).listRowBackground(DateTheme.ink.opacity(0.04))
                        .accessibilityIdentifier("live.map.search.message")
                } else if model.values.isEmpty {
                    Text(copy("Keep typing, or press Search.", "繼續輸入，或按搜尋。"))
                        .foregroundStyle(DateTheme.muted).listRowBackground(Color.clear)
                }
                ForEach(model.values) { pin in
                    Button {
                        model.rememberSelection(); onPick(pin); dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "mappin.circle.fill").foregroundStyle(DateTheme.blue)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(pin.place.name).font(.headline)
                                Text(LivePlaceAddress.display(pin.place.address)).font(.caption).foregroundStyle(DateTheme.muted)
                                Text(copy("View on map", "在地圖查看")).font(.caption2)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(DateTheme.muted)
                        }.padding(.vertical, 7).contentShape(Rectangle())
                    }.savvyPressFeedback().listRowBackground(DateTheme.ink.opacity(0.04))
                        .accessibilityIdentifier("live.map.search.result." + pin.id)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .toolbarBackground(.hidden, for: .navigationBar)
            .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: copy("Search places or addresses", "搜尋地點或地址"))
            .modifier(LiveSearchToolbarVisibility())
            .onChange(of: model.query) { _, _ in model.queryChanged(region: region) }
            .onSubmit(of: .search) { submit() }
            .navigationTitle(copy("Search map", "搜尋地圖")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) {
                Button(copy("Done", "完成")) { dismiss() }.accessibilityIdentifier("live.map.search.close")
            } }
        }.tint(DateTheme.blue).foregroundStyle(DateTheme.ink)
            .savvyInputFeedback()
            .onAppear { model.resume(region: region) }
            .onDisappear { model.suspend() }
    }

    @ViewBuilder private var initialContent: some View {
        Section {
            HStack(spacing: 12) {
                nearby("Food", "美食", symbol: "fork.knife", id: "food")
                nearby("Coffee", "咖啡", symbol: "cup.and.saucer", id: "coffee")
                nearby("Sights", "景點", symbol: "binoculars", id: "sights")
            }.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
        } header: { Text(copy("Search this map area", "搜尋這個區域")) }
        if !model.recent.isEmpty {
            Section {
                ForEach(model.recent, id: \.self) { text in
                    Button { submit(text) } label: {
                        Label(text, systemImage: "clock").frame(minHeight: 44)
                    }.listRowBackground(DateTheme.ink.opacity(0.04))
                        .accessibilityIdentifier("live.map.search.recent." + text)
                }
            } header: {
                HStack {
                    Text(copy("Recent searches", "最近搜尋"))
                    Spacer()
                    Button(copy("Clear", "清除")) { model.clearRecent() }
                        .frame(minHeight: 44).accessibilityIdentifier("live.map.search.clearRecent")
                }
            }
        }
    }
    private func nearby(_ en: String, _ zh: String, symbol: String, id: String) -> some View {
        Button { submit(copy(en, zh)) } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title3)
                Text(copy(en, zh)).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, minHeight: 70)
                .padding(.vertical, 8).background(DateTheme.soft, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).foregroundStyle(DateTheme.blue)
            .accessibilityIdentifier("live.map.search.nearby." + id)
    }
    private func submit(_ text: String? = nil) {
        detent = .large
        model.submit(text, region: region)
    }
    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }
}
private struct LiveSearchToolbarVisibility: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 17.1, *) {
            content.searchPresentationToolbarBehavior(.avoidHidingContent)
        } else { content }
    }
}

/// One material entry for floating chrome; reading content keeps its opaque surfaces.
/// Leave system sheets on their native Liquid Glass on iOS 26; older
/// systems use an adaptive native material with an opaque accessible fallback.
private struct LivePlaceSheetMaterial: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency { content.presentationBackground(DateTheme.surface) }
        else if #available(iOS 26.0, *) { content }
        else { content.presentationBackground(.regularMaterial) }
    }
}

private struct LiveMapWeatherCard: View {
    let area: PocketCityForecast.Area?
    let forecast: PocketCityForecast.Result?
    @Environment(\.appLanguageSettings) private var language
    @State private var showsForecast = false

    var body: some View {
        TimelineView(.everyMinute) { context in
            let reading = forecast?.current(at: context.date)
            Button { showsForecast = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: reading.map(symbol) ?? "cloud")
                    Text(reading?.celsius.map(degrees) ?? "—")
                        .monospacedDigit()
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(EditsPalette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 10)
                .frame(minWidth: 34, minHeight: 34)
                .background(Color.white.opacity(0.94), in: Capsule())
                .overlay(Capsule().stroke(Color.black.opacity(0.06), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                .contentShape(Capsule())
            }
            .savvyPressFeedback()
            .disabled(reading?.celsius == nil)
            .accessibilityLabel(copy("Weather", "天氣"))
            .accessibilityValue(reading?.celsius.map(degrees) ?? copy("Unavailable", "暫無資料"))
            .accessibilityHint(copy("Shows the hourly forecast", "查看逐小時預報"))
            .accessibilityIdentifier("live.map.weather")
            .popover(isPresented: $showsForecast, arrowEdge: .top) {
                hourlyForecast(at: context.date)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }

    private func hourlyForecast(at now: Date) -> some View {
        let taipeiZone = area.flatMap { value in
            (249...253).contains(value.latitudeTenths) && (1213...1218).contains(value.longitudeTenths)
                ? TimeZone(identifier: "Asia/Taipei") : nil
        }
        let format = Date.FormatStyle(locale: language.locale, timeZone: taipeiZone ?? .autoupdatingCurrent)
            .hour().minute()
        return VStack(alignment: .leading, spacing: 8) {
            Text(copy("Hourly forecast", "逐小時預報")).font(.headline)
            Text(taipeiZone == nil ? copy("Device time", "裝置時間") : copy("Taipei time", "台北時間"))
                .font(.caption).foregroundStyle(DateTheme.muted)
            ForEach(forecast?.upcoming(at: now) ?? []) { hour in
                HStack {
                    Text(hour.time.formatted(format))
                    Spacer()
                    Image(systemName: symbol(hour))
                    Text(hour.celsius.map(degrees) ?? "—").monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
            Link(copy("Data from MET Norway", "資料來源 MET Norway"),
                 destination: URL(string: "https://docs.api.met.no/doc/locationforecast/")!)
                .font(.caption)
        }
        .frame(idealWidth: 220)
        .padding(16)
    }

    private func symbol(_ reading: PocketCityForecast.Reading) -> String {
        if reading.symbol.contains("thunder") { return "cloud.bolt.rain.fill" }
        if reading.symbol.contains("snow") || reading.symbol.contains("sleet") { return "cloud.snow.fill" }
        if reading.symbol.contains("fog") { return "cloud.fog.fill" }
        if reading.symbol.hasPrefix("partlycloudy") {
            return reading.isNight ? "cloud.moon.fill" : "cloud.sun.fill"
        }
        switch PocketCityForecast.weather(for: reading.symbol) {
        case .day: return reading.isNight ? "moon.stars.fill" : "sun.max.fill"
        case .rain: return "cloud.rain.fill"
        case .drizzle: return "cloud.drizzle.fill"
        case .cloudy: return "cloud.fill"
        default: return "cloud"
        }
    }

    private func degrees(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0))))°"
    }

    private func copy(_ english: String, _ chinese: String) -> String {
        language.localized(english: english, traditionalChinese: chinese)
    }
}

private struct LiveMapPanelGlass: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        if reduceTransparency { shape.fill(DateTheme.surface) }
        else if #available(iOS 26.0, *) { Color.clear.glassEffect(.regular, in: shape) }
        else { shape.fill(.regularMaterial) }
    }
}

private struct LiveFloatingGlass<GlassShape: Shape>: ViewModifier {
    let shape: GlassShape
    let tint: Color?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(
                .regular.tint(tint).interactive(!reduceMotion),
                in: shape)
        } else {
            content
                .background(tint ?? DateTheme.soft, in: shape)
                .overlay(shape.stroke(DateTheme.ink.opacity(0.08), lineWidth: 1))
        }
    }
}

extension View {
    func liveFloatingGlass<GlassShape: Shape>(in shape: GlassShape, prominent: Bool = false) -> some View {
        modifier(LiveFloatingGlass(shape: shape, tint: prominent ? DateTheme.action : nil))
    }
}

/// Local clusters stay separate at rest: the merge threshold is below their 12pt gap.
struct LiveFloatingGlassGroup<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    @ViewBuilder
    var body: some View {
        if #available(iOS 26.0, *), !reduceTransparency, !reduceMotion {
            GlassEffectContainer(spacing: 6) { content }
        } else {
            content
        }
    }
}

// MARK: - Build 236 Multi-Turn Conversational Search + Savvy AI Thread

/// Pure, deterministic modal/sheet/selection state-machine gate for `LivePlanningMapRoot` (`INV-F2`).
/// Ensures map selection, bottom overlays, and `.fullScreenCover` Pro Paywall never collide with
/// sibling `.sheet` presentations or leave the canvas locked by an expanded Settings Ear.
enum LivePlanningModalStateGate {
    enum PaywallPresentationAction: Equatable {
        case presentImmediately
        case dismissSiblingSheetsThenPresent
    }

    static func canSelectMapPin(
        isMounted: Bool,
        scenePhaseActive: Bool,
        isMapDestination: Bool,
        searchPresented: Bool,
        teamPresented: Bool,
        reviewInboxPresented: Bool,
        assistantPresented: Bool,
        hasSelectedPlace: Bool,
        unifiedAISheetPresented: Bool,
        proPaywallPresented: Bool
    ) -> Bool {
        isMounted
            && scenePhaseActive
            && isMapDestination
            && !searchPresented
            && !teamPresented
            && !reviewInboxPresented
            && !assistantPresented
            && !hasSelectedPlace
            && !unifiedAISheetPresented
            && !proPaywallPresented
    }

    static func isBottomOverlayBlocked(
        assistantPresented: Bool,
        moseyShowCheckInSheet: Bool,
        hasSelectedPlace: Bool,
        reviewInboxPresented: Bool,
        teamPresented: Bool,
        hasTripsLaunchPlan: Bool,
        unifiedAISheetPresented: Bool,
        proPaywallPresented: Bool
    ) -> Bool {
        assistantPresented
            || moseyShowCheckInSheet
            || hasSelectedPlace
            || reviewInboxPresented
            || teamPresented
            || hasTripsLaunchPlan
            || unifiedAISheetPresented
            || proPaywallPresented
    }

    static func shouldDismissUnifiedAISheetOnBottomOverlayBlock(
        bottomOverlayBlocked: Bool,
        unifiedAISheetPresented: Bool
    ) -> Bool {
        bottomOverlayBlocked && !unifiedAISheetPresented
    }

    static func hasActiveSiblingSheet(
        hasSelectedPlace: Bool,
        searchPresented: Bool,
        teamPresented: Bool,
        reviewInboxPresented: Bool,
        unifiedAISheetPresented: Bool,
        assistantPresented: Bool,
        hasTripsLaunchPlan: Bool
    ) -> Bool {
        hasSelectedPlace
            || searchPresented
            || teamPresented
            || reviewInboxPresented
            || unifiedAISheetPresented
            || assistantPresented
            || hasTripsLaunchPlan
    }

    static func paywallPresentationAction(hasActiveSiblingSheet: Bool) -> PaywallPresentationAction {
        hasActiveSiblingSheet ? .dismissSiblingSheetsThenPresent : .presentImmediately
    }
}

/// One message turn in the unified Bottom Search + Savvy AI multi-turn conversation thread.
struct LiveUnifiedSearchChatTurn: Identifiable, Equatable {
    enum Role: String, Equatable, Sendable {
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    let text: String
    let matchedPlaceIDs: [UUID]
    let groundingPlaces: [LiveAssistantGroundingPlace]
    let taxiCard: LiveGroundedTaxiCard?
    let detectedURL: String?
    let isError: Bool
    let retryQuery: String?
    let isDailyAILimitReached: Bool
    let dailyAILimit: Int?

    init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        matchedPlaceIDs: [UUID] = [],
        groundingPlaces: [LiveAssistantGroundingPlace] = [],
        taxiCard: LiveGroundedTaxiCard? = nil,
        detectedURL: String? = nil,
        isError: Bool = false,
        retryQuery: String? = nil,
        isDailyAILimitReached: Bool = false,
        dailyAILimit: Int? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.matchedPlaceIDs = matchedPlaceIDs
        self.groundingPlaces = groundingPlaces
        self.taxiCard = taxiCard
        self.detectedURL = detectedURL
        self.isError = isError
        self.retryQuery = retryQuery
        self.isDailyAILimitReached = isDailyAILimitReached
        self.dailyAILimit = dailyAILimit
    }

    func toHistoryRecord() -> SavvyAIChatTurnRecord {
        SavvyAIChatTurnRecord(
            id: id,
            role: role == .user ? .user : .assistant,
            text: text,
            matchedPlaceIDs: matchedPlaceIDs,
            groundingPlaces: groundingPlaces.map {
                SavvyAIChatGroundingPlaceRecord(
                    title: $0.title,
                    uri: $0.uri,
                    placeId: $0.placeId
                )
            },
            taxiCard: taxiCard.map {
                SavvyAIChatTaxiCardRecord(
                    placeID: $0.place.id,
                    localName: $0.localName,
                    localAddress: $0.localAddress
                )
            },
            detectedURL: detectedURL,
            isError: isError,
            retryQuery: retryQuery,
            isDailyAILimitReached: isDailyAILimitReached,
            dailyAILimit: dailyAILimit
        )
    }

    init(record: SavvyAIChatTurnRecord, placesByID: [UUID: Place]) {
        self.id = record.id
        self.role = record.role == .user ? .user : .assistant
        self.text = record.text
        self.matchedPlaceIDs = record.matchedPlaceIDs
        self.groundingPlaces = record.groundingPlaces.map {
            LiveAssistantGroundingPlace(
                title: $0.title,
                uri: $0.uri,
                placeId: $0.placeId
            )
        }
        if let taxi = record.taxiCard, let place = placesByID[taxi.placeID] {
            self.taxiCard = LiveGroundedTaxiCard(
                place: place,
                localName: taxi.localName,
                localAddress: taxi.localAddress
            )
        } else {
            self.taxiCard = nil
        }
        self.detectedURL = record.detectedURL
        self.isError = record.isError
        self.retryQuery = record.retryQuery
        self.isDailyAILimitReached = record.isDailyAILimitReached
        self.dailyAILimit = record.dailyAILimit
    }
}

/// Pure, testable multi-turn request builder & response sanitizer for the unified Search + Savvy AI drawer.
/// Sends sanitized multi-turn `history` (`LiveCityDayPlannerAI.sanitizeHistory`) plus real `latitude`, `longitude`,
/// and `openingHours` (`LiveCityDayPlannerAI.extractOpeningHours`) on every saved place.
enum LiveUnifiedSearchConversation {
    static func refinementChips(language: AppLanguage) -> [String] {
        if language == .english {
            return ["Less rushed", "Add walking & browsing", "Swap in cafes", "Keep in one area"]
        }
        return ["不要太趕", "多加散步/逛街", "換成咖啡廳", "集中在同一區"]
    }

    static func historyPayload(from turns: [LiveUnifiedSearchChatTurn]) -> [SaveAssistantHistoryTurn]? {
        let raw = turns
            .filter { !$0.isError }
            .map { SaveAssistantHistoryTurn(role: $0.role.rawValue, text: $0.text) }
        return LiveCityDayPlannerAI.sanitizeHistory(raw)
    }

    static func inferCity(
        query: String,
        activeCity: LiveCityFilter,
        turns: [LiveUnifiedSearchChatTurn]
    ) -> LiveCityFilter {
        if let mentioned = detectMentionedCity(in: query) {
            return mentioned
        }
        if activeCity != .all {
            return activeCity
        }
        for turn in turns.reversed() where turn.role == .user && !turn.isError {
            if let mentioned = detectMentionedCity(in: turn.text) {
                return mentioned
            }
        }
        return .all
    }

    private static func detectMentionedCity(in text: String) -> LiveCityFilter? {
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "臺", with: "台")
        guard !normalized.isEmpty else { return nil }
        return LiveCityFilter.allCases.first { candidate in
            guard candidate != .all else { return false }
            let zh = candidate.displayName(language: .traditionalChinese).replacingOccurrences(of: "臺", with: "台")
            let en = candidate.displayName(language: .english)
            return normalized.localizedStandardContains(zh) || normalized.localizedStandardContains(en)
        }
    }

    /// Expands concise trip-planning quick prompt chips (e.g. `"台北 2 天順路行程"`, `"上海一日散步行程"`)
    /// into the realistic anti-all-eating human-paced itinerary prompt while keeping the user's chat bubble crisp.
    static func resolvedPromptQuery(
        for rawQuery: String,
        city: LiveCityFilter,
        language: AppLanguage
    ) -> String {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard city != .all else { return trimmed }
        switch trimmed {
        case "台北 2 天順路行程", "Taipei 2-day route plan":
            return LiveCityDayPlannerAI.buildPrompt(city: .taipei, dayCount: 2, language: language)
        case "上海一日散步行程", "Shanghai 1-day walking route":
            return LiveCityDayPlannerAI.buildPrompt(city: .shanghai, dayCount: 1, language: language)
        default:
            return trimmed
        }
    }

    static func buildAssistantRequest(
        query: String,
        places: [Place],
        language: AppLanguage,
        activeCity: LiveCityFilter = .all,
        turns: [LiveUnifiedSearchChatTurn]
    ) -> SaveAssistantQueryRequest? {
        let resolvedCity = inferCity(query: query, activeCity: activeCity, turns: turns)
        let history = historyPayload(from: turns)
        let effectiveQuery = resolvedPromptQuery(for: query, city: resolvedCity, language: language)
        return LiveGroundedAssistantClient.buildRequest(
            query: effectiveQuery,
            places: places,
            language: language,
            activeCity: resolvedCity,
            history: history
        )
    }

    static func sanitizeResponse(
        _ response: SaveAssistantQueryResponse,
        query: String,
        places: [Place],
        language: AppLanguage
    ) -> LiveGroundedAssistantReply {
        let fallback = LiveGroundedPlaceAssistant.evaluate(query: query, in: places)
        return LiveGroundedAssistantClient.sanitize(
            response: response,
            against: places,
            language: language,
            fallback: fallback
        )
    }

    static func makeThreadRecord(
        id: UUID,
        existingCreatedAt: Date?,
        turns: [LiveUnifiedSearchChatTurn],
        city: LiveCityFilter,
        now: Date = Date()
    ) -> SavvyAIChatThreadRecord {
        let turnRecords = turns.map { $0.toHistoryRecord() }
        return SavvyAIChatThreadRecord(
            id: id,
            title: SavvyAIChatThreadRecord.derivedTitle(from: turnRecords),
            cityRawValue: city.rawValue,
            createdAt: existingCreatedAt ?? now,
            updatedAt: now,
            turns: turnRecords
        )
    }

    static func restoreTurns(
        from thread: SavvyAIChatThreadRecord,
        places: [Place]
    ) -> [LiveUnifiedSearchChatTurn] {
        let placesByID = Dictionary(uniqueKeysWithValues: places.map { ($0.id, $0) })
        return thread.turns.map { LiveUnifiedSearchChatTurn(record: $0, placesByID: placesByID) }
    }

    static func restoreCity(from thread: SavvyAIChatThreadRecord) -> LiveCityFilter {
        LiveCityFilter(rawValue: thread.cityRawValue) ?? .all
    }
}

/// Pure Edits Monochrome Light large full-height scrollable multi-turn conversation sheet
/// expanding from below the top safe area down to the bottom input pill + refinement chip bar.
/// Uses ONE clean vertical `ScrollView` with `.scrollDismissesKeyboard(.interactively)` and
/// ZERO competing drag gestures on the scroll container so multi-turn history scrolls smoothly.
@MainActor
struct LiveUnifiedSearchAIConversationSheet: View {
    let turns: [LiveUnifiedSearchChatTurn]
    let places: [Place]
    let aiState: LiveUnifiedSearchAIState
    var activeCity: LiveCityFilter = .all
    var isKeyboardFocused: Bool = false
    let onSendFollowUp: (String) -> Void
    let onStopAI: () -> Void
    let onNewChat: () -> Void
    var onSwitchToSearch: (() -> Void)? = nil
    var onDismissKeyboard: (() -> Void)? = nil
    var onUpgradeToPro: ((Int) -> Void)? = nil
    let onOpenPlace: (Place) -> Void
    let onCaptureURL: (String) -> Void
    var onDismiss: (() -> Void)? = nil
    var composerQuery: Binding<String>? = nil
    var composerFocusBinding: FocusState<Bool>.Binding? = nil
    var onComposerClear: (() -> Void)? = nil
    var onComposerAskSavvy: (() -> Void)? = nil
    var isFullScreenSheet: Bool = false
    var savedHistoryCount: Int = 0
    var onOpenHistory: (() -> Void)? = nil

    @Environment(\.appLanguageSettings) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copiedTaxiTurnID: UUID? = nil

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    private var headerSubtitle: String {
        if activeCity != .all {
            let cityName = activeCity.displayName(language: language.language)
            if turns.count > 1 {
                return copy("Trip chat · \(cityName) · \(turns.count) msgs", "多輪行程討論 · \(cityName) · \(turns.count) 則")
            }
            return copy("Trip & place chat · \(cityName)", "多輪行程討論 · \(cityName)")
        }
        if turns.count > 1 {
            return copy("Trip planner · \(turns.count) msgs", "行程規劃討論 · \(turns.count) 則")
        }
        return copy("Trip planner & saved spots", "行程規劃與收藏夥伴")
    }

    private var showsRefinementChips: Bool {
        guard !aiState.isThinking, let last = turns.last else { return false }
        return last.role == .assistant && !last.isError
    }

    private var headerAvatarMood: SavvyCompanionMood {
        if aiState.isThinking { return .thinking }
        if aiState.isFailed { return .confused }
        if let last = turns.last {
            if last.isDailyAILimitReached || last.isError { return .confused }
            if last.role == .assistant { return .happy }
        }
        return .listening
    }

    var body: some View {
        let placesByID = Dictionary(uniqueKeysWithValues: places.map { ($0.id, $0) })

        let sheetBody = VStack(spacing: 0) {
            // Fixed top header bar (in legacy overlay mode includes grabber + drag-to-dismiss;
            // in native full-screen `.sheet` uses native `.presentationDragIndicator(.visible)`)
            VStack(spacing: 8) {
                if !isFullScreenSheet {
                    Capsule()
                        .fill(EditsPalette.hairline)
                        .frame(width: 36, height: 4)
                        .padding(.top, 8)
                        .accessibilityHidden(true)
                }

                HStack(spacing: 10) {
                    SavvyMiniCompanionEyes(
                        size: 40,
                        mood: headerAvatarMood,
                        interactive: true
                    )
                    .accessibilityLabel(copy("Savvy trip planner companion", "Savvy 行程規劃夥伴"))
                    .accessibilityIdentifier("live.searchAI.headerAvatar")
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Savvy AI")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(EditsPalette.ink)
                        Text(headerSubtitle)
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(EditsPalette.muted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)

                    HStack(spacing: 6) {
                        if isKeyboardFocused, let onDismissKeyboard {
                            Button {
                                SaveHaptics.tap()
                                onDismissKeyboard()
                            } label: {
                                Image(systemName: "keyboard.chevron.compact.down")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(EditsPalette.ink)
                                    .frame(width: 30, height: 30)
                                    .background(EditsPalette.card, in: Circle())
                                    .overlay(Circle().stroke(EditsPalette.hairline, lineWidth: 0.75))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(copy("Hide keyboard", "收起鍵盤"))
                            .accessibilityIdentifier("live.searchAI.dismissKeyboard")
                        }

                        if savedHistoryCount > 0, let onOpenHistory {
                            Button {
                                SaveHaptics.tap()
                                onOpenHistory()
                            } label: {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(EditsPalette.ink)
                                    .frame(width: 30, height: 30)
                                    .background(EditsPalette.card, in: Circle())
                                    .overlay(Circle().stroke(EditsPalette.hairline, lineWidth: 0.75))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback()
                            .accessibilityLabel(copy("Chat history (\(savedHistoryCount))", "歷史對話紀錄（\(savedHistoryCount)）"))
                            .accessibilityIdentifier("live.searchAI.history")
                        }

                        if let onSwitchToSearch {
                            Button {
                                SaveHaptics.tap()
                                onSwitchToSearch()
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 10.5, weight: .bold))
                                    Text(copy("Search", "搜尋"))
                                        .font(.caption.weight(.bold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(EditsPalette.ink)
                                .padding(.horizontal, 9)
                                .frame(height: 30)
                                .background(EditsPalette.card, in: Capsule())
                                .overlay(Capsule().stroke(EditsPalette.hairline, lineWidth: 0.75))
                                .contentShape(Capsule())
                            }
                            .fixedSize()
                            .savvyPressFeedback()
                            .accessibilityLabel(copy("Search saved places", "搜尋收藏"))
                            .accessibilityIdentifier("live.searchAI.switchToSearch")
                        }

                        if !turns.isEmpty {
                            Button {
                                SaveHaptics.tap()
                                onNewChat()
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "square.and.pencil")
                                        .font(.system(size: 10.5, weight: .bold))
                                    Text(copy("New", "新對話"))
                                        .font(.caption.weight(.bold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(EditsPalette.ink)
                                .padding(.horizontal, 9)
                                .frame(height: 30)
                                .background(EditsPalette.card, in: Capsule())
                                .overlay(Capsule().stroke(EditsPalette.hairline, lineWidth: 0.75))
                                .contentShape(Capsule())
                            }
                            .fixedSize()
                            .savvyPressFeedback()
                            .accessibilityIdentifier("live.searchAI.newChat")
                        }

                        if let onDismiss {
                            Button {
                                SaveHaptics.tap()
                                onDismiss()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(EditsPalette.ink)
                                    .frame(width: 30, height: 30)
                                    .background(EditsPalette.card, in: Circle())
                                    .overlay(Circle().stroke(EditsPalette.hairline, lineWidth: 0.75))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(copy("Close chat", "關閉對話"))
                            .accessibilityIdentifier("live.searchAI.collapse")
                        }
                    }
                }
                .padding(.horizontal, isFullScreenSheet ? 16 : 14)
                .padding(.top, isFullScreenSheet ? 14 : 0)
                .padding(.bottom, isFullScreenSheet ? 12 : 10)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: isFullScreenSheet ? 10_000 : 24)
                    .onEnded { value in
                        guard !isFullScreenSheet else { return }
                        if value.translation.height > 44,
                           abs(value.translation.height) > abs(value.translation.width) * 1.3 {
                            onDismiss?()
                        }
                    }
            )

            Divider()
                .overlay(EditsPalette.hairline)

            // Full-height scrollable conversation history (zero competing gestures)
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(turns) { turn in
                            if turn.role == .user {
                                userBubble(turn)
                                    .id(turn.id)
                            } else {
                                assistantTurnView(turn, placesByID: placesByID)
                                    .id(turn.id)
                            }
                        }

                        if case .thinking(_, let phase) = aiState {
                            thinkingRow(phase: phase)
                                .id("live.searchAI.thinkingRow")
                        }

                        Color.clear
                            .frame(height: 6)
                            .id("live.searchAI.bottomAnchor")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: turns.last?.id) { _, _ in
                    scrollToBottom(proxy)
                }
                .onChange(of: aiState.isThinking) { _, isThinking in
                    if isThinking {
                        scrollToBottom(proxy)
                    }
                }
                .onAppear {
                    scrollToBottom(proxy)
                }
            }

            // Pinned quick 1-tap follow-up refinement chips bar directly above the bottom input pill
            if showsRefinementChips {
                Divider()
                    .overlay(EditsPalette.hairline)

                let chips = LiveUnifiedSearchConversation.refinementChips(language: language.language)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(Array(chips.enumerated()), id: \.offset) { idx, chip in
                            Button {
                                SaveHaptics.tap()
                                onSendFollowUp(chip)
                            } label: {
                                Text(chip)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(EditsPalette.ink)
                                    .lineLimit(1)
                                    .padding(.horizontal, 12)
                                    .frame(height: 34)
                                    .background(EditsPalette.canvas, in: Capsule())
                                    .overlay(
                                        Capsule().stroke(EditsPalette.ink.opacity(0.22), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback()
                            .accessibilityIdentifier("live.searchAI.chip.\(idx)")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("live.searchAI.refinementChips")
            }

            if !isFullScreenSheet, let composerQuery {
                Rectangle()
                    .fill(Color(hex: "E6E5E2"))
                    .frame(height: 1)

                LiveUnifiedBottomSearchBar(
                    query: composerQuery,
                    aiState: aiState,
                    focusBinding: composerFocusBinding,
                    isEmbeddedInUnifiedSheet: true,
                    onClear: onComposerClear ?? {},
                    onAskSavvy: onComposerAskSavvy ?? { onSendFollowUp(composerQuery.wrappedValue) },
                    onStopAI: onStopAI,
                    onDismiss: onDismiss
                )
            }
        }

        Group {
            if isFullScreenSheet {
                sheetBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(EditsPalette.canvas)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if let composerQuery {
                            VStack(spacing: 0) {
                                Rectangle()
                                    .fill(Color(hex: "E6E5E2"))
                                    .frame(height: 1)

                                LiveUnifiedBottomSearchBar(
                                    query: composerQuery,
                                    aiState: aiState,
                                    focusBinding: composerFocusBinding,
                                    isEmbeddedInUnifiedSheet: true,
                                    onClear: onComposerClear ?? {},
                                    onAskSavvy: onComposerAskSavvy ?? { onSendFollowUp(composerQuery.wrappedValue) },
                                    onStopAI: onStopAI,
                                    onDismiss: onDismiss
                                )
                            }
                            .background(EditsPalette.canvas)
                        }
                    }
            } else {
                sheetBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        EditsPalette.canvas.opacity(0.98),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(EditsPalette.hairline, lineWidth: 0.75)
                    )
                    .shadow(color: Color.black.opacity(0.10), radius: 18, x: 0, y: 8)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.searchAI.sheet")
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        if reduceMotion {
            proxy.scrollTo("live.searchAI.bottomAnchor", anchor: .bottom)
        } else {
            withAnimation(.easeOut(duration: 0.22)) {
                proxy.scrollTo("live.searchAI.bottomAnchor", anchor: .bottom)
            }
        }
    }

    private func userBubble(_ turn: LiveUnifiedSearchChatTurn) -> some View {
        HStack {
            Spacer(minLength: 42)
            Text(turn.text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(EditsPalette.ink, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("live.searchAI.turn.user")
    }

    private func assistantTurnView(
        _ turn: LiveUnifiedSearchChatTurn,
        placesByID: [UUID: Place]
    ) -> some View {
        let matchedPlaces = turn.matchedPlaceIDs.compactMap { placesByID[$0] }
        let validGrounding: [(place: LiveAssistantGroundingPlace, url: URL)] = turn.groundingPlaces.compactMap { item in
            guard let url = LiveGroundedAssistantClient.validatedPublicHTTPSURL(item.uri) else { return nil }
            return (item, url)
        }

        return VStack(alignment: .leading, spacing: 9) {
            // Pure Edits monochrome answer card (or daily AI quota upgrade card)
            if turn.isDailyAILimitReached {
                let effectiveLimit = turn.dailyAILimit ?? SAVEProAccessPolicy.freeDailyAILimit
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(EditsPalette.ink)
                        Text(copy("Daily free Savvy AI limit (\(effectiveLimit)/day)", "今日免費 Savvy AI 已達上限（每日 \(effectiveLimit) 次）"))
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(EditsPalette.ink)
                    }

                    Text(turn.text)
                        .font(.subheadline)
                        .foregroundStyle(EditsPalette.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        SaveHaptics.tap()
                        onUpgradeToPro?(effectiveLimit)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.caption.weight(.bold))
                            Text(copy("Upgrade to Savvy Pro", "升級 Savvy Pro"))
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(EditsPalette.ink, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .savvyPressFeedback(prominent: true)
                    .accessibilityIdentifier("live.searchAI.upgradePro")
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(EditsPalette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(EditsPalette.ink, lineWidth: 1.25)
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("live.searchAI.dailyLimitBanner")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(LiveAssistantMarkdownRenderer.attributedText(from: turn.text))
                        .font(.subheadline)
                        .foregroundStyle(turn.isError ? EditsPalette.muted : EditsPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    if turn.isError, let retryQuery = turn.retryQuery {
                        Button {
                            SaveHaptics.tap()
                            onSendFollowUp(retryQuery)
                        } label: {
                            Text(copy("Retry", "重試"))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 14)
                                .frame(height: 32)
                                .background(EditsPalette.ink, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("live.searchAI.retry")
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(EditsPalette.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(turn.isError ? EditsPalette.hairline : EditsPalette.ink, lineWidth: turn.isError ? 1 : 1.25)
                )
            }

            // Tappable matched saved place pills
            if !matchedPlaces.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(matchedPlaces) { place in
                            Button {
                                SaveHaptics.tap()
                                onOpenPlace(place)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: place.category.iconName)
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(place.name)
                                        .font(.caption.weight(.bold))
                                        .lineLimit(1)
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9, weight: .bold))
                                        .opacity(0.75)
                                }
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 11)
                                .frame(height: 34)
                                .background(EditsPalette.ink, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .savvyPressFeedback(prominent: true)
                        }
                    }
                }
            }

            // Grounded Driver / Taxi Card when present
            if let taxiCard = turn.taxiCard {
                driverTaxiCard(taxiCard, turnID: turn.id)
            }

            // Verified Google Maps Grounding links
            if !validGrounding.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(copy("Google Maps grounding", "Google Maps 參考地點"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(EditsPalette.muted)
                    ForEach(validGrounding.prefix(3), id: \.place.id) { row in
                        HStack(spacing: 8) {
                            Link(destination: row.url) {
                                HStack(spacing: 8) {
                                    Image(systemName: "mappin.and.ellipse")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(EditsPalette.ink)
                                        .frame(width: 26, height: 26)
                                        .background(EditsPalette.card, in: Circle())
                                    Text(verbatim: row.place.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(EditsPalette.ink)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Image(systemName: "arrow.up.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(EditsPalette.muted)
                                }
                                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            }
                            Button {
                                SaveHaptics.tap()
                                onCaptureURL(row.place.uri)
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 28, height: 28)
                                    .background(EditsPalette.ink, in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(EditsPalette.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(EditsPalette.hairline, lineWidth: 0.75)
                        )
                    }
                }
            }

            // Validated link handoff CTA
            if let detectedURL = turn.detectedURL, !detectedURL.isEmpty {
                Button {
                    SaveHaptics.tap()
                    onCaptureURL(detectedURL)
                } label: {
                    Label(copy("Extract places from link", "解析此連結中的地點線索"), systemImage: "link.badge.plus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(EditsPalette.ink, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.searchAI.turn.assistant")
    }

    private func driverTaxiCard(_ card: LiveGroundedTaxiCard, turnID: UUID) -> some View {
        let isCopied = copiedTaxiTurnID == turnID
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "car.fill")
                    .font(.caption2.weight(.bold))
                Text(copy("TAXI / DRIVER CARD", "司機地址卡"))
                    .font(.caption2.weight(.bold))
                    .tracking(0.5)
                Spacer()
            }
            .foregroundStyle(EditsPalette.muted)

            Text(card.localName)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(EditsPalette.ink)
                .fixedSize(horizontal: false, vertical: true)

            Text(card.localAddress)
                .font(.caption.weight(.medium))
                .foregroundStyle(EditsPalette.ink)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    SaveHaptics.tap()
                    UIPasteboard.general.string = card.localAddress
                    copiedTaxiTurnID = turnID
                } label: {
                    Label(
                        isCopied ? copy("Copied", "已複製地址") : copy("Copy address", "複製地址"),
                        systemImage: isCopied ? "checkmark" : "doc.on.doc"
                    )
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .foregroundStyle(Color.white)
                    .background(EditsPalette.ink, in: Capsule())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback(prominent: true)
                .accessibilityIdentifier("live.searchAI.taxiCard.copy")

                Button {
                    SaveHaptics.tap()
                    onOpenPlace(card.place)
                } label: {
                    Text(copy("Open", "查看"))
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .foregroundStyle(EditsPalette.ink)
                        .background(EditsPalette.card, in: Capsule())
                }
                .buttonStyle(.plain)
                .savvyPressFeedback()
                .accessibilityIdentifier("live.searchAI.taxiCard.open")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(EditsPalette.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(EditsPalette.ink, lineWidth: 1.5)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.searchAI.taxiCard")
    }

    private func thinkingRow(phase: Int) -> some View {
        let bubbleText = phase % 2 == 0
            ? copy("Planning around your saves…", "正在整理收藏與路線…")
            : copy("Checking neighborhoods & hours…", "比對區域動線與營業時間…")
        return HStack(spacing: 10) {
            SavvyMiniCompanionEyes(size: 34, mood: .thinking)
            HStack(spacing: 7) {
                Text(bubbleText)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(EditsPalette.ink)
                    .lineLimit(1)
                UnifiedChatThinkingDots()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(EditsPalette.canvas, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(EditsPalette.ink, lineWidth: 1.25)
            )
            Spacer(minLength: 4)
            Button {
                SaveHaptics.tap()
                onStopAI()
            } label: {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Color.white)
                    .frame(width: 9, height: 9)
                    .frame(width: 30, height: 30)
                    .background(Color(hex: "E53935"), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy("Stop Savvy AI", "停止 Savvy AI"))
            .accessibilityIdentifier("live.searchAI.thinkingStop")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.searchAI.thinking")
    }
}

@MainActor
private struct UnifiedChatThinkingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeDot = 0

    var body: some View {
        HStack(spacing: 3.5) {
            ForEach(0..<3, id: \.self) { index in
                let isElevated = !reduceMotion && activeDot == index
                Circle()
                    .fill(EditsPalette.ink)
                    .frame(width: 4.5, height: 4.5)
                    .opacity(reduceMotion ? 0.65 : (isElevated ? 1.0 : 0.30))
                    .scaleEffect(isElevated ? 1.2 : 0.92)
                    .offset(y: isElevated ? -2.0 : 0)
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.68),
                        value: activeDot
                    )
            }
        }
        .task(id: reduceMotion) {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 280_000_000)
                guard !Task.isCancelled else { break }
                activeDot = (activeDot + 1) % 3
            }
        }
        .accessibilityHidden(true)
    }
}

/// Native full-screen `.sheet` container for Unified Search + Savvy AI Trip Planner (Build 248).
/// Owns its own `@FocusState` so the bottom composer rides cleanly with the iOS keyboard with ZERO
/// presentation jump or flash, while keeping the underlying bottom dock completely untouched.
@MainActor
struct LiveUnifiedFullScreenAISheetContainer: View {
    @Binding var query: String
    let turns: [LiveUnifiedSearchChatTurn]
    let places: [Place]
    let aiState: LiveUnifiedSearchAIState
    let activeCity: LiveCityFilter
    let prefersTripPrompts: Bool
    @Binding var isChatExpanded: Bool
    let onSendFollowUp: (String) -> Void
    let onStopAI: () -> Void
    let onNewChat: () -> Void
    let onClearQuery: () -> Void
    let onUpgradeToPro: (Int) -> Void
    let onOpenPlace: (Place) -> Void
    let onOpenCityPlanner: (LiveCityFilter) -> Void
    let onCaptureURL: (String) -> Void
    let onDismiss: () -> Void
    var savedThreads: [SavvyAIChatThreadRecord] = []
    var activeThreadID: UUID? = nil
    var isShowingHistory: Binding<Bool> = .constant(false)
    var onSelectHistoryThread: ((SavvyAIChatThreadRecord) -> Void)? = nil
    var onDeleteHistoryThread: ((SavvyAIChatThreadRecord) -> Void)? = nil

    @FocusState private var composerFocused: Bool

    private var showsConversation: Bool {
        isChatExpanded || aiState.isThinking
    }

    var body: some View {
        Group {
            if isShowingHistory.wrappedValue {
                LiveUnifiedChatHistoryView(
                    threads: savedThreads,
                    activeThreadID: activeThreadID,
                    onBack: {
                        isShowingHistory.wrappedValue = false
                    },
                    onNewChat: {
                        isShowingHistory.wrappedValue = false
                        onNewChat()
                        Task {
                            try? await Task.sleep(for: .milliseconds(120))
                            composerFocused = true
                        }
                    },
                    onSelectThread: { thread in
                        composerFocused = false
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        isShowingHistory.wrappedValue = false
                        onSelectHistoryThread?(thread)
                    },
                    onDeleteThread: { thread in
                        onDeleteHistoryThread?(thread)
                    },
                    onDismiss: onDismiss
                )
            } else if showsConversation {
                LiveUnifiedSearchAIConversationSheet(
                    turns: turns,
                    places: places,
                    aiState: aiState,
                    activeCity: activeCity,
                    isKeyboardFocused: composerFocused,
                    onSendFollowUp: { followUp in
                        composerFocused = false
                        onSendFollowUp(followUp)
                    },
                    onStopAI: onStopAI,
                    onNewChat: {
                        onNewChat()
                        Task {
                            try? await Task.sleep(for: .milliseconds(120))
                            composerFocused = true
                        }
                    },
                    onSwitchToSearch: {
                        isChatExpanded = false
                        Task {
                            try? await Task.sleep(for: .milliseconds(120))
                            composerFocused = true
                        }
                    },
                    onDismissKeyboard: {
                        composerFocused = false
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    },
                    onUpgradeToPro: onUpgradeToPro,
                    onOpenPlace: onOpenPlace,
                    onCaptureURL: onCaptureURL,
                    onDismiss: onDismiss,
                    composerQuery: $query,
                    composerFocusBinding: $composerFocused,
                    onComposerClear: onClearQuery,
                    onComposerAskSavvy: {
                        composerFocused = false
                        onSendFollowUp(query)
                    },
                    isFullScreenSheet: true,
                    savedHistoryCount: savedThreads.count,
                    onOpenHistory: {
                        composerFocused = false
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        isShowingHistory.wrappedValue = true
                    }
                )
            } else {
                LiveUnifiedSearchAIUpwardSheet(
                    query: query,
                    places: places,
                    aiState: .idle,
                    prefersTripPrompts: prefersTripPrompts,
                    resumableChatTurnCount: turns.count,
                    onResumeChat: {
                        composerFocused = false
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        isChatExpanded = true
                    },
                    onSelectPrompt: { prompt in
                        composerFocused = false
                        onSendFollowUp(prompt)
                    },
                    onAskSavvy: { prompt in
                        composerFocused = false
                        onSendFollowUp(prompt)
                    },
                    onStopAI: onStopAI,
                    onResetToSearch: onNewChat,
                    onOpenPlace: onOpenPlace,
                    onOpenCityPlanner: onOpenCityPlanner,
                    onCaptureURL: onCaptureURL,
                    onDismiss: onDismiss,
                    composerQuery: $query,
                    composerFocusBinding: $composerFocused,
                    onComposerClear: onClearQuery,
                    onComposerAskSavvy: {
                        composerFocused = false
                        onSendFollowUp(query)
                    },
                    isFullScreenSheet: true,
                    savedThreads: savedThreads,
                    onOpenHistory: {
                        composerFocused = false
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        isShowingHistory.wrappedValue = true
                    },
                    onSelectHistoryThread: { thread in
                        composerFocused = false
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        onSelectHistoryThread?(thread)
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(EditsPalette.canvas)
        .task {
            // Avoid premature synchronous keyboard-focus bounce during native .sheet presentation:
            // only focus after the .large detent settles when opening fresh empty Search.
            guard !isShowingHistory.wrappedValue, !showsConversation, turns.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled, !isShowingHistory.wrappedValue, !showsConversation else { return }
            composerFocused = true
        }
    }
}

#endif
