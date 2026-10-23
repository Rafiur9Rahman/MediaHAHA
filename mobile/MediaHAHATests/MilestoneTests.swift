import XCTest
import AVFoundation
import AVKit
import VLCKit
@testable import MediaHAHA

@MainActor final class MilestoneTests: XCTestCase {
    func waitUntil(_ description: String, timeout: Double = 40, condition: @escaping () -> Bool) async throws {
        let until = Date().addingTimeInterval(timeout)
        while !condition() && Date() < until { try await Task.sleep(for: .milliseconds(250)) }
        XCTAssertTrue(condition(), description)
    }
    func testMKVTorrentVideoAudioAndSubtitles() async throws {
        let (data, _) = try await URLSession.shared.data(from: URL(string: "https://samples.ffmpeg.org/Matroska/multiple_tracks.mkv")!)
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mkv")
        try data.write(to: fixture); defer { try? FileManager.default.removeItem(at: fixture) }
        let library = Library(); library.record("mkv-torrent-test", time: 0)
        let request = TorrentPlaybackRequest(title: "MKV tracks", streams: [Stream(url: "https://example.invalid/fixture.mkv", fileIdx: 0)], episodeID: "mkv-torrent-test")
        let session = TorrentPlaybackSession(request: request, library: library, verificationFile: fixture)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene); let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible()
        let drawable = session.surface; drawable.view.frame = controller.view.bounds
        drawable.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; controller.view.addSubview(drawable.view)
        session.attachSurface()
        defer { session.stop(); window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("Torrent MKV decodes and exposes multiple tracks", timeout: 45, condition: { session.position > 1 && session.hasPresentedVideoFrame && session.audioTracks.filter { $0.id >= 0 }.count >= 2 && session.subtitleTracks.filter { $0.id >= 0 }.count >= 2 })
        XCTAssertGreaterThan(session.snapshot?.peerBytes ?? 0, 0)
        let audio = try XCTUnwrap(session.audioTracks.first { $0.id >= 0 && $0.id != session.player.currentAudioTrackIndex })
        session.player.currentAudioTrackIndex = audio.id
        try await waitUntil("Audio selection changes", condition: { session.player.currentAudioTrackIndex == audio.id })
        let sub = try XCTUnwrap(session.subtitleTracks.first { $0.id >= 0 })
        session.player.currentVideoSubTitleIndex = sub.id
        try await waitUntil("Subtitle selection changes", condition: { session.player.currentVideoSubTitleIndex == sub.id })
        session.player.currentVideoSubTitleIndex = -1
        try await waitUntil("Subtitles can be disabled", condition: { session.player.currentVideoSubTitleIndex == -1 })
    }
    func testNativeCatalogAutoNextResolvesEpisode() async throws {
        let library = Library(); library.record("auto:1", time: 0); library.record("auto:2", time: 0)
        let clip = Stream(url: "https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4")
        let episodes = [Episode(id: "auto:1", title: "One", season: 1, episode: 1), Episode(id: "auto:2", title: "Two", season: 1, episode: 2)]
        var resolved: [String] = []
        let request = TorrentPlaybackRequest(title: "Auto next", streams: [clip], episodeID: "auto:1", episodes: episodes, resolveNext: { episode in resolved.append(episode.id); return [clip] })
        let session = TorrentPlaybackSession(request: request, library: library)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene); let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible()
        let drawable = session.surface; drawable.view.frame = controller.view.bounds
        drawable.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; controller.view.addSubview(drawable.view)
        session.attachSurface()
        defer { session.stop(); window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("Natural end starts next-episode countdown", timeout: 20, condition: { session.countdown != nil })
        XCTAssertEqual(session.countdown, 10)
        try await waitUntil("Countdown resolves the actual next episode", timeout: 16, condition: { session.episodeID == "auto:2" })
        XCTAssertEqual(resolved, ["auto:2"])
    }
    func testPublicMagnetOnlyPlayback() async throws {
        let library = Library(); library.record("public-magnet-test", time: 0)
        let stream = Stream(name: "Open movie", infoHash: "dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c", sources: ["tracker:udp://tracker.opentrackr.org:1337/announce"])
        let session = TorrentPlaybackSession(request: TorrentPlaybackRequest(title: "Magnet-only open movie", streams: [stream], episodeID: "public-magnet-test"), library: library)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene); let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible()
        let drawable = session.surface; drawable.view.frame = controller.view.bounds
        drawable.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; controller.view.addSubview(drawable.view)
        session.attachSurface()
        defer { session.stop(); window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("Info-hash-only source discovers metadata and plays from peers", timeout: 115, condition: { session.position > 1 && session.player.hasVideoOut })
        XCTAssertNil(session.error)
        XCTAssertFalse(session.loading)
        XCTAssertGreaterThan(session.snapshot?.peerBytes ?? 0, 0)
    }
    func testNativeCountdownCancelAndPlayNow() async throws {
        let library = Library(); library.record("cancel:1", time: 0); library.record("cancel:2", time: 0)
        let clip = Stream(url: "https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4")
        let episodes = [Episode(id: "cancel:1", title: "One", season: 1, episode: 1), Episode(id: "cancel:2", title: "Two", season: 1, episode: 2)]
        var resolved: [String] = []
        let request = TorrentPlaybackRequest(title: "Cancel next", streams: [clip], episodeID: "cancel:1", episodes: episodes, resolveNext: { episode in resolved.append(episode.id); return [clip] })
        let session = TorrentPlaybackSession(request: request, library: library)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene); let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible()
        let drawable = session.surface; drawable.view.frame = controller.view.bounds
        drawable.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; controller.view.addSubview(drawable.view)
        session.attachSurface()
        defer { session.stop(); window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("Natural completion starts countdown", timeout: 20, condition: { session.countdown != nil })
        session.cancelNext()
        try await Task.sleep(for: .seconds(11))
        XCTAssertEqual(session.episodeID, "cancel:1"); XCTAssertTrue(resolved.isEmpty)
        session.playNext()
        try await waitUntil("Play now resolves without waiting again", timeout: 5, condition: { session.episodeID == "cancel:2" })
        XCTAssertEqual(resolved, ["cancel:2"])
    }
    func testRepeatedCloseAndReopenRendersPeerVideo() async throws {
        let (data, _) = try await URLSession.shared.data(from: URL(string: "https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4")!)
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        try data.write(to: fixture); defer { try? FileManager.default.removeItem(at: fixture) }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene); let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        for index in 0..<3 {
            let request = TorrentPlaybackRequest(title: "Reopen test", streams: [Stream(url: "https://example.invalid/fixture.mp4", fileIdx: 0)], episodeID: "reopen-\(index)")
            let session = TorrentPlaybackSession(request: request, library: Library(), verificationFile: fixture)
            let container = VideoSurfaceContainer(output: session.surface.view); container.frame = controller.view.bounds
            controller.view.addSubview(container); container.layoutIfNeeded(); session.attachSurface()
            try await waitUntil("Reopened session \(index) presents real decoded frames", timeout: 40, condition: { session.position > 0.5 && session.hasPresentedVideoFrame })
            XCTAssertGreaterThan(session.snapshot?.peerBytes ?? 0, 0)
            session.stop(); container.removeFromSuperview()
            try await Task.sleep(for: .milliseconds(250))
        }
    }
    func testMinimiseRestoreKeepsPlaybackAndPeers() async throws {
        let hub = PlaybackCoordinator(); defer { hub.close() }
        let stream = Stream(infoHash: "dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c", sources: ["tracker:udp://tracker.opentrackr.org:1337/announce"])
        let request = TorrentPlaybackRequest(title: "Persistent peer video", streams: [stream], episodeID: "minimise-test")
        let library = Library(); library.record(request.episodeID, time: 0)
        let downloads = Downloads()
        let session = hub.acquire(request, library: library, downloads: downloads)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene); let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        let full = VideoSurfaceContainer(output: session.surface.view); full.frame = controller.view.bounds
        controller.view.addSubview(full); full.layoutIfNeeded(); session.attachSurface()
        try await waitUntil("Full player renders peer video", timeout: 115, condition: { session.position > 1 && session.hasPresentedVideoFrame })
        hub.minimize()
        let miniature = VideoSurfaceContainer(output: session.surface.view); miniature.frame = CGRect(x: 10, y: 10, width: 260, height: 146)
        controller.view.addSubview(miniature); miniature.layoutIfNeeded(); full.removeFromSuperview()
        let before = session.position
        try await waitUntil("Minimised player keeps rendering and advancing", timeout: 10, condition: { session.position > before + 1 && session.hasPresentedVideoFrame })
        hub.restore()
        let restored = hub.acquire(request, library: library, downloads: downloads)
        XCTAssertTrue(restored === session, "Restore must not create a new torrent or decoder session")
        let large = VideoSurfaceContainer(output: session.surface.view); large.frame = controller.view.bounds
        controller.view.addSubview(large); large.layoutIfNeeded(); miniature.removeFromSuperview()
        try await waitUntil("Restored player still presents real frames", condition: { session.hasPresentedVideoFrame })
        XCTAssertGreaterThan(session.snapshot?.peerBytes ?? 0, 0)
        hub.close(); XCTAssertNil(hub.session)
    }
    func testPictureInPictureTorrent() async throws {
#if targetEnvironment(simulator)
        throw XCTSkip("Sample-buffer PiP requires physical-device verification")
#else
        let library = Library(); library.record("pip-verification", time: 0)
        let stream = Stream(name: "Open movie", infoHash: "dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c", sources: ["tracker:udp://tracker.opentrackr.org:1337/announce"])
        let session = TorrentPlaybackSession(request: TorrentPlaybackRequest(title: "Picture in Picture verification", streams: [stream], episodeID: "pip-verification"), library: library)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene); let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible()
        let drawable = session.surface; drawable.view.frame = controller.view.bounds
        drawable.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; controller.view.addSubview(drawable.view); session.attachSurface()
        defer { session.stop(); window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("Peer-fetched video renders and PiP controller is ready", timeout: 120, condition: { session.position > 2 && session.player.hasVideoOut && session.pictureInPictureReady })
        session.startPictureInPicture()
        try await waitUntil("System PiP starts with real torrent video", timeout: 15, condition: { session.pictureInPictureActive })
        print("MEDIAHAHA_PIP_READY_FOR_HOME")
        try await waitUntil("User switches to the Home Screen", timeout: 120, condition: { UIApplication.shared.applicationState == .background })
        let before = session.position
        try await Task.sleep(for: .seconds(15))
        XCTAssertTrue(session.pictureInPictureActive)
        XCTAssertGreaterThan(session.position, before + 5)
        XCTAssertNil(session.error)
        XCTAssertGreaterThan(session.snapshot?.peerBytes ?? 0, 0)
        print("MEDIAHAHA_PIP_BACKGROUND_VERIFIED")
        try await waitUntil("User returns to MediaHAHA", timeout: 120, condition: { UIApplication.shared.applicationState == .active })
        let returnedAt = session.position
        try await Task.sleep(for: .seconds(3))
        XCTAssertGreaterThan(session.position, returnedAt)
        print("MEDIAHAHA_PIP_RETURN_VERIFIED")
#endif
    }
    func testPlaybackClock() {
        XCTAssertEqual(PlaybackClock.string(19), "0:19")
        XCTAssertEqual(PlaybackClock.string(3084), "51:24")
        XCTAssertEqual(PlaybackClock.string(7384), "2:03:04")
        XCTAssertEqual(PlaybackClock.string(.nan), "0:00")
    }
    func testTorrentFileRouting() {
        let files = [TorrentFile(index: 0, name: "Season/episode1.mkv", length: 10), TorrentFile(index: 1, name: "Season/episode2.mkv", length: 20)]
        XCTAssertNil(TorrentInput.preferredFile(files, source: Stream(infoHash: String(repeating: "a", count: 40))))
        XCTAssertEqual(TorrentInput.preferredFile(files, source: Stream(fileIdx: 1))?.index, 1)
        XCTAssertNil(TorrentInput.preferredFile(files, source: Stream(fileIdx: 99)))
        XCTAssertNil(TorrentInput.magnet(Stream(infoHash: "invalid")))
        let sorted = TorrentInput.ranked([Stream(name: "4K", infoHash: String(repeating: "b", count: 40)), Stream(name: "1080p", infoHash: String(repeating: "a", count: 40)), Stream(name: "duplicate", infoHash: String(repeating: "a", count: 40))])
        XCTAssertEqual(sorted.count, 2); XCTAssertEqual(sorted.first?.name, "1080p")
        XCTAssertTrue(TorrentInput.magnet(Stream(infoHash: String(repeating: "a", count: 40)))?.contains("urn:btih:") == true)
    }
    func testTorrentNativePeerPlaybackPauseSeekCleanup() async throws {
        let (data, _) = try await URLSession.shared.data(from: URL(string: "https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4")!)
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        try data.write(to: fixture)
        defer { try? FileManager.default.removeItem(at: fixture) }
        let library = Library(); library.record("native-torrent-test", time: 0)
        let request = TorrentPlaybackRequest(title: "TCP fixture", streams: [Stream(url: "https://example.invalid/fixture.mp4", fileIdx: 0)], episodeID: "native-torrent-test")
        let offlineRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: offlineRoot) }
        let downloads = Downloads(directory: offlineRoot)
        let session = TorrentPlaybackSession(request: request, library: library, verificationFile: fixture, downloads: downloads)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene); let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible()
        let drawable = session.surface; drawable.view.frame = controller.view.bounds
        drawable.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; controller.view.addSubview(drawable.view)
        session.attachSurface()
        defer { session.stop(); window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("Actual peer-fetched video decodes on iPad", timeout: 40, condition: { session.position > 0.5 && session.player.hasVideoOut })
        XCTAssertGreaterThan(session.snapshot?.peerBytes ?? 0, 0)
        XCTAssertGreaterThan(session.snapshot?.pieces ?? 0, 0)
        let folder = try XCTUnwrap(session.cacheDirectory)
        session.togglePause()
        let pausedAt = session.position
        try await Task.sleep(for: .seconds(38))
        XCTAssertNil(session.error)
        XCTAssertEqual(session.sourceNumber, 1)
        XCTAssertEqual(session.position, pausedAt, accuracy: 0.6)
        session.seek(2); session.togglePause()
        try await waitUntil("Seek resumes from a requested torrent range", condition: { session.position >= 2.2 })
        session.suspend()
        try await Task.sleep(for: .seconds(2))
        session.resumeFromBackground()
        XCTAssertNil(session.error, "A brief app switch preserves the torrent session")
        session.saveOffline()
        try await waitUntil("Selected torrent saves in Downloads", timeout: 30, condition: { downloads.movies.count == 1 })
        let saved = try XCTUnwrap(downloads.movies.first)
        XCTAssertEqual(try Data(contentsOf: downloads.url(for: saved)), data)
        session.stop()
        try await waitUntil("Closing torrent playback deletes its cache", condition: { !FileManager.default.fileExists(atPath: folder.path) })
    }
    func testPublicOpenMovieTorrentPlayback() async throws {
        let library = Library(); library.record("public-torrent-test", time: 0)
        let request = TorrentPlaybackRequest(title: "Public Big Buck Bunny", streams: [Stream(url: "https://example.invalid/missing-video.mp4"), Stream(url: "https://webtorrent.io/torrents/big-buck-bunny.torrent")], episodeID: "public-torrent-test")
        let session = TorrentPlaybackSession(request: request, library: library)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene); let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible()
        let drawable = session.surface; drawable.view.frame = controller.view.bounds
        drawable.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; controller.view.addSubview(drawable.view)
        session.attachSurface()
        defer { session.stop(); window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("Public torrent yields real decoded video", timeout: 115, condition: { session.position > 1 && session.player.hasVideoOut })
        XCTAssertNil(session.error)
        XCTAssertGreaterThan(session.snapshot?.pieces ?? 0, 0)
        XCTAssertEqual(session.sourceNumber, 2, "Failed native source must fall back to the public torrent")
        print("Public torrent verified pieces: \(session.snapshot?.pieces ?? 0), TCP peer bytes: \(session.snapshot?.peerBytes ?? 0)")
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
