import Foundation

public struct MapViewportCluster<Item: Identifiable & Sendable>: Identifiable, Sendable where Item.ID == String {
    public let id: String
    public let coordinate: GeoCoordinate
    public let items: [Item]

    public var isCluster: Bool { items.count > 1 }

    public init(id: String, coordinate: GeoCoordinate, items: [Item]) {
        self.id = id
        self.coordinate = coordinate
        self.items = items
    }
}

public enum MapViewportClusterer {
    private struct Bucket<Item> {
        let anchor: GeoCoordinate
        var sumLat: Double
        var sumLonOffset: Double
        var items: [Item]
        var center: GeoCoordinate

        init(item: Item, coordinate: GeoCoordinate) {
            anchor = coordinate
            sumLat = coordinate.latitude
            sumLonOffset = 0
            items = [item]
            center = GeoCoordinate(latitude: sumLat, longitude: normalizedLongitude(anchor.longitude + sumLonOffset))
        }

        mutating func append(_ item: Item, coordinate: GeoCoordinate) {
            items.append(item)
            sumLat += coordinate.latitude
            sumLonOffset += wrappedLongitudeDelta(coordinate.longitude, anchor.longitude)
            center = GeoCoordinate(
                latitude: sumLat / Double(items.count),
                longitude: normalizedLongitude(anchor.longitude + sumLonOffset / Double(items.count))
            )
        }
    }

    private struct Grid {
        private struct Cell: Hashable {
            let row: Int
            let column: Int
        }

        private let latStep: Double
        private let lonStep: Double
        private var indices: [Cell: Set<Int>] = [:]

        init?(latStep: Double, lonStep: Double) {
            guard latStep.isFinite, latStep >= 1e-9, (1e-9...180).contains(lonStep) else { return nil }
            self.latStep = latStep
            self.lonStep = lonStep
        }

        private func cell(latitude: Double, longitude: Double) -> Cell {
            Cell(row: Int(floor(latitude / latStep)), column: Int(floor(longitude / lonStep)))
        }

        mutating func insert(_ index: Int, at center: GeoCoordinate) {
            indices[cell(latitude: center.latitude, longitude: center.longitude), default: []].insert(index)
        }

        mutating func move(_ index: Int, from previous: GeoCoordinate, to next: GeoCoordinate) {
            let oldCell = cell(latitude: previous.latitude, longitude: previous.longitude)
            let newCell = cell(latitude: next.latitude, longitude: next.longitude)
            guard oldCell != newCell else { return }
            indices[oldCell]?.remove(index)
            if indices[oldCell]?.isEmpty == true { indices.removeValue(forKey: oldCell) }
            indices[newCell, default: []].insert(index)
        }

        func forEachCandidate(near coordinate: GeoCoordinate, _ visit: (Int) -> Void) {
            func visitNeighbors(longitude: Double) {
                let origin = cell(latitude: coordinate.latitude, longitude: longitude)
                for row in (origin.row - 1)...(origin.row + 1) {
                    for column in (origin.column - 1)...(origin.column + 1) {
                        if let bucketIndices = indices[Cell(row: row, column: column)] {
                            bucketIndices.forEach(visit)
                        }
                    }
                }
            }

            visitNeighbors(longitude: coordinate.longitude)
            if coordinate.longitude <= -180 + lonStep {
                visitNeighbors(longitude: coordinate.longitude + 360)
            } else if coordinate.longitude >= 180 - lonStep {
                visitNeighbors(longitude: coordinate.longitude - 360)
            }
        }
    }

    public static func cluster<Item: Identifiable & Sendable>(
        items: [Item],
        coordinate: (Item) -> GeoCoordinate,
        spanLatitudeDelta: Double,
        spanLongitudeDelta: Double,
        viewportWidth: Double,
        viewportHeight: Double,
        minimumPointDistance: Double
    ) -> [MapViewportCluster<Item>] {
        guard !items.isEmpty else { return [] }
        guard items.count > 1,
              viewportWidth > 1, viewportHeight > 1,
              spanLatitudeDelta > 0, spanLongitudeDelta > 0,
              minimumPointDistance > 0 else {
            return items.map { item in
                MapViewportCluster(id: item.id, coordinate: coordinate(item), items: [item])
            }
        }

        let ptPerLat = viewportHeight / max(spanLatitudeDelta, 1e-6)
        let ptPerLon = viewportWidth / max(spanLongitudeDelta, 1e-6)
        var buckets: [Bucket<Item>] = []
        var grid: Grid?
        var canUseGrid = items.count >= 64

        for item in items {
            let coord = coordinate(item)
            if canUseGrid, !(abs(coord.latitude) <= 90 && abs(coord.longitude) <= 180) {
                canUseGrid = false
                grid = nil
            }
            var matchedIndex: Int?
            var bestDistance = minimumPointDistance

            func consider(_ index: Int) {
                let center = buckets[index].center
                let dLat = (coord.latitude - center.latitude) * ptPerLat
                guard abs(dLat) <= bestDistance else { return }
                let dLon = wrappedLongitudeDelta(coord.longitude, center.longitude) * ptPerLon
                guard abs(dLon) <= bestDistance else { return }
                let pointDistance = hypot(dLon, dLat)
                // A tie goes to the earliest bucket, as in the ordered scan.
                if pointDistance < bestDistance || (pointDistance == bestDistance && index < (matchedIndex ?? -1)) {
                    bestDistance = pointDistance
                    matchedIndex = index
                }
            }

            if let grid {
                grid.forEachCandidate(near: coord, consider)
            } else {
                buckets.indices.forEach(consider)
            }

            if let index = matchedIndex {
                let previousCenter = buckets[index].center
                buckets[index].append(item, coordinate: coord)
                grid?.move(index, from: previousCenter, to: buckets[index].center)
            } else {
                let bucket = Bucket(item: item, coordinate: coord)
                grid?.insert(buckets.count, at: bucket.center)
                buckets.append(bucket)
                if buckets.count == 32, canUseGrid {
                    // A centroid within the merge radius is in the same or an adjacent cell.
                    // Using twice the radius leaves room for rounding at cell boundaries.
                    grid = Grid(
                        latStep: 2 * (minimumPointDistance / ptPerLat),
                        lonStep: 2 * (minimumPointDistance / ptPerLon)
                    )
                    if grid != nil {
                        for index in buckets.indices {
                            grid?.insert(index, at: buckets[index].center)
                        }
                    }
                }
            }
        }

        return buckets.map { bucket in
            if bucket.items.count == 1, let single = bucket.items.first {
                return MapViewportCluster(id: single.id, coordinate: bucket.anchor, items: bucket.items)
            }
            let sortedIDs = bucket.items.map(\.id).sorted().joined(separator: "|")
            return MapViewportCluster(
                id: "cluster_\(sortedIDs)",
                coordinate: bucket.center,
                items: bucket.items
            )
        }
    }

    private static func wrappedLongitudeDelta(_ lhs: Double, _ rhs: Double) -> Double {
        remainder(lhs - rhs, 360.0)
    }

    private static func normalizedLongitude(_ lon: Double) -> Double {
        let wrapped = remainder(lon, 360.0)
        return wrapped == -180.0 ? 180.0 : wrapped
    }
}
