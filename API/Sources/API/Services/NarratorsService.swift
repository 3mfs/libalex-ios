import Foundation

public final class NarratorsService {
  private let audiobookshelf: Audiobookshelf

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  public func fetch() async throws -> [Narrator] {
    guard let library = await audiobookshelf.libraries.current else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "No library selected. Please select a library first."
      )
    }

    let page = try await audiobookshelf.books.fetch(limit: 500, page: 0, libraryID: library.id)
    var counts: [String: Int] = [:]
    for book in page.results {
      for narrator in book.media.metadata.narrators ?? [] {
        let trimmed = narrator.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { continue }
        counts[trimmed, default: 0] += 1
      }
    }

    return counts.keys.sorted().map { name in
      Narrator(id: name, name: name, numBooks: counts[name])
    }
  }
}
