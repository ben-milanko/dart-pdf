"""Resolve Where lines with matching PE/PDB pairs or Apple dSYMs."""
import argparse
import re
import subprocess
import sys
from pathlib import Path


def resolve(line, folder, symbolizer="llvm-symbolizer", *, apple_arch=None, atos="atos"):
    if apple_arch:
        match = re.fullmatch(
            r"([A-Za-z0-9_+-]{1,64}|[A-Za-z0-9_.+-]{1,64}\.dylib)\+(0x(?:0|[1-9a-f][0-9a-f]{0,7}))",
            line,
        )
        if not match or match[1] == "other":
            return line
        symbols = list(folder.glob(f"*.dSYM/Contents/Resources/DWARF/{match[1]}"))
        if len(symbols) != 1 or not symbols[0].is_file():
            return line
        # Use the same synthetic __TEXT load address on both sides.
        base = 0x100000000
        try:
            output = subprocess.check_output(
                [atos, "-arch", apple_arch, "-o", symbols[0], "-l", hex(base),
                 hex(base + int(match[2], 16))],
                stderr=subprocess.DEVNULL, text=True, timeout=10,
            ).strip()
        except (OSError, subprocess.SubprocessError, UnicodeError):
            return line
        location = re.search(r"\(([^()\n]+:[1-9][0-9]*)\)$", output)
        return f"{line}  {location[1]}" if location else line

    match = re.fullmatch(r"([a-z0-9_.-]{1,36}\.(?:dll|exe|drv))\+(0x(?:0|[1-9a-f][0-9a-f]{0,7}))", line)
    if not match:
        return line
    module = folder / match[1]
    if not module.is_file():
        return line
    try:
        output = subprocess.check_output(
            [symbolizer, "--relative-address", "--no-inlines", "--functions=none",
             f"--obj={module}", match[2]],
            stderr=subprocess.DEVNULL, text=True, timeout=10,
        ).strip()
    except (OSError, subprocess.SubprocessError, UnicodeError):
        return line
    if not re.fullmatch(r"(?!\?\?).+:[1-9]\d*(?::\d+)?", output):
        return line
    return f"{line}  {output}"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--apple-arch", choices=["arm64", "x86_64"])
    args = parser.parse_args()
    for frame in sys.stdin:
        print(resolve(frame.rstrip("\r\n"), args.folder, apple_arch=args.apple_arch))
