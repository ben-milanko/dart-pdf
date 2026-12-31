import tempfile
import unittest
from pathlib import Path

from crash_note_lines import resolve


class CrashNoteLinesTest(unittest.TestCase):
    def test_apple_text_offset(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            dwarf = folder / "Runner.app.dSYM/Contents/Resources/DWARF/Runner"
            dwarf.parent.mkdir(parents=True)
            dwarf.touch()
            fake = folder / "atos"
            fake.write_text("""#!/usr/bin/env python3
import sys
assert sys.argv[1:4] == ['-arch', 'arm64', '-o']
assert sys.argv[4].endswith('/DWARF/Runner')
assert sys.argv[5:] == ['-l', '0x100000000', '0x100001234']
print('open (in Runner) (Reader.swift:23)')
""")
            fake.chmod(0o755)
            def lookup(line):
                return resolve(line, folder, apple_arch="arm64", atos=fake)
            self.assertEqual(lookup("Runner+0x1234"), "Runner+0x1234  Reader.swift:23")
            for line in ("../Runner+0x1234", "other+0x1", "Missing+0x2"):
                self.assertEqual(lookup(line), line)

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
