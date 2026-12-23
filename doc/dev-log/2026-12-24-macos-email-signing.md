# macOS email signing and privacy disclosures

A tiny ad-hoc signed C app with the original AdHoc entitlements got EPERM
binding 127.0.0.1 on port 0, the same address used by runSigstoreSignIn.
Adding only com.apple.security.network.server let it bind, listen, connect
to itself and exchange a byte. Both signatures enabled App Sandbox. The
probe covered the socket operation only. We did not run the distributed
apps or complete browser sign-in.

Added the permission to both shipping profiles and clarified the Sigstore
and Android ML Kit disclosures in the privacy policy and all 20 locales.
