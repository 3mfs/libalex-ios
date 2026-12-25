import Combine
import Foundation

@MainActor
public final class CollectionsService {
  private let audiobookshelf: Audiobookshelf
  public let didChange = PassthroughSubject<Void, Never>()

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  private struct AudioSiloCollectionDTO: Decodable {
    let id: Int64
    let name: String
    let description: String?
    let preview: [AudioSiloBook]?
    let createdAt: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
      case id, name, description, preview
      case createdAt = "created_at"
      case updatedAt = "updated_at"
    }
  }

  private struct AudioSiloCollectionListItemDTO: Decodable {
    let book: AudioSiloBook?
  }

  private struct AudioSiloCollectionsResponse: Decodable {
    let collections: [AudioSiloCollectionDTO]
  }

  private struct AudioSiloCollectionResponse: Decodable {
    let collection: AudioSiloCollectionDTO
    let items: [AudioSiloCollectionListItemDTO]?
  }

  private func mapCollection(
    _ dto: AudioSiloCollectionDTO,
    items: [AudioSiloCollectionListItemDTO]? = nil,
    fallbackLibraryID: String = ""
  ) -> Collection {
    let booksSource = items?.compactMap(\.book) ?? dto.preview ?? []
    let books = booksSource.map { siloBook in
      let bookID = AudioSiloID.encode(libraryID: siloBook.libraryId, relPath: siloBook.relPath)
      return audiobookshelf.books.mapAudioSiloBook(siloBook, bookID: bookID, chaptersResponse: nil)
    }
    let libraryID = booksSource.first.map { String($0.libraryId) } ?? fallbackLibraryID
    let createdAt = BooksService.parseISO8601(dto.createdAt) ?? Date(timeIntervalSince1970: 0)
    let updatedAt = BooksService.parseISO8601(dto.updatedAt) ?? createdAt
    return Collection(
      id: String(dto.id),
      name: dto.name,
      libraryID: libraryID,
      description: dto.description,
      books: books,
      lastUpdate: updatedAt,
      createdAt: createdAt
    )
  }

  public func fetch(
    limit: Int? = nil,
    page: Int? = nil
  ) async throws -> Page<Collection> {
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

    let request = NetworkRequest<AudioSiloCollectionsResponse>(
      path: "/api/v1/me/collections",
      method: .get
    )
    let response = try await networkService.send(request)
    let mapped = response.value.collections.map {
      mapCollection($0, fallbackLibraryID: library.id)
    }
    return Page(results: mapped, total: mapped.count, page: page ?? 0)
  }

  public func fetch(id: String) async throws -> Collection {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    let request = NetworkRequest<AudioSiloCollectionResponse>(
      path: "/api/v1/me/collections/\(id)",
      method: .get
    )
    let response = try await networkService.send(request)
    return mapCollection(response.value.collection, items: response.value.items)
  }

  public func removeItems(collectionID: String, items: [String]) async throws -> Collection {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    for item in items {
      guard let silo = AudioSiloID.decode(item) else { continue }
      let request = NetworkRequest<Data>(
        path: "/api/v1/me/collections/\(collectionID)/items",
        method: .delete,
        query: ["library_id": String(silo.libraryID), "path": silo.relPath]
      )
      _ = try await networkService.send(request)
    }

    didChange.send()
    return try await fetch(id: collectionID)
  }

  public func create(name: String, items: [String]) async throws -> Collection {
    struct CreateCollectionRequest: Encodable {
      let name: String
      let description: String
    }

    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    let request = NetworkRequest<AudioSiloCollectionResponse>(
      path: "/api/v1/me/collections",
      method: .post,
      body: CreateCollectionRequest(name: name, description: "")
    )
    let created = try await networkService.send(request).value.collection
    let collectionID = String(created.id)

    if !items.isEmpty {
      return try await addItems(collectionID: collectionID, items: items)
    }

    didChange.send()
    return mapCollection(created)
  }

  public func addItems(collectionID: String, items: [String]) async throws -> Collection {
    struct AddItemRequest: Encodable {
      let libraryId: Int64
      let path: String

      enum CodingKeys: String, CodingKey {
        case libraryId = "library_id"
        case path
      }
    }

    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    var latest: AudioSiloCollectionResponse?
    for item in items {
      guard let silo = AudioSiloID.decode(item) else { continue }
      let request = NetworkRequest<AudioSiloCollectionResponse>(
        path: "/api/v1/me/collections/\(collectionID)/items",
        method: .post,
        body: AddItemRequest(libraryId: silo.libraryID, path: silo.relPath)
      )
      latest = try await networkService.send(request).value
    }

    didChange.send()
    if let latest {
      return mapCollection(latest.collection, items: latest.items)
    }
    return try await fetch(id: collectionID)
  }

  public func update(
    collectionID: String,
    name: String? = nil,
    description: String? = nil,
    items: [String]? = nil
  ) async throws -> Collection {
    struct UpdateCollectionRequest: Encodable {
      let name: String?
      let description: String?
    }

    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    let request = NetworkRequest<AudioSiloCollectionResponse>(
      path: "/api/v1/me/collections/\(collectionID)",
      method: .patch,
      body: UpdateCollectionRequest(name: name, description: description)
    )
    let updated = try await networkService.send(request).value

    if let items {
      struct ItemRef: Encodable {
        let libraryId: Int64
        let path: String

        enum CodingKeys: String, CodingKey {
          case libraryId = "library_id"
          case path
        }
      }
      struct SetItemsRequest: Encodable {
        let items: [ItemRef]
      }
      let refs = items.compactMap { AudioSiloID.decode($0) }
        .map { ItemRef(libraryId: $0.libraryID, path: $0.relPath) }
      let setReq = NetworkRequest<AudioSiloCollectionResponse>(
        path: "/api/v1/me/collections/\(collectionID)/items",
        method: .put,
        body: SetItemsRequest(items: refs)
      )
      let setResp = try await networkService.send(setReq).value
      didChange.send()
      return mapCollection(setResp.collection, items: setResp.items)
    }

    didChange.send()
    return mapCollection(updated.collection, items: updated.items)
  }

  public func delete(collectionID: String) async throws {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    let request = NetworkRequest<Data>(
      path: "/api/v1/me/collections/\(collectionID)",
      method: .delete
    )

    _ = try await networkService.send(request)
    didChange.send()
  }
}
