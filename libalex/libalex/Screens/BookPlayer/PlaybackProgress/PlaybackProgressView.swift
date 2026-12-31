import LucidePlus
import SwiftUI

struct PlaybackProgressView: View {
  @Binding var model: Model
  var isPlaying: Bool = false
  @ObservedObject private var preferences = UserPreferences.shared

  @State private var lastDragLocationX: CGFloat?
  @State private var scrubbingSpeed: ScrubbingSpeed = .normal

  var body: some View {
    VStack(spacing: 0) {
      if preferences.showBookProgressBar, let supplementary {
        VStack(spacing: 4) {
          GeometryReader { geometry in
            ZStack(alignment: .leading) {
              Rectangle()
                .fill(.white.opacity(0.2))
                .frame(height: 4)

              Rectangle()
                .fill(.tint.opacity(0.7))
                .frame(width: max(0, geometry.size.width * supplementary.progress), height: 4)
            }
          }
          .frame(height: 4)
          .clipShape(.capsule)

          HStack {
            Text(formatCurrentTime(supplementary.elapsed))
              .foregroundColor(.white.opacity(0.7))

            Spacer()

            Text(verbatim: "-\(formatCurrentTime(supplementary.remaining))")
          }
          .font(.caption)
          .foregroundColor(.white.opacity(0.7))
          .monospacedDigit()
        }
        .padding(.bottom, 8)
      }

      GeometryReader { geometry in
        Group {
          if preferences.wavyProgressBar {
            WavyProgressBar(
              progress: model.progress,
              isPlaying: isPlaying,
              isDragging: model.isDragging
            )
          } else {
            ZStack(alignment: .leading) {
              Rectangle()
                .fill(.white.opacity(0.2))

              Rectangle()
                .fill(.tint)
                .frame(width: max(0, geometry.size.width * model.progress))
            }
            .frame(height: 6)
            .clipShape(.capsule)
          }
        }
        .frame(maxHeight: .infinity)
        .contentShape(.rect)
        .overlay {
          if model.isDragging {
            TimeBubble(time: model.current, progress: model.progress)
              .foregroundStyle(.white)
          }
        }
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              let width = geometry.size.width
              let progress: Double

              if let lastDragLocationX {
                let speed = ScrubbingSpeed(verticalOffset: value.translation.height)
                if speed != scrubbingSpeed {
                  scrubbingSpeed = speed
                  Haptics.selection()
                }
                progress = model.progress + Double((value.location.x - lastDragLocationX) / width) * speed.rate
              } else {
                model.onDragStarted()
                model.isDragging = true
                Haptics.selection()
                progress = Double(value.location.x / width)
              }

              lastDragLocationX = value.location.x

              let clampedProgress = min(max(0, progress), 1)
              let total = model.current + model.remaining
              let current = total * clampedProgress
              let delta = current - model.current
              model.progress = clampedProgress
              model.current = current
              model.remaining = total - current

              model.totalTimeElapsed += delta
              model.totalTimeRemaining -= delta
              let bookTotal = model.totalTimeElapsed + model.totalTimeRemaining
              model.totalProgress = bookTotal > 0 ? model.totalTimeElapsed / bookTotal : 0
            }
            .onEnded { _ in
              model.onProgressChanged(model.progress)
              model.isDragging = false
              lastDragLocationX = nil
              scrubbingSpeed = .normal
            }
        )
      }
      .frame(height: preferences.wavyProgressBar ? 20 : 16)
      .accessibilityElement()
      .accessibilityLabel("Position")
      .accessibilityValue("\(spokenTime(model.current)) of \(spokenTime(model.current + model.remaining))")
      .accessibilityAdjustableAction(seek)

      HStack {
        Text(formatCurrentTime(model.current))
          .font(.caption)
          .foregroundColor(.white.opacity(0.7))

        Group {
          if model.isDragging, let label = scrubbingSpeed.label {
            Text(label)
          } else if let undo = model.undoSeek {
            undoPill(displayTime: undo.displayTime)
              .transition(.scale(scale: 0.9).combined(with: .opacity))
          } else if preferences.showFullBookDuration || preferences.showBookProgressBar
            || model.totalProgress == model.progress
          {
            Text(model.title)
          } else {
            Text(model.totalTimeRemaining.formattedTimeRemaining)
              .accessibilityLabel(model.totalTimeRemaining.accessibilityTimeRemaining)
          }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .font(.caption)
        .foregroundColor(.white)
        .fontWeight(.medium)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 8)
        .animation(.easeInOut(duration: 0.2), value: model.undoSeek)

        Text(verbatim: "-\(formatCurrentTime(model.remaining))")
          .font(.caption)
          .foregroundColor(.white.opacity(0.7))
      }
      .frame(minHeight: 26)
      .monospacedDigit()
    }
  }

  @ViewBuilder
  private func undoPill(displayTime: TimeInterval) -> some View {
    Button {
      Haptics.selection()
      model.onUndoSeekTapped()
    } label: {
      let pill = HStack(spacing: 5) {
        LucideIcon(LucideIconData.undo2, size: 12, strokeWidth: 2.2)
        Text("Undo")
          .fontWeight(.semibold)
        Text(formatCurrentTime(displayTime))
          .foregroundStyle(.white.opacity(0.8))
          .monospacedDigit()
      }
      .font(.caption)
      .foregroundStyle(.white)
      .padding(.horizontal, 10)
      .padding(.vertical, 4)

      if #available(iOS 26.0, *) {
        pill.glassEffect(.regular.interactive(), in: .capsule)
      } else {
        pill
          .background(.ultraThinMaterial, in: .capsule)
          .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.75))
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Undo seek to \(spokenTime(displayTime))")
  }

  private func formatCurrentTime(_ duration: TimeInterval) -> String {
    Duration.seconds(duration).formatted(.time(pattern: .hourMinuteSecond))
  }

  private func spokenTime(_ duration: TimeInterval) -> String {
    Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
  }

  private func seek(_ direction: AccessibilityAdjustmentDirection) {
    let step = max(15 / max(model.current + model.remaining, 1), 0.01)
    let progress = max(0, model.progress + (direction == .increment ? step : -step))
    guard progress < 1 else { return }
    model.onProgressChanged(progress)
  }

  private var supplementary: (progress: Double, elapsed: TimeInterval, remaining: TimeInterval)? {
    if preferences.showFullBookDuration {
      guard let chapter = model.chapter else { return nil }
      return (chapter.progress, chapter.elapsed, chapter.remaining)
    } else {
      guard model.totalProgress != model.progress else { return nil }
      return (model.totalProgress, model.totalTimeElapsed, model.totalTimeRemaining)
    }
  }
}

extension PlaybackProgressView {
  private struct WavyProgressBar: View {
    let progress: Double
    let isPlaying: Bool
    let isDragging: Bool

    private let strokeWidth: CGFloat = 3.5
    private let activeAmplitude: CGFloat = 3.0
    private let wavelength: CGFloat = 24
    private let cyclesPerSecond: Double = 1.2
    private let thumbWidth: CGFloat = 3.5
    private let thumbGap: CGFloat = 6

    private var angularVelocity: Double { cyclesPerSecond * .pi * 2 }
    private var thumbHeight: CGFloat { isDragging ? 16 : 14 }
    private var shouldWave: Bool { isPlaying && !isDragging }
    private var shouldAnimatePhase: Bool { shouldWave && !reduceMotion }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var phaseBase: Double = 0
    @State private var phaseAnchor: Date = Date()
    @State private var waveAmplitude: CGFloat = 0

    var body: some View {
      TimelineView(.animation(minimumInterval: nil, paused: !shouldAnimatePhase)) { context in
        let phase =
          shouldAnimatePhase
          ? phaseBase + context.date.timeIntervalSince(phaseAnchor) * angularVelocity
          : phaseBase

        GeometryReader { geo in
          let clamped = min(max(progress, 0), 1)
          let width = geo.size.width
          let midY = geo.size.height / 2
          let thumbX = min(max(width * clamped, thumbWidth / 2), max(thumbWidth / 2, width - thumbWidth / 2))
          let filledEnd = max(0, thumbX - thumbGap)
          let remainingStart = min(width, thumbX + thumbGap)

          ZStack(alignment: .leading) {
            if remainingStart < width {
              Capsule()
                .fill(.white.opacity(0.2))
                .frame(width: width - remainingStart, height: strokeWidth)
                .offset(x: remainingStart)
            }

            if filledEnd > 0 {
              WavyTrackShape(
                filledEnd: filledEnd,
                phase: phase,
                amplitude: waveAmplitude,
                wavelength: wavelength
              )
              .stroke(
                .tint,
                style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)
              )
            }

            Capsule()
              .fill(.tint)
              .frame(width: thumbWidth, height: thumbHeight)
              .animation(.easeInOut(duration: 0.15), value: isDragging)
              .position(x: thumbX, y: midY)
          }
        }
      }
      .onAppear {
        waveAmplitude = shouldWave ? activeAmplitude : 0
        phaseAnchor = Date()
      }
      .onChange(of: shouldWave) { _, newValue in
        withAnimation(.easeInOut(duration: 0.3)) {
          waveAmplitude = newValue ? activeAmplitude : 0
        }
      }
      .onChange(of: shouldAnimatePhase) { _, newValue in
        if newValue {
          phaseAnchor = Date()
        } else {
          phaseBase = (phaseBase + Date().timeIntervalSince(phaseAnchor) * angularVelocity)
            .truncatingRemainder(dividingBy: .pi * 2)
        }
      }
    }
  }

  private struct WavyTrackShape: Shape {
    var filledEnd: CGFloat
    var phase: Double
    var amplitude: CGFloat
    var wavelength: CGFloat

    var animatableData: CGFloat {
      get { amplitude }
      set { amplitude = newValue }
    }

    func path(in rect: CGRect) -> Path {
      var path = Path()
      guard filledEnd > 0, rect.width > 0 else { return path }

      let step: CGFloat = 1.5
      let clampedEnd = min(filledEnd, rect.width)
      var x: CGFloat = 0
      var isFirst = true

      while x <= clampedEnd {
        let currentX = min(x, clampedEnd)
        let t = min(max((clampedEnd - currentX) / 12, 0), 1)
        let taper = t * t * (3 - 2 * t)
        let angle = (Double(currentX) / Double(wavelength)) * .pi * 2 - phase
        let y = rect.midY + CGFloat(sin(angle)) * amplitude * taper
        let point = CGPoint(x: currentX, y: y)

        if isFirst {
          path.move(to: point)
          isFirst = false
        } else {
          path.addLine(to: point)
        }

        if currentX == clampedEnd {
          break
        }
        x = min(x + step, clampedEnd)
      }

      return path
    }
  }

  struct TimeBubble: View {
    let time: TimeInterval
    let progress: Double

    @State private var size: CGSize = .zero

    var body: some View {
      GeometryReader { geometry in
        let x = geometry.size.width * progress
        let inset = size.width / 2 - (size.height - TimeBubbleShape.arrowHeight) / 2 - TimeBubbleShape.arrowWidth / 2
        let bubbleX = min(max(x, inset), geometry.size.width - inset)

        label(arrowOffset: x - bubbleX)
          .onGeometryChange(for: CGSize.self) {
            $0.size
          } action: {
            size = $0
          }
          .position(x: bubbleX, y: geometry.size.height / 2 - 23)
      }
      .allowsHitTesting(false)
    }

    @ViewBuilder
    private func label(arrowOffset: CGFloat) -> some View {
      let label = Text(verbatim: Duration.seconds(time).formatted(.time(pattern: .hourMinuteSecond)))
        .font(.subheadline)
        .fontWeight(.semibold)
        .monospacedDigit()
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .padding(.bottom, TimeBubbleShape.arrowHeight)
        .fixedSize()

      if #available(iOS 26.0, *) {
        label.glassEffect(.regular, in: TimeBubbleShape(arrowOffset: arrowOffset))
      } else {
        label.background(.ultraThinMaterial, in: TimeBubbleShape(arrowOffset: arrowOffset))
      }
    }
  }

  private struct TimeBubbleShape: Shape {
    static let arrowHeight: CGFloat = 8
    static let arrowWidth: CGFloat = 12

    var arrowOffset: CGFloat

    func path(in rect: CGRect) -> Path {
      let bubble = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - Self.arrowHeight)
      let cornerRadius = bubble.height / 2
      let arrowInset = cornerRadius + Self.arrowWidth / 2
      let arrowX = min(max(rect.midX + arrowOffset, rect.minX + arrowInset), rect.maxX - arrowInset)

      var path = Path()
      path.move(to: CGPoint(x: bubble.minX + cornerRadius, y: bubble.minY))
      path.addLine(to: CGPoint(x: bubble.maxX - cornerRadius, y: bubble.minY))
      path.addArc(
        center: CGPoint(x: bubble.maxX - cornerRadius, y: bubble.midY),
        radius: cornerRadius,
        startAngle: .degrees(-90),
        endAngle: .degrees(90),
        clockwise: false
      )
      path.addLine(to: CGPoint(x: arrowX + Self.arrowWidth / 2, y: bubble.maxY))
      path.addLine(to: CGPoint(x: arrowX, y: rect.maxY))
      path.addLine(to: CGPoint(x: arrowX - Self.arrowWidth / 2, y: bubble.maxY))
      path.addLine(to: CGPoint(x: bubble.minX + cornerRadius, y: bubble.maxY))
      path.addArc(
        center: CGPoint(x: bubble.minX + cornerRadius, y: bubble.midY),
        radius: cornerRadius,
        startAngle: .degrees(90),
        endAngle: .degrees(270),
        clockwise: false
      )
      path.closeSubpath()
      return path
    }
  }

  enum ScrubbingSpeed {
    case normal
    case half
    case quarter
    case fine

    init(verticalOffset: CGFloat) {
      switch verticalOffset {
      case ..<50: self = .normal
      case ..<100: self = .half
      case ..<150: self = .quarter
      default: self = .fine
      }
    }

    var rate: Double {
      switch self {
      case .normal: 1
      case .half: 0.5
      case .quarter: 0.25
      case .fine: 0.1
      }
    }

    var label: LocalizedStringResource? {
      switch self {
      case .normal: nil
      case .half: "Half-Speed Scrubbing"
      case .quarter: "Quarter-Speed Scrubbing"
      case .fine: "Fine Scrubbing"
      }
    }
  }
}

extension PlaybackProgressView {
  @Observable class Model {
    struct Chapter: Equatable {
      var progress: Double
      var elapsed: TimeInterval
      var remaining: TimeInterval
    }

    struct UndoSeek: Equatable {
      let targetTime: TimeInterval
      let displayTime: TimeInterval
    }

    var progress: Double
    var current: TimeInterval
    var remaining: TimeInterval
    var total: TimeInterval
    var totalProgress: Double
    var totalTimeElapsed: TimeInterval
    var totalTimeRemaining: TimeInterval
    var chapter: Chapter?
    var isDragging: Bool
    var title: String
    var undoSeek: UndoSeek?

    init(
      progress: Double,
      current: TimeInterval,
      remaining: TimeInterval,
      total: TimeInterval,
      totalProgress: Double,
      totalTimeElapsed: TimeInterval = 0,
      totalTimeRemaining: TimeInterval,
      chapter: Chapter? = nil,
      isDragging: Bool = false,
      title: String,
      undoSeek: UndoSeek? = nil
    ) {
      self.progress = progress
      self.current = current
      self.remaining = remaining
      self.total = total
      self.totalProgress = totalProgress
      self.totalTimeElapsed = totalTimeElapsed
      self.totalTimeRemaining = totalTimeRemaining
      self.chapter = chapter
      self.isDragging = isDragging
      self.title = title
      self.undoSeek = undoSeek
    }

    func onDragStarted() {}
    func onProgressChanged(_ progress: Double) {}
    func onUndoSeekTapped() {}
  }
}

extension PlaybackProgressView.Model {
  static var mock: PlaybackProgressView.Model {
    PlaybackProgressView.Model(
      progress: 0.3,
      current: 600,
      remaining: 1200,
      total: 3600,
      totalProgress: 0.5,
      totalTimeRemaining: 3000,
      title: "Sample Book Title"
    )
  }
}

#Preview {
  PlaybackProgressView(model: .constant(.mock))
    .padding()
    .background(Color.black)
}
