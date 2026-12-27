import SwiftUI

struct FlowLayout: Layout {
  var spacing: CGFloat = 8
  var alignment: HorizontalAlignment = .leading

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let rows = computeRows(proposal: proposal, subviews: subviews)
    return CGSize(
      width: proposal.width ?? 0,
      height: rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * spacing
    )
  }

  func placeSubviews(
    in bounds: CGRect,
    proposal: ProposedViewSize,
    subviews: Subviews,
    cache: inout ()
  ) {
    let maxWidth = bounds.width
    let rows = computeRows(proposal: ProposedViewSize(width: maxWidth, height: proposal.height), subviews: subviews)
    let subviewProposal = ProposedViewSize(width: maxWidth, height: nil)
    var y = bounds.minY

    for row in rows {
      var x: CGFloat
      switch alignment {
      case .center:
        x = bounds.minX + max(0, (bounds.width - row.width) / 2)
      case .trailing:
        x = bounds.maxX - row.width
      default:
        x = bounds.minX
      }

      for subview in row.subviews {
        let size = subview.sizeThatFits(subviewProposal)
        subview.place(
          at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
          proposal: subviewProposal
        )
        x += size.width + spacing
      }
      y += row.height + spacing
    }
  }

  private func computeRows(proposal: ProposedViewSize, subviews: Subviews) -> [Row] {
    var rows: [Row] = []
    var currentRow: [LayoutSubview] = []
    var currentRowWidth: CGFloat = 0
    var currentRowHeight: CGFloat = 0

    let maxWidth = proposal.width ?? .infinity
    let subviewProposal = ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil)

    for subview in subviews {
      let size = subview.sizeThatFits(subviewProposal)
      let needsNewRow = currentRowWidth + size.width + (currentRow.isEmpty ? 0 : spacing) > maxWidth

      if needsNewRow && !currentRow.isEmpty {
        rows.append(Row(subviews: currentRow, width: currentRowWidth, height: currentRowHeight))
        currentRow = []
        currentRowWidth = 0
        currentRowHeight = 0
      }

      currentRow.append(subview)
      currentRowWidth += size.width + (currentRow.count > 1 ? spacing : 0)
      currentRowHeight = max(currentRowHeight, size.height)
    }

    if !currentRow.isEmpty {
      rows.append(Row(subviews: currentRow, width: currentRowWidth, height: currentRowHeight))
    }

    return rows
  }

  private struct Row {
    let subviews: [LayoutSubview]
    let width: CGFloat
    let height: CGFloat
  }
}
