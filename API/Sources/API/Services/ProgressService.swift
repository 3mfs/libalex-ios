import Foundation

public final class ProgressService: @unchecked Sendable {
  private let audiobookshelf: Audiobookshelf

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  public func fetch(bookID: String) async throws -> User.MediaProgress? {
    if let silo = AudioSiloID.decode(bookID) {
      let request = NetworkRequest<AudioSiloProgressListResponse>(
        path: "/api/v1/me/progress",
        method: .get
      )
      do {
        let list = try await send(request)
        guard let match = list.progress.first(where: { $0.libraryId == silo.libraryID && $0.path == silo.relPath })
        else { return nil }
        let updatedAtMs = Self.parseISO8601Millis(match.updatedAt) ?? Int64(Date().timeIntervalSince1970 * 1000)
        let progressRatio = match.duration > 0 ? min(1, max(0, match.position / match.duration)) : 0
        return User.MediaProgress(
          id: bookID,
          libraryItemId: bookID,
          duration: match.duration,
          progress: progressRatio,
          isFinished: match.finished,
          startedAt: updatedAtMs,
          finishedAt: match.finished ? updatedAtMs : nil,
          currentTime: match.position,
          lastUpdate: updatedAtMs
        )
      } catch {
        throw Audiobookshelf.AudiobookshelfError.networkError(
          "Failed to fetch media progress: \(error.localizedDescription)"
        )
      }
    }

    let request = NetworkRequest<User.MediaProgress>(
      path: "/api/me/progress/\(bookID)",
      method: .get
    )

    do {
      return try await send(request)
    } catch NetworkError.httpError(statusCode: 404, _) {
      return nil
    } catch {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Failed to fetch media progress: \(error.localizedDescription)"
      )
    }
  }

  public func update(
    bookID: String,
    currentTime: TimeInterval? = nil,
    duration: TimeInterval? = nil,
    ebookProgress: Double? = nil,
    ebookLocation: String? = nil,
    isFinished: Bool? = nil
  ) async throws {
    var progress: Double?
    if let currentTime, let duration, duration > 0 {
      progress = min(1, max(0, currentTime / duration))
    }

    if let silo = AudioSiloID.decode(bookID) {
      let pos = currentTime ?? 0
      let dur = duration ?? 0
      let finished = isFinished ?? (dur > 0 && pos >= dur - 1.0)
      let request = NetworkRequest<Data>(
        path: "/api/v1/libraries/\(silo.libraryID)/progress",
        method: .put,
        body: AudioSiloProgressPutRequest(
          position: pos,
          duration: dur,
          finished: finished,
          playbackSpeed: 1.0,
          updatedAt: Self.iso8601String(from: Date())
        ),
        query: ["path": silo.relPath]
      )
      _ = try await send(request, failure: "Failed to update book progress")
      return
    }

    let request = NetworkRequest<Data>(
      path: "/api/me/progress/\(bookID)",
      method: .patch,
      body: ProgressUpdate(
        currentTime: currentTime,
        duration: duration,
        progress: progress,
        ebookProgress: ebookProgress,
        ebookLocation: ebookLocation,
        isFinished: isFinished ?? progress.map { $0 >= 1 }
      )
    )

    _ = try await send(request, failure: "Failed to update book progress")
  }

  public func markAsFinished(bookID: String) async throws {
    try await update(bookID: bookID, isFinished: true)
  }

  public func reset(progressID: String) async throws {
    let request = NetworkRequest<Data>(
      path: "/api/me/progress/\(progressID)",
      method: .delete
    )

    _ = try await send(request, failure: "Failed to reset book progress")
  }

  public func removeFromContinueListening(_ progressID: String) async throws {
    struct Response: Codable {}

    let request = NetworkRequest<Response>(
      path: "/api/me/progress/\(progressID)/remove-from-continue-listening",
      method: .get
    )

    _ = try await send(request, failure: "Failed to remove from continue listening")
  }

  private struct ProgressUpdate: Encodable {
    let currentTime: TimeInterval?
    let duration: TimeInterval?
    let progress: Double?
    let ebookProgress: Double?
    let ebookLocation: String?
    let isFinished: Bool?
  }

  private static func parseISO8601Millis(_ value: String) -> Int64? {
    guard !value.isEmpty else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: value) {
      return Int64(date.timeIntervalSince1970 * 1000)
    }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value).map { Int64($0.timeIntervalSince1970 * 1000) }
  }

  private static func iso8601String(from date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: date)
  }

  private func send<T: Decodable>(_ request: NetworkRequest<T>, failure: String) async throws -> T {
    do {
      return try await send(request)
    } catch {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "\(failure): \(error.localizedDescription)"
      )
    }
  }

  private func send<T: Decodable>(_ request: NetworkRequest<T>) async throws -> T {
    guard let networkService = audiobookshelf.networkService else {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Network service not configured. Please login first."
      )
    }

    return try await networkService.send(request).value
  }
}
