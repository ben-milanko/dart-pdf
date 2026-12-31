import tempfile
import unittest
from pathlib import Path

from crash_note_lines import resolve


class CrashNoteLinesTest(unittest.TestCase):
    def test_relative_address_and_unresolved_frames(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            (folder / "app.exe").touch()
            fake = folder / "symbolizer"
            fake.write_text("""#!/usr/bin/env python3
import sys
assert '--relative-address' in sys.argv
assert any(a.endswith('/app.exe') for a in sys.argv)
print('source.cc:42:3' if sys.argv[-1] == '0xabc' else '??:0:0')
""")
            fake.chmod(0o755)
            self.assertEqual(resolve("app.exe+0xabc", folder, fake),
                             "app.exe+0xabc  source.cc:42:3")
            for line in ("Where:", "other+0x1", "missing.dll+0xabc",
                         "app.exe+0x2", "../app.exe+0xabc"):
                self.assertEqual(resolve(line, folder, fake), line)


if __name__ == "__main__":
    unittest.main()
