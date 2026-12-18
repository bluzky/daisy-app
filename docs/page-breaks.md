# Page breaks

Start a new page in printed and exported documents with an HTML comment on its own line:

```markdown
The end of chapter one.

<!-- pagebreak -->

# Chapter two
```

Type `/pagebreak` to insert it. `<!-- page-break -->` works too, in any letter case. Other Markdown viewers hide the comment.

- **Print and PDF export** start a new page at the marker. The block after it starts at the top of the new page, without its usual top margin.
- **Word (`.docx`) export** writes a Word page break.
- **Read mode and Quick Look** show a thin dashed line where the page ends. PNG export is one long image, so it shows the same line.
- The editor shows the comment line.
- Blank lines right before and after the marker are not kept as extra space.
- Only a top-level marker counts. A marker inside a list, quote, [column](columns.md) or [card](cards.md) is ignored, because a page can't break inside those.
- A marker at the very start of a document does nothing; there is no page before it to end.
- Slide decks ignore the marker. Each slide is already its own page.
