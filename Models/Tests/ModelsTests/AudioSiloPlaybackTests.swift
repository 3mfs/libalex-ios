import API
import Foundation
import Testing
@testable import Models

@Suite("AudioSilo Playback URL Tests")
struct AudioSiloPlaybackTests {
  @Test("PlaybackSession resolves AudioSilo remote track URL to /api/v1/libraries/{id}/stream")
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

  @Test("PlaybackSession preserves Audiobookshelf /track/{index} URL for non-AudioSilo books")
  func remoteTrackURLForAudiobookshelf() {
    let session = PlaybackSession(
      libraryItemID: "li_12345",
      startTime: 0,
      currentTime: 0,
      duration: 300,
      baseURL: URL(string: "https://abs.example.com/public/session/sess-1")!
    )
    let track = Track(index: 2, startOffset: 0, duration: 300)

    let resolved = session.remoteURL(for: track)
    #expect(resolved?.absoluteString == "https://abs.example.com/public/session/sess-1/track/2")
  }
}
