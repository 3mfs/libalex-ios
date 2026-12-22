import Foundation

public final class SearchService {
  private let audiobookshelf: Audiobookshelf

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  public func search(query: String, limit: Int = 100) async throws -> SearchResponse {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    guard let library = await audiobookshelf.libraries.current else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "No library selected. Please select a library first."
      )
    }

    if await audiobookshelf.authentication.server?.kind == .audioSilo {
      let page = try await audiobookshelf.books.fetch(limit: 200, page: 0, libraryID: library.id)
      let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
      let matches = page.results.filter { book in
        guard !needle.isEmpty else { return true }
        return book.title.localizedCaseInsensitiveContains(needle)
          || (book.authorName?.localizedCaseInsensitiveContains(needle) == true)
          || (book.media.metadata.seriesName?.localizedCaseInsensitiveContains(needle) == true)
          || (book.media.metadata.narratorName?.localizedCaseInsensitiveContains(needle) == true)
          || (book.genres?.contains(where: { $0.localizedCaseInsensitiveContains(needle) }) == true)
      }
      return SearchResponse(book: matches.prefix(limit).map { SearchResponse.SearchBook(libraryItem: $0) })
    }

    let request = NetworkRequest<SearchResponse>(
      path: "/api/libraries/\(library.id)/search",
      method: .get,
      query: ["q": query, "limit": String(limit)]
    )

    let response = try await networkService.send(request)
    return response.value
  }
}
