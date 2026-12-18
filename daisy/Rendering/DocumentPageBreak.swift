//
//  DocumentPageBreak.swift
//  daisy
//
//  A page break in an ordinary document, from an HTML comment on its own
//  line:
//
//      <!-- pagebreak -->
//
//  (`<!-- page-break -->` works too). Print and PDF export start a new page
//  there (`EscapingHTMLFormatter+PageBreaks.swift`), DOCX export writes a
//  Word page break (`DocxExporter`), and the reading view shows a thin dashed
//  rule. Other Markdown viewers hide the comment. Only a top-level marker
//  counts: one inside a list, quote, column or card stays an invisible
//  comment, since a page cannot break inside those boxes.
//
//  Shared with the command-line tool (`cli/Shared`), which has no HTML
//  formatter.
//

import Foundation
import Markdown

nonisolated enum DocumentPageBreak {

    /// Whether `block` is exactly the page-break comment.
    static func isMarker(_ block: Markup) -> Bool {
        guard let html = block as? HTMLBlock else { return false }
        let text = html.rawHTML.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("<!--"), text.hasSuffix("-->"),
              !text.dropFirst(4).dropLast(3).contains("-->")
        else { return false }
        let body = text.dropFirst(4).dropLast(3)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return body == "pagebreak" || body == "page-break"
    }
}
