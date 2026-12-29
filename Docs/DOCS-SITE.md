# The documentation site

One static site: a start page, a page for each format, a syntax guide, the themes, a gallery
of whole documents and the DocC documentation of every product. Its address is
`https://thorfuchs.github.io/Swift-Markdown-Engine/`. It publishes only **the newest stable
release**, built from that release's tag. Until 1.0.0 is out it shows the newest candidate of it, and
every page says so. 0.5.1 and older can't be shown, because the examples use newer API. Pull requests get a checked preview, marked as
such, which is never published.

| Path below `/Swift-Markdown-Engine/` | Content | Comes from |
| --- | --- | --- |
| `index.html`, `formats/`, `syntax/`, `themes/`, `gallery/` | the pages | templates and texts in `Docs/Site` |
| `files/<document>/<mode>/` | every format of the example documents | written by the documented commit |
| `wall/<theme>/<mode>/` | one document in every theme | written by the documented commit |
| `pictures/` | photographs of those files | Chrome, Poppler and LibreOffice |
| `fonts/` | the free fonts that the files name, with their licences | Swift-Style-Engine and Swift-Fonts |
| `<Module>/documentation/…/` | DocC of each product | catalogues and symbol graphs of the documented commit |
| `build-info.json` | version, commits, routes, dependencies | the build |

## Preview it on your machine

A finished preview: open the pull request's *Documentation site* run, download
`docs-site-preview-<sha>`, then

```bash
unzip docs-site-preview-*.zip
mkdir site && tar -xzf docs-site-preview.tar.gz -C site
python3 Scripts/Docs/serve.py site        # http://localhost:8000/Swift-Markdown-Engine/
```

From a checkout, with Swift 6.4, Chrome, Poppler, LibreOffice Writer and Math, and Pillow:

```bash
bash Scripts/Docs/site.sh --out /tmp/site
```

On Linux the diagrams show their source, and the pictures of the SwiftUI views and four
SwiftUI modules are missing. The pages say so. To work with them anyway, take the
`docs-site-inputs-<sha>` artifact of a run:

```bash
bash Scripts/Docs/site.sh --out /tmp/site --inputs /tmp/inputs
```

The scripts delete nothing: give each build a new directory.

## How an example gets on the page

Nothing is typed in by hand: no output, no message, no number about a run.

1. `Scripts/Docs/inputs.py` builds two small packages against the documented commit and runs
   them. `Examples/SiteGallery` writes the documents of `Docs/Site/gallery.json` in every
   format, light and dark, the themes, the syntax examples and the story of one edit.
   `Examples/QuickStart` holds the programs that the pages print. The commands in
   `Docs/Site/site.json` run too, with the exit status written there.
2. `Scripts/Docs/pictures.py` opens each file in a program for its format and photographs it.
3. `Scripts/Docs/docc.py` builds the DocC archives.
4. `Scripts/Docs/site.py` puts the results into the templates. A missing one stops the build.
5. `Scripts/Docs/check-site.py` checks the finished site.

| To add | Edit |
| --- | --- |
| a syntax example | `Docs/Site/syntax/<id>.md` and an entry in `syntax.json` |
| a document | `Docs/Site/documents/<id>.md` and an entry in `gallery.json` |
| a format | an entry in `formats.json`, and its file in `Examples/SiteGallery` |
| a product | a catalogue in `Sources/<Module>/<Module>.docc` and an entry in `site.json` |

`formats.json` holds what a format can and can't do. These sentences are written by hand and
follow `Documentation/Formats`, so change both together.

The architecture drawing on the start page is `Docs/Site/architecture.html`. Colours come from
`Docs/Identity` and stand at the top of `site.css`; `theme-settings.json` repeats them for DocC.

## Runner split

The Mac draws the diagrams, photographs the SwiftUI views and extracts the public symbols.
Ubuntu does the rest. The Mac's result is cached under the sources, examples and scripts it
was made from, so a change to a template or a style needs no Mac. A release never uses
the cache of a preview.

## Checks

The build fails when one of these fails:

- A warning in a DocC catalogue, such as a link to a symbol that is gone.
- A program or a command with another exit status than expected. The strict build of the
  broken document must fail and leave no file.
- An example file that is missing or damaged, or an example page that is not well-formed, runs
  a script or loads something from another server.
- A local link, anchor, image or DocC reference that leads nowhere, an external link that
  doesn't answer, or an image without an alternative text or a size.
- Pages, DocC header and `build-info.json` that state different versions or commits, or a
  release whose version differs from its tag.
- A path of the build machine in a published file.

`python3 Scripts/Docs/test_docs_site.py` tests the release decisions, the page parts and the
checks, including that each check notices a broken site. Layout, contrast and keyboard use are
checked in a browser by hand.

## When the workflow runs

| Event | Builds | Publishes |
| --- | --- | --- |
| Pull request to `main` that touches sources, site files or these scripts | the head commit | no; keeps preview and inputs for 14 days |
| `release.yml` created a stable release, or a candidate of 1.0.0 | the documented release | yes |
| Release published by hand, if it is the documented release | the tag's commit | yes |
| Any other release | nothing, with a notice | no |
| Run workflow, from `main` | the documented release | yes; fails if there is none |

Only the deploy job may write Pages, and it never runs for a pull request. Just before
publishing it asks again for the documented release and refuses if that changed. Afterwards
it reads the live site until it serves the new commit.

## Turning on GitHub Pages (once, by the owner)

1. **Settings → Pages → Source: GitHub Actions.**
2. **Actions → Documentation site → Run workflow** on `main`.
3. **Settings → Environments → `github-pages`:** keep `main` as deployment branch. Add the tag
   rule `*.*.*` only if you publish releases by hand.
4. Open the site, then add its address to the README and the repository's website field.

If something went wrong, the live site keeps its last good version. **Actions → Documentation
site → Run workflow** on `main` rebuilds the documented release.

## Origin

Layout, styles, scripts and workflow are adapted from the sites of
[Swift Diagram Engine](https://github.com/ThorFuchs/Swift-Diagram-Engine) and
[Swift Math Engine](https://github.com/ThorFuchs/Swift-Math-Engine), Apache License 2.0. Each
adapted file says so. The pages load no code, fonts or images from other servers.
