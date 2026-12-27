import Combine
import Models
import Nuke
import UIKit
import WidgetKit

final class WidgetManager {
  private let id: String
  private let title: String
  private let author: String?
  private let coverURL: URL?
  private let watchConnectivity = WatchConnectivityManager.shared

  private enum TimerMode: Equatable {
    case none
    case duration
    case chapters(Int)
  }

  private weak var player: AudioPlayer?
  private var chapters: ChapterPickerSheet.Model?
  private var mediaProgress: MediaProgress?
  private var playbackProgress: PlaybackProgressView.Model?
  private weak var timer: TimerPickerSheet.Model?
  private var cancellables = Set<AnyCancellable>()
  private var lastSyncedTime: TimeInterval = 0
  private var lastSyncedTimerMode: TimerMode = .none
  private var lastSyncedTimerEndTime: TimeInterval?

  init(
    id: String,
    title: String,
    author: String?,
    coverURL: URL?
  ) {
    self.id = id
    self.title = title
    self.author = author
    self.coverURL = coverURL
  }

  func configure(
    player: AudioPlayer,
    chapters: ChapterPickerSheet.Model?,
    mediaProgress: MediaProgress,
    playbackProgress: PlaybackProgressView.Model,
    timer: TimerPickerSheet.Model
  ) {
    self.player = player
    self.chapters = chapters
    self.mediaProgress = mediaProgress
    self.playbackProgress = playbackProgress
    self.timer = timer
    self.lastSyncedTime = mediaProgress.currentTime

    player.events
      .sink { [weak self] event in
        guard let self else { return }
        if case .rateChanged(let rate) = event {
          self.watchConnectivity.sendPlaybackRate(rate)
          self.update()
        }
      }
      .store(in: &cancellables)

    observeProgressChanges()
    observeChapterChanges()
    observeTimerChanges()

    watchConnectivity.sendCurrentBook(
      id: id,
      title: title,
      author: author,
      coverURL: coverURL,
      duration: mediaProgress.duration,
      chapterStarts: chapters?.chapters.map(\.start) ?? [],
      chapterTitles: chapters?.chapters.map(\.title) ?? []
    )
    update()
    cacheCoverForWidget()
    watchConnectivity.sendPlaybackRate(player.rate)
  }

  func clear() {
    cancellables.removeAll()
    watchConnectivity.sendPlaybackRate(nil)
  }

  private func cacheCoverForWidget() {
    guard let coverURL else { return }
    let bookID = id
    let sharedDefaults = UserDefaults.appGroup
    if sharedDefaults.string(forKey: "playbackCoverBookID") == bookID,
      sharedDefaults.data(forKey: "playbackCoverData") != nil
    {
      return
    }

    Task {
      var request = ImageRequest(url: coverURL)
      request.thumbnail = ImageRequest.ThumbnailOptions(
        size: CGSize(width: 360, height: 360),
        unit: .pixels,
        contentMode: .aspectFill
      )
      guard let image = try? await ImagePipeline.shared.image(for: request),
        let jpegData = image.jpegData(compressionQuality: 0.85)
      else {
        return
      }
      sharedDefaults.set(jpegData, forKey: "playbackCoverData")
      sharedDefaults.set(bookID, forKey: "playbackCoverBookID")
      for kind in ["AudioBoothWidget", "AudioBoothLockscreenCircular", "AudioBoothLockscreenBook"] {
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
      }
    }
  }

  func update() {
    guard let mediaProgress else { return }

    let isPlaying = player?.isPlaying ?? false
    let now = Date()
    let sleepTimerSnapshot = currentSleepTimerSnapshot(isPlaying: isPlaying, now: now)
    lastSyncedTimerMode = sleepTimerSnapshot.mode
    lastSyncedTimerEndTime = sleepTimerSnapshot.endDate?.timeIntervalSince1970

    let state = PlaybackState(
      bookID: id,
      title: title,
      author: author ?? "",
      coverURL: coverURL,
      currentTime: mediaProgress.currentTime,
      duration: mediaProgress.duration,
      isPlaying: isPlaying,
      playbackSpeed: player?.rate ?? 1.0,
      sleepTimerEndDate: sleepTimerSnapshot.endDate,
      sleepTimerRemaining: sleepTimerSnapshot.remaining,
      sleepTimerChapters: sleepTimerSnapshot.chapters
    )

    if let data = try? JSONEncoder().encode(state) {
      UserDefaults.appGroup.set(data, forKey: "playbackState")
      UserDefaults.appGroup.set(
        UserPreferences.shared.timeRemainingAdjustsWithSpeed,
        forKey: "timeRemainingAdjustsWithSpeed"
      )
      for kind in ["AudioBoothWidget", "AudioBoothLockscreenCircular", "AudioBoothLockscreenBook"] {
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
      }
    }

    let chapterProgress: Double? =
      if let playbackProgress,
        playbackProgress.progress != playbackProgress.totalProgress
      {
        playbackProgress.progress
      } else {
        nil
      }

    watchConnectivity.syncProgress(id, chapterProgress: chapterProgress, isPlaying: player?.isPlaybackActive ?? false)
  }

  private func observeProgressChanges() {
    guard let mediaProgress else { return }

    withObservationTracking {
      _ = mediaProgress.currentTime
    } onChange: { [weak self] in
      guard let self else { return }
      RunLoop.main.perform {
        let currentTime = self.mediaProgress?.currentTime ?? 0
        if abs(currentTime - self.lastSyncedTime) >= 10 {
          self.lastSyncedTime = currentTime
          self.update()
        }
        self.observeProgressChanges()
      }
    }
  }

  private func observeChapterChanges() {
    guard let chapters else { return }

    withObservationTracking {
      _ = chapters.currentIndex
    } onChange: { [weak self] in
      guard let self else { return }
      RunLoop.main.perform {
        self.update()
        self.observeChapterChanges()
      }
    }
  }

  private func observeTimerChanges() {
    guard let timer else { return }

    withObservationTracking {
      _ = timer.current
    } onChange: { [weak self] in
      guard let self else { return }
      RunLoop.main.perform {
        self.handleTimerChange()
        self.observeTimerChanges()
      }
    }
  }

  private func handleTimerChange() {
    let isPlaying = player?.isPlaying ?? false
    let snapshot = currentSleepTimerSnapshot(isPlaying: isPlaying, now: Date())
    let newEndTime = snapshot.endDate?.timeIntervalSince1970

    let modeChanged = snapshot.mode != lastSyncedTimerMode
    let endTimeChanged: Bool
    switch (newEndTime, lastSyncedTimerEndTime) {
    case (let lhs?, let rhs?):
      endTimeChanged = abs(lhs - rhs) >= 3.0
    case (nil, nil):
      endTimeChanged = false
    default:
      endTimeChanged = true
    }

    if modeChanged || endTimeChanged {
      update()
    }
  }

  private func currentSleepTimerSnapshot(
    isPlaying: Bool,
    now: Date
  ) -> (mode: TimerMode, endDate: Date?, remaining: TimeInterval?, chapters: Int?) {
    guard let timer else {
      return (.none, nil, nil, nil)
    }

    switch timer.current {
    case .preset(let seconds), .custom(let seconds):
      let isCountingDown = isPlaying || UserPreferences.shared.timerPauseBehavior == .none
      let endDate = isCountingDown ? now.addingTimeInterval(seconds) : nil
      return (.duration, endDate, seconds, nil)
    case .chapters(let count):
      let chapterDuration = (timer as? TimerPickerSheetViewModel)?.calculateChapterDuration(for: count)
      let endDate = (isPlaying && chapterDuration != nil) ? now.addingTimeInterval(chapterDuration!) : nil
      return (.chapters(count), endDate, chapterDuration, count)
    case .none, .atTime, .duration:
      return (.none, nil, nil, nil)
    }
  }
}
