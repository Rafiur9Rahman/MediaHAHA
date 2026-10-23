import Foundation

struct Episode: Codable, Identifiable, Hashable {
    let id: String
    var title: String?
    var season: Int?
    var episode: Int?
}
struct Title: Codable, Identifiable, Hashable {
    var id: String
    var type: String
    var name: String
    var poster: String?
    var description: String?
    var videos: [Episode]?
    var anime: Bool?
    var animeProvider: String?
    var animeMode: String?
    var kitsu_id: Int?
    var genres: [String]?
    static let sample = Title(id: "sample", type: "series", name: "Playback Lab", description: "Apple’s public HLS test stream. Real video for validating playback independently of catalog providers.", videos: [Episode(id: "sample:1:1", title: "HLS playback check", season: 1, episode: 1), Episode(id: "sample:1:2", title: "Next episode check (same test stream)", season: 1, episode: 2)])
}
struct CatalogResponse: Decodable { let metas: [Title] }
struct DetailResponse: Decodable { let meta: Title }
struct StreamResponse: Decodable { let streams: [Stream] }
struct Stream: Decodable {
    var name: String?
    var title: String?
    var url: String?
    var infoHash: String?
    var fileIdx: Int?
    var sources: [String]?
    var description: String?
    var behaviorHints: StreamHints?
}
struct StreamHints: Decodable { var filename: String? }
enum CatalogAPI {
    static let base = "https://v3-cinemeta.strem.io"
    static func fetch<T: Decodable>(_ path: String) async throws -> T {
        guard let url = URL(string: path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url); request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode), data.count < 12_000_000 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
    static func catalog(_ type: String, search: String) async throws -> [Title] {
        let extra = search.isEmpty ? "" : "/search=\(search.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/&?#%"))) ?? "")"
        let result: CatalogResponse = try await fetch("\(base)/catalog/\(type)/top\(extra).json")
        return result.metas
    }
    static func detail(_ title: Title) async throws -> Title {
        if title.id == "sample" { return title }
        let result: DetailResponse = try await fetch("\(base)/meta/\(title.type)/\(title.id).json")
        return result.meta
    }
}
@MainActor final class Library: ObservableObject {
    @Published var saved: [Title] = []
    @Published var progress: [String: Double] = [:]
    init() {
        if let data = UserDefaults.standard.data(forKey: "watchlist"), let items = try? JSONDecoder().decode([Title].self, from: data) { saved = items }
        progress = UserDefaults.standard.dictionary(forKey: "progress") as? [String: Double] ?? [:]
    }
    func toggle(_ title: Title) {
        if saved.contains(where: { $0.id == title.id }) { saved.removeAll { $0.id == title.id } } else { saved.append(title) }
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "watchlist")
    }
    func record(_ id: String, time: Double) {
        guard time.isFinite else { return }
        progress[id] = time; UserDefaults.standard.set(progress, forKey: "progress")
    }
}

struct Provider: Identifiable, Hashable {
    let id: String
    let base: String
    static let choices = [Provider(id: "Torrentio", base: "https://torrentio.strem.fun"), Provider(id: "Pipe", base: "https://pipe.boringways.workers.dev")]
}
enum ProviderAPI {
    static let animeBase = "https://animestream-addon.keypop3750.workers.dev"
    static func streams(type: String, id: String, provider: Provider) async throws -> [Stream] {
        let safeID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#%"))) ?? ""
        let result: StreamResponse = try await CatalogAPI.fetch("\(provider.base)/stream/\(type)/\(safeID).json")
        return result.streams
    }
    static func matches(_ stream: Stream, mode: String) -> Bool {
        let text = [stream.name, stream.title, stream.description, stream.behaviorHints?.filename].compactMap { $0 }.joined(separator: " ").lowercased()
        let dual = text.range(of: "dual[ ._-]*audio|multi[ ._-]*audio", options: .regularExpression) != nil
        let dub = text.range(of: "\\bdub(?:bed)?\\b|english[ ._-]*audio", options: .regularExpression) != nil
        let sub = text.range(of: "\\bsub(?:bed|s)?\\b|japanese|\\bjpn\\b|subsplease|erai.raws", options: .regularExpression) != nil
        return mode == "dub" ? dual || dub : dual || (sub && !dub)
    }
    static func anime(search: String, provider: Provider, mode: String) async throws -> [Title] {
        let query = search.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/&?#%"))) ?? ""
        let path = search.isEmpty ? "anime/anime-top-rated" : "series/anime-series-search/search=\(query)"
        let result: CatalogResponse = try await CatalogAPI.fetch("\(animeBase)/catalog/\(path).json")
        var available: [Title] = []
        var successfulChecks = 0
        for var title in result.metas.filter({ !($0.genres ?? []).contains(where: { ["hentai", "erotica"].contains($0.lowercased()) }) }).prefix(8) {
            try Task.checkCancellation()
            title.anime = true; title.animeProvider = provider.id; title.animeMode = mode
            if let kitsu = title.kitsu_id { title.id = "kitsu:\(kitsu)" }
            do {
                let meta = try await detail(title)
                let first = meta.videos?.first { ($0.season ?? 1) > 0 }
                let id = normalized(first?.id ?? title.id)
                let streams = try await streams(type: title.type == "movie" ? "movie" : "series", id: id, provider: provider)
                successfulChecks += 1
                if streams.contains(where: { matches($0, mode: mode) }) { available.append(title) }
            } catch is CancellationError { throw CancellationError() } catch { }
        }
        if successfulChecks == 0 && !result.metas.isEmpty { throw URLError(.cannotConnectToHost) }
        return available
    }
    static func normalized(_ id: String) -> String {
        id.replacingOccurrences(of: "^(kitsu:[0-9]+):1:([0-9]+)$", with: "$1:$2", options: .regularExpression)
    }
    static func detail(_ title: Title) async throws -> Title {
        let type = title.id.hasPrefix("kitsu:") ? "anime" : title.type
        let result: DetailResponse = try await CatalogAPI.fetch("\(animeBase)/meta/\(type)/\(title.id).json")
        var meta = result.meta; meta.anime = true; return meta
    }
    static func playableURL(_ stream: Stream) -> URL? {
        guard let raw = stream.url, let url = URL(string: raw), url.scheme?.lowercased() == "https", url.user == nil, url.password == nil else { return nil }
        return url
    }
}

struct OfflineMovie: Codable, Identifiable {
    let id: UUID
    let title: String
    let filename: String
}
@MainActor final class Downloads: ObservableObject {
    @Published private(set) var movies: [OfflineMovie] = []
    @Published private(set) var active: [UUID: String] = [:]
    @Published var error: String?
    private var tasks: [UUID: Task<Void, Never>] = [:]
    let directory: URL
    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OfflineMovies", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: self.directory.appendingPathComponent("index.json")), let values = try? JSONDecoder().decode([OfflineMovie].self, from: data) {
            movies = values.filter { FileManager.default.fileExists(atPath: self.directory.appendingPathComponent($0.filename).path) }
        }
    }
    func url(for movie: OfflineMovie) -> URL { directory.appendingPathComponent(movie.filename) }
    func begin(url: URL, title: String) {
        error = nil
        guard active.count < 2 else { error = "Two downloads are already running."; return }
        guard url.scheme == "https", url.user == nil, url.password == nil, ["mp4", "m4v", "mov"].contains(url.pathExtension.lowercased()) else {
            error = "Use a direct HTTPS MP4, M4V or MOV file. Playlists and torrents cannot be downloaded yet."; return
        }
        let id = UUID(); active[id] = title
        tasks[id] = Task {
            defer { active[id] = nil; tasks[id] = nil }
            do {
                var request = URLRequest(url: url); request.timeoutInterval = 60
                let (temporary, response) = try await URLSession.shared.download(for: request)
                defer { try? FileManager.default.removeItem(at: temporary) }
                try Task.checkCancellation()
                guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode), response.mimeType?.hasPrefix("video/") == true else { throw URLError(.badServerResponse) }
                let filename = id.uuidString + "." + url.pathExtension.lowercased()
                let destination = directory.appendingPathComponent(filename)
                try FileManager.default.moveItem(at: temporary, to: destination)
                movies.append(OfflineMovie(id: id, title: title.isEmpty ? url.lastPathComponent : title, filename: filename))
                try JSONEncoder().encode(movies).write(to: directory.appendingPathComponent("index.json"), options: .atomic)
                var values = URLResourceValues(); values.isExcludedFromBackup = true
                var folder = directory; try? folder.setResourceValues(values)
            } catch { if !Task.isCancelled { self.error = "Download failed: " + error.localizedDescription } }
        }
    }
    func remove(_ movie: OfflineMovie) {
        let updated = movies.filter { $0.id != movie.id }
        do {
            try JSONEncoder().encode(updated).write(to: directory.appendingPathComponent("index.json"), options: .atomic)
            movies = updated
            try FileManager.default.removeItem(at: url(for: movie))
        } catch { self.error = "Could not remove download: " + error.localizedDescription }
    }
    func register(id: UUID, title: String, filename: String) throws {
        let movie = OfflineMovie(id: id, title: title, filename: filename)
        let updated = movies + [movie]
        do { try JSONEncoder().encode(updated).write(to: directory.appendingPathComponent("index.json"), options: .atomic) }
        catch { try? FileManager.default.removeItem(at: directory.appendingPathComponent(filename)); throw error }
        movies = updated
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        var folder = directory; try? folder.setResourceValues(values)
    }
    func cancel(_ id: UUID) { tasks[id]?.cancel() }
}
