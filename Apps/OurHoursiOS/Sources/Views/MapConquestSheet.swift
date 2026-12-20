import OurHoursCore
import SwiftUI

enum MapConquestTab: String, CaseIterable, Identifiable {
    case japan
    case world

    var id: String { rawValue }

    var title: String {
        switch self {
        case .japan: OHText("日本 (47都道府県)", "日本（47 都道府縣）")
        case .world: OHText("世界 (国・地域)", "世界（國家與地區）")
        }
    }
}

struct MapConquestSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var initialTab: MapConquestTab = .japan
    let onFocusPrefecture: (VisitedPrefectureEntry) -> Void
    let onFocusCountry: (VisitedCountryEntry) -> Void

    @State private var selectedTab: MapConquestTab
    @State private var selectedPrefecture: JapanPrefecture? = nil
    @State private var selectedCountryCode: String? = nil

    init(
        initialTab: MapConquestTab = .japan,
        onFocusPrefecture: @escaping (VisitedPrefectureEntry) -> Void,
        onFocusCountry: @escaping (VisitedCountryEntry) -> Void
    ) {
        self.initialTab = initialTab
        self.onFocusPrefecture = onFocusPrefecture
        self.onFocusCountry = onFocusCountry
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        let summary = model.mapConquestSummary

        NavigationStack {
            ZStack {
                FoamTheme.sky(together: model.isTogetherNow).ignoresSafeArea()
                FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true).ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        Picker(OHText("制覇エリア", "探索區域"), selection: $selectedTab) {
                            ForEach(MapConquestTab.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)

                        if selectedTab == .japan {
                            japanSection(summary: summary)
                        } else {
                            worldSection(summary: summary)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(OHText("ふたりで制覇マップ", "兩人的足跡地圖"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(OHText("閉じる", "關閉")) { dismiss() }
                        .fontWeight(.bold)
                }
            }
        }
        .preferredColorScheme(.light)
        .font(FoamFont.medium(16))
        .foregroundStyle(FoamTheme.ink)
        .task {
            await model.refreshMapRegionsIfNeeded()
        }
    }

    // MARK: - Japan 47

    @ViewBuilder
    private func japanSection(summary: MapConquestSummary) -> some View {
        let ratioText = String(
            format: "%.1f%%",
            Double(summary.visitedPrefectureCount) / Double(MapConquestSummary.totalJapanPrefectures) * 100.0
        )

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(OHText("🇯🇵 日本 \(summary.visitedPrefectureCount) / 47 都道府県", "🇯🇵 日本 \(summary.visitedPrefectureCount) / 47 都道府縣"))
                    .font(FoamFont.bold(17, relativeTo: .headline))
                    .foregroundStyle(FoamTheme.ink)
                Spacer()
                Text(ratioText)
                    .font(FoamFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.warmAccent)
            }

            ProgressView(
                value: Double(summary.visitedPrefectureCount),
                total: Double(MapConquestSummary.totalJapanPrefectures)
            )
            .tint(FoamTheme.warmAccent)

            JapanTileMapView(
                visitedByCode: summary.visitedPrefectureByCode,
                selectedPrefecture: $selectedPrefecture
            )

            if let selectedPrefecture {
                if let entry = summary.visitedPrefectureByCode[selectedPrefecture.code] {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selectedPrefecture.name)
                                .font(FoamFont.bold(15, relativeTo: .subheadline))
                            Text(OHText("\(entry.pinIDs.count)スポット · \(entry.dayCount)日分（最新 \(entry.latestDayKey.replacingOccurrences(of: "-", with: "/"))）", "\(entry.pinIDs.count) 個地點 · 共 \(entry.dayCount) 天（最近一次：\(entry.latestDayKey.replacingOccurrences(of: "-", with: "/"))）"))
                                .font(FoamFont.regular(12, relativeTo: .caption))
                                .foregroundStyle(FoamTheme.ink.opacity(0.68))
                        }
                        Spacer()
                        Button(OHText("マップで見る", "在地圖上查看")) {
                            onFocusPrefecture(entry)
                            dismiss()
                        }
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    Text(OHText("\(selectedPrefecture.name) · まだ訪れていません", "\(selectedPrefecture.name) · 還沒去過"))
                        .font(FoamFont.regular(12.5, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.64))
                        .padding(.top, 2)
                }
            } else {
                Text(OHText("タイルをタップすると訪問スポットを確認できます", "點選方格，看看去過哪些地方"))
                    .font(FoamFont.regular(12, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink.opacity(0.6))
            }
        }
        .padding(14)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(24),
                prominence: .vivid,
                isTogether: model.isTogetherNow,
                seed: 2.3,
                wobbleScale: 0.25,
                animated: false
            )
        }

        ForEach(JapanRegionGroup.allCases) { group in
            let prefectures = JapanPrefecture.all.filter { $0.regionGroup == group }
            let visited = prefectures.compactMap { summary.visitedPrefectureByCode[$0.code] }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(group.displayName)
                        .font(FoamFont.bold(14.5, relativeTo: .subheadline))
                    Spacer()
                    Text("\(visited.count) / \(prefectures.count)")
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(visited.isEmpty ? FoamTheme.ink.opacity(0.45) : FoamTheme.warmAccent)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) {
                    ForEach(prefectures) { pref in
                        let entry = summary.visitedPrefectureByCode[pref.code]
                        Button {
                            if let entry {
                                onFocusPrefecture(entry)
                                dismiss()
                            } else {
                                selectedPrefecture = pref
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(pref.shortName)
                                    .font(FoamFont.bold(12, relativeTo: .caption))
                                    .lineLimit(1)
                                if let entry {
                                    Text("\(entry.pinIDs.count)")
                                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.white.opacity(0.26), in: Capsule())
                                }
                            }
                            .foregroundStyle(entry != nil ? .white : FoamTheme.ink.opacity(0.55))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(entry != nil ? FoamTheme.warmAccent : Color.white.opacity(0.75))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
            .background {
                SoapBubbleSurface(
                    cornerStyle: .roundedRect(22),
                    prominence: .standard,
                    isTogether: model.isTogetherNow,
                    seed: 4.1,
                    wobbleScale: 0.25,
                    animated: false,
                    milkyFillOpacity: 0.86
                )
            }
        }
    }

    // MARK: - World

    @ViewBuilder
    private func worldSection(summary: MapConquestSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(OHText("🌍 世界 \(summary.visitedCountryCount) / \(MapConquestSummary.totalWorldCountries) カ国・地域", "🌍 世界 \(summary.visitedCountryCount) / \(MapConquestSummary.totalWorldCountries) 個國家與地區"))
                    .font(FoamFont.bold(17, relativeTo: .headline))
                Spacer()
            }

            ProgressView(
                value: Double(summary.visitedCountryCount),
                total: Double(MapConquestSummary.totalWorldCountries)
            )
            .tint(Color(red: 0.24, green: 0.58, blue: 0.90))

            WorldConquestMapView(
                visitedCountries: summary.visitedCountries,
                selectedCountryCode: $selectedCountryCode
            )

            if let selectedCountryCode {
                if let entry = summary.visitedCountries.first(where: { $0.countryCode == selectedCountryCode }) {
                    HStack(spacing: 10) {
                        Text(entry.flagEmoji)
                            .font(.system(size: 26))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.countryName)
                                .font(FoamFont.bold(15, relativeTo: .subheadline))
                            Text(OHText("\(entry.pinIDs.count)スポット · \(entry.dayCount)日分（最新 \(entry.latestDayKey.replacingOccurrences(of: "-", with: "/"))）", "\(entry.pinIDs.count) 個地點 · 共 \(entry.dayCount) 天（最近一次：\(entry.latestDayKey.replacingOccurrences(of: "-", with: "/"))）"))
                                .font(FoamFont.regular(12, relativeTo: .caption))
                                .foregroundStyle(FoamTheme.ink.opacity(0.68))
                        }
                        Spacer()
                        Button(OHText("マップで見る", "在地圖上查看")) {
                            onFocusCountry(entry)
                            dismiss()
                        }
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    let name = MapRegionCatalog.localizedCountryName(forCountryCode: selectedCountryCode)
                    let flag = MapRegionCatalog.flagEmoji(forCountryCode: selectedCountryCode)
                    Text(OHText("\(flag) \(name) · まだ訪れていません", "\(flag) \(name) · 還沒去過"))
                        .font(FoamFont.regular(12.5, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.64))
                        .padding(.top, 2)
                }
            } else {
                Text(OHText("世界地図の国をタップすると訪問状況を確認できます（ピンチ拡大可）", "點選世界地圖上的國家，查看造訪紀錄（可用雙指縮放）"))
                    .font(FoamFont.regular(12, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink.opacity(0.6))
            }

            if !summary.visitedCountries.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(summary.visitedCountries) { country in
                            Button {
                                onFocusCountry(country)
                                dismiss()
                            } label: {
                                HStack(spacing: 5) {
                                    Text(country.flagEmoji)
                                        .font(.system(size: 16))
                                    Text(country.countryName)
                                        .font(FoamFont.bold(12.5, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.ink)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.88), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(24),
                prominence: .vivid,
                isTogether: model.isTogetherNow,
                seed: 5.2,
                wobbleScale: 0.25,
                animated: false
            )
        }

        if !summary.visitedCountries.isEmpty {
            VStack(spacing: 10) {
                ForEach(summary.visitedCountries) { country in
                    Button {
                        onFocusCountry(country)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Text(country.flagEmoji)
                                .font(.system(size: 32))

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(country.countryName)
                                        .font(FoamFont.bold(15.5, relativeTo: .body))
                                        .foregroundStyle(FoamTheme.ink)
                                    Text(country.continent.displayName)
                                        .font(FoamFont.bold(10.5, relativeTo: .caption2))
                                        .foregroundStyle(Color(red: 0.24, green: 0.58, blue: 0.90))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color(red: 0.24, green: 0.58, blue: 0.90).opacity(0.12), in: Capsule())
                                }
                                Text(OHText("\(country.pinIDs.count)スポット · \(country.dayCount)日分 · 最新 \(country.latestDayKey.replacingOccurrences(of: "-", with: "/"))", "\(country.pinIDs.count) 個地點 · 共 \(country.dayCount) 天 · 最近一次：\(country.latestDayKey.replacingOccurrences(of: "-", with: "/"))"))
                                    .font(FoamFont.regular(12, relativeTo: .caption))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.66))
                            }

                            Spacer()

                            if let photoID = country.representativePhotoID,
                               let attachment = model.mediaAttachment(id: photoID),
                               let image = model.dayMediaThumbnail(for: attachment) ?? model.dayPhotoImage(id: photoID) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 46, height: 46)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.35))
                            }
                        }
                        .padding(12)
                        .background {
                            SoapBubbleSurface(
                                cornerStyle: .roundedRect(20),
                                prominence: .standard,
                                isTogether: model.isTogetherNow,
                                seed: 3.1,
                                wobbleScale: 0.25,
                                animated: false,
                                milkyFillOpacity: 0.88
                            )
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            Text(OHText("エリア別の達成状況", "各區探索進度"))
                .font(FoamFont.bold(14.5, relativeTo: .subheadline))

            ForEach(WorldContinent.allCases) { continent in
                let entries = summary.visitedCountries.filter { $0.continent == continent }
                HStack(spacing: 10) {
                    Image(systemName: continent.symbolName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(entries.isEmpty ? FoamTheme.ink.opacity(0.36) : Color(red: 0.24, green: 0.58, blue: 0.90))
                        .frame(width: 24)

                    Text(continent.displayName)
                        .font(FoamFont.bold(13.5, relativeTo: .footnote))
                        .foregroundStyle(FoamTheme.ink)

                    Spacer()

                    if entries.isEmpty {
                        Text(OHText("0カ国", "0 國"))
                            .font(FoamFont.regular(12, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.42))
                    } else {
                        Text(entries.map(\.flagEmoji).joined(separator: " ") + OHText(" (\(entries.count)国)", "（\(entries.count) 國）"))
                            .font(FoamFont.bold(12.5, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.82))
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(14)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(22),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 6.4,
                wobbleScale: 0.25,
                animated: false,
                milkyFillOpacity: 0.86
            )
        }
    }
}

private struct JapanTileMapView: View {
    let visitedByCode: [String: VisitedPrefectureEntry]
    @Binding var selectedPrefecture: JapanPrefecture?

    var body: some View {
        GeometryReader { geo in
            let cols = CGFloat(JapanPrefecture.tileGridColumns)
            let rows = CGFloat(JapanPrefecture.tileGridRows)
            let gap: CGFloat = 3
            let cellSize = min(
                (geo.size.width - gap * (cols - 1)) / cols,
                (geo.size.height - gap * (rows - 1)) / rows
            )
            let totalWidth = cellSize * cols + gap * (cols - 1)
            let originX = (geo.size.width - totalWidth) * 0.5

            ZStack(alignment: .topLeading) {
                ForEach(JapanPrefecture.all) { pref in
                    let isVisited = visitedByCode[pref.code] != nil
                    let isSelected = selectedPrefecture?.code == pref.code
                    let x = originX + CGFloat(pref.tileColumn) * (cellSize + gap)
                    let y = CGFloat(pref.tileRow) * (cellSize + gap)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        selectedPrefecture = pref
                    } label: {
                        Text(OHText(String(pref.shortName.prefix(2)), pref.shortName))
                            .font(.system(size: max(8, cellSize * 0.36), weight: .bold))
                            .foregroundStyle(isVisited ? .white : FoamTheme.ink.opacity(0.55))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(width: cellSize, height: cellSize)
                            .background(
                                RoundedRectangle(cornerRadius: max(4, cellSize * 0.22), style: .continuous)
                                    .fill(isVisited ? FoamTheme.warmAccent : Color.white.opacity(0.76))
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: max(4, cellSize * 0.22), style: .continuous)
                                    .strokeBorder(
                                        isSelected ? FoamTheme.ink : Color.white.opacity(0.95),
                                        lineWidth: isSelected ? 2 : 0.8
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .offset(x: x, y: y)
                    .accessibilityLabel(OHText("\(pref.name)\(isVisited ? "、訪問済み" : "、未訪問")", "\(pref.name)\(isVisited ? "，已去過" : "，還沒去過")"))
                }
            }
        }
        .frame(height: 290)
    }
}

private struct WorldConquestMapView: View {
    let visitedCountries: [VisitedCountryEntry]
    @Binding var selectedCountryCode: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var zoomScale: CGFloat = 1.0
    @State private var focusPoint = CGPoint(x: WorldMapProjection.mapWidth * 0.5, y: WorldMapProjection.mapHeight * 0.5)
    @GestureState private var dragTranslation: CGSize = .zero
    @GestureState private var pinchScale: CGFloat = 1.0

    private static let cachedShapes: [WorldMapCountryShape] = {
        guard let url = Bundle.main.url(forResource: "world_countries", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? WorldMapProjection.decodeShapes(from: data) else {
            return []
        }
        return decoded
    }()

    private enum RegionPreset: String, CaseIterable, Identifiable {
        case all
        case asia
        case europe
        case northAmerica
        case southAmerica
        case oceania
        case middleEastAfrica

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: OHText("世界全体", "全世界")
            case .asia: OHText("アジア", "亞洲")
            case .europe: OHText("ヨーロッパ", "歐洲")
            case .northAmerica: OHText("北米", "北美洲")
            case .southAmerica: OHText("南米", "南美洲")
            case .oceania: OHText("オセアニア", "大洋洲")
            case .middleEastAfrica: OHText("中東・アフリカ", "中東與非洲")
            }
        }

        var zoom: CGFloat {
            switch self {
            case .all: 1.0
            case .asia: 2.5
            case .europe: 3.1
            case .northAmerica: 2.3
            case .southAmerica: 2.4
            case .oceania: 2.6
            case .middleEastAfrica: 2.2
            }
        }

        var centerCoordinate: GeoCoordinate {
            switch self {
            case .all: GeoCoordinate(latitude: 0, longitude: 150)
            case .asia: GeoCoordinate(latitude: 28, longitude: 112)
            case .europe: GeoCoordinate(latitude: 50, longitude: 12)
            case .northAmerica: GeoCoordinate(latitude: 42, longitude: -98)
            case .southAmerica: GeoCoordinate(latitude: -18, longitude: -60)
            case .oceania: GeoCoordinate(latitude: -25, longitude: 145)
            case .middleEastAfrica: GeoCoordinate(latitude: 8, longitude: 25)
            }
        }
    }

    var body: some View {
        let shapes = Self.cachedShapes
        let visitedCodes = Set(visitedCountries.map(\.countryCode))
        let visitedPoints: [(code: String, point: CGPoint)] = visitedCountries.map { entry in
            let p = WorldMapProjection.project(coordinate: entry.representativeCoordinate)
            return (entry.countryCode, CGPoint(x: p.x, y: p.y))
        }

        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(RegionPreset.allCases) { preset in
                        Button {
                            applyPreset(preset)
                        } label: {
                            Text(preset.title)
                                .font(FoamFont.bold(11, relativeTo: .caption2))
                                .foregroundStyle(FoamTheme.ink.opacity(0.84))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.84), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            GeometryReader { geo in
                let viewSize = geo.size
                let effZoom = max(1.0, min(5.0, zoomScale * pinchScale))
                let effScale = (viewSize.width / WorldMapProjection.mapWidth) * effZoom
                let liveFocus = clampedFocus(
                    rawX: focusPoint.x - dragTranslation.width / max(0.01, effScale),
                    rawY: focusPoint.y - dragTranslation.height / max(0.01, effScale),
                    scale: effScale,
                    viewSize: viewSize
                )

                ZStack(alignment: .topTrailing) {
                    LinearGradient(
                        colors: [
                            Color(red: 0.77, green: 0.89, blue: 0.99),
                            Color(red: 0.88, green: 0.95, blue: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    Canvas { context, size in
                        let toScreen: (Double, Double) -> CGPoint = { mapX, mapY in
                            CGPoint(
                                x: size.width * 0.5 + (mapX - liveFocus.x) * effScale,
                                y: size.height * 0.5 + (mapY - liveFocus.y) * effScale
                            )
                        }

                        // Subtle latitude/longitude graticules
                        var gridPath = Path()
                        for lat in [-60.0, -30.0, 0.0, 30.0, 60.0] {
                            var started = false
                            var lon = -180.0
                            while lon <= 180.0 {
                                let p = WorldMapProjection.project(coordinate: GeoCoordinate(latitude: lat, longitude: lon))
                                let sp = toScreen(p.x, p.y)
                                if !started {
                                    gridPath.move(to: sp)
                                    started = true
                                } else {
                                    gridPath.addLine(to: sp)
                                }
                                lon += 15.0
                            }
                        }
                        context.stroke(gridPath, with: .color(.white.opacity(0.32)), lineWidth: 0.6)

                        let strokeStyle = StrokeStyle(lineWidth: 0.75, lineJoin: .round)
                        for shape in shapes {
                            var countryPath = Path()
                            for ring in shape.polygons {
                                let count = ring.count / 2
                                guard count >= 3 else { continue }
                                countryPath.move(to: toScreen(Double(ring[0]), Double(ring[1])))
                                for idx in 1..<count {
                                    countryPath.addLine(to: toScreen(Double(ring[idx * 2]), Double(ring[idx * 2 + 1])))
                                }
                                countryPath.closeSubpath()
                            }

                            let isVisited = visitedCodes.contains(shape.code)
                            let isSelected = selectedCountryCode == shape.code
                            let fill: Color = isVisited
                                ? FoamTheme.warmAccent
                                : (isSelected ? Color.white : Color.white.opacity(0.86))
                            context.fill(countryPath, with: .color(fill))

                            if isSelected {
                                context.stroke(countryPath, with: .color(FoamTheme.ink), lineWidth: 1.6)
                            } else {
                                context.stroke(
                                    countryPath,
                                    with: .color(isVisited ? .white.opacity(0.92) : FoamTheme.ink.opacity(0.18)),
                                    style: strokeStyle
                                )
                            }
                        }

                        // Pin markers on visited country representatives so small islands stand out.
                        for marker in visitedPoints {
                            let sp = toScreen(marker.point.x, marker.point.y)
                            let haloRect = CGRect(x: sp.x - 5.5, y: sp.y - 5.5, width: 11, height: 11)
                            let dotRect = CGRect(x: sp.x - 3.2, y: sp.y - 3.2, width: 6.4, height: 6.4)
                            context.fill(Path(ellipseIn: haloRect), with: .color(.white.opacity(0.92)))
                            context.fill(Path(ellipseIn: dotRect), with: .color(FoamTheme.warmAccent))
                        }
                    }

                    if zoomScale > 1.05 {
                        Button {
                            applyPreset(.all)
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 10, weight: .bold))
                                Text(OHText("全体", "全圖"))
                                    .font(FoamFont.bold(11, relativeTo: .caption2))
                            }
                            .foregroundStyle(FoamTheme.ink)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.92), lineWidth: 1.5)
                }
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            handleTap(
                                at: value.location,
                                viewSize: viewSize,
                                scale: effScale,
                                focus: liveFocus,
                                shapes: shapes,
                                visitedPoints: visitedPoints
                            )
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 6)
                        .updating($dragTranslation) { value, state, _ in
                            state = value.translation
                        }
                        .onEnded { value in
                            let next = clampedFocus(
                                rawX: focusPoint.x - value.translation.width / max(0.01, effScale),
                                rawY: focusPoint.y - value.translation.height / max(0.01, effScale),
                                scale: effScale,
                                viewSize: viewSize
                            )
                            focusPoint = next
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .updating($pinchScale) { value, state, _ in
                            state = value.magnification
                        }
                        .onEnded { value in
                            let newZoom = max(1.0, min(5.0, zoomScale * value.magnification))
                            let nextScale = (viewSize.width / WorldMapProjection.mapWidth) * newZoom
                            zoomScale = newZoom
                            focusPoint = clampedFocus(rawX: focusPoint.x, rawY: focusPoint.y, scale: nextScale, viewSize: viewSize)
                        }
                )
            }
            .frame(height: 218)
        }
    }

    private func applyPreset(_ preset: RegionPreset) {
        let projected = WorldMapProjection.project(coordinate: preset.centerCoordinate)
        let targetFocus = CGPoint(x: projected.x, y: projected.y)
        if reduceMotion {
            zoomScale = preset.zoom
            focusPoint = targetFocus
        } else {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                zoomScale = preset.zoom
                focusPoint = targetFocus
            }
        }
    }

    private func clampedFocus(rawX: Double, rawY: Double, scale: Double, viewSize: CGSize) -> CGPoint {
        let halfVisibleW = (viewSize.width * 0.5) / max(0.01, scale)
        let halfVisibleH = (viewSize.height * 0.5) / max(0.01, scale)
        let minX = min(WorldMapProjection.mapWidth * 0.5, halfVisibleW)
        let maxX = max(WorldMapProjection.mapWidth * 0.5, WorldMapProjection.mapWidth - halfVisibleW)
        let minY = min(WorldMapProjection.mapHeight * 0.5, halfVisibleH)
        let maxY = max(WorldMapProjection.mapHeight * 0.5, WorldMapProjection.mapHeight - halfVisibleH)
        return CGPoint(
            x: max(minX, min(maxX, rawX)),
            y: max(minY, min(maxY, rawY))
        )
    }

    private func handleTap(
        at location: CGPoint,
        viewSize: CGSize,
        scale: Double,
        focus: CGPoint,
        shapes: [WorldMapCountryShape],
        visitedPoints: [(code: String, point: CGPoint)]
    ) {
        var nearestVisited: (code: String, dist: Double)?
        for item in visitedPoints {
            let sx = Double(viewSize.width) * 0.5 + (Double(item.point.x) - Double(focus.x)) * scale
            let sy = Double(viewSize.height) * 0.5 + (Double(item.point.y) - Double(focus.y)) * scale
            let dist = hypot(Double(location.x) - sx, Double(location.y) - sy)
            if dist <= 18.0, nearestVisited == nil || dist < nearestVisited!.dist {
                nearestVisited = (code: item.code, dist: dist)
            }
        }
        if let nearestVisited {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            selectedCountryCode = nearestVisited.code
            return
        }

        let mapX = focus.x + (location.x - viewSize.width * 0.5) / max(0.01, scale)
        let mapY = focus.y + (location.y - viewSize.height * 0.5) / max(0.01, scale)
        if let hit = WorldMapProjection.hitTest(x: mapX, y: mapY, in: shapes) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            selectedCountryCode = hit
        }
    }
}
