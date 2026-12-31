# Crash note frame lookup

Use the exact build and architecture that crashed. Pipe the Where lines
(or the whole note) to the tool. Unknown lines pass through unchanged.

On Windows put the modules and matching PDBs together and put
`llvm-symbolizer` on PATH.

```sh
python3 tool/crash_note_lines.py symbols < note.txt
```

On macOS put the matching .dSYM bundles directly inside `symbols`.
Check the UUIDs of the archived executable and its dSYM with
`xcrun dwarfdump --uuid`. Use `x86_64` for x64 or `arm64` for Apple silicon
and iOS devices.

```sh
python3 tool/crash_note_lines.py --apple-arch arm64 symbols < note.txt
```

MetricKit offsets start at the binary's Mach-O `__TEXT` segment. For
`Runner+0x1234`, choose a synthetic load address of `0x100000000` and add
the offset. Give both values to `atos` so it can account for the slide.

```sh
xcrun atos -arch arm64 -o symbols/Runner.app.dSYM/Contents/Resources/DWARF/Runner \
  -l 0x100000000 0x100001234
```
