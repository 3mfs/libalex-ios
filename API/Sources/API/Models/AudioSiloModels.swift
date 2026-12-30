import Foundation

public enum ServerKind: String, Codable, Sendable {
  case audiobookshelf
  case audioSilo
}

public enum AudioSiloID {
  private static let prefix = "silo_"

  public static func encode(libraryID: Int64, relPath: String) -> String {
    let encodedPath = Data(relPath.utf8)
      .base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
    return "\(prefix)\(libraryID)_\(encodedPath)"
  }

  public static func decode(_ bookID: String) -> (libraryID: Int64, relPath: String)? {
    guard bookID.hasPrefix(prefix) else { return nil }
    let remainder = bookID.dropFirst(prefix.count)
    guard let separatorIndex = remainder.firstIndex(of: "_"),
      let libraryID = Int64(remainder[..<separatorIndex])
    else { return nil }

    let encodedPart = String(remainder[remainder.index(after: separatorIndex)...])
    var base64 = encodedPart
      .replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    let padding = (4 - (base64.count % 4)) % 4
    if padding > 0 {
      base64 += String(repeating: "=", count: padding)
    }

    guard let data = Data(base64Encoded: base64),
      let relPath = String(data: data, encoding: .utf8)
    else { return nil }

    return (libraryID, relPath)
  }

  public static func isAudioSilo(_ bookID: String) -> Bool {
    bookID.hasPrefix(prefix)
  }
}

public struct AudioSiloServerInfo: Codable, Sendable {
  public let name: String
  public let serverId: String
  public let version: String
  public let api: String
  public let auth: AuthMethods?

  public struct AuthMethods: Codable, Sendable {
    public let methods: [String]
  }

  enum CodingKeys: String, CodingKey {
    case name
    case serverId = "server_id"
    case version
    case api
    case auth
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
    serverId = try c.decodeIfPresent(String.self, forKey: .serverId) ?? ""
    version = try c.decodeIfPresent(String.self, forKey: .version) ?? ""
    api = try c.decodeIfPresent(String.self, forKey: .api) ?? ""
    auth = try c.decodeIfPresent(AuthMethods.self, forKey: .auth)
  }
}

struct AudioSiloLoginRequest: Encodable {
  let username: String
  let password: String
  let deviceName: String
  let deviceId: String

  enum CodingKeys: String, CodingKey {
    case username
    case password
    case deviceName = "device_name"
    case deviceId = "device_id"
  }
}

struct AudioSiloLoginResponse: Decodable {
  let token: String
  let user: User
  let serverId: String

  struct User: Decodable {
    let id: Int64
    let username: String
  }

  enum CodingKeys: String, CodingKey {
    case token
    case user
    case serverId = "server_id"
  }
}

struct AudioSiloLibrariesResponse: Decodable {
  let libraries: [AudioSiloLibrary]
}

struct AudioSiloLibrary: Decodable {
  let id: Int64
  let name: String
  let kind: String
  let sortOrder: Int

  enum CodingKeys: String, CodingKey {
    case id
    case name
    case kind
    case sortOrder = "sort_order"
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(Int64.self, forKey: .id)
    name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
    kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "books"
    sortOrder = try c.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
  }
}

struct AudioSiloBooksPage: Decodable {
  let books: [AudioSiloBook]
  let nextCursor: String?

  enum CodingKeys: String, CodingKey {
    case books
    case nextCursor = "next_cursor"
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    books = try c.decodeIfPresent([AudioSiloBook].self, forKey: .books) ?? []
    nextCursor = try c.decodeIfPresent(String.self, forKey: .nextCursor)
  }
}

struct AudioSiloSeriesRef: Decodable {
  let name: String
  let position: Double
  let positionEnd: Double?

  enum CodingKeys: String, CodingKey {
    case name
    case position
    case positionEnd = "position_end"
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
    position = try c.decodeIfPresent(Double.self, forKey: .position) ?? 0
    positionEnd = try c.decodeIfPresent(Double.self, forKey: .positionEnd)
  }
}

struct AudioSiloBook: Decodable {
  let libraryId: Int64
  let relPath: String
  let isFolder: Bool
  let title: String
  let author: String
  let series: String
  let seriesIndex: Double
  let seriesList: [AudioSiloSeriesRef]
  let narrator: String
  let duration: Double
  let size: Int64
  let addedAt: String?
  let genres: [String]
  let coverVersion: String?
  let subtitle: String
  let published: String
  let publisher: String
  let language: String
  let description: String
  let abridged: Bool?
  let tags: [String]
  let asin: String
  let isbn: String
  let format: String
  let codec: String

  init(
    libraryId: Int64,
    relPath: String,
    isFolder: Bool,
    title: String,
    author: String,
    series: String,
    seriesIndex: Double,
    seriesList: [AudioSiloSeriesRef] = [],
    narrator: String,
    duration: Double,
    size: Int64,
    addedAt: String?,
    genres: [String],
    coverVersion: String?,
    subtitle: String = "",
    published: String = "",
    publisher: String = "",
    language: String = "",
    description: String = "",
    abridged: Bool? = nil,
    tags: [String] = [],
    asin: String = "",
    isbn: String = "",
    format: String = "",
    codec: String = ""
  ) {
    self.libraryId = libraryId
    self.relPath = relPath
    self.isFolder = isFolder
    self.title = title
    self.author = author
    self.series = series
    self.seriesIndex = seriesIndex
    self.seriesList = seriesList
    self.narrator = narrator
    self.duration = duration
    self.size = size
    self.addedAt = addedAt
    self.genres = genres
    self.coverVersion = coverVersion
    self.subtitle = subtitle
    self.published = published
    self.publisher = publisher
    self.language = language
    self.description = description
    self.abridged = abridged
    self.tags = tags
    self.asin = asin
    self.isbn = isbn
    self.format = format
    self.codec = codec
  }

  enum CodingKeys: String, CodingKey {
    case libraryId = "library_id"
    case relPath = "rel_path"
    case isFolder = "is_folder"
    case title
    case author
    case series
    case seriesIndex = "series_index"
    case seriesList = "series_list"
    case narrator
    case duration
    case size
    case addedAt = "added_at"
    case genres
    case coverVersion = "cover_version"
    case subtitle
    case published
    case publisher
    case language
    case description
    case abridged
    case tags
    case asin
    case isbn
    case format
    case codec
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    libraryId = try c.decode(Int64.self, forKey: .libraryId)
    relPath = try c.decode(String.self, forKey: .relPath)
    isFolder = try c.decodeIfPresent(Bool.self, forKey: .isFolder) ?? false
    title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
    author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
    series = try c.decodeIfPresent(String.self, forKey: .series) ?? ""
    seriesIndex = try c.decodeIfPresent(Double.self, forKey: .seriesIndex) ?? 0
    seriesList = try c.decodeIfPresent([AudioSiloSeriesRef].self, forKey: .seriesList) ?? []
    narrator = try c.decodeIfPresent(String.self, forKey: .narrator) ?? ""
    duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
    size = try c.decodeIfPresent(Int64.self, forKey: .size) ?? 0
    addedAt = try c.decodeIfPresent(String.self, forKey: .addedAt)
    genres = try c.decodeIfPresent([String].self, forKey: .genres) ?? []
    coverVersion = try c.decodeIfPresent(String.self, forKey: .coverVersion)
    subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
    published = try c.decodeIfPresent(String.self, forKey: .published) ?? ""
    publisher = try c.decodeIfPresent(String.self, forKey: .publisher) ?? ""
    language = try c.decodeIfPresent(String.self, forKey: .language) ?? ""
    description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
    abridged = try c.decodeIfPresent(Bool.self, forKey: .abridged)
    tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
    asin = try c.decodeIfPresent(String.self, forKey: .asin) ?? ""
    isbn = try c.decodeIfPresent(String.self, forKey: .isbn) ?? ""
    format = try c.decodeIfPresent(String.self, forKey: .format) ?? ""
    codec = try c.decodeIfPresent(String.self, forKey: .codec) ?? ""
  }
}

struct AudioSiloChaptersResponse: Decodable {
  let libraryId: Int64
  let path: String
  let duration: Double
  let files: [AudioSiloBookFile]
  let chapters: [AudioSiloChapter]

  enum CodingKeys: String, CodingKey {
    case libraryId = "library_id"
    case path
    case duration
    case files
    case chapters
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    libraryId = try c.decode(Int64.self, forKey: .libraryId)
    path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
    duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
    files = try c.decodeIfPresent([AudioSiloBookFile].self, forKey: .files) ?? []
    chapters = try c.decodeIfPresent([AudioSiloChapter].self, forKey: .chapters) ?? []
  }
}

struct AudioSiloBookFile: Decodable {
  let relPath: String
  let seq: Int
  let duration: Double
  let size: Int64

  enum CodingKeys: String, CodingKey {
    case relPath = "rel_path"
    case seq
    case duration
    case size
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    relPath = try c.decode(String.self, forKey: .relPath)
    seq = try c.decodeIfPresent(Int.self, forKey: .seq) ?? 0
    duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
    size = try c.decodeIfPresent(Int64.self, forKey: .size) ?? 0
  }
}

struct AudioSiloChapter: Decodable {
  let index: Int
  let title: String
  let fileIndex: Int
  let filePath: String
  let start: Double
  let end: Double
  let bookOffset: Double

  enum CodingKeys: String, CodingKey {
    case index
    case title
    case fileIndex = "file_index"
    case filePath = "file_path"
    case start
    case end
    case bookOffset = "book_offset"
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 0
    title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
    fileIndex = try c.decodeIfPresent(Int.self, forKey: .fileIndex) ?? 0
    filePath = try c.decodeIfPresent(String.self, forKey: .filePath) ?? ""
    start = try c.decodeIfPresent(Double.self, forKey: .start) ?? 0
    end = try c.decodeIfPresent(Double.self, forKey: .end) ?? 0
    bookOffset = try c.decodeIfPresent(Double.self, forKey: .bookOffset) ?? 0
  }
}

struct AudioSiloProgressListResponse: Decodable {
  let progress: [AudioSiloProgress]

  enum CodingKeys: String, CodingKey {
    case progress
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    progress = try c.decodeIfPresent([AudioSiloProgress].self, forKey: .progress) ?? []
  }
}

struct AudioSiloProgress: Decodable {
  let libraryId: Int64
  let path: String
  let position: Double
  let duration: Double
  let finished: Bool
  let playbackSpeed: Double
  let updatedAt: String

  enum CodingKeys: String, CodingKey {
    case libraryId = "library_id"
    case path
    case position
    case duration
    case finished
    case playbackSpeed = "playback_speed"
    case updatedAt = "updated_at"
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    libraryId = try c.decode(Int64.self, forKey: .libraryId)
    path = try c.decode(String.self, forKey: .path)
    position = try c.decodeIfPresent(Double.self, forKey: .position) ?? 0
    duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
    finished = try c.decodeIfPresent(Bool.self, forKey: .finished) ?? false
    playbackSpeed = try c.decodeIfPresent(Double.self, forKey: .playbackSpeed) ?? 1.0
    updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
  }
}

struct AudioSiloProgressPutRequest: Encodable {
  let position: Double
  let duration: Double
  let finished: Bool
  let playbackSpeed: Double
  let updatedAt: String

  enum CodingKeys: String, CodingKey {
    case position
    case duration
    case finished
    case playbackSpeed = "playback_speed"
    case updatedAt = "updated_at"
  }
}
