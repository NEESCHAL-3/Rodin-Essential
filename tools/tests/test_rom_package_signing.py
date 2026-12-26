"""Verify that the ROM packager rejects an unauthorized signer."""
import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location(
    "rom_packager", ROOT / "tools/build-rom-integration-package.py"
)
PACKAGER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PACKAGER)


class RomPackageSigningTests(unittest.TestCase):
    def test_official_packaging_rejects_mismatched_signer(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            module = root / "module.zip"
            with zipfile.ZipFile(module, "w") as archive:
                archive.writestr("module.prop", "version=v1.18.5\nversionCode=11805\n")
                for path in ("app/RodinEssential.apk", "bin/rodin_daemon", "bin/rodin_ctl"):
                    archive.writestr(path, "test payload")
            signer = root / "sdk/build-tools/test/apksigner"
            # Stub external validation to exercise the packager's own signer gate.
            certificate = "-----BEGIN CERTIFICATE-----\nZmFrZQ==\n-----END CERTIFICATE-----\n"
            with patch.object(PACKAGER.subprocess, "run", side_effect=[
                subprocess.CompletedProcess([], 0),
                subprocess.CompletedProcess([], 0, stdout=certificate),
            ]):
                with self.assertRaisesRegex(ValueError, "Unexpected signer"):
                    PACKAGER.build(module, root / "output", signer)
            self.assertEqual(list((root / "output").glob("*.zip")), [])
