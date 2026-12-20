import Foundation

public struct WorldMapCountryShape: Codable, Sendable, Equatable, Identifiable {
    public var id: String { code }
    public let code: String
    /// Flattened polygon vertex arrays `[x0, y0, x1, y1, ...]` in normalized `0...1000` x `0...500` space.
    public let polygons: [[Int]]
    public let boundingBoxArea: Int

    private enum CodingKeys: String, CodingKey {
        case code = "c"
        case polygons = "p"
    }

    public init(code: String, polygons: [[Int]]) {
        self.code = code.uppercased()
        self.polygons = polygons
        self.boundingBoxArea = Self.computeBoundingBoxArea(for: polygons)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedCode = try container.decode(String.self, forKey: .code).uppercased()
        let decodedPolygons = try container.decode([[Int]].self, forKey: .polygons)
        self.code = decodedCode
        self.polygons = decodedPolygons
        self.boundingBoxArea = Self.computeBoundingBoxArea(for: decodedPolygons)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(code, forKey: .code)
        try container.encode(polygons, forKey: .polygons)
    }

    private static func computeBoundingBoxArea(for polygons: [[Int]]) -> Int {
        var minX = Int.max
        var maxX = Int.min
        var minY = Int.max
        var maxY = Int.min
        var hasPoint = false
        for ring in polygons {
            var idx = 0
            while idx + 1 < ring.count {
                let x = ring[idx]
                let y = ring[idx + 1]
                hasPoint = true
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
                idx += 2
            }
        }
        guard hasPoint else { return .max }
        return max(1, (maxX - minX) * (maxY - minY))
    }
}

public enum WorldMapProjection {
    public static let mapWidth: Double = 1000.0
    public static let mapHeight: Double = 500.0
    public static let centerLongitude: Double = 150.0

    private static let robinsonX: [Double] = [
        1.0000, 0.9986, 0.9954, 0.9900, 0.9822, 0.9730, 0.9600,
        0.9427, 0.9216, 0.8962, 0.8679, 0.8350, 0.7986, 0.7597,
        0.7186, 0.6732, 0.6213, 0.5722, 0.5322
    ]

    private static let robinsonY: [Double] = [
        0.0000, 0.0620, 0.1240, 0.1860, 0.2480, 0.3100, 0.3720,
        0.4340, 0.4958, 0.5571, 0.6176, 0.6769, 0.7346, 0.7903,
        0.8435, 0.8936, 0.9394, 0.9761, 1.0000
    ]

    public static func project(coordinate: GeoCoordinate) -> (x: Double, y: Double) {
        let latClamped = max(-90.0, min(90.0, coordinate.latitude))
        let absLat = abs(latClamped)
        let idx = min(17, Int(floor(absLat / 5.0)))
        let frac = (absLat - Double(idx) * 5.0) / 5.0
        let plen = robinsonX[idx] + (robinsonX[idx + 1] - robinsonX[idx]) * frac
        let pdfe = robinsonY[idx] + (robinsonY[idx + 1] - robinsonY[idx]) * frac
        let sign = latClamped < 0.0 ? -1.0 : 1.0

        var shiftedLon = (coordinate.longitude - centerLongitude + 540.0)
            .truncatingRemainder(dividingBy: 360.0)
        if shiftedLon < 0.0 {
            shiftedLon += 360.0
        }
        shiftedLon -= 180.0

        let x = (0.5 + 0.5 * plen * (shiftedLon / 180.0)) * mapWidth
        let y = (0.5 - 0.5 * sign * pdfe) * mapHeight
        return (
            x: max(0.0, min(mapWidth, x)),
            y: max(0.0, min(mapHeight, y))
        )
    }

    public static func decodeShapes(from data: Data) throws -> [WorldMapCountryShape] {
        try JSONDecoder().decode([WorldMapCountryShape].self, from: data)
    }

    public static func hitTest(x: Double, y: Double, in shapes: [WorldMapCountryShape]) -> String? {
        var bestCode: String?
        var bestArea = Int.max

        for shape in shapes {
            guard containsPoint(x: x, y: y, polygons: shape.polygons) else { continue }
            if shape.boundingBoxArea < bestArea {
                bestArea = shape.boundingBoxArea
                bestCode = shape.code
            }
        }
        return bestCode
    }

    private static func containsPoint(x: Double, y: Double, polygons: [[Int]]) -> Bool {
        for ring in polygons {
            let count = ring.count / 2
            guard count >= 3 else { continue }
            var inside = false
            var j = count - 1
            for i in 0..<count {
                let xi = Double(ring[i * 2])
                let yi = Double(ring[i * 2 + 1])
                let xj = Double(ring[j * 2])
                let yj = Double(ring[j * 2 + 1])
                let intersects = ((yi > y) != (yj > y))
                    && (x < (xj - xi) * (y - yi) / ((yj - yi) == 0 ? 1e-9 : (yj - yi)) + xi)
                if intersects {
                    inside.toggle()
                }
                j = i
            }
            if inside {
                return true
            }
        }
        return false
    }
}
