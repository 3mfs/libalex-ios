import Combine
import Foundation

extension UserPreferences {
  private static let syncableKeys: [String] = [
    "homeSections",
    "playerControls",
    "hidePlayerControlLabels",
    "autoDownloadBooks",
    "autoDownloadDelay",
    "maxDownloadStorage",
    "maxImageCacheMB",
    "removeAfterUnused",
    "keepOfflineMode",
    "keepOfflineCount",
    "removeDownloadOnCompletion",
    "skipForwardInterval",
    "skipBackwardInterval",
    "smartRewindInterval",
    "smartRewindMaxInterval",
    "smartRewindAfterPauseThreshold",
    "smartRewindChapterBarrier",
    "smartRewindOnSessionStart",
    "smartRewindOnInterruptionInterval",
    "shakeSensitivity",
    "customTimerMinutes",
    "timerFadeOut",
    "timerPauseBehavior",
    "timerEndNotification",
    "alarmFadeOut",
    "lockScreenNextPreviousUsesChapters",
    "lockScreenAllowPlaybackPositionChange",
    "lockScreenImmersiveCover",
    "lockScreenShowRemainingInTitle",
    "timeRemainingAdjustsWithSpeed",
    "chapterProgressionAdjustsWithSpeed",
    "showFullBookDuration",
    "showBookProgressBar",
    "hideChapterSkipButtons",
    "coverColorProgressBar",
    "wavyProgressBar",
    "playerBackgroundStyle",
    "showSystemVolumeSlider",
    "keepScreenAwakeInPlayer",
    "positionSyncOffers",
    "showCastButton",
    "mixWithOtherAudio",
    "pauseAtZeroVolume",
    "volumeLevel",
    "libraryDisplayMode",
    "collapseSeriesInLibrary",
    "showBookSubtitle",
    "cardMinimalMode",
    "cardCoverDynamicRatio",
    "cardCoverCornerRadius",
    "cardCoverBorderWidth",
    "dimCoverWhenCompleted",
    "showContinueTimeRemaining",
    "groupSeriesInOffline",
    "offlineSortOrder",
    "offlineSortAscending",
    "librarySortBy",
    "librarySortAscending",
    "bookmarkSortBy",
    "bookmarkSortAscending",
    "libraryFilter",
    "showNFCTagWriting",
    "iCloudSyncEnabled",
    "accentColor",
    "autoTimerMode",
    "widgetSleepTimerInterval",
    "autoTimerWindowStart",
    "autoTimerWindowEnd",
    "autoTimerTrigger",
    "playerOrientation",
    "colorScheme",
    "appTheme",
    "continueSectionSize",
    "continueListeningStyle",
    "showUsernameGreeting",
    "autoPlayNextInQueue",
    "continueNextInSeries",
    "continueNextDownloadedBook",
    "continueNextPodcastEpisode",
    "keepCurrentBookOnWatch",
    "authorsSortBy",
    "authorsSortAscending",
    "assistedPlayer",
    "hapticsEnabled",
    "dailyGoalMinutes",
    "ebookReader.fontSize",
    "ebookReader.fontWeight",
    "ebookReader.textNormalization",
    "ebookReader.fontFamily",
    "ebookReader.theme",
    "ebookReader.customBackgroundColor",
    "ebookReader.customTextColor",
    "ebookReader.pageMargins",
    "ebookReader.columnCount",
    "ebookReader.showCoverWhenClosed",
    "ebookReader.scroll",
    "ebookReader.tapToNavigate",
    "ebookReader.publisherStyles",
    "ebookReader.lineHeight",
    "ebookReader.paragraphIndent",
    "ebookReader.paragraphSpacing",
    "ebookReader.wordSpacing",
    "ebookReader.letterSpacing",
    "ebookReader.textAlign",
    "ebookReader.progressDisplay",
    "ebookReader.useVolumeButtonsForPageTurn",
    "ebookReader.autoScrollSpeed",
    "ebookReader.showProgressHeader",
    "ebookReader.showMiniPlayer",
    "ebookReader.readAlongFollows",
    "ebookReader.readAlongHighlightsWord",
    "ebookReader.readAlongHighlightsSentence",
    "authorsPageSortOrder",
    "podcastEpisodeFilter",
    "podcastEpisodeSort",
    "podcastEpisodeSortAscending",
    "podcastAutoQueueSettings",
    "autoDownloadQueuedEpisodes",
    "openPlayerOnLaunch",
    "playbackSpeed",
    "speedPresets",
    "volumePresets",
    "equalizerSettings",
    "equalizerPresets",
    "levelingStrength",
  ]

  var hasCloudPreferences: Bool {
    guard let cloud else { return false }
    return Self.syncableKeys.contains { key in
      if key == "iCloudSyncEnabled" {
        return cloud.bool(forKey: key)
      }
      return cloud.object(forKey: key) != nil
    }
  }

  func setupCloudSync() {
    guard cloud != nil else { return }

    cloudObserver = NotificationCenter.default.addObserver(
      forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
      object: cloud,
      queue: .main
    ) { [weak self] notification in
      self?.handleCloudChange(notification)
    }

    localObserver = NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.syncToCloud()
    }

    cloud?.synchronize()
    if iCloudSyncEnabled {
      syncFromCloud()
    }
  }

  private func handleCloudChange(_ notification: Notification) {
    guard let userInfo = notification.userInfo,
      let changeReason = userInfo[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
    else { return }

    if changeReason == NSUbiquitousKeyValueStoreServerChange
      || changeReason == NSUbiquitousKeyValueStoreInitialSyncChange
    {
      if iCloudSyncEnabled {
        syncFromCloud()
      } else {
        objectWillChange.send()
      }
    }
  }

  private func syncFromCloud() {
    guard iCloudSyncEnabled else { return }

    isApplyingCloudChanges = true
    defer { isApplyingCloudChanges = false }

    for key in Self.syncableKeys where key != "iCloudSyncEnabled" {
      guard let cloudValue = cloud?.object(forKey: key) else { continue }
      UserDefaults.standard.set(cloudValue, forKey: key)
    }

    StorageManager.shared.updateImageCacheLimit(megabytes: maxImageCacheMB)
    objectWillChange.send()
  }

  func syncToCloud() {
    guard iCloudSyncEnabled, !isApplyingCloudChanges else { return }

    for key in Self.syncableKeys {
      if let value = UserDefaults.standard.object(forKey: key) {
        cloud?.set(value, forKey: key)
      }
    }

    cloud?.synchronize()
  }

  func enableCloudSync(preferCloud: Bool) {
    cloud?.synchronize()
    isApplyingCloudChanges = true
    if preferCloud && hasCloudPreferences {
      for key in Self.syncableKeys where key != "iCloudSyncEnabled" {
        if let cloudValue = cloud?.object(forKey: key) {
          UserDefaults.standard.set(cloudValue, forKey: key)
        }
      }
      StorageManager.shared.updateImageCacheLimit(megabytes: maxImageCacheMB)
    }
    iCloudSyncEnabled = true
    isApplyingCloudChanges = false
    syncToCloud()
    objectWillChange.send()
  }

  func disableCloudSync() {
    isApplyingCloudChanges = true
    iCloudSyncEnabled = false
    isApplyingCloudChanges = false
    objectWillChange.send()
  }

  func purgeCloud() {
    for key in Self.syncableKeys {
      cloud?.removeObject(forKey: key)
    }

    cloud?.synchronize()
  }
}
