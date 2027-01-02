# Desktop release and store draft checks

The desktop workflow builds only the six direct downloads. Each native job
checks packaged version metadata before the isolated tag job runs. The draft
body records the hashes before upload because two builds from the same commit
can differ. A retry compares those hashes with GitHub's asset digests and
recomputes checksums over the combination of retained and new files.

The MSIX generator uses one setting for the package and application names.
Use its separate build and pack commands so the package name can come from
the English listing without changing the Start menu entry. Verify the
manifest from the final archive before adding symbols.

Apple listing preservation remains the default. The separate existing-draft
path compares a fresh snapshot against the typed confirmation and checks
again after assembling the review. The API has no atomic compare-and-submit
operation. Avoid concurrent edits until the final request completes.

See [the release procedure](../../app/RELEASING.md#cutting-a-release-in-github-actions).
