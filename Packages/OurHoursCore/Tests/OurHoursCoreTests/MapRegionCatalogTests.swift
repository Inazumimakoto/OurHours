import Foundation
import Testing
@testable import OurHoursCore

struct MapRegionCatalogTests {
    @Test func japanPrefectureCatalogHas47UniqueCodesAndUniqueTiles() {
        #expect(JapanPrefecture.all.count == 47)
        let codes = Set(JapanPrefecture.all.map(\.code))
        #expect(codes.count == 47)

        struct TilePos: Hashable { let c: Int; let r: Int }
        let tiles = Set(JapanPrefecture.all.map { TilePos(c: $0.tileColumn, r: $0.tileRow) })
        #expect(tiles.count == 47)
    }

    @Test func japanPrefectureDetectionHandlesTokyoVsKyotoAndHints() {
        #expect(JapanPrefecture.detect(fromAddressText: "東京都渋谷区代官山町")?.code == "13")
        #expect(JapanPrefecture.detect(fromAddressText: "京都府京都市東山区")?.code == "26")
        #expect(JapanPrefecture.detect(fromAddressText: "神奈川県足柄下郡箱根町")?.code == "14")
        #expect(JapanPrefecture.detect(fromAddressText: "北海道札幌市中央区")?.code == "01")
        #expect(JapanPrefecture.detect(fromAddressText: "大阪府大阪市北区")?.code == "27")
        #expect(JapanPrefecture.detect(fromAddressText: "沖縄県那覇市")?.code == "47")
        #expect(JapanPrefecture.detect(fromAddressText: "Shibuya, Tokyo, Japan")?.code == "13")
        #expect(JapanPrefecture.detect(fromAddressText: "横浜みなとみらい")?.code == "14")
        #expect(JapanPrefecture.detect(fromAddressText: "Paris, France") == nil)
    }

    @Test func worldConquestSummaryCountsJapanAndAbroadCountries() {
        let tokyoCoord = GeoCoordinate(latitude: 35.6895, longitude: 139.6917)
        let yokohamaCoord = GeoCoordinate(latitude: 35.4549, longitude: 139.6314)
        let parisCoord = GeoCoordinate(latitude: 48.8566, longitude: 2.3522)

        let pins = [
            MemoryMapPin(id: "t1", dayKey: "2026-08-01", coordinate: tokyoCoord, title: "渋谷カフェ", subtitle: "東京都渋谷区", photoIDs: [UUID()], placeTagIDs: []),
            MemoryMapPin(id: "y1", dayKey: "2026-08-05", coordinate: yokohamaCoord, title: "みなとみらい", subtitle: "神奈川県横浜市", photoIDs: [UUID()], placeTagIDs: []),
            MemoryMapPin(id: "p1", dayKey: "2026-09-10", coordinate: parisCoord, title: "Eiffel Tower", subtitle: "Paris", photoIDs: [UUID()], placeTagIDs: [])
        ]

        let resolvedCache: [String: ResolvedPinRegion] = [
            MapRegionCatalog.coordinateCacheKey(for: parisCoord): ResolvedPinRegion(
                countryCode: "FR",
                countryName: "フランス",
                prefectureCode: nil
            )
        ]

        let summary = MapRegionCatalog.summarize(pins: pins, resolvedByCoordinateKey: resolvedCache)
        #expect(summary.visitedPrefectureCount == 2)
        #expect(summary.visitedPrefectureByCode["13"]?.pinIDs == ["t1"])
        #expect(summary.visitedPrefectureByCode["14"]?.pinIDs == ["y1"])
        #expect(summary.visitedCountryCount == 2)
        #expect(summary.visitedCountries.map(\.countryCode).sorted() == ["FR", "JP"])
        #expect(MapRegionCatalog.flagEmoji(forCountryCode: "JP") == "🇯🇵")
        #expect(MapRegionCatalog.flagEmoji(forCountryCode: "FR") == "🇫🇷")
        #expect(MapRegionCatalog.continent(forCountryCode: "FR") == .europe)
    }

    @Test func worldMapProjectionCentersJapanAndHitTestsCountryShapes() throws {
        let tokyo = WorldMapProjection.project(coordinate: GeoCoordinate(latitude: 35.6895, longitude: 139.6917))
        let paris = WorldMapProjection.project(coordinate: GeoCoordinate(latitude: 48.8566, longitude: 2.3522))
        let newYork = WorldMapProjection.project(coordinate: GeoCoordinate(latitude: 40.7128, longitude: -74.0060))

        #expect((450.0...510.0).contains(tokyo.x))
        #expect(paris.x < 350.0)
        #expect(newYork.x > 650.0)
        #expect((0.0...WorldMapProjection.mapWidth).contains(tokyo.x))
        #expect((0.0...WorldMapProjection.mapHeight).contains(tokyo.y))

        let json = """
        [
          {"c":"BIG","p":[[100,100,300,100,300,300,100,300]]},
          {"c":"TINY","p":[[180,180,220,180,220,220,180,220]]}
        ]
        """
        let shapes = try WorldMapProjection.decodeShapes(from: Data(json.utf8))
        #expect(shapes.count == 2)
        // Inside enclave prefers smaller bounding box
        #expect(WorldMapProjection.hitTest(x: 200, y: 200, in: shapes) == "TINY")
        // Inside outer box outside enclave hits BIG
        #expect(WorldMapProjection.hitTest(x: 120, y: 120, in: shapes) == "BIG")
        // Outside all shapes returns nil
        #expect(WorldMapProjection.hitTest(x: 50, y: 50, in: shapes) == nil)
    }
}
