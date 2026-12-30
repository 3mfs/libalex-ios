import API
import Combine
import LucidePlus
import SwiftUI

struct LibraryPage: View {
  @Environment(\.appTheme) var theme
  @ObservedObject private var preferences = UserPreferences.shared

  @ObservedObject var model: Model

  var body: some View {
    if model.isRoot {
      content
        .conditionalSearchable(
          text: $model.search.searchText,
          prompt: "Search books, series, and authors"
        )
        .refreshable {
          await model.refresh()
        }
    } else {
      content
    }
  }

  var content: some View {
    Group {
      if model.isRoot && !model.search.searchText.isEmpty {
        SearchView(model: model.search)
      } else {
        if model.isLoading && model.items.isEmpty {
          ProgressView("Loading books...")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.items.isEmpty, !model.isLoading, model.filters?.selectedFilter != nil {
          ContentUnavailableView(
            "No Books Found",
            systemImage: "magnifyingglass",
            description: Text("No books match your search.")
          )
        } else if model.items.isEmpty, !model.isLoading {
          ContentUnavailableView(
            "No Books Found",
            systemImage: "books.vertical",
            description: Text("Your library appears to be empty or no library is selected.")
          )
        } else {
          libraryView
        }
      }
    }
    .background(theme.colors.background.page.ignoresSafeArea())
    .navigationTitle(navigationTitle)
    .onChange(of: preferences.collapseSeriesInLibrary) { _, _ in
      if model.showCollapseSeries {
        model.onCollapseSeriesToggled()
      }
    }
    .sheet(isPresented: $model.showingFilterSelection) {
      if let filters = model.filters {
        NavigationStack {
          FilterPicker(model: filters)
        }
      }
    }
    .sheet(item: $model.collectionSelector) { selector in
      CollectionSelectorSheet(model: selector)
    }
    .toolbar {
      if model.isSelecting {
        ToolbarItem(placement: .topBarLeading) {
          Button {
            model.onCancelSelectTapped()
          } label: {
            Text("Cancel")
          }
          .tint(.primary)
        }
      } else if model.isRoot {
        ToolbarItem(placement: .topBarLeading) {
          Button {
            model.onFilterButtonTapped()
          } label: {
            LucideLabel(
              verbatim: model.filters?.selectedFilter?.title ?? String(localized: "All"),
              icon: .listFilter,
              size: 20,
              strokeWidth: model.filters?.selectedFilter?.title == nil ? 1.9 : 2.3
            )
          }
          .tint(.primary)
        }
      } else {
        ToolbarItem(placement: .topBarTrailing) {
          ConfirmationButton(
            confirmation: .init(
              title: "Download All Books",
              message: "This will download all books in this collection. This may use significant storage space.",
              action: "Download All"
            ),
            action: model.onDownloadAllTapped
          ) {
            LucideLabel("Download All", icon: .circleArrowDown, size: 20, strokeWidth: 1.9)
          }
          .tint(.primary)
        }

        if #available(iOS 26.0, *) {
          ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
      }

      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Toggle(
            isOn: Binding(
              get: { preferences.libraryDisplayMode == .card },
              set: { isOn in
                if isOn && preferences.libraryDisplayMode != .card {
                  model.onDisplayModeTapped()
                }
              }
            )
          ) {
            LucideLabel("Grid View", icon: .layoutGrid)
          }

          Toggle(
            isOn: Binding(
              get: { preferences.libraryDisplayMode == .row },
              set: { isOn in
                if isOn && preferences.libraryDisplayMode != .row {
                  model.onDisplayModeTapped()
                }
              }
            )
          ) {
            LucideLabel("List View", icon: .rows2)
          }

          if !model.sortOptions.isEmpty {
            Divider()

            Menu("Sort By") {
              ForEach(model.sortOptions, id: \.self) { sortBy in
                if model.currentSort == sortBy {
                  Button(action: { model.onSortOptionTapped(sortBy) }) {
                    LucideLabel(resource: sortBy.displayTitle, icon: model.ascending ? .chevronUp : .chevronDown)
                  }
                } else {
                  Button(sortBy.displayTitle, action: { model.onSortOptionTapped(sortBy) })
                }
              }
            }
          }

          if model.isSelecting {
            Divider()

            Button(action: model.onSelectAllTapped) {
              LucideLabel(
                model.selectedIDs.count == model.selectableCount ? "Unselect All" : "Select All",
                icon: model.selectedIDs.count == model.selectableCount ? .circle : .circleCheck
              )
            }

            if !model.selectedIDs.isEmpty {
              Divider()

              if model.actions.contains(.addToCollection) {
                Button(action: { model.onAddSelectionTapped(mode: .collections) }) {
                  LucideLabel("Add to Collection", icon: .layers)
                }
              }

              if model.actions.contains(.addToPlaylist) {
                Button(action: { model.onAddSelectionTapped(mode: .playlists) }) {
                  LucideLabel("Add to Playlist", icon: .listMusic)
                }
              }
            }
          } else {
            if model.actions.contains(.addToPlaylist),
              !(model.isRoot && preferences.collapseSeriesInLibrary)
            {
              Divider()

              Button(action: { model.onSelectTapped() }) {
                LucideLabel("Select", icon: .circleCheck)
              }
            }

            if model.showCollapseSeries {
              Divider()

              Toggle(isOn: $preferences.collapseSeriesInLibrary) {
                LucideLabel("Collapse Series", icon: .layers)
              }
            }
          }

          if showsPlayAction || model.actions.contains(.resetProgress) || model.actions.contains(.markAsFinished) {
            Divider()
          }

          if showsPlayAction {
            Button(action: hasSelection ? model.onPlaySelectedTapped : model.onPlayAllTapped) {
              LucideLabel(hasSelection ? "Play Selected" : "Play All", icon: .play)
            }

            Button(action: model.onAddToQueueTapped) {
              LucideLabel(hasSelection ? "Queue Selected" : "Queue All", icon: .listPlus)
            }
          }

          if model.actions.contains(.resetProgress) {
            Button(action: model.onResetAllProgressTapped) {
              LucideLabel(hasSelection ? "Reset Selected Progress" : "Reset All Progress", icon: .rotateCcw)
            }
          }

          if model.actions.contains(.markAsFinished) {
            Button(action: model.onMarkAllFinishedTapped) {
              LucideLabel(hasSelection ? "Mark Selected as Finished" : "Mark All as Finished", icon: .shieldCheck)
            }
          }

          if model.isRoot, !model.isSelecting {
            Divider()

            Button(action: model.onScanLibraryTapped) {
              LucideLabel("Scan Library", icon: .refreshCw)
            }
          }
        } label: {
          Image.lucide(.ellipsis, size: 20, strokeWidth: 2)
        }
        .queueChoiceDialog($model.queueChoice, onSelect: model.onQueueChoiceSelected)
        .tint(.primary)
      }
    }
    .onAppear {
      model.onAppear()
    }
    .onChange(of: preferences.libraryFilter) { _, newFilter in
      guard model.isRoot else { return }
      model.onFilterPreferenceChanged(newFilter)
    }
  }

  var libraryView: some View {
    ScrollView {
      VStack {
        if let countLabel {
          countLabel
            .font(.title2.bold())
            .foregroundColor(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        if model.isRoot {
          LibraryView(
            items: model.items,
            displayMode: preferences.libraryDisplayMode == .card ? .grid : .list,
            hasMorePages: model.hasMorePages,
            pageLoadFailed: model.pageLoadFailed,
            onLoadMore: model.loadNextPageIfNeeded,
            isSelecting: model.isSelecting,
            selectedIDs: model.selectedIDs,
            onToggleSelection: model.onToggleSelection
          )
        } else {
          LibraryView(
            items: model.items,
            displayMode: preferences.libraryDisplayMode == .card ? .grid : .list,
            hasMorePages: model.hasMorePages,
            pageLoadFailed: model.pageLoadFailed,
            onLoadMore: model.loadNextPageIfNeeded,
            isSelecting: model.isSelecting,
            selectedIDs: model.selectedIDs,
            onToggleSelection: model.onToggleSelection
          )
          .searchable(
            text: $model.search.searchText,
            prompt: "Filter books"
          )
          .onChange(of: model.search.searchText) { _, newValue in
            model.onSearchChanged(newValue)
          }
        }
      }
      .padding(.horizontal)
      .padding(.top)
      .padding(.bottom, 80)
      .environment(\.itemDisplayMode, preferences.libraryDisplayMode)
    }
  }

  var countLabel: Text? {
    if model.isSelecting {
      return Text("\(model.selectedIDs.count) of \(model.selectableCount) selected")
    } else if let total = model.totalCount {
      switch model.kind {
      case .books:
        if model.isRoot && preferences.collapseSeriesInLibrary {
          return Text("^[\(total) item](inflect: true)")
        } else {
          return Text("^[\(total) book](inflect: true)")
        }
      case .podcasts:
        return Text("^[\(total) podcast](inflect: true)")
      }
    } else {
      return nil
    }
  }

  var hasSelection: Bool {
    model.isSelecting && !model.selectedIDs.isEmpty
  }

  var showsPlayAction: Bool {
    hasSelection || (model.actions.contains(.playAll) && !model.isSelecting && !model.items.isEmpty)
  }

  var navigationTitle: String {
    if model.isRoot {
      ""
    } else if model.isSelecting {
      selectionTitle
    } else {
      model.title
    }
  }

  var selectionTitle: String {
    if model.selectedIDs.isEmpty {
      String(localized: "Select Items")
    } else {
      String(localized: "\(model.selectedIDs.count) Selected")
    }
  }
}

extension LibraryPage {
  @Observable
  class Model: ObservableObject {
    enum Kind {
      case books
      case podcasts
    }

    struct Actions: OptionSet {
      let rawValue: Int

      static let markAsFinished = Actions(rawValue: 1 << 0)
      static let resetProgress = Actions(rawValue: 1 << 1)
      static let addToPlaylist = Actions(rawValue: 1 << 2)
      static let addToCollection = Actions(rawValue: 1 << 3)
      static let playAll = Actions(rawValue: 1 << 4)
    }

    var isLoading: Bool
    var hasMorePages: Bool
    var pageLoadFailed: Bool = false
    var totalCount: Int?
    var kind: Kind = .books

    var isRoot: Bool

    var sortOptions: [SortBy]
    var currentSort: SortBy?
    var ascending: Bool = true

    var title: String

    var items: [LibraryView.Item]
    var search: SearchView.Model

    var showCollapseSeries: Bool
    var actions: Actions = []

    var filters: FilterPicker.Model?
    var showingFilterSelection: Bool = false

    var isSelecting: Bool = false
    var selectedIDs: [String] = []
    var collectionSelector: CollectionSelectorSheet.Model?
    var queueChoice: QueueChoice?

    var selectableCount: Int {
      items.count { if case .book = $0 { true } else { false } }
    }

    func onAppear() {}
    func refresh() async {}
    func onSortOptionTapped(_ sortBy: SortBy) {}
    func onSearchChanged(_ searchText: String) {}
    func loadNextPageIfNeeded() {}
    func onDisplayModeTapped() {}
    func onCollapseSeriesToggled() {}
    func onDownloadAllTapped() {}
    func onPlayAllTapped() {}
    func onPlaySelectedTapped() {}
    func onAddToQueueTapped() {}
    func onQueueChoiceSelected(_ choice: QueueChoice, scope: QueueChoice.Scope) {}
    func onResetAllProgressTapped() {}
    func onMarkAllFinishedTapped() {}
    func onScanLibraryTapped() {}
    func onFilterButtonTapped() {}
    func onFilterPreferenceChanged(_ filter: FilterPicker.Model.Filter) {}
    func onSelectTapped() {}
    func onCancelSelectTapped() {}
    func onSelectAllTapped() {}
    func onToggleSelection(_ id: String) {}
    func onAddSelectionTapped(mode: CollectionMode) {}

    init(
      isLoading: Bool = true,
      hasMorePages: Bool = false,
      isRoot: Bool = true,
      sortOptions: [SortBy] = [],
      currentSort: SortBy? = nil,
      showCollapseSeries: Bool = false,
      items: [LibraryView.Item] = [],
      search: SearchView.Model = SearchView.Model(),
      filters: FilterPicker.Model? = nil,
      title: String = "Library"
    ) {
      self.isLoading = isLoading
      self.hasMorePages = hasMorePages
      self.isRoot = isRoot
      self.sortOptions = sortOptions
      self.showCollapseSeries = showCollapseSeries
      self.currentSort = currentSort
      self.items = items
      self.search = search
      self.filters = filters
      self.title = title
    }
  }
}

extension LibraryPage.Model: Hashable {
  static func == (lhs: LibraryPage.Model, rhs: LibraryPage.Model) -> Bool {
    ObjectIdentifier(lhs) == ObjectIdentifier(rhs)
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(ObjectIdentifier(self))
  }
}

extension LibraryPage.Model {
  static var mock: LibraryPage.Model {
    let sampleItems: [LibraryView.Item] = [
      .book(
        BookCard.Model(
          title: "The Lord of the Rings",
          details: "J.R.R. Tolkien",
          cover: Cover.Model(url: URL(string: "https://m.media-amazon.com/images/I/51YHc7SK5HL._SL500_.jpg"))
        )
      ),
      .book(
        BookCard.Model(
          title: "Dune",
          details: "Frank Herbert",
          cover: Cover.Model(url: URL(string: "https://m.media-amazon.com/images/I/41rrXYM-wHL._SL500_.jpg"))
        )
      ),
      .series(SeriesCard.Model.mock),
      .book(
        BookCard.Model(
          title: "Foundation",
          details: "Isaac Asimov",
          cover: Cover.Model(url: URL(string: "https://m.media-amazon.com/images/I/51I5xPlDi9L._SL500_.jpg"))
        )
      ),
    ]

    let model = LibraryPage.Model(items: sampleItems)
    model.totalCount = sampleItems.count
    return model
  }
}

extension SortBy {
  var displayTitle: LocalizedStringResource {
    switch self {
    case .title: "Title"
    case .authorName: "Author Name"
    case .authorNameLF: "Author (Last, First)"
    case .author: "Author"
    case .publishedYear: "Published Year"
    case .addedAt: "Date Added"
    case .size: "File Size"
    case .duration: "Duration"
    case .numEpisodes: "# of Episodes"
    case .updatedAt: "Last Updated"
    case .progress: "Progress: Last Update"
    case .progressFinishedAt: "Progress: Finished"
    case .progressCreatedAt: "Progress: Started"
    case .birthtime: "File Birthtime"
    case .modified: "File Modified"
    case .random: "Randomly"
    }
  }
}

#Preview("LibraryPage - Loading") {
  LibraryPage(model: .init(isLoading: true))
}

#Preview("LibraryPage - Empty") {
  LibraryPage(model: .init())
}

#Preview("LibraryPage - With Books") {
  LibraryPage(model: .mock)
}
