# Markdown Gallery

A reference for Markdown, drawn by [Swift Markdown Engine](../../README.md): an app for macOS 27, iOS 27 and
iPadOS 27 that shows what to write beside what comes out.

- **Overview.** Every entry on one page with its shortest form, such as `**bold**` or `[^1]`.
- **Entries.** Paragraphs, headings, links, lists, tables, alerts, code, footnotes, formulas, diagrams and more. Each
  entry has examples: the source on one side, the engine's native result on the other. Change the source and the result
  follows; copy it, reset it or go on in the playground.
- **Who understands it.** Each entry says whether it is in CommonMark, in GitHub Flavored Markdown, a common
  extension or the dialect of single programs, and how GitHub, GitLab, Obsidian and Pandoc handle it.
- **What goes wrong.** The mistake that is made most often, where there is one.
- **Search.** By name (*table*), by another word for it (*checkbox*, *callout*) or by the marks (`[^`, `$$`).
- **Playground.** A page of your own. It is kept between launches.
- **Styles.** The themes of Swift-Style-Engine for all results.

It loads nothing from the network. Pictures appear only when they come with the app, and links open in the browser
after a click.

## Run it

```bash
cd Apps/MarkdownGallery
swift run markdown-gallery
```

or open `App/MarkdownGallery.xcodeproj`, which builds the app for Mac, iPhone and iPad.

## Layout

| Path | What it is |
| --- | --- |
| `Sources/MarkdownReference` | The content, the search and the reading of a source. Portable, tested on Linux too. |
| `Sources/MarkdownReference/Resources/Reference` | `reference.json` names the entries, `examples/` holds a Markdown file for each example. |
| `Sources/MarkdownGallery` | The whole interface, shared by Mac, iPhone and iPad. |
| `Sources/MarkdownGalleryMac` | The Mac app for `swift run`. |
| `App` | The Xcode app around the same interface. |

The gallery is a package of its own. The engine doesn't depend on it or on its editor.

## Add an entry

1. Write the examples as `examples/<id>-<number>.md`.
2. Add the entry to `reference.json`. `origin` is `commonmark`, `gfm`, `common`, `here` or `dialect`. `support` names
   only the programs that differ from a plain yes; take it from their documentation.
3. Add what the engine has to find in each example to `ParsingTests.expected`.

`swift test` reads every example as the app does. On a Mac it also draws every formula, diagram and page. Set
`GALLERY_PICTURES` to a folder to keep the pictures.

What the programs support was checked on 28 December 2026 against the
[CommonMark specification 0.31.2](https://spec.commonmark.org/0.31.2/), the documentation of
[GitHub](https://docs.github.com/en/get-started/writing-on-github), [GitLab](https://docs.gitlab.com/user/markdown/) and
[Obsidian](https://help.obsidian.md/syntax), and the [Pandoc manual](https://pandoc.org/MANUAL.html).
