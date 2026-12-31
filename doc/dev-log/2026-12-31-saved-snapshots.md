# Recent files follows a downloaded or shared revision

A download or share gives the tab no new path. Keeping its opening snapshot
could reopen text a redaction had removed. The library now replaces the
previous Recent id inside the snapshot queue, updates restore and prunes
unreferenced bytes and thumbnails. A failed replacement requires a fresh pick.

A redaction burn also starts a new recovery record. Appending to the old
record could reuse chunks of the original file. A pending mirror write
rechecks the saved state when it finishes.

Confirmation and signature Undo follow the handoff immediately. Closing a
tab leaves its saved copy queued for Recent. Window close and app exit
wait for those writes before tearing down the library.

Covered by the document library, save completion, thumbnail and recovery tests.
