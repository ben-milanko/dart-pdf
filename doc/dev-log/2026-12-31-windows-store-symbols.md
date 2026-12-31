# Native symbols for Microsoft Store drafts

Release builds send linker PDBs to a sibling of the runner bundle. Explicit
/OPT:REF and /OPT:ICF preserve linker optimisation with /DEBUG. The Store
packager adds the matching Flutter x64 Release engine PDB, checks the MSIX
for stray symbols and verifies both flat ZIP archives.

Storeflight and the manual workflow pass the .msixupload directly to
msstore v0.4.5. Both use --replacePackages to remove any earlier .msix
when staging the single x64 draft. Only the Microsoft job needs the newer
Storeflight pin. The GitHub Windows release job accepts the same artifact
with its existing pin, verified by an offline provider dry run on both.

The Linux CI job exercises the archive code with dummy files. A Windows
build and Partner Center symbol processing still need end-to-end verification.
