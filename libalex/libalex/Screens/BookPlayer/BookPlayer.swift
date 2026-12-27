import API
import AVKit
import Combine
import SwiftData
import SwiftUI

struct BookPlayer: View {
  @ObservedObject var model: Model

  @Environment(\.dismiss) private var dismiss

  @ObservedObject private var playerManager = PlayerManager.shared
  @ObservedObject private var preferences = UserPreferences.shared

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @Namespace private var coverNamespace
  @State private var initialPalette: BookArtPalette?

  init(model: Model) {
    self.model = model
    let resolved =
      model.artPalette
      ?? BookArtPalette.resolveImmediately(bookID: model.id, coverURL: model.coverURL)
    _initialPalette = State(initialValue: resolved)
  }

  private var artPalette: BookArtPalette? {
    model.artPalette ?? initialPalette
  }

  private var matchedCoverNamespace: Namespace.ID? {
    reduceMotion ? nil : coverNamespace
  }

  private var supportedOrientations: UIInterfaceOrientationMask {
    switch preferences.playerOrientation {
    case .auto:
      return .all
    case .portrait:
      return .portrait
    case .landscape:
      return .landscape
    }
  }

  var body: some View {
    NavigationStack {
      ZStack {
        playerBackground
          .accessibilityHidden(true)
          .ignoresSafeArea()

        GeometryReader { proxy in
          Group {
            if proxy.size.width > proxy.size.height {
              landscapeLayout(artworkWidth: proxy.leadingPanelWidth.map { $0 - 24 })
            } else {
              portraitLayout(artworkHeight: proxy.topPanelHeight)
            }
          }
          .frame(width: proxy.size.width, height: proxy.size.height)
          .accessibilityHidden(model.isLocked)
        }

        if model.isLocked {
          unlockOverlay
        }

        if let message = model.positionSyncMessage, !model.isLocked {
          VStack {
            PositionSyncBanner(
              message: message,
              onCatchUp: model.onPositionSyncOfferAccepted,
              onDismiss: model.onPositionSyncDismissed
            )

            Spacer()
          }
          .transition(.move(edge: .top).combined(with: .opacity))
        }
      }
      .environment(\.colorScheme, .dark)
      .environment(\.bookArtPalette, artPalette)
      .toolbarColorScheme(.dark, for: .navigationBar)
      .animation(.easeInOut, value: model.isLocked)
      .animation(.easeInOut, value: model.positionSyncMessage)
      .orientationLock(supportedOrientations)
      .task(id: model.id) { model.onAppear() }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button(
            "Minify",
            systemImage: "chevron.down",
            action: {
              playerManager.hideFullPlayer()
              dismiss()
            }
          )
          .tint(.primary)
        }

        if #available(iOS 27.1, *) {
          airPlayToolbarItem
            .axisBehavior(.verticalPreferred)
        } else {
          airPlayToolbarItem
        }

        if #available(iOS 26.0, *) {
          ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }

        ToolbarItem(placement: .topBarTrailing) {
          Menu {
            if let podcastID = model.podcastID {
              NavigationLink(value: NavigationDestination.podcast(id: podcastID)) {
                Label("Podcast Details", systemImage: "mic")
              }
            } else {
              NavigationLink(value: NavigationDestination.book(id: model.id)) {
                Label("Book Details", systemImage: "book")
              }
            }

            if Audiobookshelf.shared.authentication.server?.permissions?.download == true,
              model.downloadState == .notDownloaded
            {
              Button(action: { model.onDownloadTapped() }) {
                Label("Download", systemImage: "icloud.and.arrow.down")
              }
            }

            let disabledControls = Set(PlayerControl.allCases).subtracting(preferences.playerControls)
            if disabledControls.contains(.speed) {
              Button(action: { model.speed.isPresented = true }) {
                Label(PlayerControl.speed.displayName, systemImage: PlayerControl.speed.systemImage)
              }
            }
            if disabledControls.contains(.timer) {
              Button(action: { model.timer.isPresented = true }) {
                Label(PlayerControl.timer.displayName, systemImage: PlayerControl.timer.systemImage)
              }
            }
            if disabledControls.contains(.bookmarks), model.bookmarks != nil {
              Button(action: { model.onBookmarksTapped() }) {
                Label(PlayerControl.bookmarks.displayName, systemImage: PlayerControl.bookmarks.systemImage)
              }
            }
            if disabledControls.contains(.history), model.history != nil {
              Button(action: { model.onHistoryTapped() }) {
                Label(PlayerControl.history.displayName, systemImage: PlayerControl.history.systemImage)
              }
            }
            if disabledControls.contains(.volume) {
              Button(action: { model.volume.isPresented = true }) {
                Label(PlayerControl.volume.displayName, systemImage: PlayerControl.volume.systemImage)
              }
            }

            if disabledControls.contains(.equalizer) {
              Button(action: { model.equalizer.isPresented = true }) {
                Label(PlayerControl.equalizer.displayName, systemImage: PlayerControl.equalizer.systemImage)
              }
            }

            if model.isLocked {
              Button(action: { model.onUnlockTapped() }) {
                Label("Unlock", systemImage: "lock.open.fill")
              }
            } else if disabledControls.contains(.lock) {
              Button(action: { model.onLockTapped() }) {
                Label(PlayerControl.lock.displayName, systemImage: PlayerControl.lock.systemImage)
              }
            }

            Button(action: { model.isQueuePresented = true }) {
              Label("Queue", systemImage: "list.bullet")
            }

            if model.supportsPageMatch, disabledControls.contains(.pageMatch) {
              Button(action: { model.onPageMatchTapped() }) {
                Label(PlayerControl.pageMatch.displayName, systemImage: PlayerControl.pageMatch.systemImage)
              }
            }

            if model.hasEbook, disabledControls.contains(.ebook) {
              Button(action: { model.onReadTapped() }) {
                Label(PlayerControl.ebook.displayName, systemImage: PlayerControl.ebook.systemImage)
              }
            }

            Divider()

            Button(action: { model.isSettingsPresented = true }) {
              Label("Player Settings", systemImage: "gearshape")
            }
          } label: {
            Label("More", systemImage: "ellipsis")
          }
          .tint(.primary)
        }
      }
      .navigationDestinations()
    }
    .sheet(
      isPresented: Binding(
        get: { model.chapters?.isPresented ?? false },
        set: { newValue in model.chapters?.isPresented = newValue }
      )
    ) {
      if let chapters = model.chapters {
        ChapterPickerSheet(model: chapters)
      }
    }
    .adaptiveSheet(isPresented: $model.volume.isPresented) {
      FloatPickerSheet(model: $model.volume)
    }
    .adaptiveSheet(isPresented: $model.equalizer.isPresented) {
      EqualizerSheet(model: model.equalizer)
    }
    .adaptiveSheet(isPresented: $model.speed.isPresented) {
      FloatPickerSheet(model: $model.speed)
    }
    .adaptiveSheet(isPresented: $model.timer.isPresented) {
      TimerPickerSheet(model: $model.timer)
    }
    .sheet(item: $model.timer.completedAlert) { model in
      TimerCompletedAlertView(model: model)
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
    .sheet(
      isPresented: Binding(
        get: { model.history?.isPresented ?? false },
        set: { newValue in model.history?.isPresented = newValue }
      )
    ) {
      if let history = model.history {
        PlaybackHistorySheet(model: history)
      }
    }
    .sheet(isPresented: $model.isQueuePresented) {
      PlayerQueueView(model: PlayerQueueViewModel())
    }
    .sheet(item: $model.pageMatch) { pageMatch in
      PageMatchSheet(model: pageMatch)
    }
    .sheet(item: $model.positionSync) { positionSync in
      PositionSyncSheet(model: positionSync)
    }
    .sheet(isPresented: $model.isSettingsPresented) {
      NavigationStack {
        PlayerPreferencesView()
          .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
              Button("Close", systemImage: "xmark", action: { model.isSettingsPresented = false })
                .tint(.primary)
            }
          }
      }
    }
  }

  private var airPlayToolbarItem: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      HStack(spacing: 0) {
        #if !targetEnvironment(macCatalyst)
        if preferences.showCastButton {
          CastButton()
            .frame(width: 36, height: 36)
        }
        #endif
        AirPlayButton()
          .frame(width: 36, height: 36)
          .tint(.primary)
      }
    }
  }

  @ViewBuilder
  private var playerBackground: some View {
    switch preferences.playerBackgroundStyle {
    case .gradient:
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
      } else {
        Color(white: 0.14)
      }
    case .solid:
      solidBackground
    case .off:
      Color(white: 0.1)
    }
  }

  private var solidBackground: some View {
    (artPalette?.primary ?? Color(white: 0.14))
      .overlay {
        LinearGradient(
          colors: [.clear, (artPalette?.deepBackground ?? .black).opacity(0.45)],
          startPoint: .top,
          endPoint: .bottom
        )
      }
  }

  private var transcript: TranscriptView.Model? {
    guard let transcript = model.transcript, transcript.isAvailable else { return nil }
    return transcript
  }

  private func portraitLayout(artworkHeight: CGFloat?) -> some View {
    Group {
      if let transcript, transcript.isShown, artworkHeight == nil {
        BookPlayerTranscriptLayout(model: model, transcript: transcript, namespace: matchedCoverNamespace)
      } else {
        VStack(spacing: 0) {
          artworkPane
            .frame(height: artworkHeight)

          Spacer(minLength: 24)

          VStack(spacing: 32) {
            chaptersDisplay
            BookPlayerPlaybackSection(model: model)
          }
          .frame(maxWidth: 800)
          .disabled(model.isLoading)

          Spacer(minLength: 24)

          BookPlayerControlBar(model: model)
            .disabled(model.isLoading)
        }
        .zIndex(1)
      }
    }
    .padding(.horizontal, 24)
    .allowsHitTesting(!model.isLocked)
    .animation(.easeInOut(duration: 0.3), value: transcript?.isShown)
  }

  private var artworkPane: some View {
    Group {
      if let transcript, transcript.isShown {
        TranscriptView(model: transcript)
      } else {
        Artwork(model: model, namespace: matchedCoverNamespace)
      }
    }
    .overlay(alignment: .bottomTrailing) {
      if let transcript, !model.isLocked {
        TranscriptToggle(model: transcript)
      }
    }
  }

  private func landscapeLayout(artworkWidth: CGFloat?) -> some View {
    HStack(spacing: 24) {
      artworkPane
        .animation(.easeInOut(duration: 0.3), value: transcript?.isShown)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .containerRelativeFrame(.horizontal) { width, _ in artworkWidth ?? width * 0.4 }

      VStack(spacing: 24) {
        Spacer()

        chaptersDisplay

        BookPlayerPlaybackSection(model: model)

        BookPlayerControlBar(model: model)

        Spacer()
      }
      .frame(maxWidth: .infinity)
      .padding(.horizontal, 24)
      .disabled(model.isLoading)
    }
    .padding(.horizontal, 24)
    .allowsHitTesting(!model.isLocked)
  }

  @ViewBuilder
  private var chaptersDisplay: some View {
    if let chapters = model.chapters, let chapter = chapters.current {
      Button(action: {
        Haptics.impact(.soft)
        chapters.isPresented = true
      }) {
        let pill = HStack(spacing: 8) {
          Image(systemName: "list.bullet")
            .font(.caption.weight(.semibold))
            .foregroundColor(.white.opacity(0.75))
          Marquee {
            Text(chapter.title)
              .foregroundColor(.white)
              .font(.subheadline.weight(.semibold))
          }
          .id(chapter.title)
          Image(systemName: "chevron.up.chevron.down")
            .font(.caption2.weight(.semibold))
            .foregroundColor(.white.opacity(0.6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)

        if #available(iOS 26.0, *) {
          pill.glassEffect(.regular.interactive(), in: .capsule)
        } else {
          pill
            .background(Color.white.opacity(0.12), in: .capsule)
            .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.75))
        }
      }
      .buttonStyle(.plain)
      .padding(.horizontal, 8)
    } else {
      Marquee {
        Text(model.title)
          .foregroundColor(.white)
          .font(.headline)
      }
      .id(model.title)
    }
  }

  private var unlockOverlay: some View {
    VStack {
      Spacer()

      let pill = HStack(spacing: 6) {
        Image(systemName: "lock.fill")
        Text("Hold to unlock")
      }
      .font(.footnote)
      .fontWeight(.bold)
      .padding(.horizontal, 14)
      .padding(.vertical, 10)
      .foregroundColor(.white)

      Group {
        if #available(iOS 26.0, *) {
          pill.glassEffect(.regular.interactive(), in: .capsule)
        } else {
          pill.background(.ultraThinMaterial, in: .capsule)
        }
      }
      .contentShape(.capsule)
      .onLongPressGesture(minimumDuration: 1) {
        Haptics.impact(.medium)
        model.onUnlockTapped()
      }
      .accessibilityElement(children: .ignore)
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel("Player locked")
      .accessibilityHint("Touch and hold to unlock")
      .accessibilityAction { model.onUnlockTapped() }
    }
    .padding(.bottom, 24)
    .transition(.opacity)
  }
}

extension BookPlayer {
  @Observable
  class Model: ObservableObject {
    let id: String
    let podcastID: String?

    let title: String
    let author: String?
    let coverURL: URL?

    var isPlaying: Bool
    var isLoading: Bool
    var speed: FloatPickerSheet.Model
    var timer: TimerPickerSheet.Model
    var volume: FloatPickerSheet.Model
    var chapters: ChapterPickerSheet.Model?
    var bookmarks: BookmarkViewerSheet.Model?
    var history: PlaybackHistorySheet.Model?
    var equalizer: EqualizerSheet.Model
    var transcript: TranscriptView.Model?
    var playbackProgress: PlaybackProgressView.Model

    var downloadState: DownloadManager.DownloadState
    var artPalette: BookArtPalette?
    var backgroundColor: Color = .black
    var secondaryBackgroundColor: Color = .black
    var progressTint: Color?

    var isPresented: Bool = true
    var isSettingsPresented: Bool = false
    var isQueuePresented: Bool = false
    var isLocked: Bool = false
    var supportsPageMatch: Bool = false
    var hasEbook: Bool = false
    var pageMatch: PageMatchSheet.Model?
    var positionSyncMessage: LocalizedStringResource?
    var positionSync: PositionSyncSheet.Model?

    var secondsFromStartOfBook: TimeInterval { 0 }

    func onLockTapped() { isLocked = true }
    func onUnlockTapped() { isLocked = false }

    func onAppear() {}
    func onTogglePlaybackTapped() {}
    func onPauseTapped() {}
    func onPlayTapped() {}
    func onSkipForwardTapped(seconds: Double) {}
    func onSkipBackwardTapped(seconds: Double) {}
    func onDownloadTapped() {}
    func onBookmarksTapped() {}
    func onHistoryTapped() {}
    func onPageMatchTapped() {}
    func onReadTapped() {}
    func onPositionSyncTapped() {}
    func onPositionSyncOfferAccepted() {}
    func onPositionSyncDismissed(_ scope: PositionSyncOffer.Dismissal) {}

    init(
      id: String = UUID().uuidString,
      podcastID: String? = nil,
      title: String,
      author: String?,
      coverURL: URL?,
      isPlaying: Bool = false,
      isLoading: Bool = false,
      speed: FloatPickerSheet.Model,
      timer: TimerPickerSheet.Model,
      volume: FloatPickerSheet.Model = .init(),
      chapters: ChapterPickerSheet.Model? = nil,
      bookmarks: BookmarkViewerSheet.Model? = nil,
      history: PlaybackHistorySheet.Model? = nil,
      equalizer: EqualizerSheet.Model = .init(),
      playbackProgress: PlaybackProgressView.Model,
      downloadState: DownloadManager.DownloadState = .notDownloaded
    ) {
      self.id = id
      self.podcastID = podcastID
      self.title = title
      self.author = author
      self.coverURL = coverURL
      self.isPlaying = isPlaying
      self.isLoading = isLoading
      self.speed = speed
      self.timer = timer
      self.volume = volume
      self.chapters = chapters
      self.bookmarks = bookmarks
      self.history = history
      self.equalizer = equalizer
      self.playbackProgress = playbackProgress
      self.downloadState = downloadState
    }
  }
}

extension BookPlayer.Model {
  static var mock: BookPlayer.Model {
    let model = BookPlayer.Model(
      title: "Sample Audiobook",
      author: "Sample Author",
      coverURL: URL(string: "https://m.media-amazon.com/images/I/51YHc7SK5HL._SL500_.jpg"),
      speed: .mock,
      timer: .mock,
      chapters: .mock,
      playbackProgress: .mock
    )
    return model
  }
}

struct AirPlayButton: UIViewRepresentable {
  func makeUIView(context: Context) -> AVRoutePickerView {
    let routePickerView = AVRoutePickerView()
    routePickerView.backgroundColor = UIColor.clear
    routePickerView.tintColor = UIColor.white
    return routePickerView
  }

  func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

#Preview {
  BookPlayer(model: .mock)
}
