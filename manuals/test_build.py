"""Regression checks for the NFX manual builder. No TeX or MATLAB required."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

import build


class ManualBuildTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.xml = self.root / "cobertura.xml"
        self.test_class = self.make("tests/nfx/DemoTest.m", "classdef DemoTest\nend\n")
        self.make("native/src/reader.cpp", "one\ntwo\nthree\n")
        self.make("src/+nfx/+internal/check.m", "one\ntwo\nthree\n")
        local = patch.multiple(build, ROOT=self.root, WORK=self.root, HERE=self.root)
        local.start()
        self.addCleanup(local.stop)

    def make(self, relative, text):
        path = self.root / relative
        path.parent.mkdir(exist_ok=True, parents=True)
        path.write_text(text, encoding="utf-8")
        return path

    def sources(self, native):
        if native:
            paths = ["native/CMakeLists.txt", "native/src/reader.cpp"]
        else:
            paths = ["runTests.m", "runCoderTests.m", "exportCoderTests.m",
                     "compareReaderBenchmarks.m", "runReaderBenchmarks.m", "runReaderEndurance.m",
                     "src/+nfx/+internal/check.m", "tests/nfx/DemoTest.m"]
        rows = []
        for path in paths:
            source = self.root / path
            if not source.exists():
                self.make(path, path)
            rows.append(dict(path=path, sha256=hashlib.sha256(source.read_bytes()).hexdigest()))
        return rows

    def test_measurement_requires_same_sources(self):
        data = dict(sources=self.sources(native=False))
        self.assertEqual(build.verify_sources(data, native=False), 8)
        self.make("tests/nfx/DemoTest.m", "different")
        with self.assertRaisesRegex(ValueError, "DemoTest"):
            build.verify_sources(data, native=False)
        self.make("src/+nfx/extra.m", "more")
        with self.assertRaisesRegex(ValueError, "source set"):
            build.verify_sources(data, native=False)

    def report(self, *classes, timestamp="1798330852"):
        root = ET.Element("coverage", timestamp=timestamp)
        for name, rows in classes:
            element = ET.SubElement(root, "class", filename=name)
            lines = ET.SubElement(element, "lines")
            for k, n in rows:
                ET.SubElement(lines, "line", number=str(k), hits=str(n))
            # Only direct class line records belong to the denominator.
            method = ET.SubElement(element, "method")
            ET.SubElement(ET.SubElement(method, "lines"), "line", number="2", hits="9")
        ET.ElementTree(root).write(self.xml)

    def test_line_union(self):
        self.report((r"C:\nfx\native\src\reader.cpp", [(1, 1), (2, 0)]),
                    ("native/src/reader.cpp", [(1, 0), (3, 2)]),
                    ("native/tests/demo.cpp", [(1, 2)]),
                    ("external/thirdparty.cpp", [(5, 1)]))
        hits, stamp = build.line_map(self.xml, native=True)
        self.assertEqual(hits, {"src/reader.cpp": {1: 1, 2: 0, 3: 2}})
        self.assertEqual(build.totals(hits), (2, 3))
        self.assertEqual(stamp, "2026-12-27 00:20 UTC")

    def test_matlab_paths(self):
        self.report(("+internal/check.m", [(1, 2)]),
                    ("src/+nfx/+internal/check.m", [(1, 3), (3, 0)]),
                    timestamp="1798330852000")
        hits, stamp = build.line_map(self.xml, native=False)
        self.assertEqual(hits, {"+internal/check.m": {1: 3, 3: 0}})
        self.assertEqual(stamp, "2026-12-27 00:20 (XML)")
        self.assertEqual(build.numbers(hits), r"1 & 2 & 50.0\%")

    def test_reject_bad_locations_and_empty_reports(self):
        for filename, number, count in (("+internal/missing.m", 1, 1),
                                        ("+internal/../+internal/check.m", 1, 1),
                                        ("+internal/check.m", 0, 1),
                                        ("+internal/check.m", 4, 1),
                                        ("+internal/check.m", 2, -1),
                                        ("+internal/check.m", 1, 0)):
            with self.subTest(filename=filename, number=number, count=count):
                self.report((filename, [(number, count)]))
                with self.assertRaises(ValueError):
                    build.line_map(self.xml, native=False)

    def test_record_binding(self):
        self.report(("+internal/check.m", [(1, 1)]))
        page = self.root / "nfxexecution.tex"
        build.execution_record(self.xml)
        self.assertFalse(page.exists())
        row = {"name": "DemoTest", "passed": 7}
        record = dict(report=hashlib.sha256(self.xml.read_bytes()).hexdigest(),
                      classes=row, passed=7, failed=0, incomplete=0, cli=True,
                      reader=False, large=False, codec=False, corpus="",
                      matlab="R2026a", arch="win64", sources=self.sources(native=False))
        self.make("execution.json", json.dumps(record))
        build.execution_record(self.xml)
        self.assertIn("DemoTest & 7", page.read_text(encoding="utf-8"))
        for change in (dict(passed=6), dict(report="0" * 64), dict(large=1),
                       dict(classes=[row, row], passed=14), dict(corpus="bad"), dict(corpus=None),
                       dict(source_only="no"), dict(source_only=True),
                       dict(incomplete=1), dict(failed=1)):
            with self.subTest(change=change):
                self.make("execution.json", json.dumps({**record, **change}))
                with self.assertRaises(ValueError):
                    build.execution_record(self.xml)

    def test_gap_table_does_not_count_unreported_files(self):
        build.focus_lines({"File.m": {12: 1}, "SOURCB.m": {10: 3, 11: 0},
                           "MITOCA.m": {19: 0}, "SENSRB.m": {10: 1, 12: 3},
                           "ENGRDA.m": {8: 2}, "BANDSB.m": {1: 0, 2: 0, 3: 1}})
        result = (self.root / "nfxwatch.tex").read_text(encoding="utf-8")
        self.assertIn("SOURCB & 1 & 1 & 2", result)
        self.assertIn(r"SNSPSB & \multicolumn{3}{r}{Missing from report}", result)
        self.assertIn("MITOCA & 0 & 1 & 1", result)
        self.assertIn("SENSRB & 2 & 0 & 2", result)
        self.assertIn("ENGRDA & 1 & 0 & 1", result)
        self.assertIn("BANDSB & 1 & 2 & 3", result)
        self.assertIn(r"File and TextSegment (all methods) & \multicolumn", result)
        self.assertEqual(result.count("Missing from report"), 4)

    def test_source_comparison(self):
        primary = self.root / "coverage" / "nfx"
        primary.mkdir(parents=True)
        path = primary / self.xml.name
        row = {"name": "DemoTest", "passed": 5}
        selected = dict(classes=row, passed=5, failed=0, incomplete=0, cli=True,
                        reader=True, large=True, codec=True, corpus="b" * 64,
                        matlab="R2026a", arch="win64", sources=self.sources(native=False))
        self.report(("+internal/check.m", [(1, 1), (2, 0), (3, 1)]))
        path.write_bytes(self.xml.read_bytes())
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        self.make("coverage/nfx/execution.json", json.dumps(dict(selected, report=digest)))
        self.report(("+internal/check.m", [(1, 0), (2, 1), (3, 1)]))
        clean = dict(selected, source_only=True, cli=False, reader=False, codec=False,
                     report=hashlib.sha256(self.xml.read_bytes()).hexdigest())
        with self.assertRaisesRegex(ValueError, "separate"):
            build.source_measurement(primary)
        with self.assertRaisesRegex(ValueError, "records"):
            build.source_measurement(self.root)
        self.make("execution.json", json.dumps(clean))
        build.source_measurement(self.root)
        page = (self.root / "nfxsource.tex").read_text(encoding="utf-8")
        self.assertIn(r"Either run} & 3 & 3 & 100.0\%", page)
        self.assertIn("Both selections & 1", page)
        for change in (dict(source_only=False), dict(reader=True), dict(cli=True),
                       dict(codec=True), dict(corpus="a" * 64)):
            with self.subTest(change=change):
                self.make("execution.json", json.dumps(dict(clean, **change)))
                with self.assertRaises(ValueError):
                    build.source_measurement(self.root)
        self.report(("+internal/check.m", [(1, 1), (2, 0)]))
        clean["report"] = hashlib.sha256(self.xml.read_bytes()).hexdigest()
        self.make("execution.json", json.dumps(clean))
        with self.assertRaisesRegex(ValueError, "instrumented"):
            build.source_measurement(self.root)

    def test_native_record(self):
        self.report(("native/src/reader.cpp", [(1, 1)]))
        root = ET.Element("testsuite", tests="3", failures="0", timestamp="2026-12-26T19:00:00")
        for name in ("native_reader", "lossless_jpeg", "jpeg2000"):
            ET.SubElement(root, "testcase", name=name, status="run")
        junit = self.root / "ctest.xml"

        def record():
            ET.ElementTree(root).write(junit)
            row = dict(report=hashlib.sha256(self.xml.read_bytes()).hexdigest(),
                       ctest=hashlib.sha256(junit.read_bytes()).hexdigest(),
                       generator="MSVC", architecture="x64", configuration="Release",
                       cmake="cmake version 3.31.6", sources=self.sources(native=True))
            self.make("execution.json", "\ufeff" + json.dumps(row))

        record()
        build.native_record(self.xml)
        result = (self.root / "nfxnative.tex").read_text(encoding="utf-8")
        self.assertEqual(result.count(" & Pass"), 3)
        self.make("ctest.xml", "changed")
        with self.assertRaisesRegex(ValueError, "Stale"):
            build.native_record(self.xml)
        ET.SubElement(root[0], "failure")
        record()
        with self.assertRaisesRegex(ValueError, "CTest"):
            build.native_record(self.xml)
        root.remove(root[0])
        record()
        with self.assertRaisesRegex(ValueError, "CTest"):
            build.native_record(self.xml)

    def test_inventory_tracks_direct_typed_accessors(self):
        for owner, names in (("File", ("ABCDEF", "IMAGEX")),
                             ("ImageSegment", ("IMAGEX",)), ("TextSegment", ("ABCDEF",))):
            methods = "".join(f"function [tre, ok, status] = {n}(obj, index, options)\n"
                              for n in names)
            self.make(f"src/+nfx/{owner}.m", f"classdef {owner}\n%{owner} - Host\n" + methods)
        self.make("src/+nfx/Hidden.m", "classdef (Hidden) Hidden < nfx.TRE\n")
        self.make("src/+nfx/XYZ.m", "classdef XYZ < nfx.SensorDES\n%XYZ - Typed sensor\n")
        self.make("src/+nfx/ABCDEF.m", "classdef ABCDEF < nfx.TRE\n%ABCDEF - A & B\n")
        self.make("src/+nfx/IMAGEX.m", "classdef IMAGEX < nfx.MetadataWrapper\n%IMAGEX - X\n")
        build.catalog()
        rows = (self.root / "nfxcatalog.tex").read_text(encoding="utf-8")
        self.assertIn(r"\texttt{ABCDEF}&\textsf{F T}&A \& B", rows)
        self.assertIn(r"\texttt{IMAGEX}&\textsf{F I}&X", rows)
        self.assertNotIn("Hidden", rows)
        self.make("src/+nfx/ORPHAN.m", "classdef ORPHAN < nfx.TRE\n%ORPHAN - Absent\n")
        with self.assertRaisesRegex(ValueError, "ORPHAN"):
            build.catalog()

    def test_traces(self):
        req = "\\req{SYS-01}{Scope}{Text}\n"
        row = "\\trace{SYS-01}{MT-01, NT-01}{DemoTest}\n"
        self.make("NFX-MATLAB-Test-Plan.tex", r"\caseplan{MT-01}{a}{b}{c}")
        self.make("NFX-Native-Test-Plan.tex", r"\caseplan{NT-01}{a}{b}{c}")
        self.make("NFX-Requirements.tex", req + row)
        build.check_traces()
        for invalid in (req + req + row, req + row + row, req, row,
                        req + row.replace("NT-01", "NT-02"),
                        req + row.replace("DemoTest", "AbsentTest")):
            with self.subTest(invalid=invalid):
                self.make("NFX-Requirements.tex", invalid)
                with self.assertRaises(ValueError):
                    build.check_traces()

    def test_manual_cover_version(self):
        for value in ("1.0.0-rc.1", "1.0.0", "1.0.1"):
            self.make("src/+nfx/version.m", f"    value = '{value}';\n")
            self.assertEqual(build.product_version(), value)
        for text in ("", "    value = '1.0.0';\n    value = '1.0.1';\n"):
            self.make("src/+nfx/version.m", text)
            with self.assertRaises(ValueError):
                build.product_version()

    def test_tex_quoting(self):
        self.assertEqual(build.escape("1_0%.#&{}"), r"1\_0\%.\#\&\{\}")


if __name__ == "__main__":
    unittest.main()
