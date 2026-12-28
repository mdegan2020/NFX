"""Package contract tests. Run python -B -m unittest discover -s tests/release."""
import io
import json
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest.mock import patch
import warnings
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "release"))
import build_release as build


class IdentityTest(unittest.TestCase):
    @staticmethod
    def versions(version):
        return {
            "src/+nfx/version.m": f"    value = '{version}';\n".encode(),
            "native/include/nfx/version.hpp": f'constexpr char release[] = "{version}";'.encode(),
            "RELEASE_NOTES.md": f"# NFX {version}\n".encode(),
            "CHANGELOG.md": f"# NFX changelog\n\n## {version}\n".encode(),
        }

    def test_installer_upgrades_without_changing_identity(self):
        versions = ["1.0.0-rc.1", "1.0.0-rc.2", "1.0.0", "1.0.1"]
        items = [build.release_info(self.versions(name), "commit") for name in versions]
        self.assertEqual({item["identifier"] for item in items},
                         {"00b1cf88-0066-4bab-b132-56d98767c7a6"})
        self.assertEqual([item["toolboxVersion"] for item in items],
                         ["0.99.0.1", "0.99.0.2", "1.0.0", "1.0.1"])

    def test_inconsistent_version_rejected(self):
        for name in self.versions("1.0.0"):
            with self.subTest(file=name), self.assertRaises(ValueError):
                files = self.versions("1.0.0")
                files[name] = self.versions("1.0.1")[name]
                build.release_info(files, "rev")

    def test_nonrelease_build_rejected(self):
        for name in ["1.0.0-dev.1", "1.0", "1.0.0-rc.0", "1.0.0/old", "01.0.0"]:
            with self.subTest(version=name), self.assertRaises(ValueError):
                build.release_info(self.versions(name), "rev")

    def test_edited_checkout_rejected(self):
        with patch.object(build, "git", return_value=b" M README.md"):
            with self.assertRaisesRegex(ValueError, "clean checkout"):
                build.clean_revision()


class PayloadTest(unittest.TestCase):
    def test_private_references_and_development_files_stay_out(self):
        reject = {
            "AGENTS.md", "docs/review.md", "src/AGENTS.md", "docs/test.ntf",
            "web/index.js", "web/dist/nfx.wasm", "manuals/sample.pdf",
            "src/+nfx/+internal/readerMex.mexw64", "src/+nfx/backup.m~",
            "src/+nfx/private/checkpoint.mat", "src/+nfx/+internal/secret.mlx",
            "src/+nfx/private/data/debug.m", "src/+nfx/+internal/.cache.m",
            "artifacts/src/+nfx/File.m", "examples/../docs/debug.m", "tests/nfx/Test.m",
            "examples/data/pixels.ntf", "examples/bad.m/notes", "tests/output/record.m",
            "release/build_release.py", "native/metadata/src/index.cpp", "coverage/index.html",
        }
        expect = {"src/+nfx/TextSegment.m", "src/+nfx/private/example.m",
                  "src/+nfx/+internal/example.m", "examples/readingExample.m"}
        selected = build.select(reject | expect)
        self.assertFalse(selected & reject)
        self.assertTrue(expect <= selected)
        self.assertIn(build.GUIDE, selected)
        self.assertIn(build.SIGNATURES, selected)
        self.assertFalse(set(build.NATIVE) & selected)

    def test_all_current_matlab_and_native_build_sources_selected(self):
        files = set()
        for folder in ["src", "examples", "native", "tools"]:
            for path in (build.ROOT / folder).rglob("*"):
                if path.is_file():
                    files.add(path.relative_to(build.ROOT).as_posix())
        product = {name for name in files if name.startswith(("src/", "examples/"))
                   and name.endswith(".m")}
        self.assertEqual(product, {n for n in build.select(files) if n.endswith(".m")})
        sources = {n for n in files if n.endswith((".cpp", ".hpp")) and
                   n.startswith(("native/", "src/")) and not n.startswith("native/metadata/")}
        self.assertEqual(sources, {n for n in build.NATIVE if n.endswith((".cpp", ".hpp"))})
        self.assertTrue(all((build.ROOT / n).is_file() for n in build.NATIVE))

    def test_instructions_link_to_real_files_in_both_locations(self):
        manuals = {f"manuals/NFX-{volume}.pdf" for volume in build.MANUALS}
        links = re.compile(r"\]\(([^)#]+)")
        for path in ("INSTALL.md", "ACCELERATORS.md"):
            source = build.ROOT / "release" / path
            data = source.read_bytes()
            for link in links.findall(data.decode()):
                if not link.startswith("https://"):
                    self.assertTrue((source.parent / link).is_file(), link)
            included = set(build.COMMON)
            if path == "INSTALL.md":
                included |= manuals
            targets = set(links.findall(build.distribution_readme(data).decode()))
            self.assertLessEqual({p for p in targets if not p.startswith("https://")}, included)
            if path == "INSTALL.md":
                self.assertLessEqual(manuals, targets)

    def test_native_instructions_refer_to_distributed_docs(self):
        source = (build.ROOT / "native" / "README.md").read_bytes()
        text = build.distribution_readme(source, native=True).decode()
        links = set(re.findall(r"\]\(([^)#]+)", text))
        files = {f"../manuals/NFX-{name}.pdf" for name in build.MANUALS}
        self.assertTrue({"../manuals/NFX-Build.pdf", "../manuals/NFX-MATLAB-Guide.pdf"} <= links)
        self.assertLessEqual({p for p in links if not p.startswith("https://")},
                             files | {"../THIRD_PARTY_NOTICES.md"})

    def test_payload_is_bound_to_exact_file_bytes(self):
        files = {"LICENSE": b"a", "src/+nfx/File.m": b"b\n"}
        data = build.payload({"version": "1.0.0", "revision": "rev"}, "source", files)
        manifest = json.loads(data.pop("release.json"))
        self.assertEqual(manifest["sha256"], {k: build.digest(v) for k, v in files.items()})
        self.assertEqual(data, files)
        self.assertEqual(manifest["kind"], "source")
        self.assertEqual(manifest["revision"], "rev")

    def test_getting_started_path_only_in_library_manifests(self):
        for kind in ("win64", "toolbox", "source"):
            entries = {} if kind == "win64" else {build.GUIDE: b"example"}
            data = build.payload({"gettingStarted": build.GUIDE}, kind, entries)
            manifest = json.loads(data["release.json"])
            self.assertEqual("gettingStarted" in manifest, build.GUIDE in entries)

    def test_zip_order_dates_and_contents(self):
        files = {"z": b"last", "src/a.m": b"first"}
        data = build.zip_bytes("NFX", files)
        self.assertEqual(data, build.zip_bytes("NFX", dict(reversed(files.items()))))
        with ZipFile(io.BytesIO(data)) as archive:
            self.assertEqual(archive.namelist(), ["NFX/src/a.m", "NFX/z"])
            self.assertEqual(archive.getinfo("NFX/z").date_time, (1980, 1, 1, 0, 0, 0))
            build.check_archive(archive, {f"NFX/{k}": v for k, v in files.items()})

    def test_wrong_or_duplicate_payload_rejected(self):
        for files in [[], [("a", b"bad")], [("a", b"a"), ("b", b"b")],
                      [("a", b"a"), ("a", b"a")]]:
            stream = io.BytesIO()
            with ZipFile(stream, "w") as archive, warnings.catch_warnings():
                warnings.simplefilter("ignore", UserWarning)
                for name, content in files:
                    archive.writestr(name, content)
            with self.subTest(files=files), ZipFile(stream) as archive:
                with self.assertRaises(ValueError):
                    build.check_archive(archive, {"a": b"a"})

    def test_signatures_follow_public_argument_blocks(self):
        definitions = json.loads((build.ROOT / build.SIGNATURES).read_text("utf-8"))
        self.assertTrue({"nfx.File.read", "nfx.ImageSegment.readRegion",
                         "nfx.File.write", "nfx.ImageSegment.read",
                         "nfx.ImageSegment.compress"} <= definitions.keys())
        for method, argument in (("nfx.File.read", "readSegment"),
                                 ("nfx.File.readSegment", "indices")):
            spec = next(x for x in definitions[method]["inputs"] if x["name"] == argument)
            self.assertEqual(spec["type"], ["double"])
            self.assertIn("row of distinct", spec["purpose"].lower())
        for name, definition in definitions.items():
            with self.subTest(method=name):
                _, owner, method = name.split(".")
                source = (build.ROOT / "src" / "+nfx" / f"{owner}.m").read_text("utf-8")
                found = re.search(r"(?m)^ +function [^\n]*\b" + method +
                                  r"\(([^)]*)\)[^\n]*\n(?: +%[^\n]*\n)* +arguments\n"
                                  r"([\s\S]*?)\n +end\b", source)
                self.assertIsNotNone(found)
                start, arguments = found.groups()
                index = [a.strip() for a in start.split(",") if a.strip() != "options"]
                self.assertEqual(index, [a["name"] for a in definition["inputs"]
                                         if a["kind"] in {"required", "ordered"}])
                for item in definition["inputs"]:
                    if item["kind"] == "ordered":
                        self.assertRegex(arguments, r"(?m)^ +" + item["name"] + r"\b.*=")
                names = re.findall(r"(?m)^ +options\.(\w+)", arguments)
                self.assertCountEqual(names, [a["name"] for a in definition["inputs"]
                                               if a["kind"] == "namevalue"])


class InstallerTest(unittest.TestCase):
    def setUp(self):
        self.info = {"toolboxVersion": "0.99.0.1", "minimumMatlab": "R2023b"}
        self.files = {build.GUIDE: b"disp('demo')\n"}
        self.parts = {key: b"" for key in build.TOOLBOX_PARTS}
        self.parts.update({
            "_xmlsignatures/sig1.xml": (
                b'<Signature xmlns="http://www.w3.org/2000/09/xmldsig#">'
                b'<SignedInfo><Reference/></SignedInfo><SignatureValue>value</SignatureValue>'
                b'<KeyInfo><KeyValue/></KeyInfo>'
                b'<Object><Manifest><Reference/></Manifest></Object></Signature>'),
            "metadata/coreProperties.xml":
                b"<core><title>NFX</title><version>0.99.0.1</version></core>",
            "metadata/addonProperties.xml":
                f"<addon><identifier>{build.ID}</identifier></addon>".encode(),
            "metadata/configuration.xml": (
                f"<config><gettingStartedDocPath>{build.GUIDE}</gettingStartedDocPath>"
                "<paths><matlabPath>/src</matlabPath></paths></config>").encode(),
            "metadata/systemRequirements.xml":
                (b'<req><releaseCompatibility start="R2023b" end="latest"/>'
                 b'<platformCompatibility win="true" mac="true" linux="true" '
                 b'MATLABOnline="true"/></req>'),
            "metadata/filesystemManifest.xml": (
                f'<files><file name="/{build.GUIDE}" content="/fsroot/{build.GUIDE}" '
                'type="File"/></files>').encode(),
            "fsroot/" + build.GUIDE: self.files[build.GUIDE],
        })

    def check(self, parts):
        stream = io.BytesIO()
        with ZipFile(stream, "w") as archive:
            for name, data in parts.items():
                archive.writestr(name, data)
        build.check_toolbox(stream, self.info, self.files)

    def test_verify_installer_members_and_paths(self):
        self.check(self.parts)
        for part, old, new in (
                ("coreProperties", b"0.99.0.1", b"1.0.0"),
                ("coreProperties", b"NFX", b"Other"),
                ("addonProperties", build.ID.encode(), b"another"),
                ("configuration", b"/src", b"/"),
                ("configuration", b"</paths>", b"<matlabPath>/test</matlabPath></paths>"),
                ("configuration", build.GUIDE.encode(), b"other.m"),
                ("filesystemManifest", b"/fsroot/", b"/other/"),
                ("systemRequirements", b"R2023b", b"R2026a"),
                ("systemRequirements", b"latest", b"R2024b"),
                ("systemRequirements", b'win="true"', b'win="false"'),
                ("systemRequirements", b'linux="true"', b'')):
            name = "metadata/" + part + ".xml"
            with self.subTest(part=part, old=old), self.assertRaises(ValueError):
                self.check({**self.parts, name: self.parts[name].replace(old, new)})

    def test_missing_or_incomplete_signature_rejected(self):
        name = "_xmlsignatures/sig1.xml"
        for data in [b"", b"<Signature/>", self.parts[name].replace(b">value<", b"><")]:
            with self.subTest(data=data), self.assertRaisesRegex(ValueError, "signature"):
                self.check({**self.parts, name: data})

    def test_reject_missing_extra_changed_files_and_host_path(self):
        for changed in ({"fsroot/extra.m": b"extra"}, {"fsroot/" + build.GUIDE: b"changed"},
                        {"metadata/mwcoreProperties.xml": b"C:\\Users\\test\\source"}):
            with self.subTest(changed=changed), self.assertRaises(ValueError):
                self.check({**self.parts, **changed})
        del self.parts["fsroot/" + build.GUIDE]
        with self.assertRaises(ValueError):
            self.check(self.parts)


class WorkspaceTest(unittest.TestCase):
    @staticmethod
    def sharing_violation():
        error = PermissionError("Directory is in use")
        error.winerror = 32
        return error

    def test_retries_temporary_windows_lock(self):
        effects = [self.sharing_violation(), None]
        with (patch.object(build.shutil, "rmtree", side_effect=effects) as remove,
              patch.object(build.time, "sleep") as wait):
            folder = Path("test-workspace")
            build.remove_workspace(folder)
            self.assertEqual([call.args for call in remove.call_args_list], [(folder,), (folder,)])
            wait.assert_called_once()

    def test_persistent_lock_is_reported(self):
        error = self.sharing_violation()
        with (patch.object(build.shutil, "rmtree", side_effect=error) as remove,
              patch.object(build.time, "sleep") as wait):
            with self.assertRaises(PermissionError) as result:
                build.remove_workspace(Path("test-workspace"))
            self.assertIs(result.exception, error)
            self.assertEqual(remove.call_count, 21)
            self.assertEqual(wait.call_count, 20)

    def test_other_cleanup_errors_are_immediate(self):
        error = PermissionError("Access denied")
        with (patch.object(build.shutil, "rmtree", side_effect=error) as remove,
              patch.object(build.time, "sleep") as wait):
            with self.assertRaisesRegex(PermissionError, "Access denied"):
                build.remove_workspace(Path("test-workspace"))
            remove.assert_called_once()
            wait.assert_not_called()


class QualificationTest(unittest.TestCase):
    def setUp(self):
        self.binaries = {v: k.encode() for k, v in build.GATEWAYS.items()}
        self.fast = dict(passed=5, failed=0, incomplete=0, large=True, corpus="b" * 64,
                         source_only=False, cli=True, codec=True, reader=True, arch="win64",
                         matlab="R2026a", gateways={k: build.digest(self.binaries[v])
                                                    for k, v in build.GATEWAYS.items()})
        self.pure = dict(self.fast, source_only=True, cli=False, codec=False, reader=False,
                         gateways={})

    def test_match_gateway_digests_and_execution_settings(self):
        build.require_runs(self.fast, self.pure, self.binaries)
        for change in (dict(incomplete=1), dict(failed=1), dict(passed=0), dict(large=False),
                       dict(corpus=""), dict(corpus="c" * 64), dict(matlab="old"),
                       dict(arch="linux"), dict(cli=False), dict(codec=False), dict(reader=False),
                       dict(gateways={}), dict(source_only=True)):
            with self.subTest(change=change), self.assertRaises(ValueError):
                build.require_runs(dict(self.fast, **change), self.pure, self.binaries)
        for change in (dict(reader=True), dict(source_only=False), dict(large=False),
                       dict(gateways=self.fast["gateways"])):
            with self.subTest(change=change), self.assertRaises(ValueError):
                build.require_runs(self.fast, dict(self.pure, **change), self.binaries)
        self.binaries[build.GATEWAYS["reader"]] += b"rebuild"
        with self.assertRaisesRegex(ValueError, "exact MEX"):
            build.require_runs(self.fast, self.pure, self.binaries)

    def test_require_tested_gateway_and_native_sources(self):
        files = {name: name.encode() for name in build.NATIVE}
        hashes = {name: build.digest(data) for name, data in files.items()}
        record = {"gateways": self.fast["gateways"], "sources": hashes}
        build.check_build(record, files, self.fast)
        for name in ["buildNativeReader.m", "native/mex/readerMex.cpp",
                     "src/+nfx/+internal/openjpegMex.cpp", "tools/buildOpenJPEG.ps1"]:
            with self.subTest(name=name), self.assertRaises(ValueError):
                build.check_build(record, {**files, name: b"changed"}, self.fast)
        with self.assertRaises(ValueError):
            build.check_build(dict(record, gateways={}), files, self.fast)

    def test_pin_all_measurements_during_packaging(self):
        with tempfile.TemporaryDirectory() as temp, patch.object(build, "ROOT", Path(temp)):
            with patch.object(build, "WORK", build.ROOT / "work"):
                paths = ["work/gateways.json", "coverage/native/ctest.xml",
                         *build.GATEWAYS.values()]
                for folder in ("nfx", "source", "native"):
                    paths.extend([f"coverage/{folder}/{name}"
                                  for name in ("execution.json", "cobertura.xml")])
                for name in paths:
                    path = build.ROOT / name
                    path.parent.mkdir(exist_ok=True, parents=True)
                    path.write_bytes(b"good")
                before = build.evidence()
                for path in paths:
                    with self.subTest(path=path):
                        (build.ROOT / path).write_bytes(b"bad")
                        self.assertNotEqual(before, build.evidence())
                        (build.ROOT / path).write_bytes(b"good")
                (build.ROOT / "coverage/native/ctest.xml").unlink()
                with self.assertRaisesRegex(ValueError, "Missing qualification inputs"):
                    build.evidence()

    def test_both_runs_must_match_exact_discovered_class_totals(self):
        fast = dict(self.fast, classes=[dict(name="OneTest", passed=3),
                                       dict(name="TwoTest", passed=2)])
        pure = dict(self.pure, classes=[dict(name="OneTest", passed=3),
                                       dict(name="TwoTest", passed=1)], passed=4)
        actual = dict(matlab=fast["matlab"], nfx=fast["classes"], source=pure["classes"])
        build.check_selection(fast, pure, actual)
        for key, change in [
                ("nfx", []), ("source", []), ("source", fast["classes"]),
                ("nfx", pure["classes"]), ("matlab", "old")]:
            with self.subTest(key=key, change=change), self.assertRaises(ValueError):
                build.check_selection(fast, pure, {**actual, key: change})
        with self.assertRaisesRegex(ValueError, "source"):
            build.check_selection(fast, dict(pure, passed=1, classes=pure["classes"][-1:]), actual)

    def test_receipt_fixes_tested_artifact_identity_independent_of_checksum_file(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            info = {"version": "1.0.0-rc.1", "revision": "tested"}
            names = build.artifact_names(info)
            measured = {build.ROOT / "coverage/nfx/execution.json": "tested"}
            receipt = folder / "qualification.json"
            for name in names:
                (folder / name).write_bytes(b"first release")
            (folder / "SHA256SUMS").write_bytes(build.sums(folder, names))
            with self.assertRaises(ValueError):
                build.check_receipt(receipt, info, folder, measured)
            receipt.write_bytes(build.qualification(info, folder, measured))
            build.check_receipt(receipt, info, folder, measured)
            with self.assertRaises(ValueError):
                build.check_receipt(receipt, info, folder, {})
            with self.assertRaises(ValueError):
                build.check_receipt(receipt, dict(info, revision="new"), folder, measured)
            (folder / names[0]).write_bytes(b"repacked installer")
            (folder / "SHA256SUMS").write_bytes(build.sums(folder, names))
            with self.assertRaisesRegex(ValueError, "receipt"):
                build.check_receipt(receipt, info, folder, measured)

    def test_repeat_build_uses_an_independent_rechecked_copy(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            dist = folder / "dist"
            dist.mkdir()
            info = {"version": "1.0.0-rc.1", "revision": "tested"}
            names = build.artifact_names(info)
            for name in names:
                (dist / name).write_bytes(b"qualified")
            (dist / "SHA256SUMS").write_bytes(build.sums(dist, names))
            receipt = folder / "receipt.json"
            receipt.write_bytes(build.qualification(info, dist, {}))
            data = (info, {}, {}, {})
            with patch.object(build, "verify") as verify:
                chosen = build.retained_copy(folder, dist, receipt, {}, data)
                verify.assert_called_once_with(chosen, *data)
            (dist / names[0]).write_bytes(b"swapped during fresh build")
            (dist / "SHA256SUMS").write_bytes(build.sums(dist, names))
            self.assertEqual((chosen / names[0]).read_bytes(), b"qualified")
            second = folder / "next"
            second.mkdir()
            with self.assertRaisesRegex(ValueError, "receipt"):
                build.retained_copy(second, dist, receipt, {}, data)

    def test_changed_checksum_or_extra_output_fails_before_extraction(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            info = {"version": "1.0.0"}
            names = build.artifact_names(info)
            for name in names:
                (folder / name).write_bytes(b"package")
            (folder / "SHA256SUMS").write_bytes(build.sums(folder, names))
            (folder / names[0]).write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "checksum"):
                build.verify(folder, info, {}, {}, {})
            (folder / "unwanted.txt").touch()
            with self.assertRaisesRegex(ValueError, "Unexpected"):
                build.verify(folder, info, {}, {}, {})
