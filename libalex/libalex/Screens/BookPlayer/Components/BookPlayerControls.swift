import SwiftUI

struct BookPlayerControls: View {
  @ObservedObject var model: BookPlayer.Model
  @ObservedObject private var preferences = UserPreferences.shared

  var body: some View {
    Group {
      if #available(iOS 26.0, *) {
        GlassEffectContainer(spacing: 12) {
          controlsRow
        }
      } else {
        controlsRow
      }
    }
    .buttonStyle(.plain)
    .opacity(model.isLocked ? 0.4 : 1)
    .frame(maxWidth: 360)
  }

  private var controlsRow: some View {
    HStack(spacing: 0) {
      if let chapters = model.chapters, chapters.chapters.count > 1, !preferences.hideChapterSkipButtons {
        Button(action: {
          Haptics.impact(.light)
          chapters.onPreviousChapterTapped()
        }) {
          smallGlassCircle(
            systemImage: "backward.end",
            isDisabled: model.isLoading || !chapters.canGoPreviousChapter
          )
        }
        .disabled(!chapters.canGoPreviousChapter)
        .accessibilityLabel("Previous chapter")
      }

      Spacer(minLength: 8)

      Button(action: {
        Haptics.impact(.light)
        model.onSkipBackwardTapped(seconds: preferences.skipBackwardInterval)
      }) {
        mediumGlassCircle(
          systemImage: "gobackward.\(Int(preferences.skipBackwardInterval))",
          isDisabled: model.isLoading
        )
      }
      .accessibilityLabel("Skip backward \(Int(preferences.skipBackwardInterval)) seconds")

      Spacer(minLength: 8)

      Button(action: {
        Haptics.impact(.medium)
        model.onTogglePlaybackTapped()
      }) {
        ZStack {
          if model.isLoading {
            ProgressView()
              .progressViewStyle(CircularProgressViewStyle(tint: .black))
          } else {
            Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
              .font(.system(size: 28, weight: .bold))
              .foregroundColor(.black)
          }
        }
        .frame(width: 68, height: 68)
        .background(Color.white, in: .circle)
        .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
        .contentShape(.circle)
      }
      .accessibilityLabel(model.isPlaying ? "Pause" : "Play")

      Spacer(minLength: 8)

      Button(action: {
        Haptics.impact(.light)
        model.onSkipForwardTapped(seconds: preferences.skipForwardInterval)
      }) {
        mediumGlassCircle(
          systemImage: "goforward.\(Int(preferences.skipForwardInterval))",
          isDisabled: model.isLoading
        )
      }
      .accessibilityLabel("Skip forward \(Int(preferences.skipForwardInterval)) seconds")

      Spacer(minLength: 8)

      if let chapters = model.chapters, chapters.chapters.count > 1, !preferences.hideChapterSkipButtons {
        Button(action: {
          Haptics.impact(.light)
          chapters.onNextChapterTapped()
        }) {
          smallGlassCircle(
            systemImage: "forward.end",
            isDisabled: model.isLoading || !chapters.canGoNextChapter
          )
        }
        .disabled(!chapters.canGoNextChapter)
        .accessibilityLabel("Next chapter")
      }
    }
  }

  @ViewBuilder
  private func mediumGlassCircle(systemImage: String, isDisabled: Bool) -> some View {
    let icon = Image(systemName: systemImage)
      .font(.system(size: 21, weight: .semibold))
      .minimumScaleFactor(0.5)
      .foregroundColor(isDisabled ? .white.opacity(0.35) : .white)
      .frame(width: 48, height: 48)

    if #available(iOS 26.0, *) {
      icon.glassEffect(.regular.interactive(), in: .circle)
    } else {
      icon.background(Color.white.opacity(0.14), in: .circle)
    }
  }

  @ViewBuilder
  private func smallGlassCircle(systemImage: String, isDisabled: Bool) -> some View {
    let icon = Image(systemName: systemImage)
      .font(.system(size: 15, weight: .semibold))
      .foregroundColor(isDisabled ? .white.opacity(0.35) : .white)
      .frame(width: 38, height: 38)

    if #available(iOS 26.0, *) {
      icon.glassEffect(.regular.interactive(), in: .circle)
    } else {
      icon.background(Color.white.opacity(0.10), in: .circle)
    }
  }
}
