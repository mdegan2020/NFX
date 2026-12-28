"""Assemble or verify local NFX distributions. Run buildtool package in MATLAB."""
from __future__ import annotations

import argparse
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / "artifacts" / "release"
OUTPUT = ROOT / "output" / "release"
ID = "00b1cf88-0066-4bab-b132-56d98767c7a6"
GUIDE = "examples/nfxGettingStarted.m"
SIGNATURES = "src/resources/functionSignatures.json"
MATLAB_DIRS = {"src/+nfx", "src/+nfx/+internal", "src/+nfx/private", "examples"}
GATEWAYS = {key: f"src/+nfx/+internal/{key}Mex.mexw64" for key in ("reader", "openjpeg")}
MANUALS = ("Requirements", "MATLAB-Guide", "Native-Guide", "Build",
           "MATLAB-Test-Plan", "Native-Test-Plan", "Coverage")
COMMON = ("LICENSE", "THIRD_PARTY_NOTICES.md", "RELEASE_NOTES.md", "CHANGELOG.md")
NATIVE = (
    "buildNativeReader.m", "buildOpenJPEGMex.m", "tools/buildNativeReader.ps1",
    "tools/buildOpenJPEG.ps1", "tools/setupOpenJPEG.ps1", "src/+nfx/+internal/openjpegMex.cpp",
    "native/CMakeLists.txt", "native/include/nfx/reader.hpp", "native/include/nfx/version.hpp",
    "native/mex/readerMex.cpp", "native/src/jpeg.cpp", "native/src/jpeg_validation.hpp",
    "native/src/parallel.hpp", "native/src/reader.cpp", "native/src/wavelet.cpp",
    # These are required inputs to the standalone build's CTest step.
    "native/tests/reader_tests.cpp", "native/tests/jpeg_tests.cpp", "native/tests/wavelet_tests.cpp",
)
TOOLBOX_PARTS = {
    "[Content_Types].xml", "_rels/.rels", "_xmlsignatures/_rels/origin.sigs.rels",
    "_xmlsignatures/origin.sigs", "_xmlsignatures/sig1.xml",
    "metadata/addonProperties.xml", "metadata/configuration.xml", "metadata/coreProperties.xml",
    "metadata/filesystemManifest.xml", "metadata/mwcoreProperties.xml",
    "metadata/mwcorePropertiesExtension.xml", "metadata/mwcorePropertiesReleaseInfo.xml",
    "metadata/systemRequirements.xml",
}


def digest(data):
    return sha256(data).hexdigest()


def encoded(value):
    return (json.dumps(value, indent=2, sort_keys=True) + "\n").encode()


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def clean_revision():
    if git("status", "--porcelain", "--untracked-files=normal"):
        raise ValueError("Release builds require a clean checkout")
    return git("rev-parse", "--verify", "HEAD").decode().strip()


def release_info(files, revision):
    values = re.findall(rb"^    value = '([^']+)';", files["src/+nfx/version.m"], re.MULTILINE)
    header = files["native/include/nfx/version.hpp"]
    if len(values) != 1 or re.findall(rb'release\[\] = "([^"]+)";', header) != values:
        raise ValueError("MATLAB and native versions must agree")
    version = values[0].decode("ascii")
    rc = re.fullmatch(r"1\.0\.0-rc\.([1-9][0-9]*)", version)
    if rc:
        toolbox = f"0.99.0.{rc[1]}"
    elif re.fullmatch(r"(?:0|[1-9]\d*)(?:\.(?:0|[1-9]\d*)){2}", version):
        toolbox = version
    else:
        raise ValueError("Expected a 1.0.0 candidate or a stable release")
    if not files["RELEASE_NOTES.md"].startswith(f"# NFX {version}\n".encode()):
        raise ValueError("Update the release notes for this version")
    if f"## {version}\n".encode() not in files["CHANGELOG.md"].splitlines(keepends=True):
        raise ValueError("Missing changelog entry")
    return {"version": version, "revision": revision, "toolboxVersion": toolbox,
            "identifier": ID, "minimumMatlab": "R2023b", "gettingStarted": GUIDE}


def select(names):
    core = {name for name in names if name.rpartition("/")[0] in MATLAB_DIRS and
            re.fullmatch(r"[A-Za-z]\w*\.m", name.rpartition("/")[2], re.ASCII)}
    return core | set(COMMON) | {GUIDE, SIGNATURES, "src/+nfx/version.m", "src/+nfx/File.m",
                                  "src/+nfx/ImageSegment.m", "src/+nfx/+internal/readerOptions.m"}


def distribution_readme(source, *, native=False):
    # Link to the manuals shipped with the chosen distribution.
    content = re.sub(rb"(manuals/NFX-[a-zA-Z-]+)\.tex\)", rb"\1.pdf)", source)
    if native:
        content = re.sub(rb"READING\.md#[a-z-]+", b"manuals/NFX-MATLAB-Guide.pdf", content)
        return content.replace(b"prototypes/openjpeg/README.md#in-memory-mex-backend",
                               b"manuals/NFX-Build.pdf")
    return content.replace(b"](../", b"](")


def snapshot(revision):
    with ZipFile(BytesIO(git("archive", "--format=zip", revision))) as archive:
        selected = select(archive.namelist())
        files = {name: archive.read(name) for name in selected | set(NATIVE)}
        files["README.md"] = distribution_readme(archive.read("release/INSTALL.md"))
        win = distribution_readme(archive.read("release/ACCELERATORS.md"))
        files["native/README.md"] = distribution_readme(archive.read("native/README.md"), native=True)
    return release_info(files, revision), files, win


def native_inputs():
    # Include the MEX clients and build drivers outside the CTest source set.
    return {name: digest((ROOT / name).read_bytes()) for name in NATIVE}


def build_gateways(exe):
    before = native_inputs()
    subprocess.run([exe, "-batch", "buildNativeReader(); buildOpenJPEGMex();"],
                   cwd=ROOT, check=True)
    binaries = {name: digest((ROOT / path).read_bytes()) for name, path in GATEWAYS.items()}
    if native_inputs() != before:
        raise ValueError("Native inputs changed during compilation")
    WORK.mkdir(parents=True, exist_ok=True)
    (WORK / "gateways.json").write_bytes(encoded({"sources": before, "gateways": binaries}))
    print("Recorded the build inputs. Run the accelerated suite before packaging.")


def check_build(record, files, fast):
    if (record["sources"] != {name: digest(files[name]) for name in NATIVE} or
            record["gateways"] != fast["gateways"]):
        raise ValueError("Rebuild and requalify both gateways for these native inputs")


def read_record(folder):
    return json.loads((ROOT / "coverage" / folder / "execution.json").read_text("utf-8-sig"))


def evidence():
    # Pin the same measurements and binaries across manual generation and qualification.
    paths = [ROOT / "coverage" / folder / name for folder in ("source", "nfx", "native")
             for name in ("cobertura.xml", "execution.json")]
    paths += [ROOT / "coverage/native/ctest.xml", WORK / "gateways.json"]
    paths += [ROOT / name for name in GATEWAYS.values()]
    missing = [str(path.relative_to(ROOT)) for path in paths if not path.is_file()]
    if missing:
        raise ValueError("Missing qualification inputs: " + ", ".join(missing))
    return {path: digest(path.read_bytes()) for path in paths}


def require_runs(fast, pure, binaries):
    for run in (fast, pure):
        if (type(run["passed"]) is not int or run["passed"] < 1 or
                run["failed"] or run["incomplete"] or run["large"] is not True or
                not re.fullmatch("[0-9a-f]{64}", run["corpus"])):
            raise ValueError("Require complete large-data and corpus test runs")
    if (fast["source_only"] is not False or pure["source_only"] is not True or
            pure.get("gateways", {}) or
            not all(fast[key] is True and pure[key] is False for key in ("cli", "codec", "reader")) or
            fast["corpus"] != pure["corpus"] or fast["arch"] != "win64" or
            fast["matlab"] != pure["matlab"] or fast["arch"] != pure["arch"]):
        raise ValueError("Require matching Windows accelerated and MATLAB-only selections")
    if fast.get("gateways") != {k: digest(binaries[v]) for k, v in GATEWAYS.items()}:
        raise ValueError("Run accelerated qualification with these exact MEX files")


def check_selection(fast, pure, discovered):
    if discovered["matlab"] != fast["matlab"]:
        raise ValueError("Use the same MATLAB build for discovery and qualification")
    for name, run in (("nfx", fast), ("source", pure)):
        if not discovered[name] or run["classes"] != discovered[name]:
            raise ValueError(f"Class totals differ from the discovered {name} test selection")


def payload(info, kind, entries):
    hashes = {name: digest(data) for name, data in entries.items()}
    manifest = {**info, "kind": kind, "sha256": hashes}
    if kind == "win64":
        manifest.pop("gettingStarted", None)
    return {**entries, "release.json": encoded(manifest)}


def inputs(revision, discovered):
    info, files, win = snapshot(revision)
    binaries = {v: (ROOT / v).read_bytes() for v in GATEWAYS.values()}
    fast = read_record("nfx")
    pure = read_record("source")
    require_runs(fast, pure, binaries)
    check_selection(fast, pure, discovered)
    check_build(json.loads((WORK / "gateways.json").read_text("utf-8")), files, fast)
    measured = {entry["path"]: entry["sha256"] for entry in fast["sources"]
                if entry["path"].startswith(("src/", "examples/"))}
    packaged = {name: digest(content) for name, content in files.items()
                if name.endswith(".m") and name.startswith(("src/", "examples/"))}
    if packaged != measured:
        raise ValueError("Packaged MATLAB sources differ from the tested file set")
    # The manual builder checks both execution records against the application,
    # tests, CTest results and coverage XML before producing the seven volumes.
    native = read_record("native")
    if native["architecture"] != "x64" or native["configuration"] != "Release":
        raise ValueError("Require Windows x64 Release native coverage")
    info["matlab"] = fast["matlab"]
    manuals = {f"manuals/NFX-{name}.pdf": (ROOT / "output" / "pdf" / f"NFX-{name}.pdf").read_bytes()
               for name in MANUALS}
    if not all(data.startswith(b"%PDF-") and data.rstrip().endswith(b"%%EOF")
               for data in manuals.values()):
        raise ValueError("Missing or incomplete manual")
    common = {name: files[name] for name in COMMON}
    library = {k: v for k, v in files.items() if k not in NATIVE and k != "native/README.md"}
    return (info, payload(info, "toolbox", {**library, **manuals}),
            payload(info, "source", {**files, **manuals}),
            payload(info, "win64", {**common, "README.md": win, **binaries}))


def zip_bytes(folder, files):
    result = BytesIO()
    with ZipFile(result, "w") as archive:
        for name, data in sorted(files.items()):
            item = ZipInfo(f"{folder}/{name}")
            item.create_system = 3
            item.external_attr = 0o100644 << 16
            archive.writestr(item, data, compress_type=ZIP_DEFLATED, compresslevel=9)
    return result.getvalue()


def check_archive(archive, files, extra=()):
    actual = archive.namelist()
    if sorted(actual) != sorted([*files, *extra]):
        raise ValueError(f"Unexpected, missing or duplicate archive member in {archive.filename}")
    for name, data in files.items():
        if archive.read(name) != data:
            raise ValueError(f"Wrong contents for {name}")


def check_toolbox(path, info, files):
    # Preserve MATLAB's signed package. Compare all installed bytes and paths.
    with ZipFile(path) as archive:
        check_archive(archive, {"fsroot/" + k: v for k, v in files.items()}, TOOLBOX_PARTS)
        for part in TOOLBOX_PARTS:
            content = archive.read(part)
            if re.search(rb"(?i)(?:[a-z]:[\\/]|file:/+)(?:users|home|documents|work)[\\/]", content):
                raise ValueError(f"Local build path in {part}")

        def xml(name):
            return ET.fromstring(archive.read("metadata/" + name + ".xml"))

        # MATLAB owns the signature. Check its container and retain the exact
        # qualified installer digest separately from the distributed checksums.
        signature = archive.read("_xmlsignatures/sig1.xml")
        if not signature.strip():
            raise ValueError("Missing MATLAB package signature")
        signed = ET.fromstring(signature)
        if (signed.tag != "{http://www.w3.org/2000/09/xmldsig#}Signature" or
                not (signed.findtext("{*}SignatureValue") or "").strip() or
                signed.find("./{*}SignedInfo/{*}Reference") is None or
                signed.find("./{*}KeyInfo/{*}KeyValue") is None or
                signed.find("./{*}Object/{*}Manifest/{*}Reference") is None):
            raise ValueError("Incomplete MATLAB package signature")
        requirements = xml("systemRequirements")
        versions = requirements.findall("{*}releaseCompatibility")
        platforms = requirements.findall("{*}platformCompatibility")
        if (len(versions) != 1 or len(platforms) != 1 or
                versions[0].attrib != {"start": info["minimumMatlab"], "end": "latest"} or
                platforms[0].attrib != {k: "true" for k in ("MATLABOnline", "linux", "mac", "win")}):
            raise ValueError("Unexpected toolbox release or platform compatibility")
        core = xml("coreProperties")
        config = xml("configuration")
        if (core.findtext("{*}title") != "NFX" or
                core.findtext("{*}version") != info["toolboxVersion"] or
                xml("addonProperties").findtext("{*}identifier") != ID or
                config.findtext("{*}gettingStartedDocPath") != GUIDE or
                [e.text for e in config.findall(".//{*}matlabPath")] != ["/src"]):
            raise ValueError("Unexpected toolbox identity, compatibility or path")
        manifest = xml("filesystemManifest")
        mapping = [(e.get("name"), e.get("content"), e.get("type")) for e in manifest]
        if sorted(mapping) != sorted(("/" + k, "/fsroot/" + k, "File") for k in files):
            raise ValueError("Toolbox installation manifest differs from the staged files")


def artifact_names(info):
    prefix = "NFX-" + info["version"]
    return (prefix + ".mltbx", prefix + "-source.zip", prefix + "-win64.zip")


def sums(folder, names):
    return "".join(f"{digest((folder / name).read_bytes())}  {name}\n"
                   for name in sorted(names)).encode("ascii")


def verify(folder, info, library, source, win):
    names = artifact_names(info)
    if {path.name for path in folder.iterdir()} != {*names, "SHA256SUMS"}:
        raise ValueError(f"Unexpected or missing item in {folder}")
    if (folder / "SHA256SUMS").read_bytes() != sums(folder, names):
        raise ValueError("Release checksum mismatch")
    check_toolbox(folder / names[0], info, library)
    for name, files in zip(names[1:], (source, win)):
        path = folder / name
        if path.read_bytes() != zip_bytes(path.stem, files):
            raise ValueError(f"ZIP differs from the selected inputs: {name}")
        with ZipFile(path) as archive:
            check_archive(archive, {path.stem + "/" + k: v for k, v in files.items()})


def matlab(exe, folder, phase):
    # Use a private preferences folder. Add-On Manager requires -r for installation.
    prefs = folder / phase / "prefs"
    prefs.mkdir(parents=True)
    log = folder / (phase + ".log")
    env = dict(os.environ, MATLAB_PREFDIR=str(prefs), MATLABPATH=str(folder),
               NFX_RELEASE_STARTUP="", NFX_RELEASE_ROOT=str(ROOT))
    cmd = [exe, "-sd", str(folder), "-logfile", str(log)]
    statement = f"nfxDistribution('{phase}')"
    if phase == "install":
        cmd.extend(["-wait", "-nodesktop", "-nosplash", "-r",
                    "try, " + statement + "; catch err, "
                    "disp(getReport(err,'extended','hyperlinks','off')); exit(1); end; exit(0)"])
    else:
        cmd.extend(["-batch", statement])
    result = subprocess.run(cmd, cwd=folder, env=env, stdout=subprocess.DEVNULL,
                            stderr=subprocess.STDOUT)
    if result.returncode or not (folder / (phase + ".passed")).is_file():
        detail = log.read_text(encoding="utf-8", errors="replace")[-2500:] if log.exists() else ""
        raise RuntimeError(f"MATLAB {phase} failed. See {log}\n{detail}")
    print(f"Passed MATLAB {phase}", flush=True)


def prepare(exe, folder):
    # -sd and MATLABPATH select this private startup before any user startup.
    (folder / "startup.m").write_text(
        "setenv('NFX_RELEASE_STARTUP', mfilename('fullpath'));\n", encoding="ascii")
    shutil.copyfile(ROOT / "release" / "nfxDistribution.m", folder / "nfxDistribution.m")
    matlab(exe, folder, "discover")
    return json.loads((folder / "selection.json").read_text("utf-8-sig"))


def package(exe, folder, data):
    info, library, source, win = data
    names = artifact_names(info)
    stage = folder / "NFX"
    for name, content in library.items():
        path = stage / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
    dist = folder / "dist"
    dist.mkdir()
    matlab(exe, folder, "package")
    for name, entries in zip(names[1:], (source, win)):
        (dist / name).write_bytes(zip_bytes(Path(name).stem, entries))
    (dist / "SHA256SUMS").write_bytes(sums(dist, names))
    verify(dist, *data)
    return dist


def qualify(exe, folder, dist, data):
    # Extract verified ZIPs only. Exercise the exact approved installer bytes.
    info = data[0]
    names = artifact_names(info)
    for name in names[1:]:
        with ZipFile(dist / name) as archive:
            archive.extractall(folder)
    (folder / "candidate.txt").write_text(str(dist / names[0]), encoding="utf-8")
    matlab(exe, folder, "source")
    matlab(exe, folder, "install")
    verify(dist, *data)


def qualification(info, dist, measured):
    return encoded({
        "version": info["version"], "revision": info["revision"],
        "artifacts": {name: digest((dist / name).read_bytes()) for name in artifact_names(info)},
        "evidence": {path.relative_to(ROOT).as_posix(): value for path, value in measured.items()},
    })


def check_receipt(receipt, info, dist, measured):
    if not receipt.is_file() or receipt.read_bytes() != qualification(info, dist, measured):
        raise ValueError("Distribution or evidence differs from the local qualification receipt")


def retained_copy(folder, destination, receipt, measured, data):
    # The review directory can change during a rebuild. Use only a freshly
    # verified private copy of the files identified by the original receipt.
    target = folder / "retained"
    target.mkdir()
    for name in (*artifact_names(data[0]), "SHA256SUMS"):
        shutil.copyfile(destination / name, target / name)
    check_receipt(receipt, data[0], target, measured)
    verify(target, *data)
    return target


def remove_workspace(folder):
    # On Windows a just-exited MATLAB session can leave its working
    # directory locked briefly. Retry sharing violations only.
    retries = 20
    for attempt in range(retries + 1):
        try:
            shutil.rmtree(folder)
            return
        except OSError as err:
            if getattr(err, "winerror", None) != 32 or attempt == retries:
                raise
            time.sleep(0.25)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--matlab", default="matlab", help="MATLAB R2026a executable")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--verify", action="store_true", help="Verify existing outputs only")
    action.add_argument("--gateways", action="store_true", help="Rebuild both MEX files for testing")
    args = parser.parse_args()
    if args.gateways:
        build_gateways(args.matlab)
        return
    revision = clean_revision()
    measured = evidence()
    WORK.mkdir(parents=True, exist_ok=True)
    folder = Path(tempfile.mkdtemp(dir=WORK))
    print(f"Release workspace {folder}", flush=True)
    discovered = prepare(args.matlab, folder)
    subprocess.run([sys.executable, "-B", "manuals/build.py", "--coverage",
                    "--source-coverage", "coverage/source"], cwd=ROOT, check=True)
    data = inputs(revision, discovered)
    if evidence() != measured or clean_revision() != revision:
        raise ValueError("Release inputs changed while building the manuals")
    info = data[0]
    destination = OUTPUT / ("v" + info["version"])
    receipt = WORK / (destination.name + "-qualification.json")
    existing = destination.exists()
    if args.verify or existing:
        verify(destination, *data)
        check_receipt(receipt, info, destination, measured)
    if not args.verify:
        if not existing and receipt.exists():
            raise ValueError(f"Archive the existing qualification receipt first: {receipt}")
        OUTPUT.mkdir(parents=True, exist_ok=True)
        built = package(args.matlab, folder, data)
        selected = built
        if existing:
            selected = retained_copy(folder, destination, receipt, measured, data)
            print("Clean rebuild matched both ZIPs and all toolbox payload bytes.")
        before = qualification(info, selected, measured)
        qualify(args.matlab, folder, selected, data)
        if (clean_revision() != revision or evidence() != measured or
                inputs(revision, discovered) != data or
                qualification(info, selected, measured) != before):
            raise ValueError("Release inputs changed during qualification")
        if not existing:
            # Keep an independent record of the exact files we installed.
            with receipt.open("xb") as stream:
                stream.write(before)
            built.rename(destination)
        for log in folder.glob("*.log"):
            shutil.copyfile(log, WORK / log.name)
    if clean_revision() != revision or evidence() != measured:
        raise ValueError("The revision or measurements changed during verification")
    verify(destination, *data)
    check_receipt(receipt, info, destination, measured)
    remove_workspace(folder)
    print(f"Verified {revision} at {destination}")
    print((destination / "SHA256SUMS").read_text("ascii"), end="")


if __name__ == "__main__":
    main()
