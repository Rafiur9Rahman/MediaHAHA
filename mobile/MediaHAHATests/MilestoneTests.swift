import XCTest
import AVFoundation
import AVKit
@testable import MediaHAHA

@MainActor final class MilestoneTests: XCTestCase {
    func waitUntil(_ description: String, timeout: Double = 40, condition: @escaping () -> Bool) async throws {
        let until = Date().addingTimeInterval(timeout)
        while !condition() && Date() < until { try await Task.sleep(for: .milliseconds(250)) }
        XCTAssertTrue(condition(), description)
    }
    func testLiveAnimeSourceScope() async throws {
        let titles = try await ProviderAPI.anime(search: "", provider: Provider.choices[0], mode: "sub")
        XCTAssertFalse(titles.isEmpty)
        let title = try XCTUnwrap(titles.first)
        XCTAssertTrue(title.id.hasPrefix("kitsu:"))
        XCTAssertEqual(title.animeProvider, "Torrentio")
        XCTAssertEqual(title.animeMode, "sub")
        let details = try await ProviderAPI.detail(title)
        XCTAssertFalse(details.videos?.isEmpty ?? true)
    }
    func testNativeVideoPresentation() async throws {
        let session = PlaybackSession(request: PlaybackRequest(title: "Render", episodes: [], episodeID: "render-test"), library: Library())
        let controller = AVPlayerViewController()
        controller.player = session.player
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { session.stop(); window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("Native controller displays actual decoded video", condition: { controller.isReadyForDisplay })
        XCTAssertTrue(controller.showsPlaybackControls)
    }
    func testProviderClassification() {
        let torrent = Stream(name: "Sub", title: "Japanese", infoHash: "abc")
        XCTAssertNil(ProviderAPI.playableURL(torrent))
        XCTAssertTrue(ProviderAPI.matches(torrent, mode: "sub"))
        XCTAssertFalse(ProviderAPI.matches(torrent, mode: "dub"))
        let dual = Stream(name: "Dual Audio", url: "https://example.com/video.mp4")
        XCTAssertTrue(ProviderAPI.matches(dual, mode: "dub"))
        XCTAssertNotNil(ProviderAPI.playableURL(dual))
        XCTAssertNil(ProviderAPI.playableURL(Stream(url: "https://user:secret@example.com/a.mp4")))
        XCTAssertEqual(ProviderAPI.normalized("kitsu:42:1:3"), "kitsu:42:3")
    }
    func testDirectDownloadAndLocalPlayback() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let downloads = Downloads(directory: directory)
        downloads.begin(url: URL(string: "https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4")!, title: "CC0 Flower")
        try await waitUntil("Movie downloads to app storage", timeout: 60, condition: { downloads.active.isEmpty })
        XCTAssertNil(downloads.error)
        let movie = try XCTUnwrap(downloads.movies.first)
        let reopened = Downloads(directory: directory)
        XCTAssertEqual(reopened.movies.count, 1)
        let request = PlaybackRequest(title: movie.title, episodes: [], episodeID: "offline-test", sources: [downloads.url(for: movie)])
        let library = Library(); library.record("offline-test", time: 0)
        let session = PlaybackSession(request: request, library: library)
        defer { session.stop() }
        try await waitUntil("Downloaded file plays from a file URL", condition: { session.position > 1 })
        XCTAssertNil(session.error)
    }
    func testLiveCatalogAndEpisodes() async throws {
        let movies = try await CatalogAPI.catalog("movie", search: "")
        XCTAssertFalse(movies.isEmpty)
        let search = try await CatalogAPI.catalog("series", search: "Breaking Bad")
        XCTAssertFalse(search.isEmpty)
        let details = try await CatalogAPI.detail(try XCTUnwrap(search.first))
        XCTAssertFalse(details.videos?.isEmpty ?? true)
    }
    func testRealHLSPlaybackPauseSeekAndStop() async throws {
        let library = Library()
        let request = PlaybackRequest(title: "Test", episodes: Title.sample.videos!, episodeID: "test-hls")
        library.record("test-hls", time: 0)
        let session = PlaybackSession(request: request, library: library)
        defer { session.stop() }
        try await waitUntil("Real HLS must advance", condition: { session.position > 2 })
        XCTAssertNil(session.error)
        session.player.pause()
        let pausedAt = session.player.currentTime().seconds
        try await Task.sleep(for: .seconds(27))
        XCTAssertEqual(session.player.currentTime().seconds, pausedAt, accuracy: 0.5)
        XCTAssertNil(session.error, "Deliberate pause must not fail over")
        session.seek(30)
        session.player.play()
        try await waitUntil("Seek must reach 30 seconds", condition: { session.position >= 30 })
        session.stop()
        XCTAssertNil(session.player.currentItem)
        XCTAssertGreaterThan(library.progress["test-hls"] ?? 0, 20)
    }
    func testFailureFallbackAndCountdownCancellation() async throws {
        let library = Library()
        var request = PlaybackRequest(title: "Fallback", episodes: Title.sample.videos!, episodeID: "sample:1:1")
        library.record(request.episodeID, time: 0)
        request.sources.insert(URL(string: "https://devstreaming-cdn.apple.com/not-a-real-mediahaha-stream.m3u8")!, at: 0)
        let session = PlaybackSession(request: request, library: library)
        defer { session.stop() }
        try await waitUntil("Failed URL must fall back to actual HLS", timeout: 65, condition: { session.position > 1 })
        XCTAssertNil(session.error)
        NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: session.player.currentItem)
        try await waitUntil("Countdown starts at ten", timeout: 2, condition: { session.countdown != nil })
        session.cancelNext()
        try await Task.sleep(for: .seconds(11))
        XCTAssertEqual(session.episodeID, "sample:1:1")
        XCTAssertNil(session.countdown)
        NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: session.player.currentItem)
        try await waitUntil("Next episode automatically starts", timeout: 14, condition: { session.episodeID == "sample:1:2" })
    }
}
