//
//  MarkdownHTML.swift
//  daisy
//

import CoreGraphics
import Foundation
import Markdown

// Pure string transforms — no UI state — so the whole namespace runs off
// the main actor. This lets MarkdownWebView.display dispatch the render
// to a concurrent task instead of stalling the main thread on large docs.
nonisolated enum MarkdownHTML {
    /// How heavy Highlight, KaTeX, and Mermaid bundles are delivered.
    /// - inline: bundles are embedded as `<script>…</script>` blocks in the
    ///   HTML. Self-contained, used by Quick Look (which delivers HTML as a
    ///   single QLPreviewReply payload). Active heavy scripts sit at body-end
    ///   behind an early populate call so document
    ///   text paints before the bundles parse.
    /// - lazy: only small init stubs are inline; the heavy vendor JS is
    ///   fetched via `md-asset:///__vendor/<file>` after first paint, so the
    ///   document text is visible while the bundles are still parsing.
    enum VendorLoading {
        case inline
        case lazy
    }


    /// Layout of the rendered article column.
    /// - centered: capped at `contentColumnWidth` and centered by CSS auto
    ///   margins, so wide windows read like a paged document. Quick Look,
    ///   whose full-bleed panel minus the body gutters is exactly one
    ///   column.
    /// - narrow: like `centered`, but capped at the shorter
    ///   `narrowColumnWidth`.
    /// - full: span the whole window.
    enum ContentWidth {
        case centered
        case narrow
        case full
    }

    /// Native appearance supplied by hosts whose WebKit media-query result
    /// can disagree with the surface they render into (notably Quick Look).
    enum ColorScheme: String {
        case light
        case dark
    }

    /// id of the `<style>` element carrying user theme overrides. Emitted at
    /// render time and rewritten in place by the host when the user edits a
    /// color, so a live page restyles without a reload.
    static let themeStyleElementID = "mdp-theme-overrides"
    /// Reader layout lives in its own element, rewritten in place when the
    /// Customize Theme sliders move — the same trick the theme colors use, so
    /// a drag restyles the loaded page instead of re-rendering it.
    static let readerLayoutStyleElementID = "mdp-reader-layout"

    /// User color overrides injected after the stylesheet. Values are
    /// sanitized hex colors — anything else is dropped, never emitted —
    /// so stored strings can't break out of the style element.
    /// One rule per heading level: the theme's `--heading` for every level,
    /// else that level's `--heading-N`, else the text color.
    static func headingColorRules(selector: (Int) -> String) -> String {
        (1...6).map { "\(selector($0)) { color: var(--heading, var(--heading-\($0), inherit)); }" }
            .joined(separator: "\n")
    }

    struct ThemeOverrides: Equatable, Sendable {
        var lightCodeBackground: String?
        var darkCodeBackground: String?
        /// Page (window background) overrides. Painted by the page itself —
        /// not only the native view behind it — so WebKit's scroll-edge
        /// pocket under a transparent titlebar frosts with the theme color.
        var lightPageBackground: String?
        var darkPageBackground: String?
        /// Body text (`--text`) overrides.
        var lightText: String?
        var darkText: String?
        /// Link (`--link`) overrides — the theme's primary accent.
        var lightLink: String?
        var darkLink: String?
        /// Heading (`--heading`) overrides; unset, headings use the text color.
        var lightHeading: String?
        var darkHeading: String?
        /// Per-level heading colors (`--heading-1`…`--heading-6`), by level;
        /// `lightHeading` / `darkHeading`, when set, win over them.
        var lightHeadingLevels: [Int: String] = [:]
        var darkHeadingLevels: [Int: String] = [:]
        /// Table colors by custom property (`--table-border`, …).
        var lightTableColors: [String: String] = [:]
        var darkTableColors: [String: String] = [:]
        /// How tables are drawn; nil or `lines` is the plain look.
        var tableStyle: TableStyle?
        /// Other theme colors by custom property (`--table-header-text`,
        /// `--bold`, `--widget-accent`, …).
        var lightColors: [String: String] = [:]
        var darkColors: [String: String] = [:]
        /// Theme fonts (`--font-body`, `--font-heading`, `--font-code`),
        /// sanitized CSS font lists.
        var bodyFont: String?
        var headingFont: String?
        var codeFont: String?

        /// "#RRGGBB" (or #RRGGBBAA), or nil for anything else.
        static func sanitizedHexColor(_ value: String?) -> String? {
            guard let value,
                  value.range(
                    of: "^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$",
                    options: .regularExpression
                  ) != nil else { return nil }
            return value
        }

        /// `--table-header-text` for a header background: `initial` (the body
        /// text) when `text` reads at 4.5:1 or better, else the more readable
        /// of dark and white. A translucent background keeps the body text.
        static func headerText(on background: String, text: String) -> String {
            guard background.count == 7,
                  let back = Theme.luminance(ofHex: background) else { return "initial" }
            func contrast(_ color: String) -> Double {
                let fore = Theme.luminance(ofHex: color) ?? 0
                return (max(back, fore) + 0.05) / (min(back, fore) + 0.05)
            }
            if contrast(text) >= 4.5 { return "initial" }
            return contrast("#ffffff") >= contrast("#1d1d1f") ? "#ffffff" : "#1d1d1f"
        }

        /// Override rules mirroring the stylesheet's three palette buckets:
        /// bare `:root` (light), the host color-scheme attribute (Quick
        /// Look), and the media query (app windows following the system).
        var css: String {
            var rules: [String] = []
            // A theme's code background is also its stat tile fill
            // (`--widget-card`).
            for property in ["--code-bg", "--widget-card"] {
                if let light = Self.sanitizedHexColor(lightCodeBackground) {
                    rules.append(":root { \(property): \(light); }")
                }
                if let dark = Self.sanitizedHexColor(darkCodeBackground) {
                    rules.append(":root[data-mdp-color-scheme=\"dark\"] { \(property): \(dark); }")
                    rules.append("""
                    @media (prefers-color-scheme: dark) {
                        :root:not([data-mdp-color-scheme="light"]) { \(property): \(dark); }
                    }
                    """)
                }
            }
            if let light = Self.sanitizedHexColor(lightText) {
                rules.append(":root { --text: \(light); }")
            }
            if let dark = Self.sanitizedHexColor(darkText) {
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { --text: \(dark); }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    :root:not([data-mdp-color-scheme="light"]) { --text: \(dark); }
                }
                """)
            }
            if let light = Self.sanitizedHexColor(lightLink) {
                rules.append(":root { --link: \(light); }")
            }
            if let dark = Self.sanitizedHexColor(darkLink) {
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { --link: \(dark); }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    :root:not([data-mdp-color-scheme="light"]) { --link: \(dark); }
                }
                """)
            }
            if let light = Self.sanitizedHexColor(lightHeading) {
                rules.append(":root { --heading: \(light); }")
            }
            if let dark = Self.sanitizedHexColor(darkHeading) {
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { --heading: \(dark); }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    :root:not([data-mdp-color-scheme="light"]) { --heading: \(dark); }
                }
                """)
            }
            for level in lightHeadingLevels.keys.sorted() {
                guard (1...6).contains(level),
                      let light = Self.sanitizedHexColor(lightHeadingLevels[level]) else { continue }
                rules.append(":root { --heading-\(level): \(light); }")
            }
            for level in darkHeadingLevels.keys.sorted() {
                guard (1...6).contains(level),
                      let dark = Self.sanitizedHexColor(darkHeadingLevels[level]) else { continue }
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { --heading-\(level): \(dark); }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    :root:not([data-mdp-color-scheme="light"]) { --heading-\(level): \(dark); }
                }
                """)
            }
            for property in ["--table-header-bg", "--table-border", "--table-stripe"] {
                rules += Self.propertyRules(property, light: lightTableColors[property],
                                            dark: darkTableColors[property])
            }
            // The light header background also shows in dark mode when dark
            // has none of its own, so each scheme's text is picked for the
            // background it actually shows. A theme's own header text wins,
            // and like the background, its light value also covers dark.
            let lightHeaderText = Self.sanitizedHexColor(lightColors["--table-header-text"])
            let darkHeaderText = Self.sanitizedHexColor(darkColors["--table-header-text"])
            let lightHeader = Self.sanitizedHexColor(lightTableColors["--table-header-bg"])
            let darkHeader = Self.sanitizedHexColor(darkTableColors["--table-header-bg"])
            if lightHeaderText == nil, let header = lightHeader {
                let text = Self.sanitizedHexColor(lightText) ?? "#1d1d1f"
                rules.append(":root { --table-header-text: \(Self.headerText(on: header, text: text)); }")
            }
            if darkHeaderText ?? lightHeaderText == nil, let header = darkHeader ?? lightHeader {
                let text = Self.sanitizedHexColor(darkText) ?? "#f5f5f7"
                let value = Self.headerText(on: header, text: text)
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { --table-header-text: \(value); }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    :root:not([data-mdp-color-scheme="light"]) { --table-header-text: \(value); }
                }
                """)
            }
            for property in Set(lightColors.keys).union(darkColors.keys).sorted()
            where Self.isColorProperty(property) {
                rules += Self.propertyRules(property, light: lightColors[property], dark: darkColors[property])
            }
            if let tableStyle, tableStyle != .lines {
                rules.append(MarkdownHTML.tableStyleRules(tableStyle))
            }
            if let light = Self.sanitizedHexColor(lightPageBackground) {
                rules.append("html { background: \(light); }")
            }
            if let dark = Self.sanitizedHexColor(darkPageBackground) {
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { background: \(dark); }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    html:not([data-mdp-color-scheme="light"]) { background: \(dark); }
                }
                """)
            }
            // Scoped to screen so the print stylesheet's forced-light
            // palette is never overridden — dark theme text on white paper
            // printed nearly invisible otherwise. Fonts aren't colors: they
            // stay outside, so a theme's fonts print like the built-in ones.
            var css = rules.isEmpty ? "" : "@media screen {\n" + rules.joined(separator: "\n") + "\n}"
            if !fontCSS.isEmpty { css += (css.isEmpty ? "" : "\n") + fontCSS }
            return css
        }

        /// `:root { --font-body: …; }` for the fonts set, or "".
        var fontCSS: String {
            let fonts = [("--font-body", bodyFont), ("--font-heading", headingFont), ("--font-code", codeFont)]
                .compactMap { property, value in
                    value.flatMap(Theme.sanitizedFontFamily).map { "\(property): \($0);" }
                }
            return fonts.isEmpty ? "" : ":root { " + fonts.joined(separator: " ") + " }"
        }

        /// One custom property's rules in the three palette buckets; a value
        /// that isn't a hex color is dropped.
        private static func propertyRules(_ property: String, light: String?, dark: String?) -> [String] {
            var rules: [String] = []
            if let light = sanitizedHexColor(light) {
                rules.append(":root { \(property): \(light); }")
            }
            if let dark = sanitizedHexColor(dark) {
                rules.append(":root[data-mdp-color-scheme=\"dark\"] { \(property): \(dark); }")
                rules.append("""
                @media (prefers-color-scheme: dark) {
                    :root:not([data-mdp-color-scheme="light"]) { \(property): \(dark); }
                }
                """)
            }
            return rules
        }

        /// Only `--name` properties of letters, digits and hyphens are
        /// emitted, so a key can't break out of its rule.
        static func isColorProperty(_ property: String) -> Bool {
            property.range(of: "^--[a-z0-9-]+$", options: .regularExpression) != nil
        }
    }

    /// Width the Quick Look panel requests for its preview window.
    static let preferredPageWidth: CGFloat = 900
    /// The centered article measure: `preferredPageWidth` minus the 40px
    /// body gutter on either side, so the app's centered column and the
    /// Quick Look panel wrap lines identically.
    static let contentColumnWidth = Int(preferredPageWidth) - 80
    /// The Narrow content width's measure: a shorter centered column for
    /// readers who prefer fewer words per line.
    static let narrowColumnWidth = 680

    // Shared reading/editing design tokens. The two surfaces intentionally
    // keep different renderers, but their page geometry and base typography
    // must come from one source of truth.
    static let bodyFontFamily = "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", system-ui, sans-serif"
    static let codeFontFamily = "ui-monospace, \"SF Mono\", Menlo, monospace"
    /// Body text sits above the system Body text style (13pt on macOS) at
    /// the common 16px reading size; the heading scale in the stylesheet steps
    /// through the system title styles (Large Title 26, Title 1 22, Title 2
    /// 17, Title 3 15, Headline 13, Subheadline 11) as em ratios of the body
    /// size, so it scales with this value.
    static let bodyFontSize: CGFloat = 16
    static let bodyLineHeight: CGFloat = 1.5
    static let pagePaddingTop: CGFloat = 32
    /// App-only breathing room for floating controls, shared by read/edit
    /// pages. It scrolls with the document, leaving the scroll track full-height.
    static var appPageTopClearance: CGFloat {
        // 8pt above the 28pt pills, then 2pt before the document. The
        // normal page padding already supplies part of that total.
        if #available(macOS 26.0, *) { return 8 + 28 + 2 - pagePaddingTop }
        return 0
    }
    static let pagePaddingHorizontal: CGFloat = 40
    static let pagePaddingBottom: CGFloat = 48
    static let sourceLineHeight = bodyFontSize * bodyLineHeight

    /// Exported PDFs opt out of the paper-specific restyling below so the
    /// print pipeline paginates the same read-only page shown on screen.
    static let previewPrintClass = "daisy-print-fidelity"

    /// The only export-specific print adjustments are mechanical: move the
    /// read-only page padding into a real page margin so every PDF page gets
    /// the same gutters, retain the same content measure, and paint the
    /// otherwise-transparent WebKit page with the active Canvas color. The
    /// print operation then fits that complete column to the selected paper
    /// instead of reflowing it at the narrower print viewport.
    static let previewPrintOverrideCSS = """
    @media print {
        @page {
            margin: \(Int(pagePaddingTop))px \(Int(pagePaddingHorizontal))px \(Int(pagePaddingBottom))px;
        }
        html.\(previewPrintClass),
        html.\(previewPrintClass) body {
            background: Canvas;
        }
        html.\(previewPrintClass) body {
            box-sizing: border-box;
            width: \(contentColumnWidth)px;
            padding: 0;
        }
        /* The figure clips an absolutely-positioned stage, so a page break
           through it discards everything past the break. */
        html.\(previewPrintClass) .mermaid-figure {
            break-inside: avoid;
        }
    }
    """

    /// Body size, in points, used by the print stylesheet when the app hasn't
    /// injected an explicit choice. CSS `pt` reaches paper 1:1, so this is the
    /// literal printed size. The on-screen 14px body would print at 10.5pt,
    /// small for paper, so the print default stays at 12pt.
    static let defaultPrintPointSize = 12

    /// Printed page box. WKWebView ignores `NSPrintInfo`'s margins and falls
    /// back to its own 1in default, so these are the only knob. The top is
    /// deliberately smaller than the sides: the first line of every page adds
    /// roughly 20pt of its own leading above the glyphs, so equal margins make
    /// the top read as a much deeper gap than the sides.
    static let printPageMarginTop = "0.5in"
    static let printPageMarginSide = "0.75in"
    static let printPageMarginBottom = "0.6in"

    // Block margin-top tokens. The editor bundle receives these through
    // MDEditor.create's `spacing` option so both surfaces space blocks
    // identically — change them here, never in the editor bundle source (`scripts/editor-bundle/src`).
    static let paragraphSpacing = bodyFontSize * 0.8
    /// Height of the final blank line in a run of authored blanks. A single
    /// blank between paragraphs then reads as blankLineGap + paragraphSpacing
    /// (≈16px), matching the paragraph rhythm of other Markdown renderers,
    /// while every additional authored blank still grows the gap by a full
    /// source line.
    static let blankLineGap: CGFloat = 4
    static let quoteSpacing = bodyFontSize * 1.2
    static let largeBlockSpacing = bodyFontSize * 1.6  // alerts, tables, mermaid
    /// hr margin-top only. The rule carries no margin-bottom: the following
    /// block's own margin-top provides the space below, so the gaps above and
    /// below a rule both equal the paragraph gap (blankLineGap + this).
    static let hrSpacing = bodyFontSize * 0.8
    static let listItemSpacing = bodyFontSize * 0.2

    struct RenderedHTML: Sendable {
        let html: String
        let articleHTML: String
        /// The Markdown the article was rendered from; the page keeps it for
        /// copy-as-source and body swaps pass it along with the article.
        let markdown: String
        /// Script capabilities and active extension ids loaded by this page.
        /// A host may body-swap only when next document's set is a subset.
        /// Extension CSS is separate: warmup includes every enabled CSS asset.
        let scriptAssetIDs: Set<String>

        /// Convenience checks retained for renderer-output tests. Hosts make
        /// fast-path decisions from `scriptAssetIDs` directly.
        var containsMath: Bool { scriptAssetIDs.contains("math") }
        var containsMermaid: Bool { scriptAssetIDs.contains("mermaid") }
        var containsCode: Bool { scriptAssetIDs.contains("code") }
        var activeExtensionIDs: Set<String> {
            scriptAssetIDs.intersection(Set(renderExtensions.map(\.id)))
        }
    }

    static func makeHTML(from markdown: String,
                         allowsScroll: Bool = false,
                         assetBaseHref: String? = nil,
                         vendorLoading: VendorLoading = .inline,
                         colorScheme: ColorScheme? = nil,
                         documentFont: DocumentFontSetting = .current,
                         readerLayout: ReaderLayoutSetting = .current,
                         strictLineBreaks: Bool = StrictLineBreaksSetting.current,
                         textAlignment: TextAlignmentSetting = .current,
                         documentID: String = "page",
                         renderExtensionConfiguration: RenderExtensionConfiguration = .allEnabled,
                         slideThemes: [String: Theme] = BuiltInThemes.catalog) -> String {
        render(markdown: markdown,
               allowsScroll: allowsScroll,
               assetBaseHref: assetBaseHref,
               vendorLoading: vendorLoading,
               colorScheme: colorScheme,
               documentFont: documentFont,
               readerLayout: readerLayout,
               strictLineBreaks: strictLineBreaks,
               textAlignment: textAlignment,
               documentID: documentID,
               renderExtensionConfiguration: renderExtensionConfiguration,
               slideThemes: slideThemes).html
    }

    /// Class of the placeholder an empty document shows instead of a blank page.
    static let emptyDocumentHintClass = "mdp-empty-hint"

    static func render(markdown: String,
                       allowsScroll: Bool = false,
                       assetBaseHref: String? = nil,
                       vendorLoading: VendorLoading = .inline,
                       contentWidth: ContentWidth = .centered,
                       colorScheme: ColorScheme? = nil,
                       themeOverrides: ThemeOverrides? = nil,
                       documentFont: DocumentFontSetting = .current,
                       readerLayout: ReaderLayoutSetting = .current,
                       strictLineBreaks: Bool = StrictLineBreaksSetting.current,
                       textAlignment: TextAlignmentSetting = .current,
                       warmup: Bool = false,
                       pageTopClearance: CGFloat = 0,
                       textScale: CGFloat = 1,
                       highlightsCode: Bool = true,
                       documentID: String = "page",
                       renderExtensionConfiguration: RenderExtensionConfiguration = .allEnabled,
                       emptyDocumentHint: String? = nil,
                       forcesSlides: Bool = false,
                       slideThemes: [String: Theme] = BuiltInThemes.catalog) -> RenderedHTML {
        let frontmatter = MarkdownFrontmatter.split(markdown)
        let body = frontmatter.body
        // A deck is asked for in frontmatter (`slides: true`), or by the host
        // presenting any document.
        let rendersSlides = forcesSlides
            || SlideDeck.isDeck(frontmatter: frontmatter.raw, format: frontmatter.format)
        var slideSettings = SlideDeckSettings()
        var slideTheme: Theme?
        if rendersSlides {
            slideSettings = SlideDeckSettings(frontmatter: frontmatter.raw, format: frontmatter.format)
            let theme = Theme.forDeck(slideSettings, in: slideThemes)
            // The deck's own header and footer win over its theme's.
            slideSettings.header = slideSettings.header ?? theme.header
            slideSettings.footer = slideSettings.footer ?? theme.footer
            slideTheme = theme
        }
        let sourceLineOffset: Int
        if frontmatter.raw != nil,
           let bodyRange = markdown.range(of: body, options: .backwards) {
            sourceLineOffset = markdown[..<bodyRange.lowerBound].count(where: \.isNewline)
        } else {
            sourceLineOffset = 0
        }
        // These transforms run before `applyRenderExtensions`; consult its
        // same snapshot so disabled extensions preserve authored Markdown.
        let rendersHighlights = renderExtensionConfiguration.isEnabled("highlight")
        let rendersCallouts = renderExtensionConfiguration.isEnabled("callout")
        let rendersMath = renderExtensionConfiguration.isEnabled("katex")
        // Comments become inline HTML before anything parses the text, and
        // keep every line break, so the source lines below still line up.
        let commentedBody = renderExtensionConfiguration.isEnabled("comments")
            ? MarkdownComments.rendering(body)
            : body
        let footnotes = extractFootnotes(from: commentedBody)
        let math = rendersMath
            ? extractMath(from: footnotes.markdown)
            : MathExtraction(
                processedMarkdown: footnotes.markdown,
                blocks: [],
                blockLineCounts: [],
                inlines: []
            )
        let formatted = EscapingHTMLFormatter.format(
            math.processedMarkdown,
            sourceLineOffset: sourceLineOffset,
            sourceMarkdown: body,
            highlightsCode: highlightsCode && rendersHighlights,
            rendersHighlights: rendersHighlights,
            rendersCallouts: rendersCallouts,
            // Every document draws widgets; no opt-in.
            rendersWidgets: true,
            rendersSlides: rendersSlides,
            slideSettings: slideSettings,
            strictLineBreaks: strictLineBreaks
        )
        let mathHTML = rendersMath ? renderMathBlocks(in: formatted, with: math) : formatted
        // A deck lists each footnote on the slides that reference it rather
        // than once at the end of the document.
        let footnotePlacedHTML: String
        let footnoteDefinitionsHTML: String
        if rendersSlides {
            footnotePlacedHTML = placeSlideFootnotes(
                in: mathHTML,
                footnotes: footnotes,
                items: renderSlideFootnoteItems(
                    footnotes,
                    sourceLineOffset: sourceLineOffset,
                    strictLineBreaks: strictLineBreaks,
                    rendersMath: rendersMath,
                    highlightsCode: highlightsCode && rendersHighlights,
                    rendersHighlights: rendersHighlights,
                    rendersCallouts: rendersCallouts
                )
            )
            footnoteDefinitionsHTML = ""
        } else {
            footnotePlacedHTML = mathHTML
            footnoteDefinitionsHTML = renderFootnoteDefinitions(
                footnotes,
                sourceLineOffset: sourceLineOffset,
                strictLineBreaks: strictLineBreaks,
                rendersMath: rendersMath,
                highlightsCode: highlightsCode && rendersHighlights,
                rendersHighlights: rendersHighlights,
                rendersCallouts: rendersCallouts
            ).html
        }
        let footnoteReferenceHTML = renderFootnoteReferences(in: footnotePlacedHTML, with: footnotes)
        let headingsHTML = injectHeadingIDs(in: footnoteReferenceHTML + footnoteDefinitionsHTML)
        // Direction inference scans every rendered block. Most documents
        // contain no RTL text, so avoid walking the much larger generated
        // HTML unless the Markdown could produce an RTL first character.
        let renderedBodyHTML = sourceMayNeedRTLDirection(body)
            ? injectRTLDirection(in: headingsHTML)
            : headingsHTML
        // A deck's frontmatter configures the deck; it is not a slide.
        let frontmatterHTML: String
        if !rendersSlides,
           let raw = frontmatter.raw,
           let format = frontmatter.format {
            frontmatterHTML = renderFrontmatter(
                raw,
                format: format,
                sourceEndLine: sourceLineOffset
            )
        } else {
            frontmatterHTML = ""
        }
        // Extensions activate once against complete article HTML: footnotes
        // are present, and every active extension receives previous active
        // transforms as input.
        let extensionRun = applyRenderExtensions(
            to: frontmatterHTML + renderedBodyHTML,
            markdown: body,
            configuration: renderExtensionConfiguration
        )
        // An empty document otherwise renders a blank page that reads as a
        // failed load. The hint travels as article HTML so live updates add
        // and remove it as the file gains or loses content.
        let bodyHTML = emptyDocumentHint.flatMap { hint in
            markdown.allSatisfy(\.isWhitespace)
                ? "<p class=\"\(emptyDocumentHintClass)\">\(htmlEscape(hint))</p>"
                : nil
        } ?? extensionRun.html
        let activeExtensions = extensionRun.active
        let extensionAssets = activeExtensions.map { $0.assets(mode: vendorLoading) }
        // Every page shell carries enabled extension CSS. A later fast-path
        // swap can therefore activate a CSS-only extension without reloading.
        // JavaScript remains limited to active extensions below.
        let extensionCSSAssets = enabledRenderExtensions(
            configuration: renderExtensionConfiguration
        ).map { $0.assets(mode: vendorLoading) }
        let extensionCSS = extensionCSSAssets.map(\.css)
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let scrollOverride = allowsScroll ? """
        <style>
        html { overflow-x: hidden !important; overflow-y: auto !important; overscroll-behavior-x: none; }
        body { overflow: visible !important; }
        /* Keep vertical gestures on the page: overflow-x:auto otherwise makes
           overflow-y:auto, and even 1px of article overflow can swallow a wheel gesture. */
        article.markdown-body { overflow-x: auto; overflow-y: hidden; overscroll-behavior-x: contain; overflow-wrap: anywhere; }
        </style>
        """ : ""
        // The column width is a variable so a Content Width change in the app
        // can animate the open page instead of reloading it.
        let columnMaxWidth: String
        switch contentWidth {
        case .centered: columnMaxWidth = "\(contentColumnWidth)px"
        case .narrow: columnMaxWidth = "\(narrowColumnWidth)px"
        // `100%`, not `none`: `none` can't be interpolated.
        case .full: columnMaxWidth = "100%"
        }
        let contentWidthOverride = """
        <style>
        :root { --mdp-column-max-width: \(columnMaxWidth); }
        article.markdown-body {
            max-width: var(--mdp-column-max-width);
            transition: max-width 0.5s cubic-bezier(0.65, 0, 0.35, 1);
        }
        @media (prefers-reduced-motion: reduce) {
            article.markdown-body { transition: none; }
        }
        </style>
        """
        // Headings inherit the family deliberately: the heading scale is a
        // ratio off the body em, tuned against one x-height, so keeping system
        // headings over a serif body would silently change how big each step
        // looks. Code keeps its own face and takes only a size correction.
        let documentFontOverride = """
        <style>
        :root {
            --mdp-doc-font: \(documentFont.fontFamily);
            --mdp-code-font-size: \(documentFont.codeFontSize);
        }
        </style>
        """
        // Always emitted, possibly empty, and last of the style blocks: a
        // live rewrite has a stable element to target and wins the cascade
        // against the blocks above it.
        let readerLayoutBlock = """
        <style id="\(readerLayoutStyleElementID)">\(readerLayout.pageCSS)</style>
        """

        // The href may carry a real folder path (percent-encoded, but `&`
        // and `'` survive URL path encoding) — escape it for the attribute.
        let baseTag = assetBaseHref.map {
            let escaped = $0
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
            return "<base href=\"\(escaped)\">"
        } ?? ""
        let sanitizerBlock = dompurifyBlock
        let morphBlock = morphdomBlock
        let extensionHeadScripts = extensionAssets.map(\.headJS)
          .filter { !$0.isEmpty }
          .joined(separator: "\n")
        let extensionBodyScripts = extensionAssets.map(\.bodyJS)
          .filter { !$0.isEmpty }
        var scriptAssetIDs: Set<String> = []
        for assets in extensionAssets {
            scriptAssetIDs.formUnion(assets.scriptAssetIDs)
        }
        // The theme lives in <head>, which a body swap keeps: a deck with a
        // different theme, or none, must load a fresh page.
        let slideThemeCSS = slideTheme?.slideCSS ?? ""
        if slideTheme != nil { scriptAssetIDs.insert("slides-theme:" + slideThemeCSS) }
        let slideThemeBlock = slideTheme == nil
            ? ""
            : "<style id=\"mdp-slide-theme\">\(slideThemeCSS)</style>"
        // Inline documents populate the article as soon as its <template> has
        // parsed — before the body-end vendor bundles below it — so the text
        // is paintable while the parser is still working through the JS. The
        // body-end lifecycle registrations catch up against that populated
        // article. `populateFromTemplate` removes the template, so later
        // `start()` population is a no-op. Under `.lazy` every extension
        // emission stays in head and the early-populate hook is skipped.
        let earlyPopulate = vendorLoading == .inline
            ? "<script>window.MdPreview && MdPreview.populateNow && MdPreview.populateNow();</script>"
            : ""
        let bodyParts = ([earlyPopulate] + extensionBodyScripts)
            .filter { !$0.isEmpty }
        let bodyScripts = bodyParts.isEmpty ? "" : "\n" + bodyParts.joined(separator: "\n")
        // Warmup keeps the article in layout (so Mermaid's IntersectionObserver
        // still fires and the renderer actually executes) but invisible —
        // otherwise the synthetic diagram flashes on screen before the first
        // real document arrives. `MdPreview.update` clears the inline style.
        let articleStyle = warmup
            ? " style=\"opacity:0;pointer-events:none\""
            : ""
        let warmupAttr = warmup ? " data-warmup=\"1\"" : ""
        // Article body is delivered inside an inert <template> element rather
        // than inlined into <article>. WebKit parses <template> contents into
        // a DocumentFragment with a separate owner document — scripts don't
        // execute, images don't fetch, and event-handler attributes never fire.
        // The bootstrap then reads template.innerHTML, runs it through
        // DOMPurify, and assigns the sanitized result to article.innerHTML.
        //
        // That inertness lasts exactly as long as the element does, so a
        // document must not be able to close it early. Raw HTML reaches here
        // unescaped, and end tags are case-insensitive: matching only the
        // lowercase spelling let `</TEMPLATE>` terminate the element, putting
        // everything after it straight into the live document, where the
        // parser fires event-handler attributes before the sanitizer has seen
        // them. Match the terminator the way the HTML parser does.
        let safeBody = bodyHTML.replacingOccurrences(
            of: "</template",
            with: "<\\/template",
            options: [.caseInsensitive]
        )
        // The Markdown source rides along for copy-as-source. `</` is escaped
        // inside the string literal so a fence containing `</script>` cannot
        // end the element.
        let documentIDBlock = """
        <script>window.MdPreview = window.MdPreview || {}; window.MdPreview.documentID = \(javaScriptStringLiteral(documentID).replacingOccurrences(of: "</", with: "<\\/"));</script>
        """
        let sourceBlock = warmup ? "" : """
        <script>window.MdPreview = window.MdPreview || {}; window.MdPreview.source = \(javaScriptStringLiteral(markdown).replacingOccurrences(of: "</", with: "<\\/"));</script>
        """
        let colorSchemeAttribute = colorScheme.map {
            " data-mdp-color-scheme=\"\($0.rawValue)\""
        } ?? ""
        // Inline on <html> so a full load paints at the reader's text size, and
        // so the host's live updates (`style.setProperty`) target the same
        // declaration instead of fighting a stylesheet rule.
        let textScaleAttribute = abs(textScale - 1) > 0.001
            ? " style=\"\(textScaleProperty): \(textScale)\""
            : ""
        // Always emitted (possibly empty) so a live theme edit has a stable
        // element to rewrite instead of creating one per page variant.
        let themeStyleBlock =
            "<style id=\"\(themeStyleElementID)\">\(themeOverrides?.css ?? "")</style>"
        let html = """
        <!DOCTYPE html>
        <html\(colorSchemeAttribute)\(textScaleAttribute)>
        <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        \(baseTag)
        <style>\(stylesheet)</style>
        <style>:root { --mdp-page-top-clearance: \(pageTopClearance)px; }</style>
        \(extensionCSS.isEmpty ? "" : "<style>\(extensionCSS)</style>")
        \(themeStyleBlock)
        \(slideThemeBlock)
        \(scrollOverride)
        \(contentWidthOverride)
        \(documentFontOverride)
        \(readerLayoutBlock)
        \(textAlignment.styleBlock)
        \(sanitizerBlock)
        \(morphBlock)
        \(hostBridgeScript)
        \(documentIDBlock)
        \(sourceBlock)
        \(extensionHeadScripts)
        </head>
        <body>
        <article class="markdown-body"\(warmupAttr)\(articleStyle)></article>
        <template id="md-article-source">\(safeBody)</template>\(bodyScripts)
        </body>
        </html>
        """
        return RenderedHTML(
            html: html,
            articleHTML: bodyHTML,
            markdown: markdown,
            scriptAssetIDs: scriptAssetIDs
        )
    }

    private static let headingTagRegex: NSRegularExpression = {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: "<h([1-6])([^>]*)>")
    }()

    private static func injectHeadingIDs(in html: String) -> String {
        let nsHtml = html as NSString
        let matches = headingTagRegex.matches(
            in: html,
            range: NSRange(location: 0, length: nsHtml.length)
        )
        guard !matches.isEmpty else { return html }

        var result = ""
        result.reserveCapacity(html.count + matches.count * 24)
        var cursor = 0

        for (index, match) in matches.enumerated() {
            let level = nsHtml.substring(with: match.range(at: 1))
            let attributes = nsHtml.substring(with: match.range(at: 2))
            let prefix = nsHtml.substring(with: NSRange(
                location: cursor,
                length: match.range.location - cursor
            ))
            result += prefix
            result += "<h\(level)\(attributes) id=\"md-heading-\(index)\">"
            cursor = match.range.location + match.range.length
        }
        result += nsHtml.substring(from: cursor)
        return result
    }

}
