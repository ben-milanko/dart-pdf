# Checking a Windows graphics crash (#1368)

The Intel fault at offset `0x291DF` has no verified preceding action. Keep it
separate from the print report at `0x49226` until private stacks and the
circumstances support a link.

## On the first launch after an exit

1. Open **Developer tools** (F12) and find **Previous Windows session**.
   Compare its UTC time with the Windows Application Error event. The action
   is the last recorded milestone across all windows, including background
   work. It may predate the exit and is also recorded on normal runs.
2. Record the action, renderer request, app build, Windows version and GPU
   driver version. For a print action, also check **Printing**. Ask what the
   user was doing at that time. Panning and scrolling are not tracked.
3. Compare the crashing thread's symbolized stack privately with the print
   incident, matching the DLL and PDB to each build. Share only symbol names
   and the relevant diagnostics. Keep dumps, paths, PDFs, and full developer
   tools exports private.

The runner reads one value from
`HKCU\Software\DartPDF\Diagnostics\LastActivity` at startup, before new
actions can replace it. The record contains a schema version, timestamp,
fixed action name and renderer request. It is best effort and local.
MSIX may virtualize the key. Use the in-app panel.

## Comparing renderers

With a non-sensitive fixture and the same release build, start normally,
then fully exit and try `dart_pdf_editor_app.exe --disable-impeller` from the
installation directory. Repeat the same action. An existing process keeps
its original engine, even when another launch forwards a file to it.
The switch requests Skia for this launch only. It still uses ANGLE and can
still exercise the Intel driver. A profile preview that explicitly forces
Impeller can override this request. Launch normally to return to the default.
