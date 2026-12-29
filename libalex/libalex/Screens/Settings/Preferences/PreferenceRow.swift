import LucidePlus
import SwiftUI

struct PreferenceRow: View {
  let systemImage: String
  let lucideIcon: LucideIconData?
  let tint: Color
  let title: Text
  let subtitle: Text?

  init(
    systemImage: String,
    lucideIcon: LucideIconData? = nil,
    tint: Color,
    title: Text,
    subtitle: Text? = nil
  ) {
    self.systemImage = systemImage
    self.lucideIcon = lucideIcon
    self.tint = tint
    self.title = title
    self.subtitle = subtitle
  }

  init(
    systemImage: String,
    lucideIcon: LucideIconData? = nil,
    tint: Color,
    title: LocalizedStringKey,
    subtitle: LocalizedStringKey? = nil
  ) {
    self.init(
      systemImage: systemImage,
      lucideIcon: lucideIcon,
      tint: tint,
      title: Text(title),
      subtitle: subtitle.map { Text($0) }
    )
  }

  var body: some View {
    HStack(spacing: 12) {
      RoundedRectangle(cornerRadius: 10)
        .fill(tint.opacity(0.15))
        .frame(width: 34, height: 34)
        .overlay {
          if let icon = lucideIcon ?? AppSymbolMap.lucideIcon(for: systemImage) {
            LucideIcon(icon, size: 17, strokeWidth: 2)
              .foregroundStyle(tint)
          } else {
            Image(systemName: systemImage)
              .font(.system(size: 16, weight: .semibold))
              .foregroundStyle(tint)
          }
        }
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 2) {
        title
          .font(.subheadline)
          .fontWeight(.medium)

        if let subtitle {
          subtitle
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
    }
  }
}
