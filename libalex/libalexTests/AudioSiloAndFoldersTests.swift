@testable import API
import Foundation
import Models
import Testing
@testable import libalex

@Suite("libalex AudioSilo & Folders Tests")
@MainActor
struct AudioSiloAndFoldersTests {
  @Test("AudioSiloID round-trips paths with spaces, slashes, and unicode")
  func audioSiloIDRoundTrip() {
    let paths = [
      "Author Name/Book Title (Unabridged)/01 - Chapter.m4b",
      "simple.mp3",
      "日本語/本/track 1.flac",
    ]

    for (idx, path) in paths.enumerated() {
      let libraryID = Int64(idx + 1)
      let encoded = AudioSiloID.encode(libraryID: libraryID, relPath: path)
      #expect(AudioSiloID.isAudioSilo(encoded))
      #expect(!encoded.contains("/"))
      #expect(!encoded.contains(":"))
      #expect(!encoded.contains("="))

      let decoded = AudioSiloID.decode(encoded)
      #expect(decoded?.libraryID == libraryID)
      #expect(decoded?.relPath == path)
    }

    #expect(!AudioSiloID.isAudioSilo("li_abc123"))
    #expect(AudioSiloID.decode("li_abc123") == nil)
  }

  @Test("Connection defaults legacy records to audiobookshelf and round-trips audioSilo")
  func connectionServerKindCodable() throws {
    let legacyJSON = """
      {
        "id": "srv-1",
        "serverURL": "https://abs.example.com",
        "token": "legacy-tok",
        "customHeaders": {}
      }
      """.data(using: .utf8)!

    let decodedLegacy = try JSONDecoder().decode(Connection.self, from: legacyJSON)
    #expect(decodedLegacy.kind == .audiobookshelf)

    let siloConn = Connection(
      id: "srv-2",
      serverURL: URL(string: "https://audiosilo.example.com")!,
      token: .apiKey(key: "tok-123"),
      kind: .audioSilo
    )
    let encoded = try JSONEncoder().encode(siloConn)
    let decodedSilo = try JSONDecoder().decode(Connection.self, from: encoded)
    #expect(decodedSilo.kind == .audioSilo)
    #expect(decodedSilo.token.bearer == "Bearer tok-123")
  }

  @Test("PlaybackSession resolves AudioSilo remote track URL")
  func remoteTrackURLForAudioSilo() {
    let bookID = AudioSiloID.encode(libraryID: 7, relPath: "Author/Book")
    let session = PlaybackSession(
      libraryItemID: bookID,
      startTime: 0,
      currentTime: 0,
      duration: 300,
      baseURL: URL(string: "https://audiosilo.3mfs.com")!
    )
    let track = Track(
      index: 0,
      startOffset: 0,
      duration: 300,
      filename: "part1.m4b",
      serverPath: "Author/Book/part1.m4b"
    )

    let resolved = session.remoteURL(for: track)
    #expect(resolved?.scheme == "https")
    #expect(resolved?.host == "audiosilo.3mfs.com")
    #expect(resolved?.path == "/api/v1/libraries/7/stream")
    let queryItems = URLComponents(url: resolved!, resolvingAgainstBaseURL: false)?.queryItems
    #expect(queryItems?.first(where: { $0.name == "path" })?.value == "Author/Book/part1.m4b")
  }

  @Test("LibraryFoldersStore creates, renames, toggles books, and deletes folders")
  func libraryFoldersCRUD() {
    let store = LibraryFoldersStore.shared
    let folder = store.createFolder(name: "Test Sci-Fi", initialBookID: "book-1")
    #expect(folder != nil)
    guard let folder else { return }
    defer { store.deleteFolder(id: folder.id) }

    #expect(store.contains(folderID: folder.id, bookID: "book-1"))
    store.renameFolder(id: folder.id, name: "Renamed Sci-Fi")
    #expect(store.folder(id: folder.id)?.name == "Renamed Sci-Fi")

    store.toggleBook(folderID: folder.id, bookID: "book-1")
    #expect(!store.contains(folderID: folder.id, bookID: "book-1"))

    store.toggleBook(folderID: folder.id, bookID: "book-2")
    #expect(store.contains(folderID: folder.id, bookID: "book-2"))
  }

  @Test("AudioSiloBooksPage decodes minimal JSON with omitted optional fields")
  func audioSiloBooksPageMinimalJSON() throws {
    let json = """
      {
        "books": [
          {
            "library_id": 1,
            "rel_path": "Author/Book.m4b",
            "title": "Book"
          }
        ]
      }
      """.data(using: .utf8)!
    let page = try JSONDecoder().decode(AudioSiloBooksPage.self, from: json)
    #expect(page.books.count == 1)
    #expect(page.books[0].genres.isEmpty)
    #expect(page.books[0].series.isEmpty)
    #expect(page.books[0].duration == 0)
    #expect(page.nextCursor == nil)
  }

  @Test("BookMetadataUpdate and BookMetadataSearchResult encode/decode cleanly")
  func bookMetadataUpdateAndSearch() throws {
    let update = BookMetadataUpdate(
      title: "New Title",
      authors: [BookMetadataUpdate.AuthorInput(name: "Jane Doe")],
      narrators: ["John Smith"],
      series: [BookMetadataUpdate.SeriesInput(name: "Saga", sequence: "2")],
      genres: ["Sci-Fi"]
    )
    let encoded = try JSONEncoder().encode(update)
    let dict = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
    #expect(dict?["title"] as? String == "New Title")
    #expect((dict?["genres"] as? [String]) == ["Sci-Fi"])

    let searchJSON = """
      [
        {
          "title": "Dune",
          "author": "Frank Herbert",
          "publishedYear": "1965",
          "series": [{ "series": "Dune", "sequence": "1" }]
        }
      ]
      """.data(using: .utf8)!
    let results = try JSONDecoder().decode([BookMetadataSearchResult].self, from: searchJSON)
    #expect(results.count == 1)
    #expect(results[0].title == "Dune")
    #expect(results[0].series?.first?.sequence == "1")
  }
}
