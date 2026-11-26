import Cocoa
import XCTest
@testable import BingPaper

private final class StubPictureManager: BingPictureManager {
    var requests: [(String, (Result<Data, Error>) -> Void)] = []

    override func fetchData(url: String, completion: @escaping (Result<Data, Error>) -> Void) {
        requests.append((url, completion))
    }
}

class BingPaperTests: XCTestCase {
    private var directory: URL!
    private var manager: StubPictureManager!
    private let metadata = Data("""
        {"images":[{"startdate":"20261126","urlbase":"/test","copyright":"Test","copyrightlink":"https://example.com"}]}
        """.utf8)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        manager = StubPictureManager()
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func date(_ value: String, zone: String = "Asia/Kolkata") -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: zone)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: value)!
    }

    private func calendar(_ zone: String = "Asia/Kolkata") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func loadPanel() throws -> (objects: [Any], view: NSView, controller: StatusBarViewController) {
        let nib = try XCTUnwrap(NSNib(nibNamed: "StatusBarView", bundle: Bundle(for: AppDelegate.self)))
        var objects: NSArray?
        XCTAssertTrue(nib.instantiate(withOwner: nil, topLevelObjects: &objects))
        let retainedObjects = try XCTUnwrap(objects as? [Any])
        let view = try XCTUnwrap(retainedObjects.compactMap { $0 as? NSView }.first)
        let controller = try XCTUnwrap(retainedObjects.compactMap { $0 as? StatusBarViewController }.first)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.frame.size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        window.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
        return (retainedObjects + [window], view, controller)
    }

    func testPanelControlsHaveSeparateFrames() throws {
        let panel = try loadPanel()
        let controls = panel.view.subviews
        for (index, control) in controls.enumerated() {
            XCTAssertFalse(control.hasAmbiguousLayout)
            XCTAssertTrue(panel.view.bounds.contains(control.frame), "Control \(control) with frame \(control.frame) extends outside \(panel.view.bounds)")
            for other in controls.dropFirst(index + 1) {
                XCTAssertFalse(control.frame.intersects(other.frame), "Frames \(control.frame) and \(other.frame) overlap")
            }
        }
        panel.controller.todayButton.title = "Fetching..."
        XCTAssertLessThanOrEqual(panel.controller.todayButton.intrinsicContentSize.width,
                                 panel.controller.todayButton.frame.width)
        withExtendedLifetime(panel.objects) {}
    }

    func testSettingsRegionSelectionSavesAndFetchesRegion() throws {
        let key = SharedPreferences.Key.CurrentSelectedBingRegion
        let original = UserDefaults.standard.object(forKey: key)
        defer {
            if let original = original { UserDefaults.standard.set(original, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        SharedPreferences.set("", forKey: key)
        let panel = try loadPanel()
        panel.controller.bingPictureManager = manager
        let settings = GeneralPreferencesViewController()
        _ = settings.view
        let india = try XCTUnwrap(settings.regionSelectMenu.items.compactMap { $0 as? MenuItem }.first { $0.value == "IN" })
        settings.selectRegion(india)
        panel.controller.synchronizeRegionSelection()
        XCTAssertEqual(SharedPreferences.string(forKey: key), "IN")
        XCTAssertEqual(manager.requests.count, 1)
        XCTAssertTrue(manager.requests[0].0.hasSuffix("cc=IN"))
        XCTAssertFalse(panel.controller.previousDayButton.isEnabled)
        XCTAssertFalse(panel.controller.nextDayButton.isEnabled)
        // A second choice waits for the in-flight request and replaces its result.
        let unitedStates = try XCTUnwrap(settings.regionSelectMenu.items.compactMap { $0 as? MenuItem }.first { $0.value == "US" })
        settings.selectRegion(unitedStates)
        panel.controller.synchronizeRegionSelection()
        XCTAssertEqual(manager.requests.count, 1)
        manager.requests[0].1(.failure(DataError.invalidResponse))
        let switched = expectation(description: "Latest region is fetched")
        DispatchQueue.main.async {
            XCTAssertEqual(self.manager.requests.count, 2)
            XCTAssertTrue(self.manager.requests.last!.0.hasSuffix("cc=US"))
            switched.fulfill()
        }
        wait(for: [switched], timeout: 2)
        withExtendedLifetime(panel.objects) {}
    }

    func testPanelPreview() throws {
        let panel = try loadPanel()
        panel.controller.dateTextField.stringValue = "2026-11-26"
        panel.controller.wallpaperInfoButton.title = "Bing daily wallpaper\nLandscape and wildlife photography\nPhoto information"
        let bitmap = try XCTUnwrap(panel.view.bitmapImageRepForCachingDisplay(in: panel.view.bounds))
        panel.view.cacheDisplay(in: panel.view.bounds, to: bitmap)
        let image = NSImage(size: panel.view.bounds.size)
        image.lockFocus()
        NSColor.windowBackgroundColor.setFill()
        panel.view.bounds.fill()
        NSImage(cgImage: try XCTUnwrap(bitmap.cgImage), size: image.size)
            .draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        image.unlockFocus()
        let preview = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        let data = try XCTUnwrap(preview.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: "/tmp/BingPaper-panel-preview.png"))
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = "BingPaper panel"
        attachment.lifetime = .keepAlways
        add(attachment)
        withExtendedLifetime(panel.objects) {}
    }

    func testRefreshBoundaryBeforeAtAndAfterSix() {
        for (now, expected) in [
            ("2026-11-26 05:59:59", "2026-11-25 06:00:00"),
            ("2026-11-26 06:00:00", "2026-11-26 06:00:00"),
            ("2026-11-28 14:00:00", "2026-11-28 06:00:00")
        ] {
            XCTAssertEqual(DailyRefreshSchedule.boundary(at: date(now), calendar: calendar()), date(expected))
        }
    }

    func testRefreshBoundaryAcrossDaylightSavingChanges() {
        let zone = "America/New_York"
        for (now, expected) in [
            ("2026-03-08 05:30:00", "2026-03-07 06:00:00"),
            ("2026-11-01 05:30:00", "2026-10-31 06:00:00")
        ] {
            XCTAssertEqual(DailyRefreshSchedule.boundary(at: date(now, zone: zone), calendar: calendar(zone)),
                           date(expected, zone: zone))
        }
    }

    func testMissedRefreshStartupAndRetryDecisions() {
        let boundary = date("2026-11-26 06:00:00")
        XCTAssertTrue(DailyRefreshSchedule.isDue(lastRefresh: nil, boundary: boundary, startup: false))
        XCTAssertTrue(DailyRefreshSchedule.isDue(lastRefresh: date("2026-11-24 06:00:00"), boundary: boundary, startup: false))
        XCTAssertFalse(DailyRefreshSchedule.isDue(lastRefresh: boundary, boundary: boundary, startup: false))
        XCTAssertTrue(DailyRefreshSchedule.isDue(lastRefresh: boundary, boundary: boundary, startup: true))
    }

    func testDownloadCompletesAfterImageIsWritten() throws {
        let completed = expectation(description: "Image is ready")
        manager.fetchLastWallpaper(workDir: directory.path, atRegin: "IN") { date in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(date, "2026-11-26")
            XCTAssertTrue(self.manager.checkWallpaperExist(workDir: self.directory.path, onDate: date!, atRegion: "IN"))
            completed.fulfill()
        }
        XCTAssertEqual(manager.requests.count, 1)
        manager.requests[0].1(.success(metadata))
        XCTAssertEqual(manager.requests.count, 2)
        XCTAssertFalse(manager.checkWallpaperExist(workDir: directory.path, onDate: "2026-11-26", atRegion: "IN"))
        let image = NSImage(size: NSSize(width: 1, height: 1))
        image.lockFocus()
        NSColor.blue.setFill()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        image.unlockFocus()
        manager.requests[1].1(.success(try XCTUnwrap(image.tiffRepresentation)))
        wait(for: [completed], timeout: 2)
    }

    func testFailedImageDownloadCanBeRetried() {
        let failed = expectation(description: "Failure completes")
        manager.fetchLastWallpaper(workDir: directory.path, atRegin: "") { date in
            XCTAssertNil(date)
            failed.fulfill()
        }
        manager.requests[0].1(.success(metadata))
        manager.requests[1].1(.failure(DataError.invalidResponse))
        wait(for: [failed], timeout: 2)
        XCTAssertFalse(manager.checkWallpaperExist(workDir: directory.path, onDate: "2026-11-26", atRegion: ""))
        manager.fetchLastWallpaper(workDir: directory.path, atRegin: "") { _ in }
        manager.requests[2].1(.success(metadata))
        XCTAssertEqual(manager.requests.count, 4)
    }

    func testEmptyArchiveCompletesWithoutCrashing() {
        let completed = expectation(description: "Empty archive")
        manager.fetchLastWallpaper(workDir: directory.path, atRegin: "") { date in
            XCTAssertNil(date)
            completed.fulfill()
        }
        manager.requests[0].1(.success(Data("{\"images\":[]}".utf8)))
        wait(for: [completed], timeout: 2)
        XCTAssertEqual(manager.requests.count, 1)
    }
}
