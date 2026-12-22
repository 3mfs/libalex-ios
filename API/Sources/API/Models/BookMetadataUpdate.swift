import Foundation

public struct BookMetadataUpdate: Encodable, Sendable {
  public struct AuthorInput: Encodable, Sendable {
    public let id: String?
    public let name: String

    public init(id: String? = nil, name: String) {
      self.id = id
      self.name = name
    }
  }

  public struct SeriesInput: Encodable, Sendable {
    public let id: String?
    public let name: String
    public let sequence: String?

    public init(id: String? = nil, name: String, sequence: String? = nil) {
      self.id = id
      self.name = name
      self.sequence = sequence
    }
  }

  public let title: String?
  public let subtitle: String?
  public let authors: [AuthorInput]?
  public let narrators: [String]?
  public let series: [SeriesInput]?
  public let genres: [String]?
  public let publisher: String?
  public let publishedYear: String?
  public let isbn: String?
  public let asin: String?
  public let language: String?
  public let description: String?

  public init(
    title: String? = nil,
    subtitle: String? = nil,
    authors: [AuthorInput]? = nil,
    narrators: [String]? = nil,
    series: [SeriesInput]? = nil,
    genres: [String]? = nil,
    publisher: String? = nil,
    publishedYear: String? = nil,
    isbn: String? = nil,
    asin: String? = nil,
    language: String? = nil,
    description: String? = nil
  ) {
    self.title = title
    self.subtitle = subtitle
    self.authors = authors
    self.narrators = narrators
    self.series = series
    self.genres = genres
    self.publisher = publisher
    self.publishedYear = publishedYear
    self.isbn = isbn
    self.asin = asin
    self.language = language
    self.description = description
  }
}

public struct BookMetadataSearchResult: Decodable, Sendable, Identifiable {
  public struct SeriesItem: Decodable, Sendable {
    public let series: String?
    public let sequence: String?
  }

  public let id = UUID()
  public let title: String?
  public let subtitle: String?
  public let author: String?
  public let narrator: String?
  public let publisher: String?
  public let publishedYear: String?
  public let description: String?
  public let genres: [String]?
  public let isbn: String?
  public let asin: String?
  public let language: String?
  public let cover: String?
  public let series: [SeriesItem]?

  enum CodingKeys: String, CodingKey {
    case title
    case subtitle
    case author
    case narrator
    case publisher
    case publishedYear
    case description
    case genres
    case isbn
    case asin
    case language
    case cover
    case series
  }
}
