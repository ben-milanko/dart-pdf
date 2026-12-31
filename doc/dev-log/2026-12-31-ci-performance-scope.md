# CI: run performance checks only on PRs that can change speed

Patrol E2E ran its Android, iOS and macOS lanes on every PR, docs included, and
repeated the native timings six times on the first two. The demo preview
repeated the browser timings three times for any engine or editor change. On
recent PRs the iOS lane took about 30 minutes of a macOS runner, roughly 15 of
them timings, and waited a median 23 minutes to get one.

`tool/ci_scope.py` now also decides:

- `e2e`: whether the Patrol lanes run at all. They drive the example app, so
  only that app, the packages it is built from, pubspecs and the lanes' own
  scripts count. The DartPDF app, the website and docs do not.
- `native_perf`, `web_perf` and `gpu_perf`: whether the repeated timings run in
  the Android and iOS lanes, the demo preview and `flutter-gpu-smoke`. Out of
  scope, those jobs still run their functional tests and pixel comparisons;
  `PATROL_NATIVE_PERF_REPETITIONS=0` makes the two native scripts stop after
  the demo journey.

The timing scopes share one definition of rendering code: the `lib/` of the
engine packages, the editor and the GPU backend, minus the parts no benchmark
times (`_NOT_TIMED`: file writing and signing, and the editor's chrome, dialogs,
tools and translations). A new file is timed until somebody lists it. The
browser timings also count the editor view and thumbnails, which they drive.
`gpu_perf` replaces the path list that was inline in `ci.yml`.

As before it fails open: only an output of exactly `false` skips anything, so
pushes to `main` and `deploy`, and a PR whose scope step fails, run everything.
When timings are skipped, no performance comment is posted.

Of the last 40 merges, 17 would skip the Patrol lanes entirely and 24 the native
timings. The browser timings go from 23 runs to 17 and the GPU ones from 22 to
17. That is about 14 of the 33 macOS runner hours these checks take.

What this gives up: `main` records timings but posts no comparison, so a
slowdown from code in `_NOT_TIMED` is left to perf-nightly, which covers the
engine and page rendering but not the editor's chrome. If a benchmark starts
timing an unlisted path, take it out of `_NOT_TIMED`.
