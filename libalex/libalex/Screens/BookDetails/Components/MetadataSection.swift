import LucidePlus
import SwiftUI

struct MetadataSection: View {
  @Environment(\.appTheme) var theme
  let model: Model
  @State private var isExpanded = false

  private struct MetadataRow: Identifiable {
    let id: String
    let icon: LucideIconData
    let label: LocalizedStringKey
    let value: String
  }

  private var primaryRows: [MetadataRow] {
    var result: [MetadataRow] = []
    if let publishedYear = model.publishedYear {
      result.append(MetadataRow(id: "published", icon: .calendar, label: "Released", value: publishedYear))
    }
    if let duration = model.durationText {
      result.append(MetadataRow(id: "duration", icon: .clock, label: "Duration", value: duration))
    }
    if let size = model.size {
      result.append(MetadataRow(id: "size", icon: .hardDrive, label: "Size", value: size))
    }
    return result
  }

  private var extraRows: [MetadataRow] {
    var result: [MetadataRow] = []
    if let publisher = model.publisher {
      result.append(MetadataRow(id: "publisher", icon: .building, label: "Publisher", value: publisher))
    }
    if let language = model.language {
      result.append(MetadataRow(id: "language", icon: .globe, label: "Language", value: language))
    }
    if let audioFormat = model.audioFormat {
      result.append(MetadataRow(id: "format", icon: .audioWaveform, label: "Format", value: audioFormat))
    }
    if let bitrate = model.bitrate {
      result.append(MetadataRow(id: "bitrate", icon: .gauge, label: "Bitrate", value: bitrate))
    }
    if let abridged = model.abridged {
      result.append(
        MetadataRow(id: "edition", icon: .bookOpen, label: "Edition", value: abridged ? "Abridged" : "Unabridged")
      )
    }
    if let asin = model.asin {
      result.append(MetadataRow(id: "asin", icon: .hash, label: "ASIN", value: asin))
    }
    if let isbn = model.isbn {
      result.append(MetadataRow(id: "isbn", icon: .barcode, label: "ISBN", value: isbn))
    }
    if let addedAt = model.addedAt, addedAt > Date(timeIntervalSince1970: 0) {
      let formatted = addedAt.formatted(.dateTime.month(.abbreviated).day().year())
      result.append(MetadataRow(id: "added", icon: .calendarPlus, label: "Added", value: formatted))
    }
    if let narrationSize = model.narrationSize {
      result.append(
        MetadataRow(id: "narration", icon: .audioWaveform, label: "Narration", value: "Included (\(narrationSize))")
      )
    }
    return result
  }

  private var visibleRows: [MetadataRow] {
    if primaryRows.isEmpty {
      return extraRows
    }
    return isExpanded ? primaryRows + extraRows : primaryRows
  }

  private var canToggleExpansion: Bool {
    !primaryRows.isEmpty && !extraRows.isEmpty
  }

  var body: some View {
    if !visibleRows.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text("Metadata")
          .font(.headline)

        VStack(alignment: .leading, spacing: 0) {
          ForEach(Array(visibleRows.enumerated()), id: \.element.id) { index, row in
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

            if index < visibleRows.count - 1 {
              Divider()
                .opacity(0.5)
            }
          }

          if canToggleExpansion {
            Divider()
              .opacity(0.5)

            Button {
              withAnimation(.snappy(duration: 0.25)) {
                isExpanded.toggle()
              }
            } label: {
              HStack(spacing: 6) {
                Text(isExpanded ? "Show Less" : "Show More")
                LucideIcon(isExpanded ? LucideIconData.chevronUp : LucideIconData.chevronDown, size: 14, strokeWidth: 2)
              }
              .font(.subheadline.weight(.medium))
              .foregroundStyle(.secondary)
              .frame(maxWidth: .infinity)
              .padding(.vertical, 10)
              .contentShape(.rect)
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .bookPaneCard(variant: .secondary)
        .animation(.snappy(duration: 0.25), value: isExpanded)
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
    var audioFormat: String?
    var bitrate: String?
    var abridged: Bool?
    var asin: String?
    var isbn: String?
    var addedAt: Date?
    var narrationSize: String?
    var hasAudio: Bool
    var isEbook: Bool

    init(
      publisher: String? = nil,
      publishedYear: String? = nil,
      language: String? = nil,
      durationText: String? = nil,
      size: String? = nil,
      audioFormat: String? = nil,
      bitrate: String? = nil,
      abridged: Bool? = nil,
      asin: String? = nil,
      isbn: String? = nil,
      addedAt: Date? = nil,
      hasAudio: Bool = false,
      isEbook: Bool = false
    ) {
      self.publisher = publisher
      self.publishedYear = publishedYear
      self.language = language
      self.durationText = durationText
      self.size = size
      self.audioFormat = audioFormat
      self.bitrate = bitrate
      self.abridged = abridged
      self.asin = asin
      self.isbn = isbn
      self.addedAt = addedAt
      self.hasAudio = hasAudio
      self.isEbook = isEbook
    }
  }
}
