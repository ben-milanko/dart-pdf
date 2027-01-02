"""The Mac signing step must accept the release settings in this repository."""

import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "storeflight.yaml"
SPEC = importlib.util.spec_from_file_location(
    "configure_apple_distribution",
    ROOT / ".github/scripts/configure-apple-distribution.py",
)
SCRIPT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SCRIPT)


class MacExportTest(unittest.TestCase):
    def export(self, text):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            config = root / "storeflight.yaml"
            config.write_text(text)
            environment = {
                "RUNNER_TEMP": directory,
                "GITHUB_ENV": str(root / "env"),
                "STOREFLIGHT_CONFIG": str(config),
            }
            with mock.patch.dict(os.environ, environment):
                SCRIPT.configure_macos_export("uuid", "team", "bundle")
            written = (root / "env").read_text().strip().split("=", 1)[1]
            return Path(written).read_text()

    def test_adds_one_line_under_the_mac_options(self):
        original = CONFIG.read_text()
        before = original.splitlines()
        after = self.export(original).splitlines()
        added = [line for line in after if "export_options_plist:" in line]
        self.assertEqual(len(added), 1)
        index = after.index(added[0])
        self.assertEqual(after[index - 1], "    macos:")
        self.assertEqual(after[:index] + after[index + 1 :], before)

    def test_refuses_settings_it_does_not_know(self):
        with self.assertRaises(ValueError):
            self.export("build:\n  provider: other\n  options:\n    macos:\n")


if __name__ == "__main__":
    unittest.main()
