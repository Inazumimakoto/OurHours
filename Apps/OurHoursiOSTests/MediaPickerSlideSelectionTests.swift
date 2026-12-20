import Foundation
import Testing
@testable import OurHoursiOS

struct MediaPickerSlideSelectionTests {
    @Test func slideSelectionDeltaMatchesMaterializedSelectionAcrossAllReversalsAndDisabledItems() {
        let allIDs = (0..<15).map { "asset-\($0)" }
        let addedSet: Set<Int> = [2, 6, 11]
        let selectable: (Int) -> String? = { idx in
            guard idx >= 0 && idx < allIDs.count, !addedSet.contains(idx) else { return nil }
            return allIDs[idx]
        }
        let initial = ["asset-1", "asset-4", "asset-9", "asset-13"]

        for selecting in [true, false] {
            for anchor in 0..<allIDs.count where !addedSet.contains(anchor) {
                var slide = MediaSlideSelection(anchor: anchor, original: initial, selecting: selecting)
                var liveSet = Set(initial)
                let path = [anchor, 14, 10, 0, 7, anchor, 12, 3, 0, 14, anchor]

                for target in path {
                    if let delta = slide.move(to: target, selectableID: selectable) {
                        for id in delta.added { liveSet.insert(id) }
                        for id in delta.removed { liveSet.remove(id) }
                    }
                    let materialized = slide.materializedSelection(excluding: [])
                    #expect(Set(materialized) == liveSet)
                    #expect(materialized.count == Set(materialized).count)
                    for disabledIdx in addedSet {
                        #expect(!materialized.contains(allIDs[disabledIdx]))
                    }
                }
            }
        }
    }

    @Test func slideSelectionRestoresOriginalOrderWhenReturningToAnchor() {
        let ids = (0..<6).map { "p-\($0)" }
        let initial = ["p-5", "p-0"]
        var slide = MediaSlideSelection(anchor: 2, original: initial, selecting: true)
        _ = slide.move(to: 2, selectableID: { ids[$0] })
        _ = slide.move(to: 4, selectableID: { ids[$0] })
        #expect(slide.materializedSelection(excluding: []) == ["p-5", "p-0", "p-2", "p-3", "p-4"])

        // Drag back to anchor 2 -> drops p-3 and p-4, preserves original prefix order.
        _ = slide.move(to: 2, selectableID: { ids[$0] })
        #expect(slide.materializedSelection(excluding: []) == ["p-5", "p-0", "p-2"])
    }

    @Test func pruningNewlyAddedItemsDuringActiveSlideExcludesThemCleanly() {
        let ids = (0..<6).map { "p-\($0)" }
        var slide = MediaSlideSelection(anchor: 1, original: ["p-0"], selecting: true)
        _ = slide.move(to: 1, selectableID: { ids[$0] })
        _ = slide.move(to: 4, selectableID: { ids[$0] })
        #expect(slide.materializedSelection(excluding: []) == ["p-0", "p-1", "p-2", "p-3", "p-4"])

        let pruned = Set(slide.prune(added: ["p-0", "p-3"]))
        #expect(pruned == ["p-0", "p-3"])
        #expect(slide.materializedSelection(excluding: ["p-0", "p-3"]) == ["p-1", "p-2", "p-4"])
    }
}
