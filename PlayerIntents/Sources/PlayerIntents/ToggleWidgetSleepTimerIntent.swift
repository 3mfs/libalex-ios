import AppIntents
import Foundation

public struct ToggleWidgetSleepTimerIntent: AudioPlaybackIntent {
  public static let title: LocalizedStringResource = "Toggle sleep timer"
  public static let description = IntentDescription(
    "Starts or cancels the sleep timer using your preferred widget interval."
  )
  public static let openAppWhenRun = false

  @Dependency
  private var playerManager: PlayerManagerProtocol

  public init() {}

  public func perform() async throws -> some IntentResult {
    await MainActor.run {
      playerManager.toggleWidgetSleepTimer()
    }

    return .result()
  }
}
