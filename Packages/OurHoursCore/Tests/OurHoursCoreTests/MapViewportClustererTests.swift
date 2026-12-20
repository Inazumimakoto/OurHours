import Foundation
import OurHoursCore
import Testing

struct MapViewportClustererTests {
    private struct Pin: Identifiable, Sendable {
        let id: String
        let coordinate: GeoCoordinate
    }

    @Test func zoomedOutMergesOverlappingPinsAndZoomedInSplitsThem() {
        let tokyoStation = Pin(id: "station", coordinate: GeoCoordinate(latitude: 35.6812, longitude: 139.7671))
        let marunouchiCafe = Pin(id: "cafe", coordinate: GeoCoordinate(latitude: 35.6803, longitude: 139.7630))

        // Zoomed out across Kanto (~0.5 deg span -> ~1.5 pt apart): should cluster together
        let zoomedOut = MapViewportClusterer.cluster(
            items: [tokyoStation, marunouchiCafe],
            coordinate: \.coordinate,
            spanLatitudeDelta: 0.5,
            spanLongitudeDelta: 0.5,
            viewportWidth: 360,
            viewportHeight: 400,
            minimumPointDistance: 58
        )
        #expect(zoomedOut.count == 1)
        #expect(zoomedOut.first?.isCluster == true)
        #expect(zoomedOut.first?.items.count == 2)

        // Zoomed in (~0.005 deg span -> ~295 pt apart): should split individually without UI overlap
        let zoomedIn = MapViewportClusterer.cluster(
            items: [tokyoStation, marunouchiCafe],
            coordinate: \.coordinate,
            spanLatitudeDelta: 0.005,
            spanLongitudeDelta: 0.005,
            viewportWidth: 360,
            viewportHeight: 400,
            minimumPointDistance: 58
        )
        #expect(zoomedIn.count == 2)
        #expect(zoomedIn.allSatisfy { !$0.isCluster })
    }

    @Test func identicalCoordinatesStayClusteredEvenAtExtremeZoom() {
        let first = Pin(id: "day1", coordinate: GeoCoordinate(latitude: 35.6580, longitude: 139.7016))
        let second = Pin(id: "day2", coordinate: GeoCoordinate(latitude: 35.6580, longitude: 139.7016))

        let result = MapViewportClusterer.cluster(
            items: [first, second],
            coordinate: \.coordinate,
            spanLatitudeDelta: 0.0005,
            spanLongitudeDelta: 0.0005,
            viewportWidth: 390,
            viewportHeight: 500,
            minimumPointDistance: 58
        )
        #expect(result.count == 1)
        #expect(result[0].isCluster)
        #expect(result[0].items.map(\.id) == ["day1", "day2"])
    }

    @Test func antimeridianPinsClusterAcrossDateLineAndWrapCentroid() {
        let west = Pin(id: "west", coordinate: GeoCoordinate(latitude: -17.7, longitude: 179.98))
        let east = Pin(id: "east", coordinate: GeoCoordinate(latitude: -17.7, longitude: -179.98))

        let clustered = MapViewportClusterer.cluster(
            items: [west, east],
            coordinate: \.coordinate,
            spanLatitudeDelta: 1.0,
            spanLongitudeDelta: 1.0,
            viewportWidth: 360,
            viewportHeight: 360,
            minimumPointDistance: 58
        )
        #expect(clustered.count == 1)
        #expect(clustered[0].isCluster)
        #expect(abs(abs(clustered[0].coordinate.longitude) - 180.0) < 0.01)
    }
}
