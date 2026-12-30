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

    return try await fetchAudioSiloBooks(
      networkService: networkService,
      libraryID: library,
      limit: limit ?? 200,
      page: page ?? 0,
      sortBy: sortBy,
      ascending: ascending,
      collapseSeries: collapseSeries,
      filter: filter
    )
  }

  public func fetchAll(libraryID: String? = nil) async throws -> [Book] {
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

    return try await fetchAllAudioSiloBooks(
      networkService: networkService,
      libraryID: library,
      extraQuery: [:]
    )
  }

  public func cachedBook(id: String) -> Book? {
    guard let cached = cacheLock.withLock({ audioSiloBooks[id] }) else { return nil }
    return mapAudioSiloBook(cached, bookID: id, chaptersResponse: nil)
  }

  public func fetch(id: String) async throws -> Book {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    guard let silo = AudioSiloID.decode(id) else {
      throw Audiobookshelf.AudiobookshelfError.networkError("Invalid AudioSilo book ID")
    }

    return try await fetchAudioSiloBook(
      networkService: networkService,
      bookID: id,
      libraryID: silo.libraryID,
      relPath: silo.relPath
    )
  }

  private struct AudioSiloFilterSpec {
    var queryItems: [String: String] = [:]
    var seriesName: String?
  }

  private func decodeFilter(_ filter: String?) -> AudioSiloFilterSpec {
    var spec = AudioSiloFilterSpec()
    guard let filter, let dotIndex = filter.firstIndex(of: ".") else { return spec }
    let kind = String(filter[..<dotIndex])
    let encoded = String(filter[filter.index(after: dotIndex)...])
    guard let data = Data(base64Encoded: encoded),
      let value = String(data: data, encoding: .utf8),
      !value.isEmpty
    else { return spec }

    switch kind {
    case "series":
      spec.queryItems["series"] = value
      spec.queryItems["memberships"] = "1"
      spec.seriesName = value
    case "authors":
      spec.queryItems["author"] = value
    case "narrators":
      spec.queryItems["narrator"] = value
    case "genres":
      spec.queryItems["genre"] = value
    case "tags":
      spec.queryItems["tag"] = value
    default:
      break
    }
    return spec
  }

  private func fetchAllAudioSiloBooks(
    networkService: NetworkService,
    libraryID: String,
    extraQuery: [String: String]
  ) async throws -> [Book] {
    var allBooks: [Book] = []
    var cursor: String?
    var pageCount = 0
    let maxPages = 50

    repeat {
      var query = extraQuery
      query["limit"] = "200"
      if let cursor, !cursor.isEmpty {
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

      let mapped = pageData.books.map { siloBook -> Book in
        let bookID = AudioSiloID.encode(libraryID: siloBook.libraryId, relPath: siloBook.relPath)
        cacheLock.withLock { audioSiloBooks[bookID] = siloBook }
        return mapAudioSiloBook(siloBook, bookID: bookID, chaptersResponse: nil)
      }
      allBooks.append(contentsOf: mapped)

      if let nextCursor = pageData.nextCursor, !nextCursor.isEmpty {
        cursor = nextCursor
      } else {
        cursor = nil
      }
      pageCount += 1
    } while cursor != nil && pageCount < maxPages

    return allBooks
  }

  private func sequenceValue(for book: Book, inSeries seriesName: String) -> Double {
    let trimmedTarget = seriesName.trimmingCharacters(in: .whitespacesAndNewlines)
    let seq = book.series?
      .first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(trimmedTarget) == .orderedSame })?
      .sequence ?? ""
    return Double(seq) ?? .greatestFiniteMagnitude
  }

  private func collapseBooksBySeries(_ books: [Book]) -> [Book] {
    var seriesGroups: [String: [Book]] = [:]
    var singles: [Book] = []

    for book in books {
      if let rawName = book.series?.first?.name.trimmingCharacters(in: .whitespacesAndNewlines),
        !rawName.isEmpty
      {
        seriesGroups[rawName, default: []].append(book)
      } else {
        singles.append(book)
      }
    }

    var result = singles
    for (seriesName, groupBooks) in seriesGroups {
      if groupBooks.count < 2 {
        result.append(contentsOf: groupBooks)
        continue
      }

      let sorted = groupBooks.sorted { lhs, rhs in
        let lhsNum = sequenceValue(for: lhs, inSeries: seriesName)
        let rhsNum = sequenceValue(for: rhs, inSeries: seriesName)
        if lhsNum != rhsNum {
          return lhsNum < rhsNum
        }
        return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
      }

      let totalDuration = sorted.reduce(0) { $0 + $1.duration }
      let totalSize = sorted.compactMap(\.size).reduce(0, +)
      let maxAdded = sorted.map(\.addedAt).max() ?? .distantPast
      let maxUpdated = sorted.map(\.updatedAt).max() ?? maxAdded
      let first = sorted[0]

      let collapsed = Book.CollapsedSeries(
        id: seriesName,
        name: seriesName,
        nameIgnorePrefix: nil,
        sequence: nil,
        numBooks: sorted.count,
        libraryItemIds: sorted.map(\.id)
      )

      let metadata = Book.Media.Metadata(
        title: seriesName,
        authors: first.media.metadata.authors,
        narrators: first.media.metadata.narrators,
        series: [Book.Media.Series(id: seriesName, name: seriesName, sequence: "")],
        authorName: first.authorName,
        narratorName: first.media.metadata.narratorName,
        seriesName: seriesName,
        genres: first.genres
      )
      let media = Book.Media(
        metadata: metadata,
        duration: totalDuration,
        size: totalSize > 0 ? totalSize : nil,
        numTracks: sorted.count
      )
      let synthetic = Book(
        id: "collapsed-series:\(first.libraryID):\(seriesName)",
        libraryID: first.libraryID,
        media: media,
        addedAt: maxAdded,
        updatedAt: maxUpdated,
        collapsedSeries: collapsed
      )
      result.append(synthetic)
    }

    return result
  }

  private func sortBooks(_ books: [Book], sortBy: SortBy?, ascending: Bool, seriesName: String?) -> [Book] {
    guard let sortBy else {
      if let seriesName {
        return books.sorted { lhs, rhs in
          let lhsNum = sequenceValue(for: lhs, inSeries: seriesName)
          let rhsNum = sequenceValue(for: rhs, inSeries: seriesName)
          if lhsNum != rhsNum {
            return lhsNum < rhsNum
          }
          return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
      }
      return books
    }

    switch sortBy {
    case .title:
      return books.sorted {
        let cmp = $0.titleIgnorePrefix.localizedCaseInsensitiveCompare($1.titleIgnorePrefix)
        return ascending ? cmp == .orderedAscending : cmp == .orderedDescending
      }
    case .authorName, .authorNameLF, .author:
      return books.sorted {
        let lhs = $0.authorName ?? ""
        let rhs = $1.authorName ?? ""
        let cmp = lhs.localizedCaseInsensitiveCompare(rhs)
        if cmp == .orderedSame {
          return $0.titleIgnorePrefix.localizedCaseInsensitiveCompare($1.titleIgnorePrefix) == .orderedAscending
        }
        return ascending ? cmp == .orderedAscending : cmp == .orderedDescending
      }
    case .addedAt, .birthtime:
      return books.sorted {
        ascending ? $0.addedAt < $1.addedAt : $0.addedAt > $1.addedAt
      }
    case .updatedAt, .modified:
      return books.sorted {
        ascending ? $0.updatedAt < $1.updatedAt : $0.updatedAt > $1.updatedAt
      }
    case .duration:
      return books.sorted {
        ascending ? $0.duration < $1.duration : $0.duration > $1.duration
      }
    case .size:
      return books.sorted {
        ascending ? ($0.size ?? 0) < ($1.size ?? 0) : ($0.size ?? 0) > ($1.size ?? 0)
      }
    case .random:
      return books.shuffled()
    default:
      return books.sorted {
        let cmp = $0.titleIgnorePrefix.localizedCaseInsensitiveCompare($1.titleIgnorePrefix)
        return ascending ? cmp == .orderedAscending : cmp == .orderedDescending
      }
    }
  }

  private func fetchAudioSiloBooks(
    networkService: NetworkService,
    libraryID: String,
    limit: Int,
    page: Int,
    sortBy: SortBy?,
    ascending: Bool,
    collapseSeries: Bool,
    filter: String?
  ) async throws -> Page<Book> {
    let pageSize = min(max(limit, 1), 200)
    let filterSpec = decodeFilter(filter)

    let nativeSort: String?
    switch sortBy {
    case .title where ascending:
      nativeSort = "title"
    case .author where ascending, .authorName where ascending, .authorNameLF where ascending:
      nativeSort = "author"
    case .addedAt where !ascending, .birthtime where !ascending:
      nativeSort = "recent"
    case .none where filterSpec.seriesName == nil:
      nativeSort = nil
    default:
      nativeSort = nil
    }

    let needsLocalProcessing =
      collapseSeries
      || (filterSpec.seriesName != nil && sortBy == nil)
      || (sortBy != nil && nativeSort == nil)

    if needsLocalProcessing {
      let all = try await fetchAllAudioSiloBooks(
        networkService: networkService,
        libraryID: libraryID,
        extraQuery: filterSpec.queryItems
      )
      let grouped = collapseSeries ? collapseBooksBySeries(all) : all
      let sorted = sortBooks(grouped, sortBy: sortBy, ascending: ascending, seriesName: filterSpec.seriesName)
      let start = page * pageSize
      let end = min(sorted.count, start + pageSize)
      let slice = start < sorted.count ? Array(sorted[start..<end]) : []
      return Page(results: slice, total: sorted.count, page: page)
    }

    var query = filterSpec.queryItems
    query["limit"] = String(pageSize)
    if let nativeSort {
      query["sort"] = nativeSort
    }

    let queryCacheKey = query
      .filter { $0.key != "cursor" }
      .sorted { $0.key < $1.key }
      .map { "\($0.key)=\($0.value)" }
      .joined(separator: "&")
    let cursorKey = "\(libraryID)|\(queryCacheKey)"

    if page > 0 {
      let cursor = cacheLock.withLock { audioSiloCursors[cursorKey]?[page] }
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
        var cursors = audioSiloCursors[cursorKey] ?? [:]
        cursors[page + 1] = nextCursor
        audioSiloCursors[cursorKey] = cursors
      }
    }

    let books = pageData.books.map { siloBook -> Book in
      let bookID = AudioSiloID.encode(libraryID: siloBook.libraryId, relPath: siloBook.relPath)
      cacheLock.withLock { audioSiloBooks[bookID] = siloBook }
      return mapAudioSiloBook(siloBook, bookID: bookID, chaptersResponse: nil)
    }

    let hasMore = (pageData.nextCursor?.isEmpty == false)
    let estimatedTotal = hasMore ? ((page + 2) * pageSize) : ((page * pageSize) + books.count)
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
    let itemRequest = NetworkRequest<AudioSiloBook>(
      path: "/api/v1/libraries/\(libraryID)/item",
      method: .get,
      query: ["path": relPath]
    )
    async let chaptersTask = try? networkService.send(chaptersRequest).value
    async let itemTask = try? networkService.send(itemRequest).value
    let (chaptersResponse, itemResponse) = await (chaptersTask, itemTask)
    let chaptersSize = chaptersResponse?.files.reduce(0) { $0 + $1.size } ?? 0

    if let itemResponse {
      let stored = cacheLock.withLock { () -> AudioSiloBook in
        let existing = audioSiloBooks[bookID]
        let effectiveCoverVersion =
          (itemResponse.coverVersion?.isEmpty == false) ? itemResponse.coverVersion : existing?.coverVersion
        let effectiveSize =
          itemResponse.size > 0
          ? itemResponse.size
          : ((existing?.size ?? 0) > 0 ? (existing?.size ?? 0) : chaptersSize)
        let merged = AudioSiloBook(
          libraryId: itemResponse.libraryId,
          relPath: itemResponse.relPath,
          isFolder: itemResponse.isFolder,
          title: itemResponse.title,
          author: itemResponse.author,
          series: itemResponse.series,
          seriesIndex: itemResponse.seriesIndex,
          seriesList: itemResponse.seriesList,
          narrator: itemResponse.narrator,
          duration: itemResponse.duration,
          size: effectiveSize,
          addedAt: itemResponse.addedAt,
          genres: itemResponse.genres,
          coverVersion: effectiveCoverVersion,
          subtitle: itemResponse.subtitle,
          published: itemResponse.published,
          publisher: itemResponse.publisher,
          language: itemResponse.language,
          description: itemResponse.description,
          abridged: itemResponse.abridged,
          tags: itemResponse.tags,
          asin: itemResponse.asin,
          isbn: itemResponse.isbn,
          format: itemResponse.format,
          codec: itemResponse.codec
        )
        audioSiloBooks[bookID] = merged
        return merged
      }
      return mapAudioSiloBook(stored, bookID: bookID, chaptersResponse: chaptersResponse)
    }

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
      size: chaptersSize,
      addedAt: nil,
      genres: [],
      coverVersion: nil
    )
    return mapAudioSiloBook(fallback, bookID: bookID, chaptersResponse: chaptersResponse)
  }

  func mapAudioSiloBook(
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

    let mappedSeries: [Book.Media.Series]
    if !remote.seriesList.isEmpty {
      var list = remote.seriesList.compactMap { ref -> Book.Media.Series? in
        let name = ref.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return Book.Media.Series(
          id: name,
          name: name,
          sequence: ref.position > 0 ? String(format: "%g", ref.position) : ""
        )
      }
      let primaryName = remote.series.trimmingCharacters(in: .whitespacesAndNewlines)
      if !primaryName.isEmpty && !list.contains(where: { $0.name.caseInsensitiveCompare(primaryName) == .orderedSame }) {
        list.insert(
          Book.Media.Series(
            id: primaryName,
            name: primaryName,
            sequence: remote.seriesIndex > 0 ? String(format: "%g", remote.seriesIndex) : ""
          ),
          at: 0
        )
      }
      mappedSeries = list
    } else if !remote.series.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let primaryName = remote.series.trimmingCharacters(in: .whitespacesAndNewlines)
      mappedSeries = [
        Book.Media.Series(
          id: primaryName,
          name: primaryName,
          sequence: remote.seriesIndex > 0 ? String(format: "%g", remote.seriesIndex) : ""
        )
      ]
    } else {
      mappedSeries = []
    }
    let seriesList: [Book.Media.Series]? = mappedSeries.isEmpty ? nil : mappedSeries

    let authorsList: [Book.Media.Author]? =
      remote.author.isEmpty
      ? nil
      : [Book.Media.Author(id: remote.author, name: remote.author)]

    let splitNarrators = remote.narrator
      .split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    let narratorsList: [String]? = splitNarrators.isEmpty ? nil : splitNarrators

    let trimmedPublished = remote.published.trimmingCharacters(in: .whitespacesAndNewlines)
    let publishedYear: String?
    if trimmedPublished.isEmpty {
      publishedYear = nil
    } else if trimmedPublished.count >= 4 && trimmedPublished.prefix(4).allSatisfy({ $0.isASCII && $0.isNumber }) {
      publishedYear = String(trimmedPublished.prefix(4))
    } else {
      publishedYear = trimmedPublished
    }

    let trimmedFormat = remote.format.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    let trimmedCodec = remote.codec.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    let audioFormat: String?
    if !trimmedFormat.isEmpty && !trimmedCodec.isEmpty && trimmedFormat != trimmedCodec {
      audioFormat = "\(trimmedFormat) · \(trimmedCodec)"
    } else if !trimmedFormat.isEmpty {
      audioFormat = trimmedFormat
    } else if !trimmedCodec.isEmpty {
      audioFormat = trimmedCodec
    } else {
      audioFormat = nil
    }

    let trimmedSubtitle = remote.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedPublisher = remote.publisher.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedLanguage = remote.language.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedDescription = remote.description.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedASIN = remote.asin.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedISBN = remote.isbn.trimmingCharacters(in: .whitespacesAndNewlines)

    let metadata = Book.Media.Metadata(
      title: remote.title.isEmpty ? (remote.relPath as NSString).lastPathComponent : remote.title,
      subtitle: trimmedSubtitle.isEmpty ? nil : trimmedSubtitle,
      authors: authorsList,
      narrators: narratorsList,
      series: seriesList,
      publishedYear: publishedYear,
      publishedDate: trimmedPublished.isEmpty ? nil : trimmedPublished,
      authorName: remote.author.isEmpty ? nil : remote.author,
      narratorName: remote.narrator.isEmpty ? nil : remote.narrator,
      seriesName: remote.series.isEmpty ? nil : remote.series,
      publisher: trimmedPublisher.isEmpty ? nil : trimmedPublisher,
      description: trimmedDescription.isEmpty ? nil : trimmedDescription,
      descriptionPlain: trimmedDescription.isEmpty ? nil : trimmedDescription,
      genres: remote.genres.isEmpty ? nil : remote.genres,
      isbn: trimmedISBN.isEmpty ? nil : trimmedISBN,
      asin: trimmedASIN.isEmpty ? nil : trimmedASIN,
      language: trimmedLanguage.isEmpty ? nil : trimmedLanguage,
      abridged: remote.abridged
    )

    let totalDuration = chaptersResponse?.duration ?? remote.duration
    let effectiveSize = remote.size > 0 ? remote.size : (chaptersResponse?.files.reduce(0) { $0 + $1.size } ?? 0)
    let media = Book.Media(
      metadata: metadata,
      duration: totalDuration,
      size: effectiveSize > 0 ? effectiveSize : nil,
      numTracks: tracks?.count ?? 1,
      chapters: chapters,
      tracks: tracks,
      tags: remote.tags.isEmpty ? nil : remote.tags,
      audioFormat: audioFormat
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

  static func parseISO8601(_ value: String?) -> Date? {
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

    guard let silo = AudioSiloID.decode(bookID) else {
      throw Audiobookshelf.AudiobookshelfError.networkError("Invalid AudioSilo book ID")
    }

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
    cacheLock.withLock {
      guard let existing = audioSiloBooks[bookID] else { return }
      let updatedSeriesName = update.series?.first?.name ?? existing.series
      let updatedSeriesIndex: Double
      if let seqStr = update.series?.first?.sequence, let parsed = Double(seqStr) {
        updatedSeriesIndex = parsed
      } else {
        updatedSeriesIndex = existing.seriesIndex
      }
      audioSiloBooks[bookID] = AudioSiloBook(
        libraryId: existing.libraryId,
        relPath: existing.relPath,
        isFolder: existing.isFolder,
        title: update.title ?? existing.title,
        author: update.authors.map { $0.map(\.name).joined(separator: ", ") } ?? existing.author,
        series: updatedSeriesName,
        seriesIndex: updatedSeriesIndex,
        seriesList: update.series != nil ? [] : existing.seriesList,
        narrator: update.narrators.map { $0.joined(separator: ", ") } ?? existing.narrator,
        duration: existing.duration,
        size: existing.size,
        addedAt: existing.addedAt,
        genres: update.genres ?? existing.genres,
        coverVersion: existing.coverVersion,
        subtitle: update.subtitle ?? existing.subtitle,
        published: update.publishedYear ?? existing.published,
        publisher: update.publisher ?? existing.publisher,
        language: update.language ?? existing.language,
        description: update.description ?? existing.description,
        abridged: existing.abridged,
        tags: existing.tags,
        asin: update.asin ?? existing.asin,
        isbn: update.isbn ?? existing.isbn,
        format: existing.format,
        codec: existing.codec
      )
    }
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

    guard let silo = AudioSiloID.decode(bookID) else {
      throw Audiobookshelf.AudiobookshelfError.networkError("Invalid AudioSilo book ID")
    }

    let request = NetworkRequest<Data>(
      path: "/api/v1/admin/libraries/\(silo.libraryID)/cover",
      method: .put,
      rawBody: imageData,
      query: ["path": silo.relPath],
      headers: ["Content-Type": mimeType],
      timeout: 30
    )
    _ = try await networkService.send(request)
    bumpCachedCoverVersion(for: bookID)
  }

  private func bumpCachedCoverVersion(for bookID: String) {
    cacheLock.withLock {
      guard let existing = audioSiloBooks[bookID] else { return }
      audioSiloBooks[bookID] = AudioSiloBook(
        libraryId: existing.libraryId,
        relPath: existing.relPath,
        isFolder: existing.isFolder,
        title: existing.title,
        author: existing.author,
        series: existing.series,
        seriesIndex: existing.seriesIndex,
        seriesList: existing.seriesList,
        narrator: existing.narrator,
        duration: existing.duration,
        size: existing.size,
        addedAt: existing.addedAt,
        genres: existing.genres,
        coverVersion: UUID().uuidString,
        subtitle: existing.subtitle,
        published: existing.published,
        publisher: existing.publisher,
        language: existing.language,
        description: existing.description,
        abridged: existing.abridged,
        tags: existing.tags,
        asin: existing.asin,
        isbn: existing.isbn,
        format: existing.format,
        codec: existing.codec
      )
    }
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

    guard let silo = AudioSiloID.decode(bookID) else {
      throw Audiobookshelf.AudiobookshelfError.networkError("Invalid AudioSilo book ID")
    }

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
      bumpCachedCoverVersion(for: bookID)
      return
    }

    let (data, response) = try await URLSession.shared.data(from: url)
    let mime = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? "image/jpeg"
    try await updateCover(bookID: bookID, imageData: data, mimeType: mime)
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

    guard let bookID, let silo = AudioSiloID.decode(bookID) else {
      return []
    }

    return try await searchAudioSiloMetadata(
      networkService: networkService,
      libraryID: silo.libraryID,
      relPath: silo.relPath,
      query: title
    )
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
