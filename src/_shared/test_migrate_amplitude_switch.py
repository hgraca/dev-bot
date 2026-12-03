#!/usr/bin/env python3
"""Tests for migrate_amplitude_switch.py — the 1.27.0 amplitude switch move.

Run: python3 -m unittest src/_shared/test_migrate_amplitude_switch.py
"""

import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "migrate_amplitude_switch.py")

sys.path.insert(0, HERE)
from read_jsonc import load_jsonc  # noqa: E402


class MigrateAmplitudeSwitchTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="amplitude-switch-")
        self.path = os.path.join(self.dir, "config.jsonc")

    def write(self, text):
        with open(self.path, "w", encoding="utf-8") as fh:
            fh.write(text)
        return self.path

    def read(self):
        with open(self.path, encoding="utf-8") as fh:
            return fh.read()

    def run_migration(self, direction="up"):
        return subprocess.run(
            ["python3", SCRIPT, self.path, direction], capture_output=True, text=True
        )

    def parsed(self):
        return load_jsonc(self.path)

    def test_true_moves_into_the_module_map_and_removes_the_key(self):
        # The whole reason the key cannot simply be deleted: an unnamed module
        # takes the shipped `false`, so an enabled server would disappear.
        self.write(
            '{\n'
            '  // region for the MCP host\n'
            '  "amplitude": {\n'
            '    "host": "eu",\n'
            '    "enabled": true\n'
            "  }\n"
            "}\n"
        )
        result = self.run_migration()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("MOVED amplitude.enabled=true -> modules.amplitude", result.stdout)

        data = self.parsed()
        self.assertEqual(data["modules"]["amplitude"], True)
        self.assertNotIn("enabled", data["amplitude"])
        self.assertEqual(data["amplitude"]["host"], "eu")
        self.assertIn("// region for the MCP host", self.read())

    def test_false_moves_as_an_explicit_override(self):
        # A project that said `enabled: false` under a globally enabled server
        # must not start inheriting `true` once its override disappears.
        self.write('{\n  "amplitude": {\n    "host": "us",\n    "enabled": false\n  }\n}\n')
        result = self.run_migration()
        self.assertEqual(result.returncode, 0, result.stderr)

        data = self.parsed()
        self.assertEqual(data["modules"]["amplitude"], False)
        self.assertNotIn("enabled", data["amplitude"])

    def test_an_explicit_module_choice_is_never_overwritten(self):
        self.write(
            '{\n'
            '  "modules": { "amplitude": false },\n'
            '  "amplitude": {\n'
            '    "host": "eu",\n'
            '    "enabled": true\n'
            "  }\n"
            "}\n"
        )
        result = self.run_migration()
        self.assertEqual(result.returncode, 0, result.stderr)

        data = self.parsed()
        self.assertEqual(data["modules"]["amplitude"], False)
        self.assertNotIn("enabled", data["amplitude"])

    def test_a_config_without_the_key_is_untouched(self):
        original = '{\n  "amplitude": { "host": "eu" }\n}\n'
        self.write(original)
        result = self.run_migration()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("UNCHANGED", result.stdout)
        self.assertEqual(self.read(), original)

    def test_a_config_without_an_amplitude_object_is_untouched(self):
        original = '{\n  "modules": { "notion": true }\n}\n'
        self.write(original)
        result = self.run_migration()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("UNCHANGED", result.stdout)
        self.assertEqual(self.read(), original)

    def test_a_non_boolean_switch_is_refused(self):
        original = '{\n  "amplitude": {\n    "host": "eu",\n    "enabled": "yes"\n  }\n}\n'
        self.write(original)
        result = self.run_migration()
        self.assertEqual(result.returncode, 1)
        self.assertIn("is not a boolean", result.stderr)
        self.assertEqual(self.read(), original)

    def test_a_compact_object_is_refused_rather_than_cut(self):
        # Line-wise removal would take the `host` with it, so this shape is a
        # refusal: the file must stay byte-identical.
        original = '{\n  "amplitude": { "host": "eu", "enabled": true }\n}\n'
        self.write(original)
        result = self.run_migration()
        self.assertEqual(result.returncode, 1)
        self.assertIn("does not start its own line", result.stderr)
        self.assertEqual(self.read(), original)

    def test_a_member_with_a_trailing_comment_is_cut_cleanly(self):
        self.write(
            '{\n'
            '  "modules": {\n'
            '    "notion": true\n'
            "  },\n"
            '  "amplitude": {\n'
            '    "host": "us",\n'
            '    "enabled": false // retired in 1.27.0\n'
            "  }\n"
            "}\n"
        )
        result = self.run_migration()
        self.assertEqual(result.returncode, 0, result.stderr)

        data = self.parsed()
        self.assertEqual(data["modules"], {"amplitude": False, "notion": True})
        self.assertEqual(data["amplitude"], {"host": "us"})

    def test_down_restores_the_legacy_switch(self):
        # Below 1.27.0 the init gates the server on `amplitude.enabled`, so a
        # downgrade that left only the module key would lose the opt-in.
        self.write(
            '{\n'
            '  "modules": { "amplitude": true },\n'
            '  "amplitude": { "host": "eu" }\n'
            "}\n"
        )
        result = self.run_migration("down")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("RESTORED amplitude.enabled=true", result.stdout)

        data = self.parsed()
        self.assertEqual(data["amplitude"]["enabled"], True)
        self.assertEqual(data["modules"]["amplitude"], True)

    def test_down_creates_the_object_when_the_config_has_no_amplitude_block(self):
        self.write('{\n  "modules": { "amplitude": false }\n}\n')
        result = self.run_migration("down")
        self.assertEqual(result.returncode, 0, result.stderr)

        data = self.parsed()
        self.assertEqual(data["amplitude"]["enabled"], False)

    def test_down_leaves_a_config_that_names_no_module_alone(self):
        original = '{\n  "amplitude": { "host": "eu" }\n}\n'
        self.write(original)
        result = self.run_migration("down")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("UNCHANGED", result.stdout)
        self.assertEqual(self.read(), original)

    def test_down_is_idempotent(self):
        self.write('{\n  "modules": { "amplitude": true }\n}\n')
        self.assertEqual(self.run_migration("down").returncode, 0)
        once = self.read()
        result = self.run_migration("down")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("UNCHANGED", result.stdout)
        self.assertEqual(self.read(), once)


if __name__ == "__main__":
    unittest.main()
