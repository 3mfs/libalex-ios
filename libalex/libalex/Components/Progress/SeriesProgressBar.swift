import SwiftUI

struct SeriesProgressBar: View {
  let bookProgress: [Double]
  var bookDurations: [Double] = []
  var height: CGFloat = 5
  var gap: CGFloat = 3

  @Environment(\.layoutDirection) private var layoutDirection

  private var clampedProgress: [Double] {
    bookProgress.map { min(max($0, 0), 1) }
  }

  private var weights: [Double] {
    let progress = clampedProgress
    guard bookDurations.count == progress.count else {
      return Array(repeating: 1, count: progress.count)
    }
    let sanitized = bookDurations.map { max($0, 0) }
    guard sanitized.reduce(0, +) > 0 else {
      return Array(repeating: 1, count: progress.count)
    }
    return sanitized
  }

  private var weightedAverage: Double {
    let progress = clampedProgress
    let w = weights
    let totalWeight = max(w.reduce(0, +), 1)
    let sum = zip(progress, w).reduce(0) { $0 + ($1.0 * $1.1) }
    return min(max(sum / totalWeight, 0), 1)
  }

  private var finishedCount: Int {
    clampedProgress.filter { $0 > 0.99 }.count
  }

  var body: some View {
    Canvas { context, size in
      let progress = clampedProgress
      guard !progress.isEmpty, size.width > 0, size.height > 0 else { return }

      let trackColor = Color.primary.opacity(0.14)
      let activeColor = Color.accentColor
      let cornerRadius = size.height / 2

      let available = max(0, size.width - gap * CGFloat(max(0, progress.count - 1)))
      let minSegmentWidth = size.height
      let fits = available >= CGFloat(progress.count) * minSegmentWidth

      let segments: [Double]
      let segmentWidths: [CGFloat]
      let effectiveGap: CGFloat

      if fits {
        segments = progress
        segmentWidths = Self.distributeSegmentWidths(
          weights: weights,
          available: available,
          minWidth: minSegmentWidth
        )
        effectiveGap = gap
      } else {
        segments = [weightedAverage]
        segmentWidths = [size.width]
        effectiveGap = 0
      }

      if layoutDirection == .rightToLeft {
        context.translateBy(x: size.width, y: 0)
        context.scaleBy(x: -1, y: 1)
      }

      var left: CGFloat = 0
      for (index, fill) in segments.enumerated() {
        let width = segmentWidths[index]
        let rect = CGRect(x: left, y: 0, width: width, height: size.height)
        let pillPath = Path(roundedRect: rect, cornerRadius: cornerRadius)

        context.fill(pillPath, with: .color(trackColor))

        if fill > 0 {
          var clipped = context
          clipped.clip(to: Path(CGRect(x: left, y: 0, width: width * fill, height: size.height)))
          clipped.fill(pillPath, with: .color(activeColor))
        }

        left += width + effectiveGap
      }
    }
    .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Series progress")
    .accessibilityValue(
      "\(weightedAverage.formatted(.percent.precision(.fractionLength(0)))), \(finishedCount) of \(clampedProgress.count) books finished"
    )
  }

  static func distributeSegmentWidths(
    weights: [Double],
    available: CGFloat,
    minWidth: CGFloat
  ) -> [CGFloat] {
    var result = Array(repeating: CGFloat(0), count: weights.count)
    var fixed = Array(repeating: false, count: weights.count)
    var remainingWidth = available

    while true {
      var remainingWeight: Double = 0
      for i in weights.indices where !fixed[i] {
        remainingWeight += weights[i]
      }
      guard remainingWeight > 0 else { break }

      var clampedAny = false
      for i in weights.indices where !fixed[i] {
        let share = remainingWidth * CGFloat(weights[i] / remainingWeight)
        if share < minWidth {
          result[i] = minWidth
          fixed[i] = true
          remainingWidth = max(0, remainingWidth - minWidth)
          clampedAny = true
        }
      }

      if !clampedAny {
        for i in weights.indices where !fixed[i] {
          result[i] = remainingWidth * CGFloat(weights[i] / remainingWeight)
        }
        break
      }
    }

    return result
  }
}

#Preview {
  VStack(spacing: 16) {
    SeriesProgressBar(bookProgress: [1.0, 0.55, 0.0, 0.0])
    SeriesProgressBar(
      bookProgress: [1.0, 1.0, 0.35, 0.0],
      bookDurations: [36000, 48000, 62000, 30000]
    )
    SeriesProgressBar(bookProgress: Array(repeating: 0.4, count: 30))
  }
  .frame(width: 140)
  .padding()
}
