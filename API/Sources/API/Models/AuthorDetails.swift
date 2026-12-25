import Foundation

public struct AuthorDetails: Codable, Sendable {
  public let id: String
  public let asin: String?
  public let name: String
  public let description: String?
  public let imagePath: String?
  public let libraryID: String
  public let addedAt: Date
  public let updatedAt: Date
  public let series: [SeriesWithItems]
  public let libraryItems: [Book]

  @MainActor
  public var imageURL: URL? {
    guard imagePath != nil, let serverURL = Audiobookshelf.shared.serverURL else { return nil }
    return serverURL.appendingPathComponent("api/authors/\(id)/image")
  }

  public struct SeriesWithItems: Codable, Sendable {
    public let id: String
    public let name: String
    public let items: [Book]

    public init(id: String, name: String, items: [Book]) {
      self.id = id
      self.name = name
      self.items = items
    }
  }

  public init(
    id: String,
    asin: String? = nil,
    name: String,
    description: String? = nil,
    imagePath: String? = nil,
    libraryID: String,
    addedAt: Date = Date(),
    updatedAt: Date = Date(),
    series: [SeriesWithItems] = [],
    libraryItems: [Book] = []
  ) {
    self.id = id
    self.asin = asin
    self.name = name
    self.description = description
    self.imagePath = imagePath
    self.libraryID = libraryID
    self.addedAt = addedAt
    self.updatedAt = updatedAt
    self.series = series
    self.libraryItems = libraryItems
  }

  private enum CodingKeys: String, CodingKey {
    case id
    case asin
    case name
    case description
    case imagePath
    case libraryID = "libraryId"
    case addedAt
    case updatedAt
    case series
    case libraryItems
  }
}
