import Foundation

public struct Author: Codable, Sendable {
  public let id: String
  public let name: String
  public let lastFirst: String?
  public let description: String?
  public let addedAt: Date?
  public let updatedAt: Date?
  public let numBooks: Int?
  public let imagePath: String?

  public init(
    id: String,
    name: String,
    lastFirst: String? = nil,
    description: String? = nil,
    addedAt: Date? = nil,
    updatedAt: Date? = nil,
    numBooks: Int? = nil,
    imagePath: String? = nil
  ) {
    self.id = id
    self.name = name
    self.lastFirst = lastFirst
    self.description = description
    self.addedAt = addedAt
    self.updatedAt = updatedAt
    self.numBooks = numBooks
    self.imagePath = imagePath
  }

  @MainActor
  public var imageURL: URL? {
    guard imagePath != nil, let serverURL = Audiobookshelf.shared.serverURL else { return nil }
    return serverURL.appendingPathComponent("api/authors/\(id)/image")
  }
}
