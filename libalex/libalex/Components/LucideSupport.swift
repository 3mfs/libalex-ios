import LucidePlus
import SwiftUI
import UIKit

@MainActor
enum LucideRenderer {
  private static var cache: [String: UIImage] = [:]

  static func templateImage(
    _ icon: LucideIconData,
    size: CGFloat = 20,
    strokeWidth: CGFloat = 1.9
  ) -> UIImage {
    let key = "\(icon.name)|\(Int((size * 10).rounded()))|\(Int((strokeWidth * 100).rounded()))"
    if let cached = cache[key] {
      return cached
    }

    let format = UIGraphicsImageRendererFormat()
    format.scale = 3.0
    format.opaque = false

    let effectiveStroke = strokeWidth * (size / 24.0)
    let inset = effectiveStroke / 2.0
    let drawRect = CGRect(x: inset, y: inset, width: max(size - effectiveStroke, 1), height: max(size - effectiveStroke, 1))

    let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
    let image = renderer.image { ctx in
      let cg = ctx.cgContext
      cg.setStrokeColor(UIColor.black.cgColor)
      cg.setFillColor(UIColor.black.cgColor)
      cg.setLineWidth(effectiveStroke)
      cg.setLineCap(.round)
      cg.setLineJoin(.round)

      let strokePath = LucideIconShape(icon).path(in: drawRect).cgPath
      cg.addPath(strokePath)
      cg.strokePath()

      let fillPath = LucideFilledShape(icon).path(in: drawRect).cgPath
      cg.addPath(fillPath)
      cg.fillPath()
    }
    .withRenderingMode(.alwaysTemplate)

    cache[key] = image
    return image
  }
}

extension Image {
  @MainActor
  static func lucide(_ icon: LucideIconData, size: CGFloat = 20, strokeWidth: CGFloat = 1.9) -> Image {
    Image(uiImage: LucideRenderer.templateImage(icon, size: size, strokeWidth: strokeWidth))
      .renderingMode(.template)
  }
}

struct LucideLabel: View {
  let title: Text
  let icon: LucideIconData
  var size: CGFloat = 18
  var strokeWidth: CGFloat = 1.9

  init(_ titleKey: LocalizedStringKey, icon: LucideIconData, size: CGFloat = 18, strokeWidth: CGFloat = 1.9) {
    self.title = Text(titleKey)
    self.icon = icon
    self.size = size
    self.strokeWidth = strokeWidth
  }

  init(verbatim title: String, icon: LucideIconData, size: CGFloat = 18, strokeWidth: CGFloat = 1.9) {
    self.title = Text(verbatim: title)
    self.icon = icon
    self.size = size
    self.strokeWidth = strokeWidth
  }

  init(resource titleResource: LocalizedStringResource, icon: LucideIconData, size: CGFloat = 18, strokeWidth: CGFloat = 1.9) {
    self.title = Text(titleResource)
    self.icon = icon
    self.size = size
    self.strokeWidth = strokeWidth
  }

  var body: some View {
    Label {
      title
    } icon: {
      Image.lucide(icon, size: size, strokeWidth: strokeWidth)
    }
  }
}

struct LucideSkipIcon: View {
  let seconds: Int
  let forward: Bool
  var size: CGFloat = 26
  var strokeWidth: CGFloat = 1.9

  var body: some View {
    ZStack {
      LucideIcon(
        forward ? LucideIconData.rotateCw : LucideIconData.rotateCcw,
        size: size,
        strokeWidth: strokeWidth
      )

      Text(verbatim: "\(seconds)")
        .font(.system(size: max(8, size * 0.34), weight: .bold, design: .rounded))
        .monospacedDigit()
        .offset(y: size * 0.04)
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

enum AppSymbolMap {
  static func lucideIcon(for systemImage: String) -> LucideIconData? {
    switch systemImage {
    // Navigation & chrome
    case "house", "house.fill": return .house
    case "books.vertical", "books.vertical.fill": return .libraryBig
    case "square.stack.3d.up", "square.stack.3d.up.fill", "rectangle.stack": return .layers
    case "arrow.down.circle", "arrow.down.circle.fill": return .circleArrowDown
    case "arrow.down": return .arrowDown
    case "icloud.and.arrow.down": return .cloudDownload
    case "magnifyingglass": return .search
    case "xmark": return .x
    case "xmark.circle", "xmark.circle.fill": return .circleX
    case "checkmark": return .check
    case "checkmark.circle", "checkmark.circle.fill": return .circleCheck
    case "circle": return .circle
    case "plus": return .plus
    case "plus.circle", "plus.circle.fill": return .circlePlus
    case "minus": return .minus
    case "minus.circle", "minus.circle.fill": return .circleMinus
    case "ellipsis", "ellipsis.circle": return .ellipsis
    case "chevron.down": return .chevronDown
    case "chevron.up": return .chevronUp
    case "chevron.left": return .chevronLeft
    case "chevron.right": return .chevronRight
    case "arrow.up.forward": return .arrowUpRight
    case "arrow.up.arrow.down", "arrow.up.arrow.down.circle": return .arrowUpDown
    case "arrow.counterclockwise", "gobackward": return .rotateCcw
    case "arrow.clockwise", "arrow.triangle.2.circlepath": return .refreshCw
    case "line.3.horizontal.decrease.circle", "line.3.horizontal.decrease.circle.fill": return .listFilter

    // Media & playback
    case "play", "play.fill", "play.circle": return .play
    case "pause", "pause.fill", "pause.circle": return .pause
    case "stop.fill": return .square
    case "stop.circle": return .circleStop
    case "forward.end", "forward.end.fill": return .skipForward
    case "backward.end", "backward.end.fill": return .skipBack
    case "speaker.fill", "speaker.wave.2", "speaker.wave.2.fill": return .volume2
    case "speaker.wave.3", "speaker.wave.3.fill": return .volume2
    case "speaker.slash", "speaker.slash.fill": return .volumeX
    case "waveform": return .audioWaveform
    case "speedometer", "gauge.with.needle": return .gauge
    case "timer": return .timer
    case "clock", "clock.arrow.circlepath": return .clock
    case "moon", "moon.fill": return .moon
    case "moon.zzz", "moon.zzz.fill": return .moonStar
    case "bell", "bell.fill": return .bell
    case "list.bullet": return .list
    case "music.note.list": return .listMusic
    case "text.badge.plus": return .listPlus
    case "text.badge.minus": return .listMinus
    case "antenna.radiowaves.left.and.right": return .radio
    case "mic", "mic.fill": return .mic
    case "headphones": return .headphones

    // Books & metadata
    case "book", "book.fill", "book.closed", "book.closed.fill": return .book
    case "book.pages", "book.circle": return .bookOpen
    case "bookmark", "bookmark.fill": return .bookmark
    case "person", "person.fill", "person.circle": return .userRound
    case "person.2", "person.wave.2.fill": return .users
    case "person.badge.key": return .keyRound
    case "theatermasks.fill": return .drama
    case "tag", "tag.fill": return .tag
    case "calendar": return .calendar
    case "building.2": return .building
    case "globe": return .globe
    case "folder", "folder.fill": return .folder
    case "square.grid.2x2": return .layoutGrid
    case "rectangle.grid.1x2": return .rows2

    // Actions & settings
    case "gear", "gearshape": return .settings
    case "slider.horizontal.3", "slider.vertical.3", "slider.horizontal.below.rectangle": return .slidersHorizontal
    case "sun.max": return .sun
    case "cylinder": return .database
    case "internaldrive": return .hardDrive
    case "wifi": return .wifi
    case "wifi.slash": return .wifiOff
    case "server.rack": return .server
    case "network": return .network
    case "pencil": return .pencil
    case "trash", "trash.fill": return .trash
    case "square.and.arrow.up": return .share
    case "paperplane": return .send
    case "doc.text": return .fileText
    case "doc.on.doc": return .copy
    case "hand.raised": return .hand
    case "checkmark.shield": return .shieldCheck
    case "questionmark.bubble": return .messageCircleQuestionMark
    case "info.circle": return .info
    case "exclamationmark.triangle", "exclamationmark.triangle.fill": return .triangleExclamationPoint
    case "ladybug": return .bug
    case "chart.line.uptrend.xyaxis": return .trendingUp
    case "chart.bar.fill": return .chartColumn
    case "flame.fill": return .flame
    case "trophy.fill": return .trophy
    case "sparkles": return .sparkles
    case "bolt": return .zap
    case "eye.slash": return .eyeOff
    case "lock", "lock.fill": return .lock
    case "lock.open", "lock.open.fill": return .lockOpen
    case "paintpalette": return .palette
    case "photo", "photo.on.rectangle": return .image
    case "camera.viewfinder": return .scanText
    case "phone": return .phone
    case "textformat", "textformat.size": return .aLargeSmall
    case "applewatch": return .watch
    case "tv.and.mediabox": return .tv
    case "sensor.tag.radiowaves.forward": return .nfc
    case "square.stack.3d.down.right": return .download
    case "rectangle.split.2x1": return .rows2
    case "waveform.badge.magnifyingglass": return .audioLines
    default: return nil
    }
  }
}
