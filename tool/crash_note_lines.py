"""Pipe Where lines into crash_note_lines.py FOLDER with matching PE/PDB pairs."""
import re
import subprocess
import sys
from pathlib import Path


def resolve(line, folder, symbolizer="llvm-symbolizer"):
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
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    for frame in sys.stdin:
        print(resolve(frame.rstrip("\r\n"), Path(sys.argv[1])))
