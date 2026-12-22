import Foundation
import Testing
@testable import API

@Suite("AudioSilo API Tests")
struct AudioSiloTests {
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
    #expect(AudioSiloID.decode("silo_notanumber_abc") == nil)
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

  @Test("AudioSilo DTOs decode and encode expected snake_case fields")
  func audioSiloDTOs() throws {
    let serverJSON = """
      {
        "name": "AudioSilo",
        "server_id": "silo-uuid",
        "version": "1.2.0",
        "api": "v1",
        "auth": { "methods": ["password"] }
      }
      """.data(using: .utf8)!
    let serverInfo = try JSONDecoder().decode(AudioSiloServerInfo.self, from: serverJSON)
    #expect(serverInfo.serverId == "silo-uuid")
    #expect(serverInfo.api == "v1")
    #expect(serverInfo.auth?.methods == ["password"])

    let loginReq = AudioSiloLoginRequest(
      username: "alice",
      password: "secret",
      deviceName: "iPhone",
      deviceId: "dev-1"
    )
    let reqData = try JSONEncoder().encode(loginReq)
    let reqDict = try JSONSerialization.jsonObject(with: reqData) as? [String: Any]
    #expect(reqDict?["device_name"] as? String == "iPhone")
    #expect(reqDict?["device_id"] as? String == "dev-1")

    let progressReq = AudioSiloProgressPutRequest(
      position: 123.5,
      duration: 600.0,
      finished: false,
      playbackSpeed: 1.25,
      updatedAt: "2026-12-22T15:00:00Z"
    )
    let progData = try JSONEncoder().encode(progressReq)
    let progDict = try JSONSerialization.jsonObject(with: progData) as? [String: Any]
    #expect(progDict?["playback_speed"] as? Double == 1.25)
    #expect(progDict?["updated_at"] as? String == "2026-12-22T15:00:00Z")
  }
}
