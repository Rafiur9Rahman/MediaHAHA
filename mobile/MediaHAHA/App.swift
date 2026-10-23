import SwiftUI

let lime = Color(red: 0.76, green: 0.96, blue: 0.25)
@main struct MediaHAHAApp: App {
    @StateObject private var library = Library()
    @StateObject private var downloads = Downloads()
    init() { TorrentCache.cleanAbandonedSessions() }
    var body: some Scene { WindowGroup { BrowseView().environmentObject(library).environmentObject(downloads).tint(lime).preferredColorScheme(.dark) } }
}
struct BrowseView: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var playbackCoordinator = PlaybackCoordinator.shared
    @State private var selectedSection: String? = "movie"
    var section: String { selectedSection ?? "movie" }
    @State private var search = ""
    @State private var titles: [Title] = []
    @State private var provider = Provider.choices[0]
    @State private var mode = "sub"
    @State private var loading = false
    @State private var error: String?
    var body: some View {
        NavigationSplitView {
            List(selection: $selectedSection) {
                Label("Movies", systemImage: "film").tag("movie")
                Label("TV Shows", systemImage: "tv").tag("series")
                Label("Anime", systemImage: "sparkles").tag("anime")
                Label("Watchlist", systemImage: "bookmark").tag("saved")
                Label("Downloads", systemImage: "arrow.down.circle").tag("downloads")
                Label("About", systemImage: "info.circle").tag("about")
                Label("Torrent Lab", systemImage: "network").tag("torrentlab")
                Label("Playback Lab", systemImage: "play.rectangle").tag("sample")
            }.scrollContentBackground(.hidden).background(.ultraThinMaterial).navigationTitle("MediaHAHA")
        } detail: {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if section == "downloads" { DownloadsView() } else if section == "torrentlab" { TorrentLabView() } else if section == "about" { AboutView() } else {
                        Text("YOUR NEXT GREAT WATCH").font(.caption.weight(.bold)).foregroundStyle(lime)
                        Text(heading).font(.largeTitle.bold())
                        if loading { ProgressView("Loading catalog…").frame(maxWidth: .infinity) }
                        if let error { ContentUnavailableView { Label("Catalog unavailable", systemImage: "wifi.exclamationmark") } description: { Text(error) } actions: { Button("Try again") { Task { await load() } } } }
                        if section == "anime" { Text("Availability checks the first episode for the selected source and Sub/Dub lane. Available releases use on-device torrent playback.").font(.footnote).foregroundStyle(.secondary) }
                        if !loading && error == nil && displayed.isEmpty { Text("No titles found.").foregroundStyle(.secondary) }
                        if search.isEmpty, let featured = displayed.first, section != "sample" {
                            NavigationLink { DetailView(title: featured, provider: provider, mode: mode) } label: {
                                ZStack(alignment: .bottomLeading) {
                                    Color(white: 0.1)
                                    if let poster = featured.poster, let url = URL(string: poster) {
                                        GeometryReader { geometry in AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Color(white: 0.1) }.frame(width: geometry.size.width, height: geometry.size.height).clipped() }
                                    }
                                    LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text("IN THE SPOTLIGHT").font(.caption.bold()).foregroundStyle(lime)
                                        Text(featured.name).font(.largeTitle.bold()).foregroundStyle(.white)
                                        Label("View details", systemImage: "info.circle").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                                    }.padding(28)
                                }.frame(height: 270).clipped().clipShape(RoundedRectangle(cornerRadius: 28))
                            }.buttonStyle(.plain)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 220))], spacing: 22) {
                            ForEach(displayed) { title in
                                NavigationLink { DetailView(title: title, provider: provider, mode: mode) } label: {
                                    VStack(alignment: .leading, spacing: 9) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.12))
                                            if let poster = title.poster, let url = URL(string: poster) { AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { ProgressView() } }
                                            else { Image(systemName: "play.rectangle.fill").font(.largeTitle).foregroundStyle(lime) }
                                        }.frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 16))
                                        Text(title.name).font(.headline).lineLimit(2).foregroundStyle(.white)
                                    }
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    }.padding(22)
                }.background(Color(red: 0.035, green: 0.045, blue: 0.055)).navigationTitle("MediaHAHA")
                    .searchable(text: $search, prompt: "Search titles")
                    .toolbar { if section == "anime" { ToolbarItem(placement: .topBarTrailing) { Menu { Picker("Source", selection: $provider) { ForEach(Provider.choices) { Text($0.id).tag($0) } }; Picker("Audio", selection: $mode) { Text("Sub").tag("sub"); Text("Dub").tag("dub") } } label: { Text("\(provider.id) · \(mode.capitalized)") } } } }
                    .task(id: section + search + provider.id + mode) { await load() }
            }
        }.overlay(alignment: .bottomTrailing) {
            if playbackCoordinator.minimized, let session = playbackCoordinator.session { MiniPlayer(session: session) }
        }.fullScreenCover(item: $playbackCoordinator.restoredRequest) { TorrentPlayerScreen(request: $0) }
    }
    var heading: String { ["movie":"Movies", "series":"TV Shows", "anime":"Anime", "saved":"Your watchlist", "sample":"Playback Lab"][section] ?? "Browse" }
    var displayed: [Title] { section == "saved" ? library.saved.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) } : section == "sample" ? [.sample] : titles }
    func load() async {
        titles = []; error = nil
        guard section == "movie" || section == "series" || section == "anime" else { loading = false; return }
        loading = true
        do { try await Task.sleep(for: .milliseconds(300)); let result = section == "anime" ? try await ProviderAPI.anime(search: search, provider: provider, mode: mode) : try await CatalogAPI.catalog(section, search: search); try Task.checkCancellation(); titles = result }
        catch is CancellationError { } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        if !Task.isCancelled { loading = false }
    }
}
struct DetailView: View {
    @EnvironmentObject var library: Library
    let title: Title
    var provider = Provider.choices[0]
    var mode = "sub"
    @State private var detail: Title?
    @State private var season = 1
    @State private var selectedEpisode: Episode?
    @State private var resolving = false
    @State private var sourceTask: Task<Void, Never>?
    var effectiveProvider: Provider { Provider.choices.first { $0.id == title.animeProvider } ?? provider }
    var effectiveMode: String { title.animeMode ?? mode }
    @State private var playback: PlaybackRequest?
    @State private var torrentPlayback: TorrentPlaybackRequest?
    @State private var error: String?
    @State private var loading = false
    var episodes: [Episode] { detail?.videos ?? [] }
    var seasons: [Int] { Array(Set(episodes.map { $0.season ?? 1 })).sorted() }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(title.type.uppercased()).font(.caption.bold()).foregroundStyle(lime)
                HStack(alignment: .top, spacing: 28) {
                    if let poster = title.poster, let url = URL(string: poster) {
                        AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.08) }
                            .frame(width: 150, height: 225).clipShape(RoundedRectangle(cornerRadius: 22)).shadow(color: .black.opacity(0.5), radius: 18, y: 10)
                    }
                    VStack(alignment: .leading, spacing: 16) { Text(title.name).font(.largeTitle.bold()); Label("Your personal cinema", systemImage: "play.rectangle").foregroundStyle(lime) }
                }
                Text(detail?.description ?? title.description ?? "Loading title details…").foregroundStyle(.secondary)
                Button { library.toggle(title) } label: { Label(library.saved.contains(where: { $0.id == title.id }) ? "Remove from watchlist" : "Add to watchlist", systemImage: "bookmark") }.buttonStyle(.bordered)
                if loading { ProgressView("Loading details…") }
                if let error { Text(error).foregroundStyle(.orange); Button("Retry") { Task { await load() } } }
                if !episodes.isEmpty {
                    Picker("Season", selection: $season) { ForEach(seasons, id: \.self) { Text("Season \($0)").tag($0) } }.pickerStyle(.menu).onChange(of: season) { _, value in selectedEpisode = episodes.first { ($0.season ?? 1) == value } }
                    ForEach(episodes.filter { ($0.season ?? 1) == season }) { episode in
                        Button { guard !resolving else { return }; selectedEpisode = episode; sourceTask = Task { await play() } } label: {
                            HStack { Image(systemName: "play.circle.fill").foregroundStyle(lime); Text("\(episode.episode ?? 1). \(episode.title ?? "Episode")"); Spacer() }.padding().background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain).disabled(resolving)
                    }
                }
                Button { sourceTask = Task { await play() } } label: { Label(resolving ? "Finding sources…" : "Play", systemImage: "play.fill").frame(maxWidth: .infinity).padding(8) }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled(loading || resolving || (title.type == "series" && selectedEpisode == nil))
                if title.id != "sample" { Text("Tap an episode to play, or press Play for the selected title. Startup depends on peers and available storage.").font(.footnote).foregroundStyle(.secondary) }
            }.padding(24).frame(maxWidth: 800, alignment: .leading).frame(maxWidth: .infinity)
        }.navigationTitle("Details").task { await load() }.onDisappear { sourceTask?.cancel() }
            .fullScreenCover(item: $playback) { request in PlayerScreen(request: request).environmentObject(library) }
            .fullScreenCover(item: $torrentPlayback) { TorrentPlayerScreen(request: $0).environmentObject(library) }
    }
    func load() async {
        loading = true; error = nil
        do { detail = title.anime == true ? try await ProviderAPI.detail(title) : try await CatalogAPI.detail(title); season = seasons.first ?? 1; selectedEpisode = episodes.first { ($0.season ?? 1) == season } }
        catch { self.error = error.localizedDescription }
        loading = false
    }
    func play() async {
        error = nil
        let id = selectedEpisode?.id ?? title.id
        if title.id == "sample" { playback = PlaybackRequest(title: title.name, episodes: episodes, episodeID: id); return }
        resolving = true
        defer { resolving = false }
        do {
            var candidates: [Stream] = []
            var failures = 0
            let providers = title.anime == true ? [effectiveProvider] : Provider.choices
            for source in providers {
                if Task.isCancelled { return }
                do { candidates += try await ProviderAPI.streams(type: title.type, id: title.anime == true ? ProviderAPI.normalized(id) : id, provider: source) }
                catch { failures += 1 }
            }
            if Task.isCancelled { return }
            if title.anime == true { candidates = candidates.filter { ProviderAPI.matches($0, mode: effectiveMode) } }
            let supported = candidates.filter(TorrentInput.isSupported)
            guard !supported.isEmpty else { error = failures == providers.count ? "Providers could not be reached. Try again later." : "No supported source was returned for this selection."; return }
            let nextTitle = title, nextProvider = effectiveProvider, nextMode = effectiveMode
            torrentPlayback = TorrentPlaybackRequest(title: title.name, streams: supported, episodeID: id, episodes: episodes, resolveNext: { episode in
                var results: [Stream] = []
                for source in nextTitle.anime == true ? [nextProvider] : Provider.choices {
                    try Task.checkCancellation()
                    do {
                        let response = try await ProviderAPI.streams(type: nextTitle.type, id: nextTitle.anime == true ? ProviderAPI.normalized(episode.id) : episode.id, provider: source)
                        results += nextTitle.anime == true ? response.filter { ProviderAPI.matches($0, mode: nextMode) } : response
                    } catch { if Task.isCancelled { throw CancellationError() } }
                }
                guard !results.isEmpty else { throw URLError(.resourceUnavailable) }
                return results
            })
        }
    }
}

struct DownloadsView: View {
    @EnvironmentObject var downloads: Downloads
    @EnvironmentObject var library: Library
    @State private var address = ""
    @State private var name = ""
    @State private var playback: PlaybackRequest?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Offline movies").font(.largeTitle.bold())
            Text("Download direct HTTPS MP4, M4V or MOV files you can access. Keep MediaHAHA open until completion. For torrents, use Save Offline in the player and keep the app open until it finishes.").foregroundStyle(.secondary)
            TextField("Movie title", text: $name).textFieldStyle(.roundedBorder)
            TextField("https://…/movie.mp4", text: $address).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            Button("Download movie") { if let url = URL(string: address) { downloads.begin(url: url, title: name) } else { downloads.error = "Enter a valid HTTPS URL." } }.buttonStyle(.borderedProminent).foregroundStyle(.black)
            if let error = downloads.error { Text(error).foregroundStyle(.orange) }
            ForEach(Array(downloads.active.keys), id: \.self) { id in
                HStack { ProgressView(); Text(downloads.active[id] ?? "Downloading…"); Spacer(); Button("Cancel") { downloads.cancel(id) } }
            }
            ForEach(downloads.movies) { movie in
                NavigationLink { OfflineDetailView(movie: movie) } label: { Label(movie.title, systemImage: "film").padding() }.buttonStyle(.bordered).contextMenu { Button("Delete download", role: .destructive) { downloads.remove(movie) } }
            }
            if downloads.movies.isEmpty { Text("Completed movies appear here and play without a network connection.").font(.footnote).foregroundStyle(.secondary) }
        }.padding(22).fullScreenCover(item: $playback) { PlayerScreen(request: $0).environmentObject(library) }
    }
}

struct OfflineDetailView: View {
    let movie: OfflineMovie
    @EnvironmentObject var downloads: Downloads
    @State private var playback: TorrentPlaybackRequest?
    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 60)).foregroundStyle(lime)
            Text(movie.title).font(.largeTitle.bold())
            Text("Saved on this device").foregroundStyle(.secondary)
            Button("Play") { playback = TorrentPlaybackRequest(title: movie.title, streams: [Stream(url: downloads.url(for: movie).absoluteString)], episodeID: movie.id.uuidString) }.buttonStyle(.borderedProminent).foregroundStyle(.black)
        }.padding().navigationTitle("Details").fullScreenCover(item: $playback) { TorrentPlayerScreen(request: $0) }
    }
}

struct AboutView: View {
    private var licenses: String {
        let names = ["Go-BSD", "anacrolix-torrent-MPL-2.0", "VLCKit-LGPL-2.1", "Go-dependency-notices"]
        return names.compactMap { name in
            guard let url = Bundle.main.url(forResource: name, withExtension: "txt", subdirectory: "Licenses"), let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return name + "\n\n" + content
        }.joined(separator: "\n\n────────────────────\n\n")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("MediaHAHA").font(.largeTitle.bold())
            Text("Independent playback on iPad and iPhone").foregroundStyle(.secondary)
            Text("Torrent playback uses the embedded anacrolix/torrent engine and VideoLAN’s VLCKit. No desktop companion or paid debrid service is required.")
            NavigationLink("Open source licenses") { ScrollView { Text(licenses).font(.system(.footnote, design: .monospaced)).textSelection(.enabled).padding(24) }.navigationTitle("Licenses") }
            Link("Torrent engine source · MPL-2.0", destination: URL(string: "https://github.com/anacrolix/torrent/tree/v1.61.0")!)
            Link("VideoLAN player source · LGPL-2.1", destination: URL(string: "https://code.videolan.org/videolan/VLCKit/-/tree/319ed2c0")!)
        }.padding(24)
    }
}
