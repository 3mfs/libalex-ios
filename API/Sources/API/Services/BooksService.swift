import Foundation

public final class BooksService: @unchecked Sendable {
  private let audiobookshelf: Audiobookshelf
  private let cacheLock = NSLock()
  private var audioSiloBooks: [String: AudioSiloBook] = [:]
  private var audioSiloCursors: [String: [Int: String]] = [:]

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  public func fetch(
    limit: Int? = nil,
    page: Int? = nil,
    sortBy: SortBy? = nil,
    ascending: Bool = true,
    collapseSeries: Bool = false,
    filter: String? = nil,
    libraryID: String? = nil
  ) async throws -> Page<Book> {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    let currentLibraryID = await audiobookshelf.libraries.current?.id
    let library = libraryID ?? currentLibraryID
    guard let library else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "No library selected. Please select a library first."
      )
    }

    if await audiobookshelf.authentication.server?.kind == .audioSilo {
      return try await fetchAudioSiloBooks(
        networkService: networkService,
        libraryID: library,
        limit: limit ?? 200,
        page: page ?? 0
      )
    }

    var query: [String: String] = ["minified": "1"]

    if let limit {
      query["limit"] = String(limit)
    }
    if let page {
      query["page"] = String(page)
    }
    if let sortBy {
      query["sort"] = sortBy.rawValue
    }
    if !ascending {
      query["desc"] = "1"
    }
    if collapseSeries {
      query["collapseseries"] = "1"
    }
    if let filter {
      query["filter"] = filter
    }

    let request = NetworkRequest<Page<Book>>(
      path: "/api/libraries/\(library)/items",
      method: .get,
      query: query,
      timeout: 30
    )

    let response = try await networkService.send(request)
    return response.value
  }

  public func fetch(id: String) async throws -> Book {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    if let silo = AudioSiloID.decode(id) {
      return try await fetchAudioSiloBook(
        networkService: networkService,
        bookID: id,
        libraryID: silo.libraryID,
        relPath: silo.relPath
      )
    }

    let query: [String: String] = ["expanded": "1"]

    let request = NetworkRequest<Book>(
      path: "/api/items/\(id)",
      method: .get,
      query: query
    )

    do {
      let response = try await networkService.send(request)
      return response.value
    } catch {
      throw error
    }
  }

  private func fetchAudioSiloBooks(
    networkService: NetworkService,
    libraryID: String,
    limit: Int,
    page: Int
  ) async throws -> Page<Book> {
    var query: [String: String] = ["limit": String(limit)]
    if page > 0 {
      let cursor = cacheLock.withLock { audioSiloCursors[libraryID]?[page] }
      guard let cursor, !cursor.isEmpty else {
        return Page(results: [], total: 0, page: page)
      }
      query["cursor"] = cursor
    }

    let request = NetworkRequest<AudioSiloBooksPage>(
      path: "/api/v1/libraries/\(libraryID)/books",
      method: .get,
      query: query,
      timeout: 30
    )

    let response = try await networkService.send(request)
    let pageData = response.value

    if let nextCursor = pageData.nextCursor, !nextCursor.isEmpty {
      cacheLock.withLock {
        var cursors = audioSiloCursors[libraryID] ?? [:]
        cursors[page + 1] = nextCursor
        audioSiloCursors[libraryID] = cursors
      }
    }

    let books = pageData.books.map { siloBook -> Book in
      let bookID = AudioSiloID.encode(libraryID: siloBook.libraryId, relPath: siloBook.relPath)
      cacheLock.withLock { audioSiloBooks[bookID] = siloBook }
      return mapAudioSiloBook(siloBook, bookID: bookID, chaptersResponse: nil)
    }

    let hasMore = (pageData.nextCursor?.isEmpty == false)
    let estimatedTotal = hasMore ? ((page + 2) * limit) : ((page * limit) + books.count)
    return Page(results: books, total: estimatedTotal, page: page)
  }

  private func fetchAudioSiloBook(
    networkService: NetworkService,
    bookID: String,
    libraryID: Int64,
    relPath: String
  ) async throws -> Book {
    let chaptersRequest = NetworkRequest<AudioSiloChaptersResponse>(
      path: "/api/v1/libraries/\(libraryID)/chapters",
      method: .get,
      query: ["path": relPath]
    )
    let chaptersResponse = try? await networkService.send(chaptersRequest).value

    if let cached = cacheLock.withLock({ audioSiloBooks[bookID] }) {
      return mapAudioSiloBook(cached, bookID: bookID, chaptersResponse: chaptersResponse)
    }

    let fallbackName = (relPath as NSString).lastPathComponent
    let fallback = AudioSiloBook(
      libraryId: libraryID,
      relPath: relPath,
      isFolder: false,
      title: fallbackName.isEmpty ? "Book" : fallbackName,
      author: "",
      series: "",
      seriesIndex: 0,
      narrator: "",
      duration: chaptersResponse?.duration ?? 0,
      size: 0,
      addedAt: nil,
      genres: [],
      coverVersion: nil
    )
    return mapAudioSiloBook(fallback, bookID: bookID, chaptersResponse: chaptersResponse)
  }

  private func mapAudioSiloBook(
    _ remote: AudioSiloBook,
    bookID: String,
    chaptersResponse: AudioSiloChaptersResponse?
  ) -> Book {
    let addedDate = Self.parseISO8601(remote.addedAt) ?? Date(timeIntervalSince1970: 0)
    let coverStamp: Date
    if let version = remote.coverVersion, !version.isEmpty {
      let hash = Self.stableHash(version) % 1_000_000_000
      coverStamp = Date(timeIntervalSince1970: TimeInterval(hash) / 1000.0)
    } else {
      coverStamp = addedDate
    }

    var tracks: [AudioTrack]?
    var chapters: [Book.Media.Chapter]?

    if let chaptersResponse {
      let sortedFiles = chaptersResponse.files.sorted { $0.seq < $1.seq }
      var offset = 0.0
      if sortedFiles.isEmpty {
        tracks = [
          AudioTrack(
            index: 0,
            startOffset: 0,
            duration: chaptersResponse.duration > 0 ? chaptersResponse.duration : remote.duration,
            title: remote.title,
            metadata: AudioTrack.Metadata(
              filename: (remote.relPath as NSString).lastPathComponent,
              relPath: remote.relPath,
              ext: (remote.relPath as NSString).pathExtension,
              size: remote.size
            )
          )
        ]
      } else {
        tracks = sortedFiles.map { file in
          let track = AudioTrack(
            index: file.seq,
            startOffset: offset,
            duration: file.duration,
            title: (file.relPath as NSString).lastPathComponent,
            metadata: AudioTrack.Metadata(
              filename: (file.relPath as NSString).lastPathComponent,
              relPath: file.relPath,
              ext: (file.relPath as NSString).pathExtension,
              size: file.size
            )
          )
          offset += file.duration
          return track
        }
      }

      if !chaptersResponse.chapters.isEmpty {
        chapters = chaptersResponse.chapters.map { chapter in
          let span = max(0, chapter.end - chapter.start)
          return Book.Media.Chapter(
            id: chapter.index,
            start: chapter.bookOffset,
            end: chapter.bookOffset + span,
            title: chapter.title.isEmpty ? "Chapter \(chapter.index + 1)" : chapter.title
          )
        }
      }
    }

    let seriesList: [Book.Media.Series]? =
      remote.series.isEmpty
      ? nil
      : [
        Book.Media.Series(
          id: remote.series,
          name: remote.series,
          sequence: remote.seriesIndex > 0 ? String(format: "%g", remote.seriesIndex) : ""
        )
      ]

    let authorsList: [Book.Media.Author]? =
      remote.author.isEmpty
      ? nil
      : [Book.Media.Author(id: remote.author, name: remote.author)]

    let narratorsList: [String]? = remote.narrator.isEmpty ? nil : [remote.narrator]

    let metadata = Book.Media.Metadata(
      title: remote.title.isEmpty ? (remote.relPath as NSString).lastPathComponent : remote.title,
      authors: authorsList,
      narrators: narratorsList,
      series: seriesList,
      authorName: remote.author.isEmpty ? nil : remote.author,
      narratorName: remote.narrator.isEmpty ? nil : remote.narrator,
      seriesName: remote.series.isEmpty ? nil : remote.series,
      genres: remote.genres.isEmpty ? nil : remote.genres
    )

    let totalDuration = chaptersResponse?.duration ?? remote.duration
    let media = Book.Media(
      metadata: metadata,
      duration: totalDuration,
      size: remote.size,
      numTracks: tracks?.count ?? 1,
      chapters: chapters,
      tracks: tracks
    )

    return Book(
      id: bookID,
      libraryID: String(remote.libraryId),
      media: media,
      addedAt: addedDate,
      updatedAt: coverStamp
    )
  }

  private static func stableHash(_ value: String) -> UInt64 {
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in value.utf8 {
      hash ^= UInt64(byte)
      hash &*= 1_099_511_628_211
    }
    return hash
  }

  private static func parseISO8601(_ value: String?) -> Date? {
    guard let value, !value.isEmpty else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: value) {
      return date
    }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)
  }

  public func updateMetadata(bookID: String, update: BookMetadataUpdate) async throws {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    if let silo = AudioSiloID.decode(bookID) {
      var setFields: [String: String] = [:]
      if let v = update.title { setFields["title"] = v }
      if let v = update.subtitle { setFields["subtitle"] = v }
      if let authors = update.authors { setFields["author"] = authors.map(\.name).joined(separator: ", ") }
      if let narrators = update.narrators { setFields["narrator"] = narrators.joined(separator: ", ") }
      if let firstSeries = update.series?.first {
        setFields["series"] = firstSeries.name
        if let seq = firstSeries.sequence { setFields["series_index"] = seq }
      }
      if let genres = update.genres { setFields["genres"] = genres.joined(separator: ", ") }
      if let v = update.publisher { setFields["publisher"] = v }
      if let v = update.publishedYear { setFields["published"] = v }
      if let v = update.language { setFields["language"] = v }
      if let v = update.isbn { setFields["isbn"] = v }
      if let v = update.asin { setFields["asin"] = v }
      if let v = update.description { setFields["description"] = v }

      struct AudioSiloEditBody: Encodable {
        let set: [String: String]
        let source = "edited"
      }

      let request = NetworkRequest<Data>(
        path: "/api/v1/admin/libraries/\(silo.libraryID)/book",
        method: .patch,
        body: AudioSiloEditBody(set: setFields),
        query: ["path": silo.relPath],
        timeout: 30
      )
      _ = try await networkService.send(request)
      _ = cacheLock.withLock { audioSiloBooks.removeValue(forKey: bookID) }
      return
    }

    struct MediaUpdateBody: Encodable {
      let metadata: BookMetadataUpdate
    }

    let request = NetworkRequest<Data>(
      path: "/api/items/\(bookID)/media",
      method: .patch,
      body: MediaUpdateBody(metadata: update),
      timeout: 30
    )

    _ = try await networkService.send(request)
  }

  public func updateCover(
    bookID: String,
    imageData: Data,
    mimeType: String = "image/jpeg"
  ) async throws {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    if let silo = AudioSiloID.decode(bookID) {
      let request = NetworkRequest<Data>(
        path: "/api/v1/admin/libraries/\(silo.libraryID)/cover",
        method: .put,
        rawBody: imageData,
        query: ["path": silo.relPath],
        headers: ["Content-Type": mimeType],
        timeout: 30
      )
      _ = try await networkService.send(request)
      _ = cacheLock.withLock { audioSiloBooks.removeValue(forKey: bookID) }
      return
    }

    let boundary = "Boundary-\(UUID().uuidString)"
    let ext = mimeType == "image/png" ? "png" : "jpg"
    var body = Data()
    body.append(Data("--\(boundary)\r\n".utf8))
    body.append(Data("Content-Disposition: form-data; name=\"cover\"; filename=\"cover.\(ext)\"\r\n".utf8))
    body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
    body.append(imageData)
    body.append(Data("\r\n--\(boundary)--\r\n".utf8))

    let request = NetworkRequest<Data>(
      path: "/api/items/\(bookID)/cover",
      method: .post,
      rawBody: body,
      headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"],
      timeout: 30
    )
    _ = try await networkService.send(request)
  }

  public func updateCover(
    bookID: String,
    urlString: String,
    isCommunityURL: Bool = false
  ) async throws {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }
    guard let url = URL(string: urlString), url.scheme == "http" || url.scheme == "https" else {
      throw Audiobookshelf.AudiobookshelfError.networkError("Cover URL must be an http(s) URL.")
    }

    if let silo = AudioSiloID.decode(bookID) {
      if isCommunityURL {
        struct CommunityCoverBody: Encodable {
          let url: String
        }
        let request = NetworkRequest<Data>(
          path: "/api/v1/admin/libraries/\(silo.libraryID)/cover/community",
          method: .put,
          body: CommunityCoverBody(url: urlString),
          query: ["path": silo.relPath],
          timeout: 30
        )
        _ = try await networkService.send(request)
        _ = cacheLock.withLock { audioSiloBooks.removeValue(forKey: bookID) }
        return
      }

      let (data, response) = try await URLSession.shared.data(from: url)
      let mime = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? "image/jpeg"
      try await updateCover(bookID: bookID, imageData: data, mimeType: mime)
      return
    }

    struct CoverURLBody: Encodable {
      let url: String
    }
    let request = NetworkRequest<Data>(
      path: "/api/items/\(bookID)/cover",
      method: .post,
      body: CoverURLBody(url: urlString),
      timeout: 30
    )
    _ = try await networkService.send(request)
  }

  public func searchMetadata(
    title: String,
    author: String? = nil,
    provider: String = "audible",
    bookID: String? = nil
  ) async throws -> [BookMetadataSearchResult] {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    if let bookID, let silo = AudioSiloID.decode(bookID) {
      return try await searchAudioSiloMetadata(
        networkService: networkService,
        libraryID: silo.libraryID,
        relPath: silo.relPath,
        query: title
      )
    }

    var query: [String: String] = [
      "title": title,
      "provider": provider,
    ]
    if let author, !author.isEmpty {
      query["author"] = author
    }

    let request = NetworkRequest<[BookMetadataSearchResult]>(
      path: "/api/search/books",
      method: .get,
      query: query,
      timeout: 30
    )

    let response = try await networkService.send(request)
    return response.value
  }

  private func searchAudioSiloMetadata(
    networkService: NetworkService,
    libraryID: Int64,
    relPath: String,
    query: String
  ) async throws -> [BookMetadataSearchResult] {
    struct PersonRef: Decodable {
      let name: String
    }

    struct SeriesRef: Decodable {
      let name: String
      let position: String?
    }

    struct Recording: Decodable {
      let id: String
      let narrators: [PersonRef]?
      let releaseDate: String?
      let publisher: String?
      let asins: [String]?
      let isbns: [String]?
      let coverURL: String?
      let series: [SeriesRef]?

      enum CodingKeys: String, CodingKey {
        case id, narrators, publisher, asins, isbns, series
        case releaseDate = "release_date"
        case coverURL = "cover_url"
      }
    }

    struct Candidate: Decodable {
      let title: String
      let subtitle: String?
      let authors: [PersonRef]?
      let language: String?
      let firstPublished: String?
      let description: String?
      let series: [SeriesRef]?
      let coverURL: String?
      let recordings: [Recording]?
      let recordingID: String?
      let defaultRecordingID: String?

      enum CodingKeys: String, CodingKey {
        case title, subtitle, authors, language, description, series, recordings
        case firstPublished = "first_published"
        case coverURL = "cover_url"
        case recordingID = "recording_id"
        case defaultRecordingID = "default_recording_id"
      }
    }

    struct MatchResponse: Decodable {
      let candidates: [Candidate]
    }

    var params: [String: String] = ["path": relPath]
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty {
      params["q"] = trimmed
    }

    let request = NetworkRequest<MatchResponse>(
      path: "/api/v1/admin/libraries/\(libraryID)/book/match",
      method: .get,
      query: params,
      timeout: 30
    )

    let response = try await networkService.send(request)
    return response.value.candidates.map { candidate in
      let preferredID = candidate.defaultRecordingID ?? candidate.recordingID
      let recording = candidate.recordings?.first(where: { $0.id == preferredID })
        ?? candidate.recordings?.first

      let authorText = candidate.authors?
        .map(\.name)
        .filter { !$0.isEmpty }
        .joined(separator: ", ")

      let narratorText = recording?.narrators?
        .map(\.name)
        .filter { !$0.isEmpty }
        .joined(separator: ", ")

      let seriesList = (recording?.series?.isEmpty == false ? recording?.series : candidate.series)?
        .map { BookMetadataSearchResult.SeriesItem(series: $0.name, sequence: $0.position) }

      return BookMetadataSearchResult(
        title: candidate.title,
        subtitle: candidate.subtitle,
        author: authorText?.isEmpty == true ? nil : authorText,
        narrator: narratorText?.isEmpty == true ? nil : narratorText,
        publisher: recording?.publisher,
        publishedYear: recording?.releaseDate ?? candidate.firstPublished,
        description: candidate.description,
        genres: nil,
        isbn: recording?.isbns?.first,
        asin: recording?.asins?.first,
        language: candidate.language,
        cover: recording?.coverURL ?? candidate.coverURL,
        series: seriesList
      )
    }
  }
}
