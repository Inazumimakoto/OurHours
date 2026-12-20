import CoreLocation
import Foundation
import MapKit
import Observation
import OurHoursCore

@MainActor
@Observable
final class MapRegionResolver {
    private let fileURL: URL
    private(set) var cache: [String: ResolvedPinRegion]
    private var inFlightKeys: Set<String> = []

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("OurHours")) {
        self.fileURL = directory.appendingPathComponent("map_region_cache.json")
        self.cache = Self.loadCache(from: fileURL)
    }

    func resolveMissingRegions(for pins: [MemoryMapPin], allowNetworkLookup: Bool = true) async {
        guard !pins.isEmpty else { return }

        var pendingByKey: [String: MemoryMapPin] = [:]
        var changedLocally = false

        for pin in pins {
            let key = MapRegionCatalog.coordinateCacheKey(for: pin.coordinate)
            if let existing = cache[key] {
                if existing.countryCode == "JP", existing.prefectureCode == nil,
                   let inferred = MapRegionCatalog.inferFromPinText(title: pin.title, subtitle: pin.subtitle),
                   inferred.prefectureCode != nil {
                    cache[key] = ResolvedPinRegion(
                        countryCode: existing.countryCode,
                        countryName: existing.countryName,
                        prefectureCode: inferred.prefectureCode
                    )
                    changedLocally = true
                }
                continue
            }

            if !allowNetworkLookup {
                if let inferred = MapRegionCatalog.inferFromPinText(title: pin.title, subtitle: pin.subtitle) {
                    cache[key] = inferred
                    changedLocally = true
                }
                continue
            }

            if !inFlightKeys.contains(key), pendingByKey[key] == nil {
                pendingByKey[key] = pin
            }
        }

        if changedLocally {
            saveCache()
        }

        guard allowNetworkLookup, !pendingByKey.isEmpty else { return }

        for (key, pin) in pendingByKey {
            guard !Task.isCancelled else { break }
            guard cache[key] == nil, !inFlightKeys.contains(key) else { continue }
            inFlightKeys.insert(key)
            let resolved = await Self.lookupRegion(for: pin)
            inFlightKeys.remove(key)

            if let resolved {
                cache[key] = resolved
                saveCache()
            } else if let inferred = MapRegionCatalog.inferFromPinText(title: pin.title, subtitle: pin.subtitle) {
                cache[key] = inferred
                saveCache()
            }

            try? await Task.sleep(for: .milliseconds(120))
        }
    }

    nonisolated private static func lookupRegion(for pin: MemoryMapPin) async -> ResolvedPinRegion? {
        let coord = pin.coordinate
        guard coord.isValid else { return nil }
        let location = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
        request.preferredLocale = Locale(identifier: "ja_JP")

        guard let items = try? await request.mapItems, let item = items.first else {
            return nil
        }

        let reps = item.addressRepresentations
        let isoCode = reps?.region?.identifier.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let rawCountryName = reps?.regionName?.trimmingCharacters(in: .whitespacesAndNewlines)

        let inferred = MapRegionCatalog.inferFromPinText(title: pin.title, subtitle: pin.subtitle)
        let countryCode: String
        if let isoCode, !isoCode.isEmpty {
            countryCode = isoCode
        } else if let inferred {
            countryCode = inferred.countryCode
        } else {
            return nil
        }

        let countryName = MapRegionCatalog.localizedJapaneseCountryName(
            forCountryCode: countryCode,
            fallback: rawCountryName
        )

        var prefectureCode: String?
        if countryCode == "JP" {
            let candidates = [
                reps?.fullAddress(includingRegion: true, singleLine: true),
                reps?.cityWithContext(.full),
                reps?.cityWithContext,
                reps?.cityName,
                pin.subtitle,
                pin.title
            ]
            for candidate in candidates {
                guard let candidate, let pref = JapanPrefecture.detect(fromAddressText: candidate) else { continue }
                prefectureCode = pref.code
                break
            }
        }

        return ResolvedPinRegion(
            countryCode: countryCode,
            countryName: countryName,
            prefectureCode: prefectureCode
        )
    }

    private static func loadCache(from url: URL) -> [String: ResolvedPinRegion] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: ResolvedPinRegion].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveCache() {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(cache)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            // Best-effort cache write; resolution retries on next view load if persistence fails.
        }
    }
}
