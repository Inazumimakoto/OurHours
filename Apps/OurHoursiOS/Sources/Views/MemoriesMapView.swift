import MapKit
import OurHoursCore
import SwiftUI

private enum MemoryMapFilter: CaseIterable, Identifiable {
    case all
    case photos
    case places

    var id: Self { self }

    var title: String {
        switch self {
        case .all: OHText("すべて", "全部")
        case .photos: OHText("写真・動画", "照片與影片")
        case .places: OHText("場所タグ", "地點標籤")
        }
    }

    var symbolName: String {
        switch self {
        case .all: "sparkles"
        case .photos: "photo.fill"
        case .places: "mappin.circle.fill"
        }
    }
}

private struct MapFilteredPins {
    let all: [MemoryMapPin]
    private var photos: [MemoryMapPin] = []
    private var places: [MemoryMapPin] = []

    init(_ pins: [MemoryMapPin]) {
        all = pins
        for pin in pins {
            if pin.hasPhotos { photos.append(pin) }
            if pin.hasPlaceTags { places.append(pin) }
        }
    }

    subscript(filter: MemoryMapFilter) -> [MemoryMapPin] {
        switch filter {
        case .all: all
        case .photos: photos
        case .places: places
        }
    }
}

private struct MapDayRoute: Identifiable {
    let id = UUID()
    let date: Date
}

private struct MapMediaViewerRoute: Identifiable {
    let id = UUID()
    let dayKey: String
    let initialPhotoID: UUID
    let scopedPhotoIDs: [UUID]
    let headerTitle: String
}

struct MapRegionFocusRequest: Equatable {
    let id = UUID()
    let pinID: String?
    let region: MKCoordinateRegion

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}

struct MemoriesMapView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var focusCoordinate: GeoCoordinate?
    @Binding var isFullScreen: Bool
    @Binding var openConquestOnAppear: Bool
    let onOpenCalendar: () -> Void

    @State private var filter: MemoryMapFilter = .all
    @State private var showConquestSheet = false
    @State private var screenshotInitialPinID: String?
    @State private var screenshotInitialRegion: MKCoordinateRegion?
    @State private var regionFocusRequest: MapRegionFocusRequest?

    var body: some View {
        let allPins = model.memoryMapPins
        let filtered = MapFilteredPins(allPins)

        ZStack {
            if isFullScreen {
                fullScreenLayout(pins: filtered)
            } else {
                cardLayout(pins: filtered)
            }
        }
        .onAppear {
            #if DEBUG
            if ScreenshotScene.current == .map || ScreenshotScene.current == .conquest {
                let pins = filtered[filter]
                let featured = pins.first(where: { $0.title.contains(OHText("横浜", "橫濱")) }) ?? pins.first
                screenshotInitialPinID = featured?.id
                screenshotInitialRegion = MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: 35.48, longitude: 139.66),
                    span: MKCoordinateSpan(latitudeDelta: 0.68, longitudeDelta: 0.62)
                )
                if ScreenshotScene.current == .conquest {
                    openConquestOnAppear = false
                    showConquestSheet = true
                }
                return
            }
            #endif
            if openConquestOnAppear {
                openConquestOnAppear = false
                showConquestSheet = true
            }
        }
        .task(id: allPins.map(\.id)) {
            await model.refreshMapRegionsIfNeeded()
        }
        .onChange(of: openConquestOnAppear) { _, shouldOpen in
            if shouldOpen {
                openConquestOnAppear = false
                showConquestSheet = true
            }
        }
        .sheet(isPresented: $showConquestSheet) {
            MapConquestSheet(
                onFocusPrefecture: { entry in
                    focusPins(matchingIDs: Set(entry.pinIDs), fallbackCoordinate: entry.representativeCoordinate)
                },
                onFocusCountry: { entry in
                    focusPins(matchingIDs: Set(entry.pinIDs), fallbackCoordinate: entry.representativeCoordinate)
                }
            )
        }
    }

    private func cardLayout(pins: MapFilteredPins) -> some View {
        let filteredPins = pins[filter]
        return VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(OHText("思い出マップ", "回憶地圖"))
                        .font(FoamFont.bold(22, relativeTo: .title2))
                        .foregroundStyle(FoamTheme.ink)
                    Text(OHText("\(filteredPins.count)か所", "\(filteredPins.count) 個地點"))
                        .font(FoamFont.bold(11.5, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.warmAccent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.84), in: Capsule())
                    conquestPillButton
                    Spacer(minLength: 0)
                }
                .padding(.trailing, 58)

                if !pins.all.isEmpty {
                    filterChipsRow(pins: pins)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            MemoriesInteractiveMapSurface(
                pins: filteredPins,
                focusCoordinate: $focusCoordinate,
                cornerRadius: 28,
                showsBorder: true,
                showsFullScreenButton: true,
                enableEmptyLocationFetch: true,
                emptyFilterResetAction: pins.all.isEmpty ? nil : { filter = .all },
                onOpenCalendar: onOpenCalendar,
                onToggleFullScreen: {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                        isFullScreen = true
                    }
                },
                initialPinID: screenshotInitialPinID,
                initialRegion: screenshotInitialRegion,
                regionFocusRequest: $regionFocusRequest
            )
            .padding(.horizontal, 14)
            .padding(.bottom, 104)
        }
    }

    private func fullScreenLayout(pins: MapFilteredPins) -> some View {
        MemoriesInteractiveMapSurface(
            pins: pins[filter],
            focusCoordinate: $focusCoordinate,
            cornerRadius: 0,
            showsBorder: false,
            ignoresSafeArea: true,
            showsFullScreenButton: false,
            enableEmptyLocationFetch: true,
            emptyFilterResetAction: pins.all.isEmpty ? nil : { filter = .all },
            onOpenCalendar: onOpenCalendar,
            initialPinID: screenshotInitialPinID,
            initialRegion: screenshotInitialRegion,
            regionFocusRequest: $regionFocusRequest,
            fullScreenTopLeading: {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                        isFullScreen = false
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 12, weight: .bold))
                        Text(OHText("戻す", "縮小"))
                            .font(FoamFont.bold(13, relativeTo: .subheadline))
                    }
                    .foregroundStyle(FoamTheme.ink)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.88), lineWidth: 1)
                    }
                    .shadow(color: FoamTheme.ink.opacity(0.12), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
            },
            fullScreenSubheader: {
                if !pins.all.isEmpty {
                    filterChipsRow(pins: pins)
                        .padding(.horizontal, 14)
                }
            }
        )
    }

    private func filterChipsRow(pins: MapFilteredPins) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(MemoryMapFilter.allCases) { item in
                    let selected = filter == item
                    let itemCount = pins[item].count
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                            filter = item
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: item.symbolName)
                                .font(.system(size: 11, weight: .bold))
                            Text("\(item.title) (\(itemCount))")
                                .font(FoamFont.bold(12, relativeTo: .caption))
                        }
                        .foregroundStyle(selected ? .white : FoamTheme.ink.opacity(0.80))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(selected ? FoamTheme.ink : Color.white.opacity(0.86))
                                .overlay {
                                    if !selected {
                                        Capsule().strokeBorder(Color.white, lineWidth: 1)
                                    }
                                }
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var conquestPillButton: some View {
        let conquest = model.mapConquestSummary
        return Button {
            showConquestSheet = true
        } label: {
            HStack(spacing: 4) {
                Text("🇯🇵\(conquest.visitedPrefectureCount)/47")
                Text("·")
                    .foregroundStyle(FoamTheme.ink.opacity(0.35))
                Text(OHText("🌍\(conquest.visitedCountryCount)国", "🌍\(conquest.visitedCountryCount) 國"))
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(FoamTheme.ink.opacity(0.45))
            }
            .font(FoamFont.bold(11, relativeTo: .caption2))
            .foregroundStyle(FoamTheme.ink)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.88), in: Capsule())
            .overlay {
                Capsule().strokeBorder(Color.white, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(OHText("日本と世界の制覇状況を開く", "查看日本與世界的探索進度"))
    }

    private func focusPins(matchingIDs: Set<String>, fallbackCoordinate: GeoCoordinate) {
        if filter != .all {
            filter = .all
        }
        let matching = model.memoryMapPins.filter { matchingIDs.contains($0.id) }
        guard !matching.isEmpty else {
            regionFocusRequest = MapRegionFocusRequest(
                pinID: nil,
                region: MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: fallbackCoordinate.latitude, longitude: fallbackCoordinate.longitude),
                    span: MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3)
                )
            )
            return
        }
        if matching.count == 1, let single = matching.first {
            regionFocusRequest = MapRegionFocusRequest(
                pinID: single.id,
                region: MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: single.coordinate.latitude, longitude: single.coordinate.longitude),
                    span: MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)
                )
            )
            return
        }
        let validCoords = matching.map(\.coordinate).filter { $0.latitude.isFinite && $0.longitude.isFinite }
        guard !validCoords.isEmpty else {
            regionFocusRequest = MapRegionFocusRequest(
                pinID: matching.first?.id,
                region: MemoriesInteractiveMapSurface<EmptyView, EmptyView>.safeRegion(
                    center: CLLocationCoordinate2D(latitude: fallbackCoordinate.latitude, longitude: fallbackCoordinate.longitude),
                    span: MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3)
                )
            )
            return
        }
        let lats = validCoords.map(\.latitude)
        let lons = validCoords.map(\.longitude)
        let minLat = lats.min() ?? fallbackCoordinate.latitude
        let maxLat = lats.max() ?? fallbackCoordinate.latitude
        let minLon = lons.min() ?? fallbackCoordinate.longitude
        let maxLon = lons.max() ?? fallbackCoordinate.longitude
        regionFocusRequest = MapRegionFocusRequest(
            pinID: matching.first?.id,
            region: MemoriesInteractiveMapSurface<EmptyView, EmptyView>.safeRegion(
                center: CLLocationCoordinate2D(latitude: (minLat + maxLat) * 0.5, longitude: (minLon + maxLon) * 0.5),
                span: MKCoordinateSpan(
                    latitudeDelta: max(0.05, (maxLat - minLat) * 1.45),
                    longitudeDelta: max(0.05, (maxLon - minLon) * 1.45)
                )
            )
        )
    }
}

struct MemoriesInteractiveMapSurface<TopLeading: View, Subheader: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let pins: [MemoryMapPin]
    @Binding var focusCoordinate: GeoCoordinate?
    var cornerRadius: CGFloat = 24
    var showsBorder: Bool = true
    var ignoresSafeArea: Bool = false
    var showsFullScreenButton: Bool = false
    var enableEmptyLocationFetch: Bool = false
    var emptyFilterResetAction: (() -> Void)? = nil
    var onOpenCalendar: (() -> Void)? = nil
    var onToggleFullScreen: (() -> Void)? = nil
    var onEmptyMapTap: ((CGPoint, CGSize) -> Void)? = nil
    var onUserInteractionChanged: ((Bool) -> Void)? = nil
    var initialPinID: String? = nil
    var initialRegion: MKCoordinateRegion? = nil
    @Binding private var regionFocusRequest: MapRegionFocusRequest?
    @ViewBuilder var fullScreenTopLeading: () -> TopLeading
    @ViewBuilder var fullScreenSubheader: () -> Subheader

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var annotationLayout = MapAnnotationLayout()
    @State private var annotations = MapRenderedAnnotations()
    @State private var mapSize = CGSize(width: 390, height: 500)
    @State private var locationFetcher = OneShotLocationFetcher()
    @State private var selectedPinID: String?
    @State private var selectedClusterPins: [MemoryMapPin]?
    @State private var detailRoute: MapDayRoute?
    @State private var viewerRoute: MapMediaViewerRoute?
    @State private var pendingDetailDateAfterViewer: Date?
    @State private var suppressEmptyTapUntil = Date.distantPast
    @State private var emptyTapTask: Task<Void, Never>?
    @State private var isCameraDragging = false
    @State private var hasAppliedInitialFit = false

    init(
        pins: [MemoryMapPin],
        focusCoordinate: Binding<GeoCoordinate?>,
        cornerRadius: CGFloat = 24,
        showsBorder: Bool = true,
        ignoresSafeArea: Bool = false,
        showsFullScreenButton: Bool = false,
        enableEmptyLocationFetch: Bool = false,
        emptyFilterResetAction: (() -> Void)? = nil,
        onOpenCalendar: (() -> Void)? = nil,
        onToggleFullScreen: (() -> Void)? = nil,
        onEmptyMapTap: ((CGPoint, CGSize) -> Void)? = nil,
        onUserInteractionChanged: ((Bool) -> Void)? = nil,
        initialPinID: String? = nil,
        initialRegion: MKCoordinateRegion? = nil,
        regionFocusRequest: Binding<MapRegionFocusRequest?> = .constant(nil),
        @ViewBuilder fullScreenTopLeading: @escaping () -> TopLeading = { EmptyView() },
        @ViewBuilder fullScreenSubheader: @escaping () -> Subheader = { EmptyView() }
    ) {
        self.pins = pins
        self._focusCoordinate = focusCoordinate
        self.cornerRadius = cornerRadius
        self.showsBorder = showsBorder
        self.ignoresSafeArea = ignoresSafeArea
        self.showsFullScreenButton = showsFullScreenButton
        self.enableEmptyLocationFetch = enableEmptyLocationFetch
        self.emptyFilterResetAction = emptyFilterResetAction
        self.onOpenCalendar = onOpenCalendar
        self.onToggleFullScreen = onToggleFullScreen
        self.onEmptyMapTap = onEmptyMapTap
        self.onUserInteractionChanged = onUserInteractionChanged
        self.initialPinID = initialPinID
        self.initialRegion = initialRegion
        self._regionFocusRequest = regionFocusRequest
        self.fullScreenTopLeading = fullScreenTopLeading
        self.fullScreenSubheader = fullScreenSubheader
    }

    private var selectedPin: MemoryMapPin? {
        guard let selectedPinID else { return nil }
        return pins.first(where: { $0.id == selectedPinID })
    }

    private var isAnyUserInteractionActive: Bool {
        selectedPinID != nil || selectedClusterPins != nil || detailRoute != nil || viewerRoute != nil || isCameraDragging
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack(alignment: .bottom) {
            if ignoresSafeArea {
                mapSurface.ignoresSafeArea()
            } else {
                mapSurface
                    .clipShape(shape)
                    .overlay {
                        if showsBorder {
                            shape.strokeBorder(Color.white.opacity(0.92), lineWidth: 2)
                        }
                    }
                    .shadow(color: FoamTheme.ink.opacity(0.12), radius: 12, y: 4)
            }

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    fullScreenTopLeading()
                    Spacer()
                    HStack(spacing: 8) {
                        if !pins.isEmpty {
                            fitAllButton
                        }
                        if showsFullScreenButton, let onToggleFullScreen {
                            fullScreenToggleButton(action: onToggleFullScreen)
                        }
                    }
                }
                .padding(ignoresSafeArea ? 14 : 12)
                .padding(.top, ignoresSafeArea ? 4 : 0)

                fullScreenSubheader()

                Spacer()
            }

            if pins.isEmpty {
                emptyStateCard
                    .padding(ignoresSafeArea ? 16 : 14)
                    .padding(.bottom, ignoresSafeArea ? 2 : 0)
            } else if let pin = selectedPin {
                selectedPinCard(pin: pin)
                    .padding(ignoresSafeArea ? 16 : 12)
                    .padding(.bottom, ignoresSafeArea ? 2 : 0)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let clusterPins = selectedClusterPins, !clusterPins.isEmpty {
                selectedClusterCard(pins: clusterPins)
                    .padding(ignoresSafeArea ? 16 : 12)
                    .padding(.bottom, ignoresSafeArea ? 2 : 0)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear {
            defer { refreshAnnotations(rebuildClusters: true) }
            if let initialRegion {
                selectedPinID = initialPinID
                cameraPosition = .region(initialRegion)
                hasAppliedInitialFit = true
                return
            }
            if let focusCoordinate {
                applyFocus(focusCoordinate)
                hasAppliedInitialFit = true
            } else if !hasAppliedInitialFit {
                fitAllPins(animated: false)
                hasAppliedInitialFit = true
            }
        }
        .task {
            if enableEmptyLocationFetch && pins.isEmpty && focusCoordinate == nil {
                if let currentCoord = await locationFetcher.fetchCurrentCoordinate(requestAuthorizationIfNeeded: false) {
                    if pins.isEmpty && focusCoordinate == nil {
                        centerCamera(on: currentCoord, spanDelta: 0.08)
                    }
                }
            }
        }
        .onChange(of: focusCoordinate) { _, newValue in
            if let newValue {
                applyFocus(newValue)
            }
        }
        .onChange(of: regionFocusRequest) { _, request in
            guard let request else { return }
            selectedClusterPins = nil
            selectedPinID = request.pinID
            let target = MapCameraPosition.region(request.region)
            if reduceMotion {
                cameraPosition = target
            } else {
                withAnimation(.easeInOut(duration: 0.35)) {
                    cameraPosition = target
                }
            }
            regionFocusRequest = nil
        }
        .onChange(of: pins) { oldPins, newPins in
            defer { refreshAnnotations(rebuildClusters: true) }
            selectedClusterPins = nil
            if let selectedPinID, !newPins.contains(where: { $0.id == selectedPinID }) {
                self.selectedPinID = nil
            }
            if oldPins.map(\.id) != newPins.map(\.id), !hasAppliedInitialFit || initialRegion == nil {
                if oldPins.isEmpty || Set(oldPins.map(\.dayKey)).intersection(Set(newPins.map(\.dayKey))).isEmpty {
                    fitAllPins(animated: false)
                }
            }
        }
        .onChange(of: isAnyUserInteractionActive) { _, active in
            onUserInteractionChanged?(active)
        }
        .onDisappear {
            emptyTapTask?.cancel()
            annotationLayout.cameraUpdateTask?.cancel()
            annotationLayout.cameraUpdateTask = nil
            annotationLayout.pendingCameraUpdate = nil
            annotationLayout.cameraIdleTask?.cancel()
            annotationLayout.cameraIdleTask = nil
            isCameraDragging = false
        }
        .fullScreenCover(item: $viewerRoute, onDismiss: {
            if let pendingDate = pendingDetailDateAfterViewer {
                pendingDetailDateAfterViewer = nil
                detailRoute = MapDayRoute(date: pendingDate)
            }
        }) { route in
            DayPhotoViewerSheet(
                dayKey: route.dayKey,
                initialPhotoID: route.initialPhotoID,
                scopedPhotoIDs: route.scopedPhotoIDs,
                headerTitle: route.headerTitle,
                onOpenDayDetail: { dayKey in
                    pendingDetailDateAfterViewer = parsedDate(fromDayKey: dayKey)
                }
            )
            .environment(model)
        }
        .fullScreenCover(item: $detailRoute) { route in
            DayDetailSheet(date: route.date) { coord in
                focusCoordinate = coord
            }
            .environment(model)
        }
    }

    static func safeRegion(center: CLLocationCoordinate2D, span: MKCoordinateSpan) -> MKCoordinateRegion {
        guard center.latitude.isFinite, center.longitude.isFinite,
              span.latitudeDelta.isFinite, span.longitudeDelta.isFinite else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 36.2048, longitude: 138.2529),
                span: MKCoordinateSpan(latitudeDelta: 12.0, longitudeDelta: 12.0)
            )
        }
        let wrappedLon = remainder(center.longitude, 360.0)
        let normalizedLon = min(180.0, max(-180.0, wrappedLon == -180.0 ? 180.0 : wrappedLon))
        let clampedLat = min(85.0, max(-85.0, center.latitude))
        let clampedLatDelta = min(150.0, max(0.0018, span.latitudeDelta))
        let clampedLonDelta = min(340.0, max(0.0018, span.longitudeDelta))
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: clampedLat, longitude: normalizedLon),
            span: MKCoordinateSpan(latitudeDelta: clampedLatDelta, longitudeDelta: clampedLonDelta)
        )
    }

    private var mapSurface: some View {
        let mergeAnimation: Animation? = reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.78)
        let currentAssetRevision = model.assetRevision

        return MapReader { proxy in
            Map(position: $cameraPosition) {
                ForEach(annotations.pins) { annotation in
                    let pin = annotation.pin
                    let isMerged = annotation.mergeOffset != nil
                    Annotation("", coordinate: annotation.coordinate, anchor: .bottom) {
                        Button {
                            handlePinTap(pin)
                        } label: {
                            MapSinglePinBadge(
                                model: model,
                                pin: pin,
                                isSelected: pin.id == selectedPinID,
                                isMerged: isMerged,
                                assetRevision: currentAssetRevision
                            )
                            .equatable()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(pin.title)
                        .offset(annotation.mergeOffset ?? .zero)
                        .scaleEffect(isMerged ? 0.32 : 1.0)
                        .opacity(isMerged ? 0 : 1)
                        .allowsHitTesting(!isMerged)
                        .animation(mergeAnimation, value: annotations.clusterRevision)
                        .environment(model)
                    }
                    .annotationTitles(.hidden)
                }

                ForEach(annotations.clusters) { annotation in
                    let cluster = annotation.cluster
                    Annotation("", coordinate: annotation.coordinate, anchor: .center) {
                        Button {
                            handleClusterTap(cluster)
                        } label: {
                            MapClusterPinBadge(
                                model: model,
                                count: cluster.items.count,
                                previewID: annotation.previewID,
                                assetRevision: currentAssetRevision
                            )
                            .equatable()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(OHText("\(cluster.items.count)件の思い出を拡大", "放大查看 \(cluster.items.count) 則回憶"))
                        .transition(.scale(scale: 0.55).combined(with: .opacity))
                        .animation(mergeAnimation, value: annotations.clusterRevision)
                        .environment(model)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .onMapCameraChange(frequency: .continuous) { context in
                scheduleCameraUpdate(region: context.region, rect: context.rect, ended: false)
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                scheduleCameraUpdate(region: context.region, rect: context.rect, ended: true)
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
                if newSize.width > 0, newSize.height > 0, newSize != mapSize {
                    mapSize = newSize
                    refreshAnnotations(rebuildClusters: true)
                }
            }
            .onTapGesture(coordinateSpace: .local) { tapPoint in
                let currentSize = mapSize
                emptyTapTask?.cancel()
                emptyTapTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(45))
                    guard !Task.isCancelled else { return }
                    guard Date.now >= suppressEmptyTapUntil else { return }

                    if selectedPinID != nil || selectedClusterPins != nil {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            selectedPinID = nil
                            selectedClusterPins = nil
                        }
                        return
                    }

                    guard let onEmptyMapTap,
                          !isTapNearRenderedAnnotation(tapPoint, proxy: proxy) else { return }
                    onEmptyMapTap(tapPoint, currentSize)
                }
            }
        }
    }

    private func isTapNearRenderedAnnotation(_ point: CGPoint, proxy: MapProxy) -> Bool {
        if point.x >= mapSize.width - 96 && point.y <= 60 {
            return true
        }
        for annotation in annotations.pins where annotation.mergeOffset == nil {
            if let screenPoint = proxy.convert(annotation.coordinate, to: .local) {
                let dx = point.x - screenPoint.x
                let dy = point.y - screenPoint.y
                if abs(dx) <= 38 && dy >= -68 && dy <= 24 {
                    return true
                }
            }
        }
        for annotation in annotations.clusters {
            if let screenPoint = proxy.convert(annotation.coordinate, to: .local) {
                let dx = point.x - screenPoint.x
                let dy = point.y - screenPoint.y
                if dx * dx + dy * dy <= 42 * 42 {
                    return true
                }
            }
        }
        return false
    }

    private var fitAllButton: some View {
        Button {
            suppressEmptyTapUntil = Date.now.addingTimeInterval(0.35)
            fitAllPins(animated: true)
        } label: {
            Image(systemName: "scope")
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(FoamTheme.ink)
                .frame(width: 36, height: 36)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.88), lineWidth: 1)
                }
                .shadow(color: FoamTheme.ink.opacity(0.12), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(OHText("すべての思い出を表示", "顯示所有回憶"))
    }

    private func fullScreenToggleButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11.5, weight: .bold))
                Text(OHText("全画面", "全螢幕"))
                    .font(FoamFont.bold(12, relativeTo: .caption))
            }
            .foregroundStyle(FoamTheme.ink)
            .padding(.horizontal, 11)
            .frame(height: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay {
                Capsule().strokeBorder(Color.white.opacity(0.88), lineWidth: 1)
            }
            .shadow(color: FoamTheme.ink.opacity(0.12), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }

    private func handlePinTap(_ pin: MemoryMapPin) {
        emptyTapTask?.cancel()
        suppressEmptyTapUntil = Date.now.addingTimeInterval(0.35)
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.72)) {
            selectedClusterPins = nil
            selectedPinID = pin.id
        }
    }

    private func handleClusterTap(_ cluster: MapViewportCluster<MemoryMapPin>) {
        emptyTapTask?.cancel()
        suppressEmptyTapUntil = Date.now.addingTimeInterval(0.45)

        let validCoords = cluster.items.map(\.coordinate).filter { $0.latitude.isFinite && $0.longitude.isFinite }
        let lats = validCoords.map(\.latitude)
        let lons = validCoords.map(\.longitude)
        let minLat = lats.min() ?? cluster.coordinate.latitude
        let maxLat = lats.max() ?? cluster.coordinate.latitude
        let minLon = lons.min() ?? cluster.coordinate.longitude
        let maxLon = lons.max() ?? cluster.coordinate.longitude
        let latSpread = max(0, maxLat - minLat)
        let lonSpread = max(0, maxLon - minLon)
        let firstCoord = validCoords.first ?? cluster.coordinate
        let physicallySameSpot = validCoords.allSatisfy { $0.distanceMeters(to: firstCoord) <= 20 }

        if !physicallySameSpot {
            selectedPinID = nil
            selectedClusterPins = nil
            let spanLat = max(latSpread * 2.4, 0.0018)
            let spanLon = max(lonSpread * 2.4, 0.0018)
            let target = MapCameraPosition.region(
                Self.safeRegion(
                    center: CLLocationCoordinate2D(latitude: (minLat + maxLat) * 0.5, longitude: (minLon + maxLon) * 0.5),
                    span: MKCoordinateSpan(latitudeDelta: spanLat, longitudeDelta: spanLon)
                )
            )
            if reduceMotion {
                cameraPosition = target
            } else {
                withAnimation(.easeInOut(duration: 0.32)) {
                    cameraPosition = target
                }
            }
        } else {
            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.78)) {
                selectedPinID = nil
                selectedClusterPins = cluster.items
            }
        }
    }

    private func scheduleCameraUpdate(region: MKCoordinateRegion, rect: MKMapRect, ended: Bool) {
        let layout = annotationLayout
        if let existing = layout.pendingCameraUpdate {
            layout.pendingCameraUpdate = (region, rect, existing.ended || ended)
        } else {
            layout.pendingCameraUpdate = (region, rect, ended)
        }
        guard layout.cameraUpdateTask == nil else { return }
        layout.cameraUpdateTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else {
                layout.cameraUpdateTask = nil
                layout.pendingCameraUpdate = nil
                return
            }
            let pending = layout.pendingCameraUpdate
            layout.pendingCameraUpdate = nil
            layout.cameraUpdateTask = nil
            guard let pending else { return }
            updateCamera(region: pending.region, rect: pending.rect, ended: pending.ended)
            if !pending.ended {
                markCameraActivity()
            }
        }
    }

    private func updateCamera(region: MKCoordinateRegion, rect: MKMapRect, ended: Bool) {
        annotationLayout.region = region
        annotationLayout.rect = rect
        let now = ContinuousClock.now
        let zoomChanged = annotationLayout.zoomChanged(to: region.span, tolerance: ended ? 0 : 0.02)
        if zoomChanged && (ended || now >= annotationLayout.nextZoomUpdate) {
            annotationLayout.nextZoomUpdate = now + .milliseconds(50)
            refreshAnnotations(rebuildClusters: true)
        } else if annotationLayout.viewportMoved(to: rect) {
            refreshAnnotations(rebuildClusters: false)
        }
    }

    private func refreshAnnotations(rebuildClusters: Bool) {
        let cameraRegion = cameraPosition.region ?? initialRegion
        if rebuildClusters {
            let span = annotationLayout.region?.span ?? cameraRegion?.span
                ?? MKCoordinateSpan(latitudeDelta: 12, longitudeDelta: 12)
            annotationLayout.rebuild(pins: pins, span: span, mapSize: mapSize)
        }
        let rendered = annotationLayout.renderedAnnotations(mapSize: mapSize, initialRegion: cameraRegion)
        if annotations != rendered {
            annotations = rendered
        }
    }

    private func markCameraActivity() {
        guard onUserInteractionChanged != nil else { return }
        let layout = annotationLayout
        layout.cameraIdleDeadline = .now + .seconds(2.2)
        guard layout.cameraIdleTask == nil else { return }
        isCameraDragging = true
        layout.cameraIdleTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await ContinuousClock().sleep(until: layout.cameraIdleDeadline)
                guard !Task.isCancelled else { return }
                if ContinuousClock.now >= layout.cameraIdleDeadline {
                    layout.cameraIdleTask = nil
                    isCameraDragging = false
                    return
                }
            }
        }
    }

    private func selectedClusterCard(pins: [MemoryMapPin]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(OHText("この場所の思い出（\(pins.count)件）", "這裡的回憶（\(pins.count) 則）"), systemImage: "mappin.and.ellipse")
                    .font(FoamFont.bold(15, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink)
                Spacer()
                Button {
                    suppressEmptyTapUntil = Date.now.addingTimeInterval(0.30)
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        selectedClusterPins = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(FoamTheme.ink.opacity(0.55))
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.7), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(OHText("閉じる", "關閉"))
            }

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(pins) { pin in
                        Button {
                            suppressEmptyTapUntil = Date.now.addingTimeInterval(0.30)
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                                selectedClusterPins = nil
                                selectedPinID = pin.id
                            }
                        } label: {
                            HStack(spacing: 10) {
                                pinCardHeaderBadge(pin: pin)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(parsedDate(fromDayKey: pin.dayKey)
                                        .formatted(.dateTime.year().month().day().locale(Locale(identifier: OHText("ja_JP", "zh_Hant_TW")))))
                                        .font(FoamFont.bold(11.5, relativeTo: .caption2))
                                        .foregroundStyle(FoamTheme.warmAccent)
                                    Text(pin.title)
                                        .font(FoamFont.bold(14, relativeTo: .subheadline))
                                        .foregroundStyle(FoamTheme.ink)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.42))
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if pin.id != pins.last?.id {
                            Divider().overlay(FoamTheme.ink.opacity(0.08))
                        }
                    }
                }
            }
            .frame(maxHeight: 200)
        }
        .padding(14)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(24),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 5.1,
                wobbleScale: 0.3,
                animated: false,
                milkyFillOpacity: 0.88
            )
        }
        .shadow(color: FoamTheme.ink.opacity(0.14), radius: 12, y: 4)
    }

    private func openViewer(for pin: MemoryMapPin, initialPhotoID: UUID) {
        viewerRoute = MapMediaViewerRoute(
            dayKey: pin.dayKey,
            initialPhotoID: initialPhotoID,
            scopedPhotoIDs: pin.photoIDs,
            headerTitle: pin.title
        )
    }

    private func selectedPinCard(pin: MemoryMapPin) -> some View {
        let dayDate = parsedDate(fromDayKey: pin.dayKey)
        let localMemo = model.localMemoText(forDayKey: pin.dayKey).trimmingCharacters(in: .whitespacesAndNewlines)
        let partnerMemo = model.partnerMemoText(forDayKey: pin.dayKey)?.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                pinCardHeaderBadge(pin: pin)

                VStack(alignment: .leading, spacing: 3) {
                    Text(dayDate.formatted(.dateTime.year().month().day().locale(Locale(identifier: OHText("ja_JP", "zh_Hant_TW")))))
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.warmAccent)

                    Text(pin.title)
                        .font(FoamFont.bold(16, relativeTo: .headline))
                        .foregroundStyle(FoamTheme.ink)
                        .lineLimit(1)

                    if let subtitle = pin.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(FoamFont.regular(12, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.65))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    suppressEmptyTapUntil = Date.now.addingTimeInterval(0.30)
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        selectedPinID = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(FoamTheme.ink.opacity(0.55))
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.7), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(OHText("閉じる", "關閉"))
            }

            if pin.hasPhotos {
                pinCardMediaStrip(pin: pin)
            }

            if !localMemo.isEmpty {
                HStack(spacing: 6) {
                    UserAvatarView(image: model.localAvatarImage, bubbleColor: model.localBubbleColor, size: 22)
                    Text(localMemo)
                        .font(FoamFont.regular(13, relativeTo: .footnote))
                        .foregroundStyle(FoamTheme.ink.opacity(0.84))
                        .lineLimit(2)
                }
            }
            if let partnerMemo, !partnerMemo.isEmpty {
                HStack(spacing: 6) {
                    UserAvatarView(
                        image: model.partnerAvatarImage,
                        bubbleColor: model.partnerBubbleColor ?? .sakuraPink,
                        size: 22
                    )
                    Text(partnerMemo)
                        .font(FoamFont.regular(13, relativeTo: .footnote))
                        .foregroundStyle(FoamTheme.ink.opacity(0.84))
                        .lineLimit(2)
                }
            }

            if pin.hasPhotos, let firstID = pin.photoIDs.first {
                HStack(spacing: 8) {
                    Button {
                        openViewer(for: pin, initialPhotoID: firstID)
                    } label: {
                        Label(OHText("写真を見る（\(pin.photoIDs.count)件）", "查看照片與影片（\(pin.photoIDs.count) 項）"), systemImage: "photo.on.rectangle")
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(FoamCardActionStyle(fullWidth: true))

                    Button {
                        detailRoute = MapDayRoute(date: dayDate)
                    } label: {
                        Text(OHText("この日の詳細", "當天詳情"))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(FoamCardActionStyle(fullWidth: true))
                }
            } else {
                Button {
                    detailRoute = MapDayRoute(date: dayDate)
                } label: {
                    Text(OHText("この日の詳細を見る", "查看當天詳情"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(FoamCardActionStyle(fullWidth: true))
            }
        }
        .padding(14)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(24),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 5.1,
                wobbleScale: 0.3,
                animated: false,
                milkyFillOpacity: 0.88
            )
        }
        .shadow(color: FoamTheme.ink.opacity(0.14), radius: 12, y: 4)
    }

    @ViewBuilder
    private func pinCardHeaderBadge(pin: MemoryMapPin) -> some View {
        if pin.hasPhotos, let firstID = pin.photoIDs.first {
            let mediaItem = model.mediaAttachment(id: firstID)
            let isVideo = mediaItem?.mediaKind == .video
            Button {
                openViewer(for: pin, initialPhotoID: firstID)
            } label: {
                ZStack {
                    MapPinThumbnail(
                    model: model,
                    photoID: firstID,
                    thumbnailAssetID: mediaItem?.thumbnailAssetID,
                    assetRevision: model.assetRevision
                ) {
                        FoamTheme.cream.opacity(0.85)
                        Image(systemName: isVideo ? "video.fill" : "photo")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(FoamTheme.warmAccent)
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5)
                }
                .overlay {
                    if isVideo {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(Color.black.opacity(0.55), in: Circle())
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(OHText("\(pin.title)の写真を開く", isVideo ? "開啟「\(pin.title)」的影片" : "開啟「\(pin.title)」的照片"))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(FoamTheme.cream.opacity(0.85))
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(FoamTheme.warmAccent)
            }
            .frame(width: 56, height: 56)
        }
    }

    private func pinCardMediaStrip(pin: MemoryMapPin) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(pin.photoIDs, id: \.self) { photoID in
                    let mediaItem = model.mediaAttachment(id: photoID)
                    let isVideo = mediaItem?.mediaKind == .video
                    Button {
                        openViewer(for: pin, initialPhotoID: photoID)
                    } label: {
                        ZStack {
                            MapPinThumbnail(
                                model: model,
                                photoID: photoID,
                                thumbnailAssetID: mediaItem?.thumbnailAssetID,
                                assetRevision: model.assetRevision
                            ) {
                                ZStack {
                                    Color.white.opacity(0.7)
                                    Image(systemName: isVideo ? "video.fill" : "photo")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(FoamTheme.ink.opacity(0.6))
                                }
                            }
                        }
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.9), lineWidth: 1.2)
                        }
                        .overlay(alignment: .bottomLeading) {
                            if isVideo {
                                HStack(spacing: 2) {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 8, weight: .bold))
                                    if let sec = mediaItem?.durationSeconds {
                                        Text(formattedDuration(sec))
                                            .font(.system(size: 9, weight: .bold).monospacedDigit())
                                    }
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.62), in: Capsule())
                                .padding(4)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isVideo ? OHText("動画を開く", "開啟影片") : OHText("写真を開く", "開啟照片"))
                }
            }
        }
    }

    private func formattedDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            if let emptyFilterResetAction {
                Text(OHText("この条件に一致するスポットがありません", "沒有符合條件的地點"))
                    .font(FoamFont.bold(15, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink)
                Button(OHText("すべて表示", "顯示全部"), action: emptyFilterResetAction)
                    .buttonStyle(FoamCardActionStyle(fullWidth: false))
            } else {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(FoamTheme.warmAccent)
                Text(OHText("ふたりの思い出マップ", "兩人的回憶地圖"))
                    .font(FoamFont.bold(17, relativeTo: .headline))
                    .foregroundStyle(FoamTheme.ink)
                Text(OHText("カレンダーの日別ページから写真・動画や場所タグを追加すると、思い出の場所がここに並びます。", "在行事曆中選一天，加入照片、影片或地點標籤，這裡就會顯示你們留下回憶的地方。"))
                    .font(FoamFont.regular(13.5, relativeTo: .footnote))
                    .foregroundStyle(FoamTheme.ink.opacity(0.74))
                    .multilineTextAlignment(.center)
                if let onOpenCalendar {
                    Button(OHText("カレンダーを開く", "開啟行事曆"), action: onOpenCalendar)
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                        .padding(.top, 2)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(24),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 6.2,
                wobbleScale: 0.35,
                animated: false,
                milkyFillOpacity: 0.88
            )
        }
        .shadow(color: FoamTheme.ink.opacity(0.10), radius: 10, y: 3)
    }

    private func applyFocus(_ target: GeoCoordinate) {
        if let matched = pins.min(by: {
            $0.coordinate.distanceMeters(to: target) < $1.coordinate.distanceMeters(to: target)
        }), matched.coordinate.distanceMeters(to: target) < 250 {
            selectedPinID = matched.id
            centerCamera(on: matched.coordinate, spanDelta: 0.015)
        } else {
            centerCamera(on: target, spanDelta: 0.015)
        }
        focusCoordinate = nil
    }

    private func centerCamera(on coordinate: GeoCoordinate, spanDelta: Double) {
        cameraPosition = .region(
            Self.safeRegion(
                center: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
                span: MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
            )
        )
    }

    private func fitAllPins(animated: Bool) {
        let validCoords = pins.map(\.coordinate).filter { $0.latitude.isFinite && $0.longitude.isFinite }
        guard !validCoords.isEmpty else {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: 36.2048, longitude: 138.2529),
                    span: MKCoordinateSpan(latitudeDelta: 12.0, longitudeDelta: 12.0)
                )
            )
            return
        }
        let lats = validCoords.map(\.latitude)
        let lons = validCoords.map(\.longitude)
        let minLat = lats.min() ?? 36.2048
        let maxLat = lats.max() ?? 36.2048
        let minLon = lons.min() ?? 138.2529
        let maxLon = lons.max() ?? 138.2529
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) * 0.5,
            longitude: (minLon + maxLon) * 0.5
        )
        let latDelta = max(0.03, (maxLat - minLat) * 1.45)
        let lonDelta = max(0.03, (maxLon - minLon) * 1.45)
        let target = MapCameraPosition.region(
            Self.safeRegion(
                center: center,
                span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
            )
        )
        if animated && !reduceMotion {
            withAnimation(.easeInOut(duration: 0.35)) {
                cameraPosition = target
            }
        } else {
            cameraPosition = target
        }
    }

    private func parsedDate(fromDayKey dayKey: String) -> Date {
        let parts = dayKey.split(separator: "-")
        if parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) {
            return CalendarDateValue(year: y, month: m, day: d).toDate()
        }
        return .now
    }
}


private struct MapSinglePinBadge: View, Equatable {
    let model: AppModel
    let pin: MemoryMapPin
    let isSelected: Bool
    let isMerged: Bool
    let assetRevision: Int

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pin == rhs.pin
            && lhs.isSelected == rhs.isSelected
            && lhs.isMerged == rhs.isMerged
            && lhs.assetRevision == rhs.assetRevision
    }

    var body: some View {
        if let primaryPhotoID = pin.photoIDs.first {
            let mediaItem = model.mediaAttachment(id: primaryPhotoID)
            let hasVideo = pin.photoIDs.count == 1
                ? mediaItem?.mediaKind == .video
                : pin.photoIDs.contains { model.mediaAttachment(id: $0)?.mediaKind == .video }
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        MapPinThumbnail(
                            model: model,
                            photoID: primaryPhotoID,
                            thumbnailAssetID: mediaItem?.thumbnailAssetID,
                            assetRevision: assetRevision,
                            loadsImage: !isMerged
                        ) {
                            ZStack {
                                FoamTheme.cream
                                Image(systemName: hasVideo ? "video.fill" : "photo")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.7))
                            }
                        }
                    }
                    .frame(width: 50, height: 50)
                    .clipShape(Circle())
                    .overlay {
                        Circle()
                            .strokeBorder(isSelected ? FoamTheme.warmAccent : Color.white, lineWidth: isSelected ? 3 : 2.5)
                    }
                    .shadow(color: FoamTheme.ink.opacity(0.24), radius: 5, y: 2)

                    if pin.photoIDs.count > 1 {
                        Text("\(pin.photoIDs.count)")
                            .font(FoamFont.bold(10.5, relativeTo: .caption2))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(FoamTheme.ink, in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(Color.white, lineWidth: 1)
                            }
                            .offset(x: 4, y: -4)
                    } else if hasVideo {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white, FoamTheme.ink)
                            .offset(x: 3, y: -3)
                    }
                }

                if pin.hasPlaceTags || pin.title != MemoryMapPinBuilder.formattedDayTitle(pin.dayKey) {
                    Text(pin.title)
                        .font(FoamFont.bold(10.5, relativeTo: .caption2))
                        .foregroundStyle(FoamTheme.ink)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.92), in: Capsule())
                        .shadow(color: FoamTheme.ink.opacity(0.12), radius: 2, y: 1)
                }
            }
            .scaleEffect(isSelected ? 1.12 : 1.0)
        } else {
            HStack(spacing: 4) {
                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(FoamTheme.warmAccent)
                Text(pin.title)
                    .font(FoamFont.bold(12, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                Capsule()
                    .fill(Color.white.opacity(0.95))
                    .overlay {
                        Capsule().strokeBorder(
                            isSelected ? FoamTheme.warmAccent : FoamTheme.ink.opacity(0.18),
                            lineWidth: isSelected ? 2 : 1
                        )
                    }
                    .shadow(color: FoamTheme.ink.opacity(0.18), radius: 5, y: 2)
            }
            .scaleEffect(isSelected ? 1.12 : 1.0)
        }
    }
}

private struct MapClusterPinBadge: View, Equatable {
    let model: AppModel
    let count: Int
    let previewID: UUID?
    let assetRevision: Int

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.count == rhs.count
            && lhs.previewID == rhs.previewID
            && lhs.assetRevision == rhs.assetRevision
    }

    var body: some View {
        let thumbnailAssetID = previewID.flatMap { model.mediaAttachment(id: $0)?.thumbnailAssetID }

        VStack(spacing: 3) {
            ZStack(alignment: .topTrailing) {
                Circle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 50, height: 50)
                    .offset(x: 4, y: 4)
                    .shadow(color: FoamTheme.ink.opacity(0.14), radius: 3, y: 1)

                Group {
                    MapPinThumbnail(
                        model: model,
                        photoID: previewID,
                        thumbnailAssetID: thumbnailAssetID,
                        assetRevision: assetRevision
                    ) {
                        ZStack {
                            FoamTheme.cream
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(FoamTheme.warmAccent)
                        }
                    }
                }
                .frame(width: 50, height: 50)
                .clipShape(Circle())
                .overlay {
                    Circle().strokeBorder(Color.white, lineWidth: 2.5)
                }
                .shadow(color: FoamTheme.ink.opacity(0.24), radius: 5, y: 2)

                Text("\(count)")
                    .font(FoamFont.bold(11, relativeTo: .caption2))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(FoamTheme.warmAccent, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(Color.white, lineWidth: 1.5)
                    }
                    .offset(x: 6, y: -5)
            }

            Text(OHText("\(count)件", "\(count) 項"))
                .font(FoamFont.bold(10.5, relativeTo: .caption2))
                .foregroundStyle(FoamTheme.ink)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.92), in: Capsule())
                .shadow(color: FoamTheme.ink.opacity(0.12), radius: 2, y: 1)
        }
    }
}

private struct MapPinThumbnail<Placeholder: View>: View {
    @Environment(\.displayScale) private var displayScale
    @State private var loaded: (request: Request, image: UIImage)?

    let model: AppModel
    let photoID: UUID?
    let thumbnailAssetID: UUID?
    let assetRevision: Int
    var loadsImage = true
    @ViewBuilder let placeholder: () -> Placeholder

    private struct Request: Equatable {
        let photoID: UUID
        let thumbnailAssetID: UUID?
        let maxPixelSize: Int
        let assetRevision: Int
    }

    var body: some View {
        let request = photoID.map {
            Request(
                photoID: $0,
                thumbnailAssetID: thumbnailAssetID,
                maxPixelSize: Int(ceil(64 * displayScale)),
                assetRevision: assetRevision
            )
        }

        Group {
            if let loaded, loaded.request == request {
                Image(uiImage: loaded.image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: loadsImage ? request : nil) {
            guard loadsImage, let request, loaded?.request != request else { return }
            let preferredID = request.thumbnailAssetID ?? request.photoID
            var image = await model.dayThumbnailImage(id: preferredID, maxPixelSize: request.maxPixelSize)
            if image == nil, preferredID != request.photoID, !Task.isCancelled {
                image = await model.dayThumbnailImage(id: request.photoID, maxPixelSize: request.maxPixelSize)
            }
            guard !Task.isCancelled, request.assetRevision == model.assetRevision else { return }
            loaded = image.map { (request, $0) }
        }
    }
}

private struct MapSingleAnnotation: Identifiable, Equatable {
    let pin: MemoryMapPin
    let point: MKMapPoint
    let mergeOffset: CGSize?

    var id: String { pin.id }
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pin == rhs.pin && lhs.mergeOffset == rhs.mergeOffset
    }
}

private struct MapClusterAnnotation: Identifiable, Equatable {
    let cluster: MapViewportCluster<MemoryMapPin>
    let point: MKMapPoint
    let previewID: UUID?

    var id: String { cluster.id }
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: cluster.coordinate.latitude, longitude: cluster.coordinate.longitude)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.cluster.coordinate == rhs.cluster.coordinate && lhs.cluster.items == rhs.cluster.items
    }
}

private struct MapRenderedAnnotations: Equatable {
    var pins: [MapSingleAnnotation] = []
    var clusters: [MapClusterAnnotation] = []
    var clusterRevision = 0
}

@MainActor
private final class MapAnnotationLayout {
    var region: MKCoordinateRegion?
    var rect: MKMapRect?
    var nextZoomUpdate = ContinuousClock.Instant.now
    var pendingCameraUpdate: (region: MKCoordinateRegion, rect: MKMapRect, ended: Bool)?
    var cameraUpdateTask: Task<Void, Never>?
    var cameraIdleDeadline = ContinuousClock.Instant.now
    var cameraIdleTask: Task<Void, Never>?

    private var renderedRect: MKMapRect?
    private var span: MKCoordinateSpan?
    private var clusterIDs: [String] = []
    private var allAnnotations = MapRenderedAnnotations()

    func zoomChanged(to next: MKCoordinateSpan, tolerance: Double) -> Bool {
        guard let span else { return true }
        return abs(next.latitudeDelta - span.latitudeDelta) > max(span.latitudeDelta, 1e-6) * tolerance
            || abs(next.longitudeDelta - span.longitudeDelta) > max(span.longitudeDelta, 1e-6) * tolerance
    }

    func viewportMoved(to rect: MKMapRect) -> Bool {
        guard let renderedRect else { return true }
        let xShift = abs(remainder(rect.midX - renderedRect.midX, MKMapRect.world.width))
        return xShift > renderedRect.width * 0.2
            || abs(rect.midY - renderedRect.midY) > renderedRect.height * 0.2
            || abs(rect.width - renderedRect.width) > renderedRect.width * 0.15
            || abs(rect.height - renderedRect.height) > renderedRect.height * 0.15
    }

    func rebuild(pins: [MemoryMapPin], span: MKCoordinateSpan, mapSize: CGSize) {
        self.span = span
        let clusters = MapViewportClusterer.cluster(
            items: pins,
            coordinate: \.coordinate,
            spanLatitudeDelta: span.latitudeDelta,
            spanLongitudeDelta: span.longitudeDelta,
            viewportWidth: max(1, mapSize.width),
            viewportHeight: max(1, mapSize.height),
            minimumPointDistance: 58
        )
        let ids = clusters.map(\.id)
        if clusterIDs != ids {
            clusterIDs = ids
            allAnnotations.clusterRevision &+= 1
        }

        let ptPerLat = max(1, mapSize.height) / max(span.latitudeDelta, 1e-6)
        let ptPerLon = max(1, mapSize.width) / max(span.longitudeDelta, 1e-6)
        var offsets: [String: CGSize] = [:]
        allAnnotations.clusters = clusters.compactMap { cluster in
            guard cluster.isCluster else { return nil }
            for pin in cluster.items {
                let dx = remainder(cluster.coordinate.longitude - pin.coordinate.longitude, 360) * ptPerLon
                let dy = (pin.coordinate.latitude - cluster.coordinate.latitude) * ptPerLat
                offsets[pin.id] = CGSize(width: min(max(dx, -160), 160), height: min(max(dy, -160), 160))
            }
            return MapClusterAnnotation(
                cluster: cluster,
                point: MKMapPoint(CLLocationCoordinate2D(
                    latitude: cluster.coordinate.latitude, longitude: cluster.coordinate.longitude
                )),
                previewID: cluster.items.first(where: \.hasPhotos)?.photoIDs.first
            )
        }
        allAnnotations.pins = pins.map { pin in
            MapSingleAnnotation(
                pin: pin,
                point: MKMapPoint(CLLocationCoordinate2D(latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude)),
                mergeOffset: offsets[pin.id]
            )
        }
    }

    func renderedAnnotations(mapSize: CGSize, initialRegion: MKCoordinateRegion?) -> MapRenderedAnnotations {
        guard let rect = rect ?? initialRegion?.mapAnnotationRect,
              rect.midX.isFinite, rect.midY.isFinite,
              rect.minY.isFinite, rect.maxY.isFinite,
              rect.width > 0, rect.height > 0 else {
            renderedRect = nil
            return allAnnotations
        }
        renderedRect = rect
        // Keep room for panning between updates and for badges moving toward their cluster.
        let xPadding = rect.width * max(0.5, 180 / max(1, Double(mapSize.width)))
        let yPadding = rect.height * max(0.5, 180 / max(1, Double(mapSize.height)))
        guard xPadding.isFinite, yPadding.isFinite else {
            return allAnnotations
        }
        let lowerY = rect.minY - yPadding
        let upperY = rect.maxY + yPadding
        guard lowerY.isFinite, upperY.isFinite, lowerY <= upperY else {
            return allAnnotations
        }
        let yRange = lowerY...upperY
        let halfWidth = rect.width * 0.5 + xPadding
        let midX = rect.midX
        let worldWidth = MKMapRect.world.width

        func contains(_ point: MKMapPoint) -> Bool {
            point.x.isFinite && point.y.isFinite
                && yRange.contains(point.y)
                && abs(remainder(point.x - midX, worldWidth)) <= halfWidth
        }
        return MapRenderedAnnotations(
            pins: allAnnotations.pins.filter { contains($0.point) },
            clusters: allAnnotations.clusters.filter { contains($0.point) },
            clusterRevision: allAnnotations.clusterRevision
        )
    }
}

private extension MKCoordinateRegion {
    var mapAnnotationRect: MKMapRect {
        let clampedLat = min(85.0, max(-85.0, center.latitude))
        let clampedLon = min(180.0, max(-180.0, center.longitude))
        let x = MKMapPoint(CLLocationCoordinate2D(latitude: clampedLat, longitude: clampedLon)).x
        let northLat = min(85.0, max(-85.0, clampedLat + span.latitudeDelta * 0.5))
        let southLat = min(85.0, max(-85.0, clampedLat - span.latitudeDelta * 0.5))
        let north = MKMapPoint(CLLocationCoordinate2D(latitude: northLat, longitude: clampedLon))
        let south = MKMapPoint(CLLocationCoordinate2D(latitude: southLat, longitude: clampedLon))
        let width = max(1.0, MKMapRect.world.width * min(1.0, max(0.0001, span.longitudeDelta) / 360.0))
        let height = max(1.0, south.y - north.y)
        return MKMapRect(x: x - width * 0.5, y: north.y, width: width, height: height)
    }
}
