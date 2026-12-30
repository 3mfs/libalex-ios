import API
import Models
import SwiftUI

final class SeriesCardModel: SeriesCard.Model {
  private let bookIDs: [String]

  init(series: API.Series, sortingIgnorePrefix: Bool = false) {
    let bookIDs = series.books.map(\.id)
    let bookProgress = bookIDs.map { MediaProgress.progress(for: $0) }
    let bookDurations = series.books.map { max($0.duration, 1) }
    let progress = Self.weightedProgress(progress: bookProgress, durations: bookDurations)

    let orderedBooks: [Book]
    if let frontIndex =
      series.books.indices.first(where: { bookProgress[$0] > 0 && bookProgress[$0] < 1 })
      ?? series.books.indices.first(where: { bookProgress[$0] < 1 })
    {
      let front = series.books[frontIndex]
      orderedBooks = [front] + series.books.enumerated().compactMap { $0.offset == frontIndex ? nil : $0.element }
    } else {
      orderedBooks = series.books
    }

    let bookCovers = orderedBooks.prefix(10).map { book in
      Cover.Model(
        url: book.coverURL(),
        title: book.title,
        author: book.authorName
      )
    }

    let title: String
    if sortingIgnorePrefix {
      title = series.nameIgnorePrefix ?? series.name
    } else {
      title = series.name
    }

    self.bookIDs = bookIDs

    super.init(
      id: series.id,
      title: title,
      bookCount: series.books.count,
      bookCovers: Array(bookCovers),
      progress: progress,
      bookProgress: bookProgress,
      bookDurations: bookDurations
    )
  }

  init(_ collapsedSeries: Book.CollapsedSeries, sortingIgnorePrefix: Bool = false) {
    let bookIDs = collapsedSeries.libraryItemIds
    let bookProgress = bookIDs.map { MediaProgress.progress(for: $0) }
    let cachedBooks = bookIDs.map { Audiobookshelf.shared.books.cachedBook(id: $0) }
    let hasAllDurations = cachedBooks.allSatisfy { ($0?.duration ?? 0) > 0 }
    let bookDurations = hasAllDurations ? cachedBooks.map { max($0?.duration ?? 1, 1) } : []
    let progress = Self.weightedProgress(progress: bookProgress, durations: bookDurations)

    let orderedIndices: [Int]
    if let frontIndex =
      bookIDs.indices.first(where: { bookProgress[$0] > 0 && bookProgress[$0] < 1 })
      ?? bookIDs.indices.first(where: { bookProgress[$0] < 1 })
    {
      orderedIndices = [frontIndex] + bookIDs.indices.filter { $0 != frontIndex }
    } else {
      orderedIndices = Array(bookIDs.indices)
    }

    let orderedIDs = orderedIndices.map { bookIDs[$0] }
    let reorderedSeries = Book.CollapsedSeries(
      id: collapsedSeries.id,
      name: collapsedSeries.name,
      nameIgnorePrefix: collapsedSeries.nameIgnorePrefix,
      sequence: collapsedSeries.sequence,
      numBooks: collapsedSeries.numBooks,
      libraryItemIds: orderedIDs
    )
    let bookCovers = reorderedSeries.coverURLs().map { url in
      Cover.Model(url: url)
    }

    let title: String
    if sortingIgnorePrefix {
      title = collapsedSeries.nameIgnorePrefix ?? collapsedSeries.name
    } else {
      title = collapsedSeries.name
    }

    self.bookIDs = bookIDs

    super.init(
      id: collapsedSeries.id,
      title: title,
      bookCount: collapsedSeries.numBooks,
      bookCovers: bookCovers,
      progress: progress,
      bookProgress: bookProgress,
      bookDurations: bookDurations
    )
  }

  override func onAppear() {
    guard !bookIDs.isEmpty else { return }
    let updated = bookIDs.map { MediaProgress.progress(for: $0) }
    if updated != bookProgress {
      bookProgress = updated
      progress = Self.weightedProgress(progress: updated, durations: bookDurations)
    }
  }

  private static func weightedProgress(progress: [Double], durations: [Double]) -> Double? {
    guard !progress.isEmpty else { return nil }
    guard durations.count == progress.count else {
      return progress.reduce(0, +) / Double(progress.count)
    }
    let totalWeight = durations.reduce(0, +)
    guard totalWeight > 0 else {
      return progress.reduce(0, +) / Double(progress.count)
    }
    let sum = zip(progress, durations).reduce(0) { $0 + ($1.0 * $1.1) }
    return sum / totalWeight
  }

  private static func progress(libraryItemIds: [String]) -> Double? {
    guard !libraryItemIds.isEmpty else { return nil }

    let totalProgress = libraryItemIds.compactMap { bookID in
      MediaProgress.progress(for: bookID)
    }.reduce(0, +)

    return totalProgress / Double(libraryItemIds.count)
  }

  static func progress(books: [Book]) -> Double? {
    guard !books.isEmpty else { return nil }

    let totalProgress = books.compactMap { book in
      MediaProgress.progress(for: book.id)
    }.reduce(0, +)

    return totalProgress / Double(books.count)
  }
}
