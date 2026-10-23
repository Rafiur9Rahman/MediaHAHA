import SwiftUI
import AVFoundation
@preconcurrency import VLCKit
import Torrentbridge

struct TorrentFile: Decodable, Identifiable {
    let index: Int
    let name: String
    let length: Int64
    var id: Int { index }
    var isVideo: Bool { ["mkv", "mp4", "m4v", "mov", "avi", "webm", "ts"].contains(URL(fileURLWithPath: name).pathExtension.lowercased()) }
}
struct TorrentSnapshot: Decodable {
    let metadata: Bool
    let files: [TorrentFile]
    let peers: Int
    let completed: Int64
    let total: Int64
    let peerBytes: Int64
    let pieces: Int
}
struct TorrentPlaybackRequest: Identifiable {
    let id = UUID()
    let title: String
    let streams: [Stream]
    let episodeID: String
    var episodes: [Episode] = []
    var resolveNext: ((Episode) async throws -> [Stream])?
}
enum TorrentInput {
    static func magnet(_ stream: Stream) -> String? {
        if let raw = stream.url, raw.hasPrefix("magnet:?"), URLComponents(string: raw)?.queryItems?.contains(where: { $0.name == "xt" && $0.value?.hasPrefix("urn:btih:") == true }) == true { return raw }
        guard let hash = stream.infoHash, hash.range(of: "^[0-9a-fA-F]{40}$", options: .regularExpression) != nil else { return nil }
        var parts = URLComponents(); parts.scheme = "magnet"
        let trackers = (stream.sources ?? []).filter { $0.hasPrefix("tracker:") }.map { String($0.dropFirst(8)) }
        let defaults = ["udp://tracker.opentrackr.org:1337/announce", "udp://open.stealth.si:80/announce", "udp://tracker.torrent.eu.org:451/announce"]
        parts.queryItems = [URLQueryItem(name: "xt", value: "urn:btih:" + hash)] + (trackers.isEmpty ? defaults : trackers).filter { ["udp", "https", "http"].contains(URL(string: $0)?.scheme ?? "") }.map { URLQueryItem(name: "tr", value: $0) }
        return parts.string
    }
    static func offlineURL(_ stream: Stream) -> URL? {
        guard let raw = stream.url, let url = URL(string: raw), url.isFileURL else { return nil }
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OfflineMovies").standardizedFileURL.path + "/"
        return url.standardizedFileURL.path.hasPrefix(root) ? url : nil
    }
    static func ranked(_ sources: [Stream]) -> [Stream] {
        var seen = Set<String>()
        let unique = sources.filter { source in
            guard isSupported(source) else { return false }
            let key = source.infoHash.map { $0.lowercased() + ":" + String(source.fileIdx ?? -1) + ":" + (source.behaviorHints?.filename ?? "") } ?? source.url ?? ""
            return seen.insert(key).inserted
        }
        func score(_ stream: Stream) -> Int {
            if let url = ProviderAPI.playableURL(stream), url.pathExtension.lowercased() != "torrent" { return -1 }
            let text = [stream.name, stream.title].compactMap { $0 }.joined(separator: " ").lowercased()
            if text.contains("1080") { return 0 }
            if text.contains("720") { return 1 }
            if text.contains("480") { return 2 }
            if text.contains("2160") || text.contains("4k") { return 4 }
            return 3
        }
        return unique.enumerated().sorted { score($0.element) == score($1.element) ? $0.offset < $1.offset : score($0.element) < score($1.element) }.map(\.element)
    }
    static func isSupported(_ stream: Stream) -> Bool {
        magnet(stream) != nil || ProviderAPI.playableURL(stream) != nil || offlineURL(stream) != nil
    }
    static func preferredFile(_ files: [TorrentFile], source: Stream) -> TorrentFile? {
        if let index = source.fileIdx { return files.first { $0.index == index && $0.isVideo } }
        if let filename = source.behaviorHints?.filename {
            let matches = files.filter { $0.isVideo && ($0.name == filename || URL(fileURLWithPath: $0.name).lastPathComponent == URL(fileURLWithPath: filename).lastPathComponent) }
            if matches.count == 1 { return matches.first }
        }
        let videos = files.filter(\.isVideo)
        return videos.count == 1 ? videos.first : nil
    }
}

private final class OwnedVLCBackend {
    let player = VLCMediaPlayer()
    let commands = DispatchQueue(label: "MediaHAHA.VLC." + UUID().uuidString, qos: .userInitiated)
    deinit {
        // The last decoder release always runs off the UI thread, after queued
        // stop work. VLC 4 caches outputs per player; a closed session must not
        // lend its cached renderer to a different session's view.
        let retired = player
        commands.async { withExtendedLifetime(retired) { } }
    }
}
@MainActor final class TorrentPlaybackSession: NSObject, ObservableObject, VLCPictureInPictureMediaControlling {
    private var backend = OwnedVLCBackend()
    private var startedSource = false
    var player: VLCMediaPlayer { backend.player }
    @Published var pictureInPictureReady = false
    @Published var pictureInPictureActive = false
    private var pipController: (any VLCPictureInPictureWindowControlling)?
    @Published var offlineStatus: String?
    @Published var savingOffline = false
    private var savedOffline = false
    private var exportingOffline = false
    private var selectedVideo: TorrentFile?
    private weak var downloads: Downloads?
    lazy var surface = PiPDrawable(session: self)
    private var surfaceAttached = false
    private var pendingVideo: URL?
    @Published var loading = true
    @Published var status = "Opening source…"
    @Published var error: String?
    @Published var choices: [TorrentFile] = []
    @Published var snapshot: TorrentSnapshot?
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var paused = false
    @Published var countdown: Int?
    @Published var sourceNumber = 1
    @Published var episodeID: String
    @Published var audioTracks: [Track] = []
    @Published var subtitleTracks: [Track] = []
    struct Track: Identifiable { let id: Int32; let name: String }
    private let request: TorrentPlaybackRequest
    private let library: Library
    private var streams: [Stream]
    private var sourceIndex = 0
    private var engine: TorrentbridgeEngine?
    private(set) var cacheDirectory: URL?
    private var preparation: Task<Void, Never>?
    private var timer: Timer?
    private var generation = UUID()
    private var active = true
    private var awaitingMetadata = false
    private var playerStarting = true
    private var openingAt = Date()
    private var advancedAt = Date()
    private var lastTime = -1.0
    private var resumeAt = 0.0
    private var appliedResume = false
    private var ended = false
    private var nextResolving = false
    private var autoplayDeadline: Date?
    private var seekingUntil = Date.distantPast
    var currentSource: Stream? { streams.indices.contains(sourceIndex) ? streams[sourceIndex] : nil }
    var nextEpisode: Episode? {
        guard request.resolveNext != nil, let index = request.episodes.firstIndex(where: { $0.id == episodeID }), request.episodes.indices.contains(index + 1) else { return nil }
        return request.episodes[index + 1]
    }
    init(request: TorrentPlaybackRequest, library: Library, verificationFile: URL? = nil, downloads: Downloads? = nil) {
        self.request = request; self.library = library; streams = Array(TorrentInput.ranked(request.streams).prefix(8)); episodeID = request.episodeID
        super.init()
        self.downloads = downloads
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        resumeAt = library.progress[episodeID] ?? 0
        if let verificationFile { prepareEngine { engine in try engine.startVerificationPeer(verificationFile.path) } }
        else { beginSource() }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in Task { @MainActor in self?.update() } }
    }
    private func beginSource() {
        cleanupSource()
        if startedSource { backend = OwnedVLCBackend() }
        startedSource = true
        guard active else { return }
        guard let source = currentSource else { loading = false; error = "No playable source remains. Try another source or episode."; return }
        sourceNumber = sourceIndex + 1; status = "Connecting to source \(sourceNumber)…"; loading = true; error = nil; paused = false; ended = false
        openingAt = Date(); advancedAt = Date(); appliedResume = false; lastTime = -1; duration = 0; position = 0
        if let local = TorrentInput.offlineURL(source) { startVideo(local) }
        else if let magnet = TorrentInput.magnet(source) {
            prepareEngine { engine in try engine.addMagnet(magnet) }
        } else if let url = ProviderAPI.playableURL(source), url.pathExtension.lowercased() == "torrent" {
            let token = generation
            preparation = Task { [weak self] in
                do {
                    let (data, response) = try await URLSession.shared.data(from: url)
                    guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode), data.count <= 8_000_000 else { throw URLError(.badServerResponse) }
                    guard let self, self.active, self.generation == token, !Task.isCancelled else { return }
                    self.prepareEngine { engine in try engine.addTorrentFile(data) }
                } catch { if let self, self.generation == token, !Task.isCancelled { self.failSource("Could not load torrent metadata.") } }
            }
        } else if let url = ProviderAPI.playableURL(source) { startVideo(url) }
        else { failSource("Unsupported source.") }
    }
    private func prepareEngine(_ add: @escaping (TorrentbridgeEngine) throws -> Void) {
        let token = generation
        awaitingMetadata = true; status = "Finding peers and video metadata…"
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("TorrentPlayback", isDirectory: true).appendingPathComponent(UUID().uuidString)
        cacheDirectory = folder
        preparation = Task { [weak self] in
            do {
                let engine = try await Task.detached(priority: .userInitiated) {
                    var error: NSError?
                    guard let engine = TorrentbridgeNewEngine(folder.path, &error) else { throw error ?? NSError(domain: "Torrent", code: 1, userInfo: [NSLocalizedDescriptionKey:"Could not start torrent networking."]) }
                    do { try add(engine) } catch { engine.close(); throw error }
                    return engine
                }.value
                guard let self, self.active, self.generation == token, !Task.isCancelled else { Task.detached { engine.close() }; return }
                self.engine = engine
            } catch { if let self, self.generation == token, !Task.isCancelled { self.failSource("Torrent networking failed: " + error.localizedDescription) } }
        }
    }
    func selectFile(_ file: TorrentFile) {
        guard let engine else { return }
        let available = (try? FileManager.default.attributesOfFileSystem(forPath: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].path)[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        guard available == 0 || file.length < available - 256 * 1024 * 1024 else { failSource("Not enough free storage for this video. Trying another source."); return }
        do {
            var selectionError: NSError?
            let raw = engine.selectFile(file.index, error: &selectionError)
            if let selectionError { throw selectionError }
            guard let url = URL(string: raw) else { throw URLError(.badURL) }
            selectedVideo = file; choices = []; awaitingMetadata = false; status = "Buffering \(URL(fileURLWithPath: file.name).lastPathComponent)…"; startVideo(url)
        } catch { failSource("Could not select this video file.") }
    }
    private func startVideo(_ url: URL) {
        awaitingMetadata = false; openingAt = Date(); advancedAt = Date()
        guard surfaceAttached else { pendingVideo = url; playerStarting = true; return }
        pendingVideo = nil
        guard let media = VLCMedia(url: url) else { failSource("Could not open this video."); return }
        media.addOption(":network-caching=1500")
        let fileExtension = selectedVideo.map { URL(fileURLWithPath: $0.name).pathExtension.lowercased() } ?? url.pathExtension.lowercased()
        var softwareDecode = ["mkv", "avi", "webm"].contains(fileExtension)
#if targetEnvironment(simulator)
        softwareDecode = true
#endif
        if softwareDecode {
            // The MPEG-4-in-MKV regression fixture exposes a VideoToolbox
            // decoder/pacer hang, including on iPad. Preserve the native PiP
            // renderer but use libavcodec for these broad-codec containers.
            media.addOption(":codec=avcodec")
            media.addOption(":avcodec-hw=none")
        }
        playerStarting = true
        let token = generation, nativePlayer = player, output = surface
        backend.commands.async { [weak self] in
            nativePlayer.drawable = output; nativePlayer.media = media; nativePlayer.play()
            DispatchQueue.main.async {
                guard let self, self.active, self.generation == token else { return }
                self.playerStarting = false
            }
        }
    }
    private func update() {
        guard active else { return }
        if countdown != nil, let deadline = autoplayDeadline {
            let remaining = max(0, Int(ceil(deadline.timeIntervalSinceNow)))
            if remaining == 0 { playNext() } else { countdown = remaining }
            return
        }
        if nextResolving || error != nil { return }
        if let engine {
            snapshot = try? JSONDecoder().decode(TorrentSnapshot.self, from: Data(engine.snapshot().utf8))
            if savingOffline, let snapshot, snapshot.total > 0 {
                offlineStatus = "Saving offline · \(Int(min(1, Double(snapshot.completed) / Double(snapshot.total)) * 100))%"
                if snapshot.completed == snapshot.total { finishOfflineSave(engine) }
            }
        }
        if awaitingMetadata {
            if let data = snapshot, data.metadata {
                let videos = data.files.filter(\.isVideo)
                guard !videos.isEmpty else { failSource("This torrent contains no video files."); return }
                if let source = currentSource, let selected = TorrentInput.preferredFile(data.files, source: source) { selectFile(selected) }
                else if currentSource?.fileIdx != nil { failSource("The provider selected an invalid video file.") }
                else { choices = videos; loading = false; status = "Choose the video to play" }
            } else {
                status = "Finding metadata · \(snapshot?.peers ?? 0) peers"
                if Date().timeIntervalSince(openingAt) > 60 { failSource("No metadata arrived from this source.") }
            }
            return
        }
        if !choices.isEmpty || playerStarting { return } // Deliberate selection/serialized setup never times out.
        let seconds = max(0, Double(player.time.intValue) / 1000)
        let total = max(0, Double(player.media?.length.intValue ?? 0) / 1000)
        if total > 0 { duration = total }
        let nativeState = VLCMediaPlayerStateToString(player.state).lowercased()
        paused = nativeState.contains("paused") || paused
        pipController?.invalidatePlaybackState()
        if nativeState.contains("error") { failSource("This video could not be decoded."); return }
        let stoppedAtEnd = nativeState.contains("stopped") && !paused && duration > 0 && position >= max(0.5, duration - 1.5)
        if !paused && (nativeState.contains("ended") || stoppedAtEnd) && !ended {
            ended = true; loading = false; library.record(episodeID, time: 0)
            if nextEpisode != nil { countdown = 10; autoplayDeadline = Date().addingTimeInterval(10) }
            return
        }
        guard !ended else { return }
        // VLCKit 4 retains the previous clock during asynchronous stop/open.
        // Only the new input's playing/paused state may advance progress.
        if !nativeState.contains("playing") && !nativeState.contains("paused") {
            loading = true
            if Date().timeIntervalSince(advancedAt) > 35 { failSource("This source did not start playback.") }
            return
        }

        if player.isSeekable && !appliedResume {
            appliedResume = true
            if resumeAt > 0 && (duration == 0 || resumeAt < duration - 3) { player.time = VLCTime(int: Int32(min(resumeAt * 1000, Double(Int32.max)))); seekingUntil = Date().addingTimeInterval(5) }
        }
        if seconds > 0 && abs(seconds - lastTime) > 0.1 {
            position = seconds; lastTime = seconds; advancedAt = Date()
            library.record(episodeID, time: seconds)
        }
        loading = !paused && (seconds == 0 || (!player.isPlaying && nativeState.contains("opening")) || Date().timeIntervalSince(advancedAt) > 1.5)
        if paused || nativeState.contains("paused") { advancedAt = Date(); loading = false; return }
        if Date() > seekingUntil && Date().timeIntervalSince(advancedAt) > 35 { failSource("This source stalled.") }
        status = loading ? "Buffering video…" : "Playing"
        audioTracks = zip(player.audioTrackIndexes as? [NSNumber] ?? [], player.audioTrackNames as? [String] ?? []).map { Track(id: $0.0.int32Value, name: $0.1) }
        subtitleTracks = zip(player.videoSubTitlesIndexes as? [NSNumber] ?? [], player.videoSubTitlesNames as? [String] ?? []).map { Track(id: $0.0.int32Value, name: $0.1) }
    }
    func togglePause() { paused.toggle(); advancedAt = Date(); if paused { player.pause() } else { player.play() } }
    func seek(_ seconds: Double) {
        guard player.isSeekable else { return }
        advancedAt = Date(); seekingUntil = Date().addingTimeInterval(8)
        player.time = VLCTime(int: Int32(min(max(0, seconds) * 1000, Double(Int32.max))))
    }
    func failSource(_ message: String) {
        resumeAt = position > 0 ? position : resumeAt
        if sourceIndex + 1 < streams.count { sourceIndex += 1; beginSource() }
        else { cleanupSource(); loading = false; error = message + " No working source remains." }
    }
    func retry() { sourceIndex = 0; beginSource() }
    func cancelNext() { countdown = nil; autoplayDeadline = nil; ended = true; paused = true; player.pause() }
    func playNext() {
        guard let next = nextEpisode, let resolve = request.resolveNext, !nextResolving else { return }
        countdown = nil; autoplayDeadline = nil; cleanupSource(); nextResolving = true; loading = true; status = "Finding next episode sources…"
        let token = generation
        preparation = Task { [weak self] in
            do {
                let candidates = try await resolve(next)
                guard let self, self.active, self.generation == token, !Task.isCancelled else { return }
                self.episodeID = next.id; self.streams = Array(TorrentInput.ranked(candidates).prefix(8)); self.sourceIndex = 0; self.position = 0; self.duration = 0; self.resumeAt = self.library.progress[next.id] ?? 0
                self.nextResolving = false; self.beginSource()
            } catch { guard let self, self.active, self.generation == token, !Task.isCancelled else { return }; self.nextResolving = false; self.loading = false; self.error = "Could not resolve the next episode. Return to details and try again." }
        }
    }
    private func cleanupSource() {
        pipController?.stopPictureInPicture(); pipController = nil; pictureInPictureReady = false; pictureInPictureActive = false
        generation = UUID(); preparation?.cancel(); preparation = nil
        let nativePlayer = player
        let oldSurface = nativePlayer.drawable as AnyObject?
        pendingVideo = nil
        playerStarting = true
        backend.commands.async {
            let stoppedOutput = nativePlayer.drawable as AnyObject?
            nativePlayer.stop()
            // VLC 4 stop is asynchronous. Keep the old drawable alive until the
            // renderer finishes and its queued main-thread PiP callbacks drain.
            let deadline = Date().addingTimeInterval(5)
            while ![VLCMediaPlayerState.stopped, .error, .nothingSpecial].contains(nativePlayer.state) && Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
            nativePlayer.media = nil
            // Keep all output assignment on this serial queue. A delayed main
            // callback must never detach the next session's renderer.
            nativePlayer.drawable = nil
            DispatchQueue.main.async { withExtendedLifetime(oldSurface) { }; withExtendedLifetime(stoppedOutput) { } }
        }
        snapshot = nil; choices = []; awaitingMetadata = false; nextResolving = false
        selectedVideo = nil; savingOffline = false; savedOffline = false; exportingOffline = false; offlineStatus = nil
        if let old = engine { engine = nil; Task.detached { old.close() } }
    }
    func saveOffline() {
        guard !savingOffline, !savedOffline, let engine, selectedVideo != nil, downloads != nil else { return }
        let available = (try? FileManager.default.attributesOfFileSystem(forPath: downloads!.directory.path)[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        if let file = selectedVideo, available > 0 && available < file.length * 2 + 256 * 1024 * 1024 {
            offlineStatus = "Offline save needs space for both the torrent buffer and saved video."; return
        }
        do { try engine.downloadSelected(); savingOffline = true; offlineStatus = "Downloading for offline · keep the app open" }
        catch { offlineStatus = "Could not start offline save: " + error.localizedDescription }
    }
    private func finishOfflineSave(_ engine: TorrentbridgeEngine) {
        guard !exportingOffline, let file = selectedVideo, let downloads else { return }
        exportingOffline = true
        let token = generation, id = UUID()
        let name = id.uuidString + "." + URL(fileURLWithPath: file.name).pathExtension
        let destination = downloads.directory.appendingPathComponent(name)
        let savedTitle = request.title + (request.episodes.first(where: { $0.id == episodeID }).map { " · S\($0.season ?? 1) E\($0.episode ?? 1)" } ?? "")
        Task { [weak self] in
            do {
                try await Task.detached(priority: .utility) { try engine.exportSelected(destination.path) }.value
                try downloads.register(id: id, title: savedTitle, filename: name)
                guard let self, self.generation == token else { return }
                self.savingOffline = false; self.savedOffline = true; self.offlineStatus = "Saved in Downloads"
            } catch {
                guard let self, self.generation == token else { return }
                self.savingOffline = false; self.exportingOffline = false; self.offlineStatus = "Offline save failed: " + error.localizedDescription
            }
        }
    }
    var canSaveOffline: Bool { engine != nil && selectedVideo != nil && !savedOffline && !savingOffline }
    var hasPresentedVideoFrame: Bool {
        guard surface.view.window != nil else { return false }
        func ready(_ layer: CALayer) -> Bool {
            if #available(iOS 17.4, *), let video = layer as? AVSampleBufferDisplayLayer, video.isReadyForDisplay { return true }
            return (layer.sublayers ?? []).contains(where: ready)
        }
        if #available(iOS 17.4, *) { return ready(surface.view.layer) }
        return player.hasVideoOut
    }
    func attachSurface() {
        surfaceAttached = true
        if let url = pendingVideo { startVideo(url) }
    }
    func attachPictureInPicture(_ controller: any VLCPictureInPictureWindowControlling) {
        pipController = controller
        pictureInPictureReady = true
        controller.stateChangeEventHandler = { [weak self] started in
            DispatchQueue.main.async {
                guard let self, self.active else { return }
                self.pictureInPictureActive = started
                if !started && UIApplication.shared.applicationState == .background { self.pause() }
            }
        }
    }
    func startPictureInPicture() { guard !paused && !loading else { return }; pipController?.startPictureInPicture() }
    func play() { paused = false; advancedAt = Date(); player.play(); pipController?.invalidatePlaybackState() }
    func pause() { paused = true; advancedAt = Date(); player.pause(); pipController?.invalidatePlaybackState() }
    func seek(by offset: Int64, completion: @escaping () -> Void) { player.jump(withOffset: Int32(clamping: offset), completion: completion); advancedAt = Date() }
    func mediaLength() -> Int64 { Int64(player.media?.length.value?.int64Value ?? 0) }
    func mediaTime() -> Int64 { player.time.value?.int64Value ?? 0 }
    func isMediaSeekable() -> Bool { player.isSeekable }
    func isMediaPlaying() -> Bool { player.isPlaying && !paused }
    func suspend() {
        guard active else { return }
        // The sample-buffer renderer handles automatic PiP when moving home.
        // Keep both decoding and the in-process torrent server alive for PiP.
        advancedAt = Date(); seekingUntil = Date().addingTimeInterval(15)
    }
    func resumeFromBackground() {
        guard active else { return }
        advancedAt = Date(); seekingUntil = Date().addingTimeInterval(15)
    }
    func stop() {
        guard active else { return }
        active = false; timer?.invalidate(); timer = nil
        if !ended && position > 0 { library.record(episodeID, time: position) }
        cleanupSource()
    }
}
// A real drawable protocol implementation lets VLC use its sample-buffer PiP
// renderer. No view snapshots or screen capture are used.
@MainActor final class PiPDrawable: NSObject, VLCDrawable, VLCPictureInPictureDrawable {
    weak var session: TorrentPlaybackSession?
    let view = UIView()
    init(session: TorrentPlaybackSession) { self.session = session; super.init(); view.backgroundColor = .black }
    func addSubview(_ view: UIView?) { if let view { self.view.addSubview(view) } }
    func bounds() -> CGRect { view.bounds }
    func mediaController() -> (any VLCPictureInPictureMediaControlling)? { session }
    func pictureInPictureReady() -> (((any VLCPictureInPictureWindowControlling)?) -> Void)? {
        { [weak self] controller in
            guard let controller else { return }
            DispatchQueue.main.async { self?.session?.attachPictureInPicture(controller) }
        }
    }
    @objc func canStartPictureInPictureAutomaticallyFromInline() -> Bool { true }
}
@MainActor final class VideoSurfaceContainer: UIView {
    let output: UIView
    init(output: UIView) { self.output = output; super.init(frame: .zero); backgroundColor = .black; addSubview(output) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() { super.layoutSubviews(); if output.superview === self { output.frame = bounds } }
}
struct VLCSurface: UIViewRepresentable {
    let session: TorrentPlaybackSession
    func makeUIView(context: Context) -> VideoSurfaceContainer {
        let container = VideoSurfaceContainer(output: session.surface.view)
        session.attachSurface()
        return container
    }
    func updateUIView(_ uiView: VideoSurfaceContainer, context: Context) { }
    static func dismantleUIView(_ uiView: VideoSurfaceContainer, coordinator: ()) {
        if uiView.output.superview === uiView { uiView.output.removeFromSuperview() }
    }
}
@MainActor final class PlaybackCoordinator: ObservableObject {
    static let shared = PlaybackCoordinator()
    @Published private(set) var session: TorrentPlaybackSession?
    @Published private(set) var request: TorrentPlaybackRequest?
    @Published var minimized = false
    @Published var restoredRequest: TorrentPlaybackRequest?
    func acquire(_ request: TorrentPlaybackRequest, library: Library, downloads: Downloads) -> TorrentPlaybackSession {
        if self.request?.id == request.id, let session { return session }
        close()
        let session = TorrentPlaybackSession(request: request, library: library, downloads: downloads)
        self.request = request; self.session = session; return session
    }
    func minimize() { minimized = true }
    func restore() { minimized = false; restoredRequest = request }
    func close() { session?.stop(); session = nil; request = nil; minimized = false; restoredRequest = nil }
}
struct MiniPlayer: View {
    @ObservedObject var coordinator = PlaybackCoordinator.shared
    @ObservedObject var session: TorrentPlaybackSession
    var body: some View {
        VStack(spacing: 8) {
            VLCSurface(session: session).frame(width: 260, height: 146).clipShape(RoundedRectangle(cornerRadius: 14))
                .onTapGesture { coordinator.restore() }
            HStack {
                Button { coordinator.restore() } label: { Text(coordinator.request?.title ?? "Now playing").lineLimit(1) }.accessibilityLabel("Restore player")
                Button { session.togglePause() } label: { Image(systemName: session.paused ? "play.fill" : "pause.fill") }.accessibilityLabel(session.paused ? "Resume" : "Pause")
                Button { coordinator.close() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close video")
            }.frame(width: 260)
        }.padding(12).modifier(PlayerGlass()).padding(16)
    }
}
struct TorrentPlayerScreen: View {
    let request: TorrentPlaybackRequest
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var downloads: Downloads
    var body: some View { TorrentPlayerContent(request: request, library: library, downloads: downloads) { dismiss() } }
}
struct TorrentPlayerContent: View {
    @StateObject private var session: TorrentPlaybackSession
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    let close: () -> Void
    let request: TorrentPlaybackRequest
    init(request: TorrentPlaybackRequest, library: Library, downloads: Downloads, close: @escaping () -> Void) {
        self.request = request; self.close = close; _session = StateObject(wrappedValue: PlaybackCoordinator.shared.acquire(request, library: library, downloads: downloads))
    }
    private func showControls() {
        controlsVisible = true; hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled && !session.paused && !session.loading { withAnimation { controlsVisible = false } }
        }
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCSurface(session: session).ignoresSafeArea()
            Color.clear.contentShape(Rectangle()).onTapGesture {
                withAnimation { controlsVisible.toggle() }
                if controlsVisible { showControls() }
            }
            if session.loading {
                VStack(spacing: 12) {
                    ProgressView(); Text(session.status)
                    if let snapshot = session.snapshot { Text("\(snapshot.peers) peers · \(ByteCountFormatter.string(fromByteCount: snapshot.completed, countStyle: .file)) buffered").font(.caption) }
                }.padding(24).modifier(PlayerGlass()).allowsHitTesting(false)
            }
            if !session.choices.isEmpty {
                ScrollView { VStack(alignment: .leading, spacing: 14) {
                    Text("Choose video").font(.title2.bold())
                    ForEach(session.choices) { file in Button { session.selectFile(file) } label: {
                        VStack(alignment: .leading) { Text(URL(fileURLWithPath: file.name).lastPathComponent); Text(ByteCountFormatter.string(fromByteCount: file.length, countStyle: .file)).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading).padding()
                    }.buttonStyle(.bordered) }
                }.padding() }.frame(maxWidth: 700).modifier(PlayerGlass()).padding(70)
            }
            if let error = session.error {
                VStack(spacing: 18) { Image(systemName: "exclamationmark.triangle").font(.largeTitle); Text(error).multilineTextAlignment(.center); Button("Try sources again") { session.retry() } }.padding(28).frame(maxWidth: 600).modifier(PlayerGlass()).padding(70)
            }
            if controlsVisible || session.paused || session.error != nil || session.countdown != nil || !session.choices.isEmpty {
                VStack {
                    HStack(spacing: 20) {
                        Button { PlaybackCoordinator.shared.minimize(); close() } label: { Image(systemName: "chevron.down").font(.title2).frame(width: 44, height: 44) }.accessibilityLabel("Minimise video and browse")
                        Text(request.title).font(.headline).lineLimit(1); Spacer()
                        Button { session.startPictureInPicture() } label: { Image(systemName: "pip.enter").frame(width: 44, height: 44) }.accessibilityLabel("Picture in Picture").disabled(!session.pictureInPictureReady || session.loading || session.paused)
                        if session.canSaveOffline { Button { session.saveOffline(); showControls() } label: { Label("Save Offline", systemImage: "arrow.down.circle") } }
                        Button { PlaybackCoordinator.shared.close(); close() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }.accessibilityLabel("Close video")
                    }.padding(12).modifier(PlayerGlass())
                    Spacer()
                    if let count = session.countdown { HStack { Text("Next episode in \(count) seconds"); Button("Play now") { session.playNext() }; Button("Cancel autoplay") { session.cancelNext() } }.padding().modifier(PlayerGlass()) }
                    VStack(spacing: 16) {
                        HStack(spacing: 36) {
                            Spacer()
                            Button { session.seek(max(0, session.position - 10)); showControls() } label: { Image(systemName: "gobackward.10") }.accessibilityLabel("Back ten seconds")
                            Button { session.togglePause(); showControls() } label: { Image(systemName: session.paused ? "play.fill" : "pause.fill").font(.largeTitle) }.accessibilityLabel(session.paused ? "Resume" : "Pause")
                            Button { session.seek(session.position + 10); showControls() } label: { Image(systemName: "goforward.10") }.accessibilityLabel("Forward ten seconds")
                            Spacer()
                        }.font(.title2).buttonStyle(.plain)
                        if session.duration > 0 { Slider(value: Binding(get: { min(session.position, session.duration) }, set: { session.seek($0); showControls() }), in: 0...max(session.duration, 1)).accessibilityLabel("Seek video") }
                        HStack {
                            Text("\(PlaybackClock.string(session.position)) / \(PlaybackClock.string(session.duration))").monospacedDigit()
                            Spacer()
                            Menu { ForEach(session.audioTracks) { track in Button(track.name) { session.player.currentAudioTrackIndex = track.id } } } label: { Image(systemName: "speaker.wave.2") }.accessibilityLabel("Audio tracks").disabled(session.audioTracks.isEmpty)
                            Menu { Button("Off") { session.player.currentVideoSubTitleIndex = -1 }; ForEach(session.subtitleTracks) { track in Button(track.name) { session.player.currentVideoSubTitleIndex = track.id } } } label: { Image(systemName: "captions.bubble") }.accessibilityLabel("Subtitles")
                        }.font(.subheadline)
                        if let status = session.offlineStatus { Text(status).font(.caption).foregroundStyle(lime) }
                        if let snapshot = session.snapshot {
                            Text("\(snapshot.peers) connected peers · \(ByteCountFormatter.string(fromByteCount: snapshot.peerBytes, countStyle: .file)) received from peers · \(ByteCountFormatter.string(fromByteCount: snapshot.completed, countStyle: .file)) verified")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }.padding(24).modifier(PlayerGlass())
                }.padding(20).transition(.opacity)
            }
        }.tint(lime).statusBarHidden().persistentSystemOverlays(.hidden)
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true; showControls() }
            .onDisappear { hideTask?.cancel(); UIApplication.shared.isIdleTimerDisabled = false }
            .onChange(of: session.loading) { _, loading in if !loading { showControls() } }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { session.suspend() }
                if phase == .active { session.resumeFromBackground() }
            }
    }
}

struct TorrentLabView: View {
    @State private var playback: TorrentPlaybackRequest?
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Torrent Playback Lab").font(.largeTitle.bold())
            Text("Big Buck Bunny").font(.title2.bold())
            Text("Blender’s open movie, distributed as a public torrent. This exercises on-device torrent fetching and native video decoding. First playback depends on available peers or the torrent’s web seeds.").foregroundStyle(.secondary)
            Text("No PC or paid service is used. Use Save Offline to download the complete video into Downloads. Unsaved playback data is removed when playback closes.").font(.footnote).foregroundStyle(.secondary)
            Button { playback = TorrentPlaybackRequest(title: "Big Buck Bunny · Torrent Lab", streams: [Stream(name: "Public open movie torrent", url: "https://webtorrent.io/torrents/big-buck-bunny.torrent")], episodeID: "torrent-lab-bbb") } label: { Label("Play torrent", systemImage: "play.fill") }.buttonStyle(.borderedProminent).foregroundStyle(.black)
        }.padding(24).fullScreenCover(item: $playback) { TorrentPlayerScreen(request: $0) }
    }
}

// Only this app-owned cache tree is removed; the offline library is separate.
enum TorrentCache {
    static func cleanAbandonedSessions() {
        let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("TorrentPlayback", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
    }
}

// Menu indices are presentation-only; selection is applied to the current native
// track object rather than interpreting VLC 4's string track IDs as integers.
extension VLCMediaPlayer {
    var audioTrackIndexes: [NSNumber]? { audioTracks.indices.map { NSNumber(value: $0) } }
    var audioTrackNames: [String]? { audioTracks.map(\.trackName) }
    var videoSubTitlesIndexes: [NSNumber]? { textTracks.indices.map { NSNumber(value: $0) } }
    var videoSubTitlesNames: [String]? { textTracks.map(\.trackName) }
    var currentAudioTrackIndex: Int32 {
        get { audioTracks.firstIndex(where: \.isSelected).map(Int32.init) ?? -1 }
        set { if audioTracks.indices.contains(Int(newValue)) { audioTracks[Int(newValue)].isSelectedExclusively = true } }
    }
    var currentVideoSubTitleIndex: Int32 {
        get { textTracks.firstIndex(where: \.isSelected).map(Int32.init) ?? -1 }
        set { if textTracks.indices.contains(Int(newValue)) { selectTextTracks([textTracks[Int(newValue)]]) } else { deselectAllTextTracks() } }
    }
}
