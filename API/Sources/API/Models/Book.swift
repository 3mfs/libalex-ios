import Foundation

public struct Book: Codable, Sendable {
  public let id: String
  public let libraryID: String
  public let media: Media
  public let addedAt: Date
  public let updatedAt: Date
  public let libraryFiles: [LibraryFile]?
  public let collapsedSeries: CollapsedSeries?

  enum CodingKeys: String, CodingKey {
    case id
    case libraryID = "libraryId"
    case media
    case addedAt
    case updatedAt
    case libraryFiles
    case collapsedSeries
  }

  public init(
    id: String,
    libraryID: String,
    media: Media,
    addedAt: Date,
    updatedAt: Date,
    libraryFiles: [LibraryFile]? = nil,
    collapsedSeries: CollapsedSeries? = nil
  ) {
    self.id = id
    self.libraryID = libraryID
    self.media = media
    self.addedAt = addedAt
    self.updatedAt = updatedAt
    self.libraryFiles = libraryFiles
    self.collapsedSeries = collapsedSeries
  }

  @MainActor
  public func coverURL(raw: Bool = false) -> URL? {
    guard let serverURL = Audiobookshelf.shared.serverURL else { return nil }
    if let silo = AudioSiloID.decode(id) {
      let baseURL = serverURL.appendingPathComponent("api/v1/libraries/\(silo.libraryID)/cover")
      var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
      var items = [URLQueryItem(name: "path", value: silo.relPath)]
      let ts = Int(updatedAt.timeIntervalSince1970 * 1000)
      if ts > 0 {
        items.append(URLQueryItem(name: "ts", value: String(ts)))
      }
      components?.queryItems = items
      return (components?.url ?? baseURL).audioSiloCoverURL(raw: raw)
    }

    var url = serverURL.appendingPathComponent("api/items/\(id)/cover")
    url.append(queryItems: [URLQueryItem(name: "ts", value: String(Int(updatedAt.timeIntervalSince1970 * 1000)))])

    #if os(watchOS)
    url.append(queryItems: [URLQueryItem(name: "format", value: "jpeg")])
    #else
    if raw {
      url.append(queryItems: [URLQueryItem(name: "raw", value: "1")])
    }
    #endif

    return url
  }

  @MainActor
  public var ebookURL: URL? {
    guard let serverURL = Audiobookshelf.shared.serverURL else { return nil }
    return serverURL.appendingPathComponent("api/items/\(id)/ebook")
  }
}

extension Book {
  public var title: String { media.metadata.title }
  public var titleIgnorePrefix: String { media.metadata.titleIgnorePrefix }
  public var authorName: String? { media.metadata.authorName }
  public var publishedYear: String? { media.metadata.publishedYear }
  public var publisher: String? { media.metadata.publisher }
  public var description: String? { media.metadata.description }
  public var descriptionPlain: String? { media.metadata.descriptionPlain }
  public var genres: [String]? { media.metadata.genres }
  public var series: [Media.Series]? { media.metadata.series }
  public var duration: Double { media.duration ?? 0 }
  public var size: Int64? { media.size }
  public var chapters: [Media.Chapter]? { media.chapters }
  public var tracks: [AudioTrack]? { media.tracks }
  public var tags: [String]? { media.tags }

  public struct MediaType: OptionSet, Sendable {
    public let rawValue: Int

    public static let audiobook = MediaType(rawValue: 1 << 0)
    public static let ebook = MediaType(rawValue: 1 << 1)

    public init(rawValue: Int) {
      self.rawValue = rawValue
    }
  }

  public var mediaType: MediaType {
    var types: MediaType = []
    if let numTracks = media.numTracks ?? tracks?.count, numTracks > 0 {
      types.insert(.audiobook)
    } else if duration > 0 {
      types.insert(.audiobook)
    }
    if media.ebookFile != nil || media.ebookFormat != nil {
      types.insert(.ebook)
    }
    return types
  }
}

extension Book {
  public struct LibraryFile: Codable, Sendable {
    public let ino: String
    public let metadata: Metadata
    public let addedAt: Date
    public let updatedAt: Date
    public let fileType: FileType?

    public struct Metadata: Codable, Sendable {
      public let filename: String
      public let ext: String
      public let path: String
      public let relPath: String
      public let size: Int64
      public let birthtimeMs: Int64
    }
  }

  public struct Media: Codable, Sendable {
    public let metadata: Metadata
    public let duration: Double?
    public let size: Int64?
    public let numTracks: Int?
    public let chapters: [Chapter]?
    public let tracks: [AudioTrack]?
    public let tags: [String]?
    public let ebookFile: LibraryFile?
    public let ebookFormat: String?
    public let audioFormat: String?

    public init(
      metadata: Metadata,
      duration: Double? = nil,
      size: Int64? = nil,
      numTracks: Int? = nil,
      chapters: [Chapter]? = nil,
      tracks: [AudioTrack]? = nil,
      tags: [String]? = nil,
      ebookFile: LibraryFile? = nil,
      ebookFormat: String? = nil,
      audioFormat: String? = nil
    ) {
      self.metadata = metadata
      self.duration = duration
      self.size = size
      self.numTracks = numTracks
      self.chapters = chapters
      self.tracks = tracks
      self.tags = tags
      self.ebookFile = ebookFile
      self.ebookFormat = ebookFormat
      self.audioFormat = audioFormat
    }

    public struct Metadata: Sendable {
      public let title: String
      public let titleIgnorePrefix: String
      public let subtitle: String?
      public let authors: [Author]?
      public let narrators: [String]?
      public let series: [Series]?
      public let publishedYear: String?
      public let publishedDate: String?
      public let authorName: String?
      public let narratorName: String?
      public let seriesName: String?
      public let publisher: String?
      public let description: String?
      public let descriptionPlain: String?
      public let genres: [String]?
      public let isbn: String?
      public let asin: String?
      public let language: String?
      public let explicit: Bool?
      public let abridged: Bool?

      public init(
        title: String,
        titleIgnorePrefix: String? = nil,
        subtitle: String? = nil,
        authors: [Author]? = nil,
        narrators: [String]? = nil,
        series: [Series]? = nil,
        publishedYear: String? = nil,
        publishedDate: String? = nil,
        authorName: String? = nil,
        narratorName: String? = nil,
        seriesName: String? = nil,
        publisher: String? = nil,
        description: String? = nil,
        descriptionPlain: String? = nil,
        genres: [String]? = nil,
        isbn: String? = nil,
        asin: String? = nil,
        language: String? = nil,
        explicit: Bool? = nil,
        abridged: Bool? = nil
      ) {
        self.title = title
        self.titleIgnorePrefix = titleIgnorePrefix ?? title
        self.subtitle = subtitle
        self.authors = authors
        self.narrators = narrators
        self.series = series
        self.publishedYear = publishedYear
        self.publishedDate = publishedDate
        self.authorName = authorName
        self.narratorName = narratorName
        self.seriesName = seriesName
        self.publisher = publisher
        self.description = description
        self.descriptionPlain = descriptionPlain
        self.genres = genres
        self.isbn = isbn
        self.asin = asin
        self.language = language
        self.explicit = explicit
        self.abridged = abridged
      }
    }

    public struct Author: Codable, Sendable {
      public let id: String
      public let name: String
    }

    public struct Series: Sendable {
      public let id: String
      public let name: String
      public let sequence: String

      public init(id: String, name: String, sequence: String) {
        self.id = id
        self.name = name
        self.sequence = sequence
      }
    }

    public struct Chapter: Codable, Sendable {
      public let id: Int
      public let start: Double
      public let end: Double
      public let title: String

      public init(id: Int, start: Double, end: Double, title: String) {
        self.id = id
        self.start = start
        self.end = end
        self.title = title
      }
    }

  }

  public struct CollapsedSeries: Codable, Sendable {
    public let id: String
    public let name: String
    public let nameIgnorePrefix: String?
    public let sequence: String?
    public let numBooks: Int
    public let libraryItemIds: [String]

    public init(
      id: String,
      name: String,
      nameIgnorePrefix: String? = nil,
      sequence: String? = nil,
      numBooks: Int,
      libraryItemIds: [String]
    ) {
      self.id = id
      self.name = name
      self.nameIgnorePrefix = nameIgnorePrefix
      self.sequence = sequence
      self.numBooks = numBooks
      self.libraryItemIds = libraryItemIds
    }

    @MainActor
    public func coverURLs(limit: Int = 3) -> [URL] {
      guard let serverURL = Audiobookshelf.shared.serverURL else { return [] }
      return libraryItemIds.prefix(limit).map { itemID in
        if let silo = AudioSiloID.decode(itemID) {
          let baseURL = serverURL.appendingPathComponent("api/v1/libraries/\(silo.libraryID)/cover")
          var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
          var items = [URLQueryItem(name: "path", value: silo.relPath)]
          if let cached = Audiobookshelf.shared.books.cachedBook(id: itemID) {
            let ts = Int(cached.updatedAt.timeIntervalSince1970 * 1000)
            if ts > 0 {
              items.append(URLQueryItem(name: "ts", value: String(ts)))
            }
          }
          components?.queryItems = items
          return (components?.url ?? baseURL).audioSiloCoverURL(raw: false)
        }
        return serverURL.appendingPathComponent("api/items/\(itemID)/cover")
      }
    }
  }
}

extension Book.LibraryFile {
  public enum FileType: String, Codable, Sendable {
    case image
    case audio
    case ebook
    case text
    case metadata
    case unknown

    public init(from decoder: Decoder) throws {
      let container = try decoder.singleValueContainer()
      let raw = try container.decode(RawValue.self)
      self = Self(rawValue: raw) ?? .unknown
    }
  }
}

extension Book.Media.Metadata: Codable {
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    title = try container.decode(String.self, forKey: .title)
    titleIgnorePrefix = try container.decodeIfPresent(String.self, forKey: .titleIgnorePrefix) ?? title
    subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
    authors = try container.decodeIfPresent([Book.Media.Author].self, forKey: .authors)
    narrators = try container.decodeIfPresent([String].self, forKey: .narrators)
    publishedYear = try container.decodeIfPresent(String.self, forKey: .publishedYear)
    publishedDate = try container.decodeIfPresent(String.self, forKey: .publishedDate)
    authorName = try container.decodeIfPresent(String.self, forKey: .authorName)
    narratorName = try container.decodeIfPresent(String.self, forKey: .narratorName)
    seriesName = try container.decodeIfPresent(String.self, forKey: .seriesName)
    publisher = try container.decodeIfPresent(String.self, forKey: .publisher)
    description = try container.decodeIfPresent(String.self, forKey: .description)
    descriptionPlain = try container.decodeIfPresent(String.self, forKey: .descriptionPlain)
    genres = try container.decodeIfPresent([String].self, forKey: .genres)
    isbn = try container.decodeIfPresent(String.self, forKey: .isbn)
    asin = try container.decodeIfPresent(String.self, forKey: .asin)
    language = try container.decodeIfPresent(String.self, forKey: .language)
    explicit = try container.decodeIfPresent(Bool.self, forKey: .explicit)
    abridged = try container.decodeIfPresent(Bool.self, forKey: .abridged)

    if let seriesArray = try? container.decode([Book.Media.Series].self, forKey: .series) {
      series = seriesArray
    } else if let singleSeries = try? container.decode(Book.Media.Series.self, forKey: .series) {
      series = [singleSeries]
    } else {
      series = nil
    }
  }
}

extension Book.Media.Series: Codable {
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    name = try container.decode(String.self, forKey: .name)
    sequence = try container.decodeIfPresent(String.self, forKey: .sequence) ?? ""
  }
}
