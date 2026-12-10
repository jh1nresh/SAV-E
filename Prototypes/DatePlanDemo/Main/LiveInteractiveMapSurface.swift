#if SAVVY_MAIN_APP
import Combine
import MapKit
import SwiftUI

/// Native feature selection and custom annotation buttons intentionally use separate paths.
@MainActor
struct LiveInteractiveMapSurface: View {
    @Binding var position: MapCameraPosition
    let pins: [LiveMapPlace]
    let isInteractive: Bool
    let routes: [MKRoute]
    let activePinID: String?
    let friends: [LiveFriendMapPlace]
    let publicVenues: [LivePublicDiscoveryVenue]
    let heatZones: [LiveMapHeatZone]
    let savedVenueKeys: Set<LivePublicDiscoveryVenueKey>
    let ownerSubject: String
    let sessionGeneration: Int
    let onSelect: (LiveMapPlace) -> Void
    let onSelectMapFeature: ((LiveMapPlace) -> String?)?
    let onCameraSettled: (MapCamera, MKCoordinateRegion) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appLanguageSettings) private var language
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedFeature: MapFeature?
    @State private var selectedFeaturePinID: String?
    @State private var cameraDistance: Double
    @State private var visibleSpan: MKCoordinateSpan
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var itemRequest: MKMapItemRequest?
    @State private var requestTask: Task<Void, Never>?
    @State private var revision = 0
    @State private var isLoading = false
    @State private var hasError = false
    @State private var isMounted = false
    @State private var pinGroupSelection: LiveExplorePinGroup?
    @State private var emptyResetEpoch = 0
    @State private var quickScope: LiveMapQuickScope
    let showsQuickScopeFilter: Bool
    let quickScopeBottomInset: CGFloat?
    @StateObject private var pinImageStore = LiveMapPinImageStore()

    private struct RenderablePinGroup: Identifiable {
        let group: LiveExplorePinGroup
        let id: String

        init(group: LiveExplorePinGroup, epoch: Int, visualVersion: Int) {
            self.group = group
            self.id = LiveInteractiveMapSurface.renderableGroupID(
                group: group,
                epoch: epoch,
                visualVersion: visualVersion
            )
        }
    }

    static func renderableGroupID(group: LiveExplorePinGroup, epoch: Int, visualVersion: Int) -> String {
        let members = group.pins.map(\.id).sorted().joined(separator: ",")
        return "\(epoch):\(String(describing: group.origin)):\(group.pins.count):\(members):v\(visualVersion)"
    }

    private static let coverExpiryFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let coverExpiryFallbackFormatter = ISO8601DateFormatter()

    static func buildPublicCoverURLByPlaceID(
        pins: [LiveMapPlace],
        publicVenues: [LivePublicDiscoveryVenue],
        now: Date = Date(),
        apiBaseURL: String? = SAVEProductionConfig.URLConfigValue(for: ["SAVE_API_URL", "WANDERLY_API_URL"])
    ) -> [UUID: URL] {
        guard !pins.isEmpty, !publicVenues.isEmpty else { return [:] }

        func safeCoverURL(for venue: LivePublicDiscoveryVenue) -> URL? {
            for post in venue.postsByHighlight {
                guard let cover = post.cover else { continue }
                if let expiry = Self.coverExpiryFormatter.date(from: cover.expiresAt)
                    ?? Self.coverExpiryFallbackFormatter.date(from: cover.expiresAt),
                   expiry <= now {
                    continue
                }
                let candidate = LivePublicDiscoveryCover.validatedURL(cover.url, platform: post.platform)
                    ?? URL(string: cover.url)
                if let url = candidate,
                   LiveMapPinPhotoSource.isMapKitSafeRemoteURL(url, apiBaseURL: apiBaseURL) {
                    return url
                }
            }
            return nil
        }

        func normalizedName(_ raw: String) -> String {
            raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }

        var coverByPublicPinID: [String: URL] = [:]
        var coverByVenueKey: [LivePublicDiscoveryVenueKey: URL] = [:]
        var coverByNormalizedName: [String: [(coord: CLLocationCoordinate2D, url: URL)]] = [:]

        for venue in publicVenues {
            guard let url = safeCoverURL(for: venue) else { continue }
            coverByPublicPinID["public:\(venue.id)"] = url
            if let key = LivePublicDiscoveryVenueKey(provider: venue.place.provider, id: venue.place.providerPlaceID) {
                coverByVenueKey[key] = url
            }
            let name = normalizedName(venue.place.name)
            if !name.isEmpty {
                let wgs = venue.place.wgs84Coordinate
                let coord = CLLocationCoordinate2D(latitude: wgs.latitude, longitude: wgs.longitude)
                coverByNormalizedName[name, default: []].append((coord: coord, url: url))
            }
        }

        guard !coverByPublicPinID.isEmpty else { return [:] }

        var result: [UUID: URL] = [:]
        for pin in pins {
            if let direct = coverByPublicPinID[pin.id] {
                result[pin.place.id] = direct
                continue
            }
            if let key = LivePublicDiscoveryVenueKey(savedPlace: pin.place),
               let byKey = coverByVenueKey[key] {
                result[pin.place.id] = byKey
                continue
            }
            let name = normalizedName(pin.place.name)
            if !name.isEmpty, let candidates = coverByNormalizedName[name] {
                let pinLocation = CLLocation(latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude)
                if let matched = candidates.first(where: { candidate in
                    let candidateLocation = CLLocation(latitude: candidate.coord.latitude, longitude: candidate.coord.longitude)
                    return pinLocation.distance(from: candidateLocation) < 150.0
                }) {
                    result[pin.place.id] = matched.url
                }
            }
        }
        return result
    }

    init(position: Binding<MapCameraPosition>, pins: [LiveMapPlace], routes: [MKRoute], isInteractive: Bool = true,
         activePinID: String?, friends: [LiveFriendMapPlace] = [], publicVenues: [LivePublicDiscoveryVenue] = [],
         heatZones: [LiveMapHeatZone] = [],
         savedVenueKeys: Set<LivePublicDiscoveryVenueKey> = [],
         ownerSubject: String, sessionGeneration: Int,
         pinImageStore: LiveMapPinImageStore? = nil,
         initialQuickScope: LiveMapQuickScope = .all,
         showsQuickScopeFilter: Bool = false,
         quickScopeBottomInset: CGFloat? = nil,
         onSelect: @escaping (LiveMapPlace) -> Void,
         onSelectMapFeature: ((LiveMapPlace) -> String?)? = nil,
         onCameraSettled: @escaping (MapCamera, MKCoordinateRegion) -> Void) {
        _position = position
        self.pins = pins
        self.isInteractive = isInteractive
        self.routes = routes
        self.activePinID = activePinID
        self.friends = friends
        self.publicVenues = publicVenues
        self.heatZones = heatZones
        self.savedVenueKeys = savedVenueKeys
        self.ownerSubject = ownerSubject
        self.sessionGeneration = sessionGeneration
        self.showsQuickScopeFilter = showsQuickScopeFilter
        self.quickScopeBottomInset = quickScopeBottomInset
        self.onSelect = onSelect
        self.onSelectMapFeature = onSelectMapFeature
        self.onCameraSettled = onCameraSettled
        _quickScope = State(initialValue: initialQuickScope)
        _pinImageStore = StateObject(wrappedValue: pinImageStore ?? LiveMapPinImageStore())
        _cameraDistance = State(initialValue: position.wrappedValue.camera?.distance ?? .infinity)
        _visibleSpan = State(initialValue: position.wrappedValue.region?.span
            ?? MKCoordinateSpan(latitudeDelta: 0.07, longitudeDelta: 0.07))
        _visibleRegion = State(initialValue: position.wrappedValue.region)
    }

    static let detailLabelMaxLatitudeDelta: CLLocationDegrees = 0.015
    static let clusteringSpanMultiplier: Double = 1.45
    static let heatZoneMinOverviewLatitudeDelta: CLLocationDegrees = 0.022
    static let heatZoneZoomSpan: CLLocationDegrees = 0.012
    private static let heatGlowCoral = Color(red: 1.0, green: 77.0 / 255.0, blue: 109.0 / 255.0)
    private static let heatFlameCoral = Color(red: 1.0, green: 90.0 / 255.0, blue: 121.0 / 255.0)

    static func shouldShowHeatZoneOverlay(visibleSpan: MKCoordinateSpan) -> Bool {
        guard visibleSpan.latitudeDelta.isFinite, visibleSpan.latitudeDelta > 0 else { return false }
        return visibleSpan.latitudeDelta > heatZoneMinOverviewLatitudeDelta
    }

    static func shouldShowPinLabel(visibleSpan: MKCoordinateSpan, isActive: Bool) -> Bool {
        if isActive { return true }
        guard visibleSpan.latitudeDelta.isFinite, visibleSpan.latitudeDelta > 0 else { return false }
        return visibleSpan.latitudeDelta <= detailLabelMaxLatitudeDelta
    }

    static func clusteringSpan(for visibleSpan: MKCoordinateSpan) -> MKCoordinateSpan {
        let lat = visibleSpan.latitudeDelta.isFinite && visibleSpan.latitudeDelta > 0 ? visibleSpan.latitudeDelta : 0.07
        let lon = visibleSpan.longitudeDelta.isFinite && visibleSpan.longitudeDelta > 0 ? visibleSpan.longitudeDelta : 0.07
        return MKCoordinateSpan(
            latitudeDelta: min(lat * clusteringSpanMultiplier, 180.0),
            longitudeDelta: min(lon * clusteringSpanMultiplier, 360.0)
        )
    }

    enum FeatureSelectionAction: Equatable, Sendable {
        case keep
        case clearSelection
        case invalidate
    }

    /// Never display a noisy loading popup while `MKMapItemRequest` resolves silently in the background;
    /// surface the status card only when an actual resolution error occurs.
    static func shouldShowRequestStatusOverlay(isLoading: Bool, hasError: Bool) -> Bool {
        _ = isLoading
        return hasError
    }

    /// Pause viewport photo prefetching while a modal place detail sheet covers the map so
    /// `RenderablePinGroup.id` (`:v0 -> :v1`) never mutates behind a presenting/dismissing modal.
    static func shouldPrefetchPinImages(activePinID: String?) -> Bool {
        activePinID == nil
    }

    /// Coordinates Apple Maps native `selectedFeature` lifecycle with `activePinID`:
    /// - Sheet dismissed (`activePinID == nil`): clear `selectedFeature` so the native POI returns cleanly.
    /// - Sheet open for the tapped native POI (`activePinID == selectedFeaturePinID`): keep native POI selected (zero flash).
    /// - Switched to a saved/other pin or POI was just saved (`activePinID != selectedFeaturePinID`): invalidate cleanly.
    static func featureSelectionAction(
        forActivePinID activePinID: String?,
        selectedFeaturePinID: String?,
        hasSelectedFeature: Bool,
        isLoadingFeature: Bool
    ) -> FeatureSelectionAction {
        guard let activePinID else {
            if !isLoadingFeature && (hasSelectedFeature || selectedFeaturePinID != nil) {
                return .clearSelection
            }
            return .keep
        }
        if activePinID == selectedFeaturePinID {
            return .keep
        }
        return .invalidate
    }

    static func shouldPreserveFeatureSelectionOnPinsChange(
        activePinID: String?,
        selectedFeaturePinID: String?,
        isLoadingFeature: Bool = false
    ) -> Bool {
        if isLoadingFeature { return true }
        guard let activePinID, let selectedFeaturePinID else { return false }
        return activePinID == selectedFeaturePinID
    }

    /// Opening the detail sheet for the tapped Apple Maps POI flips `isInteractive` (`mapCanSelect`) from
    /// `true -> false`. Preserve `selectedFeature` during THAT sheet presentation so Apple Maps finishes its
    /// native pin-pop animation smoothly; still invalidate when leaving the map or opening Search (`activePinID == nil`).
    static func shouldPreserveFeatureSelectionWhenDisabled(
        activePinID: String?,
        selectedFeaturePinID: String?,
        isLoadingFeature: Bool = false
    ) -> Bool {
        _ = isLoadingFeature
        guard let activePinID, let selectedFeaturePinID else { return false }
        return activePinID == selectedFeaturePinID
    }

    var body: some View {
        let friendsByPinID = Dictionary(uniqueKeysWithValues: LiveFriendMapPlace.groupedByVenue(friends).compactMap { group in
            group.first.map { ($0.pin.id, group) }
        })
        let publicByPinID = Dictionary(uniqueKeysWithValues: publicVenues.map { ("public:\($0.id)", $0) })
        let now = Date()
        let topicPins = Set(publicByPinID.compactMap { id, venue in
            venue.recentTopicAccountCount(at: now).map { _ in id }
        })
        let filteredPins = quickScope.filter(pins: pins, heatZones: heatZones, topicPinIDs: topicPins)
        let visiblePinIDs = Set(filteredPins.map(\.id))
        let visibleHeatZones = quickScope.filterHeatZones(heatZones, visiblePinIDs: visiblePinIDs)
        let showHeatOverlay = !visibleHeatZones.isEmpty && Self.shouldShowHeatZoneOverlay(visibleSpan: visibleSpan)
        let rawGroups = LiveExplorePinGroup.group(filteredPins, span: Self.clusteringSpan(for: visibleSpan))
        let visibleGroups = showHeatOverlay
            ? rawGroups.filter { !LiveMapHeatZoneEngine.shouldSuppressClusterPill(group: $0, heatZones: visibleHeatZones) }
            : rawGroups
        let groups = visibleGroups
            .map { group in
                let visualVersion = group.pins.count == 1
                    ? (pinImageStore.visual(for: group.pins[0])?.version ?? 0)
                    : 0
                return RenderablePinGroup(group: group, epoch: emptyResetEpoch, visualVersion: visualVersion)
            }
        let singlePins = groups.compactMap { entry -> LiveMapPlace? in
            guard entry.group.pins.count == 1 else { return nil }
            return entry.group.pins[0]
        }
        let viewportPrefetchPins = LiveMapPinImageStore.selectViewportPins(
            from: singlePins,
            visibleRegion: visibleRegion
        )
        let publicCoverURLByPlaceID = Self.buildPublicCoverURLByPlaceID(
            pins: viewportPrefetchPins,
            publicVenues: publicVenues,
            now: now
        )
        let prefetchState = Self.shouldPrefetchPinImages(activePinID: activePinID) ? "ready" : "paused"
        let prefetchTaskID = "\(prefetchState):\(ownerSubject):\(sessionGeneration):\(quickScope.rawValue):\(publicCoverURLByPlaceID.count):"
            + viewportPrefetchPins.map(\.id).joined(separator: "|")
        let hotPlaceIDs: Set<String> = visibleHeatZones.reduce(into: Set<String>()) { $0.formUnion($1.hotPlaceIDs) }
        let showPinHeatBadge = !visibleHeatZones.isEmpty && !showHeatOverlay
        return Map(position: $position, interactionModes: .all, selection: $selectedFeature) {
            if showHeatOverlay {
                ForEach(visibleHeatZones) { zone in
                    MapCircle(center: zone.center, radius: zone.radiusMeters * 1.45)
                        .foregroundStyle(Self.heatGlowCoral.opacity(0.10))
                    MapCircle(center: zone.center, radius: zone.radiusMeters)
                        .foregroundStyle(Self.heatGlowCoral.opacity(0.18))
                        .stroke(Self.heatGlowCoral.opacity(0.22), lineWidth: 1.25)
                }
            }
            ForEach(groups) { entry in
                let group = entry.group
                let pin = group.pins[0]
                Annotation(pin.place.name, coordinate: group.center, anchor: .bottom) {
                    if group.pins.count > 1 {
                        groupedPin(group, hasRecentTopic: group.pins.contains { topicPins.contains($0.id) })
                    } else {
                        let pinActive = activePinID == pin.id
                        LiveInteractivePinButton(
                            pin: pin,
                            pinVisual: pinImageStore.visual(for: pin),
                            showsDetails: Self.shouldShowPinLabel(visibleSpan: visibleSpan, isActive: pinActive),
                            isActive: pinActive,
                            isSaved: isSavedByOwner(pin),
                            friends: friendsByPinID[pin.id] ?? [],
                            publicVenue: publicByPinID[pin.id],
                            isRecentTopic: topicPins.contains(pin.id),
                            isHotSpot: showPinHeatBadge && hotPlaceIDs.contains(pin.id),
                            ownerSubject: ownerSubject,
                            sessionGeneration: sessionGeneration
                        ) {
                            select(pin)
                        }
                    }
                }.annotationTitles(.hidden)
            }
            if showHeatOverlay {
                ForEach(visibleHeatZones) { zone in
                    Annotation(zone.label, coordinate: zone.center, anchor: .center) {
                        heatZonePill(zone)
                    }
                    .annotationTitles(.hidden)
                }
            }
            ForEach(Array(routes.enumerated()), id: \.offset) { _, route in
                MapPolyline(route.polyline).stroke(EditsPalette.ink, lineWidth: 5)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .automatic, pointsOfInterest: .all, showsTraffic: false))
        .preferredColorScheme(.light)
        .environment(\.colorScheme, .light)
        .mapFeatureSelectionDisabled { $0.kind != .pointOfInterest }
        .mapControls { MapCompass() }
        .task(id: prefetchTaskID) {
            guard sessionIsCurrent, Self.shouldPrefetchPinImages(activePinID: activePinID) else { return }
            await pinImageStore.prefetch(pins: viewportPrefetchPins, publicCoverURLs: publicCoverURLByPlaceID)
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            guard isMounted else { return }
            cameraDistance = context.camera.distance
            visibleSpan = context.region.span
            visibleRegion = context.region
            guard isInteractive, sessionIsCurrent else { return }
            onCameraSettled(context.camera, context.region)
        }
        .onChange(of: position) { _, next in
            if let region = next.region {
                visibleSpan = region.span
                visibleRegion = region
            }
        }
        .onChange(of: selectedFeature) { _, feature in
            if let feature {
                resolve(feature)
            } else {
                selectedFeaturePinID = nil
                cancelRequest(clearSelection: false)
            }
        }
        .onChange(of: activePinID) { _, id in
            switch Self.featureSelectionAction(
                forActivePinID: id,
                selectedFeaturePinID: selectedFeaturePinID,
                hasSelectedFeature: selectedFeature != nil,
                isLoadingFeature: isLoading
            ) {
            case .keep:
                break
            case .clearSelection:
                cancelRequest(clearSelection: true)
            case .invalidate:
                invalidateInteraction()
            }
        }
        .onChange(of: pins.map(\.id)) { _, _ in
            if !Self.shouldPreserveFeatureSelectionOnPinsChange(
                activePinID: activePinID,
                selectedFeaturePinID: selectedFeaturePinID,
                isLoadingFeature: isLoading
            ) {
                invalidateInteraction()
            }
        }
        .onChange(of: pins.isEmpty) { wasEmpty, isEmpty in
            // Force fresh MapKit annotation registration across N -> 0 -> N category filter round-trips.
            if wasEmpty && !isEmpty { emptyResetEpoch &+= 1 }
        }
        .onChange(of: quickScope) { _, _ in
            invalidateInteraction()
            emptyResetEpoch &+= 1
        }
        .onChange(of: isInteractive) { _, enabled in
            if !enabled && !Self.shouldPreserveFeatureSelectionWhenDisabled(
                activePinID: activePinID,
                selectedFeaturePinID: selectedFeaturePinID,
                isLoadingFeature: isLoading
            ) {
                invalidateInteraction()
            }
        }
        .onChange(of: ownerSubject) { _, _ in
            invalidateInteraction()
            pinImageStore.reset()
        }
        .onChange(of: sessionGeneration) { _, _ in
            invalidateInteraction()
            pinImageStore.reset()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { invalidateInteraction() }
        }
        .onReceive(Publishers.CombineLatest(PrivyAuthService.shared.$authState,
                                           PrivyAuthService.shared.$sessionGeneration)) { state, generation in
#if targetEnvironment(simulator)
            if usesIsolatedVenueFixture { return }
#endif
            // Published values arrive before the singleton's stored values are updated.
            guard case .authenticated(let owner) = state,
                  owner == ownerSubject, generation == sessionGeneration else {
                invalidateInteraction()
                return
            }
        }
        .onAppear { isMounted = true }
        .onDisappear {
            isMounted = false
            invalidateInteraction()
            pinImageStore.cancelAll()
        }
        .confirmationDialog(copy("Choose a place", "選擇地點", "选择地点", "場所を選択", "장소 선택"), isPresented: pinGroupPresented,
                            titleVisibility: .visible, presenting: pinGroupSelection) { group in
            ForEach(group.pins) { option in
                Button(group.selectionTitle(for: option)) {
                    guard let current = pins.first(where: { $0.id == option.id }),
                          current.coordinate.latitude == option.coordinate.latitude,
                          current.coordinate.longitude == option.coordinate.longitude else { return }
                    select(current)
                }
            }
        }
        .overlay(alignment: .bottomLeading) {
            if showsQuickScopeFilter && (!pins.isEmpty || !heatZones.isEmpty) {
                quickScopeBar
                    .padding(.leading, 16)
                    .padding(.bottom, resolvedQuickScopeBottomInset)
            }
        }
        .overlay { requestStatus }
        .preferredColorScheme(.light)
        .accessibilityIdentifier("live.map")
    }

    private var resolvedQuickScopeBottomInset: CGFloat {
        if let quickScopeBottomInset { return quickScopeBottomInset }
        let safeBottom: CGFloat = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.bottom ?? 0
        return safeBottom > 0 ? safeBottom + 78 : 26
    }

    private var quickScopeBar: some View {
        HStack(spacing: 2) {
            ForEach(LiveMapQuickScope.allCases) { scope in
                let selected = quickScope == scope
                Button {
                    guard quickScope != scope else { return }
                    SaveHaptics.select()
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        quickScope = scope
                    }
                } label: {
                    Text(scope.title(language: language.language))
                        .font(.caption.weight(selected ? .bold : .semibold))
                        .lineLimit(1)
                        .foregroundStyle(selected ? Color.white : EditsPalette.muted)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 36)
                        .background(selected ? EditsPalette.ink : Color.clear, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .savvyPressFeedback()
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("live.map.quickScope.\(scope.rawValue)")
            }
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 44)
        .background(Color.white.opacity(0.96), in: Capsule())
        .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live.map.quickScopeBar")
    }

    private var pinGroupPresented: Binding<Bool> {
        Binding(get: { pinGroupSelection != nil }, set: { if !$0 { pinGroupSelection = nil } })
    }

    private func invalidateInteraction() {
        pinGroupSelection = nil
        cancelRequest(clearSelection: true)
    }

    private func heatZonePill(_ zone: LiveMapHeatZone) -> some View {
        Button {
            guard isMounted, isInteractive, sessionIsCurrent else { return }
            SaveHaptics.tap()
            cancelRequest(clearSelection: true)
            let nextRegion = MKCoordinateRegion(
                center: zone.center,
                span: MKCoordinateSpan(latitudeDelta: Self.heatZoneZoomSpan, longitudeDelta: Self.heatZoneZoomSpan)
            )
            visibleSpan = nextRegion.span
            visibleRegion = nextRegion
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                position = .region(nextRegion)
            }
            let distance = Self.heatZoneZoomSpan * 111_000 * 2.2
            cameraDistance = distance
            onCameraSettled(MapCamera(centerCoordinate: nextRegion.center, distance: distance), nextRegion)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "flame.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Self.heatFlameCoral)
                Text(zone.label)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                Text("·")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.65))
                Text(zone.discussionCount, format: .number)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
            .foregroundStyle(Color.white)
            .padding(.horizontal, 11)
            .frame(minHeight: 30)
            .background(EditsPalette.ink, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .padding(.vertical, 7)
            .padding(.horizontal, 4)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .savvyPressFeedback()
        .accessibilityLabel("\(zone.label), \(zone.subtitle(language: language.language)), \(zone.discussionCount)")
        .accessibilityHint(copy("Zooms into this hot area", "放大查看這個熱門區域", "放大查看此热门区域", "この人気エリアにズームイン", "이 인기 지역 확대"))
        .accessibilityIdentifier("live.map.heatZone.\(zone.id)")
    }

    private func groupedPin(_ group: LiveExplorePinGroup, hasRecentTopic: Bool) -> some View {
        let symbol: String = {
            switch group.origin {
            case .publicPost: return hasRecentTopic ? "flame.fill" : "text.bubble.fill"
            case .saved: return group.hasVisitedPlace ? "checkmark.circle.fill" : "bookmark.fill"
            case .shared: return "person.2.fill"
            case .search: return "magnifyingglass"
            }
        }()
        let prominent = hasRecentTopic || group.origin == .saved
        let clusterLabel: String = {
            switch group.origin {
            case .saved:
                return copy("\(group.pins.count) saved places in this area", "這一帶有 \(group.pins.count) 個已收藏地點", "这一带有 \(group.pins.count) 个已收藏地点", "このエリアに保存済みの場所が \(group.pins.count) 件", "이 지역에 저장된 장소 \(group.pins.count)곳")
            case .shared:
                return copy("\(group.pins.count) shared places in this area", "這一帶有 \(group.pins.count) 個共同分享地點", "这一带有 \(group.pins.count) 个共享地点", "このエリアに共有された場所が \(group.pins.count) 件", "이 지역에 공유된 장소 \(group.pins.count)곳")
            case .search:
                return copy("\(group.pins.count) search candidates in this area", "這一帶有 \(group.pins.count) 個搜尋候選地點", "这一带有 \(group.pins.count) 个搜索候选地点", "このエリアに検索候補が \(group.pins.count) 件", "이 지역에 검색 후보 \(group.pins.count)곳")
            case .publicPost:
                return copy("\(group.pins.count) places in this area", "這一帶有 \(group.pins.count) 個地點", "这一带有 \(group.pins.count) 个地点", "このエリアに場所が \(group.pins.count) 件", "이 지역에 장소 \(group.pins.count)곳")
            }
        }()
        return Button {
            guard isMounted, isInteractive, sessionIsCurrent else { return }
            SaveHaptics.tap()
            cancelRequest(clearSelection: true)
            if let nextRegion = group.zoomRegion(currentSpan: visibleSpan) {
                visibleSpan = nextRegion.span
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                    position = .region(nextRegion)
                }
                let distance = max(nextRegion.span.latitudeDelta, nextRegion.span.longitudeDelta) * 111_000 * 2.2
                cameraDistance = distance
                onCameraSettled(MapCamera(centerCoordinate: nextRegion.center, distance: distance), nextRegion)
            } else {
                pinGroupSelection = group
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption2.weight(.semibold))
                Text(group.pins.count, format: .number).monospacedDigit()
            }
            .font(.caption.weight(.bold))
            .dynamicTypeSize(...DynamicTypeSize.large)
            .foregroundStyle(prominent ? Color.white : EditsPalette.ink)
            .padding(.horizontal, 11)
            .frame(minHeight: 32)
            .background(prominent ? EditsPalette.ink : Color.white.opacity(0.96), in: Capsule())
            .overlay(Capsule().strokeBorder(prominent ? Color.white : Color.black.opacity(0.10), lineWidth: prominent ? 2 : 0.75))
            .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
            .padding(4)
            .frame(minWidth: 44, minHeight: 44, alignment: .bottom)
            .contentShape(Rectangle())
        }
        .savvyPressFeedback()
        .accessibilityLabel(clusterLabel)
        .accessibilityValue(hasRecentTopic ? copy("Includes a recent topic", "包含近期話題店", "包含近期热门店", "最近の話題店を含む", "최근 화제 장소 포함") : "")
        .accessibilityHint(group.zoomRegion(currentSpan: visibleSpan) != nil
                           ? copy("Zooms in to expand cluster", "放大地圖以展開地點群組", "放大地图以展开地点群组", "マップを拡大してグループを展開", "지도를 확대하여 그룹 펼치기")
                           : copy("Shows places at this spot", "查看這個位置的地點清單", "查看此位置的地点列表", "この場所のスポット一覧を表示", "이 위치의 장소 목록 보기"))
        .accessibilityIdentifier("live.map.pin.group.\(group.id)")
    }

    private func isSavedByOwner(_ pin: LiveMapPlace) -> Bool {
        pin.origin == .saved || LivePublicDiscoveryVenueKey(savedPlace: pin.place).map(savedVenueKeys.contains) == true
    }

    private func select(_ pin: LiveMapPlace) {
        guard isMounted, isInteractive, sessionIsCurrent else { return }
        invalidateInteraction()
        onSelect(pin)
    }

#if targetEnvironment(simulator)
    private var usesIsolatedVenueFixture: Bool {
        LivePlanningReviewFixture.reviewedVenuePostsAreCurrent
            && LivePlanningReviewFixture.shared.isCurrent
            && LivePlanningReviewFixture.shared.ownerSubject == ownerSubject
            && LivePlanningReviewFixture.shared.sessionGeneration == sessionGeneration
    }
#endif

    private var sessionIsCurrent: Bool {
#if targetEnvironment(simulator)
        if usesIsolatedVenueFixture { return true }
#endif
        let auth = PrivyAuthService.shared
        guard case .authenticated(let owner) = auth.authState else { return false }
        return owner == ownerSubject && auth.sessionGeneration == sessionGeneration
    }

    private func resolve(_ feature: MapFeature) {
        cancelRequest(clearSelection: false)
        selectedFeaturePinID = nil
        guard isMounted, isInteractive, sessionIsCurrent else { selectedFeature = nil; return }
        let ticket = revision
        let request = MKMapItemRequest(feature: feature)
        itemRequest = request
        isLoading = true
        requestTask = Task { @MainActor in
            do {
                let item = try await request.mapItem
                try Task.checkCancellation()
                guard ticket == revision, isMounted, isInteractive, sessionIsCurrent,
                      selectedFeature == feature else { return }
                guard let pin = LiveMapPlace.search(item) else {
                    itemRequest = nil; requestTask = nil; isLoading = false; hasError = true
                    return
                }
                itemRequest = nil; requestTask = nil; isLoading = false
                // Keep Apple's native POI selected cleanly while LivePlaceDetail is open (zero color-switch flash);
                // store the exact resolved pin ID returned by parent (including already-saved projections) so
                // `.onChange(of: activePinID)` and `.onChange(of: isInteractive)` preserve selection until sheet dismissal.
                if let onSelectMapFeature {
                    if let resolvedID = onSelectMapFeature(pin) {
                        selectedFeaturePinID = resolvedID
                    } else {
                        selectedFeature = nil
                        selectedFeaturePinID = nil
                    }
                } else {
                    selectedFeaturePinID = pin.id
                    onSelect(pin)
                }
            } catch {
                guard !Task.isCancelled, ticket == revision, isMounted, isInteractive,
                      sessionIsCurrent, selectedFeature == feature else { return }
                itemRequest = nil; requestTask = nil; isLoading = false; hasError = true
            }
        }
    }

    private func cancelRequest(clearSelection: Bool) {
        revision &+= 1
        itemRequest?.cancel(); itemRequest = nil
        requestTask?.cancel(); requestTask = nil
        isLoading = false; hasError = false
        if clearSelection {
            selectedFeature = nil
            selectedFeaturePinID = nil
        }
    }

    @ViewBuilder private var requestStatus: some View {
        if Self.shouldShowRequestStatusOverlay(isLoading: isLoading, hasError: hasError) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.saveError)
                    Text(copy("This place could not be opened. Try again.", "暫時無法取得這個地點，請重試。", "暂时无法获取该地点，请重试。", "この場所を開けませんでした。もう一度お試しください。", "이 장소를 열지 못했어요. 다시 시도해 주세요."))
                        .foregroundStyle(EditsPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    if let feature = selectedFeature {
                        Button {
                            SaveHaptics.tap()
                            resolve(feature)
                        } label: {
                            Text(copy("Retry", "重試", "重试", "再試行", "다시 시도"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .background(EditsPalette.ink, in: Capsule())
                        }
                        .savvyPressFeedback(prominent: true)
                        .accessibilityIdentifier("live.map.poi.retry")
                    }
                    Button {
                        SaveHaptics.tap()
                        cancelRequest(clearSelection: true)
                    } label: {
                        Text(copy("Cancel", "取消", "取消", "キャンセル", "취소"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EditsPalette.ink)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(EditsPalette.card, in: Capsule())
                    }
                    .savvyPressFeedback()
                    .accessibilityIdentifier("live.map.poi.cancel")
                }
            }
            .font(.subheadline)
            .foregroundStyle(EditsPalette.ink)
            .tint(EditsPalette.ink)
            .padding(16).frame(maxWidth: 300, alignment: .leading)
            .background(EditsPalette.canvas, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(EditsPalette.hairline, lineWidth: 0.75))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .padding(16).accessibilityIdentifier("live.map.poi.status")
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
private struct LiveInteractivePinButton: View {
    let pin: LiveMapPlace
    let pinVisual: LiveMapPinImageStore.LoadedPinVisual?
    let showsDetails: Bool
    let isActive: Bool
    let isSaved: Bool
    let friends: [LiveFriendMapPlace]
    let publicVenue: LivePublicDiscoveryVenue?
    let isRecentTopic: Bool
    let isHotSpot: Bool
    let ownerSubject: String
    let sessionGeneration: Int
    let onTap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appLanguageSettings) private var language
    @State private var tapSequence = 0
    private static let selectionSpring = Spring(response: 0.36, dampingRatio: 0.64)
    private static let photoDiameter: CGFloat = 40
    private static let activePhotoDiameter: CGFloat = 54
    private static let compactIconDiameter: CGFloat = 30
    private static let activeIconDiameter: CGFloat = 42

    var body: some View {
        Button {
            SaveHaptics.select()
            tapSequence &+= 1
            onTap()
        } label: {
            if reduceMotion {
                artwork
            } else {
                // Triggered only by this pin's click, never a repeating timeline/camera effect.
                artwork.phaseAnimator([0.0, -1.0, 0.6, 0.0], trigger: tapSequence) { view, phase in
                    view.scaleEffect(1 + abs(phase) * 0.08, anchor: .bottom)
                        .rotationEffect(.degrees(phase * 5), anchor: .bottom)
                } animation: { _ in .spring(Self.selectionSpring) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(isRecentTopic
                            ? language.localized(
                                english: "Recent topic",
                                traditionalChinese: "近期話題",
                                simplifiedChinese: "近期热门",
                                japanese: "最近の話題",
                                korean: "최근 화제"
                            ) : "")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityIdentifier("live.map.pin.\(pin.id)")
    }

    private var accessibilityTitle: String {
        if friends.isEmpty {
            return "\(pin.place.name), \(sourceTitle)"
        }
        let friendSummary = friends.map { $0.statusTitle(language.language) }.joined(separator: ", ")
        if isSaved {
            return "\(pin.place.name), \(friendSummary), \(language.localized(english: "Saved", traditionalChinese: "已收藏", simplifiedChinese: "已收藏", japanese: "保存済み", korean: "저장됨"))"
        }
        return "\(pin.place.name), \(friendSummary)"
    }

    private var showsOwnedBookmarkBadge: Bool {
        isSaved && pin.origin != .saved
    }

    private var savedBookmarkBadge: some View {
        Image(systemName: "bookmark.fill")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(Color.white)
            .padding(4)
            .background(EditsPalette.ink, in: Circle())
            .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
            .accessibilityHidden(true)
    }

    private var hotSpotMicroBadge: some View {
        Image(systemName: "flame.fill")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(Color(red: 1.0, green: 90.0 / 255.0, blue: 121.0 / 255.0))
            .frame(width: 15, height: 15)
            .background(EditsPalette.ink, in: Circle())
            .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
            .accessibilityHidden(true)
    }

    /// Plan 1 Apple MapKit legal photo pin (100% Google G6 compliant, prefetched at Map viewport level):
    /// 1) Verified non-Google business photo / hydrated AMap photo
    /// 2) User's saved post/social cover (`sourceImageUrl`, distinct rounded-square + `link` badge)
    /// 3) Native Apple `MKLookAroundSnapshotter` storefront thumbnail (non-Mainland)
    /// 4) Sleek `30×30pt` (`42×42pt` active) `#111111` monochrome category circle.
    private var smartPinCircle: some View {
        LiveMapPinPhoto(
            category: pin.place.category,
            visual: pinVisual,
            isActive: isActive,
            showsBookmarkBadge: showsOwnedBookmarkBadge,
            reduceMotion: reduceMotion,
            photoDiameter: Self.photoDiameter,
            activePhotoDiameter: Self.activePhotoDiameter,
            compactIconDiameter: Self.compactIconDiameter,
            activeIconDiameter: Self.activeIconDiameter,
            selectionSpring: Self.selectionSpring
        )
        .overlay(alignment: .topLeading) {
            if isHotSpot {
                hotSpotMicroBadge.offset(x: -2, y: -2)
            }
        }
    }

    private var pinNamePill: some View {
        Text(pin.place.name)
            .font(.caption2.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.large)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: 112)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 0.5))
    }

    private func publicVenueDetailPill(for publicVenue: LivePublicDiscoveryVenue) -> some View {
        VStack(spacing: 2) {
            Text(pin.place.name)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            if let platformSummary = publicPlatformSummary(for: publicVenue) {
                Text(isSaved
                     ? "\(platformSummary) · \(language.localized(english: "Saved", traditionalChinese: "已收藏", simplifiedChinese: "已收藏", japanese: "保存済み", korean: "저장됨"))"
                     : "\(platformSummary) · \(language.localized(english: "Public", traditionalChinese: "公開分享", simplifiedChinese: "公开分享", japanese: "公開", korean: "공개"))")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(EditsPalette.muted)
                    .lineLimit(1)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .frame(maxWidth: 112)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 0.5))
    }

    private var artwork: some View {
        VStack(spacing: showsDetails ? 4 : 0) {
            if let publicVenue {
                if let pinVisual {
                    let diameter = isActive ? Self.activePhotoDiameter : Self.photoDiameter
                    ZStack(alignment: .bottomTrailing) {
                        Image(uiImage: pinVisual.image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: diameter, height: diameter)
                            .clipped()
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white, lineWidth: isActive ? 3.0 : 2.5))
                            .shadow(color: .black.opacity(isActive ? 0.24 : 0.18), radius: isActive ? 8 : 5, y: 2)
                        HStack(spacing: 2) {
                            if isRecentTopic { Image(systemName: "flame.fill") }
                            Text(publicVenue.posts.count, format: .number).monospacedDigit()
                        }
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .background(EditsPalette.ink, in: Capsule())
                        .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
                        .offset(x: 4, y: 2)
                    }
                    .overlay(alignment: .topTrailing) {
                        if showsOwnedBookmarkBadge { savedBookmarkBadge.offset(x: 3, y: -3) }
                    }
                    .overlay(alignment: .topLeading) {
                        if isHotSpot { hotSpotMicroBadge.offset(x: -2, y: -2) }
                    }
                    if showsDetails {
                        publicVenueDetailPill(for: publicVenue)
                    }
                } else if showsDetails {
                    ZStack(alignment: .bottomTrailing) {
                        if let post = publicVenue.posts.first(where: { $0.cover != nil }) {
                            LivePublicPostCover(post: post, ownerSubject: ownerSubject, sessionGeneration: sessionGeneration)
                                .frame(width: Self.photoDiameter, height: Self.photoDiameter).clipped().clipShape(Circle())
                        } else {
                            Image(systemName: "text.bubble.fill").foregroundStyle(Color.white)
                                .frame(width: Self.compactIconDiameter, height: Self.compactIconDiameter)
                                .background(EditsPalette.ink, in: Circle())
                        }
                        HStack(spacing: 2) {
                            if isRecentTopic { Image(systemName: "flame.fill") }
                            Text(publicVenue.posts.count, format: .number).monospacedDigit()
                        }
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.white).padding(4).background(EditsPalette.ink, in: Circle())
                    }
                    .overlay(Circle().stroke(Color.white, lineWidth: 2.5))
                    .overlay(alignment: .topTrailing) {
                        if showsOwnedBookmarkBadge { savedBookmarkBadge.offset(x: 3, y: -3) }
                    }
                    publicVenueDetailPill(for: publicVenue)
                } else {
                    ZStack(alignment: .bottom) {
                        Image(systemName: isRecentTopic ? "flame.fill" : "text.bubble.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isRecentTopic ? Color.white : EditsPalette.ink)
                            .frame(width: 30, height: 30)
                            .background(isRecentTopic ? EditsPalette.ink : Color.white.opacity(0.96), in: Circle())
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            .overlay(alignment: .topTrailing) {
                                if showsOwnedBookmarkBadge { savedBookmarkBadge.offset(x: 3, y: -3) }
                            }
                        if let primaryPlatform = primaryPublicPlatformBadge(for: publicVenue) {
                            Text(primaryPlatform)
                                .font(.system(size: 8, weight: .semibold))
                                .lineLimit(1)
                                .foregroundStyle(EditsPalette.ink)
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(Color.white.opacity(0.96), in: Capsule())
                                .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 0.5))
                                .offset(y: 9)
                        }
                    }
                    .padding(.bottom, 10)
                }
            } else if !friends.isEmpty {
                smartPinCircle
                ForEach(Array(friends.prefix(2))) { friend in
                    LiveFriendPinBadge(friend: friend)
                }
                if friends.count > 2 {
                    Text(language.localized(
                        english: "+\(friends.count - 2) more",
                        traditionalChinese: "另有 \(friends.count - 2) 人",
                        simplifiedChinese: "另有 \(friends.count - 2) 人",
                        japanese: "他 \(friends.count - 2) 人",
                        korean: "외 \(friends.count - 2)명"
                    ))
                        .font(.caption2).foregroundStyle(EditsPalette.muted)
                }
                pinNamePill
            } else if showsDetails {
                smartPinCircle
                pinNamePill
            } else {
                smartPinCircle
            }
        }
        .padding(.top, 6)
        .padding(.horizontal, 6)
        .frame(width: showsDetails || !friends.isEmpty ? 128 : 48, alignment: .bottom)
        .frame(minHeight: 44, alignment: .bottom)
        .foregroundStyle(EditsPalette.ink).contentShape(Rectangle())
        .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
    }

    private var sourceTitle: String {
        switch pin.origin {
        case .saved:
            return language.localized(
                english: "Saved",
                traditionalChinese: "已收藏",
                simplifiedChinese: "已收藏",
                japanese: "保存済み",
                korean: "저장됨"
            )
        case .search:
            return isSaved
                ? language.localized(
                    english: "Saved",
                    traditionalChinese: "已收藏",
                    simplifiedChinese: "已收藏",
                    japanese: "保存済み",
                    korean: "저장됨"
                )
                : language.localized(
                    english: "Search result · not saved",
                    traditionalChinese: "搜尋結果候選",
                    simplifiedChinese: "搜索结果候选",
                    japanese: "検索結果・未保存",
                    korean: "검색 결과 · 미저장"
                )
        case .shared:
            let base = pin.sourceLabel == "朋友已分享"
                ? language.localized(
                    english: "Shared by friends",
                    traditionalChinese: "朋友已分享",
                    simplifiedChinese: "朋友已分享",
                    japanese: "友だちの共有",
                    korean: "친구가 공유함"
                )
                : language.localized(
                    english: "Group candidate",
                    traditionalChinese: "隊伍候選",
                    simplifiedChinese: "同行候选",
                    japanese: "グループ候補",
                    korean: "그룹 후보"
                )
            return isSaved
                ? "\(base) · \(language.localized(english: "Saved", traditionalChinese: "已收藏", simplifiedChinese: "已收藏", japanese: "保存済み", korean: "저장됨"))"
                : base
        case .publicPost:
            return isSaved
                ? language.localized(
                    english: "Public post · Saved",
                    traditionalChinese: "公開貼文 · 已收藏",
                    simplifiedChinese: "公开帖子 · 已收藏",
                    japanese: "公開投稿・保存済み",
                    korean: "공개 게시물 · 저장됨"
                )
                : language.localized(
                    english: "Public post · not saved",
                    traditionalChinese: "公開貼文 · 尚未收藏",
                    simplifiedChinese: "公开帖子 · 尚未收藏",
                    japanese: "公開投稿・未保存",
                    korean: "공개 게시물 · 미저장"
                )
        }
    }

    private func orderedPublicPlatforms(for venue: LivePublicDiscoveryVenue) -> [String] {
        var seen = Set<String>()
        return venue.posts.map { $0.platform.lowercased() }.filter { seen.insert($0).inserted }
    }

    private func primaryPublicPlatformBadge(for venue: LivePublicDiscoveryVenue) -> String? {
        guard let first = orderedPublicPlatforms(for: venue).first else { return nil }
        return LiveExploreSourceFilter.shortBadge(for: first, language: language.language)
    }

    private func publicPlatformSummary(for venue: LivePublicDiscoveryVenue) -> String? {
        let platforms = orderedPublicPlatforms(for: venue)
        guard !platforms.isEmpty else { return nil }
        let labels = platforms.prefix(2).map { LiveExploreSourceFilter.shortBadge(for: $0, language: language.language) }
        if platforms.count > 2 {
            return labels.joined(separator: " · ") + " +\(platforms.count - 2)"
        }
        return labels.joined(separator: " · ")
    }
}
#endif
