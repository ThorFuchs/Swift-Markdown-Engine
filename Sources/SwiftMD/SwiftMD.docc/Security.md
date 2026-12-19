# Security

Treat Markdown as untrusted input. The writers are built for that:

- Text is escaped for each format, and characters a format cannot hold are
  replaced and reported.
- Raw HTML from the Markdown is never inserted. HTML writes it as code or
  leaves it out; other formats write it as text.
- Only `http`, `https` and `mailto` links, and links to headings in the
  document, stay active.
- No writer opens files, follows URLs or runs code. Images reach a writer only
  as artifacts the host supplies.
- LaTeX output passes math through only when every command and environment is
  on an allowlist of math commands. Compile it without shell escape anyway.
- Typst output escapes text and ends every inline expression, so Markdown text
  is never read as Typst code.
- Projection and writers limit nesting depth, and packages and pages have size
  limits.

Some inputs are trusted by design, because they come from the host:

- artifact data, which is copied into packages as it is;
- MathML artifacts and the HTML returned by an `HTMLOptions.codeHighlighter`,
  which HTML inserts without escaping;
- Typst math returned by a `TypstWriter.MathConverter` or
  `TypstWriter.MathRenderer`, and the preamble given to `TypstWriter`;
- stylesheets and metadata.

Swift-MD does not check that artifact data is a valid image. Render and decode
pictures in the host, where a failure can be handled.
