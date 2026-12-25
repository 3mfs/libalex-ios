import Foundation
import Logging
import UIKit

public final class SessionService {
  private let audiobookshelf: Audiobookshelf

  public enum SessionType {
    case player
    case watch

    var deviceID: String {
      switch self {
      case .player: SessionService.deviceID
      case .watch: SessionService.deviceID + "-watch"
      }
    }

    var clientName: String {
      switch self {
      case .player: "libalex iOS"
      case .watch: "libalex Watch"
      }
    }

    var mediaPlayer: String {
      switch self {
      case .player: "ios"
      case .watch: "watchos"
      }
    }
  }

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  public static var deviceID: String {
    guard let deviceID = UserDefaults.standard.string(forKey: "deviceID") else {
      let deviceID = UUID().uuidString
      UserDefaults.standard.set(deviceID, forKey: "deviceID")
      return deviceID
    }
    return deviceID
  }

  public func start(
    itemID: String,
    episodeID: String? = nil,
    forceTranscode: Bool = false,
    sessionType: SessionType = .player,
    timeout: TimeInterval
  ) async throws -> PlaySession {
    try await Self.startAudioSiloSession(itemID: itemID)
  }

  public func sync(_ id: String, timeListened: Double, currentTime: Double) async throws {}

  public func close(_ id: String) async throws {}

  public func syncLocalSession(_ session: SessionSync) async throws {
    try await audiobookshelf.progress.update(
      bookID: session.libraryItemId,
      currentTime: session.currentTime,
      duration: session.duration
    )
  }

  public func syncLocalSessions(_ sessions: [SessionSync]) async throws {
    for session in sessions {
      try await syncLocalSession(session)
    }
  }

  public struct ListeningSessionsResponse: Sendable {
    public let sessions: [SessionSync]
    public let numPages: Int
    public let page: Int
  }

  public func getListeningSessions(
    itemID: String,
    limit: Int? = nil,
    page: Int? = nil
  ) async throws -> ListeningSessionsResponse {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    struct Response: Codable {
      let numPages: Int
      let page: Int
      let itemsPerPage: Int
      let sessions: [SessionSync]
    }

    var query: [String: String] = [:]
    if let limit {
      query["itemsPerPage"] = String(limit)
    }
    if let page {
      query["page"] = String(page)
    }

    let request = NetworkRequest<Response>(
      path: "/api/me/item/listening-sessions/\(itemID)",
      method: .get,
      query: query
    )

    do {
      let response = try await networkService.send(request)
      return ListeningSessionsResponse(
        sessions: response.value.sessions,
        numPages: response.value.numPages,
        page: response.value.page
      )
    } catch {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Failed to fetch listening sessions: \(error.localizedDescription)"
      )
    }
  }

  @MainActor
  private static func startAudioSiloSession(itemID: String) async throws -> PlaySession {
    let abs = Audiobookshelf.shared
    let book = try await abs.books.fetch(id: itemID)
    let progress = try? await abs.progress.fetch(bookID: itemID)
    return PlaySession(
      id: UUID().uuidString,
      userId: abs.authentication.server?.username ?? "",
      libraryItemId: itemID,
      mediaType: "book",
      currentTime: progress?.currentTime ?? 0,
      duration: book.duration,
      audioTracks: book.tracks,
      chapters: book.chapters,
      libraryItem: .book(book)
    )
  }
}
