import API
import Models
import SwiftUI

struct FoldersPage: View {
  @Environment(\.appTheme) private var theme
  @State private var store = LibraryFoldersStore.shared
  @State private var showingCreateAlert = false
  @State private var newFolderName = ""
  @State private var renamingFolder: BookFolder?
  @State private var renameText = ""

  var body: some View {
    Group {
      if store.folders.isEmpty {
        ContentUnavailableView {
          Label("No Folders", systemImage: "folder")
        } description: {
          Text("Create folders to organize your audiobooks locally.")
        } actions: {
          Button("New Folder") {
            newFolderName = ""
            showingCreateAlert = true
          }
          .buttonStyle(.borderedProminent)
        }
      } else {
        List {
          ForEach(store.folders) { folder in
            NavigationLink(value: NavigationDestination.folder(id: folder.id)) {
              HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                  .font(.title3)
                  .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                  Text(folder.name)
                    .font(.headline)
                  Text("^[\(folder.bookIDs.count) book](inflect: true)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
              }
              .padding(.vertical, 4)
            }
            .listRowBackground(theme.colors.background.card)
            .contextMenu {
              Button {
                renameText = folder.name
                renamingFolder = folder
              } label: {
                Label("Rename", systemImage: "pencil")
              }
              Button(role: .destructive) {
                store.deleteFolder(id: folder.id)
              } label: {
                Label("Delete", systemImage: "trash")
              }
            }
            .swipeActions(edge: .trailing) {
              Button(role: .destructive) {
                store.deleteFolder(id: folder.id)
              } label: {
                Label("Delete", systemImage: "trash")
              }
            }
          }
        }
        .scrollContentBackground(.hidden)
      }
    }
    .background(theme.colors.background.page.ignoresSafeArea())
    .onAppear {
      store.reloadIfNeeded()
    }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          newFolderName = ""
          showingCreateAlert = true
        } label: {
          Image(systemName: "folder.badge.plus")
        }
        .tint(.primary)
      }
    }
    .alert("New Folder", isPresented: $showingCreateAlert) {
      TextField("Folder name", text: $newFolderName)
      Button("Cancel", role: .cancel) {}
      Button("Create") {
        store.createFolder(name: newFolderName)
      }
    }
    .alert("Rename Folder", isPresented: Binding(
      get: { renamingFolder != nil },
      set: { if !$0 { renamingFolder = nil } }
    )) {
      TextField("Folder name", text: $renameText)
      Button("Cancel", role: .cancel) { renamingFolder = nil }
      Button("Save") {
        if let folder = renamingFolder {
          store.renameFolder(id: folder.id, name: renameText)
        }
        renamingFolder = nil
      }
    }
  }
}

struct FolderDetailView: View {
  @Environment(\.appTheme) private var theme
  let folderID: String

  @State private var store = LibraryFoldersStore.shared
  @State private var books: [Book] = []
  @State private var isLoading = false

  private var folder: BookFolder? {
    store.folder(id: folderID)
  }

  var body: some View {
    Group {
      if isLoading && books.isEmpty {
        ProgressView("Loading books...")
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if books.isEmpty {
        ContentUnavailableView(
          "Empty Folder",
          systemImage: "folder",
          description: Text("Long-press any book and choose Folders to add it here.")
        )
      } else {
        List {
          ForEach(books, id: \.id) { book in
            NavigationLink(value: NavigationDestination.book(id: book.id)) {
              HStack(spacing: 12) {
                Cover(model: Cover.Model(
                  url: book.coverURL(),
                  title: book.title,
                  author: book.authorName,
                  progress: MediaProgress.progress(for: book.id)
                ))
                .frame(width: 50, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 2) {
                  Text(book.title)
                    .font(.headline)
                    .lineLimit(1)
                  if let author = book.authorName, !author.isEmpty {
                    Text(author)
                      .font(.subheadline)
                      .foregroundStyle(.secondary)
                      .lineLimit(1)
                  }
                }
              }
            }
            .listRowBackground(theme.colors.background.card)
            .swipeActions(edge: .trailing) {
              Button(role: .destructive) {
                store.toggleBook(folderID: folderID, bookID: book.id)
                books.removeAll { $0.id == book.id }
              } label: {
                Label("Remove", systemImage: "folder.badge.minus")
              }
            }
          }
        }
        .scrollContentBackground(.hidden)
      }
    }
    .background(theme.colors.background.page.ignoresSafeArea())
    .navigationTitle(folder?.name ?? "Folder")
    .task(id: folder?.bookIDs ?? []) {
      await loadBooks()
    }
  }

  private func loadBooks() async {
    guard let bookIDs = folder?.bookIDs, !bookIDs.isEmpty else {
      books = []
      return
    }
    isLoading = true
    var loaded: [Book] = []
    for bookID in bookIDs {
      if let book = try? await Audiobookshelf.shared.books.fetch(id: bookID) {
        loaded.append(book)
      }
    }
    books = loaded
    isLoading = false
  }
}
