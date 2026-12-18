//
//  EscapingHTMLFormatter+PageBreaks.swift
//  daisy
//
//  The HTML for a `<!-- pagebreak -->` marker (`DocumentPageBreak.swift`).
//  The stylesheet turns it into a forced page break on paper and a dashed
//  rule on screen.
//

import Foundation
import Markdown

nonisolated extension EscapingHTMLFormatter {

    /// The break element. Authored blank lines around it are not restored
    /// (see `visitDocumentBlocks`): on paper they would only push the next
    /// page's first block down, and on screen the rule has its own margin.
    mutating func emitPageBreak(_ block: Markup) {
        emit("<div class=\"md-page-break\" aria-hidden=\"true\"\(sourceLineAttribute(block))></div>\n")
    }
}
