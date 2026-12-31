# Native symbols for Microsoft Store drafts

Release builds send linker PDBs to a sibling of the runner bundle. Explicit
/OPT:REF and /OPT:ICF preserve linker optimisation with /DEBUG. The Store
packager adds the matching Flutter x64 Release engine PDB, checks the MSIX
for stray symbols and verifies both flat ZIP archives.

The manual workflow passes the .msixupload as the positional file argument
because msstore v0.3.9's Flutter project filter only accepts .msix files.
Storeflight builds the .appxsym alongside its plain MSIX. Its external
publisher's support for .msixupload is unconfirmed.

The Linux CI job exercises the archive code with dummy files. A Windows
build and Partner Center symbol processing still need end-to-end verification.
