# OCR cancel takes effect mid-page

**Bug:** pressing the app-bar chip's ✕ "did nothing". Cancel wrote the
durable `${id}_cancel` marker, but the only reader was `OcrJobs.run`'s
check *between* pages. One page (rasterize at up to 4000 px, detect, then
every line in batches) can take many seconds natively and far longer in the
browser, so on a short document the chip kept spinning until the job would
have finished anyway - and on a one-page scan the user then got "OCR canceled"
and nothing, after waiting the full time. The native model download ignored
cancel too (no `cancelToken`), as did the web's model load.

**Fix, two layers:**

- **App - abandon the work at once.** `OcrCancellation` (`ocr_jobs.dart`) is
  the in-memory signal, created per job by `OnDeviceOcr` (native + web).
  `OcrJobs.run(cancellation:)` races the page in flight and the final assembly
  against it (`OcrCancellation.guard`, which drops the abandoned future's late
  value/error), and treats any failure raised once it has fired as the cancel,
  not a `failed` job. `executeNativeOcrJob` feeds it to the download's
  `PdfOcrDownloadCancelToken` and to `engine.cancel()`, and doesn't await the
  engine's dispose on a cancel. Web guards `__dartPdfOcrLoad` and
  `pipeline.load()` the same way and drops progress reports from an abandoned
  page (they would otherwise re-show the chip after it cleared).
  `cancel()` writes the durable marker **first** and fires the signal when it
  lands, so the marker can't be written after the job's files are deleted and
  be left behind.
- **Library - actually stop the CPU.** `CancellableOcrModelRunner.cancel()` /
  `OcrRecognitionCancelled` (`ocr_model_runner.dart`): `PpOcrPipeline` bumps an
  epoch that an in-flight `recognize` checks after detection and around every
  recognition batch (and `dispose` cancels too); `OnnxOcrModelRunner`
  forwards; `OcrRunnerEngine.cancel()` forwards to a cancellable runner.
  `IsolateOcrModelRunner.cancel()` fails pending requests immediately and
  sends `['cancel', upTo]`; the worker no longer `await for`s its commands
  serially - requests still run one at a time through a queue, but a cancel is
  handled on arrival (ORT's `runAsync` yields, so it lands mid-page) and
  queued requests below `upTo` are skipped. Sessions are never released under
  a running page: `dispose` still queues behind it, and the page now stops at
  its next model call instead of running to the end.

Tests: `ocr_jobs_test` (page in flight abandoned; a cancel-caused failure is a
cancel), `ocr_resume_test` (chip clears, toast, job + marker gone),
`pp_ocr_pipeline_test` (second batch never runs; next page unaffected),
`isolate_ocr_model_runner_test` (pending fails at once; worker free for the
next page; dispose completes).
