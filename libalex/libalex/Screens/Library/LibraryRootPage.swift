import API
import Combine
import SwiftUI

struct LibraryRootPage: View {
  @Environment(\.appTheme) var theme
  @Environment(\.isPartiallyFolded) private var isPartiallyFolded

  enum LibraryType: CaseIterable {
    case library
    case authors
    case narrators
    case folders

    var title: String {
      switch self {
      case .library: "Library"
      case .authors: "Authors"
      case .narrators: "Narrators"
      case .folders: "Folders"
      }
    }

    var systemImage: String {
      switch self {
      case .library: "books.vertical"
      case .authors: "person.2"
      case .narrators: "mic"
      case .folders: "folder"
      }
    }

    var next: LibraryType {
      let all = LibraryType.allCases
      let index = all.firstIndex(of: self) ?? 0
      return all[(index + 1) % all.count]
    }
  }

  @ObservedObject var model: Model
  @ObservedObject private var libraries = Audiobookshelf.shared.libraries

  var body: some View {
    NavigationStack(path: $model.path) {
      LibraryRootContent(selected: $model.selected)
        .id(libraries.current?.id)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.colors.background.page.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: isPartiallyFolded ? .topBarLeading : .principal) {
            let menu = Menu {
              Picker("Library Type", selection: $model.selected) {
                ForEach(LibraryType.allCases, id: \.self) { type in
                  Label(type.title, systemImage: type.systemImage)
                    .tag(type)
                }
              }
            } label: {
              HStack(spacing: 5) {
                Text(model.selected.title)
                  .fontWeight(.semibold)
                Image(systemName: "chevron.down")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(.secondary)
              }
              .padding(.horizontal, 14)
              .padding(.vertical, 7)
            }
            .tint(.primary)

            if #available(iOS 26.0, *) {
              menu.glassEffect(.regular.interactive(), in: .capsule)
            } else {
              menu
            }
          }
          .sharedBackgroundHidden()
        }
        .navigationDestinations()
    }
  }
}

private struct LibraryRootContent: View {
  @Binding var selected: LibraryRootPage.LibraryType

  @StateObject private var library = LibraryPageModel()
  @StateObject private var authors = AuthorsPageModel()
  @StateObject private var narrators = NarratorsPageModel()

  var body: some View {
    ZStack {
      switch selected {
      case .library:
        LibraryPage(model: library)
          .transition(.opacity)
      case .authors:
        AuthorsPage(model: authors)
          .transition(.opacity)
      case .narrators:
        NarratorsPage(model: narrators)
          .transition(.opacity)
      case .folders:
        FoldersPage()
          .transition(.opacity)
      }
    }
    .animation(.easeInOut(duration: 0.2), value: selected)
  }
}

extension LibraryRootPage {
  @Observable
  class Model: ObservableObject {
    var selected: LibraryType = .library
    var path = NavigationPath()

    func onTabItemTapped() {
      if path.isEmpty {
        selected = selected.next
      } else {
        path = NavigationPath()
      }
    }
  }
}
