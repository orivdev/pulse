import Foundation
import Testing
@testable import PulseCore

@Suite struct PauseDetectorTests {
    @Test func reportsAStretchInWhichPulseDidNotRun() {
        var detector = PauseDetector()
        let clock = SuspendingClock.now, date = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(detector.check(at: clock, date: date) == nil)
        #expect(detector.check(at: clock + .seconds(15), date: date + 15) == nil)
        let pause = detector.check(at: clock + .seconds(7215), date: date + 7215)
        #expect(pause == DateInterval(start: date + 15, end: date + 7215))
        // Reported once; the next reading is ordinary again.
        #expect(detector.check(at: clock + .seconds(7230), date: date + 7230) == nil)
    }

    @Test func sleepAndPlannedPausesAreNotReported() {
        var detector = PauseDetector()
        let clock = SuspendingClock.now, date = Date(timeIntervalSince1970: 1_800_000_000)
        _ = detector.check(at: clock, date: date)
        // Eight hours asleep: the suspending clock barely moved.
        #expect(detector.check(at: clock + .seconds(10), date: date + 28_800) == nil)
        detector.reset()
        #expect(detector.check(at: clock + .seconds(9000), date: date + 40_000) == nil)
    }
}

@Suite struct StorageScannerTests {
    /// A made-up home folder. Every test works only inside its own temporary folder.
    private func home() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "pulse-storage-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ bytes: Int, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: bytes).write(to: url)
    }

    @Test func listsCachesBySizeAndSkipsAppleAndSmallOnes() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        try write(400_000, to: home.appending(path: "Library/Caches/dev.test.small/a"))
        try write(900_000, to: home.appending(path: "Library/Caches/dev.test.big/deep/b"))
        try write(900_000, to: home.appending(path: "Library/Caches/com.apple.Safari/c"))
        try write(1_000, to: home.appending(path: "Library/Caches/dev.test.tiny/d"))
        try write(500_000, to: home.appending(path: "Library/Developer/Xcode/DerivedData/App-abc/e"))
        let items = StorageScanner.scan(home: home, minimumBytes: 300_000)
        #expect(items.map(\.name) == ["dev.test.big", "App-abc", "dev.test.small"])
        #expect(items.map(\.category) == [.caches, .developer, .caches])
        #expect(items[0].bytes >= 900_000)
    }

    @Test func neverFollowsLinksOrCountsHardLinksTwice() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let outside = home.appending(path: "Documents/precious")
        try write(900_000, to: outside)
        let cache = home.appending(path: "Library/Caches/dev.test.app")
        try write(400_000, to: cache.appending(path: "a"))
        try FileManager.default.linkItem(at: cache.appending(path: "a"), to: cache.appending(path: "b"))
        try FileManager.default.createSymbolicLink(at: cache.appending(path: "link"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: home.appending(path: "Library/Caches/linked"),
                                                   withDestinationURL: home.appending(path: "Documents"))
        let items = StorageScanner.scan(home: home, minimumBytes: 100_000)
        #expect(items.map(\.name) == ["dev.test.app"])
        #expect(items[0].bytes < 700_000)
    }

    @Test func findsLargeFilesInTheChosenFolder() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        try write(700_000, to: home.appending(path: "Movies/film.mov"))
        try write(10_000, to: home.appending(path: "Movies/note.txt"))
        try write(700_000, to: home.appending(path: "Movies/.hidden"))
        let items = StorageScanner.largeFiles(in: home, minimumBytes: 500_000)
        #expect(items.map(\.name) == ["film.mov"])
        #expect(items[0].category == .largeFiles)
    }

    /// A real move: the folder leaves its place and arrives in the Trash with its contents, so it can be put back.
    @Test func movesAScannedItemToTheTrash() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let cache = home.appending(path: "Library/Caches/dev.test.app")
        try write(400_000, to: cache.appending(path: "a"))
        try write(400_000, to: home.appending(path: "Library/Caches/dev.test.other/b"))
        let items = StorageScanner.scan(home: home, minimumBytes: 100_000)
        let item = try #require(items.first { $0.name == "dev.test.app" })

        let trashed = try #require(try StorageScanner.moveToTrash(item))
        defer { try? FileManager.default.removeItem(at: trashed) }
        #expect(!FileManager.default.fileExists(atPath: cache.path))
        #expect(trashed.pathComponents.contains { $0.hasPrefix(".Trash") })
        #expect(try Data(contentsOf: trashed.appending(path: "a")).count == 400_000)
        #expect(FileManager.default.fileExists(atPath: home.appending(path: "Library/Caches/dev.test.other/b").path))
    }

    @Test func refusesItemsThatChangedOrMoved() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let cache = home.appending(path: "Library/Caches/dev.test.app")
        try write(400_000, to: cache.appending(path: "a"))
        let item = try #require(StorageScanner.scan(home: home, minimumBytes: 100_000).first)

        // Replaced by something else of the same name.
        try FileManager.default.moveItem(at: cache, to: home.appending(path: "kept"))
        try write(10, to: cache.appending(path: "new"))
        #expect(throws: StorageScanner.TrashError.changed) { try StorageScanner.moveToTrash(item) }
        #expect(FileManager.default.fileExists(atPath: cache.appending(path: "new").path))

        // Swapped for a link to a real folder.
        try FileManager.default.removeItem(at: cache)
        try FileManager.default.createSymbolicLink(at: cache, withDestinationURL: home.appending(path: "kept"))
        #expect(throws: StorageScanner.TrashError.changed) { try StorageScanner.moveToTrash(item) }

        // An item whose folder isn't the one that was scanned.
        let stray = StorageItem(url: home.appending(path: "kept"), category: .caches, bytes: 1, modified: .now,
                                root: home.appending(path: "Library/Caches"), device: item.device, inode: item.inode)
        #expect(throws: StorageScanner.TrashError.outsideFolder) { try StorageScanner.moveToTrash(stray) }
        #expect(FileManager.default.fileExists(atPath: home.appending(path: "kept/a").path))
    }
}

@Suite struct MacReadingTests {
    @Test func readsThisMac() async {
        let reading = await MacReading.current(window: .milliseconds(300))
        #expect((0...100).contains(reading.cpuPercent))
        #expect(reading.memory.total > 0 && reading.memory.used > 0)
        #expect((reading.disk?.total ?? 0) > 0)
    }
}
