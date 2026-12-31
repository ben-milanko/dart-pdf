# DartPDF privacy policy

_Last updated: 31 December 2026_

DartPDF is a PDF viewer and editor published by Railway Engineering Solutions
Pty Ltd ("we", "us"). This policy explains how the app handles your
information. The short version: **DartPDF does its work on your device. It
never uploads your documents, and we do not collect any personal data. Some
features connect to the internet, and this policy lists them.**

## What we collect

**We receive nothing from the app unless you choose to send it.** DartPDF
has no analytics of its own, no advertising, and no accounts. The only thing
the app can send us is a crash note, and only when you choose Send. Two
optional features send data to other organisations: signing with your email
sends your email address to Sigstore, and scanning on Android sends Google
technical data about your device and the scanner. All three are described
below.

## Your documents and OCR

PDFs you open, edit, annotate, sign, or save are processed **locally on your
device only**. Their contents are never uploaded to us or to any third party.
When you choose to share or export a document, it goes only to the destination
you pick (for example, another app via the system share sheet, or a file
location you select).

OCR also runs locally. Native builds may download the OCR model files on first
use, then recognition runs on your device. The web build downloads browser OCR
model/runtime files on first use and runs recognition in the browser process.
Your PDF pages and recognized text are not sent to a DartPDF OCR server.

## When DartPDF connects to the internet

These connections never include your PDF, its pages, or its text. As with any
internet request, the service that answers can see your IP address.

- **Updates.** The Mac, Windows, and Linux versions you download directly,
  rather than from an app store, check GitHub for a new version about once a
  day. An update is downloaded only when you choose to install it. Nightly
  builds also load release notes from GitHub when you open What's new.
- **Opening a signed PDF.** The installed apps download the European Union's
  lists of trusted signing authorities from the European Commission and
  national authorities, and refresh them weekly. When you view the signatures,
  DartPDF asks each certificate's issuer whether the certificate is still
  valid. The issuer receives the certificate's serial number, not the
  document. If you turn on Adobe's list, it is downloaded from Adobe.
- **Signing with your email.** This is optional. You sign in through Sigstore,
  and your email address goes into a certificate that is stored in the signed
  PDF and in Sigstore's permanent public log. DigiCert adds the time and
  receives a fingerprint of the signature, not the document.
- **Text recognition (OCR).** On first use, the installed apps ask before
  downloading the recognition model from GitHub. The web version loads the
  model from its own site and the software that runs it from jsDelivr.
- **Crash notes.** Sent to our server only when you choose Send. See the
  section below.
- **Scanning on Android.** The scanner is Google ML Kit. Your scans are
  processed on your device. Google
  [receives](https://developers.google.com/ml-kit/terms) your device model
  and Android version, a device identifier and an identifier for this
  installation, and data about how the scanner performs and is used.
- **On the web.** The web version is hosted on Google's Firebase Hosting and
  may load fonts and components from Google. The DartPDF website loads its
  fonts from Google. PDFs you open stay in your browser.

## Crash notes

The next time you open DartPDF after a crash, it puts together a short note
on your device, shows you all of it, and asks whether to send it. If you
choose Don't send, the note is deleted. The web version does the same after
an unexpected error.

The note says which version of DartPDF you have and where you got it, the
version of your operating system or browser, your graphics chip and its
driver version if DartPDF can tell, and where in the code it stopped,
including the names of the program files involved. It has no document names
or text, no account or device identifier, and no copy of the app's memory.

A note you send goes to a server we run on Google Cloud in the United
States. We don't record your IP address. We add the note to a running total
for that crash instead of keeping it on its own, and delete the total 90
days after the last note about the same crash.

## Device permissions

DartPDF asks for file access only so it can open the PDFs you choose and save
your changes back. On phones and tablets, it uses the camera only when you
scan a document or take a picture to place in one.

Private keys you choose from a file are used to sign and are never saved. If
you create a signing identity in DartPDF, its private key is kept in your
device's secure storage, or in the browser's storage on the web. Private keys
are never uploaded or put in the PDF.

## App preferences

Settings such as your theme, recent-file list, and tool styles are stored on
your device, along with copies of recent PDFs and unsaved changes so you can
reopen them. We never receive them. If you back up your device, for example to
iCloud or Google, the backup may include them. Clearing the app's data removes
them.

## Third parties

DartPDF does not embed third-party analytics, advertising, or tracking SDKs.
The Android scanner is a Google component, described above. The app may open
external links (such as its source-code repository) in your browser when you
explicitly tap them. The services named in this policy have their own privacy
policies.

## Children

DartPDF is a general-purpose productivity tool and does not knowingly
collect personal information from anyone, including children.

## Changes to this policy

If this policy changes, we will update the "Last updated" date above and post
the revised policy at the same URL.

## Contact

Questions about this policy: ben.milanko@protonmail.com
