import Foundation

public final class SeriesService {
  private let audiobookshelf: Audiobookshelf

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  public enum SortBy: String, CaseIterable {
    case name
    case numBooks
    case addedAt
    case lastBookAdded
    case lastBookUpdated
    case totalDuration
    case random

    public var displayTitle: LocalizedStringResource {
      switch self {
      case .name: "Name"
      case .numBooks: "Number of Books"
      case .addedAt: "Date Added"
      case .lastBookAdded: "Last Book Added"
      case .lastBookUpdated: "Last Book Updated"
      case .totalDuration: "Total Duration"
      case .random: "Randomly"
      }
    }
  }

  public func fetch(
    limit: Int,
    page: Int? = nil,
    sortBy: SortBy? = nil,
    ascending: Bool = true,
    filter: String? = nil
  ) async throws -> Page<Series> {
    guard let library = await audiobookshelf.libraries.current else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "No library selected. Please select a library first."
      )
    }

    let allBooks = try await audiobookshelf.books.fetchAll(libraryID: library.id)
    var seriesMap: [String: [Book]] = [:]
    for book in allBooks {
      for s in book.series ?? [] {
        let name = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { continue }
        seriesMap[name, default: []].append(book)
      }
    }

    var allSeries = seriesMap.map { name, books in
      let sortedBooks = books.sorted { lhs, rhs in
        let lhsSeq = lhs.series?
          .first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == name })?
          .sequence ?? ""
        let rhsSeq = rhs.series?
          .first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == name })?
          .sequence ?? ""
        let lhsNum = Double(lhsSeq) ?? .greatestFiniteMagnitude
        let rhsNum = Double(rhsSeq) ?? .greatestFiniteMagnitude
        if lhsNum != rhsNum {
          return lhsNum < rhsNum
        }
        return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
      }
      let totalDuration = sortedBooks.reduce(0) { $0 + $1.duration }
      return Series(
        id: name,
        name: name,
        totalDuration: totalDuration,
        books: sortedBooks
      )
    }

    switch sortBy {
    case .numBooks:
      allSeries.sort { ascending ? $0.books.count < $1.books.count : $0.books.count > $1.books.count }
    case .totalDuration:
      allSeries.sort { ascending ? ($0.totalDuration ?? 0) < ($1.totalDuration ?? 0) : ($0.totalDuration ?? 0) > ($1.totalDuration ?? 0) }
    case .random:
      allSeries.shuffle()
    default:
      allSeries.sort { ascending ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending }
    }

    let pageIndex = page ?? 0
    let start = pageIndex * limit
    let end = min(allSeries.count, start + limit)
    let slice = start < allSeries.count ? Array(allSeries[start..<end]) : []
    return Page(results: slice, total: allSeries.count, page: pageIndex)
  }
}
