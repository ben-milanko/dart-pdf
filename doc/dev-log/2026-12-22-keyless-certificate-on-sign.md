# Keyless certificate requested on Sign

Fulcio adds every certificate it issues, email address included, to a permanent public
log. The Digitally sign dialog used to request one as soon as the user signed in, and
again whenever it opened with a remembered login, so cancelling still left an entry.

- `showDigitalSigningDialog` now takes the two steps separately. `signInKeyless` and
  `silentSignInKeyless` return only the address, read from the OIDC token;
  `createKeylessIdentity` requests the certificate and runs from `_submit`.
- `KeylessIdentityCache` still reuses a certificate while it is valid (about 10
  minutes), so signing several boxes in a row makes one entry.
- Fulcio errors now appear after Sign, so the dialog scrolls the message into view and
  keeps the account selected: pressing Sign again retries.
- OIDC tokens are short-lived. If one has lapsed by the time Sign is pressed and
  can't be refreshed, the browser opens for a new sign-in.
