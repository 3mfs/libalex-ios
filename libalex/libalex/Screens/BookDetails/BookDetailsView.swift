import API
import Combine
import CoreNFC
import LucidePlus
import Models
import Nuke
import RichText
import SwiftUI

struct BookDetailsView: View {
  @Environment(\.appTheme) var theme
  @Environment(\.colorScheme) private var systemColorScheme

  @StateObject var model: Model

  @State private var collectionSelector: CollectionMode?
  @State private var selectedTabIndex: Int = 0
  @State private var isDescriptionExpanded: Bool = false
  @State private var isShowingFullScreenCover = false
  @State private var showNavTitle = false
  @State private var artPalette: BookArtPalette?
  @Namespace private var coverNamespace

  init(model: Model) {
    _model = StateObject(wrappedValue: model)
    let initialPalette = BookArtPalette.resolveImmediately(
      bookID: model.bookID,
      coverURL: model.coverURL
    )
    _artPalette = State(initialValue: initialPalette)
  }

  private var usesDarkTheme: Bool {
    artPalette != nil || model.coverURL != nil
  }

  private var effectiveColorScheme: SwiftUI.ColorScheme {
    usesDarkTheme ? .dark : systemColorScheme
  }

  var body: some View {
    GeometryReader { proxy in
      if proxy.size.width > proxy.size.height, proxy.size.width >= 700 {
        landscapeLayout(
          coverWidth: proxy.leadingPanelWidth ?? proxy.size.width / 2,
          showsActionButtonsUnderCover: proxy.size.height + proxy.safeAreaInsets.bottom >= 500
        )
      } else {
        portraitLayout
      }
    }
    .environment(\.colorScheme, effectiveColorScheme)
    .toolbarColorScheme(usesDarkTheme ? .dark : nil, for: .navigationBar)
    .background {
      ZStack {
        if let artPalette {
          LinearGradient(
            stops: [
              .init(color: artPalette.primary, location: 0.0),
              .init(color: artPalette.secondary, location: 0.52),
              .init(color: artPalette.deepBackground, location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          )
          .transition(.opacity)
        } else if model.coverURL != nil {
          Color(white: 0.14)
        } else {
          theme.colors.background.page
        }
      }
      .ignoresSafeArea()
    }
    .environment(\.bookArtPalette, artPalette)
    .task(id: model.coverURL) {
      await loadArtPalette(for: model.coverURL)
    }
    .fullScreenCover(item: $model.ebookReader) { model in
      NavigationStack {
        EbookReaderView(model: model)
      }
    }
    .fullScreenCover(isPresented: $isShowingFullScreenCover) {
      if let coverURL = model.coverURL {
        FullScreenCoverView(coverURL: coverURL)
          .zoomTransition(sourceID: "cover", in: coverNamespace)
      }
    }
    .overlay {
      if model.isLoading {
        ProgressView("Loading book details...")
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(
            (usesDarkTheme ? Color(white: 0.14) : theme.colors.background.page)
              .ignoresSafeArea()
          )
          .environment(\.colorScheme, effectiveColorScheme)
      } else if let error = model.error {
        ContentUnavailableView {
          LucideLabel("Unable to Load Book", icon: .triangleExclamationPoint, size: 22)
        } description: {
          Text(error)
        } actions: {
          Button("Try Again") {
            model.onAppear()
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.colors.background.page.ignoresSafeArea())
      }
    }
    .toolbar {
      ToolbarItem(placement: .principal) {
        Text(model.title)
          .font(.headline)
          .lineLimit(1)
          .opacity(showNavTitle ? 1 : 0)
          .animation(.easeInOut(duration: 0.2), value: showNavTitle)
      }

      if model.downloadState != .downloaded {
        ToolbarItem(placement: .topBarTrailing) {
          Button {
            model.onDownloadTapped()
          } label: {
            switch model.downloadState {
            case .notDownloaded:
              LucideLabel("Download", icon: .circleArrowDown, size: 20, strokeWidth: 1.9)
            case .downloading:
              LucideLabel("Cancel", icon: .circleStop, size: 20, strokeWidth: 1.9)
            case .downloaded:
              EmptyView()
            }
          }
          .tint(.primary)
        }

        if #available(iOS 26.0, *) {
          ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
      }

      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          if model.actions.contains(.editMetadata) {
            Button(action: model.onEditMetadataTapped) {
              LucideLabel("Edit Metadata", icon: .pencil)
            }
          }

          if model.actions.contains(.addToCollection) {
            Button(action: { collectionSelector = .collections }) {
              LucideLabel("Add to Collection", icon: .layers)
            }
          }

          Button(action: { collectionSelector = .playlists }) {
            LucideLabel("Add to Playlist", icon: .listPlus)
          }

          if model.actions.contains(.viewBookmarks) {
            Button(action: { model.bookmarks?.isPresented = true }) {
              LucideLabel("Your Bookmarks", icon: .bookmark)
            }
          }

          Button(action: { model.onDownloadTapped() }) {
            switch model.downloadState {
            case .downloading:
              LucideLabel("Cancel", icon: .circleStop)
            case .downloaded:
              LucideLabel("Remove Download", icon: .trash)
            case .notDownloaded:
              LucideLabel("Download", icon: .circleArrowDown)
            }
          }

          if model.actions.contains(.downloadToWatch) {
            Button(action: model.onDownloadToWatchTapped) {
              LucideLabel("Download to Apple Watch", icon: .watch)
            }
          }

          if model.actions.contains(.addToQueue) {
            Button(action: model.onAddToQueueTapped) {
              LucideLabel("Add to Queue", icon: .listPlus)
            }
          } else if model.actions.contains(.removeFromQueue) {
            Button(action: model.onRemoveFromQueueTapped) {
              LucideLabel("Remove from Queue", icon: .listMinus)
            }
          }

          if model.actions.contains(.markAsFinished) {
            Button(action: model.onMarkFinishedTapped) {
              LucideLabel("Mark as Finished", icon: .shieldCheck)
            }
          }

          if model.actions.contains(.resetProgress) {
            Button(action: model.onResetProgressTapped) {
              LucideLabel("Reset Progress", icon: .rotateCcw)
            }
          }

          shareActions

          ereaderDevices

          if model.actions.contains(.writeNFCTag) {
            Divider()

            Button(action: model.onWriteTagTapped) {
              LucideLabel("Write NFC tag", icon: .nfc)
            }
          }
        } label: {
          LucideLabel("More", icon: .ellipsis, size: 20, strokeWidth: 2)
        }
        .tint(.primary)
      }
    }
    .background(
      DarkBackdropLifecycleObserver(isEnabled: usesDarkTheme)
        .allowsHitTesting(false)
    )
    .sheet(item: $collectionSelector) { mode in
      CollectionSelectorSheet(
        model: CollectionSelectorSheetModel(bookID: model.bookID, mode: mode)
      )
    }
    .sheet(
      isPresented: Binding(
        get: { model.bookmarks?.isPresented ?? false },
        set: { newValue in model.bookmarks?.isPresented = newValue }
      )
    ) {
      if let bookmarks = model.bookmarks {
        BookmarkViewerSheet(model: bookmarks)
      }
    }
    .sheet(item: $model.editMetadataSheet) { sheetModel in
      EditBookMetadataSheet(model: sheetModel)
    }
    .onAppear(perform: model.onAppear)
  }

  private var portraitLayout: some View {
    ScrollView {
      VStack(spacing: 20) {
        heroCover
          .padding(.top, 8)

        contentSections(showsActionButtons: true)
      }
      .padding(.horizontal)
      .padding(.bottom, 120)
    }
  }

  private func landscapeLayout(coverWidth: CGFloat, showsActionButtonsUnderCover: Bool) -> some View {
    HStack(spacing: 0) {
      simpleCover(width: coverWidth, showsActionButtons: showsActionButtonsUnderCover)

      ScrollView {
        contentSections(showsActionButtons: !showsActionButtonsUnderCover)
          .padding()
      }
      .background {
        if artPalette == nil {
          theme.colors.background.page.ignoresSafeArea()
        }
      }
    }
  }

  private func contentSections(showsActionButtons: Bool) -> some View {
    VStack(spacing: 20) {
      VStack(spacing: 6) {
        title
        authorByline
        heroMetaLine
      }

      if showsActionButtons {
        actionButtons
      }

      if let progressCard = model.progressCard {
        ProgressCard(model: progressCard)
      }
      if let description = model.description {
        descriptionSection(description)
      }
      MetadataSection(model: model.metadata)
      narratorsSection
      if let genres = model.genres, !genres.isEmpty {
        genresSection(genres)
      }
      if let tags = model.tags, !tags.isEmpty {
        tagsSection(tags)
      }
      if !model.tabs.isEmpty {
        contentTabsSection
      }
    }
    .buttonStyle(.plain)
  }

  private var title: some View {
    var result = Text(model.title)
      .font(.title2)
      .fontWeight(.bold)

    if model.flags.contains(.explicit) {
      result =
        result
        + Text(verbatim: " ")
        + Text(Image(systemName: "e.square.fill"))
        .font(.footnote)
        .baselineOffset(6)
        .foregroundStyle(.secondary)
    }

    if model.flags.contains(.abridged) {
      result =
        result
        + Text(verbatim: " ")
        + Text(Image(systemName: "a.square.fill"))
        .font(.footnote)
        .baselineOffset(6)
        .foregroundStyle(.secondary)
    }

    return VStack(alignment: .center, spacing: 4) {
      let titleText = result
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, alignment: .center)

      if #available(iOS 18.0, *) {
        titleText.onScrollVisibilityChange(threshold: 0.2) { isVisible in
          showNavTitle = !isVisible
        }
      } else {
        titleText
      }

      if let subtitle = model.subtitle {
        Text(subtitle)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .frame(maxWidth: .infinity, alignment: .center)
      }
    }
  }

  @ViewBuilder
  private var authorByline: some View {
    if !model.authors.isEmpty {
      FlowLayout(spacing: 6, alignment: .center) {
        ForEach(Array(model.authors.enumerated()), id: \.element.id) { index, author in
          HStack(spacing: 0) {
            NavigationLink(
              value: NavigationDestination.author(
                id: author.id,
                name: author.name,
                libraryID: model.libraryID
              )
            ) {
              Text(author.name)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary.opacity(0.88))
                .lineLimit(1)
            }
            .disabled(model.libraryID == nil)

            if index < model.authors.count - 1 {
              Text(verbatim: ",")
                .font(.body.weight(.medium))
                .foregroundStyle(.primary.opacity(0.88))
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .center)
    }
  }

  private var contentTabsSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      if model.tabs.count > 1 {
        Picker("Content", selection: $selectedTabIndex) {
          ForEach(Array(model.tabs.enumerated()), id: \.offset) { index, tab in
            Text(tab.title).tag(index)
          }
        }
        .pickerStyle(.segmented)
      } else if let firstTab = model.tabs.first {
        Text(firstTab.title)
          .font(.headline)
      }

      if model.tabs.indices.contains(selectedTabIndex) {
        switch model.tabs[selectedTabIndex] {
        case .chapters(let chaptersModel):
          ChaptersContent(model: chaptersModel)
        case .tracks(let tracksModel):
          TracksContent(model: tracksModel)
        case .ebooks(let ebooksModel):
          EbooksContent(model: ebooksModel)
        case .sessions(let sessionsModel):
          SessionsContent(model: sessionsModel)
        }
      }
    }
    .onChange(of: model.tabs.count) { _, newCount in
      if selectedTabIndex >= newCount {
        selectedTabIndex = 0
      }
    }
  }

  private var coverDownloadProgress: Double? {
    if case .downloading(let progress) = model.downloadState {
      return progress
    }
    return nil
  }

  private var heroCover: some View {
    Cover(
      model: Cover.Model(
        url: model.coverURL,
        title: model.title,
        author: model.authors.map(\.name).joined(separator: ", "),
        progress: model.progress.audio > 0 ? model.progress.audio : model.progress.ebook,
        downloadProgress: coverDownloadProgress
      ),
      style: .plain
    )
    .zoomTransitionSource(id: "cover", in: coverNamespace)
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .shadow(color: .black.opacity(0.38), radius: 24, y: 12)
    .frame(width: 236, height: 236)
    .onTapGesture {
      guard model.coverURL != nil else { return }
      isShowingFullScreenCover = true
    }
    .frame(maxWidth: .infinity)
  }

  private func simpleCover(width: CGFloat, showsActionButtons: Bool) -> some View {
    VStack {
      Cover(
        model: Cover.Model(
          url: model.coverURL,
          title: model.title,
          author: model.authors.map(\.name).joined(separator: ", "),
          progress: model.progress.audio > 0 ? model.progress.audio : model.progress.ebook,
          downloadProgress: coverDownloadProgress
        ),
        style: .plain
      )
      .zoomTransitionSource(id: "cover", in: coverNamespace)
      .aspectRatio(1, contentMode: .fit)
      .frame(maxWidth: width * 2 / 3, maxHeight: width * 2 / 3)
      .shadow(radius: 4)
      .padding()
      .onTapGesture {
        guard model.coverURL != nil else { return }
        isShowingFullScreenCover = true
      }

      if showsActionButtons {
        actionButtons
          .buttonStyle(.plain)
          .frame(maxWidth: width * 2 / 3)
          .padding([.horizontal, .bottom])
      }
    }
    .frame(width: width)
    .frame(maxHeight: .infinity)
    .background {
      if artPalette == nil {
        LazyImage(url: model.coverURL) { state in
          state.image?
            .resizable()
            .scaledToFill()
            .blur(radius: 5)
            .opacity(0.3)
        }
      }
    }
    .ignoresSafeArea(edges: .vertical)
  }

  @ViewBuilder
  private var heroMetaLine: some View {
    let extras = [model.metadata.publishedYear, model.metadata.durationText].compactMap { $0 }
    if !model.series.isEmpty || !extras.isEmpty {
      FlowLayout(spacing: 5, alignment: .center) {
        ForEach(Array(model.series.enumerated()), id: \.element.id) { index, series in
          HStack(spacing: 5) {
            NavigationLink(
              value: NavigationDestination.series(
                id: series.id,
                name: series.name,
                libraryID: model.libraryID
              )
            ) {
              Text(
                series.sequence.isEmpty
                  ? series.name : "\(series.name) #\(series.sequence)"
              )
              .font(.footnote.weight(.medium))
              .foregroundStyle(.primary.opacity(0.72))
              .lineLimit(1)
            }
            .disabled(model.libraryID == nil)

            if index < model.series.count - 1 || !extras.isEmpty {
              Text(verbatim: "·")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary.opacity(0.5))
            }
          }
        }

        ForEach(Array(extras.enumerated()), id: \.offset) { index, value in
          HStack(spacing: 5) {
            Text(value)
              .font(.footnote.weight(.medium))
              .foregroundStyle(.primary.opacity(0.68))
              .lineLimit(1)

            if index < extras.count - 1 {
              Text(verbatim: "·")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary.opacity(0.5))
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .center)
    }
  }

  @ViewBuilder
  private var narratorsSection: some View {
    if model.metadata.hasAudio && !model.narrators.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text("Narrated By")
          .font(.headline)

        FlowLayout(spacing: 8, alignment: .leading) {
          ForEach(model.narrators, id: \.self) { narrator in
            NavigationLink(value: NavigationDestination.narrator(name: narrator, libraryID: model.libraryID)) {
              Chip(
                title: narrator,
                icon: "person.wave.2.fill",
                color: usesDarkTheme ? .white.opacity(0.8) : .blue,
                mode: .small
              )
              .accessibilityLabel("\(narrator) narrator")
            }
            .disabled(model.libraryID == nil)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .textSelection(.enabled)
    }
  }

  @ViewBuilder
  private var actionButtons: some View {
    if #available(iOS 26.0, *) {
      GlassEffectContainer(spacing: 14) {
        actionButtonsRow
      }
    } else {
      actionButtonsRow
    }
  }

  private var actionButtonsRow: some View {
    VStack(spacing: 12) {
      HStack(spacing: 14) {
        leftCircleAction

        if model.metadata.hasAudio {
          playButton
        }

        rightCircleAction
      }

      if isNarrationButtonVisible {
        narrationGlassButton
      }
    }
    .frame(maxWidth: .infinity, alignment: .center)
  }

  @ViewBuilder
  private var leftCircleAction: some View {
    if model.metadata.isEbook {
      circleGlassButton(icon: .bookOpen, label: "Read", action: model.onReadTapped)
    } else if model.actions.contains(.viewBookmarks) {
      circleGlassButton(icon: .bookmark, label: "Your Bookmarks") {
        model.bookmarks?.isPresented = true
      }
    } else if model.downloadState == .notDownloaded {
      circleGlassButton(icon: .download, label: "Download", action: model.onDownloadTapped)
    }
  }

  @ViewBuilder
  private var rightCircleAction: some View {
    if model.actions.contains(.addToQueue) {
      circleGlassButton(icon: .plus, label: "Add to Queue", action: model.onAddToQueueTapped)
    } else if model.actions.contains(.removeFromQueue) {
      circleGlassButton(
        icon: .check,
        label: "Remove from Queue",
        action: model.onRemoveFromQueueTapped
      )
    }
  }

  private func circleGlassButton(
    icon lucideIcon: LucideIconData,
    label: LocalizedStringKey,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      let icon = LucideIcon(lucideIcon, size: 20, strokeWidth: 2)
        .foregroundStyle(.primary)
        .frame(width: 48, height: 48)

      if #available(iOS 26.0, *) {
        icon
          .glassEffect(.regular.interactive(), in: .circle)
      } else {
        icon
          .background(
            artPalette != nil ? Color.white.opacity(0.16) : Color.primary.opacity(0.08),
            in: .circle
          )
      }
    }
    .accessibilityLabel(label)
  }

  private var playButton: some View {
    Button(action: model.onPlayTapped) {
      Label {
        Text(playButtonText)
          .font(.body.weight(.semibold))
      } icon: {
        LucideIcon(model.isPlaying ? LucideIconData.pause : LucideIconData.play, size: 16, strokeWidth: 2.3)
      }
      .foregroundStyle(Color.black)
      .frame(minWidth: 168)
      .padding(.horizontal, 32)
      .padding(.vertical, 14)
      .background(Color.white, in: .capsule)
      .overlay(alignment: .bottom) {
        if model.progress.audio >= 0.01, model.progress.audio < 1.0 {
          GeometryReader { geometry in
            let trackWidth = max(0, geometry.size.width - 44)
            ZStack(alignment: .leading) {
              Capsule()
                .fill(Color.black.opacity(0.12))
              Capsule()
                .fill(artPalette?.lightAccent ?? Color.black)
                .frame(width: trackWidth * model.progress.audio)
            }
            .frame(width: trackWidth, height: 3)
            .frame(maxWidth: .infinity, alignment: .center)
          }
          .frame(height: 3)
          .padding(.bottom, 5)
        }
      }
      .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
    }
  }

  private var narrationGlassButton: some View {
    Button(action: model.onDownloadTapped) {
      narrationButtonLabel
        .font(.body.weight(.semibold))
        .foregroundStyle(Color.black)
        .frame(minWidth: 200)
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .background(Color.white, in: .capsule)
        .overlay(alignment: .bottom) {
          if let progress = coverDownloadProgress, progress >= 0.01, progress < 1.0 {
            GeometryReader { geometry in
              let trackWidth = max(0, geometry.size.width - 44)
              ZStack(alignment: .leading) {
                Capsule()
                  .fill(Color.black.opacity(0.12))
                Capsule()
                  .fill(artPalette?.lightAccent ?? Color.black)
                  .frame(width: trackWidth * progress)
              }
              .frame(width: trackWidth, height: 3)
              .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(height: 3)
            .padding(.bottom, 5)
            .animation(.linear(duration: 0.5), value: progress)
          }
        }
        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
    }
    .disabled(model.isPreparingNarration)
  }

  private var isNarrationButtonVisible: Bool {
    model.metadata.narrationSize != nil && !model.metadata.hasAudio
      && (model.downloadState != .downloaded || model.isPreparingNarration)
  }

  @ViewBuilder
  private var narrationButtonLabel: some View {
    if model.isPreparingNarration {
      Label {
        Text("Preparing Narration…")
      } icon: {
        ProgressView()
          .tint(.black)
      }
    } else if case .downloading = model.downloadState {
      LucideLabel("Downloading…", icon: .circleArrowDown)
    } else {
      LucideLabel("Download to Listen", icon: .circleArrowDown)
    }
  }

  private var playButtonText: LocalizedStringResource {
    if model.isPlaying {
      "Pause"
    } else if model.progressCard?.isFinished == true {
      "Listen Again"
    } else if model.progress.audio > 0 {
      "Continue Listening"
    } else {
      "Play"
    }
  }

  private func genresSection(_ genres: [String]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Genres")
        .font(.headline)

      FlowLayout(spacing: 8) {
        ForEach(genres, id: \.self) { genre in
          NavigationLink(value: NavigationDestination.genre(name: genre, libraryID: model.libraryID)) {
            Chip(
              title: genre,
              icon: "theatermasks.fill",
              color: usesDarkTheme ? .white.opacity(0.75) : .gray
            )
          }
          .disabled(model.libraryID == nil)
        }
      }
    }
  }

  private func tagsSection(_ tags: [String]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Tags")
        .font(.headline)

      FlowLayout(spacing: 8) {
        ForEach(tags, id: \.self) { tag in
          NavigationLink(value: NavigationDestination.tag(name: tag, libraryID: model.libraryID)) {
            Chip(
              title: tag,
              icon: "tag.fill",
              color: usesDarkTheme ? .white.opacity(0.75) : .gray
            )
          }
          .disabled(model.libraryID == nil)
        }
      }
    }
  }

  private func descriptionSection(_ description: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Description")
        .font(.headline)

      let css =
        usesDarkTheme
        ? "body { font: -apple-system-subheadline; color: rgba(255, 255, 255, 0.88); background: transparent; } a { color: #ffffff; }"
        : "body { font: -apple-system-subheadline; }"
      let text = RichText(
        html: description,
        configuration: Configuration(
          customCSS: css
        )
      )
      .frame(maxHeight: isDescriptionExpanded ? nil : 180, alignment: .top)
      .contentShape(.rect)
      .clipped()
      .allowsHitTesting(false)

      Group {
        if isDescriptionExpanded {
          text
        } else {
          text.mask(
            LinearGradient(
              stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.72),
                .init(color: .clear, location: 1),
              ],
              startPoint: .top,
              endPoint: .bottom
            )
          )
        }
      }
      .padding(14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .bookPaneCard(variant: .primary)
    }
    .contentShape(.rect)
    .onTapGesture {
      withAnimation(.easeInOut(duration: 0.25)) {
        isDescriptionExpanded.toggle()
      }
    }
    .textSelection(.enabled)
  }

  private func loadArtPalette(for url: URL?) async {
    if let cached = BookArtPalette.cached(for: model.bookID) {
      artPalette = cached
      return
    }
    guard let url else {
      artPalette = nil
      return
    }
    if let resolved = BookArtPalette.resolveImmediately(bookID: model.bookID, coverURL: url) {
      artPalette = resolved
      return
    }
    let request = ImageRequest(url: url, processors: [.resize(width: 60)])
    guard let image = try? await ImagePipeline.shared.image(for: request),
      let extracted = image.coverPalette
    else { return }

    let palette = BookArtPalette(extracted)
    BookArtPalette.store(palette, for: model.bookID)
    withAnimation(.easeInOut(duration: 0.3)) {
      artPalette = palette
    }
  }
}

extension BookDetailsView {
  private var sharePreview: SharePreview<Image, Never> {
    SharePreview(model.title, image: model.shareCoverImage ?? Image(systemName: "book.closed"))
  }

  @ViewBuilder
  private var shareActions: some View {
    if model.shareItems.count == 1, let item = model.shareItems.first {
      Divider()

      ShareLink(item: item, preview: sharePreview) {
        LucideLabel("Open Book in…", icon: .share)
      }
    } else if !model.shareItems.isEmpty {
      Divider()

      Menu {
        ForEach(model.shareItems) { item in
          ShareLink(item: item, preview: sharePreview) {
            if let lucide = AppSymbolMap.lucideIcon(for: item.icon) {
              LucideLabel(item.label, icon: lucide)
            } else {
              Label(item.label, systemImage: item.icon)
            }
          }
        }
      } label: {
        LucideLabel("Open Book in…", icon: .share)
      }
    }
  }

  @ViewBuilder
  private var ereaderDevices: some View {
    if model.actions.contains(.sendToEbook) {
      Divider()

      Menu {
        ForEach(model.ereaderDevices, id: \.self) { device in
          Button(device) {
            model.onSendToEbookTapped(device)
          }
        }
      } label: {
        LucideLabel("Send Ebook to", icon: .send)
      }
    }
  }
}

extension BookDetailsView {
  @Observable
  class Model: ObservableObject {
    struct Flags: OptionSet {
      let rawValue: Int

      static let explicit = Flags(rawValue: 1 << 0)
      static let abridged = Flags(rawValue: 1 << 1)
    }

    struct Actions: OptionSet {
      let rawValue: Int

      static let addToCollection = Actions(rawValue: 1 << 0)
      static let viewBookmarks = Actions(rawValue: 1 << 1)
      static let addToQueue = Actions(rawValue: 1 << 2)
      static let removeFromQueue = Actions(rawValue: 1 << 3)
      static let markAsFinished = Actions(rawValue: 1 << 4)
      static let resetProgress = Actions(rawValue: 1 << 5)
      static let writeNFCTag = Actions(rawValue: 1 << 6)
      static let sendToEbook = Actions(rawValue: 1 << 8)
      static let downloadToWatch = Actions(rawValue: 1 << 9)
      static let editMetadata = Actions(rawValue: 1 << 10)
    }

    let bookID: String
    var libraryID: String?
    var title: String
    var subtitle: String?
    var authors: [Author]
    var narrators: [String]
    var series: [Series]
    var coverURL: URL?
    var progress: (audio: Double, ebook: Double)
    var downloadState: DownloadManager.DownloadState
    var isLoading: Bool
    var isPlaying: Bool
    var shareItems: [BookShareItem] = []
    var shareCoverImage: Image? { nil }
    var flags: Flags
    var error: String?
    var genres: [String]?
    var tags: [String]?
    var description: String?
    var actions: Actions
    var bookmarks: BookmarkViewerSheet.Model?
    var ereaderDevices: [String]
    var ebookReader: EbookReaderView.Model?
    var editMetadataSheet: EditBookMetadataSheet.Model?
    var isPreparingNarration = false

    var tabs: [ContentTab]
    var metadata: MetadataSection.Model
    var progressCard: ProgressCard.Model?

    func onAppear() {}
    func onPlayTapped() {}
    func onReadTapped() {}
    func onDownloadTapped() {}
    func onMarkFinishedTapped() {}
    func onResetProgressTapped() {}
    func onWriteTagTapped() {}
    func onEditMetadataTapped() {}
    func onSendToEbookTapped(_ device: String) {}
    func onAddToQueueTapped() {}
    func onRemoveFromQueueTapped() {}
    func onDownloadToWatchTapped() {}

    init(
      bookID: String,
      libraryID: String? = nil,
      title: String = "",
      subtitle: String? = nil,
      authors: [Author] = [],
      narrators: [String] = [],
      series: [Series] = [],
      coverURL: URL? = nil,
      progress: (audio: Double, ebook: Double) = (0, 0),
      downloadState: DownloadManager.DownloadState = .downloaded,
      isLoading: Bool = true,
      isCurrentlyPlaying: Bool = false,
      flags: Flags = [],
      error: String? = nil,
      genres: [String]? = nil,
      tags: [String]? = nil,
      description: String? = nil,
      actions: Actions = [],
      bookmarks: BookmarkViewerSheet.Model? = nil,
      ereaderDevices: [String] = [],
      ebookReader: EbookReaderView.Model? = nil,
      tabs: [ContentTab],
      metadata: MetadataSection.Model = .init(),
      progressCard: ProgressCard.Model? = nil
    ) {
      self.bookID = bookID
      self.libraryID = libraryID
      self.title = title
      self.subtitle = subtitle
      self.authors = authors
      self.narrators = narrators
      self.series = series
      self.coverURL = coverURL
      self.progress = progress
      self.downloadState = downloadState
      self.isLoading = isLoading
      self.isPlaying = isCurrentlyPlaying
      self.flags = flags
      self.error = error
      self.genres = genres
      self.tags = tags
      self.description = description
      self.actions = actions
      self.bookmarks = bookmarks
      self.ereaderDevices = ereaderDevices
      self.ebookReader = ebookReader
      self.tabs = tabs
      self.metadata = metadata
      self.progressCard = progressCard
    }
  }
}

extension BookDetailsView.Model {
  enum ContentTab {
    case chapters(ChaptersContent.Model)
    case tracks(TracksContent.Model)
    case ebooks(EbooksContent.Model)
    case sessions(SessionsContent.Model)

    var title: LocalizedStringResource {
      switch self {
      case .chapters: "Chapters"
      case .tracks: "Tracks"
      case .ebooks: "eBooks"
      case .sessions: "Sessions"
      }
    }
  }

  struct Author {
    let id: String
    let name: String
  }

  struct Series {
    let id: String
    let name: String
    let sequence: String
  }
}

extension BookDetailsView.Model {
  static var mock: BookDetailsView.Model {
    let chapters: [ChaptersContent.Chapter] = [
      .init(id: 1, start: 0, end: 1000, title: "001", status: .completed),
      .init(id: 2, start: 1001, end: 2000, title: "002", status: .completed),
      .init(id: 3, start: 2001, end: 3000, title: "003", status: .current),
      .init(id: 4, start: 3001, end: 4000, title: "004", status: .remaining),
      .init(id: 5, start: 4001, end: 5000, title: "005", status: .remaining),
      .init(id: 6, start: 5001, end: 6000, title: "006", status: .remaining),
    ]

    let tracks: [Track] = [
      .init(
        index: 1,
        startOffset: 0,
        duration: 45000,
        filename: "The Lord of the Rings.m4b",
        size: 552_003_086,
        bitRate: 128000,
        codec: "aac"
      )
    ]

    return BookDetailsView.Model(
      bookID: "mock-id",
      title: "The Lord of the Rings",
      authors: [
        Author(id: "author-1", name: "J.R.R. Tolkien")
      ],
      narrators: ["Rob Inglis"],
      series: [
        Series(id: "series-1", name: "The Lord of the Rings", sequence: "1")
      ],
      coverURL: URL(string: "https://m.media-amazon.com/images/I/51YHc7SK5HL._SL500_.jpg"),
      progress: (0.45, 0),
      downloadState: .downloaded,
      isLoading: false,
      flags: [.explicit],
      description:
        "As the Colony continues to develop and thrive, there's too much to do! Territory to seize, nests to build, Champions to train! Anthony will have his mandibles full trying to teach his new protege Brilliant while trying to keep a war from breaking out with the ka'armodo. However, when the Mother Tree comes looking for his help against a particular breed of monster, there is no way he can refuse. After all, no ant can resist a fight against their ancient nemesis... the Termite! Book 7 of the hit monster-evolution LitRPG series with nearly 30 Million views on Royal Road. Grab your copy today!",
      tabs: [
        .chapters(ChaptersContent.Model(chapters: chapters)),
        .tracks(TracksContent.Model(tracks: tracks)),
      ],
      metadata: .init(
        durationText: "12hr 30min",
        hasAudio: true
      ),
      progressCard: .init(
        progress: 0.45,
        timeRemaining: 24720,
        startedAt: Calendar.current.date(byAdding: .day, value: -10, to: Date())!
      )
    )
  }
}

#Preview {
  NavigationStack {
    BookDetailsView(model: .mock)
  }
}
