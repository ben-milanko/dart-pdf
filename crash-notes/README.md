# Crash notes

Run `node --test` here with Node 22. Tests need no packages or cloud access.
The npm override keeps Firebase Admin’s database dependency on the last
2.1.x release that supports Node 22.

DartPDF and DartCAD share one public endpoint. It accepts one format 1 note
per POST (`text/plain`, UTF-8, LF, no final newline, at most 4096 bytes). The
first line must be `DartPDF crash note 1` or `DartCAD crash note 1`. On Linux
the main executable must be `dart_pdf_editor_app` for DartPDF or `dartcad` for
DartCAD. All other validation rules are shared.

The example below shows the fields in order. System gives the native OS
version and architecture or a browser and major version. Graphics accepts a
PCI device with an optional driver, an Apple chip or an unknown value. Where
has 1–32 frames.

- Windows reports a hex stop code and module offsets.
- macOS, iOS, iPadOS, Linux and native Android report signals and module offsets.
- Android Java/Kotlin reports an exception or error class and method lines.
- Web reports error and JavaScript file, line and column locations.

See [the parser](functions/note.js) for the exact grammar. Firebase handles
CORS preflights for the [five web origins](functions/handler.js). CORS
controls browser access to responses. Anyone can still submit a note.

The named database keeps totals only. A crash record groups notes by app,
version, build, source, system family, architecture, stop code and the first
five frames. We keep the first stack, counts by system or browser version and
graphics device/driver (40 values each plus overflow), and first and last UTC
days. One counter limits both apps together to 1,000 notes per UTC day. Both
records expire at midnight UTC 90 days after their last day. [Firestore
TTL](https://firebase.google.com/docs/firestore/ttl) deletes asynchronously,
typically within another day.

Treat everything in the database as untrusted input from strangers.

## Turning it on

1. The project must be on the Blaze plan. Run these commands from
   `crash-notes/` with authenticated Google Cloud and Firebase CLIs.

2. Create the isolated database.

   ```sh
   gcloud firestore databases create --database=crash-notes --location=us-central1 --type=firestore-native --project=dart-pdf-demo
   ```

3. **Before the first deploy**, exclude Cloud Run request logs, which
   contain caller IP addresses. Leave `disabled` out: gcloud turns the
   exclusion off for any value, even `false`. Confirm the filter is present
   and enabled and check that no other sink retains these requests.

   ```sh
   gcloud logging sinks update _Default --project=dart-pdf-demo \
     --add-exclusion='name=exclude-crashnotes-requests,filter=resource.type="cloud_run_revision" AND resource.labels.service_name="crashnotes" AND log_id("run.googleapis.com/requests")'
   gcloud logging sinks describe _Default --project=dart-pdf-demo --format='yaml(exclusions)'
   gcloud logging sinks list --project=dart-pdf-demo
   ```

4. Prepare dependencies on the deployment machine and deploy. The
   [functions codebase](https://firebase.google.com/docs/functions/organize-functions)
   and the sole Firestore entry in this directory both select `crash-notes`.

   ```sh
   (cd functions && npm ci)
   firebase deploy --only functions:crash-notes,firestore
   ```

5. Expect `204` and an empty body. Before accepting real traffic, remove
   the example aggregate if it contains only this test. The daily counter
   includes the test and expires automatically.

   ```sh
   note=$(printf '%s\n' \
     'DartPDF crash note 1' \
     'App: 16.7.1 (65), Microsoft Store' \
     'System: Windows 10.0.26100.2894, x64' \
     'Graphics: NVIDIA 10de:2504, driver 31.0.15.3623' \
     'Stopped: c0000005' \
     'Where:' \
     'flutter_windows.dll+0x12ab34' \
     'dart_pdf_editor_app.exe+0x1f20')
   printf '%s' "$note" | curl -sS -w '%{http_code}\n' \
     -H 'Content-Type: text/plain' --data-binary @- \
     https://us-central1-dart-pdf-demo.cloudfunctions.net/crashNotes
   firebase firestore:delete crashes/b9e0178e3285341ac5fbb588af423ca1 --database=crash-notes --project=dart-pdf-demo
   ```

   To test DartCAD, replace `DartPDF` with `DartCAD` and `dart_pdf_editor_app.exe`
   with `dartcad.exe` in the sample. Use `crashes/7635559dd27a9451a9815b78d7779c66`
   for cleanup.

6. To stop intake, delete the function. Leave the exclusion and TTL in place.

   ```sh
   firebase functions:delete crashNotes --region us-central1 --project=dart-pdf-demo
   ```

## Updating a running server

From `crash-notes/`, run `firebase deploy --only functions:crash-notes`.
Keep the existing database, TTL policy and log exclusion. Adding the app to
the crash ID starts new totals for DartPDF. Earlier records expire as usual.
