import API
import Nuke
import Observation
import SwiftUI
import UIKit

extension UIImage {
  struct CoverPalette {
    let background: UIColor
    let secondary: UIColor
    let accent: UIColor?
  }

  private struct ColorCluster {
    let hue: CGFloat
    let saturation: CGFloat
    let brightness: CGFloat
    let perceptualHue: CGFloat
    let weight: CGFloat

    var isColorful: Bool { saturation >= 0.2 && brightness >= 0.15 }

    func hueDistance(to other: ColorCluster) -> CGFloat {
      let distance = abs(perceptualHue - other.perceptualHue)
      return min(distance, 1 - distance) * 2
    }

    static func linear(_ value: CGFloat) -> CGFloat {
      value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    static func perceptualHue(red: CGFloat, green: CGFloat, blue: CGFloat) -> CGFloat {
      let r = linear(red)
      let g = linear(green)
      let b = linear(blue)

      let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
      let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
      let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)

      let labA = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
      let labB = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s

      let angle = atan2(labB, labA) / (2 * .pi)
      return angle < 0 ? angle + 1 : angle
    }
  }

  var coverPalette: CoverPalette? {
    guard let ciImage = CIImage(image: self), !ciImage.extent.isEmpty else { return nil }

    let clusters = Self.colorClusters(in: ciImage, size: 100, count: 8)
    guard let dominant = clusters.max(by: { $0.weight < $1.weight }) else { return nil }

    func contrast(_ cluster: ColorCluster) -> CGFloat {
      dominant.saturation < 0.1 ? 1 : cluster.hueDistance(to: dominant)
    }

    func vividness(_ cluster: ColorCluster) -> CGFloat {
      cluster.saturation * sqrt(cluster.brightness) * sqrt(cluster.weight)
    }

    var candidates = clusters.filter { $0.isColorful && $0.weight >= 0.01 }
    if candidates.isEmpty {
      candidates = Self.colorClusters(in: ciImage, size: 200, count: 16)
        .filter { $0.saturation * $0.brightness >= 0.15 && $0.weight >= 0.005 }
    }

    let contrastingAccent =
      candidates
      .filter { contrast($0) >= 0.17 }
      .max { vividness($0) * contrast($0) < vividness($1) * contrast($1) }
    let accentCluster = contrastingAccent ?? candidates.max { vividness($0) < vividness($1) }
    let isMonochrome = contrastingAccent == nil && accentCluster != nil

    let saturationCap: CGFloat = isMonochrome ? 0.25 : 0.7
    let brightnessCap: CGFloat = dominant.saturation < 0.05 ? 0.28 : 0.42
    let backgroundSaturation = min(dominant.saturation * 4, saturationCap)
    let backgroundBrightness = min(dominant.brightness, brightnessCap)

    let background = UIColor(
      hue: dominant.hue,
      saturation: backgroundSaturation,
      brightness: backgroundBrightness,
      alpha: 1
    )

    let darkerBackground = UIColor(
      hue: dominant.hue,
      saturation: backgroundSaturation,
      brightness: backgroundBrightness * 0.75,
      alpha: 1
    )

    let secondaryCluster =
      clusters
      .filter { $0.saturation >= 0.08 && $0.brightness >= 0.15 && $0.hueDistance(to: dominant) >= 0.1 }
      .max { $0.weight * $0.hueDistance(to: dominant) < $1.weight * $1.hueDistance(to: dominant) }

    let secondary =
      secondaryCluster.map {
        UIColor(
          hue: $0.hue,
          saturation: min($0.saturation * 4, saturationCap),
          brightness: min($0.brightness, brightnessCap),
          alpha: 1
        )
      }
      ?? darkerBackground

    let accent = accentCluster.map { cluster in
      var saturation = max(cluster.saturation, 0.75)
      var brightness = max(cluster.brightness, 0.85)
      var color = UIColor(hue: cluster.hue, saturation: saturation, brightness: brightness, alpha: 1)

      while Self.contrastRatio(color, darkerBackground) < 3 && saturation > 0.2 {
        saturation -= 0.05
        brightness = 1
        color = UIColor(hue: cluster.hue, saturation: saturation, brightness: brightness, alpha: 1)
      }

      return color
    }

    return CoverPalette(background: background, secondary: secondary, accent: accent)
  }

  private static func contrastRatio(_ first: UIColor, _ second: UIColor) -> CGFloat {
    func luminance(_ color: UIColor) -> CGFloat {
      var red: CGFloat = 0
      var green: CGFloat = 0
      var blue: CGFloat = 0
      color.getRed(&red, green: &green, blue: &blue, alpha: nil)
      return 0.2126 * ColorCluster.linear(red) + 0.7152 * ColorCluster.linear(green) + 0.0722
        * ColorCluster.linear(blue)
    }

    let firstLuminance = luminance(first)
    let secondLuminance = luminance(second)
    return (max(firstLuminance, secondLuminance) + 0.05) / (min(firstLuminance, secondLuminance) + 0.05)
  }

  private static func colorClusters(in ciImage: CIImage, size: CGFloat, count: Int) -> [ColorCluster] {
    let scale = size / max(ciImage.extent.width, ciImage.extent.height)
    let scaledImage = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let extent = scaledImage.extent
    let badgeWidth = extent.width * 0.45
    let badgeHeight = extent.height * 0.45
    let aboveBadge = scaledImage.cropped(
      to: CGRect(x: extent.minX, y: extent.minY + badgeHeight, width: extent.width, height: extent.height - badgeHeight)
    )
    let leftOfBadge = scaledImage.cropped(
      to: CGRect(x: extent.minX, y: extent.minY, width: extent.width - badgeWidth, height: badgeHeight)
    )
    let inputImage = aboveBadge.composited(over: leftOfBadge)

    guard
      let filter = CIFilter(
        name: "CIKMeans",
        parameters: [
          kCIInputImageKey: inputImage,
          kCIInputExtentKey: CIVector(cgRect: extent),
          "inputCount": count,
          "inputPasses": 5,
          "inputPerceptual": true,
        ]
      ),
      let outputImage = filter.outputImage
    else { return [] }

    var bitmap = [Float](repeating: 0, count: count * 4)
    let context = CIContext(options: [.workingColorSpace: kCFNull as Any])
    context.render(
      outputImage,
      toBitmap: &bitmap,
      rowBytes: count * 4 * MemoryLayout<Float>.size,
      bounds: CGRect(x: 0, y: 0, width: count, height: 1),
      format: .RGBAf,
      colorSpace: nil
    )

    let totalWeight = (0..<count).reduce(Float(0)) { $0 + bitmap[$1 * 4 + 3] }
    guard totalWeight > 0 else { return [] }

    return (0..<count).compactMap { index in
      let offset = index * 4
      let weight = CGFloat(bitmap[offset + 3] / totalWeight)
      guard weight > 0 else { return nil }

      let red = ColorCluster.linear(CGFloat(min(max(bitmap[offset], 0), 1)))
      let green = ColorCluster.linear(CGFloat(min(max(bitmap[offset + 1], 0), 1)))
      let blue = ColorCluster.linear(CGFloat(min(max(bitmap[offset + 2], 0), 1)))
      let color = UIColor(red: red, green: green, blue: blue, alpha: 1)

      var hue: CGFloat = 0
      var saturation: CGFloat = 0
      var brightness: CGFloat = 0
      guard color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil) else {
        return nil
      }

      return ColorCluster(
        hue: hue,
        saturation: saturation,
        brightness: brightness,
        perceptualHue: ColorCluster.perceptualHue(red: red, green: green, blue: blue),
        weight: weight
      )
    }
  }
}

struct BookArtPalette: Equatable, Sendable {
  enum PaneVariant {
    case primary
    case secondary
  }

  let primary: Color
  let secondary: Color
  let deepBackground: Color
  let lightAccent: Color
  let darkAccent: Color

  @MainActor
  private static var cache: [String: BookArtPalette] = [:]

  @MainActor
  static func cached(for bookID: String) -> BookArtPalette? {
    cache[bookID]
  }

  @MainActor
  static func store(_ palette: BookArtPalette, for bookID: String) {
    cache[bookID] = palette
  }

  @MainActor
  static func remove(for bookID: String) {
    cache.removeValue(forKey: bookID)
  }

  @MainActor
  static func resolveImmediately(bookID: String, coverURL: URL?) -> BookArtPalette? {
    if let cached = cache[bookID] {
      return cached
    }
    guard let coverURL else { return nil }
    let candidates = [coverURL, coverURL.audioSiloThumbnailFallbackURL].compactMap { $0 }
    var image: UIImage?
    for candidate in candidates {
      if let hit =
        ImagePipeline.shared.cache.cachedImage(for: ImageRequest(url: candidate))?.image
        ?? ImagePipeline.shared.cache.cachedImage(
          for: ImageRequest(url: candidate, processors: [.resize(width: 60)])
        )?.image
      {
        image = hit
        break
      }
    }
    guard let image, let extracted = image.coverPalette else { return nil }
    let palette = BookArtPalette(extracted)
    cache[bookID] = palette
    return palette
  }

  init(_ palette: UIImage.CoverPalette) {
    primary = Color(palette.background)
    secondary = Color(palette.secondary)

    var bgHue: CGFloat = 0
    var bgSat: CGFloat = 0
    var bgBright: CGFloat = 0
    var bgAlpha: CGFloat = 0
    if palette.background.getHue(&bgHue, saturation: &bgSat, brightness: &bgBright, alpha: &bgAlpha) {
      deepBackground = Color(
        UIColor(hue: bgHue, saturation: bgSat, brightness: bgBright * 0.62, alpha: bgAlpha)
      )
    } else {
      deepBackground = Color(palette.background)
    }

    let rawAccent = palette.accent ?? palette.background
    darkAccent = Color(rawAccent)

    var hue: CGFloat = 0
    var saturation: CGFloat = 0
    var brightness: CGFloat = 0
    var alpha: CGFloat = 0
    if rawAccent.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) {
      let adjusted = UIColor(
        hue: hue,
        saturation: max(saturation, 0.55),
        brightness: min(brightness, 0.56),
        alpha: alpha
      )
      lightAccent = Color(adjusted)
    } else {
      lightAccent = Color(rawAccent)
    }
  }

  func accent(for colorScheme: ColorScheme) -> Color {
    colorScheme == .dark ? darkAccent : lightAccent
  }

  func paneFill(for variant: PaneVariant, colorScheme: ColorScheme) -> Color {
    let base = variant == .primary ? primary : secondary
    return base.opacity(colorScheme == .dark ? 0.18 : 0.09)
  }

  func paneBorder(for variant: PaneVariant, colorScheme: ColorScheme) -> Color {
    let base = variant == .primary ? primary : secondary
    return base.opacity(colorScheme == .dark ? 0.32 : 0.22)
  }
}

private struct BookArtPaletteKey: EnvironmentKey {
  static let defaultValue: BookArtPalette? = nil
}

extension EnvironmentValues {
  var bookArtPalette: BookArtPalette? {
    get { self[BookArtPaletteKey.self] }
    set { self[BookArtPaletteKey.self] = newValue }
  }
}

private struct BookPaneCardModifier: ViewModifier {
  @Environment(\.appTheme) private var theme
  @Environment(\.bookArtPalette) private var artPalette
  @Environment(\.colorScheme) private var colorScheme

  let variant: BookArtPalette.PaneVariant

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    content
      .background {
        if artPalette != nil {
          ZStack {
            shape.fill(Color.black.opacity(0.14))
            shape.fill(Color.white.opacity(variant == .primary ? 0.11 : 0.08))
          }
        } else {
          shape.fill(theme.colors.background.card)
        }
      }
      .overlay(
        shape.stroke(
          artPalette != nil ? Color.white.opacity(0.14) : .primary.opacity(0.06),
          lineWidth: 0.75
        )
      )
  }
}

extension View {
  func bookPaneCard(variant: BookArtPalette.PaneVariant = .primary) -> some View {
    modifier(BookPaneCardModifier(variant: variant))
  }
}

@Observable
@MainActor
final class TabBarChromeTheme {
  static let shared = TabBarChromeTheme()
  var isDarkBackdrop = false
}

struct DarkBackdropLifecycleObserver: UIViewControllerRepresentable {
  let isEnabled: Bool

  func makeUIViewController(context: Context) -> ObserverViewController {
    ObserverViewController(isEnabled: isEnabled)
  }

  func updateUIViewController(_ uiViewController: ObserverViewController, context: Context) {
    uiViewController.isEnabled = isEnabled
    if uiViewController.viewIfLoaded?.window != nil, !uiViewController.isBeingDismissed {
      TabBarChromeTheme.shared.isDarkBackdrop = isEnabled
    }
  }

  final class ObserverViewController: UIViewController {
    var isEnabled: Bool

    init(isEnabled: Bool) {
      self.isEnabled = isEnabled
      super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError()
    }

    override func viewDidLoad() {
      super.viewDidLoad()
      view.backgroundColor = .clear
      view.isUserInteractionEnabled = false
    }

    override func viewWillAppear(_ animated: Bool) {
      super.viewWillAppear(animated)
      if isEnabled {
        TabBarChromeTheme.shared.isDarkBackdrop = true
      }
    }

    override func viewWillDisappear(_ animated: Bool) {
      super.viewWillDisappear(animated)
      TabBarChromeTheme.shared.isDarkBackdrop = false
      transitionCoordinator?.notifyWhenInteractionChanges { [weak self] context in
        guard let self, context.isCancelled, self.isEnabled else { return }
        TabBarChromeTheme.shared.isDarkBackdrop = true
      }
    }
  }
}
