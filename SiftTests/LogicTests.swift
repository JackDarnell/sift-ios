import Foundation
import Testing
@testable import Sift

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
}

private func asset(_ id: String, _ date: Date, lat: Double? = nil, lon: Double? = nil) -> AssetItem {
    AssetItem(id: id, creationDate: date, latitude: lat, longitude: lon)
}

@Suite struct LibraryGroupingTests {
    @Test func monthsAreNewestFirstAndSortedInside() {
        let assets = [asset("a", date(2025, 3, 1)), asset("b", date(2026, 1, 5)),
                      asset("c", date(2025, 3, 20)), asset("d", date(2025, 12, 31))]
        let months = LibraryGrouping.months(assets, calendar: utc)
        #expect(months.map(\.id) == ["month-2026-1", "month-2025-12", "month-2025-3"])
        #expect(months[2].assetIDs == ["c", "a"])
    }

    @Test func onThisDayOnlyUsesEarlierYears() {
        let assets = [asset("thisYear", date(2026, 12, 24)), asset("y25", date(2025, 12, 24)),
                      asset("y23", date(2023, 12, 24)), asset("other", date(2025, 12, 25))]
        let groups = LibraryGrouping.onThisDay(assets, today: date(2026, 12, 24), calendar: utc)
        #expect(groups.map(\.year) == [2025, 2023])
        #expect(groups.flatMap(\.assetIDs) == ["y25", "y23"])
    }

    @Test func leapDayPhotosSurfaceOnFeb28InCommonYears() {
        let assets = [asset("leap", date(2024, 2, 29)), asset("plain", date(2025, 2, 28))]
        let common = LibraryGrouping.onThisDay(assets, today: date(2026, 2, 28), calendar: utc)
        #expect(Set(common.flatMap(\.assetIDs)) == ["leap", "plain"])
        let leap = LibraryGrouping.onThisDay(assets, today: date(2028, 2, 28), calendar: utc)
        #expect(leap.flatMap(\.assetIDs) == ["plain"])
    }

    @Test func recentsFallsBackToNewestWhenTheMonthIsThin() {
        let assets = (0..<10).map { asset("old\($0)", date(2020, 1, 1 + $0)) } + [asset("new", date(2026, 12, 20))]
        let ids = LibraryGrouping.recents(assets, today: date(2026, 12, 24), minimum: 5, calendar: utc)
        #expect(ids.count == 5)
        #expect(ids.first == "new")
    }

    @Test func randomSkipsDecidedAssets() {
        let assets = (0..<20).map { asset("\($0)", date(2025, 1, 1)) }
        var generator = SystemRandomNumberGenerator()
        let ids = LibraryGrouping.random(assets, excluding: ["0", "1", "2"], count: 50, using: &generator)
        #expect(ids.count == 17)
        #expect(Set(ids).isDisjoint(with: ["0", "1", "2"]))
    }
}

@Suite struct DeckStateTests {
    @Test func resumesPastDecidedAssets() {
        let deck = DeckState(assetIDs: ["a", "b", "c"], decided: ["a"])
        #expect(deck.current == "b")
        #expect(deck.total == 2)
    }

    @Test func decideUndoAndFinish() {
        var deck = DeckState(assetIDs: ["a", "b"])
        #expect(deck.decide(.marked) == "a")
        #expect(deck.decide(.keep) == "b")
        #expect(deck.isFinished)
        #expect(deck.markedInSession == 1 && deck.keptInSession == 1)
        #expect(deck.undo() == "b")
        #expect(deck.current == "b")
        #expect(deck.undo() == "a")
        #expect(deck.undo() == nil)
    }

    @Test func removingMissingAssetsKeepsTheCursorOnTheSameCard() {
        var deck = DeckState(assetIDs: ["a", "b", "c", "d"])
        deck.decide(.keep)
        deck.decide(.marked)
        deck.remove(missing: ["a", "c", "d"])
        #expect(deck.current == "c")
        #expect(deck.completed == 1)
    }
}

@Suite struct DuplicateClusteringTests {
    private func print(_ id: String, _ second: Int, hash: UInt64, aspect: Double = 1.5) -> Fingerprint {
        Fingerprint(id: id, date: date(2025, 6, 1, 12, 0, 0).addingTimeInterval(TimeInterval(second)), hash: hash, aspect: aspect)
    }

    @Test func exactCopiesGroupAcrossAnyTimeGap() {
        let prints = [print("a", 0, hash: 42), print("b", 900_000, hash: 42), print("c", 10, hash: 7)]
        let piles = DuplicateClustering.piles(prints) { $0.hash == $1.hash }
        #expect(piles == [["a", "b"]])
    }

    @Test func sameHashDifferentShapeIsNotACopy() {
        let prints = [print("a", 0, hash: 42, aspect: 1.5), print("b", 900_000, hash: 42, aspect: 0.66)]
        #expect(DuplicateClustering.piles(prints) { _, _ in false }.isEmpty)
    }

    @Test func flatImagesWithTheSameHashAreNotCopiesUnlessTheyLookAlike() {
        let prints = [print("blank1", 0, hash: 0), print("blank2", 900_000, hash: 0)]
        #expect(DuplicateClustering.piles(prints) { _, _ in false }.isEmpty)
    }

    @Test func nearDuplicatesNeedToBeCloseInTime() {
        let prints = [print("a", 0, hash: 1), print("b", 5, hash: 2), print("c", 10, hash: 3), print("far", 5000, hash: 4)]
        let piles = DuplicateClustering.piles(prints) { _, _ in true }
        #expect(piles == [["a", "b", "c"]])
    }

    @Test func candidatePairsRespectWindowAndInterval() {
        let prints = (0..<10).map { print("\($0)", $0, hash: UInt64($0)) }
        let pairs = DuplicateClustering.candidatePairs(prints)
        #expect(pairs.allSatisfy { $0.1 - $0.0 <= DuplicateClustering.neighbourWindow })
        #expect(pairs.count(where: { $0.0 == 0 }) == DuplicateClustering.neighbourWindow)
    }

    @Test func differenceHashReadsGradients() {
        let descending = (0..<72).map { UInt8(200 - ($0 % 9) * 10) }
        let ascending = (0..<72).map { UInt8(($0 % 9) * 10) }
        #expect(DuplicateClustering.differenceHash(luminance: descending) == .max)
        #expect(DuplicateClustering.differenceHash(luminance: ascending) == 0)
        #expect(DuplicateClustering.hammingDistance(.max, 0) == 64)
    }
}

@Suite struct PlaceClusteringTests {
    @Test func nearbyPhotosShareAPlaceAndUnlocatedOnesAreIgnored() {
        let assets = [asset("paris1", date(2025, 1, 1), lat: 48.8566, lon: 2.3522),
                      asset("paris2", date(2025, 1, 2), lat: 48.8606, lon: 2.3376),
                      asset("tokyo", date(2025, 1, 3), lat: 35.6762, lon: 139.6503),
                      asset("nowhere", date(2025, 1, 4))]
        let places = PlaceClustering.places(assets, cellSize: PlaceClustering.cityCellSize)
        #expect(places.count == 2)
        #expect(places[0].assetIDs == ["paris2", "paris1"])
        #expect(abs(places[0].latitude - 48.8586) < 0.001)
    }

    @Test func zoomingOutMergesPlaces() {
        let assets = [asset("paris", date(2025, 1, 1), lat: 48.85, lon: 2.35),
                      asset("versailles", date(2025, 1, 2), lat: 48.80, lon: 2.12)]
        #expect(PlaceClustering.places(assets, cellSize: 0.05).count == 2)
        #expect(PlaceClustering.places(assets, cellSize: 5).count == 1)
    }

    @Test func placesWithTheSameNameMerge() {
        let a = Place(id: "a", latitude: 10, longitude: 10, assetIDs: ["1", "2"])
        let b = Place(id: "b", latitude: 10.2, longitude: 10, assetIDs: ["3"])
        let c = Place(id: "c", latitude: 50, longitude: 50, assetIDs: ["4"])
        let merged = PlaceClustering.merged([a, b, c], names: ["a": "Lisbon", "b": "Lisbon"])
        #expect(merged.count == 2)
        #expect(merged[0].name == "Lisbon" && merged[0].place.count == 3)
        #expect(merged[1].name == nil)
    }

    @Test func coordinateLabelUsesHemispheres() {
        #expect(PlaceClustering.coordinateLabel(latitude: -33.9, longitude: 151.2) == "33.9° S, 151.2° E")
    }
}

@Suite struct StatsSummaryTests {
    @Test func monthlyDeletionsIncludeEmptyMonths() {
        let entries = [DeletionEntry(date: date(2026, 12, 2), bytes: 100, isVideo: false),
                       DeletionEntry(date: date(2026, 12, 20), bytes: 50, isVideo: true),
                       DeletionEntry(date: date(2026, 10, 1), bytes: 10, isVideo: false),
                       DeletionEntry(date: date(2024, 1, 1), bytes: 999, isVideo: false)]
        let months = StatsSummary.monthlyDeletions(entries, months: 3, today: date(2026, 12, 24), calendar: utc)
        #expect(months.map(\.count) == [1, 0, 2])
        #expect(months.last?.bytes == 150)
    }

    @Test func completedMonthsNeedEveryItemDecided() {
        let months = [MonthGroup(year: 2026, month: 1, assetIDs: ["a", "b"]),
                      MonthGroup(year: 2026, month: 2, assetIDs: ["c"])]
        #expect(StatsSummary.completedMonths(months, decided: ["a", "c"]) == 1)
    }
}

@Suite @MainActor struct DecisionStoreTests {
    @Test func verdictsFlowThroughToStats() {
        let store = DecisionStore(inMemory: true)
        let a = asset("a", date(2025, 1, 1)), b = asset("b", date(2025, 1, 2)), c = asset("c", date(2025, 1, 3))
        store.set(.keep, for: a)
        store.set(.marked, for: b)
        store.set(.marked, for: c)
        #expect(store.markedCount == 2 && store.keptCount == 1 && store.swipedCount == 3)

        store.clear(["c"])
        #expect(store.verdict(for: "c") == nil)

        store.confirmDeleted([b], sizes: ["b": 2048])
        #expect(store.deletedCount == 1 && store.bytesFreed == 2048 && store.markedCount == 0)
        #expect(store.decidedIDs == ["a"])

        store.prune(existing: ["someOtherPhoto"])
        #expect(store.keptCount == 0)
        #expect(store.deletedCount == 1, "deleted history survives pruning")
    }

    @Test func emptyLibraryNeverWipesProgress() {
        let store = DecisionStore(inMemory: true)
        store.set(.keep, for: asset("a", date(2025, 1, 1)))
        store.prune(existing: [])
        #expect(store.keptCount == 1)
    }

    @Test func deletionIsRecordedEvenIfTheRecordWasPrunedFirst() {
        let store = DecisionStore(inMemory: true)
        let a = asset("a", date(2025, 1, 1))
        store.confirmDeleted([a], sizes: ["a": 10])
        #expect(store.deletedCount == 1 && store.bytesFreed == 10)
        #expect(store.decidedCount(in: ["a"]) == 0, "a recovered photo counts as unsorted")
    }
}
