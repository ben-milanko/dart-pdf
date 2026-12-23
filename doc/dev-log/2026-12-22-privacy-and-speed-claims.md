# Privacy policy network list, and the PDFium speed claim

- `app/PRIVACY.md` and `site/privacy.html` now list every request the app makes. If
  you add one, add it to both, to the 20 files in `site/i18n`, and to the Play Data
  safety answers. Where each comes from: `app/lib/update.dart` and
  `whats_new.dart` (GitHub; store, Flatpak and Snap builds never check),
  `signature_trust.dart` (EU list as soon as a signed PDF is open, revocation only
  when the signature rows are shown, neither on the web), `keyless_signing.dart` and
  `oidc_pkce.dart` (Sigstore, DigiCert), `pdf_ocr_ondevice` and `app/web/index.html`
  (OCR model and runtime), `doc_scan_io.dart` (ML Kit).
- Sigstore's Fulcio appends every certificate it issues, email address included, to
  an append-only transparency log. The signing dialog doesn't say so.
- Android's `allowBackup` is unset, so app files can be in the user's Google backup.
  The old "they never leave your device" line about settings was wrong for that reason.
- `site/sdk.html` compared interpreting a page with fully drawing it in PDFium. It now
  shows only the like-for-like pair from `benchmark/README.md`. The package READMEs
  already label the interpreter figure as a diagnostic, so they are unchanged.
