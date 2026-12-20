import Foundation
import OurHoursWidgetShared
import Testing

struct WidgetSnapshotTests {
    @Test func storesAreIsolatedAndClearOnlyTheSnapshot() throws {
        let suite = "WidgetSnapshotTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(101, forKey: "unrelated")
        #expect(WidgetSnapshotStore.load(suiteName: suite) == nil)
        WidgetSnapshotStore.save(.placeholder, suiteName: suite)
        #expect(WidgetSnapshotStore.load(suiteName: suite) == .placeholder)
        #expect(WidgetSnapshotStore.load(suiteName: suite + ".other") == nil)
        let active = WidgetSharedSnapshot(
            generatedAt: .now, isPaired: true, isPlusActive: false, partnerName: "ひかる", isTogetherNow: true,
            activeSessionStartDate: .now, daysTogether: nil, monthlySeconds: 0, monthlyMetDays: 0, lifetimeSeconds: 0,
            localBubbleColorRaw: "lavender", partnerBubbleColorRaw: nil, nextPlan: nil,
            calendarYear: 2026, calendarMonth: 11,
            monthlyCalendarDays: [
                WidgetCalendarDay(day: 12, intensityRaw: 2, continuesFromPreviousDay: false, continuesToNextDay: true),
                WidgetCalendarDay(day: 13, intensityRaw: 3, continuesFromPreviousDay: true, continuesToNextDay: false)
            ],
            mascotAppearanceKey: "lavender|classic|none",
            localMascotPNG: Data([0x89, 0x50, 0x4E, 0x47]),
            partnerMascotPNG: nil,
            pairMascotPNG: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])
        )
        WidgetSnapshotStore.save(active, suiteName: suite)
        let loaded = try #require(WidgetSnapshotStore.load(suiteName: suite))
        #expect(loaded == active)
        #expect(loaded.monthlyCalendarDays.count == 2)
        #expect(loaded.localMascotPNG == Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(loaded.pairMascotPNG == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]))

        // Backward-compatibility: legacy snapshot JSON without calendar/mascot fields still decodes cleanly.
        let legacyJSON = """
        {"generatedAt":0,"isPaired":true,"isPlusActive":true,"partnerName":"もも","isTogetherNow":false,"monthlySeconds":600,"monthlyMetDays":1,"lifetimeSeconds":1200,"localBubbleColorRaw":"skyBlue"}
        """
        let legacyDecoded = try JSONDecoder().decode(WidgetSharedSnapshot.self, from: Data(legacyJSON.utf8))
        #expect(legacyDecoded.partnerName == "もも")
        #expect(legacyDecoded.monthlyCalendarDays.isEmpty)
        #expect(legacyDecoded.localMascotPNG == nil)
        #expect(legacyDecoded.pairMascotPNG == nil)

        WidgetSnapshotStore.clear(suiteName: suite)
        #expect(WidgetSnapshotStore.load(suiteName: suite) == nil)
        #expect(defaults.integer(forKey: "unrelated") == 101)
        defaults.set(Data("corrupt".utf8), forKey: WidgetSnapshotStore.storageKey)
        #expect(WidgetSnapshotStore.load(suiteName: suite) == nil)
    }

    @Test func routesOnlyKnownWidgetURLs() throws {
        #expect(WidgetDeepLink.destination(for: WidgetDeepLink.homeURL) == .home)
        #expect(WidgetDeepLink.destination(for: WidgetDeepLink.plusWidgetURL) == .plusWidget)
        #expect(WidgetDeepLink.destination(for: try #require(URL(string: "OURHOURS://HOME/"))) == .home)
        for value in ["https://plus/widget", "ourhours://plus", "ourhours://plus/widget/foo",
                      "ourhours://home/other", "ourhours://widget", "ourhours://x@home"] {
            #expect(WidgetDeepLink.destination(for: try #require(URL(string: value))) == nil)
        }
    }
}
