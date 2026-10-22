import SwiftUI

let lime = Color(red: 0.76, green: 0.96, blue: 0.25)
@main struct MediaHAHAApp: App {
    @StateObject private var library = Library()
    @StateObject private var downloads = Downloads()
    var body: some Scene { WindowGroup { BrowseView().environmentObject(library).environmentObject(downloads).tint(lime).preferredColorScheme(.dark) } }
}
struct BrowseView: View {
    @EnvironmentObject var library: Library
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
                Label("Playback Lab", systemImage: "play.rectangle").tag("sample")
            }.navigationTitle("MediaHAHA")
        } detail: {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if section == "downloads" { DownloadsView() } else {
                        Text("YOUR NEXT GREAT WATCH").font(.caption.weight(.bold)).foregroundStyle(lime)
                        Text(heading).font(.largeTitle.bold())
                        if loading { ProgressView("Loading catalog…").frame(maxWidth: .infinity) }
                        if let error { ContentUnavailableView { Label("Catalog unavailable", systemImage: "wifi.exclamationmark") } description: { Text(error) } actions: { Button("Try again") { Task { await load() } } } }
                        if section == "anime" { Text("Availability checks the first episode for the selected source and Sub/Dub lane. Torrent releases need a future native engine.").font(.footnote).foregroundStyle(.secondary) }
                        if !loading && error == nil && displayed.isEmpty { Text("No titles found.").foregroundStyle(.secondary) }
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
        }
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
    @State private var error: String?
    @State private var loading = false
    var episodes: [Episode] { detail?.videos ?? [] }
    var seasons: [Int] { Array(Set(episodes.map { $0.season ?? 1 })).sorted() }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(title.type.uppercased()).font(.caption.bold()).foregroundStyle(lime)
                Text(title.name).font(.largeTitle.bold())
                Text(detail?.description ?? title.description ?? "Loading title details…").foregroundStyle(.secondary)
                Button { library.toggle(title) } label: { Label(library.saved.contains(where: { $0.id == title.id }) ? "Remove from watchlist" : "Add to watchlist", systemImage: "bookmark") }.buttonStyle(.bordered)
                if loading { ProgressView("Loading details…") }
                if let error { Text(error).foregroundStyle(.orange); Button("Retry") { Task { await load() } } }
                if !episodes.isEmpty {
                    Picker("Season", selection: $season) { ForEach(seasons, id: \.self) { Text("Season \($0)").tag($0) } }.pickerStyle(.menu).onChange(of: season) { _, value in selectedEpisode = episodes.first { ($0.season ?? 1) == value } }
                    ForEach(episodes.filter { ($0.season ?? 1) == season }) { episode in
                        Button { selectedEpisode = episode } label: {
                            HStack { Image(systemName: selectedEpisode?.id == episode.id ? "checkmark.circle.fill" : "circle"); Text("\(episode.episode ?? 1). \(episode.title ?? "Episode")"); Spacer() }.padding().background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain)
                    }
                }
                Button { sourceTask = Task { await play() } } label: { Label(resolving ? "Finding sources…" : "Play", systemImage: "play.fill").frame(maxWidth: .infinity).padding(8) }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled(loading || resolving || (title.type == "series" && selectedEpisode == nil))
                if title.id != "sample" { Text("HTTPS sources are passed to the native player after Play. Torrent-only and unsupported codec sources cannot play yet. No sample is substituted.").font(.footnote).foregroundStyle(.secondary) }
            }.padding(24).frame(maxWidth: 800, alignment: .leading).frame(maxWidth: .infinity)
        }.navigationTitle("Details").task { await load() }.onDisappear { sourceTask?.cancel() }
            .fullScreenCover(item: $playback) { request in PlayerScreen(request: request).environmentObject(library) }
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
            let urls = Array(NSOrderedSet(array: candidates.compactMap(ProviderAPI.playableURL))) as? [URL] ?? []
            guard !urls.isEmpty else {
                error = candidates.contains { $0.infoHash != nil } ? "This source returned torrent releases. Native torrent playback is not implemented yet." : failures == providers.count ? "Providers could not be reached. Try again later." : "No compatible HTTPS source was returned for this selection."
                return
            }
            playback = PlaybackRequest(title: title.name, episodes: [], episodeID: id, sources: urls)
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
            Text("Download direct HTTPS MP4, M4V or MOV files you can access. Keep MediaHAHA open until completion. HLS, torrents and background transfer are separate future work.").foregroundStyle(.secondary)
            TextField("Movie title", text: $name).textFieldStyle(.roundedBorder)
            TextField("https://…/movie.mp4", text: $address).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            Button("Download movie") { if let url = URL(string: address) { downloads.begin(url: url, title: name) } else { downloads.error = "Enter a valid HTTPS URL." } }.buttonStyle(.borderedProminent).foregroundStyle(.black)
            if let error = downloads.error { Text(error).foregroundStyle(.orange) }
            ForEach(Array(downloads.active.keys), id: \.self) { id in
                HStack { ProgressView(); Text(downloads.active[id] ?? "Downloading…"); Spacer(); Button("Cancel") { downloads.cancel(id) } }
            }
            ForEach(downloads.movies) { movie in
                NavigationLink { OfflineDetailView(movie: movie) } label: { Label(movie.title, systemImage: "film").padding() }.buttonStyle(.bordered)
            }
            if downloads.movies.isEmpty { Text("Completed movies appear here and play without a network connection.").font(.footnote).foregroundStyle(.secondary) }
        }.padding(22).fullScreenCover(item: $playback) { PlayerScreen(request: $0).environmentObject(library) }
    }
}

struct OfflineDetailView: View {
    let movie: OfflineMovie
    @EnvironmentObject var downloads: Downloads
    @State private var playback: PlaybackRequest?
    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 60)).foregroundStyle(lime)
            Text(movie.title).font(.largeTitle.bold())
            Text("Saved on this device").foregroundStyle(.secondary)
            Button("Play") { playback = PlaybackRequest(title: movie.title, episodes: [], episodeID: movie.id.uuidString, sources: [downloads.url(for: movie)]) }.buttonStyle(.borderedProminent).foregroundStyle(.black)
        }.padding().navigationTitle("Details").fullScreenCover(item: $playback) { PlayerScreen(request: $0) }
    }
}
