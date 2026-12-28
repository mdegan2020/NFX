"""Export a source-only NFX qualification kit from a Git revision."""
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import re
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "output" / "qualification"
ROOT_FILES = {
    "LICENSE", "THIRD_PARTY_NOTICES.md", "CODER_TESTS.md",
    "runCoderTests.m", "exportCoderTests.m", "runTests.m",
    "runReaderBenchmarks.m", "compareReaderBenchmarks.m", "runReaderEndurance.m",
}
KIT = {
    "tests/platform/README.md": "README.md",
    "tests/platform/runPlatformTests.m": "runPlatformTests.m",
    "tests/platform/publicApi.m": "publicApi.m",
    "tests/platform/platformCheckpoints.m": "platformCheckpoints.m",
}
SOURCE_DIRS = {
    "src/+nfx", "src/+nfx/+internal", "src/+nfx/private", "examples",
    "coder-tests", "coder-tests/+nfxkit", "coder-tests/entries",
    "tests/nfx", "tests/nfx/helpers", "tests/performance",
}


def select(paths):
    names = {path: path for path in paths
             if path.endswith(".m") and path.rpartition("/")[0] in SOURCE_DIRS}
    names.update({name: name for name in ROOT_FILES})
    names.update(KIT)
    return names


def product_version(sources, header):
    values = re.findall(rb"^    value = '([0-9]+\.[0-9]+\.[0-9]+(?:-[\w.-]+)?)';",
                        sources["src/+nfx/version.m"], re.MULTILINE)
    if len(values) != 1 or re.findall(rb'release\[\] = "([^"]+)";', header) != values:
        raise ValueError("MATLAB and native product versions must agree")
    return values[0].decode("ascii")


def build(files, revision, product):
    manifest = {
        "schema": 1, "revision": revision, "nfx": product,
        "files": [{"path": path, "sha256": sha256(data).hexdigest()}
                  for path, data in sorted(files.items())],
    }
    combined = {**files, "platform.json": (json.dumps(manifest, indent=2) + "\n").encode()}
    archive = BytesIO()
    with zipfile.ZipFile(archive, "w") as out:
        for path, data in sorted(combined.items()):
            info = zipfile.ZipInfo(path)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            out.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    return archive.getvalue()


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def export(revision="HEAD"):
    obj = git("rev-parse", "--verify", "--end-of-options", revision + "^{object}").decode().strip()
    # Read blobs from the named revision so local binaries, reference files
    # and untracked experiments cannot influence the qualification inputs.
    with zipfile.ZipFile(BytesIO(git("archive", "--format=zip", obj))) as src:
        files = {dest: src.read(path) for path, dest in select(src.namelist()).items()}
        product = product_version(files, src.read("native/include/nfx/version.hpp"))
    data = build(files, obj, product)
    OUTPUT.mkdir(exist_ok=True, parents=True)
    path = OUTPUT / f"NFX-platform-{product}.zip"
    pending = path.with_suffix(".partial")
    pending.write_bytes(data)
    pending.replace(path)
    print(f"{obj}  {len(files)} files\n{sha256(data).hexdigest()}  {path}")


if __name__ == "__main__":
    export()
