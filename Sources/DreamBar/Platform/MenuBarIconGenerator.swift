//
//  MenuBarIconGenerator.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import AppKit

/// Renders the NSImage shown in the menu-bar status item.
///
/// The generator produces a single image containing an optional leading glyph
/// (arrow or coloured dot) and a value string, separated by a configurable gap
/// in points. The same routine handles the standard mono-template look and the
/// "coloured dots" mode — only the colour attributes differ between calls.
enum MenuBarIconGenerator {

    /// One row of the rendered status image.
    struct Row {
        /// Leading glyph drawn at the left edge ("↑", "↓", "●") or `nil` for
        /// no glyph (when `showArrows` is off and dots aren't used).
        let glyph: String?
        /// Numeric value text drawn to the right of the glyph + gap.
        let text: String
        /// When non-nil, the glyph and the text are drawn with this colour
        /// and the resulting image is non-template (coloured-dots mode).
        let color: NSColor?
    }

    /// Builds the menu-bar image. `iconTextGap` is the space between glyph and
    /// text in points (0…12 typically). When all rows have `color == nil` the
    /// image is marked as a template so macOS adapts it to dark/light menu bar.
    static func render(rows: [Row],
                       font: NSFont,
                       iconTextGap: CGFloat,
                       lineSpacing: CGFloat,
                       kern: CGFloat) -> NSImage {

        guard !rows.isEmpty else { return NSImage(size: NSSize(width: 1, height: 22)) }

        let isTemplate = rows.allSatisfy { $0.color == nil }
        let height: CGFloat = 22

        struct Measured {
            let glyphAttr: NSAttributedString?
            let textAttr: NSAttributedString
            let glyphWidth: CGFloat
            let textWidth: CGFloat
            let height: CGFloat
        }

        let measured: [Measured] = rows.map { row in
            var textAttrs: [NSAttributedString.Key: Any] = [.font: font, .kern: kern]
            var glyphAttrs: [NSAttributedString.Key: Any] = [.font: font]
            if let c = row.color {
                textAttrs[.foregroundColor]  = c
                glyphAttrs[.foregroundColor] = c
            }
            let textAttr = NSAttributedString(string: row.text, attributes: textAttrs)
            let glyphAttr = row.glyph.map { NSAttributedString(string: $0, attributes: glyphAttrs) }
            let textSize = textAttr.size()
            let glyphSize = glyphAttr?.size() ?? .zero
            return Measured(glyphAttr: glyphAttr,
                            textAttr: textAttr,
                            glyphWidth: glyphSize.width,
                            textWidth: textSize.width,
                            height: max(textSize.height, glyphSize.height))
        }

        // Use the widest glyph as the column width so all rows stay aligned
        // even when one row has "↑" (slim) and another has "●" (wider).
        let glyphColumn = measured.map(\.glyphWidth).max() ?? 0
        let hasGlyph    = glyphColumn > 0
        let effectiveGap: CGFloat = hasGlyph ? iconTextGap : 0

        // Fix the text column to the worst-case width so the menu-bar item's
        // total width never changes as digits or units change. Without this,
        // the popup panel would visibly shift left/right every second.
        let canonicalText = "999.99 MB/s" as NSString
        let canonicalWidth = canonicalText.size(withAttributes: [.font: font, .kern: kern]).width
        let textColumn  = max(canonicalWidth, measured.map(\.textWidth).max() ?? 0)
        let contentWidth = glyphColumn + effectiveGap + textColumn
        let width = max(20, contentWidth + 8)

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            let lineHeight = measured.first?.height ?? font.pointSize
            let totalHeight: CGFloat
            if rows.count == 1 {
                totalHeight = lineHeight
            } else {
                totalHeight = lineHeight * CGFloat(rows.count) + lineSpacing * CGFloat(rows.count - 1)
            }
            let topY = (rect.height + totalHeight) / 2 - lineHeight

            let textOriginX  = rect.minX + (rect.width - contentWidth) / 2 + glyphColumn + effectiveGap
            let glyphOriginX = rect.minX + (rect.width - contentWidth) / 2

            for (idx, m) in measured.enumerated() {
                let y = topY - CGFloat(idx) * (lineHeight + lineSpacing)
                if let glyph = m.glyphAttr {
                    let gx = glyphOriginX + (glyphColumn - m.glyphWidth) / 2
                    glyph.draw(at: NSPoint(x: gx, y: y))
                }
                let tx = textOriginX + (textColumn - m.textWidth)
                m.textAttr.draw(at: NSPoint(x: tx, y: y))
            }
            return true
        }
        image.isTemplate = isTemplate
        return image
    }
}
