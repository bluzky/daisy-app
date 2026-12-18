//
//  MarkdownHTML+Stylesheet.swift
//  daisy
//
//  The document stylesheet.
//

import Foundation

// `nonisolated` matters: the targets default to MainActor isolation, and
// rendering runs off the main actor.
nonisolated extension MarkdownHTML {
    /// How a theme draws tables. `grid` is the default look: a border around
    /// every cell.
    enum TableStyle: String, CaseIterable, Codable, Sendable {
        case grid
        case lines
        case striped
        case minimal

        /// The localization key for the style's name.
        var displayName: String {
            switch self {
            case .grid: "Grid"
            case .lines: "Lines"
            case .striped: "Striped"
            case .minimal: "Minimal"
            }
        }
    }

    /// Rules for a table style, for a theme to emit. `scope` is a selector
    /// prefix ending in a space, or empty for every table. `grid` needs
    /// none: it is the stylesheet's own look. The others drop the side
    /// borders, keeping only rules between rows.
    static func tableStyleRules(_ style: TableStyle, scope: String = "") -> String {
        let table = "\(scope).md-table-scroll > table"
        let noSides = "\(table) :is(th, td) { border-inline: 0; }"
        switch style {
        case .grid:
            return ""
        case .lines:
            return noSides
        case .striped:
            return """
            \(noSides)
            \(table) tbody tr:nth-child(even) \
            { background: var(--table-stripe, color-mix(in srgb, var(--text) 5%, transparent)); }
            """
        case .minimal:
            return """
            \(noSides)
            \(table) td { border-top: 0; border-bottom: 0; }
            \(table) th { border-top: 0; }
            """
        }
    }

    // Shared document typography, spacing, and controls. Logical positioning
    // keeps lists, quotations, and table alignment consistent in both directions.
    /// Shared document stylesheet. Extension CSS is emitted from registry.
    static let stylesheet = baseStylesheet

    /// The reader's text size (⌘+ / ⌘−, pinch, Settings) as a multiplier on
    /// `:root`. It scales the body type and the text-rhythm spacing, never
    /// the page geometry, so the Content Width column keeps its on-screen
    /// measure at every text size.
    static let textScaleProperty = "--mdp-text-scale"

    /// A `px` length that follows the reader's text size.
    static func textScaled(_ px: CGFloat) -> String {
        "calc(\(px)px * var(\(textScaleProperty), 1))"
    }

    /// `--md-card-accent`, `--md-card-success`, …: the palette names a card's
    /// `color` accepts. Each follows the widget color of the same name when
    /// a theme or deck sets one, else the built-in light or dark value.
    static func cardPaletteCSS(dark: Bool) -> String {
        CardStyle.paletteColors.map {
            "--md-card-\($0.rawValue): var(\($0.cssProperty), \($0.defaultHex(dark: dark)));"
        }.joined(separator: " ")
    }

    private static let baseStylesheet = """
    :root {
        color-scheme: light dark;
        /* Semantic system colors. WebKit resolves them for the element's own
           color scheme, so the forced-scheme attribute and the media query
           below both get the right appearance without a second palette, and
           labels and separators follow increased-contrast settings.
           Accent colors follow the theme's link color. */
        --text: -apple-system-label;
        --secondary: -apple-system-secondary-label;
        --tertiary: -apple-system-tertiary-label;
        --quote-border: -apple-system-quaternary-label;
        --grid: -apple-system-separator;
        --accent: var(--link);
        --link: rgb(0, 104, 218);
        --aside-bg: #f5f5f7;
        --aside-border: #696969;
        --code-bg: #f9f9f9;
        --code-border: #f0f0f0;
        /* Shared with the editor; class mappings live in MarkdownHTML+Highlight.swift. */
        \(lightCodePaletteCSS)
        --mdp-list-indent: 2.1em;
        --mdp-list-gap: 0.75em;
        \(cardPaletteCSS(dark: false))
    }
    :root[data-mdp-color-scheme="light"] {
        color-scheme: light;
    }
    :root[data-mdp-color-scheme="dark"] {
        color-scheme: dark;
        --link: rgb(65, 156, 255);
        --aside-bg: #323232;
        --aside-border: #9a9a9e;
        --code-bg: #262626;
        --code-border: #323232;
        \(darkCodePaletteCSS)
        \(cardPaletteCSS(dark: true))
    }
    :root[data-mdp-color-scheme],
    :root[data-mdp-color-scheme] body {
        background: Canvas;
    }
    @media (prefers-color-scheme: dark) {
        :root:not([data-mdp-color-scheme="light"]) {
            --link: rgb(65, 156, 255);
            --aside-bg: #323232;
            --aside-border: #9a9a9e;
            --code-bg: #262626;
            --code-border: #323232;
            \(darkCodePaletteCSS)
            \(cardPaletteCSS(dark: true))
        }
    }

    * { box-sizing: border-box; }
    mark.md-search-highlight {
        background: #ffd84d;
        color: #1d1d1f;
        -webkit-box-decoration-break: clone;
    }
    mark.md-search-highlight-current {
        background: #ffbf00;
    }
    mark.md-highlight {
        background: rgba(255, 216, 77, 0.55);
        color: inherit;
        -webkit-box-decoration-break: clone;
        box-decoration-break: clone;
    }
    .md-search-burst {
        position: absolute;
        pointer-events: none;
        background: rgba(255, 191, 0, 0.5);
        border-radius: 6px;
        box-shadow: 0 0 4px rgba(0, 0, 0, 0.12),
                    0 2px 6px rgba(0, 0, 0, 0.15);
        z-index: 9999;
        transform-origin: center center;
        will-change: transform;
        animation: md-search-burst 250ms forwards;
    }
    /* Per-segment timing: accelerate into the peak (cubic-bezier ease-in),
       then decelerate out of it (strong ease-out). High matching velocity
       at the peak means the motion flows through without pausing — the
       "stuck" feel of multi-stop ease-out keyframes. */
    @keyframes md-search-burst {
        0% {
            transform: scale(1.0);
            animation-timing-function: cubic-bezier(0.55, 0, 1, 0.45);
        }
        50% {
            transform: scale(1.32);
            animation-timing-function: cubic-bezier(0, 0.55, 0.45, 1);
        }
        100% {
            transform: scale(1.0);
        }
    }
    @media (prefers-reduced-motion: reduce) {
        .md-search-burst { animation-duration: 1ms; }
    }
    html, body {
        margin: 0;
        padding: 0;
        overflow: hidden;
    }
    /* The thin system scrollbar for the page. A standard property, unlike a
       ::-webkit-scrollbar style, so the native one stays (see below). */
    html { scrollbar-width: thin; }
    /* Hide inner scrollers' bars (tables, math) but never match the root:
       any custom ::-webkit-scrollbar style on <html>/<body> — including a
       later "restore" override — swaps the page's native macOS overlay
       scrollbar for WebKit's legacy one. Exclude code blocks as well so
       horizontal overflow retains its native scrollbar. */
    :where(:not(html):not(body):not(pre))::-webkit-scrollbar {
        display: none;
        width: 0;
        height: 0;
    }
    body {
        font-family: var(--font-body, var(--mdp-doc-font, \(bodyFontFamily)));
        font-size: \(textScaled(bodyFontSize));
        font-weight: var(--mdp-body-weight, 400);
        line-height: var(--mdp-line-height, \(bodyLineHeight));
        letter-spacing: var(--mdp-letter-spacing, normal);
        word-spacing: var(--mdp-word-spacing, normal);
        color: var(--text);
        background: transparent;
        padding: calc((\(pagePaddingTop)px + var(--mdp-page-top-clearance, 0px)) / var(--mdp-chrome-zoom, 1)) var(--mdp-page-padding, \(pagePaddingHorizontal)px) \(pagePaddingBottom)px;
        -webkit-font-smoothing: antialiased;
    }
    /* Reader spacing tweaks stop at code — whitespace fidelity wins. */
    pre, code {
        letter-spacing: normal;
        word-spacing: normal;
    }

    article.markdown-body {
        max-width: \(contentColumnWidth)px;
        margin-left: auto;
        margin-right: auto;
        /* Reader margins: symmetric padding inside the column, so they hold
           in every content-width mode instead of fighting max-width. */
        padding-left: var(--mdp-page-inset, 0);
        padding-right: var(--mdp-page-inset, 0);
    }
    article.markdown-body > *:first-child { margin-top: 0 !important; }
    /* A flex column keeps WebKit from painting the selection across the gaps
       between blocks, so a selection highlights text, not empty space. The
       same applies inside every block container that holds other blocks:
       lists, quotations, alerts, and code blocks. List items stay list items, so their
       markers survive copy and paste. Screen only: flex containers do not
       fragment across printed pages. Blocks keep their top-only margins, so
       nothing relied on margin collapsing. */
    @media screen {
        article.markdown-body,
        article.markdown-body ul,
        article.markdown-body ol,
        article.markdown-body blockquote,
        article.markdown-body .markdown-alert,
        article.markdown-body .md-code-wrap,
        article.markdown-body pre {
            display: flex;
            flex-direction: column;
            align-items: stretch;
        }
        /* Stretching suits block content, but an inline-level element sitting
           at the top level gets stretched too, and a <button> drawn edge to
           edge reads as a real control rather than the inert leftover it is:
           DOMPurify removes a <form> and keeps its children, so a credential
           prompt's button lands here. Media keeps its own width for the same
           reason — a raw <img> should not be widened to the column. */
        article.markdown-body > button,
        article.markdown-body > input,
        article.markdown-body > select,
        article.markdown-body > textarea,
        article.markdown-body > img,
        article.markdown-body > svg,
        article.markdown-body > video,
        article.markdown-body > audio {
            align-self: flex-start;
        }
    }
    .md-inline-tab {
        white-space: pre;
        tab-size: 4;
    }
    .md-source-list-indent-step {
        display: block;
        box-sizing: border-box;
        padding-inline-start: var(--mdp-list-indent);
    }
    .md-source-list-line {
        display: block;
        margin-top: \(textScaled(listItemSpacing));
    }
    .md-source-list-marker {
        display: inline-block;
        box-sizing: border-box;
        width: var(--mdp-list-indent);
        margin-inline-start: calc(-1 * var(--mdp-list-indent));
        padding-inline-end: var(--mdp-list-gap);
        text-align: end;
    }
    .md-source-task-marker {
        text-align: center;
        padding-inline-end: 0.25em;
    }

    /* Frontmatter properties — a quiet metadata panel. Deliberately
       quieter than document content: no row borders (content tables own
       horizontal rules), a muted key column, and a single hairline that
       hands off to the document body. */
    .md-frontmatter {
        margin: 0 0 1.2em;
        padding: 0 0 1em;
        border-bottom: 1px solid var(--grid);
    }
    /* Collapsed to one "Properties" row until opened, like the editor. */
    .md-fm-details > summary {
        display: flex;
        align-items: baseline;
        gap: 0.6em;
        list-style: none;
        cursor: pointer;
        font-size: 0.92em;
        color: var(--secondary);
    }
    .md-fm-details > summary::-webkit-details-marker { display: none; }
    .md-fm-details > summary::before {
        content: "▸";
        width: 1em;
        text-align: center;
        flex: none;
    }
    .md-fm-details[open] > summary::before { content: "▾"; }
    .md-fm-details > summary:hover { color: var(--text); }
    .md-fm-label { font-weight: 600; flex: none; }
    .md-fm-summary {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
        opacity: 0.7;
    }
    .md-fm-details[open] .md-fm-summary { display: none; }
    .md-fm-details[open] > summary { margin-bottom: 0.4em; }
    .md-frontmatter table {
        display: table;
        width: 100%;
        table-layout: fixed;
        margin: 0;
        overflow: visible;
        font-size: 0.92em;
        line-height: 1.5;
    }
    .md-frontmatter th,
    .md-frontmatter td {
        padding: 0.28em 0;
        border: 0;
        vertical-align: baseline;
        overflow-wrap: anywhere;
        text-align: left;
    }
    .md-frontmatter th {
        width: 26%;
        padding-right: 1.4em;
        font-weight: 500;
        color: var(--secondary);
    }
    .md-frontmatter td {
        white-space: pre-wrap;
    }
    .md-fm-pill {
        display: inline-block;
        margin: 0 0.4em 0.2em 0;
        padding: 0.08em 0.7em;
        border-radius: 999px;
        background: color-mix(in srgb, var(--link) 12%, transparent);
        color: var(--link);
        font-size: 0.95em;
        overflow-wrap: anywhere;
    }
    .md-fm-empty::before {
        content: "—";
        color: var(--secondary);
    }
    /* Stands in for an empty document's content; not part of the document,
       so it can't be selected and never reaches paper or PDF. */
    .\(emptyDocumentHintClass) {
        margin: 30vh 0 0;
        text-align: center;
        color: var(--secondary);
        -webkit-user-select: none;
        user-select: none;
    }

    p {
        margin: \(textScaled(paragraphSpacing)) 0 0;
    }
    /* The final blank of a run shrinks to a small gap so a single authored
       blank plus the next block's margin matches other renderers' paragraph
       rhythm. Earlier blanks in the run keep their natural line height, so
       extra authored blanks still grow the gap. */
    .md-source-blank-line {
        height: \(textScaled(blankLineGap));
    }
    .md-source-blank-line:has(+ .md-source-blank-line) {
        height: \(textScaled(sourceLineHeight));
    }

    h1, h2, h3, h4, h5, h6 {
        font-family: var(--font-heading, inherit);
        font-weight: 600;
        line-height: 1.25;
        /* Top-only, like every block: the next block's own top margin is the
           gap below a heading. In the flex column margins no longer collapse,
           so a bottom margin here would add to it. */
        margin: calc(0.6rem * var(\(textScaleProperty), 1) + 0.5em) 0 0;
        overflow-wrap: anywhere;
    }
    /* `--heading` (every level) and `--heading-1`…`--heading-6` come from a
       theme; unset, headings use the text color. */
    \(headingColorRules(selector: { "h\($0)" }))
    /* System title scale as ratios of a 13px body: Large Title 26, Title 1
       22, Title 2 17, Title 3 15, Headline 13, Subheadline 11. */
    h1 { font-size: 2em; }
    h2 { font-size: 1.692em; }
    h3 { font-size: 1.308em; }
    h4 { font-size: 1.154em; }
    h5 { font-size: 1em; }
    h6 { font-size: 0.846em; }
    :is(h1, h2, h3, h4, h5, h6) code { font-size: inherit; }
    /* The blank before a heading shrinks like every final blank; the
       heading's own margin restores the one-line gap, keeping the total at
       one source line plus the small breathing room (blank + margin). */
    .md-source-blank-line + h1,
    .md-source-blank-line + h2,
    .md-source-blank-line + h3,
    .md-source-blank-line + h4,
    .md-source-blank-line + h5,
    .md-source-blank-line + h6 {
        margin-top: \(textScaled(sourceLineHeight));
    }

    a { color: var(--link); text-decoration: none; }
    a:hover { text-decoration: underline; }
    .footnote-ref {
        font-size: 0.75em;
        line-height: 0;
        vertical-align: super;
    }
    .footnote-ref a {
        padding: 0 0.12em;
    }
    .footnotes {
        margin-top: 2.35em;
        color: var(--text);
        font-size: 0.9em;
        line-height: 1.45;
    }
    .footnotes hr {
        margin: 0 0 1em;
    }
    .footnotes ol {
        margin-top: 0;
        padding-left: 1.45em;
    }
    .footnotes li {
        margin-top: 0.72em;
        padding-left: 0.12em;
    }
    .footnotes li:first-child {
        margin-top: 0;
    }
    .footnotes li > p:first-child {
        margin-top: 0;
    }
    .footnote-backrefs {
        display: inline-flex;
        gap: 0.28em;
        margin-left: 0.28em;
        white-space: nowrap;
    }
    .footnote-backref {
        font-size: 0.78em;
        opacity: 0.65;
        vertical-align: baseline;
    }
    .footnote-backref:hover {
        opacity: 1;
    }

    code {
        font-family: var(--font-code, \(codeFontFamily));
        font-size: var(--mdp-code-font-size, 0.9em);
        padding: 0.15em 0.3em;
        background: var(--code-bg);
        border: 0.5px solid var(--code-border);
        border-radius: 5px;
    }
    :not(pre) > code {
        overflow-wrap: anywhere;
        -webkit-box-decoration-break: clone;
        box-decoration-break: clone;
    }
    pre {
        position: relative;
        margin: \(textScaled(paragraphSpacing)) 0 0;
        padding: 16px;
        background: var(--code-bg);
        border: 0.5px solid var(--code-border);
        border-radius: 8px;
        overflow-x: auto;
        line-height: 1.3;
    }
    pre[data-code-language]::before {
        content: attr(data-code-language);
        display: block;
        position: sticky;
        left: 0;
        height: 20px;
        color: var(--secondary);
        font: 11px/14px -apple-system, BlinkMacSystemFont, sans-serif;
        user-select: none;
        -webkit-user-select: none;
    }
    pre code {
        /* highlight.js adds display:block with the .hljs class after its
           deferred pass. Match that layout from first paint so syntax
           coloring cannot change the code block's line boxes. */
        display: block;
        padding: 0;
        background: transparent;
        border: 0;
        /* Block code reads at the body size; only inline code steps down. */
        font-size: 1em;
    }
    .md-code-wrap {
        position: relative;
        margin: \(textScaled(paragraphSpacing)) 0 0;
        background: var(--code-bg);
        border: 0.5px solid var(--code-border);
        border-radius: 16px;
        overflow: hidden;
    }
    .md-code-wrap > pre { margin: 0; border: 0; border-radius: 0; padding-top: 8px; }
    .md-code-wrap > pre::before { display: none; }
    .md-code-wrap.is-wrapped > pre { white-space: pre-wrap; overflow-wrap: anywhere; }
    .md-code-header {
        box-sizing: content-box;
        display: flex;
        align-items: center;
        gap: 4px;
        height: 28px;
        padding: 8px 10px 0 16px;
        user-select: none;
        -webkit-user-select: none;
        cursor: default;
    }
    .md-code-language { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis;
        color: var(--secondary); font: 11px/14px -apple-system, BlinkMacSystemFont, sans-serif; }
    .md-code-action {
        display: inline-flex; align-items: center; justify-content: center;
        flex: none; width: 28px; height: 28px; padding: 0;
        appearance: none; border: 0; border-radius: 50%;
        color: var(--secondary); background: transparent; cursor: pointer;
    }
    .md-code-action:hover { color: var(--text); background: color-mix(in srgb, var(--text) 10%, transparent); }
    .md-code-action:focus-visible { outline: 2px solid AccentColor; outline-offset: 1px; }
    .mermaid-figure {
        position: relative;
        margin: \(textScaled(largeBlockSpacing)) auto 0;
        background: var(--code-bg);
        border-radius: 15px;
        overflow: hidden;
        outline: none;
        /* The stage is absolutely positioned, so the figure has no width of
           its own. Left to its auto margins inside the article's flex column
           it shrinks to 0 wide, and the aspect ratio then makes it 0 tall.
           Only the width is capped, at the diagram's natural width, so it is
           never scaled up past the size Mermaid laid it out at. The height
           follows from the aspect ratio: a tall diagram stays readable and
           the page scrolls past it.
           The padding mirrors the .mermaid padding, and the ::before sizer
           applies the aspect ratio to what's left inside it. Applied to the
           padded box instead, the fixed 32px eats a large share of a wide
           diagram's short height and the SVG letterboxes to a fraction of
           the column. (aspect-ratio with content-box sizing would say this
           directly, but WebKit subtracts the padding twice.) */
        padding: 16px;
        width: 100%;
        max-width: calc(var(--mm-natural-width, 100%) + 32px);
        contain: layout paint;
    }
    .mermaid-figure::before {
        content: "";
        display: block;
        aspect-ratio: var(--mm-aspect, 4 / 3);
    }
    .mermaid-figure.mermaid-error::before { content: none; }
    /* A render failure leaves Mermaid source in the stage. Return it to normal
       flow so the source gives the figure its height instead of escaping its
       now-unsized absolute stage. */
    .mermaid-figure.mermaid-error .mermaid-stage {
        position: static;
        overflow: visible;
        contain: none;
    }
    .mermaid-figure.mermaid-error .mermaid {
        position: static;
        display: block;
        padding: 0;
    }
    .mermaid-figure.mermaid-error .mermaid-hud { display: none; }
    .mermaid-figure.mermaid-width-expanded {
        max-width: none;
    }
    .mermaid-figure:focus-visible {
        box-shadow: 0 0 0 3px color-mix(in srgb, AccentColor 60%, transparent);
    }
    .mermaid-stage {
        position: absolute;
        inset: 0;
        overflow: hidden;
        contain: strict;
    }
    .mermaid-figure .mermaid-stage { cursor: grab; }
    .mermaid-figure .mermaid-stage:active { cursor: grabbing; }
    .mermaid {
        position: absolute;
        inset: 0;
        display: flex;
        align-items: center;
        justify-content: center;
        padding: 16px;
        box-sizing: border-box;
    }
    .mermaid svg {
        display: block;
        width: 100%;
        max-width: none !important;
        height: 100%;
    }
    .mermaid-hud {
        position: absolute;
        top: 8px;
        right: 8px;
        display: flex;
        flex-wrap: wrap;
        justify-content: flex-end;
        gap: 6px 8px;
        max-width: calc(100% - 16px);
        opacity: 0;
        pointer-events: none;
        transition: opacity 0.12s ease;
        z-index: 2;
        font-size: 12px;
        line-height: 1;
        color: var(--text);
    }
    .mermaid-hud-group {
        display: flex;
        gap: 2px;
        padding: 3px;
        border-radius: 9px;
        background: color-mix(in srgb, Canvas 75%, transparent);
        backdrop-filter: blur(20px) saturate(160%);
        -webkit-backdrop-filter: blur(20px) saturate(160%);
        box-shadow: 0 1px 3px rgba(0, 0, 0, 0.12);
    }
    .mermaid-figure:hover .mermaid-hud,
    .mermaid-figure:focus-within .mermaid-hud {
        opacity: 1;
        pointer-events: auto;
    }
    .mermaid-hud-btn {
        appearance: none;
        border: none;
        background: transparent;
        color: inherit;
        font: inherit;
        font-weight: 500;
        padding: 5px 9px;
        border-radius: 6px;
        cursor: pointer;
        min-width: 26px;
        text-align: center;
    }
    .mermaid-hud-btn:hover {
        background: color-mix(in srgb, var(--text) 12%, transparent);
    }
    .mermaid-hud-btn:active {
        background: color-mix(in srgb, var(--text) 18%, transparent);
    }
    .mermaid-hud-level {
        min-width: 46px;
        font-variant-numeric: tabular-nums;
    }
    .mermaid-hud-width {
        line-height: 12px;
    }
    .mermaid-hud-width-symbol {
        display: inline-block;
        font-size: 22px;
        font-weight: 600;
    }
    .mermaid-hud-popup {
        font-size: 16px;
        line-height: 12px;
    }
    @media (prefers-reduced-motion: reduce) {
        .mermaid-hud { transition: none; }
    }
    .mermaid-error {
        position: static;
        aspect-ratio: auto;
        padding: 12px 16px;
        text-align: left;
        white-space: pre-wrap;
        font-family: var(--font-code, \(codeFontFamily));
        font-size: 0.88em;
    }
    .math-display {
        margin: 1.2em 0 0;
        overflow-x: auto;
        overflow-y: hidden;
    }
    .math-display .katex-display {
        margin: 0;
    }
    .math-error {
        color: #b00020;
        background: var(--code-bg);
        padding: 4px 8px;
        border-radius: 6px;
        font-family: var(--font-code, \(codeFontFamily));
        font-size: 0.88em;
        white-space: pre-wrap;
    }
    :root[data-mdp-color-scheme="dark"] .math-error {
        color: #ff6e6e;
    }
    @media (prefers-color-scheme: dark) {
        :root:not([data-mdp-color-scheme="light"]) .math-error { color: #ff6e6e; }
    }
    .katex { direction: ltr !important; unicode-bidi: isolate; }

    blockquote {
        position: relative;
        margin: \(textScaled(quoteSpacing)) 0 0;
        padding: 0.4em 1em;
        padding-inline-start: 1.5em;
        color: var(--secondary);
    }
    blockquote::before {
        content: "";
        position: absolute;
        inset-inline-start: 0.3em;
        top: 0.4em;
        bottom: 0.4em;
        border-inline-start: 4px solid var(--quote-border);
        border-radius: 999px;
        pointer-events: none;
    }
    blockquote > *:first-child { margin-top: 0; }

    .markdown-alert {
        margin: \(textScaled(largeBlockSpacing)) 0 0;
        padding: 12px 16px;
        background: var(--aside-bg);
        border-left: 4px solid var(--aside-border);
        border-radius: 6px;
        color: var(--text);
    }
    .markdown-alert > *:first-child { margin-top: 0; }
    .markdown-alert-title {
        font-weight: 600;
        margin: 0;
        display: flex;
        align-items: center;
        line-height: 1;
    }
    .markdown-alert-icon {
        width: 1em;
        height: 1em;
        margin-right: 0.5em;
        flex: 0 0 auto;
        fill: currentColor;
    }
    .markdown-alert-note { border-left-color: var(--link); }
    .markdown-alert-note .markdown-alert-title { color: var(--link); }
    .markdown-alert-tip { border-left-color: #1a7f37; }
    .markdown-alert-tip .markdown-alert-title { color: #1a7f37; }
    .markdown-alert-important { border-left-color: #8250df; }
    .markdown-alert-important .markdown-alert-title { color: #8250df; }
    .markdown-alert-warning { border-left-color: #9a6700; }
    .markdown-alert-warning .markdown-alert-title { color: #9a6700; }
    .markdown-alert-caution { border-left-color: #d1242f; }
    .markdown-alert-caution .markdown-alert-title { color: #d1242f; }

    ul, ol {
        margin: \(textScaled(paragraphSpacing)) 0 0;
        padding-inline-start: var(--mdp-list-indent);
        padding-inline-end: 0;
    }
    ol > li::marker { color: var(--link); font-variant-numeric: tabular-nums; }
    /* No text marker: it would paint as a selected box beside every item.
       The gutter comes from the list padding, a 0.4em circle is painted in
       its place, and copying a list yields its Markdown source, bullets
       included. Drawn with a border, not a background, so PDF export keeps
       it even when backgrounds are not printed. */
    ul { list-style: none; }
    ul > li { position: relative; }
    ul > li:not(.task-list-item)::before {
        content: "";
        position: absolute;
        inset-inline-start: calc(-1 * var(--mdp-list-gap) - 0.4em);
        top: calc(0.5lh - 0.2em);
        width: 0;
        height: 0;
        border: 0.2em solid var(--link);
        border-radius: 50%;
    }
    li { margin-top: \(textScaled(listItemSpacing)); }
    li:first-child { margin-top: 0; }
    li > ul, li > ol { margin-top: \(textScaled(listItemSpacing)); }
    li > p:first-child { margin-top: 0; }

    li.task-list-item { list-style: none; }
    /* Completed tasks read as done — struck through and muted. Only the
       item's own checkbox counts, and only its own content is styled: a
       checked subtask leaves its parent alone, and an open subtask under a
       checked parent stays plain, as in the editor. A loose item holds its
       checkbox in its first paragraph. */
    li.task-list-item:has(> .task-list-item-checkbox:checked) > :not(ul, ol, input),
    li.task-list-item:has(> p:first-of-type > .task-list-item-checkbox:checked) > :not(ul, ol, input) {
        color: var(--secondary);
        text-decoration: line-through;
    }
    li.task-list-item > p:first-of-type { display: inline; margin-top: 0; }
    .task-list-item-checkbox {
        -webkit-appearance: none;
        appearance: none;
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
        flex: 0 0 auto;
    }
    .task-list-item-checkbox:checked {
        border-color: var(--accent);
        background: var(--accent);
    }
    .task-list-item-checkbox:not(:disabled) { cursor: pointer; }
    .task-list-item-checkbox:checked::after {
        content: "";
        position: absolute;
        inset: 0;
        background-image: url('data:image/svg+xml;utf8,<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><path d="M4.4 8.4 L7 11 L11.6 5.4" fill="none" stroke="white" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>');
        background-repeat: no-repeat;
        background-position: center;
        background-size: 100% 100%;
    }

    /* Columns from `<!-- columns -->` … `<!-- end-columns -->`: equal widths
       with a gap. A column may shrink below its content (min-width 0), so a
       wide table or code block scrolls inside it instead of widening the
       page; below a narrow window they stack. */
    .md-columns {
        display: grid;
        grid-auto-flow: column;
        grid-auto-columns: minmax(0, 1fr);
        gap: 0 2em;
        margin: \(textScaled(largeBlockSpacing)) 0 0;
    }
    .md-column { min-width: 0; }
    .md-column > :first-child { margin-top: 0; }
    .md-column img, .md-column svg { max-width: 100%; height: auto; }
    @media screen and (max-width: 600px) {
        .md-columns { grid-auto-flow: row; grid-auto-columns: minmax(0, 1fr); }
        .md-column + .md-column { margin-top: \(textScaled(largeBlockSpacing)); }
    }
    /* Paper and PDF keep the columns side by side whatever the page width
       (a letter page's content box is close to the 600px breakpoint), and
       use flex: WebKit breaks a flex row across pages, where a grid
       container is cut off. */
    @media print {
        .md-columns { display: flex; align-items: flex-start; gap: 0 2em; }
        .md-column { flex: 1 1 0; }
    }

    /* Page breaks from `<!-- pagebreak -->` (EscapingHTMLFormatter+PageBreaks.swift).
       On screen a dashed rule shows where the page ends; on paper the rule
       goes and the next block starts a new page, without the top margin it
       would have mid-page. Print and PDF export both break here, so these
       rules are not limited to `:root:not(.\(previewPrintClass))`. */
    .md-page-break {
        height: 0;
        margin: \(textScaled(largeBlockSpacing)) 0;
        border: 0;
        border-top: 1px dashed var(--grid);
    }
    @media print {
        .md-page-break {
            break-before: page;
            margin: 0;
            border-top: 0;
        }
        .md-page-break + * { margin-top: 0; }
    }

    /* Cards from `<!-- card … -->` … `<!-- end-card -->`
       (EscapingHTMLFormatter+Cards.swift). Each option is a class that sets
       one part of the look through custom properties: `fill` the
       background, `border` the outline, `bar` a colored edge. One color,
       `--md-card-color` (a palette class, or a checked hex set by
       CardColorExtension), goes to the bar when there is one, else to the
       border, and to the fill. Tints mix it into the theme's code
       background, so they follow light and dark. Sizes are in em, so a card
       scales with slide text. A card alone in a column fills its height, so
       a row of cards lines up. */
    .md-card {
        /* The widget color is read here, not only through the `:root`
           palette, so a deck theme's colors (set on the slide) reach it. */
        --md-card-color: var(--widget-accent, var(--md-card-accent));
        --md-card-bg: var(--code-bg);
        --md-card-border-color: var(--grid);
        --md-card-border-width: 1px;
        min-width: 0;
        margin: \(textScaled(largeBlockSpacing)) 0 0;
        padding: 1em 1.25em;
        border: var(--md-card-border-width) solid var(--md-card-border-color);
        border-radius: 0.6em;
        background: var(--md-card-bg);
        break-inside: avoid;
        -webkit-print-color-adjust: exact;
        print-color-adjust: exact;
    }
    .md-card > :first-child { margin-top: 0; }
    .md-card > :last-child { margin-bottom: 0; }
    \(CardStyle.paletteColors.map { ".md-card-color-\($0.rawValue) { --md-card-color: var(\($0.cssProperty), var(--md-card-\($0.rawValue))); }" }.joined(separator: "\n    "))
    .md-card-colored { --md-card-border-color: var(--md-card-color); }
    /* With a bar, the color is the bar's and the border stays quiet. */
    :is(.md-card-bar-left, .md-card-bar-top).md-card-colored { --md-card-border-color: var(--grid); }
    .md-card-fill-none { --md-card-bg: transparent; }
    .md-card-fill-soft { --md-card-bg: color-mix(in srgb, var(--md-card-color) 8%, var(--code-bg)); }
    .md-card-fill-tint { --md-card-bg: color-mix(in srgb, var(--md-card-color) 14%, var(--code-bg)); }
    .md-card-border-none { --md-card-border-width: 0px; }
    .md-card-border-thick { --md-card-border-width: 0.15em; }
    .md-card-bar-left { border-left: 0.25em solid var(--md-card-color); }
    .md-card-bar-top { border-top: 0.25em solid var(--md-card-color); }
    /* `fill=solid`: the color itself, with white text (dark on warning,
       which is too light for white). `ink=light` or `ink=dark` sets the
       text color on any card, and wins over both. On a solid card or one
       with `ink`, headings, links, quotes, rules and table lines inside
       follow that text color instead of the theme's, so they stay
       readable. Widgets keep their own colors. */
    .md-card-fill-solid {
        --md-card-bg: var(--md-card-color);
        --md-card-ink: #fff;
        --code-bg: color-mix(in srgb, var(--md-card-ink) 16%, transparent);
    }
    .md-card-fill-solid.md-card-color-warning { --md-card-ink: #1d1d1f; }
    .md-card.md-card-ink-light { --md-card-ink: #fff; }
    .md-card.md-card-ink-dark { --md-card-ink: #1d1d1f; }
    :is(.md-card-fill-solid, .md-card-ink-light, .md-card-ink-dark) {
        --heading: var(--md-card-ink);
        --link: var(--md-card-ink);
        --bold: var(--md-card-ink);
        --secondary: color-mix(in srgb, var(--md-card-ink) 80%, transparent);
        --grid: color-mix(in srgb, var(--md-card-ink) 35%, transparent);
        color: var(--md-card-ink);
    }
    :is(.md-card-fill-solid, .md-card-ink-light, .md-card-ink-dark) a { text-decoration: underline; }
    :is(.md-card-fill-solid, .md-card-ink-light, .md-card-ink-dark) li::marker { color: inherit; }
    /* A deck theme writes its bold color straight onto slide text; inside
       such a card, bold text keeps the card's text color. */
    .mdp-deck .mdp-slide :is(.md-card-fill-solid, .md-card-ink-light, .md-card-ink-dark) :is(strong, b) { color: inherit; }
    /* A shape inside a solid card would vanish into it in the same color:
       a solid one becomes the text color with the shape's color inside it,
       a tint or outline one takes the text color. */
    .md-card-fill-solid .md-widget-shape { --md-shape-fill: var(--md-card-ink); --md-shape-stroke: transparent; --md-shape-ink: var(--md-widget-shape-color); }
    .md-card-fill-solid .md-widget-shape-tint { --md-shape-fill: color-mix(in srgb, var(--md-card-ink) 22%, transparent); --md-shape-ink: var(--md-card-ink); }
    .md-card-fill-solid .md-widget-shape-outline { --md-shape-fill: transparent; --md-shape-stroke: var(--md-card-ink); --md-shape-ink: var(--md-card-ink); }
    /* Badges likewise: a tint or solid badge in the card's text color, an
       outline one as a ring of it. */
    .md-card-fill-solid .md-widget-badge { --md-badge-fill: color-mix(in srgb, var(--md-card-ink) 22%, transparent); --md-badge-ink: var(--md-card-ink); }
    .md-card-fill-solid .md-widget-badge-solid { --md-badge-fill: var(--md-card-ink); --md-badge-ink: var(--md-widget-badge-color); }
    .md-card-fill-solid .md-widget-badge-outline { --md-badge-fill: transparent; --md-badge-stroke: var(--md-card-ink); --md-badge-ink: var(--md-card-ink); }
    .md-card-pad-none { padding: 0; }
    .md-card-pad-compact { padding: 0.6em 0.85em; }
    .md-card-pad-roomy { padding: 1.6em 1.9em; }
    .md-card-align-center { text-align: center; }
    .md-card-align-center .md-chart-body { justify-content: center; }
    .md-column > .md-card:only-child { height: 100%; }
    /* `shape=`: square corners, round ends, or a circle. A circle is as
       tall as it is wide, at most 14em across, centered in its column with
       its content centered in it; it keeps that shape instead of filling
       its column's height. */
    .md-card-shape-square { border-radius: 0; }
    .md-card-shape-pill { border-radius: 999px; padding-inline: 1.75em; }
    .md-card-shape-circle {
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        box-sizing: border-box;
        width: min(100%, 14em);
        aspect-ratio: 1;
        margin-inline: auto;
        padding: 1.5em;
        border-radius: 50%;
        text-align: center;
    }
    .md-card-shape-circle > * { max-width: 100%; }
    .md-column > .md-card-shape-circle:only-child { height: auto; }

    /* Tables always span the full column, however little their cells hold.
       The wrapper owns the margin and the horizontal scroll: a table box
       cannot scroll itself and still stretch to the column. */
    .md-table-scroll {
        margin: \(textScaled(largeBlockSpacing)) 0 0;
        overflow-x: auto;
        max-width: 100%;
    }
    .md-table-scroll > table {
        border-collapse: collapse;
        display: table;
        width: 100%;
    }
    /* A theme sets `--table-border`, `--table-header-bg` and
       `--table-header-text`; unset, tables keep the plain look. A reading
       theme without header text gets one derived from its header background. */
    th, td {
        padding: 8px 12px;
        border-top: 1px solid var(--table-border, var(--grid));
        border-bottom: 1px solid var(--table-border, var(--grid));
        text-align: start;
        vertical-align: top;
    }
    th {
        font-weight: 600;
        background: var(--table-header-bg, transparent);
        color: var(--table-header-text, inherit);
    }
    /* The article's overflow-wrap: anywhere would let auto table layout shrink
       short columns to one letter per line; break-word keeps each column at
       least as wide as its longest word. */
    th, td { overflow-wrap: break-word; }
    /* A column never narrows below 100px, however many there are; the
       wrapper scrolls sideways when they no longer fit. */
    .md-table-scroll > table :is(th, td) { min-width: 100px; }
    /* The default table style is a grid: side borders too. */
    .md-table-scroll > table :is(th, td) {
        border-inline: 1px solid var(--table-border, var(--grid));
    }
    /* Inline code identifies fields such as `mapped_status`. Keep it intact
       so auto table layout reserves its natural width; the wrapper scrolls
       horizontally when a table cannot fit. */
    :is(th, td) code:not(pre > code) {
        overflow-wrap: normal;
        white-space: nowrap;
    }
    :is(th, td)[align="center"] { text-align: center; }
    :is(th, td)[align="right"] { text-align: right; }
    :is(th, td)[align="left"] { text-align: left; }

    hr {
        border: 0;
        height: 1px;
        background: var(--grid);
        margin: \(textScaled(hrSpacing)) 0 0;
    }

    img {
        /* Follow the surrounding text, including explicit HTML alignment. */
        display: inline-block;
        max-width: 100%;
        margin: \(textScaled(paragraphSpacing)) 0 0;
        border-radius: 8px;
    }
    /* Keep downscaled images proportional, but let explicit width/height
       attributes (e.g. GitHub-style <img height="54">) take effect. */
    img:not([width]):not([height]) {
        height: auto;
    }
    /* The paragraph owns the block gap; image margins must not add to it. */
    p img {
        display: inline-block;
        vertical-align: middle;
        margin: 0 0.35em 0 0;
    }
    p > img:only-child {
        margin: 0;
    }

    strong { font-weight: 600; }
    strong, b { color: var(--bold, inherit); }
    em { font-style: italic; }

    [dir="rtl"] { text-align: right; }

    /* ---------------------------------------------------------------------
       Paper-optimized printing.

       WebKit lays print out at a viewport of the printable width in CSS px
       (96px per inch), and 1 CSS px maps to exactly 0.75pt on paper. Sizing
       the body in `pt` here therefore lands at that literal point size, with
       no scaling factor to compensate for. `md-print-size` (injected by the
       app at print time) overrides the default below.

       The on-screen palette is dark-mode aware; paper is not, so regular
       printing restores the light values unconditionally. PDF export adds
       `previewPrintClass` before entering WebKit's print pipeline, which
       excludes these paper-only changes and preserves the read-only page.
       --------------------------------------------------------------------- */
    @media print {
        /* Paper and PDF keep their own type size; the on-screen text size
           is a reading preference, not part of the document. Important so
           it beats the live value the app sets inline on <html>. */
        :root {
            \(textScaleProperty): 1 !important;
        }
        :root:not(.\(previewPrintClass)) {
            color-scheme: light;
            --text: #1d1d1f;
            --secondary: #6e6e73;
            --link: #0066cc;
            --aside-bg: #f5f5f7;
            --aside-border: #696969;
            --quote-border: #d2d2d7;
            --code-bg: #f9f9f9;
            --code-border: #f0f0f0;
            --grid: #d2d2d7;
        }
        html,
        body {
            overflow: visible;
        }
        .\(emptyDocumentHintClass) {
            display: none;
        }
        :root:not(.\(previewPrintClass)),
        :root:not(.\(previewPrintClass)) body {
            background: #fff;
        }
        @page {
            margin: \(printPageMarginTop) \(printPageMarginSide) \(printPageMarginBottom);
        }
        body {
            -webkit-print-color-adjust: exact;
            print-color-adjust: exact;
        }
        :root:not(.\(previewPrintClass)) body {
            font-size: \(defaultPrintPointSize)pt;
            padding: 0;
        }
        /* NSPrintInfo owns the page margins, and the print viewport is
           narrower than the on-screen measure, so the column just fills it. */
        :root:not(.\(previewPrintClass)) article.markdown-body {
            max-width: none;
            margin: 0;
        }

        /* Interaction affordances are screen-only. */
        .md-code-action,
        .md-search-burst,
        .mermaid-hud { display: none !important; }
        mark.md-search-highlight,
        mark.md-search-highlight-current {
            background: transparent;
            color: inherit;
        }

        /* Splitting these across a page break loses the reading order. */
        :root:not(.\(previewPrintClass)) pre,
        :root:not(.\(previewPrintClass)) blockquote,
        :root:not(.\(previewPrintClass)) .md-table-scroll,
        :root:not(.\(previewPrintClass)) figure,
        :root:not(.\(previewPrintClass)) .md-frontmatter,
        :root:not(.\(previewPrintClass)) .markdown-alert {
            break-inside: avoid;
        }
        :root:not(.\(previewPrintClass)) tr,
        :root:not(.\(previewPrintClass)) li { break-inside: avoid; }
        :root:not(.\(previewPrintClass)) h1,
        :root:not(.\(previewPrintClass)) h2,
        :root:not(.\(previewPrintClass)) h3,
        :root:not(.\(previewPrintClass)) h4,
        :root:not(.\(previewPrintClass)) h5,
        :root:not(.\(previewPrintClass)) h6 { break-after: avoid; }
        :root:not(.\(previewPrintClass)) pre {
            white-space: pre-wrap;
            word-wrap: break-word;
        }
        /* Inner scrollers can't scroll on paper — let them wrap instead of
           clipping their overflow. */
        :root:not(.\(previewPrintClass)) .md-code-wrap,
        :root:not(.\(previewPrintClass)) .md-table-scroll,
        :root:not(.\(previewPrintClass)) pre {
            overflow: visible !important;
        }
        :root:not(.\(previewPrintClass)) img,
        :root:not(.\(previewPrintClass)) svg {
            max-width: 100% !important;
            height: auto;
        }
        /* Anything wider than the printable area makes WebKit shrink the whole
           document to fit, which silently overrides the chosen point size — a
           request for 18pt came out at ~15pt. Keep every block inside the
           measure so the size stays honest. */
        :root:not(.\(previewPrintClass)) body { overflow-wrap: break-word; }
        :root:not(.\(previewPrintClass)) table { width: 100%; }
        /* Paper cannot scroll sideways, so columns may shrink again. */
        :root:not(.\(previewPrintClass)) .md-table-scroll > table :is(th, td) { min-width: 0; }
        :root:not(.\(previewPrintClass)) th,
        :root:not(.\(previewPrintClass)) td { overflow-wrap: break-word; }
        :root:not(.\(previewPrintClass)) pre,
        :root:not(.\(previewPrintClass)) code { overflow-wrap: anywhere; }
    }

    """
}
