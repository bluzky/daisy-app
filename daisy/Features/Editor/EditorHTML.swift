// The production editor page, shared with the WebKit layout tests.
import Foundation

nonisolated enum EditorHTML {
    /// Space reserved for the editable language control above fenced code.
    static let codeLanguageHeaderHeight: CGFloat = 28

    /// CSS `max-width` for the editor column under a Content Width setting.
    static func columnMaxWidth(_ columnWidth: Int?) -> String {
        // `100%`, not `none`: `none` can't be interpolated, so Full Width
        // would snap instead of animating.
        columnWidth.map { "\($0)px" } ?? "100%"
    }

    struct Configuration {
        var fullWidth = false
        /// Column measure in CSS px when not `fullWidth`.
        var columnWidth = MarkdownHTML.contentColumnWidth
        /// The reader's text size, mirroring the preview. Seeds
        /// `--mdp-text-scale`, which scales type and text spacing only, so
        /// the column and gutters keep their measure; the host updates the
        /// property live when the text size changes.
        var textScale: CGFloat = 1
        var lightPageBackground = "transparent"
        var darkPageBackground = "transparent"
        var themeOverrideCSS = ""
        /// Document font, reader layout and text alignment, in the one
        /// element a live settings change rewrites (see `readerStyleCSS`).
        var readerStyleCSS = ""
        var usesPageScrolling = false
        /// A fence name or alias to edit the file as code, "" for plain text,
        /// nil for the Markdown editor. Source and text files take this path.
        var codeLanguage: String?
        var bridgeName = "mdEditorHost"
        /// Enabled flag per editor module id; see `MarkdownHTML.editorExtensionState`.
        var extensionState: [String: Bool] = [:]
        /// Static CSS from editor-capable extensions; see `MarkdownHTML.editorExtensionCSS`.
        var extensionCSS = ""
        /// `<script>` elements from editor-capable extensions, emitted before
        /// the bundle; see `MarkdownHTML.editorExtensionBodyHTML`.
        var extensionBodyHTML = ""
        /// Per-module option strings, keyed by module id (localized labels).
        var extensionOptions: [String: [String: String]] = [:]
    }

    /// The reader settings the preview bakes into its page, as one stylesheet
    /// for the editor: font stack, layout variables and prose alignment.
    static func readerStyleCSS(documentFont: DocumentFontSetting,
                               readerLayout: ReaderLayoutSetting,
                               textAlignment: TextAlignmentSetting) -> String {
        var css = """
        :root {
            --mdp-doc-font: \(documentFont.fontFamily);
            --mdp-code-font-size: \(documentFont.codeFontSize);
        }
        """
        let layout = readerLayout.pageCSS
        if !layout.isEmpty { css += "\n" + layout }
        if textAlignment != .automatic {
            let alignment = textAlignment == .justified ? "justify" : textAlignment.rawValue
            // Source lines only; code, tables, rules and images keep their own layout.
            css += """

            #editor .cm-line:not(.cm-md-codeblock):not(.cm-md-table):not(.cm-md-rule-line):not(.cm-md-image-line) {
                text-align: \(alignment);
                text-align-last: auto;
            }
            """
        }
        return css
    }

    static func render(markdown: String,
                       editorJavaScript: String,
                       includesMermaid: Bool = false,
                       assetBaseURL: URL? = nil,
                       configuration: Configuration = Configuration()) -> String {
        let columnMaxWidth = Self.columnMaxWidth(configuration.fullWidth ? nil : configuration.columnWidth)
        let lightPageBackground = configuration.lightPageBackground
        let darkPageBackground = configuration.darkPageBackground
        let usesPageScrolling = configuration.usesPageScrolling
        return """
        <!DOCTYPE html>
        <html data-page-scrolling="\(usesPageScrolling)"\(configuration.codeLanguage == nil ? "" : " data-code-mode")>
        <head>
        <meta charset="UTF-8">
        \(assetBaseURL.map { "<base href=\"\(htmlAttributeLiteral(MarkdownAssetResolution.baseHref(forFolder: $0)))\">" } ?? "")
        <style>
        /* Palette and type scale mirror MarkdownHTML.stylesheet so entering
           edit mode doesn't visually change the document. */
        :root {
            color-scheme: light dark;
            /* Semantic system colors resolve per appearance on their own. */
            --text: -apple-system-label;
            --secondary: -apple-system-secondary-label;
            --quote-border: -apple-system-quaternary-label;
            --aside-bg: #f5f5f7;
            --grid: -apple-system-separator;
            --accent: var(--link);
            --link: rgb(0, 104, 218);
            --code-bg: #f9f9f9;
            --code-border: #f0f0f0;
            /* Same code palette as the preview stylesheet. */
            \(MarkdownHTML.lightCodePaletteCSS)
            --mdp-text-scale: \(configuration.textScale);
            --mdp-column-max-width: \(columnMaxWidth);
        }
        @media (prefers-color-scheme: dark) {
            :root {
                --link: rgb(65, 156, 255);
                --aside-bg: #323232;
                --code-bg: #262626;
                --code-border: #323232;
                \(MarkdownHTML.darkCodePaletteCSS)
            }
        }
        html, body {
            margin: 0;
            padding: 0;
            height: 100%;
            overflow: hidden;
            overscroll-behavior-x: none;
            background: \(lightPageBackground);
        }
        @media (prefers-color-scheme: dark) {
            html, body { background: \(darkPageBackground); }
        }
        body {
            font-family: var(--font-body, var(--mdp-doc-font, \(MarkdownHTML.bodyFontFamily)));
            font-size: \(MarkdownHTML.textScaled(MarkdownHTML.bodyFontSize));
            font-weight: var(--mdp-body-weight, 400);
            line-height: var(--mdp-line-height, \(MarkdownHTML.bodyLineHeight));
            letter-spacing: var(--mdp-letter-spacing, normal);
            word-spacing: var(--mdp-word-spacing, normal);
            color: var(--text);
            -webkit-font-smoothing: antialiased;
        }
        #editor {
            height: 100%;
            box-sizing: border-box;
        }
        .cm-editor { height: 100%; outline: none; }
        .cm-editor.cm-focused { outline: none; }
        /* CodeMirror injects its base theme into <head> at runtime — after
           this block — and it sets .cm-scroller to monospace. Win on
           specificity (#editor), not on order. */
        #editor .cm-scroller {
            overflow-x: hidden;
            overflow-y: auto;
            overscroll-behavior-x: none;
            /* Without page scrolling the document scrolls here: the thin
               bar, matching Read Mode. */
            scrollbar-width: thin;
            /* Keep page gutters outside the editable content column. */
            padding-inline: var(--mdp-page-padding, \(MarkdownHTML.pagePaddingHorizontal)px);
            /* Document clearance is outside contenteditable and scrolls
               away naturally; it must not be a fixed interaction shield. */
            padding-top: calc(\(MarkdownHTML.pagePaddingTop + (usesPageScrolling ? MarkdownHTML.appPageTopClearance : 0))px / var(--mdp-chrome-zoom, 1));
            cursor: default;
            box-sizing: border-box;
            font-family: var(--font-body, var(--mdp-doc-font, \(MarkdownHTML.bodyFontFamily))) !important;
            font-size: \(MarkdownHTML.textScaled(MarkdownHTML.bodyFontSize));
            font-weight: var(--mdp-body-weight, 400);
            line-height: var(--mdp-line-height, \(MarkdownHTML.bodyLineHeight));
            letter-spacing: var(--mdp-letter-spacing, normal);
            word-spacing: var(--mdp-word-spacing, normal);
        }
        #editor .cm-content {
            width: 100%;
            max-width: var(--mdp-column-max-width);
            transition: max-width 0.5s cubic-bezier(0.65, 0, 0.35, 1);
            min-height: 100%;
            margin: 0 auto;
            /* Reader margins: symmetric inset inside the column, as in the preview. */
            padding: 0 var(--mdp-page-inset, 0px) \(MarkdownHTML.pagePaddingBottom)px;
            box-sizing: border-box;
            caret-color: var(--text);
            cursor: text;
            /* A flex column keeps WebKit from painting the native selection
               across the gaps between lines, so a selection follows the text
               like the preview. Lines carry padding, never margins, so the
               layout is unchanged. */
            display: flex;
            flex-direction: column;
            align-items: stretch;
        }
        #editor .cm-line {
            padding: 0;
        }
        /* Code files: a full-width monospace buffer with a line-number
           gutter, not the reader column. */
        html[data-code-mode] #editor .cm-scroller {
            font-family: var(--font-code, ui-monospace, "SF Mono", Menlo, monospace) !important;
            font-size: 0.9em;
            line-height: 1.5;
            padding-inline: 0;
        }
        @media (prefers-reduced-motion: reduce) {
            #editor .cm-content { transition: none; }
        }
        html[data-code-mode] #editor .cm-content {
            max-width: none;
            margin: 0;
            padding: 0 16px \(MarkdownHTML.pagePaddingBottom)px 8px;
        }
        html[data-code-mode] #editor .cm-gutters {
            background: transparent;
            border: none;
            color: var(--secondary);
        }
        html[data-code-mode] #editor .cm-activeLine { background: rgba(128, 128, 128, 0.1); }
        /* Hanging trailing spaces must not push the last word onto a new
           line. Match read-mode wrapping while preserving editable spaces. */
        #editor .cm-content.cm-lineWrapping { white-space: pre-wrap; }
        #editor .cm-line[dir="rtl"] { text-align: right; }
        #editor .cm-line[dir="ltr"] { text-align: left; }

        /* Headings — preview's scale, padding instead of margin so
           CodeMirror's per-line height measurement stays exact.
           Every line-level rule needs the #editor prefix to outrank
           `#editor .cm-line { padding: 0 }` above. */
        #editor .cm-md-h1, #editor .cm-md-h2, #editor .cm-md-h3,
        #editor .cm-md-h4, #editor .cm-md-h5, #editor .cm-md-h6 {
            font-family: var(--font-heading, inherit);
            font-weight: 600;
            line-height: 1.25;
            padding-top: calc(0.6rem * var(--mdp-text-scale, 1) + 0.5em);
        }
        \(MarkdownHTML.headingColorRules(selector: { "#editor .cm-md-h\($0)" }))
        #editor .cm-md-h1 { font-size: 2em; }
        /* Mirror the preview's first-child margin reset so the document
           starts at the same height in both modes. */
        #editor .cm-content > .cm-line:first-child { padding-top: 0; }
        #editor .cm-md-h2 { font-size: 1.692em; }
        #editor .cm-md-h3 { font-size: 1.308em; }
        #editor .cm-md-h4 { font-size: 1.154em; }
        #editor .cm-md-h5 { font-size: 1em; }
        #editor .cm-md-h6 { font-size: 0.846em; }
        /* A visible source blank already owns the gap before the heading;
           retain the preview's small amount of extra breathing room. */
        #editor .cm-md-h1.cm-md-heading-after-blank,
        #editor .cm-md-h2.cm-md-heading-after-blank,
        #editor .cm-md-h3.cm-md-heading-after-blank,
        #editor .cm-md-h4.cm-md-heading-after-blank,
        #editor .cm-md-h5.cm-md-heading-after-blank,
        #editor .cm-md-h6.cm-md-heading-after-blank {
            padding-top: \(MarkdownHTML.textScaled(MarkdownHTML.blankLineGap));
        }
        /* A source line whose height another element owns collapses to
           nothing: inactive code fence lines (the card transfers their
           styling to the code lines), and a single blank opening the
           document. Blank separators before other blocks resize instead —
           .cm-md-block-separator lines carry an inline height matching the
           preview margin of the block that follows. Additional blank lines
           keep their natural height in both surfaces. */
        #editor .cm-md-line-collapsed {
            height: 0;
            min-height: 0;
            line-height: 0;
            overflow: hidden;
        }

        #editor .cm-md-heading-marker,
        #editor .cm-md-heading-marker * {
            color: var(--secondary);
        }

        /* Keep hidden syntax measurable for inactive heading alignment. */
        #editor .cm-md-heading-source-hidden {
            visibility: hidden;
        }
        /* Inactive heading text aligns with the document column;
           active headings show their prefix inline. */
        #editor .cm-md-heading-inactive {
            text-indent: calc(-1 * var(--cm-md-heading-prefix-width, 0px));
        }
        /* Setext underline source remains editable, but Markdown consumes its
           physical line when rendering the heading. Collapse that line and
           paint the marker into the heading's existing bottom spacing so the
           following block starts at the same vertical position as preview. */
        #editor .cm-md-setext-marker-line {
            position: relative;
            height: 0;
            min-height: 0;
            line-height: 0;
            overflow: visible;
        }
        #editor .cm-md-setext-source {
            position: absolute;
            inset-inline-start: 0;
            top: 0;
            font-size: \(MarkdownHTML.textScaled(MarkdownHTML.bodyFontSize));
            line-height: \(MarkdownHTML.bodyLineHeight);
            color: var(--secondary);
            white-space: pre;
        }

        /* The bundle sets the depth-dependent start padding and one 4px
           rule per nesting level as background images (positions inline).
           The rule stops above the block gap the bundle adds when another
           block follows the quotation without a blank line. */
        #editor .cm-content > .cm-line.cm-md-quote {
            padding-inline-end: 1em;
            padding-top: var(--cm-md-quote-top);
            padding-bottom: calc(var(--cm-md-quote-bottom) + var(--cm-md-block-gap, 0px));
            color: var(--secondary);
            background-repeat: no-repeat;
            background-size: 4px calc(100% - var(--cm-md-quote-top) - var(--cm-md-quote-bottom) - var(--cm-md-block-gap, 0px));
        }
        /* Callouts mirror .markdown-alert in the preview stylesheet. The box
           is a ::before so it stops above the block gap; each line only
           carries padding. */
        #editor .cm-content > .cm-line.cm-md-alert {
            position: relative;
            isolation: isolate;
            --alert-color: var(--link);
            padding-inline: 20px 16px;
            color: var(--text);
        }
        #editor .cm-content > .cm-line.cm-md-alert::before {
            content: "";
            position: absolute;
            inset: 0 0 var(--cm-md-block-gap, 0px) 0;
            z-index: -1;
            background: var(--aside-bg);
            border-inline-start: 4px solid var(--alert-color);
        }
        #editor .cm-content > .cm-line.cm-md-alert-first { padding-top: 12px; }
        #editor .cm-content > .cm-line.cm-md-alert-first::before { border-start-start-radius: 6px; border-start-end-radius: 6px; }
        #editor .cm-content > .cm-line.cm-md-alert-last {
            padding-bottom: calc(12px + var(--cm-md-block-gap, 0px));
        }
        #editor .cm-content > .cm-line.cm-md-alert-last::before { border-end-start-radius: 6px; border-end-end-radius: 6px; }
        #editor .cm-content > .cm-line.cm-md-alert-tip { --alert-color: #1a7f37; }
        #editor .cm-content > .cm-line.cm-md-alert-important { --alert-color: #8250df; }
        #editor .cm-content > .cm-line.cm-md-alert-warning { --alert-color: #9a6700; }
        #editor .cm-content > .cm-line.cm-md-alert-caution { --alert-color: #d1242f; }
        #editor .cm-content > .cm-line.cm-md-alert-first {
            font-weight: 600;
            color: var(--alert-color);
        }
        .cm-md-alert-title {
            display: inline-flex;
            align-items: center;
            line-height: 1;
        }
        .cm-md-alert-icon { width: 1em; height: 1em; margin-right: 0.5em; fill: currentColor; }
        .cm-md-strong { font-weight: 600; color: var(--bold, inherit); }
        .cm-md-emphasis { font-style: italic; }
        .cm-md-strikethrough { text-decoration: line-through; }
        .cm-md-highlight {
            background: rgba(255, 216, 77, 0.55);
            border-radius: 2px;
            box-decoration-break: clone;
            -webkit-box-decoration-break: clone;
        }
        /* Same size as Read mode: `--mdp-code-font-size` follows the
           document font (smaller beside a serif), and a heading's code takes
           the heading size. */
        .cm-md-inline-code {
            font-family: var(--font-code, ui-monospace, "SF Mono", Menlo, monospace);
            font-size: var(--mdp-code-font-size, 0.9em);
            background: var(--code-bg);
            border: 0.5px solid var(--code-border);
            border-radius: 5px;
            padding: 0.15em 0.3em;
            overflow-wrap: anywhere;
            -webkit-box-decoration-break: clone;
            box-decoration-break: clone;
        }
        #editor :is(.cm-md-h1, .cm-md-h2, .cm-md-h3, .cm-md-h4, .cm-md-h5, .cm-md-h6) .cm-md-inline-code {
            font-size: inherit;
        }
        .cm-md-link { color: var(--link); }
        .cm-md-url { color: var(--secondary); }
        /* Links underline on hover; holding Cmd (Cmd+click opens them)
           adds the pointer. */
        .cm-md-link:hover, .cm-md-url:hover { text-decoration: underline; }
        .cm-mod-held :is(.cm-md-link, .cm-md-url):hover { cursor: pointer; }
        .cm-md-image-preview {
            display: inline-flex;
            max-width: 100%;
            flex-direction: column;
            align-items: flex-start;
            vertical-align: middle;
            cursor: pointer;
        }
        .cm-md-image-preview img {
            display: block;
            max-width: 100%;
            max-height: 70vh;
            object-fit: contain;
            border-radius: 8px;
        }
        /* A standalone image fills its line; aligning its top avoids the
           extra text-baseline space below CodeMirror's inline widget. */
        .cm-md-image-line .cm-md-image-preview {
            vertical-align: top;
        }
        .cm-md-image-preview.cm-md-image-error img {
            display: none;
        }
        .cm-md-image-source {
            display: none;
            max-width: 100%;
            margin-top: 4px;
            padding: 3px 6px;
            overflow-wrap: anywhere;
            color: var(--secondary);
            background: color-mix(in srgb, var(--code-bg) 82%, transparent);
            border-radius: 4px;
            cursor: text;
            white-space: pre-wrap;
        }
        .cm-md-image-preview:hover .cm-md-image-source,
        .cm-md-image-preview:focus-within .cm-md-image-source {
            display: block;
        }
        /* Mirror the preview's list geometry. JavaScript adds an inline
           padding value derived from semantic list depth, rather than relying
           on proportional-font source spaces. The marker hangs inside the
           final 2.1em step, so active and inactive item text stays aligned. */
        #editor .cm-md-list-item {
            padding-inline-start: 2.1em;
            text-indent: -2.1em;
        }
        .cm-md-task-completed {
            color: var(--secondary);
            text-decoration: line-through;
        }
        #editor .cm-md-task-line {
            text-indent: 0 !important;
        }
        .cm-md-task-marker {
            display: inline;
        }
        .cm-md-task-marker input {
            appearance: none;
            -webkit-appearance: none;
            font: inherit;
            width: 0.9em;
            height: 0.9em;
            margin: 0;
            margin-inline-start: calc(-0.9em - 0.25em);
            margin-inline-end: 0.25em;
            vertical-align: calc(0.5cap - 0.45em);
            border: 1.5px solid var(--grid);
            border-radius: 25%;
            background: transparent;
            position: relative;
            cursor: pointer;
        }
        /* A numbered task's number fills the marker box, so its checkbox
           sits at the start of the text instead of hanging. */
        .cm-md-task-inline input {
            margin-inline-start: 0;
            margin-inline-end: 0.35em;
        }
        .cm-md-task-marker input:checked {
            border-color: var(--accent);
            background: var(--accent);
        }
        .cm-md-task-marker input:checked::after {
            content: "";
            position: absolute;
            inset: 0;
            background-image: url('data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><path d="M4.4 8.4 L7 11 L11.6 5.4" fill="none" stroke="white" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>');
            background-repeat: no-repeat;
            background-position: center;
            background-size: 100% 100%;
        }
        .cm-md-bullet {
            display: inline-block;
            width: 2.1em;
            text-indent: 0;
            text-align: end;
            padding-inline-end: 0.75em;
            box-sizing: border-box;
            /* The glyph keeps its box for alignment but renders transparent;
               the ::after circle below matches the preview's painted bullet. */
            color: transparent;
            position: relative;
        }
        .cm-md-bullet::after {
            content: "";
            position: absolute;
            /* Match the preview's 0.75em gap between the circle and the
               item text. */
            inset-inline-end: 0.75em;
            top: 50%;
            transform: translateY(-50%);
            width: 0;
            height: 0;
            border: 0.2em solid var(--link);
            border-radius: 50%;
        }
        /* Ordered markers share the bullet's hanging box: right-aligned,
           tabular digits, accent color. */
        .cm-md-ordered {
            display: inline-block;
            width: 2.1em;
            text-indent: 0;
            text-align: end;
            padding-inline-end: 0.5em;
            box-sizing: border-box;
            font-variant-numeric: tabular-nums;
        }
        .cm-md-ordered { color: var(--link); }
        /* Continuation lines of an item keep the depth padding but no hanging
           indent, so they align with the item text like the preview. */
        #editor .cm-md-list-continuation {
            text-indent: 0 !important;
        }
        /* Preview list items after the first carry a margin-top. */
        #editor .cm-md-list-item-gap {
            padding-top: \(MarkdownHTML.textScaled(MarkdownHTML.listItemSpacing));
        }
        #editor .cm-md-rule-line {
            height: 1px;
            min-height: 0;
            line-height: 0;
        }
        .cm-md-hr {
            display: inline-block;
            width: 100%;
            border-top: 1px solid var(--grid);
            vertical-align: top;
        }
        #editor .cm-md-code-card {
            position: relative;
            display: grid;
            grid-template-columns: max-content;
            /* Classic horizontal scrollbars must not stretch the code rows
               or introduce a second scrollbar that shifts the sticky header. */
            grid-auto-rows: max-content;
            align-content: start;
            overflow-x: auto;
            overflow-y: hidden;
            border: 0.5px solid var(--code-border);
            border-radius: 16px;
            background: var(--code-bg);
        }
        #editor .cm-md-codeblock {
            font-family: var(--font-code, ui-monospace, "SF Mono", Menlo, monospace);
            font-size: 1em;
            line-height: 1.3;
            position: relative;
            padding: 0;
            white-space: pre;
            min-width: var(--code-card-width, 100%);
        }
        #editor .cm-md-code-scroll-text {
            display: inline-block;
            padding-inline: 16px;
        }
        #editor .cm-md-codeblock:not(.cm-md-code-wrapped):not(:has(.cm-md-code-scroll-text)) {
            box-sizing: border-box;
            padding-inline-start: 16px;
        }
        #editor .cm-md-codeblock:not(.cm-md-code-wrapped):not(:has(.cm-md-code-scroll-text)) .cm-md-code-language {
            margin-inline-start: -7px;
        }
        #editor .cm-md-codeblock-first { padding-top: 16px; }
        #editor .cm-md-codeblock-last { padding-bottom: 16px; }
        #editor .cm-md-codeblock-first:has(.cm-md-code-language) {
            padding-top: calc(16px + \(codeLanguageHeaderHeight)px);
        }
        #editor .cm-md-code-fence-source-hidden {
            visibility: hidden;
        }
        #editor .cm-md-code-language {
            /* Native sticky positioning keeps controls fixed during async
               scrolling, before JavaScript receives the scroll event. */
            position: sticky;
            /* Text starts at the same 16px inset as the read-only label:
               subtract the input's padding and 1px border. */
            inset-inline-start: 9px;
            margin-inline: 9px 10px;
            margin-top: calc(-8px - \(codeLanguageHeaderHeight)px);
            margin-bottom: 8px;
            width: calc(var(--code-card-width, 100%) - 19px);
            height: 28px;
            display: flex;
            align-items: center;
            gap: 4px;
            cursor: default;
            z-index: 1;
            line-height: 1;
            white-space: nowrap;
        }
        #editor .cm-md-code-language-input {
            display: block;
            width: 14em;
            flex: 0 1 14em;
            margin-inline-end: auto;
            max-width: 100%;
            min-width: 4.5em;
            box-sizing: border-box;
            padding: 2px 6px;
            border: 1px solid transparent;
            border-radius: 5px;
            background: transparent;
            color: var(--secondary);
            font: 11px/14px -apple-system, BlinkMacSystemFont, sans-serif;
            outline: none;
        }
        #editor .cm-md-code-action {
            display: inline-flex; align-items: center; justify-content: center;
            flex: none; width: 28px; height: 28px; padding: 0;
            appearance: none; border: 0; border-radius: 50%;
            color: var(--secondary); background: transparent; cursor: pointer;
        }
        #editor .cm-md-code-action:hover { color: var(--text); background: color-mix(in srgb, var(--text) 10%, transparent); }
        #editor .cm-md-code-action:focus-visible { outline: 2px solid AccentColor; outline-offset: 1px; }
        #editor .cm-md-code-card-wrapped { grid-template-columns: minmax(0, 1fr); }
        #editor .cm-md-code-wrapped { min-width: 0; white-space: pre-wrap; overflow-wrap: anywhere; padding-inline: 16px; }
        #editor .cm-md-code-wrapped .cm-md-code-scroll-text { display: inline; padding-inline: 0; }
        #editor .cm-md-code-wrapped .cm-md-code-language { position: relative; inset-inline-start: auto; margin-inline: -7px; }
        #editor .cm-md-code-language-input::placeholder {
            color: var(--secondary);
            opacity: 0.8;
        }
        #editor .cm-md-code-language-input:hover {
            color: var(--text);
        }
        #editor .cm-md-code-language-input:focus {
            background: color-mix(in srgb, var(--text) 4%, var(--code-bg));
            color: var(--text);
            border-color: var(--grid);
            caret-color: var(--link);
            box-shadow: none;
        }
        /* Frontmatter — a quiet metadata card above the document, echoing
           the preview's properties panel. YAML stays editable; only the
           --- delimiters are dimmed. */
        #editor .cm-md-frontmatter {
            font-family: var(--font-code, ui-monospace, "SF Mono", Menlo, monospace);
            font-size: 0.82em;
            line-height: 1.6;
            color: var(--secondary);
            background: color-mix(in srgb, var(--code-bg) 50%, transparent);
            padding: 0 14px;
        }
        /* Outranks the `.cm-line:first-child { padding-top: 0 }` reset so
           the card keeps its inset when it opens the document. */
        #editor .cm-content > .cm-line.cm-md-frontmatter-first {
            border-radius: 15px 15px 0 0;
            padding-top: 8px;
        }
        #editor .cm-md-frontmatter-last {
            border-radius: 0 0 15px 15px;
            padding-bottom: 8px;
        }
        .cm-md-frontmatter-delim {
            opacity: 0.45;
        }
        /* The row that opens and closes the card. Collapsed, it is the whole
           card; open, it is the card's top edge. */
        #editor .cm-md-frontmatter-header {
            display: flex;
            align-items: baseline;
            gap: 8px;
            padding: 8px 14px;
            border-radius: 15px;
            font-family: var(--font-code, ui-monospace, "SF Mono", Menlo, monospace);
            font-size: 0.82em;
            line-height: 1.6;
            color: var(--secondary);
            background: color-mix(in srgb, var(--code-bg) 50%, transparent);
            cursor: pointer;
            -webkit-user-select: none;
            user-select: none;
        }
        #editor .cm-md-frontmatter-header:hover { color: var(--text); }
        #editor .cm-md-frontmatter-header.is-expanded {
            border-radius: 15px 15px 0 0;
            padding-bottom: 0;
        }
        #editor .cm-md-frontmatter-chevron { width: 1em; text-align: center; flex: none; }
        #editor .cm-md-frontmatter-label { font-weight: 600; flex: none; }
        #editor .cm-md-frontmatter-summary {
            min-width: 0;
            overflow: hidden;
            text-overflow: ellipsis;
            white-space: nowrap;
            opacity: 0.7;
        }
        /* The open card's first line continues the header instead of
           starting a second rounded card. */
        #editor .cm-content > .cm-md-frontmatter-header.is-expanded + .cm-line.cm-md-frontmatter-first {
            border-radius: 0;
            padding-top: 0;
        }
        .cm-md-fence-info { color: var(--secondary); }
        .cm-md-mermaid-preview {
            /* Outer spacing comes from the block separator lines, matching
               the preview's .mermaid-figure margin. */
            position: relative;
            margin: 0 auto;
            /* Sized like the preview's .mermaid-figure: only the width is
               capped, at the diagram's natural width, and the ::before sizer
               applies the aspect ratio inside padding that mirrors the
               stage's, so a wide diagram doesn't letterbox. Text size leaves
               diagrams at their natural size. */
            --mm-padding: 16px;
            padding: var(--mm-padding);
            width: 100%;
            max-width: calc(var(--mm-natural-width, 100%) + 2 * var(--mm-padding));
            overflow: hidden;
            border-radius: 15px;
            background: var(--code-bg);
            cursor: text;
            box-sizing: border-box;
        }
        .cm-md-mermaid-preview::before {
            content: "";
            display: block;
            aspect-ratio: var(--mm-aspect, 4 / 3);
        }
        .cm-md-mermaid-stage {
            position: absolute;
            inset: 0;
            padding: var(--mm-padding, 16px);
            box-sizing: border-box;
            display: flex;
            align-items: center;
            justify-content: center;
            color: var(--secondary);
        }
        .cm-md-mermaid-stage svg {
            display: block;
            width: 100%;
            max-width: none !important;
            height: 100%;
        }
        .cm-md-mermaid-error {
            border: 1px solid color-mix(in srgb, #d1242f 45%, transparent);
        }
        .cm-md-table {
            font-family: var(--font-code, ui-monospace, "SF Mono", Menlo, monospace);
            font-size: 0.88em;
        }
        .cm-md-table-widget {
            position: relative;
            width: 100%;
            /* Outer spacing comes from the block separator lines, matching
               the preview's table margin. */
            margin: 0;
            max-width: 100%;
            overflow: visible;
            /* The widget sits inside .cm-md-table's monospace line, so it
               restates the document type settings. */
            font-family: var(--font-body, var(--mdp-doc-font, \(MarkdownHTML.bodyFontFamily)));
            font-size: \(MarkdownHTML.textScaled(MarkdownHTML.bodyFontSize));
            font-weight: var(--mdp-body-weight, 400);
            line-height: var(--mdp-line-height, \(MarkdownHTML.bodyLineHeight));
            letter-spacing: var(--mdp-letter-spacing, normal);
            word-spacing: var(--mdp-word-spacing, normal);
        }
        .cm-md-table-widget:focus {
            outline: none;
        }
        .cm-md-table-scroll {
            width: 100%;
            max-width: 100%;
            overflow-x: auto;
        }
        .cm-md-table-grid {
            width: 100%;
            border-collapse: collapse;
            table-layout: auto;
        }
        .cm-md-table-grid th,
        .cm-md-table-grid td {
            padding: 0;
            border-top: 1px solid var(--grid);
            border-bottom: 1px solid var(--grid);
            text-align: left;
            vertical-align: top;
            /* As in Read mode: a column never narrows below 100px. */
            min-width: 100px;
        }
        .cm-md-table-grid th {
            font-weight: 600;
        }
        /* Only the cell's text is selectable. A native selection that ends in
           the <td>'s empty space (below a short cell's text, after a drag or
           double-click) makes WebKit fill that space with selection blue. */
        .cm-md-table-grid th,
        .cm-md-table-grid td {
            -webkit-user-select: none;
            user-select: none;
        }
        .cm-md-table-cell {
            -webkit-user-select: text;
            user-select: text;
        }
        .cm-md-table-cell {
            min-height: calc(\(MarkdownHTML.textScaled(MarkdownHTML.bodyFontSize)) * \(MarkdownHTML.bodyLineHeight));
            padding: 8px 12px;
            outline: none;
            white-space: pre-wrap;
            /* Not anywhere / word-break: break-word (CodeMirror's wrapping
               base style, inherited) — both let auto table layout shrink
               short columns to one letter per line. */
            overflow-wrap: break-word;
            word-break: normal;
            cursor: text;
        }
        /* Inline code in a cell keeps its natural width up to 200px, so auto
           table layout reserves room for short code such as `mapped_status`.
           Longer code (file paths) is capped at 200px and wraps inside it, so
           one long path cannot claim its column's width and squeeze the
           others. Read mode still keeps all code in a cell on one line. */
        .cm-md-table-cell .cm-md-inline-code {
            display: inline-block;
            width: max-content;
            max-width: 200px;
            white-space: normal;
            overflow-wrap: anywhere;
        }
        .cm-md-table-grid th .cm-md-table-cell[data-placeholder]:empty::before {
            content: attr(data-placeholder);
            color: var(--secondary);
            font-weight: 400;
            opacity: 0.72;
            pointer-events: none;
        }
        /* Match the document's quiet, text-first editing surface. The caret
           identifies the insertion point; a tint marks the active cell. */
        /* Tint the <td>, not the editable box: a short cell's box is only as
           tall as its text, and growing it to the row makes WebKit paint
           native selection across the empty space. */
        .cm-md-table-grid :is(th, td):has(> .cm-md-table-cell:focus) {
            background: color-mix(in srgb, var(--accent) 8%, transparent);
        }
        .cm-md-table-grid :is(th, td):has(> .cm-md-table-cell.is-table-part-selected) {
            background: color-mix(in srgb, var(--accent) 16%, transparent);
        }
        /* Hover controls that insert a row or column at the nearest boundary. */
        .cm-md-table-add {
            position: absolute;
            z-index: 2;
            width: 16px;
            height: 16px;
            padding: 0;
            border: 1px solid var(--grid);
            border-radius: 50%;
            background: Canvas;
            color: var(--secondary);
            box-shadow: 0 1px 2px rgba(0, 0, 0, 0.12);
            transform: translate(-50%, -50%);
            cursor: pointer;
        }
        .cm-md-table-add svg,
        .cm-md-table-grip svg {
            position: absolute;
            inset: 0;
            width: 100%;
            height: 100%;
            pointer-events: none;
        }
        .cm-md-table-add:hover {
            border-color: var(--accent);
            color: var(--accent);
        }
        .cm-md-table-add-line {
            position: absolute;
            z-index: 1;
            background: var(--accent);
            pointer-events: none;
        }
        .cm-md-table-add-line-row { height: 2px; transform: translateY(-50%); }
        .cm-md-table-add-line-column { width: 2px; transform: translateX(-50%); }
        .cm-md-table-add[hidden],
        .cm-md-table-add-line[hidden] { display: none; }
        /* Pill grips on the left/top edge that select the hovered row/column. */
        .cm-md-table-grip {
            position: absolute;
            z-index: 2;
            padding: 0;
            border: 1px solid var(--grid);
            border-radius: 999px;
            background: Canvas;
            color: var(--secondary);
            box-shadow: 0 1px 2px rgba(0, 0, 0, 0.12);
            transform: translate(-50%, -50%);
            cursor: pointer;
        }
        .cm-md-table-grip-row { width: 12px; height: 22px; }
        .cm-md-table-grip-column { width: 22px; height: 12px; }
        .cm-md-table-grip:hover,
        .cm-md-table-grip.is-selected {
            border-color: var(--accent);
            color: var(--accent);
        }
        .cm-md-table-grip[hidden] { display: none; }
        /* Page scrolling lets WebKit own the native toolbar backdrop.
           The macOS 15 editor keeps its internal scroller. */
        html[data-page-scrolling="true"],
        html[data-page-scrolling="true"] body {
            height: auto;
            overflow: visible;
        }
        html[data-page-scrolling="true"] {
            overflow-x: hidden;
            overflow-y: auto;
            scrollbar-width: thin;
        }
        html[data-page-scrolling="true"] #editor,
        html[data-page-scrolling="true"] .cm-editor { height: auto; }
        html[data-page-scrolling="true"] #editor .cm-scroller { overflow: visible; }
        .hl-keyword { color: var(--hl-keyword); }
        .hl-string { color: var(--hl-string); }
        .hl-comment { color: var(--hl-comment); }
        .hl-number { color: var(--hl-number); }
        .hl-type { color: var(--hl-type); }
        .hl-function { color: var(--hl-function); }
        .hl-property { color: var(--hl-variable); }
        .hl-attribute { color: var(--hl-attribute); }
        .hl-builtin { color: var(--hl-builtin); }
        .hl-declaration { color: var(--hl-declaration); }
        .hl-meta { color: var(--hl-preprocessor); }
        .hl-plain { color: var(--hl-plain); }
        </style>
        <style>\(configuration.extensionCSS)</style>
        <style id="\(MarkdownHTML.themeStyleElementID)">\(configuration.themeOverrideCSS)</style>
        <style id="\(MarkdownHTML.readerLayoutStyleElementID)">\(configuration.readerStyleCSS)</style>
        </head>
        <body>
        <div id="editor"></div>
        \(includesMermaid ? """
        <script>
        // Mermaid is fetched after first paint, so the text shows before the
        // bundle parses. A diagram rendered sooner waits on __mdLoadMermaid,
        // which resolves to null if the bundle fails to load.
        (function () {
            let load = null;
            window.__mdLoadMermaid = function () {
                if (!load) {
                    load = new Promise(function (resolve) {
                        const script = document.createElement("script");
                        script.onload = function () {
                            if (window.mermaid) {
                                window.mermaid.initialize({
                                    startOnLoad: false,
                                    securityLevel: "strict",
                                    // A syntax error throws instead of drawing
                                    // Mermaid's error graphic into the page body.
                                    suppressErrorRendering: true,
                                    // Same font as Read Mode, so diagrams match.
                                    fontFamily: '-apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif',
                                    theme: window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "default"
                                });
                            }
                            resolve(window.mermaid || null);
                        };
                        script.onerror = function () { resolve(null); };
                        script.src = "\(MarkdownAssetScheme.vendorURL("mermaid.min.js"))";
                        document.head.appendChild(script);
                    });
                }
                return load;
            };
            requestAnimationFrame(function () { setTimeout(window.__mdLoadMermaid, 0); });
        })();
        </script>
        """ : "")
        \(configuration.extensionBodyHTML)
        <script>\(editorJavaScript)</script>
        <script>
        (function () {
            const post = function (m) {
                try { window.webkit.messageHandlers.\(configuration.bridgeName).postMessage(m); } catch (e) {}
            };
            window.__mdRequestImageRename = function (src) {
                post({ kind: "imageClick", src: src });
            };
            window.onerror = function (message) { post("error: " + message); };
            let editor = null;
            let slashTemplates = [];
            let workspaceCandidates = null;
            let metadataLinks = false;
            let hostState = {};
            let moveBlocks = false;
            let carryOver = false;
            window.__mdLoadEditor = function (markdown, baseHref, codeLanguage) {
                const isCode = typeof codeLanguage === "string";
                document.documentElement.toggleAttribute("data-code-mode", isCode);
                let base = document.querySelector("head > base");
                if (baseHref) {
                    if (!base) {
                        base = document.createElement("base");
                        document.head.prepend(base);
                    }
                    base.setAttribute("href", baseHref);
                } else if (base) {
                    base.remove();
                }
                if (editor) editor.destroy();
                editor = window.MDEditor.create(
                    document.getElementById("editor"),
                    markdown,
                    {
                        pageScrolling: \(usesPageScrolling),
                        codeLanguage: isCode ? codeLanguage : undefined,
                        extensionState: \(extensionStateLiteral(configuration.extensionState)),
                        extensionOptions: \(jsonObjectLiteral(configuration.extensionOptions)),
                        onDirty: function () { post("dirty"); },
                        onCopyCode: function (text) { post({ kind: "copyCode", value: text }); },
                        onFormattingChange: function (state) {
                            post({ kind: "formattingState", heading: state.heading, commands: state.commands, line: state.line });
                        },
                        onSearchChange: function (result) {
                            post({ kind: "findResult", index: result.index, total: result.total, capped: result.capped, error: result.error });
                        },
                        onPasteImage: function (from, to) {
                            post({ kind: "pasteImage", from: from, to: to });
                        },
                        onPickImage: function (from, to) {
                            post({ kind: "pickImage", from: from, to: to });
                        },
                        onPickLink: function (from, to) {
                            post({ kind: "pickLink", from: from, to: to });
                        },
                        onPickMoveTarget: function (move) {
                            post({ kind: "pickMoveTarget", id: move.id, blockKind: move.kind, text: move.text,
                                   firstLine: move.firstLine, lastLine: move.lastLine });
                        },
                        onInsertCarryOver: function (at) {
                            post({ kind: "insertCarryOver", at: at });
                        },
                        onMoveStale: function (id) {
                            post({ kind: "moveStale", id: id });
                        },
                        onOpenLink: function (link) {
                            post({ kind: "openLink", token: link.token, destination: link.destination });
                        },
                        onRunQueries: function (queries) {
                            post({ kind: "runQueries", queries: queries });
                        },
                        onOpenQueryResult: function (row) {
                            post({ kind: "openQueryResult", path: row.path, line: row.line });
                        },
                        onQueryTaskCheckbox: function (row) {
                            post({ kind: "queryTaskCheckbox", path: row.path, line: row.line, checked: row.checked });
                        },
                        // Preview block margins (MarkdownHTML design tokens):
                        // the bundle sizes blank-separator lines from these.
                        spacing: {
                            line: \(MarkdownHTML.sourceLineHeight),
                            blankGap: \(MarkdownHTML.blankLineGap),
                            paragraph: \(MarkdownHTML.paragraphSpacing),
                            quote: \(MarkdownHTML.quoteSpacing),
                            alert: \(MarkdownHTML.largeBlockSpacing),
                            table: \(MarkdownHTML.largeBlockSpacing),
                            hr: \(MarkdownHTML.hrSpacing),
                            // Widget blocks' own margin is 1em.
                            widget: \(MarkdownHTML.bodyFontSize)
                        }
                    }
                );
                editor.setSlashTemplates(slashTemplates);
                if (workspaceCandidates) editor.setWorkspaceCandidates(workspaceCandidates);
                editor.setMetadataLinks(metadataLinks);
                editor.setHostState(hostState);
                editor.setMoveBlocks(moveBlocks);
                editor.setCarryOver(carryOver);
                window.__mdEditor = {
                    find: function (query, backwards, options) {
                        return editor.find(query, backwards, options);
                    },
                    replaceCurrent: function (replacement, query, options) {
                        return editor.replaceCurrent(replacement, query, options);
                    },
                    replaceAll: function (replacement, query, options) {
                        return editor.replaceAll(replacement, query, options);
                    },
                    getMarkdown: function () { return editor.getMarkdown(); },
                    getHeadingLevel: function () { return editor.getHeadingLevel(); },
                    getListStyle: function () { return editor.getListStyle(); },
                    getBlockStyle: function () { return editor.getBlockStyle(); },
                    setBlockStyle: function (style, language) { return editor.setBlockStyle(style, language); },
                    setListStyle: function (style) { return editor.setListStyle(style); },
                    getLinkSelection: function (expandLink) { return editor.getLinkSelection(expandLink); },
                    openLinkAtCaret: function () { return editor.openLinkAtCaret(); },
                    select: function (anchor, head) { editor.select(anchor, head); },
                    insertLinkFromPopover: function (text, url, from, to) {
                        return editor.insertLinkFromPopover(text, url, from, to);
                    },
                    // Kept in the page too, so the next document loaded into
                    // this page still gets the templates.
                    setSlashTemplates: function (templates) {
                        slashTemplates = templates;
                        editor.setSlashTemplates(templates);
                    },
                    // Kept like the templates; a stale snapshot is refused
                    // and not kept.
                    setWorkspaceCandidates: function (snapshot) {
                        if (editor.setWorkspaceCandidates(snapshot)) workspaceCandidates = snapshot;
                    },
                    // Kept like the templates.
                    setMetadataLinks: function (enabled) {
                        metadataLinks = enabled === true;
                        editor.setMetadataLinks(metadataLinks);
                    },
                    // Per-window module state, `{ moduleID: Bool }`. Kept
                    // like the templates.
                    setHostState: function (state) {
                        hostState = state || {};
                        editor.setHostState(hostState);
                    },
                    // Kept like the templates.
                    setMoveBlocks: function (enabled) {
                        moveBlocks = enabled === true;
                        editor.setMoveBlocks(moveBlocks);
                    },
                    // Kept like the templates.
                    setCarryOver: function (enabled) {
                        carryOver = enabled === true;
                        editor.setCarryOver(carryOver);
                    },
                    completeMove: function (id) { return editor.completeMove(id); },
                    applyMove: function (id, expected, next) { return editor.applyMove(id, expected, next); },
                    removalPreview: function (id) { return editor.removalPreview(id); },
                    replaceIfUnchanged: function (expected, next) { return editor.replaceIfUnchanged(expected, next); },
                    undoMove: function (id) { return editor.undoMove(id); },
                    forgetMove: function (id) { return editor.forgetMove(id); },
                    dragFileCaret: function (x, y) { return editor.dragFileCaret(x, y); },
                    endFileDrag: function (dropped) { editor.endFileDrag(dropped); },
                    fileDropPosition: function (x, y) { return editor.fileDropPosition(x, y); },
                    setTaskChecked: function (line, checked, text) {
                        return editor.setTaskChecked(line, checked, text);
                    },
                    // Not kept: a fresh page sends its queries again.
                    setQueryResults: function (results) {
                        editor.setQueryResults(results);
                    },
                    isSyntaxReady: function () { return editor.isSyntaxReady(); },
                    replaceMarkdown: function (markdown) { return editor.replaceMarkdown(markdown); },
                    getScrollAnchor: function () { return editor.getScrollAnchor(); },
                    focus: function () { editor.focus(); },
                    setScrollPosition: function (progress, sourcePosition, sourceGap) {
                        return editor.setScrollPosition(progress, sourcePosition, sourceGap);
                    },
                    insertTextAt: function (text, from, to) {
                        return editor.insertTextAt(text, from, to);
                    },
                    setExtensionState: function (state) { editor.setExtensionState(state); },
                    exec: function (name) { editor.exec(name); }
                };
                requestAnimationFrame(function () { post("ready"); });
            };
            document.addEventListener("keydown", function (e) {
                if (e.key === "Escape" && !e.defaultPrevented) post("cancel");
            });
            window.__mdLoadEditor(\(jsStringLiteral(markdown)), \(jsStringLiteral(assetBaseURL.map { MarkdownAssetResolution.baseHref(forFolder: $0) } ?? "")), \(configuration.codeLanguage.map(jsStringLiteral) ?? "undefined"));
        })();
        </script>
        </body>
        </html>
        """
    }

    /// JSON object literal for the editor module state, escaped like
    /// `jsStringLiteral` so it is safe inside an inline <script>.
    static func extensionStateLiteral(_ state: [String: Bool]) -> String {
        jsonObjectLiteral(state)
    }

    static func jsonObjectLiteral(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
            ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "<", with: "\\u003c")
    }

    /// The argument to the page's `setWorkspaceCandidates`.
    static func workspaceCandidatesLiteral(_ snapshot: WorkspaceMetadataSnapshot) -> String {
        func entries(_ kind: WorkspaceMetadataKind) -> [[String: Any]] {
            snapshot.candidates(kind).map { ["name": $0.name, "count": $0.count] }
        }
        return jsonObjectLiteral([
            "version": snapshot.version,
            "indexing": !snapshot.isComplete,
            "truncated": snapshot.isTruncated,
            "tags": entries(.tag),
            "contexts": entries(.context),
            "projects": entries(.project),
        ])
    }

    static func jsonArrayLiteral(_ array: [Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: array, options: [.sortedKeys]))
            ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "<", with: "\\u003c")
    }

    /// JSON string literal safe for embedding in an inline <script>:
    /// `<` is escaped so `</script>` inside the document can't close the tag.
    static func jsStringLiteral(_ string: String) -> String {
        let data = (try? JSONEncoder().encode([string])) ?? Data("[\"\"]".utf8)
        let json = String(decoding: data, as: UTF8.self)
        return String(json.dropFirst().dropLast())
            .replacingOccurrences(of: "<", with: "\\u003c")
    }


    private static func htmlAttributeLiteral(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
