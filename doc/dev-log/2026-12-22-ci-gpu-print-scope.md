# CI: run the GPU and print jobs only when a PR can affect them

#1452 changed the privacy policy, website text and a dev-log, then waited hours
for `flutter-gpu-smoke` and `Print plugin / macos`. Neither is a required check
(the `main` ruleset requires only `test`), but `ci.yml` started both on every
PR, and GitHub had no macOS runner to give them.

- A small `scope` job in `ci.yml` diffs the PR's merge commit against its first
  parent, so only the PR's own changes count, and pipes the paths through
  `tool/ci_scope.py`. `flutter-gpu-smoke` and the three `Print plugin` jobs
  depend on its `gpu` and `print` outputs.
- In scope: the job's own package and scripts, the packages it depends on,
  every pubspec, the GPU corpora, and `ci.yml` itself. The GPU job also tests
  the macOS snapshot clipboard, so those two files count. Markdown never does.
- It fails open. A job is skipped only when its output is exactly `false`, so
  pushes to `main`/`deploy` always run everything, and so does a PR whose
  `scope` job fails.
- The GPU report comment is not posted when the GPU job was skipped.
- `preview-app-web.yml` (its `macos-gpu`, `windows-gpu` and `linux-gpu` builds)
  matched `app/**`, so an edit to `app/PRIVACY.md` built every preview. Its
  path filter now ignores Markdown, except `app/CHANGELOG.md`, which the app
  bundles.

Of the 40 merges before this, 15 would have skipped the GPU job and 13 the
print jobs.

If `Print plugin / …` is ever made a required check, move its condition from
the job to the steps: a matrix job skipped as a whole reports one check under
the unexpanded name, so the required names would never arrive.

When a job starts reading a new path, add it to `SCOPES` in `tool/ci_scope.py`.
Patrol E2E still runs its macOS and iOS lanes on every PR.
