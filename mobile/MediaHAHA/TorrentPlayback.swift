import SwiftUI
import AVFoundation
import MobileVLCKit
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
        magnet(stream) != nil || ProviderAPI.playableURL(stream) != nil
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

@MainActor private enum SharedVLCBackend {
    // Keep one native decoder alive for the process. VLC's worker teardown can
    // synchronously require the UI queue; repeated final releases are unsafe.
    static let player = VLCMediaPlayer()
    static let commands = DispatchQueue(label: "MediaHAHA.VLC.commands", qos: .userInitiated)
}
@MainActor final class TorrentPlaybackSession: NSObject, ObservableObject {
    let player = SharedVLCBackend.player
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
    init(request: TorrentPlaybackRequest, library: Library, verificationFile: URL? = nil) {
        self.request = request; self.library = library; streams = Array(TorrentInput.ranked(request.streams).prefix(8)); episodeID = request.episodeID
        super.init()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        resumeAt = library.progress[episodeID] ?? 0
        if let verificationFile { prepareEngine { engine in try engine.startVerificationPeer(verificationFile.path) } }
        else { beginSource() }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in Task { @MainActor in self?.update() } }
    }
    private func beginSource() {
        cleanupSource()
        guard active else { return }
        guard let source = currentSource else { loading = false; error = "No playable source remains. Try another source or episode."; return }
        sourceNumber = sourceIndex + 1; status = "Connecting to source \(sourceNumber)…"; loading = true; error = nil; paused = false; ended = false
        openingAt = Date(); advancedAt = Date(); appliedResume = false; lastTime = -1; duration = 0; position = 0
        if let magnet = TorrentInput.magnet(source) {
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
            choices = []; awaitingMetadata = false; status = "Buffering \(URL(fileURLWithPath: file.name).lastPathComponent)…"; startVideo(url)
        } catch { failSource("Could not select this video file.") }
    }
    private func startVideo(_ url: URL) {
        awaitingMetadata = false; openingAt = Date(); advancedAt = Date()
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=1500")
        playerStarting = true
        let token = generation, nativePlayer = player
        SharedVLCBackend.commands.async { [weak self] in
            nativePlayer.media = media; nativePlayer.play()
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
        if let engine { snapshot = try? JSONDecoder().decode(TorrentSnapshot.self, from: Data(engine.snapshot().utf8)) }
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
        if nativeState.contains("error") { failSource("This video could not be decoded."); return }
        let stoppedAtEnd = nativeState.contains("stopped") && !paused && duration > 0 && position >= max(0.5, duration - 1.5)
        if !paused && (nativeState.contains("ended") || stoppedAtEnd) && !ended {
            ended = true; loading = false; library.record(episodeID, time: 0)
            if nextEpisode != nil { countdown = 10; autoplayDeadline = Date().addingTimeInterval(10) }
            return
        }
        guard !ended else { return }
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
        generation = UUID(); preparation?.cancel(); preparation = nil
        let nativePlayer = player
        let oldSurface = nativePlayer.drawable as AnyObject?
        let detach = !active
        playerStarting = true
        SharedVLCBackend.commands.async {
            nativePlayer.stop(); nativePlayer.media = nil
            if detach {
                DispatchQueue.main.async {
                    if nativePlayer.drawable as AnyObject? === oldSurface { nativePlayer.drawable = nil }
                }
            }
        }
        snapshot = nil; choices = []; awaitingMetadata = false; nextResolving = false
        if let old = engine { engine = nil; Task.detached { old.close() } }
    }
    func suspend() {
        guard active else { return }
        if !ended && position > 0 { library.record(episodeID, time: position); resumeAt = position }
        countdown = nil; cleanupSource(); loading = false; paused = true
        error = "Playback stopped while MediaHAHA was in the background. Tap Try sources again to resume."
    }
    func stop() {
        guard active else { return }
        active = false; timer?.invalidate(); timer = nil
        if !ended && position > 0 { library.record(episodeID, time: position) }
        cleanupSource()
    }
}
struct VLCSurface: UIViewRepresentable {
    let player: VLCMediaPlayer
    func makeUIView(context: Context) -> UIView { let view = UIView(); view.backgroundColor = .black; player.drawable = view; return view }
    func updateUIView(_ uiView: UIView, context: Context) { if player.drawable as? UIView !== uiView { player.drawable = uiView } }
    static func dismantleUIView(_ uiView: UIView, coordinator: ()) { }
}
struct TorrentPlayerScreen: View {
    let request: TorrentPlaybackRequest
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    var body: some View { TorrentPlayerContent(request: request, library: library) { dismiss() } }
}
struct TorrentPlayerContent: View {
    @StateObject private var session: TorrentPlaybackSession
    @State private var fullscreen = false
    @Environment(\.scenePhase) private var scenePhase
    let close: () -> Void
    let request: TorrentPlaybackRequest
    init(request: TorrentPlaybackRequest, library: Library, close: @escaping () -> Void) {
        self.request = request; self.close = close; _session = StateObject(wrappedValue: TorrentPlaybackSession(request: request, library: library))
    }
    var body: some View {
        VStack(spacing: fullscreen ? 0 : 14) {
            HStack {
                Button { session.stop(); close() } label: { Label("Back to browsing", systemImage: "chevron.left") }
                Spacer()
                if !fullscreen { Text(request.title).font(.headline).lineLimit(1) }
                Spacer()
                Button { fullscreen.toggle() } label: { Image(systemName: fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }.accessibilityLabel(fullscreen ? "Exit fullscreen" : "Fullscreen")
            }.padding().background(.black.opacity(0.8))
            ZStack {
                VLCSurface(player: session.player)
                if session.loading { VStack(spacing: 12) { ProgressView(); Text(session.status); if let snapshot = session.snapshot { Text("\(snapshot.peers) peers · \(ByteCountFormatter.string(fromByteCount: snapshot.completed, countStyle: .file)) buffered").font(.caption) } }.padding(24).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)).allowsHitTesting(false) }
                if !session.choices.isEmpty {
                    ScrollView { VStack(alignment: .leading, spacing: 14) { Text("Choose video").font(.title2.bold()); ForEach(session.choices) { file in Button { session.selectFile(file) } label: { VStack(alignment: .leading) { Text(URL(fileURLWithPath: file.name).lastPathComponent); Text(ByteCountFormatter.string(fromByteCount: file.length, countStyle: .file)).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading).padding() }.buttonStyle(.bordered) } }.padding() }.frame(maxWidth: 700).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)).padding()
                }
                if let error = session.error { VStack(spacing: 18) { Image(systemName: "exclamationmark.triangle").font(.largeTitle); Text(error).multilineTextAlignment(.center); Button("Try sources again") { session.retry() } }.padding(28).frame(maxWidth: 600).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)) }
            }
            if !fullscreen {
                VStack(spacing: 14) {
                    if session.duration > 0 { Slider(value: Binding(get: { session.position }, set: { session.seek($0) }), in: 0...max(session.duration, 1)).accessibilityLabel("Seek video") }
                    HStack {
                        Text("\(Int(session.position)) / \(Int(session.duration)) seconds").monospacedDigit().font(.caption)
                        Spacer(); Text("Source \(session.sourceNumber)").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 28) {
                        Button { session.seek(max(0, session.position - 10)) } label: { Image(systemName: "gobackward.10") }.accessibilityLabel("Back ten seconds")
                        Button { session.togglePause() } label: { Image(systemName: session.paused ? "play.fill" : "pause.fill").font(.title2) }.accessibilityLabel(session.paused ? "Resume" : "Pause")
                        Button { session.seek(session.position + 10) } label: { Image(systemName: "goforward.10") }.accessibilityLabel("Forward ten seconds")
                        Spacer()
                        Menu { ForEach(session.audioTracks) { track in Button(track.name) { session.player.currentAudioTrackIndex = track.id } } } label: { Label("Audio", systemImage: "speaker.wave.2") }.disabled(session.audioTracks.isEmpty)
                        Menu { Button("Off") { session.player.currentVideoSubTitleIndex = -1 }; ForEach(session.subtitleTracks) { track in Button(track.name) { session.player.currentVideoSubTitleIndex = track.id } } } label: { Label("Subtitles", systemImage: "captions.bubble") }
                    }.buttonStyle(.bordered)
                }.padding(.horizontal, 24).padding(.bottom)
            } else { Button(session.paused ? "Resume" : "Pause") { session.togglePause() }.padding(10) }
            if let count = session.countdown { HStack { Text("Next episode in \(count) seconds"); Button("Play now") { session.playNext() }; Button("Cancel autoplay") { session.cancelNext() } }.padding().background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 16)) }
        }.background(.black).tint(lime).onDisappear { session.stop() }.onChange(of: scenePhase) { _, phase in if phase == .background { session.suspend() } }
    }
}
struct TorrentLabView: View {
    @State private var playback: TorrentPlaybackRequest?
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Torrent Playback Lab").font(.largeTitle.bold())
            Text("Big Buck Bunny").font(.title2.bold())
            Text("Blender’s open movie, distributed as a public torrent. This exercises on-device torrent fetching and native video decoding. First playback depends on available peers or the torrent’s web seeds.").foregroundStyle(.secondary)
            Text("No PC or paid service is used. Torrent data stays in a temporary cache and is removed when playback closes.").font(.footnote).foregroundStyle(.secondary)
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
