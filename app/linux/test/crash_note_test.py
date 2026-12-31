"""Run each fatal signal in a separate child. No core file is needed."""
import getpass
import re
import resource
import signal
import subprocess
import sys
import tempfile
from pathlib import Path

resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
with tempfile.TemporaryDirectory(prefix="ExampleUser-") as root:
    pdf = Path(root, "confidential-document.pdf")
    pdf.write_bytes(b"%PDF-1.7\nprivate-document-marker\n%%EOF".ljust(4096))
    for mode, sig in [("segv", signal.SIGSEGV), ("thread", signal.SIGSEGV),
                      ("abort", signal.SIGABRT)]:
        note = Path(root, mode)
        child = subprocess.run([sys.argv[1], mode, note, pdf], capture_output=True, timeout=10)
        assert child.returncode == -sig, (mode, child.returncode)
        assert child.stderr == b"chained", mode
        body = note.read_bytes()
        header = (b"DartPDF crash note 1\nApp: 16.7.1 (65), Snap\n"
                  b"System: Linux 6.8.1, x64\nGraphics: unknown\nStopped: " +
                  sig.name.encode() + b"\nWhere:")
        assert len(body) <= 4096 and body.startswith(header), mode
        assert re.fullmatch(
            rb"(?:\n(?:other|dart_pdf_editor_app|[a-zA-Z0-9_.+-]{1,64}\.so(?:\.\d{1,4}){0,4})"
            rb"\+0x(?:0|[1-9a-f][0-9a-f]{0,7})){1,32}", body[len(header):]), mode
        if mode != "abort":
            assert body[len(header):].startswith(b"\ndart_pdf_editor_app+0x")
        for secret in (str(pdf), pdf.name, getpass.getuser(), "ExampleUser",
                       "private-stack-marker", "private-heap-marker", "private-document-marker"):
            for encoding in ("utf-8", "utf-16le", "utf-16be"):
                assert secret.encode(encoding) not in body, mode
        print(mode, sig.name, "passed")
