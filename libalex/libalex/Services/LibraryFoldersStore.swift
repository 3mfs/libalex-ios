import API
import Foundation
import Observation

struct BookFolder: Codable, Identifiable, Equatable, Hashable {
  let id: String
  var name: String
  var bookIDs: [String]
}

@Observable
@MainActor
final class LibraryFoldersStore {
  static let shared = LibraryFoldersStore()

  private(set) var folders: [BookFolder] = []
  private var loadedServerID: String?

  private init() {
    reloadIfNeeded()
  }

  private var currentServerID: String {
    Audiobookshelf.shared.authentication.server?.id ?? "default"
  }

  private func storageKey(for serverID: String) -> String {
    "libraryFolders.\(serverID)"
  }

  func reloadIfNeeded() {
    let serverID = currentServerID
    guard loadedServerID != serverID else { return }
    loadedServerID = serverID
    if let data = UserDefaults.standard.data(forKey: storageKey(for: serverID)),
      let decoded = try? JSONDecoder().decode([BookFolder].self, from: data)
    {
      folders = decoded
    } else {
      folders = []
    }
  }

  private func persist() {
    let serverID = currentServerID
    loadedServerID = serverID
    if let data = try? JSONEncoder().encode(folders) {
      UserDefaults.standard.set(data, forKey: storageKey(for: serverID))
    }
  }

  @discardableResult
  func createFolder(name: String, initialBookID: String? = nil) -> BookFolder? {
    reloadIfNeeded()
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let folder = BookFolder(
      id: UUID().uuidString,
      name: trimmed,
      bookIDs: initialBookID.map { [$0] } ?? []
    )
    folders.append(folder)
    persist()
    return folder
  }

  func renameFolder(id: String, name: String) {
    reloadIfNeeded()
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
    folders[index].name = trimmed
    persist()
  }

  func deleteFolder(id: String) {
    reloadIfNeeded()
    folders.removeAll { $0.id == id }
    persist()
  }

  func toggleBook(folderID: String, bookID: String) {
    reloadIfNeeded()
    guard let index = folders.firstIndex(where: { $0.id == folderID }) else { return }
    if let existing = folders[index].bookIDs.firstIndex(of: bookID) {
      folders[index].bookIDs.remove(at: existing)
    } else {
      folders[index].bookIDs.append(bookID)
    }
    persist()
  }

  func contains(folderID: String, bookID: String) -> Bool {
    reloadIfNeeded()
    return folders.first(where: { $0.id == folderID })?.bookIDs.contains(bookID) == true
  }

  func folder(id: String) -> BookFolder? {
    reloadIfNeeded()
    return folders.first(where: { $0.id == id })
  }
}
