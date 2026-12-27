import AppIntents
import Models
import PlayerIntents
import SwiftUI
import WidgetKit

struct SmallWidgetView: View {
  let entry: AudioBoothWidgetEntry
  let playbackState: PlaybackState
  @AppStorage("timeRemainingAdjustsWithSpeed", store: .appGroup)
  var timeRemainingAdjustsWithSpeed: Bool = true

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top, spacing: 8) {
        if let coverImage = entry.coverImage {
          Image(uiImage: coverImage)
            .resizable()
            .widgetAccentedRenderingMode(.desaturated)
            .aspectRatio(contentMode: .fill)
            .frame(width: 60, height: 60)
            .clipShape(.rect(cornerRadius: 8))
        } else {
          RoundedRectangle(cornerRadius: 8)
            .fill(Color.gray)
            .frame(width: 60, height: 60)
            .overlay(
              Image(systemName: "book.fill")
                .foregroundStyle(.white.opacity(0.5))
            )
        }

        VStack(alignment: .trailing, spacing: 6) {
          playPauseButton
            .widgetAccentable()

          sleepTimerButton
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
      }

      Spacer(minLength: 4)

      Text(playbackState.title)
        .font(.caption)
        .fontWeight(.semibold)
        .foregroundStyle(.white)
        .lineLimit(2)
        .frame(maxWidth: .infinity, alignment: .leading)

      Spacer(minLength: 6)

      let progress = min(max(playbackState.progress, 0), 1)
      VStack(alignment: .leading, spacing: 5) {
        GeometryReader { geometry in
          ZStack(alignment: .leading) {
            Capsule()
              .fill(Color.white.opacity(0.22))
              .frame(height: 5)

            Capsule()
              .fill(Color.white)
              .frame(width: geometry.size.width * progress, height: 5)
              .widgetAccentable()
          }
        }
        .frame(height: 5)

        HStack(spacing: 4) {
          Text(formatTime(calculateTimeRemaining()))
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.8))
            .lineLimit(1)
            .minimumScaleFactor(0.8)

          Spacer(minLength: 4)

          Text("\(Int((progress * 100).rounded()))%")
            .font(.caption2)
            .fontWeight(.medium)
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.8))
            .lineLimit(1)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var playPauseButton: some View {
    Group {
      if playbackState.isPlaying {
        Button(intent: PausePlaybackIntent()) {
          Image(systemName: "pause.circle.fill")
            .font(.system(size: 32))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
      } else {
        Button(intent: ResumePlaybackIntent()) {
          Image(systemName: "play.circle.fill")
            .font(.system(size: 32))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
      }
    }
  }

  private var sleepTimerButton: some View {
    Button(intent: ToggleWidgetSleepTimerIntent()) {
      if playbackState.hasActiveSleepTimer {
        HStack(spacing: 3) {
          Image(systemName: "moon.zzz.fill")
            .font(.caption2.weight(.semibold))

          sleepTimerLabel
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.trailing)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(height: 22)
        .background(Color.white.opacity(0.28), in: .capsule)
        .widgetAccentable()
      } else {
        Image(systemName: "moon.zzz")
          .font(.caption2.weight(.semibold))
          .foregroundStyle(.white.opacity(0.85))
          .padding(.horizontal, 8)
          .padding(.vertical, 4)
          .frame(height: 22)
          .background(Color.white.opacity(0.18), in: .capsule)
      }
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder
  private var sleepTimerLabel: some View {
    if let endDate = playbackState.sleepTimerEndDate, endDate > Date() {
      TimelineView(.explicit([endDate])) { _ in
        if Date() < endDate {
          Text(endDate, style: .timer)
        } else {
          Text(formatTimerDuration(0))
        }
      }
    } else if let remaining = playbackState.sleepTimerRemaining, remaining > 0 {
      Text(formatTimerDuration(remaining))
    } else if let chapters = playbackState.sleepTimerChapters, chapters > 0 {
      Text("\(chapters)ch")
    }
  }

  private func formatTimerDuration(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded()))
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
      return String(format: "%d:%02d:%02d", hours, minutes, secs)
    } else {
      return String(format: "%d:%02d", minutes, secs)
    }
  }

  private func calculateTimeRemaining() -> TimeInterval {
    var remaining = max(0, playbackState.duration - playbackState.currentTime)
    if timeRemainingAdjustsWithSpeed {
      remaining /= Double(playbackState.playbackSpeed)
    }
    return max(0, remaining)
  }

  private func formatTime(_ seconds: TimeInterval) -> String {
    let time = Duration.seconds(seconds).formatted(
      .units(
        allowed: [.hours, .minutes],
        width: .narrow
      )
    )
    return String(localized: "\(time) left")
  }
}
