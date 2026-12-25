import Foundation

public final class ProgressService: @unchecked Sendable {
  private let audiobookshelf: Audiobookshelf

  init(audiobookshelf: Audiobookshelf) {
    self.audiobookshelf = audiobookshelf
  }

  public func fetchAllAudioSiloProgress() async throws -> [User.MediaProgress] {
    let request = NetworkRequest<AudioSiloProgressListResponse>(
      path: "/api/v1/me/progress",
      method: .get
    )
    let list = try await send(request, failure: "Failed to fetch media progress")
    return list.progress.map { item in
      let bookID = AudioSiloID.encode(libraryID: item.libraryId, relPath: item.path)
      return Self.mapAudioSiloProgress(item, bookID: bookID)
    }
  }

  private static func mapAudioSiloProgress(
    _ match: AudioSiloProgress,
    bookID: String
  ) -> User.MediaProgress {
    let updatedAtMs = Self.parseISO8601Millis(match.updatedAt) ?? 0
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
  }

  public func fetch(bookID: String) async throws -> User.MediaProgress? {
    guard let silo = AudioSiloID.decode(bookID) else { return nil }
    let request = NetworkRequest<AudioSiloProgressListResponse>(
      path: "/api/v1/me/progress",
      method: .get
    )
    do {
      let list = try await send(request)
      guard let match = list.progress.first(where: { $0.libraryId == silo.libraryID && $0.path == silo.relPath })
      else { return nil }
      return Self.mapAudioSiloProgress(match, bookID: bookID)
    } catch {
      throw Audiobookshelf.AudiobookshelfError.networkError(
        "Failed to fetch media progress: \(error.localizedDescription)"
      )
    }
  }

  public struct AudioSiloReadingProgress: Decodable, Sendable {
    public let cfi: String
    public let progression: Double
    public let version: Int64
    public let deviceID: String
    public let updatedAt: String
    public let source: String?

    enum CodingKeys: String, CodingKey {
      case cfi, progression, version, source
      case deviceID = "device_id"
      case updatedAt = "updated_at"
    }
  }

  public func fetchReadingProgress(bookID: String) async throws -> AudioSiloReadingProgress? {
    guard let silo = AudioSiloID.decode(bookID) else { return nil }
    struct Envelope: Decodable {
      let readingProgress: AudioSiloReadingProgress?
      enum CodingKeys: String, CodingKey {
        case readingProgress = "reading_progress"
      }
    }
    let request = NetworkRequest<Envelope>(
      path: "/api/v1/libraries/\(silo.libraryID)/reading-progress",
      method: .get,
      query: ["path": silo.relPath]
    )
    do {
      return try await send(request).readingProgress
    } catch NetworkError.httpError(statusCode: 404, _) {
      return nil
    }
  }

  public func updateReadingProgress(
    bookID: String,
    cfi: String,
    progression: Double
  ) async throws {
    guard let silo = AudioSiloID.decode(bookID) else { return }
    struct Body: Encodable {
      let cfi: String
      let progression: Double
      let deviceID: String
      let updatedAt: String

      enum CodingKeys: String, CodingKey {
        case cfi, progression
        case deviceID = "device_id"
        case updatedAt = "updated_at"
      }
    }
    let deviceID = UserDefaults.standard.string(forKey: "audiosilo_device_id") ?? "libalex-ios"
    let clamped = min(1.0, max(0.0, progression))
    let request = NetworkRequest<Data>(
      path: "/api/v1/libraries/\(silo.libraryID)/reading-progress",
      method: .put,
      body: Body(
        cfi: cfi,
        progression: clamped,
        deviceID: deviceID,
        updatedAt: Self.iso8601String(from: Date())
      ),
      query: ["path": silo.relPath]
    )
    _ = try await send(request, failure: "Failed to update reading progress")
  }

  public func update(
    bookID: String,
    currentTime: TimeInterval? = nil,
    duration: TimeInterval? = nil,
    ebookProgress: Double? = nil,
    ebookLocation: String? = nil,
    isFinished: Bool? = nil
  ) async throws {
    if let ebookProgress {
      try await updateReadingProgress(
        bookID: bookID,
        cfi: ebookLocation ?? "",
        progression: ebookProgress
      )
      if currentTime == nil && duration == nil && isFinished == nil {
        return
      }
    }
    guard let silo = AudioSiloID.decode(bookID) else { return }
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
  }

  public func markAsFinished(bookID: String) async throws {
    try await update(bookID: bookID, isFinished: true)
  }

  public func reset(progressID: String) async throws {
    try await update(bookID: progressID, currentTime: 0, duration: 0, isFinished: false)
  }

  public func removeFromContinueListening(_ progressID: String) async throws {
    try await reset(progressID: progressID)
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
