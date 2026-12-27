"""Build the offline handoff from authored sources and synthetic fixtures."""
import gzip
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent
OUTPUT = ROOT.parent / "output" / "nfx-web"
DIST = ROOT / "dist"
DATA = ROOT / "tests" / "data"
RUNTIME = ("package.json", "index.js", "index.d.ts", "nfx.wasm", "nfx.js",
           "nfx.worker.js", "inspect.html", "examples/worker.js", "README.md",
           "CONTRACT.md", "LICENSE", "NOTICES.txt")
CASES = ("minimal", "complete", "split", "zero", "remapped", "unknown",
         "spelling", "orphan", "mismatch")


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def fixtures():
    # Never archive the test output directory. It may contain private
    # observations, MATLAB captures and unrelated local files.
    names = ["multiple.ntf", "multiple.json", "overflow.ntf", "overflow.json", "scanner.ntf"]
    for case in CASES:
        doc = read_json(DATA / (case + ".json"))
        assert doc["name"] == case
        names.append(case + ".json")
        for i, name in enumerate(doc["payloads"], 1):
            if name != f"{case}-{i}.bin":
                raise ValueError("Unexpected fixture filename")
            names.append(name)
    return {"fixtures/" + name: (DATA / name).read_bytes() for name in names}


def npm_bytes(files):
    data = io.BytesIO()
    with gzip.GzipFile(fileobj=data, mode="wb", mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w", format=tarfile.USTAR_FORMAT) as tar:
            for path, content in sorted(files.items()):
                info = tarfile.TarInfo(path)
                info.size = len(content)
                tar.addfile(info, io.BytesIO(content))
    return data.getvalue()


def main():
    for script in ["build.js", "tests/export.js", "tests/package.js"]:
        subprocess.run(["node", script], cwd=ROOT, check=True)
    package = read_json(DIST / "package.json")
    name = package["name"] + "-" + package["version"]
    files = {"package/" + p: (DIST / p).read_bytes() for p in RUNTIME}
    archive = npm_bytes(files)
    files.update(fixtures())
    files[name + ".tgz"] = archive
    guide = (ROOT / "HANDOFF.md").read_text(encoding="utf-8")
    for path in ["package/inspect.html", "fixtures/overflow.ntf", "fixtures/scanner.ntf", "package/README.md",
                 "package/CONTRACT.md"]:
        guide = guide.replace(f"`{path}`", f"[`{path}`]({path})")
    files["README.md"] = guide.encode("utf-8")
    files["verify.mjs"] = (ROOT / "tests" / "verify.mjs").read_bytes()
    files["SHA256SUMS"] = "".join(
        hashlib.sha256(content).hexdigest() + "  " + path + "\n"
        for path, content in sorted(files.items())
    ).encode()
    OUTPUT.mkdir(exist_ok=True, parents=True)
    target = OUTPUT / (name + ".zip")
    pending = target.with_suffix(".partial")
    with zipfile.ZipFile(pending, "w") as out:
        for path, content in sorted(files.items()):
            info = zipfile.ZipInfo(path)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            out.writestr(info, content, compress_type=zipfile.ZIP_DEFLATED)
    with tempfile.TemporaryDirectory() as folder:
        with zipfile.ZipFile(pending) as out:
            out.extractall(folder)
        subprocess.run(["node", "verify.mjs"], cwd=folder, check=True)
    pending.replace(target)
    (OUTPUT / (name + ".tgz")).write_bytes(archive)
    print(target, hashlib.sha256(target.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
