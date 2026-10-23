import SwiftUI
import AVKit

enum PlaybackClock {
    static func string(_ seconds: Double) -> String {
        let value = seconds.isFinite ? Int(max(0, min(seconds, 359999))) : 0
        let hours = value / 3600, minutes = value / 60 % 60, remainder = value % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, remainder) : String(format: "%d:%02d", minutes, remainder)
    }
}
struct PlayerGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24)) }
        else { content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24)) }
    }
}

struct PlaybackRequest: Identifiable {
    let id = UUID()
    let title: String
    let episodes: [Episode]
    var episodeID: String
    var sources: [URL] = [URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_ts/master.m3u8")!]
}
@MainActor final class PlaybackSession: ObservableObject {
    let player = AVPlayer()
    @Published var loading = true
    @Published var error: String?
    @Published var countdown: Int?
    @Published var episodeID: String
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var paused = false
    private var request: PlaybackRequest
    private var sourceIndex = 0
    private var lastTime = 0.0
    private var waitingSince = Date()
    private var tick: Timer?
    private var ended: NSObjectProtocol?
    private var active = true
    private let library: Library
    init(request: PlaybackRequest, library: Library) {
        self.request = request; self.library = library; episodeID = request.episodeID
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        ended = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            Task { @MainActor in
                guard let self, let item = note.object as? AVPlayerItem, item === self.player.currentItem else { return }
                self.library.record(self.episodeID, time: 0)
                if self.nextEpisode != nil { self.countdown = 10 }
            }
        }
        start(resume: library.progress[episodeID] ?? 0)
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.update() } }
    }
    var nextEpisode: Episode? {
        guard let index = request.episodes.firstIndex(where: { $0.id == episodeID }), request.episodes.indices.contains(index + 1) else { return nil }
        return request.episodes[index + 1]
    }
    private func start(resume: Double) {
        loading = true; error = nil; paused = false; waitingSince = Date(); lastTime = -1
        let item = AVPlayerItem(url: request.sources[sourceIndex]); player.replaceCurrentItem(with: item)
        if resume > 0 { player.seek(to: CMTime(seconds: resume, preferredTimescale: 600)) }
        player.play()
    }
    private func update() {
        guard active else { return }
        if let count = countdown { if count <= 1 { playNext() } else { countdown = count - 1 }; return }
        let time = player.currentTime().seconds
        if time.isFinite { position = time }
        let total = player.currentItem?.duration.seconds ?? 0
        if total.isFinite { duration = total }
        let userPaused = player.timeControlStatus == .paused && player.currentItem?.status == .readyToPlay
        paused = userPaused
        loading = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if time.isFinite && abs(time - lastTime) > 0.1 {
            waitingSince = Date(); lastTime = time
            library.record(episodeID, time: time)
        }
        if userPaused { waitingSince = Date(); loading = false; return }
        if player.currentItem?.status == .failed { fallback("This source could not be played."); return }
        if Date().timeIntervalSince(waitingSince) > 25 { fallback("The source stopped responding.") }
    }
    private func fallback(_ reason: String) {
        guard error == nil else { return }
        if sourceIndex + 1 < request.sources.count { sourceIndex += 1; start(resume: position) }
        else { player.pause(); loading = false; error = reason + " All sources have been tried." }
    }
    func retry() { sourceIndex = 0; start(resume: position) }
    func togglePause() { if player.timeControlStatus == .paused { waitingSince = Date(); player.play() } else { player.pause() } }
    func seek(_ seconds: Double) { waitingSince = Date(); player.seek(to: CMTime(seconds: max(0, min(seconds, duration)), preferredTimescale: 600)) }
    func cancelNext() { countdown = nil; player.pause(); waitingSince = .distantFuture }
    func playNext() {
        guard let next = nextEpisode else { countdown = nil; return }
        countdown = nil; episodeID = next.id; sourceIndex = 0; position = 0; start(resume: library.progress[next.id] ?? 0)
    }
    func stop() {
        active = false; tick?.invalidate(); tick = nil
        if let ended { NotificationCenter.default.removeObserver(ended) }; ended = nil
        if countdown == nil { library.record(episodeID, time: position) }
        player.pause(); player.replaceCurrentItem(with: nil)
    }
}
struct NativePlayer: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController(); controller.player = player; controller.showsPlaybackControls = true; controller.allowsPictureInPicturePlayback = true; controller.canStartPictureInPictureAutomaticallyFromInline = true
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) { }
}
struct PlayerScreen: View {
    let request: PlaybackRequest
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    var body: some View { PlayerContent(request: request, library: library, close: { dismiss() }) }
}
struct PlayerContent: View {
    @StateObject private var session: PlaybackSession
    let close: () -> Void
    let request: PlaybackRequest
    init(request: PlaybackRequest, library: Library, close: @escaping () -> Void) {
        self.request = request; self.close = close
        _session = StateObject(wrappedValue: PlaybackSession(request: request, library: library))
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack { Button { session.stop(); close() } label: { Label("Back to browsing", systemImage: "chevron.left") }; Spacer(); Text(request.title).lineLimit(1) }.padding()
            ZStack {
                NativePlayer(player: session.player)
                if session.loading { ProgressView("Loading video…").padding().background(.ultraThinMaterial, in: Capsule()).allowsHitTesting(false) }
            }
            if let error = session.error { Text(error).foregroundStyle(.orange); Button("Retry sources") { session.retry() } }
            HStack {
                Button("Back 10s") { session.seek(session.position - 10) }
                Button(session.paused ? "Resume" : "Pause") { session.togglePause() }.accessibilityIdentifier("playPause")
                Button("Forward 10s") { session.seek(session.position + 10) }
            }.buttonStyle(.bordered)
            Text("\(PlaybackClock.string(session.position)) / \(PlaybackClock.string(session.duration))").font(.caption.monospacedDigit()).accessibilityIdentifier("playbackTime")
            if let count = session.countdown {
                VStack { Text("Next episode in \(count) seconds").font(.headline); HStack { Button("Play now") { session.playNext() }; Button("Cancel autoplay") { session.cancelNext() } } }.padding().background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 16))
            }
        }.background(.black).onDisappear { session.stop() }
    }
}
