import LucidePlus
import SwiftUI

extension BookPlayer {
  struct Artwork: View {
    @ObservedObject var model: Model
    var namespace: Namespace.ID?

    var body: some View {
      Cover(url: model.coverURL, style: .plain)
        .matchedCover(in: namespace)
        .frame(minWidth: 200, maxWidth: 600, minHeight: 200, maxHeight: 600)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.38), radius: 24, y: 12)
        .overlay(alignment: .topLeading) {
          let progress = model.playbackProgress.totalProgress.formatted(.percent.precision(.fractionLength(0)))
          badge(text: Text(progress), accessibilityLabel: progress)
        }
        .overlay(alignment: .topTrailing) {
          VStack(alignment: .trailing, spacing: 6) {
            timerOverlay
            alarmOverlay
          }
        }
    }

    @ViewBuilder
    private var timerOverlay: some View {
      switch model.timer.current {
      case .preset(let seconds), .custom(let seconds):
        let text = Duration.seconds(seconds).formatted(
          .units(
            allowed: [.hours, .minutes, .seconds],
            width: .narrow
          )
        )
        let remaining = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds]))
        let accessibilityLabel = "Sleep timer: \(remaining) remaining"
        badge(icon: .timer, text: Text(text), accessibilityLabel: accessibilityLabel)
      case .chapters(let count):
        let label = count > 1 ? "End of \(count) chapters" : "End of chapter"
        let accessibilityLabel = "Sleep timer: \(label)"
        badge(icon: .timer, text: Text(label), accessibilityLabel: accessibilityLabel)
      case .atTime, .duration, .none:
        EmptyView()
      }
    }

    @ViewBuilder
    private var alarmOverlay: some View {
      if case .atTime(let trigger) = model.timer.current {
        badge(
          icon: .bell,
          text: Text(
            timerInterval: min(Date(), trigger)...trigger,
            pauseTime: nil,
            countsDown: true,
            showsHours: true
          ),
          accessibilityLabel: "Alarm set"
        )
      }
    }

    @ViewBuilder
    private func badge(icon: LucideIconData? = nil, text: Text, accessibilityLabel: String) -> some View {
      let content = HStack(spacing: 4) {
        if let icon {
          LucideIcon(icon, size: 13, strokeWidth: 2.2)
        }
        text
      }
      .font(.footnote)
      .fontWeight(.bold)
      .padding(.horizontal, 8)
      .padding(.vertical, 4)
      .foregroundColor(.white)

      Group {
        if #available(iOS 26.0, *) {
          content.glassEffect(.regular, in: .capsule)
        } else {
          content
            .background(.ultraThinMaterial, in: .capsule)
            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.75))
        }
      }
      .padding(8)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(accessibilityLabel)
    }
  }
}

extension View {
  @ViewBuilder
  func matchedCover(in namespace: Namespace.ID?) -> some View {
    if let namespace {
      matchedGeometryEffect(id: "cover", in: namespace)
    } else {
      self
    }
  }
}
