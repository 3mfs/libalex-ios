import Combine
import Foundation
import Logging

@MainActor
public final class LibrariesService: ObservableObject {
  private let audiobookshelf: Audiobookshelf

  enum Keys {
    static let library = "selected_library"
    static func personalized(libraryID: String) -> String {
      "personalized_\(libraryID)"
    }
    static let libraries = "libraries"
  }

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  func migrateToConnectionStorage() {
    guard let storage = audiobookshelf.authentication.server?.storage else { return }

    let standard = UserDefaults.standard

    if let data = standard.data(forKey: "audiobookshelf_selected_library") {
      storage.set(data, forKey: Keys.library)
      standard.removeObject(forKey: "audiobookshelf_selected_library")
    }

    if let data = standard.data(forKey: "selected_library") {
      storage.set(data, forKey: Keys.library)
      standard.removeObject(forKey: "selected_library")
    }

    if let data = standard.data(forKey: "libraries") {
      storage.set(data, forKey: Keys.libraries)
      standard.removeObject(forKey: "libraries")
    }

    let allKeys = standard.dictionaryRepresentation().keys
    for key in allKeys {
      if key.hasPrefix("personalized_") || key.hasPrefix("filterdata_") {
        storage.set(standard.data(forKey: key), forKey: key)
        standard.removeObject(forKey: key)
      }
    }
  }

  public var current: Library? {
    get {
      guard let server = audiobookshelf.authentication.server,
        let data = server.storage.data(forKey: Keys.library),
        var library = try? JSONDecoder().decode(Library.self, from: data)
      else { return nil }

      if library.serverID.isEmpty {
        library.serverID = server.id
      }

      return library
    }
    set {
      objectWillChange.send()
      if let newValue {
        guard let data = try? JSONEncoder().encode(newValue) else { return }
        audiobookshelf.authentication.server?.storage.set(data, forKey: Keys.library)
      } else {
        audiobookshelf.authentication.server?.storage.removeObject(forKey: Keys.library)
      }
    }
  }

  public var libraries: [Library] {
    get {
      guard let data = audiobookshelf.authentication.server?.storage.data(forKey: Keys.libraries) else { return [] }
      return (try? JSONDecoder().decode([Library].self, from: data)) ?? []
    }
    set {
      objectWillChange.send()
      guard let data = try? JSONEncoder().encode(newValue) else { return }
      audiobookshelf.authentication.server?.storage.set(data, forKey: Keys.libraries)
    }
  }

  public func clearAllCaches() {
    audiobookshelf.filterData.clearCache()

    guard let storage = audiobookshelf.authentication.server?.storage else { return }
    for key in storage.dictionaryRepresentation().keys where key.hasPrefix("personalized_") {
      storage.removeObject(forKey: key)
    }
  }

  public func fetch(serverID: String? = nil) async throws -> [Library] {
    let networkService: NetworkService

    if let serverID {
      guard let server = audiobookshelf.authentication.servers[serverID] else {
        throw Audiobookshelf.AudiobookshelfError.networkError("Server not found")
      }
      networkService = NetworkService(server: server) {
        let freshToken = try? await server.freshToken
        guard let credentials = freshToken else {
          return [:]
        }

        var headers = await server.customHeaders
        headers["Authorization"] = credentials.bearer
        return headers
      }
    } else {
      guard let service = audiobookshelf.networkService else {
        throw Audiobookshelf.AudiobookshelfError.networkError(
          "Network service not configured. Please login first."
        )
      }
      networkService = service
    }

    let activeServerID = audiobookshelf.authentication.server?.id
    let targetServerID = serverID ?? activeServerID ?? ""

    let request = NetworkRequest<AudioSiloLibrariesResponse>(
      path: "/api/v1/libraries",
      method: .get
    )
    do {
      let response = try await networkService.send(request)
      let fetched = response.value.libraries
        .filter { $0.kind == "books" }
        .sorted { $0.sortOrder < $1.sortOrder }
        .map {
          Library(
            id: String($0.id),
            name: $0.name,
            mediaType: .book,
            serverID: targetServerID
          )
        }
      if serverID == nil || serverID == activeServerID {
        libraries = fetched
      }
      return fetched
    } catch {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Failed to fetch libraries: \(error.localizedDescription)"
      )
    }
  }

  public func getCachedPersonalized() -> Personalized? {
    guard let library = audiobookshelf.libraries.current else { return nil }
    let key = Keys.personalized(libraryID: library.id)
    guard let data = audiobookshelf.authentication.server?.storage.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(Personalized.self, from: data)
  }

  public func fetchPersonalized() async throws -> Personalized {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    guard let library = audiobookshelf.libraries.current else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "No library selected. Please select a library first."
      )
    }

    return try await fetchAudioSiloPersonalized(networkService: networkService, library: library)
  }

  public func fetchRecentEpisodes(
    libraryID: String? = nil,
    limit: Int = 50,
    page: Int = 0
  ) async throws -> [RecentEpisode] {
    []
  }

  private func fetchAudioSiloPersonalized(
    networkService: NetworkService,
    library: Library
  ) async throws -> Personalized {
    let allBooks = try await audiobookshelf.books.fetchAll(libraryID: library.id)
    let progressResponse = try? await networkService.send(
      NetworkRequest<AudioSiloProgressListResponse>(path: "/api/v1/me/progress", method: .get)
    ).value

    var sections: [Personalized.Section] = []
    var progressUpdatedAtByPath: [String: String] = [:]

    if let progressList = progressResponse?.progress, let libraryIntID = Int64(library.id) {
      let relevant = progressList.filter { $0.libraryId == libraryIntID && ($0.position > 0 || $0.finished) }
      for item in relevant {
        progressUpdatedAtByPath[item.path] = item.updatedAt
      }
      let inProgressByPath = Dictionary(
        uniqueKeysWithValues: relevant
          .filter { $0.position > 0 && !$0.finished }
          .map { ($0.path, $0) }
      )
      let continueBooks = allBooks.filter { book in
        guard let silo = AudioSiloID.decode(book.id) else { return false }
        return inProgressByPath[silo.relPath] != nil
      }
      if !continueBooks.isEmpty {
        sections.append(
          Personalized.Section(
            id: "continue-listening",
            label: "Continue Listening",
            entities: .books(continueBooks)
          )
        )
      }
    }

    let recentBooks = Array(
      allBooks
        .sorted { $0.addedAt > $1.addedAt }
        .prefix(20)
    )
    if !recentBooks.isEmpty {
      sections.append(
        Personalized.Section(
          id: "recently-added",
          label: "Recently Added",
          entities: .books(recentBooks)
        )
      )
    }

    var seriesMap: [String: [Book]] = [:]
    for book in allBooks {
      for s in book.series ?? [] {
        let name = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { continue }
        seriesMap[name, default: []].append(book)
      }
    }

    let multiBookSeries = seriesMap.filter { $0.value.count >= 2 }
    let seriesSource = multiBookSeries.isEmpty ? seriesMap : multiBookSeries

    let rankedSeries: [(series: Series, lastPlayed: String?, lastAdded: Date)] = seriesSource.map { name, books in
      let sortedBooks = books.sorted { lhs, rhs in
        let lhsSeq = lhs.series?
          .first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == name })?
          .sequence ?? ""
        let rhsSeq = rhs.series?
          .first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == name })?
          .sequence ?? ""
        let lhsNum = Double(lhsSeq) ?? .greatestFiniteMagnitude
        let rhsNum = Double(rhsSeq) ?? .greatestFiniteMagnitude
        if lhsNum != rhsNum {
          return lhsNum < rhsNum
        }
        return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
      }
      let totalDuration = sortedBooks.reduce(0) { $0 + $1.duration }
      let lastAdded = sortedBooks.map(\.addedAt).max() ?? .distantPast
      let lastPlayed = sortedBooks.compactMap { book -> String? in
        guard let silo = AudioSiloID.decode(book.id) else { return nil }
        return progressUpdatedAtByPath[silo.relPath]
      }.max()
      let series = Series(
        id: name,
        name: name,
        addedAt: lastAdded,
        totalDuration: totalDuration,
        books: sortedBooks
      )
      return (series: series, lastPlayed: lastPlayed, lastAdded: lastAdded)
    }

    let recentSeries = Array(
      rankedSeries
        .sorted { lhs, rhs in
          switch (lhs.lastPlayed, rhs.lastPlayed) {
          case (let l?, let r?) where l != r:
            return l > r
          case (.some, .none):
            return true
          case (.none, .some):
            return false
          default:
            if lhs.lastAdded != rhs.lastAdded {
              return lhs.lastAdded > rhs.lastAdded
            }
            return lhs.series.name.localizedCaseInsensitiveCompare(rhs.series.name) == .orderedAscending
          }
        }
        .prefix(20)
        .map(\.series)
    )

    if !recentSeries.isEmpty {
      sections.append(
        Personalized.Section(
          id: "recent-series",
          label: "Recent Series",
          entities: .series(recentSeries)
        )
      )
    }

    let personalized = Personalized(libraryID: library.id, sections: sections)
    if let data = try? JSONEncoder().encode(personalized) {
      let key = Keys.personalized(libraryID: personalized.libraryID)
      audiobookshelf.authentication.server?.storage.set(data, forKey: key)
    }
    return personalized
  }

  public func scan(libraryID: String? = nil) async throws {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }
    guard let targetID = libraryID ?? current?.id else {
      throw Audiobookshelf.AudiobookshelfError.networkError("No library selected")
    }

    let request = NetworkRequest<Data>(
      path: "/api/v1/admin/libraries/\(targetID)/scan",
      method: .post,
      timeout: 30
    )
    _ = try await networkService.send(request)
  }

}
