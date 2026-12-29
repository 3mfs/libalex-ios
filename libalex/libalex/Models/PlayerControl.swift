import Foundation
import LucidePlus

enum PlayerControl: String, CaseIterable, Identifiable, Codable {
  case speed
  case timer
  case bookmarks
  case history
  case volume
  case equalizer
  case lock
  case pageMatch
  case ebook

  var id: String { rawValue }

  var displayName: LocalizedStringResource {
    switch self {
    case .speed: "Speed"
    case .timer: "Timer"
    case .bookmarks: "Bookmarks"
    case .history: "History"
    case .volume: "Volume"
    case .equalizer: "Equalizer"
    case .lock: "Lock"
    case .pageMatch: "Page Match"
    case .ebook: "Ebook"
    }
  }

  var systemImage: String {
    switch self {
    case .speed: "speedometer"
    case .timer: "moon.zzz.fill"
    case .bookmarks: "bookmark.fill"
    case .history: "clock.arrow.circlepath"
    case .volume: "speaker.wave.2.fill"
    case .equalizer: "slider.vertical.3"
    case .lock: "lock.fill"
    case .pageMatch: "camera.viewfinder"
    case .ebook: "book"
    }
  }

  var lucideIcon: LucideIconData {
    switch self {
    case .speed: .gauge
    case .timer: .moonStar
    case .bookmarks: .bookmark
    case .history: .clock
    case .volume: .volume2
    case .equalizer: .slidersHorizontal
    case .lock: .lock
    case .pageMatch: .scanText
    case .ebook: .bookOpen
    }
  }

  static var `default`: [PlayerControl] {
    [.speed, .timer, .bookmarks]
  }
}
