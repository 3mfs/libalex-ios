import Foundation

public final class AuthorsService {
  private let audiobookshelf: Audiobookshelf

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  public enum SortBy: String, CaseIterable, Hashable {
    case name
    case lastFirst
    case numBooks
    case addedAt
    case updatedAt
  }

  public func fetch(
    limit: Int? = nil,
    page: Int? = nil,
    sortBy: SortBy? = nil,
    ascending: Bool = true
  ) async throws -> Page<Author> {
    guard let library = await audiobookshelf.libraries.current else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "No library selected. Please select a library first."
      )
    }

    let booksPage = try await audiobookshelf.books.fetch(limit: 500, page: 0, libraryID: library.id)
    var counts: [String: Int] = [:]
    for book in booksPage.results {
      for author in book.media.metadata.authors ?? [] {
        let trimmed = author.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { continue }
        counts[trimmed, default: 0] += 1
      }
    }

    var authors = counts.map { name, count in
      Author(id: name, name: name, numBooks: count)
    }

    switch sortBy {
    case .numBooks:
      authors.sort { ascending ? ($0.numBooks ?? 0) < ($1.numBooks ?? 0) : ($0.numBooks ?? 0) > ($1.numBooks ?? 0) }
    default:
      authors.sort { ascending ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending }
    }

    let pageSize = limit ?? authors.count
    let pageIndex = page ?? 0
    let start = pageIndex * pageSize
    let end = min(authors.count, start + pageSize)
    let slice = start < authors.count ? Array(authors[start..<end]) : []
    return Page(results: slice, total: authors.count, page: pageIndex)
  }

  public func fetchDetails(authorID: String) async throws -> AuthorDetails {
    guard let library = await audiobookshelf.libraries.current else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "No library selected. Please select a library first."
      )
    }

    let booksPage = try await audiobookshelf.books.fetch(limit: 500, page: 0, libraryID: library.id)
    let matching = booksPage.results.filter { book in
      (book.media.metadata.authors ?? []).contains {
        $0.name.caseInsensitiveCompare(authorID) == .orderedSame || $0.id == authorID
      }
    }

    var seriesMap: [String: [Book]] = [:]
    for book in matching {
      for series in book.series ?? [] {
        seriesMap[series.name, default: []].append(book)
      }
    }
    let seriesList = seriesMap.keys.sorted().map { name in
      AuthorDetails.SeriesWithItems(id: name, name: name, items: seriesMap[name] ?? [])
    }

    return AuthorDetails(
      id: authorID,
      name: authorID,
      libraryID: library.id,
      series: seriesList,
      libraryItems: matching
    )
  }
}
