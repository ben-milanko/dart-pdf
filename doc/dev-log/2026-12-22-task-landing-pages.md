# Landing pages for signing, redacting and the Mac app

Three English-only pages next to `site/pdf-editor-linux.html`: `/sign-pdf-iphone`,
`/redact-pdf-offline` and `/free-pdf-editor-mac`. Each answers one search in its
first paragraph, then gives steps with the app's real control names.

- The redaction claims follow `packages/pdf_document/lib/src/redaction.dart`: text
  and fully covered images are dropped, partly covered images are re-encoded with the
  covered pixels cleared, and hidden copies and metadata go too. If that changes,
  change the page.
- "Nothing is uploaded" is always about the document. The app does contact
  certificate, timestamp and model-download hosts, and the pages say so.
- `.section { padding: 62px 0 }` on the Linux page zeroed the side padding of the
  `.wrap` on the same element, so on a phone every section ran to the screen edge. It
  is `padding-block` now, on all four pages.
- `python3 tool/site/seo.py --write-sitemap` needs the pages committed and full
  history (`git fetch --unshallow`), because it takes dates from Git.
