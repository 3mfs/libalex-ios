import LucidePlus
import SwiftUI

struct MetadataSection: View {
  @Environment(\.appTheme) var theme
  let model: Model

  private struct MetadataRow: Identifiable {
    let id: String
    let icon: LucideIconData
    let label: LocalizedStringKey
    let value: String
  }

  private var rows: [MetadataRow] {
    var result: [MetadataRow] = []
    if let duration = model.durationText {
      result.append(MetadataRow(id: "duration", icon: .clock, label: "Duration", value: duration))
    }
    if let size = model.size {
      result.append(MetadataRow(id: "size", icon: .hardDrive, label: "Size", value: size))
    }
    if let publishedYear = model.publishedYear {
      result.append(MetadataRow(id: "published", icon: .calendar, label: "Published", value: publishedYear))
    }
    if let publisher = model.publisher {
      result.append(MetadataRow(id: "publisher", icon: .building, label: "Publisher", value: publisher))
    }
    if let language = model.language {
      result.append(MetadataRow(id: "language", icon: .globe, label: "Language", value: language))
    }
    if let bitrate = model.bitrate {
      result.append(MetadataRow(id: "bitrate", icon: .gauge, label: "Bitrate", value: bitrate))
    }
    if let narrationSize = model.narrationSize {
      result.append(
        MetadataRow(id: "narration", icon: .audioWaveform, label: "Narration", value: "Included (\(narrationSize))")
      )
    }
    return result
  }

  var body: some View {
    if !rows.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text("Metadata")
          .font(.headline)

        VStack(alignment: .leading, spacing: 0) {
          ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
            HStack(spacing: 10) {
              LucideIcon(row.icon, size: 15, strokeWidth: 1.9)
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)

              Text(row.label)
                .foregroundStyle(.secondary)

              Spacer(minLength: 8)

              Text(row.value)
                .fontWeight(.medium)
                .multilineTextAlignment(.trailing)
            }
            .font(.subheadline)
            .padding(.vertical, 10)

            if index < rows.count - 1 {
              Divider()
                .opacity(0.5)
            }
          }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .bookPaneCard(variant: .secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

extension MetadataSection {
  struct Model {
    var publisher: String?
    var publishedYear: String?
    var language: String?
    var durationText: String?
    var size: String?
    var bitrate: String?
    var narrationSize: String?
    var hasAudio: Bool
    var isEbook: Bool

    init(
      publisher: String? = nil,
      publishedYear: String? = nil,
      language: String? = nil,
      durationText: String? = nil,
      size: String? = nil,
      bitrate: String? = nil,
      hasAudio: Bool = false,
      isEbook: Bool = false
    ) {
      self.publisher = publisher
      self.publishedYear = publishedYear
      self.language = language
      self.durationText = durationText
      self.size = size
      self.bitrate = bitrate
      self.hasAudio = hasAudio
      self.isEbook = isEbook
    }
  }
}
