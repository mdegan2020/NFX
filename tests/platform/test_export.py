"""Compatibility kit checks. Run python -B -m unittest discover -s tests/platform."""
import hashlib
from io import BytesIO
import json
import unittest
from zipfile import ZipFile

import export


class PlatformArchiveTest(unittest.TestCase):
    def test_only_selected_source_locations(self):
        selected = export.select([
            "src/+nfx/File.m", "src/+nfx/+internal/loadMetadata.m",
            "src/+nfx/+internal/readerMex.mexw64", "docs/AGENTS.md",
            "examples/note.mlx", "tests/nfx/FeatureTest.m", "tests/nfx/output/log.m",
            "tests/nfx/data/case.m", "tests/nfx/helpers/fixture.m",
            "tests/nfx/artifacts/secret.mat", "tests/performance/reference.ntf",
            "tests/platform/test_export.py", "coder-tests/entries/sample.m",
            "coder-tests/old/snapshot.m", "src/+nfx/private/reader.m",
        ])
        self.assertEqual(set(selected) - set(export.KIT) - export.ROOT_FILES, {
            "src/+nfx/File.m", "src/+nfx/+internal/loadMetadata.m",
            "src/+nfx/private/reader.m", "tests/nfx/FeatureTest.m",
            "tests/nfx/helpers/fixture.m", "coder-tests/entries/sample.m",
        })
        self.assertEqual(selected["tests/platform/runPlatformTests.m"], "runPlatformTests.m")
        self.assertEqual(len(selected), len(set(selected.values())))

    def test_repeatable_and_bound_to_inputs(self):
        files = {"b.m": b"file two\n", "a.m": b"file one\r\n"}
        archive = export.build(files, "123", "1.0.0-dev.1")
        self.assertEqual(archive, export.build(dict(reversed(files.items())), "123", "1.0.0-dev.1"))
        self.assertNotEqual(archive, export.build(files, "456", "1.0.0-dev.1"))
        with ZipFile(BytesIO(archive)) as contents:
            manifest = json.loads(contents.read("platform.json"))
            self.assertEqual(manifest["revision"], "123")
            self.assertEqual(manifest["nfx"], "1.0.0-dev.1")
            self.assertEqual(contents.namelist(), ["a.m", "b.m", "platform.json"])
            for item in manifest["files"]:
                data = contents.read(item["path"])
                self.assertEqual(data, files[item["path"]])
                self.assertEqual(item["sha256"], hashlib.sha256(data).hexdigest())

    def test_version_disagreement_rejected(self):
        src = {"src/+nfx/version.m": b"    value = '1.0.0-dev.1';\n"}
        header = b'constexpr char release[] = "1.0.0-dev.1";'
        self.assertEqual(export.product_version(src, header), "1.0.0-dev.1")
        with self.assertRaises(ValueError):
            export.product_version(src, header.replace(b"dev.1", b"dev.2"))
        with self.assertRaises(ValueError):
            export.product_version(src, b"")


if __name__ == "__main__":
    unittest.main()
