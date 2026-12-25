import Foundation

public final class BookmarksService {
  private let audiobookshelf: Audiobookshelf

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  public func create(bookID: String, title: String, time: Int) async throws -> User.Bookmark {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    struct CreateRequest: Codable {
      let title: String
      let time: Int
    }

    guard let silo = AudioSiloID.decode(bookID) else {
      throw Audiobookshelf.AudiobookshelfError.networkError("Invalid AudioSilo book ID")
    }

    let request = NetworkRequest<AudioSiloBookmarkDTO>(
      path: "/api/v1/libraries/\(silo.libraryID)/bookmarks",
      method: .post,
      body: CreateRequest(title: title, time: time),
      query: ["path": silo.relPath]
    )
    let response = try await networkService.send(request)
    return response.value.toUserBookmark()
  }

  public func delete(bookID: String, time: Int) async throws {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    guard let silo = AudioSiloID.decode(bookID) else { return }

    let request = NetworkRequest<Data>(
      path: "/api/v1/libraries/\(silo.libraryID)/bookmarks",
      method: .delete,
      query: ["path": silo.relPath, "time": String(time)]
    )
    _ = try await networkService.send(request)
  }

  public func update(bookmark: User.Bookmark) async throws -> User.Bookmark {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    guard let silo = AudioSiloID.decode(bookmark.bookID) else {
      throw Audiobookshelf.AudiobookshelfError.networkError("Invalid AudioSilo book ID")
    }

    struct UpdateRequest: Codable {
      let time: Int
      let title: String
    }
    let request = NetworkRequest<AudioSiloBookmarkDTO>(
      path: "/api/v1/libraries/\(silo.libraryID)/bookmarks",
      method: .patch,
      body: UpdateRequest(time: Int(bookmark.time), title: bookmark.title),
      query: ["path": silo.relPath]
    )
    let response = try await networkService.send(request)
    return response.value.toUserBookmark()
  }

  public func fetchAudioSiloBookmarks() async throws -> [User.Bookmark] {
    guard let server = await audiobookshelf.authentication.server else { return [] }

    let activeURL = await server.activeURL
    let sidecarService = NetworkService(baseURL: activeURL) {
      let credentials = try? await server.freshToken
      var headers = await server.customHeaders
      if let credentials {
        headers["Authorization"] = credentials.bearer
      }
      return headers
    }

    let request = NetworkRequest<AudioSiloBookmarksListDTO>(
      path: "/api/v1/me/bookmarks",
      method: .get
    )
    let response = try await sidecarService.send(request)
    return response.value.bookmarks.map { $0.toUserBookmark() }
  }
}

private struct AudioSiloBookmarksListDTO: Decodable {
  let bookmarks: [AudioSiloBookmarkDTO]

  enum CodingKeys: String, CodingKey {
    case bookmarks
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    bookmarks = try c.decodeIfPresent([AudioSiloBookmarkDTO].self, forKey: .bookmarks) ?? []
  }
}

private struct AudioSiloBookmarkDTO: Decodable {
  let libraryId: Int64
  let path: String
  let time: Int
  let title: String
  let createdAt: Int64

  enum CodingKeys: String, CodingKey {
    case libraryId = "library_id"
    case path
    case time
    case title
    case createdAt = "created_at"
  }

  func toUserBookmark() -> User.Bookmark {
    User.Bookmark(
      bookID: AudioSiloID.encode(libraryID: libraryId, relPath: path),
      time: Double(time),
      title: title,
      createdAt: createdAt
    )
  }
}
