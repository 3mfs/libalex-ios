import API
import AVFoundation
import Foundation
import Logging
import Models
import UIKit

@MainActor
final class LocalBookImporter {
  struct UploadedFile: Sendable {
    let tempURL: URL
    let originalFilename: String
    let size: Int64
  }

  struct ImportedBookSummary: Codable, Sendable, Identifiable {
    let id: String
    let title: String
    let author: String
    let duration: Double
    let trackCount: Int
    let isEbook: Bool
  }

  enum ImportError: LocalizedError {
    case noSupportedFiles
    case fileMoveFailed(String)

    var errorDescription: String? {
      switch self {
      case .noSupportedFiles:
        return "No supported audiobook or ebook files were found."
      case .fileMoveFailed(let reason):
        return "Failed to save uploaded file: \(reason)"
      }
    }
  }

  nonisolated static let audioExtensions: Set<String> = [
    "m4b", "m4a", "mp3", "flac", "aac", "wav", "mp4", "caf", "ogg", "opus",
  ]
  nonisolated static let ebookExtensions: Set<String> = ["epub"]
  nonisolated static let supportedExtensions: Set<String> = audioExtensions.union(ebookExtensions)

  nonisolated static func isSupportedExtension(_ ext: String) -> Bool {
    supportedExtensions.contains(ext.lowercased())
  }

  static func importFiles(
    _ files: [UploadedFile],
    combineIntoSingleBook: Bool,
    customTitle: String?
  ) async throws -> [ImportedBookSummary] {
    defer {
      for file in files {
        try? FileManager.default.removeItem(at: file.tempURL)
      }
    }

    let sortedFiles = files.sorted {
      $0.originalFilename.localizedStandardCompare($1.originalFilename) == .orderedAscending
    }

    let audioFiles = sortedFiles.filter {
      audioExtensions.contains(($0.originalFilename as NSString).pathExtension.lowercased())
    }
    let ebookFiles = sortedFiles.filter {
      ebookExtensions.contains(($0.originalFilename as NSString).pathExtension.lowercased())
    }

    guard !audioFiles.isEmpty || !ebookFiles.isEmpty else {
      throw ImportError.noSupportedFiles
    }

    let serverID = Audiobookshelf.shared.authentication.server?.id ?? "local"
    let trimmedTitle = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
    let resolvedCustomTitle = (trimmedTitle?.isEmpty == false) ? trimmedTitle : nil

    var results: [ImportedBookSummary] = []

    if !audioFiles.isEmpty {
      if combineIntoSingleBook && audioFiles.count > 1 {
        let summary = try await importAudiobook(
          files: audioFiles,
          serverID: serverID,
          customTitle: resolvedCustomTitle
        )
        results.append(summary)
      } else {
        for file in audioFiles {
          let titleOverride = audioFiles.count == 1 ? resolvedCustomTitle : nil
          let summary = try await importAudiobook(
            files: [file],
            serverID: serverID,
            customTitle: titleOverride
          )
          results.append(summary)
        }
      }
    }

    for ebook in ebookFiles {
      let titleOverride = (audioFiles.isEmpty && ebookFiles.count == 1) ? resolvedCustomTitle : nil
      let summary = try importEbook(
        file: ebook,
        serverID: serverID,
        customTitle: titleOverride
      )
      results.append(summary)
    }

    return results
  }

  static func fetchImportedBooks() -> [ImportedBookSummary] {
    let books = (try? LocalBook.fetchAll()) ?? []
    return books
      .filter(\.isLocalImport)
      .sorted { $0.createdAt > $1.createdAt }
      .map { book in
        ImportedBookSummary(
          id: book.bookID,
          title: book.title,
          author: book.authorNames,
          duration: book.duration,
          trackCount: book.tracks.count,
          isEbook: book.mediaType.contains(.ebook) && book.tracks.isEmpty
        )
      }
  }

  static func deleteImportedBook(bookID: String) {
    guard LocalBook.isLocalImport(bookID) else { return }

    let serverID = Audiobookshelf.shared.authentication.server?.id ?? "local"
    let fm = FileManager.default
    let directories = [
      DownloadManager.audiobookDirectory(serverID: serverID, bookID: bookID),
      DownloadManager.ebookDirectory(serverID: serverID, bookID: bookID),
      DownloadManager.narrationDirectory(serverID: serverID, bookID: bookID),
    ]
    for directory in directories {
      try? fm.removeItem(at: directory)
    }
    try? fm.removeItem(at: DownloadManager.coverFile(serverID: serverID, itemID: bookID))

    if serverID != "local" {
      for directory in [
        DownloadManager.audiobookDirectory(serverID: "local", bookID: bookID),
        DownloadManager.ebookDirectory(serverID: "local", bookID: bookID),
      ] {
        try? fm.removeItem(at: directory)
      }
      try? fm.removeItem(at: DownloadManager.coverFile(serverID: "local", itemID: bookID))
    }

    if PlayerManager.shared.current?.id == bookID {
      PlayerManager.shared.clearCurrent()
    }

    if let book = try? LocalBook.fetch(bookID: bookID) {
      try? book.delete()
    }

    DownloadManager.shared.downloadStates.removeValue(forKey: bookID)
    AppLogger.download.info("Deleted locally imported book: \(bookID)")
  }

  // MARK: - Private helpers

  private struct ExtractedMetadata {
    var title: String?
    var author: String?
    var bookDescription: String?
    var duration: TimeInterval = 0
    var artworkData: Data?
    var chapters: [Models.Chapter] = []
  }

  private static func importAudiobook(
    files: [UploadedFile],
    serverID: String,
    customTitle: String?
  ) async throws -> ImportedBookSummary {
    let bookID = "\(LocalBook.localImportPrefix)\(UUID().uuidString)"
    let relativeDir = DownloadManager.audiobookPath(serverID: serverID, bookID: bookID)
    let targetDir = DownloadManager.audiobookDirectory(serverID: serverID, bookID: bookID)
    try ensureExcludedDirectory(at: targetDir)

    var tracks: [Track] = []
    var chapters: [Models.Chapter] = []
    var startOffset: TimeInterval = 0
    var bookTitle: String?
    var bookAuthor: String?
    var bookDescription: String?
    var artworkData: Data?

    do {
      for (index, file) in files.enumerated() {
        let ext = (file.originalFilename as NSString).pathExtension.lowercased()
        let safeExt = ext.isEmpty ? "m4b" : ext
        let storedFilename = String(format: "track_%03d.%@", index + 1, safeExt)
        let destination = targetDir.appendingPathComponent(storedFilename)
        let relativeURL = URL(string: "\(relativeDir)/\(storedFilename)")

        try moveFile(from: file.tempURL, to: destination)

        let metadata = await extractMetadata(from: destination)
        let duration = metadata.duration.isFinite && metadata.duration > 0 ? metadata.duration : 0
        let cleanedName = cleanedTitle(from: file.originalFilename)

        if index == 0 {
          bookTitle = metadata.title
          bookAuthor = metadata.author
          bookDescription = metadata.bookDescription
          artworkData = metadata.artworkData
        } else if artworkData == nil {
          artworkData = metadata.artworkData
        }

        let fileSize =
          (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? Int64)
          ?? file.size

        let track = Track(
          index: index,
          startOffset: startOffset,
          duration: duration,
          title: metadata.title ?? cleanedName,
          filename: file.originalFilename,
          ext: safeExt,
          size: fileSize,
          relativePath: relativeURL
        )
        tracks.append(track)

        if !metadata.chapters.isEmpty {
          for chapter in metadata.chapters {
            chapters.append(
              Models.Chapter(
                id: chapters.count,
                start: startOffset + chapter.start,
                end: startOffset + chapter.end,
                title: chapter.title
              )
            )
          }
        } else if files.count > 1 {
          chapters.append(
            Models.Chapter(
              id: chapters.count,
              start: startOffset,
              end: startOffset + duration,
              title: metadata.title ?? cleanedName
            )
          )
        }

        startOffset += duration
      }
    } catch {
      try? FileManager.default.removeItem(at: targetDir)
      throw error
    }

    let finalTitle =
      customTitle
      ?? (files.count == 1 ? (bookTitle ?? cleanedTitle(from: files[0].originalFilename)) : cleanedTitle(from: files[0].originalFilename))

    let authors: [Models.Author] =
      bookAuthor.map { [Models.Author(id: "local-author-\($0.lowercased())", name: $0)] } ?? []

    let localBook = LocalBook(
      bookID: bookID,
      libraryID: nil,
      title: finalTitle,
      authors: authors,
      duration: startOffset,
      tracks: tracks,
      chapters: chapters,
      bookDescription: bookDescription,
      downloadedAt: Date()
    )

    if let artworkData, let coverURL = saveCoverArtwork(artworkData, serverID: serverID, bookID: bookID) {
      localBook.coverFile = coverURL
    }

    try localBook.save()
    DownloadManager.shared.downloadStates[bookID] = .downloaded
    AppLogger.download.info("Imported local audiobook: \(finalTitle) (\(tracks.count) track(s))")

    return ImportedBookSummary(
      id: bookID,
      title: finalTitle,
      author: localBook.authorNames,
      duration: startOffset,
      trackCount: tracks.count,
      isEbook: false
    )
  }

  private static func importEbook(
    file: UploadedFile,
    serverID: String,
    customTitle: String?
  ) throws -> ImportedBookSummary {
    let bookID = "\(LocalBook.localImportPrefix)\(UUID().uuidString)"
    let relativeDir = DownloadManager.ebookPath(serverID: serverID, bookID: bookID)
    let targetDir = DownloadManager.ebookDirectory(serverID: serverID, bookID: bookID)
    try ensureExcludedDirectory(at: targetDir)

    let storedFilename = "book.epub"
    let destination = targetDir.appendingPathComponent(storedFilename)
    do {
      try moveFile(from: file.tempURL, to: destination)
    } catch {
      try? FileManager.default.removeItem(at: targetDir)
      throw error
    }

    let finalTitle = customTitle ?? cleanedTitle(from: file.originalFilename)
    let localBook = LocalBook(
      bookID: bookID,
      libraryID: nil,
      title: finalTitle,
      duration: 0,
      downloadedAt: Date(),
      ebookFile: URL(string: "\(relativeDir)/\(storedFilename)")
    )

    try localBook.save()
    DownloadManager.shared.downloadStates[bookID] = .downloaded
    AppLogger.download.info("Imported local ebook: \(finalTitle)")

    return ImportedBookSummary(
      id: bookID,
      title: finalTitle,
      author: "",
      duration: 0,
      trackCount: 0,
      isEbook: true
    )
  }

  private static func ensureExcludedDirectory(at directory: URL) throws {
    var dir = directory
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? dir.setResourceValues(values)
  }

  private static func moveFile(from source: URL, to destination: URL) throws {
    let fm = FileManager.default
    if fm.fileExists(atPath: destination.path) {
      try fm.removeItem(at: destination)
    }
    do {
      try fm.moveItem(at: source, to: destination)
    } catch {
      throw ImportError.fileMoveFailed(error.localizedDescription)
    }
  }

  private static func saveCoverArtwork(_ data: Data, serverID: String, bookID: String) -> URL? {
    let jpegData: Data
    if let image = UIImage(data: data), let compressed = image.jpegData(compressionQuality: 0.85) {
      jpegData = compressed
    } else {
      jpegData = data
    }

    let relativePath = DownloadManager.coverPath(serverID: serverID, itemID: bookID)
    let destination = DownloadManager.coverFile(serverID: serverID, itemID: bookID)
    do {
      try ensureExcludedDirectory(at: destination.deletingLastPathComponent())
      try jpegData.write(to: destination, options: .atomic)
      return URL(string: relativePath)
    } catch {
      AppLogger.download.error("Failed to save local cover artwork: \(error.localizedDescription)")
      return nil
    }
  }

  private static func cleanedTitle(from filename: String) -> String {
    let base = ((filename as NSString).lastPathComponent as NSString).deletingPathExtension
    let replaced = base.replacingOccurrences(of: "_", with: " ")
    let trimmed = replaced.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "Imported Book" : trimmed
  }

  private static func extractMetadata(from url: URL) async -> ExtractedMetadata {
    var result = ExtractedMetadata()
    let asset = AVURLAsset(url: url)

    if let duration = try? await asset.load(.duration) {
      let seconds = CMTimeGetSeconds(duration)
      if seconds.isFinite && seconds > 0 {
        result.duration = seconds
      }
    }

    if let commonItems = try? await asset.load(.commonMetadata) {
      for item in commonItems {
        guard let key = item.commonKey else { continue }
        switch key {
        case .commonKeyTitle:
          if result.title == nil,
            let value = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !value.isEmpty
          {
            result.title = value
          }
        case .commonKeyArtist, .commonKeyAuthor:
          if result.author == nil,
            let value = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !value.isEmpty
          {
            result.author = value
          }
        case .commonKeyDescription:
          if result.bookDescription == nil,
            let value = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !value.isEmpty
          {
            result.bookDescription = value
          }
        case .commonKeyArtwork:
          if result.artworkData == nil,
            let value = try? await item.load(.dataValue),
            !value.isEmpty
          {
            result.artworkData = value
          }
        default:
          break
        }
      }
    }

    if let locales = try? await asset.load(.availableChapterLocales), let firstLocale = locales.first {
      if let groups = try? await asset.loadChapterMetadataGroups(
        bestMatchingPreferredLanguages: [firstLocale.identifier]
      ) {
        var parsedChapters: [Models.Chapter] = []
        for (index, group) in groups.enumerated() {
          let start = CMTimeGetSeconds(group.timeRange.start)
          let dur = CMTimeGetSeconds(group.timeRange.duration)
          guard start.isFinite, dur.isFinite else { continue }
          let end = start + max(0, dur)
          var title = "Chapter \(index + 1)"
          for item in group.items where item.commonKey == .commonKeyTitle {
            if let value = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
            {
              title = value
              break
            }
          }
          parsedChapters.append(Models.Chapter(id: index, start: max(0, start), end: max(0, end), title: title))
        }
        result.chapters = parsedChapters
      }
    }

    return result
  }
}
